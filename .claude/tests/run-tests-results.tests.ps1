#Requires -Version 7
# Deterministic check of the stored results of run-tests.ps1 and run-area.ps1, of -ShowResults, and of the hook state after a
# run. It builds throw-away git repositories and runs the real scripts with fake dotnet, npm, and npx commands.
#
# Cases:
# - A passing and a failing run store their result (kind, tree, status, last line).
# - -ShowResults prints one line for each stored result: current for the tree of the area now, stale after a change; it
#   works with -Repo . from the root of the checkout.
# - A passing backend run writes the hook state of the backend step; a warning, a named index argument, or a failure writes none.
# Covers: .claude/run-tests.ps1, .claude/hooks/checkout-helpers.ps1, .claude/format-changed.ps1, .claude/run-area.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/run-helpers.ps1, .claude/plan-sections.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'run-tests.ps1 results' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow
    . (Join-Path $ScriptsDir 'hooks/checkout-helpers.ps1')
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'the stored results' {
    BeforeAll {
      $mappedRepo = New-TestsRepo 'rt-mapped' @('src/Alpha/a.cs')
      $mappedRun = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Kind', 'integration', '-Changed')
      $script:MappedTree = Get-AreaTreeId $ScriptsDir $mappedRepo 'backend'
      $script:PassResult = Read-StoredResult $mappedRepo 'backend' 'affected'
      $null = Invoke-Tests $ScriptsDir $mappedRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed') @{ FAKE_UNIT_FAIL = '1' }
      $script:FailResult = Read-StoredResult $mappedRepo 'backend' 'affected'

      $fullRepo = New-TestsRepo 'rt-full' @('src/Alpha/a.cs')
      $script:FullRun = Invoke-FullRun $ScriptsDir $fullRepo
      $script:FullResult = Read-StoredResult $fullRepo 'backend' 'full'
      $script:FullTree = Get-AreaTreeId $ScriptsDir $fullRepo 'backend'
      $null = Invoke-FullRun $ScriptsDir $fullRepo @{ FAKE_UNIT_FAIL = '1' }
      $script:FullFail = Read-StoredResult $fullRepo 'backend' 'full'

      $script:ShowFresh = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $fullRepo)
      $null = Invoke-FullRun $ScriptsDir $fullRepo
      Add-Content (Join-Path $fullRepo 'src/Alpha/a.cs') '// later edit'
      $script:ShowStale = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $fullRepo)
      Push-Location $fullRepo
      try { $script:ShowRelative = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', '.') } finally { Pop-Location }
    }
    It 'a passing run-tests run stores a pass result with the kind, the tree, and the last line' {
      $script:PassResult | Should-NotBeNull
      $script:PassResult.kind | Should-Be 'Affected run'
      $script:PassResult.status | Should-Be 'pass'
      $script:PassResult.tree | Should-Be $script:MappedTree
      $script:PassResult.line | Should-BeLikeString 'Affected run backend: tree *'
      $script:PassResult.finished | Should-HaveType ([datetime])
    }
    It 'a failing run-tests run stores a fail result with the RUN FAILED line' {
      $script:FailResult | Should-NotBeNull
      $script:FailResult.status | Should-Be 'fail'
      $script:FailResult.line | Should-Be 'RUN FAILED backend: unit+architecture command failed'
    }
    It 'a passing run-area run stores a pass result of the kind Full run' {
      $script:FullRun.Exit | Should-Be 0
      $script:FullResult | Should-NotBeNull
      $script:FullResult.kind | Should-Be 'Full run'
      $script:FullResult.status | Should-Be 'pass'
      $script:FullResult.line | Should-Be @($script:FullRun.Output)[-1]
      $script:FullResult.tree | Should-Be $script:FullTree
    }
    It 'a failing run-area run stores a fail result' {
      $script:FullFail | Should-NotBeNull
      $script:FullFail.status | Should-Be 'fail'
      $script:FullFail.line | Should-Be 'RUN FAILED backend: unit+architecture command failed'
    }
    It '-ShowResults prints one line for each stored result, current for the tree of the area now' {
      $script:ShowFresh.Exit | Should-Be 0
      @($script:ShowFresh.Output | Where-Object { $_ -like 'Full run backend: tree *; fail; current' }).Count | Should-Be 1
    }
    It '-ShowResults marks a result stale after a change of its area' {
      @($script:ShowStale.Output | Where-Object { $_ -like 'Full run backend: tree *; pass; stale' }).Count | Should-Be 1
    }
    It '-ShowResults -Repo . run from the root of the checkout prints the stored results and exits 0' {
      $script:ShowRelative.Exit | Should-Be 0
      @($script:ShowRelative.Output | Where-Object { $_ -like 'Full run backend: tree *; pass; stale' }).Count | Should-Be 1
    }
  }

  Context 'the hook state after a run' {
    BeforeAll {
      $stateRepo = New-StateRepo 'rt-state'
      $script:StateRun = Invoke-Tests $ScriptsDir $stateRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
      $statePath = Join-Path $stateRepo '.git/claude-verify-backend-tree.txt'
      $script:StateExists = Test-Path $statePath
      $script:StateTree = if ($script:StateExists) { (Get-Content $statePath -Raw).Trim() } else { '' }
      $script:StateRepoTree = Get-TreeId -Repo $stateRepo

      $stateFullRepo = New-StateRepo 'rt-state-full'
      $null = Invoke-FullRun $ScriptsDir $stateFullRepo
      $fullStatePath = Join-Path $stateFullRepo '.git/claude-verify-backend-tree.txt'
      $script:FullStateExists = Test-Path $fullStatePath
      $script:FullStateTree = if ($script:FullStateExists) { (Get-Content $fullStatePath -Raw).Trim() } else { '' }
      $script:FullStateRepoTree = Get-TreeId -Repo $stateFullRepo

      $warnRepo = New-StateRepo 'rt-state-warn'
      $script:WarnRun = Invoke-Tests $ScriptsDir $warnRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed') @{ FAKE_BUILD_WARN = $warnRepo }
      $script:WarnResult = Read-StoredResult $warnRepo 'backend' 'affected'
      $script:WarnStateExists = Test-Path (Join-Path $warnRepo '.git/claude-verify-backend-tree.txt')

      $namedRepo = New-StateRepo 'rt-state-named'
      Add-Content (Join-Path $namedRepo 'backend/App/A.cs') 'class B { int F(int[] list) => list[index: 0]; }'
      $script:NamedRun = Invoke-Tests $ScriptsDir $namedRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
      $script:NamedResult = Read-StoredResult $namedRepo 'backend' 'affected'
      $script:NamedStateExists = Test-Path (Join-Path $namedRepo '.git/claude-verify-backend-tree.txt')

      $stateFailRepo = New-StateRepo 'rt-state-fail'
      $null = Invoke-Tests $ScriptsDir $stateFailRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed') @{ FAKE_UNIT_FAIL = '1' }
      $script:FailStateExists = Test-Path (Join-Path $stateFailRepo '.git/claude-verify-backend-tree.txt')
    }
    It 'a passing backend run-tests run writes the hook state of the backend step with the current tree' {
      $script:StateRun.Exit | Should-Be 0
      $script:StateExists | Should-BeTrue
      $script:StateTree | Should-Be $script:StateRepoTree
    }
    It 'a passing run-area backend run writes the hook state too' {
      $script:FullStateExists | Should-BeTrue
      $script:FullStateTree | Should-Be $script:FullStateRepoTree
    }
    It 'a SARIF warning in a changed file prints Hook check: and writes no state; the run result stays pass' {
      $script:WarnRun.Exit | Should-Be 0
      @($script:WarnRun.Output | Where-Object { $_ -like 'Hook check: backend/App/A.cs(3,5): warning CS0219:*' }).Count | Should-Be 1
      $script:WarnStateExists | Should-BeFalse
      $script:WarnResult.status | Should-Be 'pass'
      $script:WarnRun.Last | Should-BeLikeString 'Affected run backend:*'
    }
    It 'a named index argument in a changed file prints Hook check: and writes no backend state; the run result stays pass' {
      $script:NamedRun.Exit | Should-Be 0
      @($script:NamedRun.Output | Where-Object { $_ -like 'Hook check: backend/App/A.cs(*): error NAMED_INDEX:*' }).Count | Should-Be 1
      $script:NamedStateExists | Should-BeFalse
      $script:NamedResult.status | Should-Be 'pass'
      $script:NamedRun.Last | Should-BeLikeString 'Affected run backend:*'
    }
    It 'a failing run writes no hook state' { $script:FailStateExists | Should-BeFalse }
  }

  Context 'the filtered runs' {
    BeforeAll {
      $filteredRepo = New-TestsRepo 'rt-filtered' @('src/Alpha/a.cs')
      $null = Invoke-Tests $ScriptsDir $filteredRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
      $resultPath = Join-Path (git -C $filteredRepo rev-parse --absolute-git-dir) 'claude-runs/result-backend-affected.json'
      $script:AffectedBefore = [IO.File]::ReadAllText($resultPath)
      $script:FeatureRun = Invoke-Tests $ScriptsDir $filteredRepo @('-Area', 'backend', '-Kind', 'unit', '-Feature', 'Alpha')
      $script:FeatureResult = Read-StoredResult $filteredRepo 'backend' 'filtered'
      $script:ProjectRun = Invoke-Tests $ScriptsDir $filteredRepo @('-Area', 'backend', '-Project', 'backend/tests/HealthyFac.Core.UnitTests')
      $script:AffectedAfter = [IO.File]::ReadAllText($resultPath)
      $script:FilteredFail = Invoke-Tests $ScriptsDir $filteredRepo @('-Area', 'backend', '-Kind', 'unit', '-Feature', 'Alpha') @{ FAKE_UNIT_FAIL = '1' }
      $script:FailedResult = Read-StoredResult $filteredRepo 'backend' 'filtered'
      $script:Show = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $filteredRepo)
    }
    It 'a -Feature run ends with a Filtered run line' {
      $script:FeatureRun.Exit | Should-Be 0
      $script:FeatureRun.Last | Should-BeLikeString 'Filtered run backend: tree *; features Alpha;*'
    }
    It 'a -Project run ends with a Filtered run line' {
      $script:ProjectRun.Exit | Should-Be 0
      $script:ProjectRun.Last | Should-BeLikeString 'Filtered run backend: tree *; features project backend/tests/HealthyFac.Core.UnitTests;*'
    }
    It 'a -Feature run stores result-backend-filtered.json with the kind Filtered run' {
      $script:FeatureResult | Should-NotBeNull
      $script:FeatureResult.kind | Should-Be 'Filtered run'
    }
    It 'a filtered run leaves an existing result-backend-affected.json byte-equal' {
      $script:AffectedAfter | Should-Be $script:AffectedBefore
    }
    It 'a failing filtered run stores a fail result of the kind Filtered run' {
      $script:FilteredFail.Last | Should-Be 'RUN FAILED backend: unit+architecture command failed'
      $script:FailedResult.kind | Should-Be 'Filtered run'
      $script:FailedResult.status | Should-Be 'fail'
    }
    It '-ShowResults prints a Filtered run line for the current tree' {
      @($script:Show.Output | Where-Object { $_ -like 'Filtered run backend: tree *; fail; current' }).Count | Should-Be 1
    }
  }

  Context 'the run needs with -Folder' {
    BeforeAll {
      $needRepo = New-StateRepo 'rt-needs'
      $lastFolder = Join-Path $TestDrive 'needs-last'
      New-Item -ItemType Directory -Force $lastFolder | Out-Null
      Set-Content (Join-Path $lastFolder 'plan.md') @('Cycle: 1', '', '### Cycle 1', '', '- [ ] Step 1: Change it.', '')
      $earlierFolder = Join-Path $TestDrive 'needs-earlier'
      New-Item -ItemType Directory -Force $earlierFolder | Out-Null
      Set-Content (Join-Path $earlierFolder 'plan.md') @('Cycle: 1', '', '### Cycle 1', '', '- [ ] Step 1: Change it.', '', '### Cycle 2', '', '- [ ] Step 2: More.', '')
      $baseFolder = Join-Path $TestDrive 'needs-base'
      New-Item -ItemType Directory -Force $baseFolder | Out-Null
      Set-Content (Join-Path $baseFolder 'plan.md') @('Cycle: 1', 'Base: 0123456789abcdef0123456789abcdef01234567', '', '### Cycle 1', '', '- [ ] Step 1: Change it.', '')
      $script:LastNoRun = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $needRepo, '-Folder', $lastFolder, '-Base', 'base')
      $script:EarlierNoRun = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $needRepo, '-Folder', $earlierFolder, '-Base', 'base')
      $script:WithBase = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $needRepo, '-Folder', $baseFolder, '-Base', 'base')
      $script:NoFolder = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $needRepo)
      $null = Invoke-Tests $ScriptsDir $needRepo @('-Area', 'backend', '-Kind', 'unit', '-Changed')
      $script:EarlierDone = Invoke-Script $ScriptsDir 'run-tests.ps1' @('-ShowResults', '-Repo', $needRepo, '-Folder', $earlierFolder, '-Base', 'base')
    }
    It 'an unchanged area prints its line with needs no run' {
      @($script:LastNoRun.Output | Where-Object { $_ -eq 'frontend: unchanged; needs no run; satisfied' }).Count | Should-Be 1
    }
    It 'the last cycle with a changed backend area without its run prints missing with the run-area command' {
      @($script:LastNoRun.Output | Where-Object { $_ -eq 'backend: changed; needs a full run; missing; run: pwsh .claude/run-area.ps1 -Area backend' }).Count | Should-Be 1
    }
    It 'an earlier cycle with a changed backend area without its run prints missing with the run-tests command' {
      @($script:EarlierNoRun.Output | Where-Object { $_ -eq 'backend: changed; needs an affected run; missing; run: pwsh .claude/run-tests.ps1 -Area backend -Changed' }).Count | Should-Be 1
    }
    It 'a changed area with its run prints satisfied' {
      @($script:EarlierDone.Output | Where-Object { $_ -eq 'backend: changed; needs an affected run; satisfied' }).Count | Should-Be 1
    }
    It 'a plan with a Base: line gives the base SHA in the command' {
      @($script:WithBase.Output | Where-Object { $_ -eq 'backend: changed; needs a full run; missing; run: pwsh .claude/run-area.ps1 -Area backend -Base 0123456789abcdef0123456789abcdef01234567' }).Count | Should-Be 1
    }
    It 'without -Folder the output has no area line' {
      @($script:NoFolder.Output | Where-Object { $_ -match '; needs ' }).Count | Should-Be 0
    }
  }
}