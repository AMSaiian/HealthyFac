#Requires -Version 7
# Cases of the tooling run (run-tests.ps1 -Area tooling -Changed) with Pester test files: the selection by the
# `# Covers:` line, one process for each selected file, the failure line, and a repo that stays unchanged.
# Covers: .claude/run-tests.ps1, .claude/run-area.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/run-pester.ps1, .claude/tests/test-helpers.ps1, .claude/tests/covers-convention.tests.ps1, .claude/run-helpers.ps1, .claude/plan-sections.ps1, .claude/hooks/area-verification.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

BeforeDiscovery {
  $script:ConventionPaths = @(@{ Path = "scripts/verify-stack.ps1" }, @{ Path = ".claude/hooks/verify-changed.ps1" }, @{ Path = "scripts/tests/verify-slots.tests.ps1" })
}

Describe 'tooling-run' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
    $script:RunTests = Join-Path $ScriptsDir 'run-tests.ps1'
    $script:OldFakeLog = $env:FAKE_LOG
    $script:FakeLog = Join-Path $TestDrive 'fake.log'
    $env:FAKE_LOG = $script:FakeLog

    function Invoke-ToolRepoRun([string] $Repo) {
      $env:FAKE_LOG = $script:FakeLog
      Set-Content -LiteralPath $script:FakeLog -Value @()
      $run = Invoke-TestScript $script:RunTests @('-Area', 'tooling', '-Changed', '-Repo', $Repo, '-Base', 'base')
      [pscustomobject]@{ Output = $run.Output; Exit = $run.Exit; Log = @(Get-Content -LiteralPath $script:FakeLog | Where-Object { $_ }) }
    }

    $script:Pass = '1 | Should-Be 1'
    $script:Samples = @{
      'a.tests.ps1' = @{ Covers = '.claude/a.ps1'; Test = 'runs a'; Check = $script:Pass }
      'b.tests.ps1' = @{ Covers = '.claude/b.ps1'; Test = 'runs b'; Check = $script:Pass }
      'g.tests.ps1' = @{ Covers = '.claude/**/*.md'; Test = 'runs g'; Check = $script:Pass }
    }
  }

  AfterAll {
    if ($null -eq $script:OldFakeLog) { Remove-Item Env:FAKE_LOG -ErrorAction SilentlyContinue } else { $env:FAKE_LOG = $script:OldFakeLog }
  }

  Context 'a changed script' {
    BeforeAll {
      $repo = New-ToolingRepo 'script' @('.claude/a.ps1') $script:Samples
      $script:Result = Invoke-ToolRepoRun $repo
    }
    It 'selects the file whose Covers line names it' { @($script:Result.Log | Where-Object { $_ -match '^a\.tests\.ps1 ' }).Count | Should-Be 1 }
    It 'selects no other file' { @($script:Result.Log | Where-Object { $_ -notmatch '^a\.tests\.ps1 ' }).Count | Should-Be 0 }
  }

  Context 'a changed test file' {
    BeforeAll {
      $repo = New-ToolingRepo 'testfile' @('.claude/tests/b.tests.ps1') $script:Samples
      $script:Result = Invoke-ToolRepoRun $repo
    }
    It 'selects itself' { @($script:Result.Log | Where-Object { $_ -match '^b\.tests\.ps1 ' }).Count | Should-Be 1 }
  }

  Context 'a changed test file without a Covers line' {
    BeforeAll {
      $repo = New-ToolingRepo 'nocovers' @('.claude/tests/n.tests.ps1') @{}
      $script:Result = Invoke-ToolRepoRun $repo
      $script:Suites = @(Get-ToolSuites $repo @('.claude/tests/n.tests.ps1'))
    }
    It 'is selected by its own path, so the runner reports it' { ($script:Suites -join ',') | Should-Be '.claude/tests/n.tests.ps1' }
    It 'fails the tooling run with RUN FAILED and the file name' {
      $script:Result.Exit | Should-Be 1
      $script:Result.Output[-1] | Should-BeLikeString 'RUN FAILED tooling: n.tests.ps1 - *'
    }
  }

  Context 'a Covers glob' {
    BeforeAll {
      $repo = New-ToolingRepo 'glob' @('.claude/rules/x.md') $script:Samples
      $script:Result = Invoke-ToolRepoRun $repo
    }
    It 'selects its file for a changed rule file' { @($script:Result.Log | Where-Object { $_ -match '^g\.tests\.ps1 ' }).Count | Should-Be 1 }
  }

  Context 'a change that no Covers line matches' {
    BeforeAll {
      $repo = New-ToolingRepo 'none' @('.claude/other.txt') $script:Samples
      $script:Result = Invoke-ToolRepoRun $repo
      $script:Tree = (Invoke-TestScript (Join-Path $ScriptsDir 'tree-id.ps1') @('-Repo', $repo, '-Area', 'tooling')).Output[-1].Trim()
    }
    It 'prints the last line with suites none' {
      $script:Result.Output[-1] | Should-Be "Affected run tooling: tree $($script:Tree); suites none -> passed"
    }
  }

  Context 'two selected files' {
    BeforeAll {
      $samples = @{
        'a.tests.ps1' = @{ Covers = '.claude/shared.ps1'; Test = 'runs a'; Check = $script:Pass }
        'b.tests.ps1' = @{ Covers = '.claude/shared.ps1'; Test = 'runs b'; Check = $script:Pass }
      }
      $repo = New-ToolingRepo 'two' @('.claude/shared.ps1') $samples
      $script:Result = Invoke-ToolRepoRun $repo
    }
    It 'run in two processes' {
      @($script:Result.Log | ForEach-Object { ($_ -split ' ')[1] } | Sort-Object -Unique).Count | Should-Be 2
    }
  }

  Context 'a failing Pester file' {
    BeforeAll {
      $samples = @{ 'fail.tests.ps1' = @{ Covers = '.claude/f.ps1'; Test = 'breaks'; Check = '1 | Should-Be 2' } }
      $repo = New-ToolingRepo 'failing' @('.claude/f.ps1') $samples
      $script:Result = Invoke-ToolRepoRun $repo
    }
    It 'prints RUN FAILED with the file name and the first FAIL line' {
      $script:Result.Output[-1] | Should-MatchString '^RUN FAILED tooling: fail\.tests\.ps1 - FAIL .*breaks'
    }
  }

  Context 'the repo state' {
    BeforeAll {
      $repo = New-ToolingRepo 'state' @('.claude/a.ps1') $script:Samples
      $script:Before = (git -C $repo status --porcelain) -join "`n"
      $null = Invoke-ToolRepoRun $repo
      $script:After = (git -C $repo status --porcelain) -join "`n"
    }
    It 'is equal before and after the run' { $script:After | Should-Be $script:Before }
  }

  Context 'run-area.ps1 -Area tooling' {
    BeforeAll {
      $script:RulesRun = Invoke-Area $ScriptsDir (New-ToolingRepo 'ra-tooling-rules' @('.claude/rules/sample.md')) 'tooling'
      $script:BackendOnlyRun = Invoke-Area $ScriptsDir (New-ToolingRepo 'ra-tooling-backend' @('src/b.cs')) 'tooling'
      $script:NoSuiteRun = Invoke-Area $ScriptsDir (New-ToolingRepo 'ra-tooling-none' @('.claude/commands/note.txt')) 'tooling'
      $script:SuiteFail = Invoke-Area $ScriptsDir (New-ToolingRepo 'ra-tooling-fail' @('.claude/hooks/verify-changed.ps1')) 'tooling' @{ FAKE_SUITE_FAIL = 'verify-changed-skips.tests.ps1' }
    }
    It 'a tooling run starts no format step and no build, only the matching suite' {
      ($script:RulesRun.Log -join '|') | Should-Be 'suite rules.tests.ps1'
    }
    It 'a changed backend file runs no tool suite' {
      $script:BackendOnlyRun.Exit | Should-Be 0
      $script:BackendOnlyRun.Last | Should-BeLikeString 'Full run tooling: tree *; suites none -> passed'
      $script:BackendOnlyRun.Log.Count | Should-Be 0
    }
    It 'a tooling run with no matching pattern runs no suite and says suites none' {
      $script:NoSuiteRun.Exit | Should-Be 0
      $script:NoSuiteRun.Last | Should-BeLikeString 'Full run tooling: tree *; suites none -> passed'
      $script:NoSuiteRun.Log.Count | Should-Be 0
    }
    It 'a failing suite prints RUN FAILED tooling with the suite and its first FAIL line' {
      $script:SuiteFail.Exit | Should-Be 1
      $script:SuiteFail.Last | Should-MatchString '^RUN FAILED tooling: verify-changed-skips\.tests\.ps1 - FAIL .*a sample check$'
    }
  }

  Context 'run-tests.ps1 -Area tooling' {
    BeforeAll {
      $toolRepo = New-ToolingRepo 'rt-tooling' @('.claude/rules/sample.md')
      $script:ToolRun = Invoke-Tests $ScriptsDir $toolRepo @('-Area', 'tooling', '-Changed')
      $script:ToolTree = Get-AreaTreeId $ScriptsDir $toolRepo 'tooling'
      $script:ToolResult = Read-StoredResult $toolRepo 'tooling' 'affected'
      $script:ToolFail = Invoke-Tests $ScriptsDir (New-ToolingRepo 'rt-tooling-fail' @('.claude/hooks/verify-changed.ps1')) @('-Area', 'tooling', '-Changed') @{ FAKE_SUITE_FAIL = 'verify-changed-skips.tests.ps1' }
    }
    It 'a tooling run stores its result' {
      $script:ToolRun.Exit | Should-Be 0
      $script:ToolRun.Last | Should-Be "Affected run tooling: tree $($script:ToolTree); suites rules.tests.ps1 -> passed"
      $script:ToolResult.status | Should-Be 'pass'
      $script:ToolResult.tree | Should-Be $script:ToolTree
    }
    It 'a failing tool suite prints RUN FAILED tooling with the suite and its first FAIL line' {
      $script:ToolFail.Exit | Should-Be 1
      $script:ToolFail.Last | Should-MatchString '^RUN FAILED tooling: verify-changed-skips\.tests\.ps1 - FAIL .*a sample check$'
    }
  }

  Context 'the selection by the Covers lines' {
    BeforeAll {
      $script:AreaRun = Invoke-Area $ScriptsDir (New-ToolingRepo 'cv-run-area' @('.claude/run-area.ps1')) 'tooling'
      $script:HelperRun = Invoke-Area $ScriptsDir (New-ToolingRepo 'cv-helper' @('.claude/hooks/checkout-helpers.ps1')) 'tooling'
    }
    It 'a change of .claude/run-area.ps1 selects the tests of run-area.ps1 and not the tests of commit-cycle.ps1' {
      ($script:AreaRun.Log -join '|') | Should-Be 'suite run-area.tests.ps1'
    }
    It 'a change of .claude/hooks/checkout-helpers.ps1 selects each test file whose Covers line names it' {
      (($script:HelperRun.Log | Sort-Object) -join '|') | Should-Be 'suite commit-cycle.tests.ps1|suite run-area.tests.ps1|suite verify-changed-skips.tests.ps1'
    }
  }

  Context 'the convention test file on the real repo' {
    BeforeAll {
      $script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
    }
    It 'a change of <Path> selects the convention test file' -ForEach $script:ConventionPaths {
      $selected = @(Get-ToolSuites $script:Root @($Path))
      $selected | Should-ContainCollection '.claude/tests/covers-convention.tests.ps1'
    }
  }
}
