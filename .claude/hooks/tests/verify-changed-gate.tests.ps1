#Requires -Version 7
# Deterministic check of what the Stop hook (verify-changed.ps1) reports from the build: the SARIF diagnostics of the
# changed files, and the build text. A fake dotnet writes the build output.
#
# Cases:
# - Stop hook reads SARIF: the hook reports the SARIF warning of a changed file, also when the build compiles nothing, and
#   no warning of an unchanged file; a failed build reports the error of an unchanged file; it ignores the old SARIF file of a
#   project that MSBuild skipped.
# - Stop hook build text: an NU1903 text warning does not block the stop; an MSB error of a failed build is reported; a
#   changed .targets file starts the build.
# - Stop hook gate files: a stop with only a changed docker-compose.yml starts no build and stores no result; a changed
#   .targets file starts it; the build arguments hold --artifacts-path; a named index argument passes; a stop with only a
#   deleted .cs file ignores the SARIF warning of an unlisted file (with -OnlyBuildOutput removed in a copy of the stage, the
#   same stop reports it: proof).
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/tests/sarif/*, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive

    # Runs the hook with the given environment variables and removes them again, also when the call throws.
    function Invoke-HookWithEnvironment([string] $Repo, [hashtable] $Variables) {
      try {
        foreach ($name in $Variables.Keys) { Set-Item "Env:$name" $Variables[$name] }
        Invoke-Hook $Repo
      } finally {
        foreach ($name in $Variables.Keys) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
      }
    }
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Stop hook reads SARIF' {
    BeforeAll {
      $repo = New-TestRepo 'hook-sarif'
      $sarifObj = Join-Path $repo 'artifacts/claude-verify/obj/App'
      New-Item -ItemType Directory -Force $sarifObj | Out-Null
      $repoUri = $repo.Replace('\', '/')
      Write-SarifFile (Join-Path $sarifObj 'App.sarif') @(
        (New-SarifResult $repoUri 'CS0219' 'warning' 'A.cs' 3), (New-SarifResult $repoUri 'CS0168' 'warning' 'Z.cs' 4))
      $script:SarifResult = Invoke-HookWithEnvironment $repo @{ FAKE_DOTNET_BUILD = '1' }

      $repo = New-TestRepo 'hook-sarif-failed'
      $sarifObj = Join-Path $repo 'artifacts/claude-verify/obj/App'
      New-Item -ItemType Directory -Force $sarifObj | Out-Null
      $repoUri = $repo.Replace('\', '/')
      Write-SarifFile (Join-Path $sarifObj 'App.sarif') @(
        (New-SarifResult $repoUri 'CS0219' 'warning' 'A.cs' 3), (New-SarifResult $repoUri 'CS0168' 'warning' 'Z.cs' 4),
        (New-SarifResult $repoUri 'CS0103' 'error' 'Z.cs' 9))
      $script:FailedResult = Invoke-HookWithEnvironment $repo @{
        FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TOUCH = (Join-Path $sarifObj 'App.sarif') }

      $repo = New-TestRepo 'hook-sarif-stale'
      $staleObj = Join-Path $repo 'artifacts/claude-verify/obj'
      New-Item -ItemType Directory -Force (Join-Path $staleObj 'Stale'), (Join-Path $staleObj 'App') | Out-Null
      $staleFile = Join-Path $staleObj 'Stale/Stale.sarif'
      (Get-Content (Join-Path $PSScriptRoot 'sarif/stale-project.sarif') -Raw).Replace('@REPO@', $repo.Replace('\', '/')) | Set-Content $staleFile
      (Get-Item $staleFile).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-2)
      $freshFile = Join-Path $staleObj 'App/App.sarif'
      Write-SarifFile $freshFile @(New-SarifResult $repo.Replace('\', '/') 'CS0219' 'warning' 'A.cs' 3)
      $script:StaleResult = Invoke-HookWithEnvironment $repo @{ FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TOUCH = $freshFile }
    }
    It 'The hook reports the SARIF warning of a changed file when the build compiles nothing' {
      $script:SarifResult.ExitCode | Should-Be 2
      $script:SarifResult.Output.Contains('backend/App/A.cs(3,5): warning CS0219: Message of CS0219') | Should-BeTrue
    }
    It 'The hook reports no SARIF warning of an unchanged file' {
      $script:SarifResult.Output.Contains('Z.cs') | Should-BeFalse
    }
    It 'A failed build reports the warning of a changed file and the error of an unchanged file' {
      $script:FailedResult.ExitCode | Should-Be 2
      $script:FailedResult.Output.Contains('backend/App/A.cs(3,5): warning CS0219: Message of CS0219') | Should-BeTrue
      $script:FailedResult.Output.Contains('backend/App/Z.cs(9,5): error CS0103: Message of CS0103') | Should-BeTrue
    }
    It 'A failed build reports no warning of an unchanged file' {
      $script:FailedResult.Output.Contains('CS0168') | Should-BeFalse
    }
    It 'A failed build does not report the error of an old SARIF file of a project that MSBuild skipped' {
      $script:StaleResult.ExitCode | Should-Be 2
      $script:StaleResult.Output.Contains('CS0219') | Should-BeTrue
      $script:StaleResult.Output.Contains('CS1002') | Should-BeFalse
    }
  }

  Context 'Stop hook build text' {
    BeforeAll {
      $nuText = "$TestDrive\hook-text\backend\App\App.csproj : warning NU1903: Package 'X' 1.0 has a known vulnerability. [x.csproj]"
      $repo = New-TestRepo 'hook-text-warning'
      Add-Content (Join-Path $repo 'backend/App/App.csproj') '<!-- edited -->'
      $script:WarningResult = Invoke-HookWithEnvironment $repo @{ FAKE_DOTNET_BUILD = '1'; FAKE_DOTNET_TEXT = $nuText }

      $repo = New-TestRepo 'hook-text-error'
      $textSarifObj = Join-Path $repo 'artifacts/claude-verify/obj/App'
      New-Item -ItemType Directory -Force $textSarifObj | Out-Null
      Write-SarifFile (Join-Path $textSarifObj 'App.sarif') @(New-SarifResult $repo.Replace('\', '/') 'CS0219' 'warning' 'A.cs' 3)
      $script:ErrorResult = Invoke-HookWithEnvironment $repo @{
        FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TOUCH = (Join-Path $textSarifObj 'App.sarif')
        FAKE_DOTNET_TEXT = 'D:\x\Directory.Build.targets(3,5): error MSB4057: The target "X" does not exist in the project. [y.csproj]' }

      $repo = New-TestRepo 'hook-targets'
      git -C $repo checkout -q -- backend 2>&1 | Out-Null
      '<Project />' | Set-Content (Join-Path $repo 'backend/Directory.Build.targets')
      $script:TargetsResult = Invoke-HookWithEnvironment $repo @{
        FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TEXT = 'D:\x\y.targets(1,1): error MSB4025: The project could not be loaded. [y.csproj]' }
    }
    It 'An NU1903 build text warning does not block the stop, also when a .csproj changed' {
      $script:WarningResult.ExitCode | Should-Be 0
      $script:WarningResult.Output.Contains('NU1903') | Should-BeFalse
    }
    It 'An MSB error of a failed build is reported' {
      $script:ErrorResult.ExitCode | Should-Be 2
      $script:ErrorResult.Output.Contains('error MSB4057') | Should-BeTrue
    }
    It 'A changed .targets file starts the build' {
      $script:TargetsResult.ExitCode | Should-Be 2
      $script:TargetsResult.Output.Contains('MSB4025') | Should-BeTrue
    }
  }

  Context 'Stop hook gate files' {
    BeforeAll {
      # Runs the hook with FAKE_DOTNET_BUILD and a log of the dotnet arguments, and returns the result with BuildLines.
      function Invoke-GateStop([string] $Repo, [hashtable] $Variables = @{}, [string] $Hooks = $script:HooksDir) {
        $argsLog = Join-Path $TestDrive "gate-$([Guid]::NewGuid().ToString('N').Substring(0, 8)).log"
        New-Item -ItemType File $argsLog | Out-Null
        $all = @{ FAKE_DOTNET_BUILD = '1'; FAKE_ARGS_LOG = $argsLog } + $Variables
        try {
          foreach ($name in $all.Keys) { Set-Item "Env:$name" $all[$name] }
          $result = Invoke-Hook $Repo 'test' $Hooks
        } finally {
          foreach ($name in $all.Keys) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
        }
        [pscustomobject]@{ ExitCode = $result.ExitCode; Output = $result.Output; BuildLines = @(Get-Content $argsLog | Where-Object { $_ -like 'dotnet build*' }) }
      }

      $composeRepo = New-TestRepo 'gate-compose'
      git -C $composeRepo checkout -q -- backend 2>&1 | Out-Null
      Add-Content (Join-Path $composeRepo 'docker-compose.yml') '# edited'
      $script:Compose = Invoke-GateStop $composeRepo
      $script:ComposeStored = Read-StoredResult $composeRepo 'backend' 'verify'

      $targetsRepo = New-TestRepo 'gate-targets'
      git -C $targetsRepo checkout -q -- backend 2>&1 | Out-Null
      '<Project />' | Set-Content (Join-Path $targetsRepo 'backend/Directory.Build.targets')
      $script:Targets = Invoke-GateStop $targetsRepo

      $artifactsRepo = New-TestRepo 'gate-artifacts'
      $script:Artifacts = Invoke-GateStop $artifactsRepo

      $indexRepo = New-TestRepo 'gate-index'
      Add-Content (Join-Path $indexRepo 'backend/App/A.cs') 'class C { int F(int[] list) => list[index: 0]; }'
      $script:Index = Invoke-GateStop $indexRepo

      $deletedRepo = New-TestRepo 'gate-deleted'
      git -C $deletedRepo checkout -q -- backend 2>&1 | Out-Null
      Remove-Item (Join-Path $deletedRepo 'backend/App/B.cs')
      $deletedSarif = Join-Path $deletedRepo 'artifacts/claude-verify/obj/App'
      New-Item -ItemType Directory -Force $deletedSarif | Out-Null
      Write-SarifFile (Join-Path $deletedSarif 'App.sarif') @(New-SarifResult $deletedRepo.Replace('\', '/') 'CS0168' 'warning' 'A.cs' 4)
      $script:Deleted = Invoke-GateStop $deletedRepo

      $noOnly = New-ModifiedHooks 'no-only-build-output' 'area-verification.ps1' '-OnlyBuildOutput:($existing.Count -eq 0) ' ''
      $proofRepo = New-TestRepo 'gate-deleted-proof'
      git -C $proofRepo checkout -q -- backend 2>&1 | Out-Null
      Remove-Item (Join-Path $proofRepo 'backend/App/B.cs')
      $proofSarif = Join-Path $proofRepo 'artifacts/claude-verify/obj/App'
      New-Item -ItemType Directory -Force $proofSarif | Out-Null
      Write-SarifFile (Join-Path $proofSarif 'App.sarif') @(New-SarifResult $proofRepo.Replace('\', '/') 'CS0168' 'warning' 'A.cs' 4)
      $script:DeletedProof = Invoke-GateStop $proofRepo @{} $noOnly
    }
    It 'a stop with only a changed docker-compose.yml starts no dotnet build and stores no result' {
      $script:Compose.ExitCode | Should-Be 0
      $script:Compose.BuildLines.Count | Should-Be 0
      $script:ComposeStored | Should-BeNull
    }
    It 'a stop with a changed .targets file starts the build' {
      $script:Targets.BuildLines.Count | Should-Be 1
    }
    It 'the dotnet build arguments of a stop hold --artifacts-path and artifacts/claude-verify' {
      $script:Artifacts.BuildLines.Count | Should-Be 1
      $script:Artifacts.BuildLines[0] | Should-MatchString '--artifacts-path .*artifacts[\\/]claude-verify'
    }
    It 'a stop with a changed .cs file that holds a named index argument and a clean build exits 0 and prints no NAMED_INDEX line' {
      $script:Index.ExitCode | Should-Be 0
      $script:Index.Output.Contains('NAMED_INDEX') | Should-BeFalse
    }
    It 'a stop whose only change is a deleted .cs file ignores the SARIF warning of an unlisted file and exits 0' {
      $script:Deleted.ExitCode | Should-Be 0
      $script:Deleted.Output.Contains('CS0168') | Should-BeFalse
    }
    It 'Proof: without -OnlyBuildOutput in the stage call, the same stop reports the warning of the unlisted file' {
      $script:DeletedProof.ExitCode | Should-Be 2
      $script:DeletedProof.Output.Contains('CS0168') | Should-BeTrue
    }
  }
}
