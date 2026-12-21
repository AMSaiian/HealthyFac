#Requires -Version 7
# Deterministic check of run-tests.ps1: the selection of features, the kinds, -Project, and the frontend runs. It builds
# throw-away git repositories and runs the real script with fake dotnet, npm, and npx commands. The fake dotnet and npx log
# every argument line to FAKE_ARGS_LOG; the fake npx also logs HF_TEST_TAGS.
#
# Cases:
# - A mapped backend path runs the integration command of its feature (one --filter-trait); an unmapped path selects every
#   feature; -Kind unit starts no integration command; -Feature; -Project.
# - A frontend path of a feature gives --include and HF_TEST_TAGS; a shared/ path gives neither; a feature without frontend
#   globs starts no command; a keycloak-theme path adds its lint (in the verification stage) and its test; a failed lint stops the run.
# Covers: .claude/run-tests.ps1, .claude/hooks/checkout-helpers.ps1, .claude/format-changed.ps1, .claude/run-area.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/run-helpers.ps1, .claude/plan-sections.ps1, .claude/hooks/area-verification.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'run-tests.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'the backend runs' {
    BeforeAll {
      $mappedRepo = New-TestsRepo 'rt-mapped' @('src/Alpha/a.cs')
      $script:MappedRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Kind', 'integration', '-Changed')
      $script:MappedTree = Get-AreaTreeId $ScriptsDir $mappedRepo 'backend'
      $unmappedRepo = New-TestsRepo 'rt-unmapped' @('src/Other/x.cs')
      $script:UnmappedRun = Invoke-Tests $ScriptsDir $unmappedRepo @('-Area', 'backend', '-Kind', 'integration', '-Changed')
      $script:UnitRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
      $script:UnitFailRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Changed') @{ FAKE_UNIT_FAIL = '1' }
      $script:FeatureRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Kind', 'integration', '-Feature', 'Beta,Alpha')
      $script:ProjectRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Project', 'backend/tests/HealthyFac.Core.UnitTests', '-Filter', '/*/*/*/Sample*')
    }
    It 'a mapped backend path runs the integration command of its feature and prints the Affected run line' {
      $script:MappedRun.Exit | Should-Be 0
      $script:MappedRun.Last | Should-Be "Affected run backend: tree $($script:MappedTree); features Alpha; verification, integration+API command -> 7 passed, 0 failed"
    }
    It 'a mapped path passes --filter-trait of its feature only' {
      @($script:MappedRun.Log | Where-Object { $_ -like 'dotnet test*--filter-trait Feature=Alpha*' }).Count | Should-Be 1
      @($script:MappedRun.Log | Where-Object { $_ -like '*Feature=Beta*' }).Count | Should-Be 0
    }
    It 'an unmapped backend path selects every feature and passes no --filter-trait' {
      $script:UnmappedRun.Exit | Should-Be 0
      $script:UnmappedRun.Last | Should-BeLikeString 'Affected run backend: tree *; features all; *'
      @($script:UnmappedRun.Log | Where-Object { $_ -like '*--filter-trait*' }).Count | Should-Be 0
    }
    It 'an integration command with --filter-trait also passes --ignore-exit-code 8 (a module without a test of the feature exits 8); without a filter it passes none' {
      @($script:MappedRun.Log | Where-Object { $_ -like 'dotnet test*--filter-trait Feature=Alpha*--ignore-exit-code 8*' }).Count | Should-Be 1
      @($script:UnmappedRun.Log | Where-Object { $_ -like '*--ignore-exit-code*' }).Count | Should-Be 0
    }
    It '-Kind unit starts no integration command and no trait filter' {
      $script:UnitRun.Exit | Should-Be 0
      $script:UnitRun.Log | Should-ContainCollection 'dotnet unit'
      $script:UnitRun.Log | Should-NotContainCollection 'dotnet integration'
      @($script:UnitRun.Log | Where-Object { $_ -like '*--filter-trait*' }).Count | Should-Be 0
    }
    It 'a failing unit command starts no integration command' {
      $script:UnitFailRun.Exit | Should-Be 1
      $script:UnitFailRun.Last | Should-Be 'RUN FAILED backend: unit+architecture command failed'
      $script:UnitFailRun.Log | Should-NotContainCollection 'dotnet integration'
    }
    It '-Feature selects the named features, one --filter-trait each' {
      $script:FeatureRun.Exit | Should-Be 0
      $script:FeatureRun.Last | Should-BeLikeString '*features Beta, Alpha;*'
      @($script:FeatureRun.Log | Where-Object { $_ -like '*--filter-trait Feature=Beta*--filter-trait Feature=Alpha*' }).Count | Should-Be 1
    }
    It '-Project runs one project without a build and with the filter' {
      $script:ProjectRun.Exit | Should-Be 0
      @($script:ProjectRun.Log | Where-Object { $_ -like 'dotnet test --project backend/tests/HealthyFac.Core.UnitTests --no-build --filter /*/*/*/Sample*' }).Count | Should-Be 1
    }
  }

  Context 'the frontend runs' {
    BeforeAll {
      $frontendRepo = New-TestsRepo 'rt-frontend' @('frontend/src/app/alpha/x.ts')
      $script:FrontendRun = Invoke-Tests $ScriptsDir $frontendRepo @('-Area', 'frontend', '-Changed')
      $sharedRepo = New-TestsRepo 'rt-shared' @('frontend/src/app/shared/x/y.ts')
      $script:SharedRun = Invoke-Tests $ScriptsDir $sharedRepo @('-Area', 'frontend', '-Changed')
      $mappedRepo = New-TestsRepo 'rt-mapped-frontend' @('src/Alpha/a.cs')
      $script:NoFrontendRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'frontend', '-Feature', 'Beta')
      $script:ThemeRun = Invoke-Tests $ScriptsDir (New-TestsRepo 'rt-theme' @('keycloak-theme/src/x.ts', 'frontend/src/app/alpha/y.ts')) @('-Area', 'frontend', '-Changed')
      $themeFailRepo = New-TestsRepo 'rt-theme-fail' @('keycloak-theme/src/x.ts', 'frontend/src/app/alpha/y.ts')
      $script:ThemeFail = Invoke-Tests $ScriptsDir $themeFailRepo @('-Area', 'frontend', '-Changed') @{ FAKE_NPM_FAIL = 'run lint' }
      $script:ThemeFailResult = Read-StoredResult $themeFailRepo 'frontend' 'affected'
      $script:NoFormatRun = Invoke-Tests $ScriptsDir (New-TestsRepo 'rt-noformat' @('src/Alpha/a.cs')) @('-Area', 'backend', '-Kind', 'unit', '-Changed', '-NoFormat')
      $script:PlainFrontend = Invoke-Tests $ScriptsDir (New-TestsRepo 'rt-theme-none' @('frontend/src/app/alpha/x.ts')) @('-Area', 'frontend', '-Changed')
    }
    It 'a frontend path of a feature gives --include of its folder and HF_TEST_TAGS' {
      $script:FrontendRun.Exit | Should-Be 0
      @($script:FrontendRun.Log | Where-Object { $_ -like 'npx ng test --watch=false --include src/app/alpha @ frontend' }).Count | Should-Be 1
      $script:FrontendRun.Log | Should-ContainCollection 'tags Alpha'
    }
    It 'a frontend shared/ path gives neither --include nor HF_TEST_TAGS' {
      $script:SharedRun.Exit | Should-Be 0
      @($script:SharedRun.Log | Where-Object { $_ -like 'npx ng test --watch=false @ frontend' }).Count | Should-Be 1
      @($script:SharedRun.Log | Where-Object { $_ -like 'tags *' }).Count | Should-Be 0
    }
    It 'a feature without frontend globs starts no frontend command' {
      $script:NoFrontendRun.Exit | Should-Be 0
      @($script:NoFrontendRun.Log | Where-Object { $_ -like 'npx ng test*' }).Count | Should-Be 0
      $script:NoFrontendRun.Last | Should-BeLikeString 'Filtered run frontend: tree *; features Beta; verification, no frontend tests -> 0 passed, 0 failed'
    }
    It 'a changed keycloak-theme path runs npm run lint and npm test in keycloak-theme/ after ng test' {
      $script:ThemeRun.Exit | Should-Be 0
      ($script:ThemeRun.Log -join '|') | Should-BeLikeString '*npm run lint @ keycloak-theme*npx ng test*|npm test @ keycloak-theme*'
      $script:ThemeRun.Last | Should-BeLikeString '*verification, ng test, keycloak-theme test*'
    }
    It 'a failing npm run lint prints the verification line before ng test and stores no pass' {
      $script:ThemeFail.Exit | Should-Be 1
      $script:ThemeFail.Last | Should-BeLikeString 'RUN FAILED frontend: verification failed (* problems)'
      $script:ThemeFail.Log | Should-NotContainCollection 'npx ng test --watch=false --include src/app/alpha @ frontend'
      $script:ThemeFailResult.status | Should-Be 'fail'
    }
    It 'a frontend -Changed run logs npm run lint @ frontend before ng test' {
      ($script:FrontendRun.Log -join '|') | Should-BeLikeString '*npm run lint @ frontend*npx ng test*'
    }
    It 'a backend run starts exactly one dotnet build' {
      @($script:MappedRun.Log | Where-Object { $_ -eq 'dotnet build' }).Count | Should-Be 1
    }
    It 'a run calls the format script with the changed file by default' {
      $script:MappedRun.Log | Should-ContainCollection 'format src/Alpha/a.cs'
    }
    It '-NoFormat calls no format script' {
      $script:NoFormatRun.Exit | Should-Be 0
      @($script:NoFormatRun.Log | Where-Object { $_ -like 'format *' }).Count | Should-Be 0
    }
    It 'a change only under frontend/ runs no keycloak command' {
      $script:PlainFrontend.Exit | Should-Be 0
      @($script:PlainFrontend.Log | Where-Object { $_ -like '*@ keycloak-theme' }).Count | Should-Be 0
    }
  }

  Context 'the run lock' {
    BeforeAll {
      $heldRepo = New-TestsRepo 'rt-lock-held' @('src/Alpha/a.cs', 'frontend/src/app/alpha/x.ts', '.claude/rules/x.md')
      $heldLock = Get-RunLockPath $heldRepo 'backend'
      New-Item -ItemType Directory -Force (Split-Path $heldLock) | Out-Null
      $holder = Start-Process pwsh -ArgumentList '-NoProfile', '-Command', 'Start-Sleep -Seconds 120' -PassThru
      $script:HolderId = $holder.Id
      $heldStream = [IO.File]::Open($heldLock, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
      try {
        $heldBytes = [Text.Encoding]::ASCII.GetBytes("$($holder.Id)")
        $heldStream.Write($heldBytes, 0, $heldBytes.Length)
        $heldStream.Flush()
        $script:HeldRun = Invoke-Tests $ScriptsDir $heldRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
        $script:HeldFrontend = Invoke-Tests $ScriptsDir $heldRepo @('-Area', 'frontend', '-Changed')
        $script:HeldTooling = Invoke-Tests $ScriptsDir $heldRepo @('-Area', 'tooling', '-Changed')
      } finally {
        $heldStream.Dispose()
        Stop-Process -Id $holder.Id -Force -ErrorAction SilentlyContinue
      }
      $script:HeldResult = Read-StoredResult $heldRepo 'backend' 'affected'
      $script:HeldLockExists = Test-Path $heldLock
      $passRepo = New-TestsRepo 'rt-lock-pass' @('src/Alpha/a.cs')
      $null = Invoke-Tests $ScriptsDir $passRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
      $script:PassLockExists = Test-Path (Get-RunLockPath $passRepo 'backend')
      $failRepo = New-TestsRepo 'rt-lock-fail' @('src/Alpha/a.cs')
      $null = Invoke-Tests $ScriptsDir $failRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed') @{ FAKE_UNIT_FAIL = '1' }
      $script:FailLockExists = Test-Path (Get-RunLockPath $failRepo 'backend')
    }
    It 'a run while another run holds the lock of the area prints the active-run line with the holder pid and exits 1' {
      $script:HeldRun.Exit | Should-Be 1
      $script:HeldRun.Last | Should-Be "RUN FAILED backend: another run of backend is active (pid $($script:HolderId))"
    }
    It 'a run while another run holds the lock starts no dotnet build and stores no result' {
      $script:HeldRun.Log | Should-NotContainCollection 'dotnet build'
      $script:HeldResult | Should-BeNull
    }
    It 'a run while another run holds the lock leaves the lock' { $script:HeldLockExists | Should-BeTrue }
    It 'a frontend run passes while the lock of the backend is held' { $script:HeldFrontend.Exit | Should-Be 0 }
    It 'a tooling run passes while the lock of the backend is held' { $script:HeldTooling.Exit | Should-Be 0 }
    It 'the lock of a passed run is gone' { $script:PassLockExists | Should-BeFalse }
    It 'the lock of a failed run is gone' { $script:FailLockExists | Should-BeFalse }
  }
}
