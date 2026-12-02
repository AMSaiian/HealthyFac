#Requires -Version 7
# Deterministic check of what the Stop hook (verify-changed.ps1) reports from the build: the SARIF diagnostics of the
# changed files, the named index arguments, and the build text. A fake dotnet writes the build output.
#
# Cases:
# - Stop hook reads SARIF: the hook reports the SARIF warning of a changed file, also when the build compiles nothing, and
#   no warning of an unchanged file; it reports a named index argument of a changed file; a failed build reports the
#   error of an unchanged file; it ignores the old SARIF file of a project that MSBuild skipped.
# - Stop hook build text: an NU1903 text warning does not block the stop; an MSB error of a failed build is reported; a
#   changed .targets file starts the build.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/tests/sarif/*

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive

    function New-SarifResult([string] $RepoUri, [string] $Rule, [string] $Level, [string] $File, [int] $Line) {
      @{ ruleId = $Rule; level = $Level; message = @{ text = "Message of $Rule" }; locations = @(@{ physicalLocation = @{
            artifactLocation = @{ uri = "file:///$RepoUri/backend/App/$File" }; region = @{ startLine = $Line; startColumn = 5 } } }) }
    }

    # Runs the hook with the given environment variables and removes them again, also when the call throws.
    function Invoke-HookWithEnvironment([string] $Repo, [hashtable] $Variables) {
      try {
        foreach ($name in $Variables.Keys) { Set-Item "Env:$name" $Variables[$name] }
        Invoke-Hook $Repo
      } finally {
        foreach ($name in $Variables.Keys) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
      }
    }

    function Write-SarifFile([string] $Path, [object[]] $Results) {
      @{ version = '2.1.0'; runs = @(@{ results = $Results }) } | ConvertTo-Json -Depth 10 | Set-Content $Path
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

      $repo = New-TestRepo 'hook-named-index'
      'namespace Test; public class A { int M(int[] list) => list[index: 0]; }' | Set-Content (Join-Path $repo 'backend/App/A.cs')
      $script:NamedResult = Invoke-HookWithEnvironment $repo @{ FAKE_DOTNET_BUILD = '1' }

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
    It 'The hook reports a named index argument of a changed file' {
      $script:NamedResult.ExitCode | Should-Be 2
      $script:NamedResult.Output.Contains('backend/App/A.cs(1,') | Should-BeTrue
      $script:NamedResult.Output.Contains('error NAMED_INDEX:') | Should-BeTrue
    }
    It 'The hook reports no named index argument of a file without one' {
      $script:NamedResult.Output.Contains('B.cs') | Should-BeFalse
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
}
