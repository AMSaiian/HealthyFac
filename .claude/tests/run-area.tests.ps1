#Requires -Version 7
# Deterministic check of run-area.ps1 (without its lock). It builds throw-away git repositories and runs the real script with
# fake dotnet, npm, and npx commands and a fake format script.
#
# Cases:
# - The backend order (format, build, unit, integration) and the Full run line with the tree after the format step; a SARIF
#   warning, a failing build, a failing unit command, a step that throws, and a change during the run fail it.
# - A path added only to the shared frontend path list changes the tree ID and the files of the run.
# - The frontend commands with and without a keycloak-theme change, a missing node_modules, -NoFormat, and a held lock.
# Covers: .claude/run-area.ps1, .claude/hooks/checkout-helpers.ps1, .claude/format-changed.ps1, .claude/tree-id.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/run-helpers.ps1, .claude/hooks/area-verification.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'run-area.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'the backend run' {
    BeforeAll {
      $areaRepo = New-AreaRepo 'ra-backend'
      $script:BackendRun = Invoke-Area $ScriptsDir $areaRepo 'backend'
      $script:BackendTreeAfter = Get-AreaTreeId $ScriptsDir $areaRepo 'backend'

      $script:UnitFail = Invoke-Area $ScriptsDir (New-AreaRepo 'ra-unit-fail') 'backend' @{ FAKE_UNIT_FAIL = '1' }

      $warnRepo = New-AreaRepo 'ra-warn' @{ BackendFile = $true }
      $script:WarnRun = Invoke-Area $ScriptsDir $warnRepo 'backend' @{ FAKE_BUILD_WARN = $warnRepo }
      $script:WarnResult = Read-StoredResult $warnRepo 'backend' 'full'

      $script:NoFormatRepo = New-AreaRepo 'ra-noformat'
      $script:NoFormatContentBefore = Get-Content -Raw (Join-Path $script:NoFormatRepo 'src/a.cs')
      $script:NoFormatRun = Invoke-Area $ScriptsDir $script:NoFormatRepo 'backend' @{} @('-NoFormat')
      $script:NoFormatContentAfter = Get-Content -Raw (Join-Path $script:NoFormatRepo 'src/a.cs')

      $buildRepo = New-AreaRepo 'ra-build-fail'
      $script:BuildFail = Invoke-Area $ScriptsDir $buildRepo 'backend' @{ FAKE_BUILD_FAIL = $buildRepo }

      $staleRepo = New-AreaRepo 'ra-build-stale'
      $staleFolder = Join-Path $staleRepo 'backend/Old/obj/Debug'
      New-Item -ItemType Directory -Force $staleFolder | Out-Null
      $staleUri = 'file:///' + $staleRepo.Replace('\', '/') + '/backend/Old/B.cs'
      @{ version = '2.1.0'; runs = @(@{ results = @(@{ ruleId = 'CS0246'; level = 'error'; message = @{ text = 'An old error' }
                locations = @(@{ physicalLocation = @{ artifactLocation = @{ uri = $staleUri }; region = @{ startLine = 3; startColumn = 4 } } }) }) }) } |
        ConvertTo-Json -Depth 10 | Set-Content (Join-Path $staleFolder 'Old.sarif')
      (Get-Item (Join-Path $staleFolder 'Old.sarif')).LastWriteTimeUtc = [DateTime]::UtcNow.AddHours(-1)
      $script:StaleFail = Invoke-Area $ScriptsDir $staleRepo 'backend' @{ FAKE_BUILD_FAIL = $staleRepo }

      $touchRepo = New-AreaRepo 'ra-touch'
      $script:TouchRun = Invoke-Area $ScriptsDir $touchRepo 'backend' @{ FAKE_TOUCH = (Join-Path $touchRepo 'src/a.cs') }

      $throwingFormat = Join-Path $TestDrive 'fake-throwing-format.ps1'
      Set-Content $throwingFormat @('param([string]$Repo, [string[]]$Files)', 'throw ''the sample format failure''')
      $throwRepo = New-AreaRepo 'ra-throw'
      try {
        $env:FAKE_LOG = Join-Path $TestDrive 'ra-throw.log'
        $script:ThrowRun = Invoke-Script $ScriptsDir 'run-area.ps1' @('-Area', 'backend', '-Repo', $throwRepo, '-Base', 'base', '-FormatScript', $throwingFormat)
      } finally {
        Remove-Item Env:FAKE_LOG -ErrorAction SilentlyContinue
      }

      $asciiRepo = New-AreaRepo 'ra-non-ascii'
      [IO.File]::WriteAllText((Join-Path $asciiRepo "src/$([char]0x00DC)ber.cs"), 'class Uber {}')
      $script:AsciiRun = Invoke-Area $ScriptsDir $asciiRepo 'backend'
    }
    It 'a backend run passes with the Full run line of the tree after the format step' {
      $script:BackendRun.Exit | Should-Be 0
      $script:BackendRun.Last | Should-Be "Full run backend: tree $($script:BackendTreeAfter); verification, unit+architecture command, integration+API command -> 5 and 7 passed, 0 failed"
    }
    It 'a backend run formats the changed backend files first, then runs the build, the unit, and the integration command' {
      ($script:BackendRun.Log -join '|') | Should-Be 'format src/a.cs,src/b.cs|dotnet build|dotnet unit|dotnet integration'
    }
    It 'a backend run starts exactly one dotnet build' {
      @($script:BackendRun.Log | Where-Object { $_ -eq 'dotnet build' }).Count | Should-Be 1
    }
    It 'a SARIF warning in a changed file prints the typed line, ends with the verification line, and starts no test command' {
      $script:WarnRun.Exit | Should-Be 1
      $script:WarnRun.Output | Should-ContainCollection 'backend/App/A.cs(3,5): warning CS0219: The variable is assigned but never used'
      $script:WarnRun.Last | Should-Be 'RUN FAILED backend: verification failed (1 problems)'
      $script:WarnRun.Log | Should-ContainCollection 'dotnet build'
      $script:WarnRun.Log | Should-NotContainCollection 'dotnet unit'
      $script:WarnResult.status | Should-Be 'fail'
      @($script:WarnRun.Output | Where-Object { $_ -like 'Hook check:*' }).Count | Should-Be 0
    }
    It '-NoFormat starts no format step, changes no file, and runs the tests' {
      $script:NoFormatRun.Exit | Should-Be 0
      @($script:NoFormatRun.Log | Where-Object { $_ -like 'format *' }).Count | Should-Be 0
      $script:NoFormatRun.Log | Should-ContainCollection 'dotnet unit'
      $script:NoFormatContentAfter | Should-Be $script:NoFormatContentBefore
    }
    It 'a failing unit command fails the run, names the failing test, and runs no integration command' {
      $script:UnitFail.Exit | Should-Be 1
      $script:UnitFail.Last | Should-Be 'RUN FAILED backend: unit+architecture command failed'
      @($script:UnitFail.Output -match 'failed SampleTests\.Unit_Fails').Count | Should-BeGreaterThanOrEqual 1
      $script:UnitFail.Log | Should-NotContainCollection 'dotnet integration'
    }
    It 'a failing build prints its SARIF errors as typed lines before the RUN FAILED line' {
      $script:BuildFail.Exit | Should-Be 1
      $script:BuildFail.Last | Should-Be 'RUN FAILED backend: verification failed (1 problems)'
      $script:BuildFail.Output | Should-ContainCollection 'backend/App/A.cs(7,9): error CS0103: The name x does not exist'
      $script:BuildFail.Log | Should-NotContainCollection 'dotnet unit'
      $script:BuildFail.Log | Should-ContainCollection 'dotnet build'
    }
    It 'a failing build does not print the results of an old SARIF file' {
      $script:StaleFail.Exit | Should-Be 1
      $script:StaleFail.Output | Should-ContainCollection 'backend/App/A.cs(7,9): error CS0103: The name x does not exist'
      @($script:StaleFail.Output -match 'An old error').Count | Should-Be 0
    }
    It 'a file change during the tests fails the run' {
      $script:TouchRun.Exit | Should-Be 1
      $script:TouchRun.Last | Should-Be 'RUN FAILED backend: the tree changed during the run'
    }
    It 'a step that throws ends the run with a RUN FAILED line' {
      $script:ThrowRun.Exit | Should-Be 1
      @($script:ThrowRun.Output)[-1] | Should-Be 'RUN FAILED backend: the sample format failure'
    }
    It 'a changed file with a non-ASCII name reaches the format script' {
      $script:AsciiRun.Exit | Should-Be 0
      ($script:AsciiRun.Log | Where-Object { $_ -like 'format *' }) | Should-MatchString "src/$([char]0x00DC)ber\.cs"
    }
  }

  Context 'a path in the shared frontend path list' {
    BeforeAll {
      $sharedScripts = Join-Path $TestDrive 'shared-area-scripts'
      New-Item -ItemType Directory -Force (Join-Path $sharedScripts 'hooks') | Out-Null
      foreach ($script in 'run-area.ps1', 'run-helpers.ps1', 'tree-id.ps1') { Copy-Item (Join-Path $ScriptsDir $script) $sharedScripts }
      $sharedHelpers = (Get-Content (Join-Path $ScriptsDir 'hooks/checkout-helpers.ps1') -Raw).Replace("'keycloak-theme'", "'keycloak-theme', 'extra-front'")
      Set-Content (Join-Path $sharedScripts 'hooks/checkout-helpers.ps1') $sharedHelpers -NoNewline
      Copy-Item (Join-Path $ScriptsDir 'hooks/area-verification.ps1') (Join-Path $sharedScripts 'hooks')
      $sharedRepo = New-AreaRepo 'ra-shared-paths'
      $script:SharedTreeBefore = (& pwsh -NoProfile -File (Join-Path $sharedScripts 'tree-id.ps1') -Repo $sharedRepo -Area frontend 2>&1) -join ''
      New-Item -ItemType Directory -Force (Join-Path $sharedRepo 'extra-front/node_modules') | Out-Null
      Set-Content (Join-Path $sharedRepo 'extra-front/e.ts') 'export const e = 1;'
      $script:SharedTreeAfter = (& pwsh -NoProfile -File (Join-Path $sharedScripts 'tree-id.ps1') -Repo $sharedRepo -Area frontend 2>&1) -join ''
      $sharedLog = Join-Path $TestDrive 'ra-shared.log'
      New-Item -ItemType File $sharedLog | Out-Null
      try {
        $env:FAKE_LOG = $sharedLog
        $sharedOutput = & pwsh -NoProfile -File (Join-Path $sharedScripts 'run-area.ps1') -Area frontend -Repo $sharedRepo -Base base -FormatScript (Get-AreaFormatScript) 2>&1
      } finally {
        Remove-Item Env:FAKE_LOG -ErrorAction SilentlyContinue
      }
      $script:SharedLog = @(Get-Content $sharedLog)
      $script:SharedTreeRun = (& pwsh -NoProfile -File (Join-Path $sharedScripts 'tree-id.ps1') -Repo $sharedRepo -Area frontend 2>&1) -join ''
      $script:SharedLast = "$(@($sharedOutput)[-1])"
    }
    It 'a path added only to the shared frontend path list changes the tree ID and the files of the run' {
      $script:SharedTreeBefore | Should-NotBe $script:SharedTreeAfter
      $script:SharedLog | Should-ContainCollection 'format extra-front/e.ts,frontend/app.ts'
      $script:SharedLast | Should-Be "Full run frontend: tree $($script:SharedTreeRun); verification, ng build, ng test -> 3 passed, 0 failed"
    }
  }

  Context 'the frontend run' {
    BeforeAll {
      $script:FrontendRun = Invoke-Area $ScriptsDir (New-AreaRepo 'ra-frontend') 'frontend'
      $script:FrontendCommands = @($script:FrontendRun.Log | Where-Object { $_ -notlike 'format *' })
      $script:ThemeRun = Invoke-Area $ScriptsDir (New-AreaRepo 'ra-theme' @{ ThemeChange = $true }) 'frontend'
      $script:ThemeCommands = @($script:ThemeRun.Log | Where-Object { $_ -notlike 'format *' })
      $script:MissingRun = Invoke-Area $ScriptsDir (New-AreaRepo 'ra-no-modules' @{ NoNodeModules = $true }) 'frontend'
    }
    It 'a frontend run without a keycloak-theme change lints through the stage, then runs ng build and ng test' {
      $script:FrontendRun.Exit | Should-Be 0
      $script:FrontendRun.Last | Should-MatchString '^Full run frontend: tree [0-9a-f]{40}; verification, ng build, ng test -> 3 passed, 0 failed$'
      ($script:FrontendCommands -join '|') | Should-Be 'npm run lint @ frontend|npx ng build @ frontend|npx ng test --watch=false @ frontend'
    }
    It 'a frontend run with a keycloak-theme change also lints and tests keycloak-theme' {
      $script:ThemeRun.Exit | Should-Be 0
      $script:ThemeRun.Last | Should-MatchString '^Full run frontend: tree [0-9a-f]{40}; verification, ng build, ng test, keycloak-theme test -> 3 and 2 passed, 0 failed$'
      ($script:ThemeCommands -join '|') | Should-Be 'npm run lint @ frontend|npm run lint @ keycloak-theme|npx ng build @ frontend|npx ng test --watch=false @ frontend|npm test @ keycloak-theme'
    }
    It 'a frontend run without frontend/node_modules ends with the missing line' {
      $script:MissingRun.Exit | Should-Be 1
      $script:MissingRun.Last | Should-Be 'RUN FAILED frontend: frontend/node_modules is missing (npm ci)'
    }
  }
}
