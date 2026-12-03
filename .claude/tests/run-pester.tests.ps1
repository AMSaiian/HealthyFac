#Requires -Version 7
# Cases of .claude/tests/run-pester.ps1: a passing and a failing file, a missing Pester version, a missing path, a
# file without a test, a -Name filter, the classic Should form, an undefined variable, -Data, and no result files (also the ignore line for testResults.xml).
# Covers: .claude/tests/run-pester.ps1, .claude/tests/test-helpers.ps1

Describe 'run-pester.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    $script:Runner = Join-Path $PSScriptRoot 'run-pester.ps1'
    function New-SampleFile([string] $Name, [string] $Body) {
      $path = Join-Path $TestDrive $Name
      Set-Content -LiteralPath $path -Value $Body
      $path
    }
  }

  Context 'a passing file' {
    BeforeAll {
      $file = New-SampleFile 'pass.tests.ps1' "Describe 'd' { It 'passes' { 1 | Should-Be 1 } }"
      $script:Result = Invoke-TestScript $script:Runner @($file)
    }
    It 'exits 0' { $script:Result.Exit | Should-Be 0 }
    It 'prints the summary as the last line' { $script:Result.Output[-1] | Should-Be 'Tests pass.tests.ps1: 1 passed, 0 failed' }
  }

  Context 'a failing file' {
    BeforeAll {
      $file = New-SampleFile 'fail.tests.ps1' "Describe 'd' { It 'breaks' { 1 | Should-Be 2 } }"
      $script:Result = Invoke-TestScript $script:Runner @($file)
    }
    It 'exits 1' { $script:Result.Exit | Should-Be 1 }
    It 'prints one FAIL line with the test name' {
      @($script:Result.Output | Where-Object { $_ -match '^FAIL .*breaks' }).Count | Should-Be 1
    }
    It 'prints the summary as the last line' { $script:Result.Output[-1] | Should-Be 'Tests fail.tests.ps1: 0 passed, 1 failed' }
  }

  Context 'a Context whose BeforeAll throws' {
    BeforeAll {
      $file = New-SampleFile 'block.tests.ps1' "Describe 'outer' { Context 'inner' { BeforeAll { throw 'boom' }; It 'never runs' { 1 | Should-Be 1 } } }"
      $script:Result = Invoke-TestScript $script:Runner @($file)
    }
    It 'exits 1' { $script:Result.Exit | Should-Be 1 }
    It 'prints a FAIL line with the block name' { $script:Result.Output | Should-ContainCollection 'FAIL inner' }
    It 'prints the error text under it' { $script:Result.Output | Should-ContainCollection '    boom' }
  }

  Context 'a Pester version that is not installed' {
    BeforeAll {
      $file = New-SampleFile 'pass2.tests.ps1' "Describe 'd' { It 'passes' { 1 | Should-Be 1 } }"
      $script:Result = Invoke-TestScript $script:Runner @($file, '-MinimumVersion', '98.0.0')
    }
    It 'exits 1' { $script:Result.Exit | Should-Be 1 }
    It 'prints the install line' {
      $expected = 'Pester 98.0.0 or later below 99 is not installed. Run: Install-Module Pester -RequiredVersion 98.0.0 -Scope CurrentUser -Force -SkipPublisherCheck'
      $script:Result.Output | Should-ContainCollection $expected
    }
    It 'prints no Tests line' { @($script:Result.Output | Where-Object { $_ -match '^Tests ' }).Count | Should-Be 0 }
  }

  Context 'a Pester version of an older major version than the installed one' {
    BeforeAll {
      $file = New-SampleFile 'pass3.tests.ps1' "Describe 'd' { It 'passes' { 1 | Should-Be 1 } }"
      $script:Result = Invoke-TestScript $script:Runner @($file, '-MinimumVersion', '5.99.0')
    }
    It 'exits 1' { $script:Result.Exit | Should-Be 1 }
    It 'prints the install line with the next major version' {
      $expected = 'Pester 5.99.0 or later below 6 is not installed. Run: Install-Module Pester -RequiredVersion 5.99.0 -Scope CurrentUser -Force -SkipPublisherCheck'
      $script:Result.Output | Should-ContainCollection $expected
    }
  }

  Context 'a path that is no file, a file without a test, and a name that matches no test' {
    BeforeAll {
      $script:MissingPath = Join-Path $TestDrive 'missing.tests.ps1'
      $script:MissingResult = Invoke-TestScript $script:Runner @($script:MissingPath)
      $empty = New-SampleFile 'empty.tests.ps1' '# no test'
      $script:EmptyResult = Invoke-TestScript $script:Runner @($empty)
      $named = New-SampleFile 'named.tests.ps1' "Describe 'd' { It 'passes' { 1 | Should-Be 1 } }"
      $script:NameResult = Invoke-TestScript $script:Runner @($named, '-Name', 'no such test')
    }
    It 'reports the missing path and exits 1' {
      $script:MissingResult.Output | Should-ContainCollection "No test file: $($script:MissingPath)"
      $script:MissingResult.Exit | Should-Be 1
    }
    It 'reports a file without a test and exits 1' {
      $script:EmptyResult.Output | Should-ContainCollection 'No test ran.'
      $script:EmptyResult.Exit | Should-Be 1
    }
    It 'reports a name that matches no test and exits 1' {
      $script:NameResult.Output | Should-ContainCollection 'No test ran.'
      $script:NameResult.Exit | Should-Be 1
    }
  }

  Context 'the classic Should form' {
    BeforeAll {
      $file = New-SampleFile 'classic.tests.ps1' "Describe 'd' { It 'classic' { 1 | Should -Be 1 } }"
      $script:Result = Invoke-TestScript $script:Runner @($file)
    }
    It 'exits 1' { $script:Result.Exit | Should-Be 1 }
  }

  Context 'an undefined variable' {
    BeforeAll {
      $file = New-SampleFile 'strict.tests.ps1' "Describe 'd' { It 'reads' { -not `$undefinedVariable | Should-BeTrue } }"
      $script:Result = Invoke-TestScript $script:Runner @($file)
    }
    It 'exits 1' { $script:Result.Exit | Should-Be 1 }
  }

  Context '-Name' {
    BeforeAll {
      $file = New-SampleFile 'two.tests.ps1' "Describe 'd' { It 'first' { 1 | Should-Be 1 }; It 'second' { 1 | Should-Be 1 } }"
      $script:Result = Invoke-TestScript $script:Runner @($file, '-Name', '*first')
    }
    It 'runs only the selected test' { $script:Result.Output[-1] | Should-Be 'Tests two.tests.ps1: 1 passed, 0 failed' }
  }

  Context '-Data' {
    BeforeAll {
      $file = New-SampleFile 'data.tests.ps1' "param(`$Value)`nDescribe 'd' { It 'gets the value' { `$Value | Should-Be 'x' } }"
      $script:Result = Invoke-TestScript $script:Runner @($file, '-Data', '@{ Value = "x" }')
    }
    It 'passes the value to the param block of the file' {
      $script:Result.Output[-1] | Should-Be 'Tests data.tests.ps1: 1 passed, 0 failed'
    }
  }

  Context 'result files' {
    BeforeAll {
      $file = New-SampleFile 'clean.tests.ps1' "Describe 'd' { It 'passes' { 1 | Should-Be 1 } }"
      $null = Invoke-TestScript $script:Runner @($file) $TestDrive
    }
    It 'writes no testResults.xml' {
      (Test-Path (Join-Path $TestDrive 'testResults.xml')) | Should-BeFalse
    }
    It 'writes no coverage.xml' {
      (Test-Path (Join-Path $TestDrive 'coverage.xml')) | Should-BeFalse
    }
    It 'the repo ignores testResults.xml' {
      git -C (git -C $PSScriptRoot rev-parse --show-toplevel) check-ignore -q testResults.xml
      $LASTEXITCODE | Should-Be 0
    }
  }
}
