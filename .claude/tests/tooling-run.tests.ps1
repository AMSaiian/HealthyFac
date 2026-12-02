#Requires -Version 7
# Cases of the tooling run (run-tests.ps1 -Area tooling -Changed) with Pester test files: the selection by the
# `# Covers:` line, one process for each selected file, the failure line, and a repo that stays unchanged.
# Covers: .claude/run-tests.ps1, .claude/run-area.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/run-pester.ps1, .claude/tests/test-helpers.ps1

Describe 'tooling-run' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    $script:RunTests = Join-Path $PSScriptRoot '../run-tests.ps1'
    $script:OldFakeLog = $env:FAKE_LOG
    $script:FakeLog = Join-Path $TestDrive 'fake.log'
    $env:FAKE_LOG = $script:FakeLog

    # A repo with Pester sample files. Each file appends its name and its process ID to the file named by FAKE_LOG.
    # $Samples maps a test file name to its Covers line and its test body. $Changed lists the files to edit after the base.
    function New-ToolRepo([string] $Name, [hashtable] $Samples, [string[]] $Changed) {
      $dir = Join-Path $TestDrive $Name
      New-Item -ItemType Directory -Force (Join-Path $dir '.claude/tests'), (Join-Path $dir '.claude/rules'), (Join-Path $dir 'src') | Out-Null
      git -C $dir init -q -b main
      git -C $dir config user.email 'test@example.com'
      git -C $dir config user.name 'Test'
      git -C $dir config core.autocrlf false
      foreach ($file in $Samples.Keys) {
        $body = "# Covers: $($Samples[$file].Covers)`nDescribe 'sample' { It '$($Samples[$file].Test)' { Add-Content `$env:FAKE_LOG `"$file `$PID`"; $($Samples[$file].Check) } }"
        Set-Content -LiteralPath (Join-Path $dir ".claude/tests/$file") -Value $body
      }
      foreach ($file in $Changed + @('src/a.cs') | Where-Object { -not (Test-Path -LiteralPath (Join-Path $dir $_)) }) { Set-Content -LiteralPath (Join-Path $dir $file) 'x' }
      git -C $dir add -A
      git -C $dir commit -q -m base
      git -C $dir tag base
      foreach ($file in $Changed) { Add-Content -LiteralPath (Join-Path $dir $file) '# edit' }
      $dir
    }

    function Invoke-ToolingRun([string] $Repo) {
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
      $repo = New-ToolRepo 'script' $script:Samples @('.claude/a.ps1')
      $script:Result = Invoke-ToolingRun $repo
    }
    It 'selects the file whose Covers line names it' { @($script:Result.Log | Where-Object { $_ -match '^a\.tests\.ps1 ' }).Count | Should-Be 1 }
    It 'selects no other file' { @($script:Result.Log | Where-Object { $_ -notmatch '^a\.tests\.ps1 ' }).Count | Should-Be 0 }
  }

  Context 'a changed test file' {
    BeforeAll {
      $repo = New-ToolRepo 'testfile' $script:Samples @('.claude/tests/b.tests.ps1')
      $script:Result = Invoke-ToolingRun $repo
    }
    It 'selects itself' { @($script:Result.Log | Where-Object { $_ -match '^b\.tests\.ps1 ' }).Count | Should-Be 1 }
  }

  Context 'a Covers glob' {
    BeforeAll {
      $repo = New-ToolRepo 'glob' $script:Samples @('.claude/rules/x.md')
      $script:Result = Invoke-ToolingRun $repo
    }
    It 'selects its file for a changed rule file' { @($script:Result.Log | Where-Object { $_ -match '^g\.tests\.ps1 ' }).Count | Should-Be 1 }
  }

  Context 'a change that no Covers line and no table row matches' {
    BeforeAll {
      $repo = New-ToolRepo 'none' $script:Samples @('.claude/other.txt')
      $script:Result = Invoke-ToolingRun $repo
      $script:Tree = (Invoke-TestScript (Join-Path $PSScriptRoot '../tree-id.ps1') @('-Repo', $repo, '-Area', 'tooling')).Output[-1].Trim()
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
      $repo = New-ToolRepo 'two' $samples @('.claude/shared.ps1')
      $script:Result = Invoke-ToolingRun $repo
    }
    It 'run in two processes' {
      @($script:Result.Log | ForEach-Object { ($_ -split ' ')[1] } | Sort-Object -Unique).Count | Should-Be 2
    }
  }

  Context 'a failing Pester file' {
    BeforeAll {
      $samples = @{ 'fail.tests.ps1' = @{ Covers = '.claude/f.ps1'; Test = 'breaks'; Check = '1 | Should-Be 2' } }
      $repo = New-ToolRepo 'failing' $samples @('.claude/f.ps1')
      $script:Result = Invoke-ToolingRun $repo
    }
    It 'prints RUN FAILED with the file name and the first FAIL line' {
      $script:Result.Output[-1] | Should-MatchString '^RUN FAILED tooling: fail\.tests\.ps1 - FAIL .*breaks'
    }
  }

  Context 'the repo state' {
    BeforeAll {
      $repo = New-ToolRepo 'state' $script:Samples @('.claude/a.ps1')
      $script:Before = (git -C $repo status --porcelain) -join "`n"
      $null = Invoke-ToolingRun $repo
      $script:After = (git -C $repo status --porcelain) -join "`n"
    }
    It 'is equal before and after the run' { $script:After | Should-Be $script:Before }
  }
}
