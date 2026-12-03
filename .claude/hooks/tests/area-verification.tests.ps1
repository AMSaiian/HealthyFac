#Requires -Version 7
# Deterministic check of Invoke-AreaVerification (area-verification.ps1), the one verification stage. It builds throw-away
# git repositories and uses fake dotnet, npm, and npx commands and a fake format script that logs its files.
#
# Cases:
# - Backend: a clean build passes and stores a Verification result; SARIF warnings of the listed files, MSB errors, and the
#   errors of a failed build are problems; warnings of other files and NU warning lines are not; nothing to do builds nothing.
# - Options: -ArtifactsPath, -NoFormat, and -Always.
# - Frontend: a failed lint, the project of the listed file, a project without node_modules.
# - Mutex: a held backend mutex gives locked and stores nothing, and the frontend stage runs at the same time (and the reverse).
# Covers: .claude/hooks/area-verification.ps1, .claude/hooks/checkout-helpers.ps1, .claude/run-helpers.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..')))

Describe 'Invoke-AreaVerification' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    . (Join-Path $ScriptsDir 'hooks/area-verification.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow

    $script:FormatScript = Join-Path $TestDrive 'fake-verify-format.ps1'
    Set-Content $script:FormatScript @(
      'param([string] $Repo, [string[]] $Files)',
      'Add-Content $env:FAKE_FORMAT_LOG ($Files -join '','')',
      'foreach ($file in $Files) { Add-Content (Join-Path $Repo $file) ''// FORMATTED'' }',
      'Write-Output ''Cleanup note: a sample note''')

    # Runs the stage with the given environment variables and returns Result, Format (the logged format calls), Args (the logged
    # dotnet argument lines), and Log (the logged npm lines).
    function Invoke-Stage([string] $Repo, [string] $Area, [string[]] $Files, [hashtable] $Parameters = @{}, [hashtable] $Environment = @{}) {
      $id = [Guid]::NewGuid().ToString('N').Substring(0, 8)
      $formatLog = Join-Path $TestDrive "format-$id.log"
      $argsLog = Join-Path $TestDrive "args-$id.log"
      $log = Join-Path $TestDrive "log-$id.log"
      foreach ($path in $formatLog, $argsLog, $log) { New-Item -ItemType File $path | Out-Null }
      try {
        $env:FAKE_FORMAT_LOG = $formatLog
        $env:FAKE_ARGS_LOG = $argsLog
        $env:FAKE_LOG = $log
        foreach ($key in $Environment.Keys) { Set-Item "Env:$key" $Environment[$key] }
        $result = Invoke-AreaVerification -Repo $Repo -Area $Area -Files $Files -FormatScript $script:FormatScript @Parameters
      } finally {
        Remove-Item Env:FAKE_FORMAT_LOG, Env:FAKE_ARGS_LOG, Env:FAKE_LOG -ErrorAction SilentlyContinue
        foreach ($key in $Environment.Keys) { Remove-Item "Env:$key" -ErrorAction SilentlyContinue }
      }
      [pscustomobject]@{ Result = $result; Format = @(Get-Content $formatLog); Args = @(Get-Content $argsLog); Log = @(Get-Content $log) }
    }

    # Writes a SARIF file into the obj folder of the sample project and returns its path.
    function Write-ObjSarif([string] $Repo, [string] $Name, [object[]] $Results) {
      $folder = Join-Path $Repo 'backend/App/obj/Debug'
      New-Item -ItemType Directory -Force $folder | Out-Null
      Write-SarifFile (Join-Path $folder $Name) $Results
      Join-Path $folder $Name
    }

    function New-WebRepo([string] $Name, [string[]] $Projects) {
      $repo = New-TestRepo $Name
      Add-Content (Join-Path $repo '.gitignore') 'node_modules/'
      foreach ($project in $Projects) {
        New-Item -ItemType Directory -Force (Join-Path $repo "$project/src") | Out-Null
        'export const a = 1;' | Set-Content (Join-Path $repo "$project/src/a.ts")
      }
      git -C $repo add -A 2>&1 | Out-Null
      git -C $repo commit -q -m web 2>&1 | Out-Null
      foreach ($project in $Projects) { Add-Content (Join-Path $repo "$project/src/a.ts") '// edited' }
      $repo
    }
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'the backend stage' {
    BeforeAll {
      $passRepo = New-TestRepo 'av-pass'
      $script:Pass = Invoke-Stage $passRepo 'backend' @('backend/App/A.cs')
      $script:PassStored = Read-StoredResult $passRepo 'backend' 'verify'
      $script:PassTree = Get-TreeId -Repo $passRepo -Area backend

      $warnRepo = New-TestRepo 'av-warn'
      $script:Warn = Invoke-Stage $warnRepo 'backend' @('backend/App/A.cs') @{} @{ FAKE_BUILD_WARN = $warnRepo }
      $script:WarnStored = Read-StoredResult $warnRepo 'backend' 'verify'

      $otherRepo = New-TestRepo 'av-other'
      $null = Write-ObjSarif $otherRepo 'Other.sarif' @(New-SarifResult $otherRepo 'CS0168' 'warning' 'B.cs' 4)
      $script:Other = Invoke-Stage $otherRepo 'backend' @('backend/App/A.cs') @{} @{
        FAKE_DOTNET_TEXT = "$otherRepo\backend\App\App.csproj : warning NU1903: Package 'X' 1.0 has a known vulnerability. [$otherRepo\backend\App\App.csproj]" }

      $msbRepo = New-TestRepo 'av-msb'
      $script:Msb = Invoke-Stage $msbRepo 'backend' @('backend/App/A.cs') @{} @{
        FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TEXT = "$msbRepo\backend\App\App.csproj : error MSB4018: The task failed. [$msbRepo\backend\App\App.csproj]" }

      $failRepo = New-TestRepo 'av-failed'
      $staleSarif = Write-ObjSarif $failRepo 'Stale.sarif' @(New-SarifResult $failRepo 'CS0001' 'error' 'Y.cs' 2)
      (Get-Item $staleSarif).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-2)
      $freshSarif = Write-ObjSarif $failRepo 'Fresh.sarif' @(
        (New-SarifResult $failRepo 'CS0219' 'warning' 'A.cs' 3), (New-SarifResult $failRepo 'CS0103' 'error' 'Z.cs' 9))
      $script:Failed = Invoke-Stage $failRepo 'backend' @('backend/App/A.cs') @{} @{ FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TOUCH = $freshSarif }

      $orderRepo = New-TestRepo 'av-order'
      $orderSarif = Write-ObjSarif $orderRepo 'Order.sarif' @(
        (New-SarifResult $orderRepo 'CS0219' 'warning' 'A.cs' 3), (New-SarifResult $orderRepo 'CS0103' 'error' 'Z.cs' 9))
      $script:Order = Invoke-Stage $orderRepo 'backend' @('backend/App/A.cs') @{} @{
        FAKE_DOTNET_BUILD = 'fail'; FAKE_DOTNET_TOUCH = $orderSarif
        FAKE_DOTNET_TEXT = "$orderRepo\backend\App\App.csproj : error MSB4018: The task failed. [$orderRepo\backend\App\App.csproj]" }

      $unlistedRepo = New-TestRepo 'av-unlisted'
      $null = Write-ObjSarif $unlistedRepo 'Unlisted.sarif' @(New-SarifResult $unlistedRepo 'CS0168' 'warning' 'B.cs' 4)
      $script:AlwaysEmpty = Invoke-Stage $unlistedRepo 'backend' @() @{ Always = $true }
      $script:DeletedOnly = Invoke-Stage $unlistedRepo 'backend' @('backend/App/Gone.cs')

      $indexRepo = New-TestRepo 'av-index'
      Add-Content (Join-Path $indexRepo 'backend/App/A.cs') 'class C { int F(int[] list) => list[index: 0]; }'
      $script:Index = Invoke-Stage $indexRepo 'backend' @('backend/App/A.cs')
    }
    It 'a changed .cs file and a clean build give pass' { $script:Pass.Result.Status | Should-Be 'pass' }
    It 'a pass has no problem and keeps the note of the format script' {
      $script:Pass.Result.Problems.Count | Should-Be 0
      $script:Pass.Result.Notes | Should-ContainCollection 'Cleanup note: a sample note'
    }
    It 'a pass stores a Verification result with the tree after the format step' {
      $script:PassStored.kind | Should-Be 'Verification'
      $script:PassStored.status | Should-Be 'pass'
      $script:PassStored.tree | Should-Be $script:PassTree
      $script:Pass.Result.Tree | Should-Be $script:PassTree
    }
    It 'the format script gets the listed existing file' { $script:Pass.Format | Should-BeCollection @('backend/App/A.cs') }
    It 'a SARIF warning in a listed file gives fail with the typed line' {
      $script:Warn.Result.Status | Should-Be 'fail'
      $script:Warn.Result.Problems | Should-ContainCollection 'backend/App/A.cs(3,5): warning CS0219: The variable is assigned but never used'
    }
    It 'a fail stores a fail result' { $script:WarnStored.status | Should-Be 'fail' }
    It 'a SARIF warning in a file outside the list and an NU warning line of the build output give pass' {
      $script:Other.Result.Status | Should-Be 'pass'
      $script:Other.Result.Problems.Count | Should-Be 0
    }
    It 'an MSB error line of a failed build gives fail with that line' {
      $script:Msb.Result.Status | Should-Be 'fail'
      @($script:Msb.Result.Problems | Where-Object { $_ -like '*error MSB4018*' }).Count | Should-Be 1
    }
    It 'a failed build reports the SARIF error of a file outside the list and the warning of a listed file' {
      $script:Failed.Result.Problems | Should-ContainCollection 'backend/App/Z.cs(9,5): error CS0103: Message of CS0103'
      $script:Failed.Result.Problems | Should-ContainCollection 'backend/App/A.cs(3,5): warning CS0219: Message of CS0219'
    }
    It 'a failed build ignores the result of a SARIF file that the build did not write' {
      @($script:Failed.Result.Problems | Where-Object { $_ -like '*Y.cs*' }).Count | Should-Be 0
    }
    It 'a failed build prints every error line before the warnings: the SARIF error and the MSB error, then the listed warning' {
      $problems = $script:Order.Result.Problems
      $warning = [array]::IndexOf($problems, 'backend/App/A.cs(3,5): warning CS0219: Message of CS0219')
      $sarifError = [array]::IndexOf($problems, 'backend/App/Z.cs(9,5): error CS0103: Message of CS0103')
      $msbErrors = @($problems | Where-Object { $_ -like '*error MSB4018*' })
      $msbErrors.Count | Should-Be 1
      $msbError = [array]::IndexOf($problems, $msbErrors[0])
      $sarifError | Should-BeGreaterThanOrEqual 0
      $msbError | Should-BeGreaterThanOrEqual 0
      $sarifError | Should-BeLessThan $warning
      $msbError | Should-BeLessThan $warning
    }
    It '-Always with an empty list and a SARIF warning of an unlisted file gives pass' {
      $script:AlwaysEmpty.Result.Status | Should-Be 'pass'
    }
    It 'a list with only a deleted .cs file and a SARIF warning of an unlisted file gives pass' {
      $script:DeletedOnly.Result.Status | Should-Be 'pass'
    }
    It 'a changed .cs file with a named index argument and a clean build gives pass' { $script:Index.Result.Status | Should-Be 'pass' }
  }

  Context 'nothing to do and the options' {
    BeforeAll {
      $emptyRepo = New-TestRepo 'av-empty'
      $script:Empty = Invoke-Stage $emptyRepo 'backend' @()
      $script:EmptyStored = Read-StoredResult $emptyRepo 'backend' 'verify'
      $script:Always = Invoke-Stage $emptyRepo 'backend' @() @{ Always = $true }
      $composeRepo = New-TestRepo 'av-compose'
      $script:Compose = Invoke-Stage $composeRepo 'backend' @('docker-compose.yml')
      $script:Targets = Invoke-Stage $composeRepo 'backend' @('backend/Gone.targets')
      $artifactsRepo = New-TestRepo 'av-artifacts'
      $script:WithArtifacts = Invoke-Stage $artifactsRepo 'backend' @('backend/App/A.cs') @{ ArtifactsPath = (Join-Path $artifactsRepo 'artifacts/x') }
      $script:WithoutArtifacts = Invoke-Stage $artifactsRepo 'backend' @('backend/App/A.cs')
      $script:NoFormat = Invoke-Stage $artifactsRepo 'backend' @('backend/App/A.cs') @{ NoFormat = $true }
    }
    It 'an empty list without -Always gives none, runs no build, and stores no result' {
      $script:Empty.Result.Status | Should-Be 'none'
      @($script:Empty.Args | Where-Object { $_ -like 'dotnet build*' }).Count | Should-Be 0
      $script:EmptyStored | Should-BeNull
    }
    It 'an empty list with -Always runs the build' {
      @($script:Always.Args | Where-Object { $_ -like 'dotnet build*' }).Count | Should-Be 1
    }
    It 'a list with only docker-compose.yml runs no build' {
      $script:Compose.Result.Status | Should-Be 'none'
      @($script:Compose.Args | Where-Object { $_ -like 'dotnet build*' }).Count | Should-Be 0
    }
    It 'a list with a deleted .targets file runs the build' {
      @($script:Targets.Args | Where-Object { $_ -like 'dotnet build*' }).Count | Should-Be 1
    }
    It '-ArtifactsPath adds --artifacts-path to the build arguments' {
      @($script:WithArtifacts.Args | Where-Object { $_ -like 'dotnet build*--artifacts-path *artifacts*x*' }).Count | Should-Be 1
    }
    It 'a build without -ArtifactsPath has no --artifacts-path argument' {
      @($script:WithoutArtifacts.Args | Where-Object { $_ -like '*--artifacts-path*' }).Count | Should-Be 0
    }
    It '-NoFormat does not call the format script' {
      $script:NoFormat.Format.Count | Should-Be 0
    }
  }

  Context 'the frontend stage' {
    BeforeAll {
      $lintRepo = New-WebRepo 'av-lint' @('frontend')
      New-Item -ItemType Directory -Force (Join-Path $lintRepo 'frontend/node_modules') | Out-Null
      $script:LintFail = Invoke-Stage $lintRepo 'frontend' @('frontend/src/a.ts') @{} @{ FAKE_LINT_OUTPUT = 'src/a.ts 1:1 error no-unused' }
      $script:LintFailStored = Read-StoredResult $lintRepo 'frontend' 'verify'
      $script:LintPass = Invoke-Stage $lintRepo 'frontend' @('frontend/src/a.ts')
      $script:LintOrder = Invoke-Stage $lintRepo 'frontend' @('frontend/src/a.ts') @{} @{ FAKE_LINT_OUTPUT = "/repo/b.ts`n  7:1  error second`n/repo/a.ts`n  3:5  error first" }

      $themeRepo = New-WebRepo 'av-theme' @('frontend', 'keycloak-theme')
      foreach ($project in 'frontend', 'keycloak-theme') { New-Item -ItemType Directory -Force (Join-Path $themeRepo "$project/node_modules") | Out-Null }
      $script:ThemeOnly = Invoke-Stage $themeRepo 'frontend' @('keycloak-theme/src/a.ts')
      $script:ThemeAlways = Invoke-Stage $themeRepo 'frontend' @('keycloak-theme/src/a.ts') @{ Always = $true }

      $missingRepo = New-WebRepo 'av-missing' @('frontend')
      $script:Missing = Invoke-Stage $missingRepo 'frontend' @('frontend/src/a.ts')
      $script:MissingStored = Read-StoredResult $missingRepo 'frontend' 'verify'

      $partialRepo = New-WebRepo 'av-partial' @('frontend', 'keycloak-theme')
      New-Item -ItemType Directory -Force (Join-Path $partialRepo 'frontend/node_modules') | Out-Null
      $script:Partial = Invoke-Stage $partialRepo 'frontend' @('frontend/src/a.ts', 'keycloak-theme/src/a.ts')
    }
    It 'a failed lint gives fail with the Lint failed line and the output' {
      $script:LintFail.Result.Status | Should-Be 'fail'
      $script:LintFail.Result.Problems[0] | Should-Be 'Lint failed (npm run lint in frontend/):'
      $script:LintFail.Result.Problems | Should-ContainCollection 'src/a.ts 1:1 error no-unused'
      $script:LintFailStored.status | Should-Be 'fail'
    }
    It 'a clean lint gives pass' { $script:LintPass.Result.Status | Should-Be 'pass' }
    It 'a failed lint keeps the Lint failed line first and the output lines in their order' {
      $script:LintOrder.Result.Problems | Should-BeCollection @('Lint failed (npm run lint in frontend/):', '/repo/b.ts', '  7:1  error second', '/repo/a.ts', '  3:5  error first')
    }
    It 'a list with only a keycloak-theme file lints only keycloak-theme' {
      $script:ThemeOnly.Log | Should-ContainCollection 'npm run lint @ keycloak-theme'
      $script:ThemeOnly.Log | Should-NotContainCollection 'npm run lint @ frontend'
    }
    It 'a list with only a keycloak-theme file and -Always lints frontend too' {
      $script:ThemeAlways.Log | Should-ContainCollection 'npm run lint @ keycloak-theme'
      $script:ThemeAlways.Log | Should-ContainCollection 'npm run lint @ frontend'
    }
    It 'a project without node_modules gives unverified with its name and stores no result' {
      $script:Missing.Result.Status | Should-Be 'unverified'
      $script:Missing.Result.Missing | Should-BeCollection @('frontend')
      $script:MissingStored | Should-BeNull
    }
    It 'a stage that verified one project returns the project without node_modules in Missing' {
      $script:Partial.Result.Status | Should-Be 'pass'
      $script:Partial.Result.Missing | Should-BeCollection @('keycloak-theme')
    }
  }

  Context 'the mutex' {
    BeforeAll {
      $lockRepo = New-TestRepo 'av-lock'
      Add-Content (Join-Path $lockRepo '.gitignore') 'node_modules/'
      New-Item -ItemType Directory -Force (Join-Path $lockRepo 'frontend/src'), (Join-Path $lockRepo 'frontend/node_modules') | Out-Null
      'export const a = 1;' | Set-Content (Join-Path $lockRepo 'frontend/src/a.ts')
      $second = [TimeSpan]::FromSeconds(1)
      $holder = Start-MutexHolder $lockRepo 'backend'
      try {
        $script:BackendLocked = Invoke-Stage $lockRepo 'backend' @('backend/App/A.cs') @{ LockWait = $second }
        $script:FrontendFree = Invoke-Stage $lockRepo 'frontend' @('frontend/src/a.ts') @{ LockWait = $second }
      } finally { Stop-MutexHolder $holder }
      $script:LockedStored = Read-StoredResult $lockRepo 'backend' 'verify'
      $holder = Start-MutexHolder $lockRepo 'frontend'
      try {
        $script:FrontendLocked = Invoke-Stage $lockRepo 'frontend' @('frontend/src/a.ts') @{ LockWait = $second }
        $script:BackendFree = Invoke-Stage $lockRepo 'backend' @('backend/App/A.cs') @{ LockWait = $second }
      } finally { Stop-MutexHolder $holder }
      $script:FrontendLockedStored = Read-StoredResult $lockRepo 'frontend' 'verify'
    }
    It 'another process holds the backend mutex: the backend stage returns locked and stores nothing' {
      $script:BackendLocked.Result.Status | Should-Be 'locked'
      $script:LockedStored | Should-BeNull
    }
    It 'another process holds the backend mutex: the frontend stage of the same repo returns pass' {
      $script:FrontendFree.Result.Status | Should-Be 'pass'
    }
    It 'another process holds the frontend mutex: the frontend stage returns locked and stores nothing' {
      $script:FrontendLocked.Result.Status | Should-Be 'locked'
      $script:FrontendLockedStored.status | Should-Be 'pass'
    }
    It 'another process holds the frontend mutex: the backend stage returns pass' {
      $script:BackendFree.Result.Status | Should-Be 'pass'
    }
  }
}
