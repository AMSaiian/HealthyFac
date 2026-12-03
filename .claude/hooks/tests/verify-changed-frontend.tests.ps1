#Requires -Version 7
# Deterministic check of the frontend step of the Stop hook (verify-changed.ps1) with a fake npx and a fake npm.
#
# Cases:
# - Frontend Prettier and lint: the step formats changed files, including .webmanifest.
# - Lint output filter: a lint line without a capital S reaches the output. With the old pattern S in a copy of the
#   hook, the same lint line is lost (proof).
# - Failed step keeps its tree: after a lint failure, the next stop formats the same files again. When a failed step
#   saves its tree in a copy of the hook, the next stop skips its files (proof).
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive
    $script:LintLine = '3:7  error  foo  42'
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Frontend Prettier and lint' {
    BeforeAll {
      $repo = New-FrontendRepo 'prettier-plain'
      $script:PlainResult = Invoke-Hook $repo
      $script:PlainA = Test-Prettiered $repo 'a'
      $script:PlainB = Test-Prettiered $repo 'b'

      $repo = New-FrontendRepo 'prettier-manifest'
      New-Item -ItemType Directory -Force (Join-Path $repo 'frontend/public') | Out-Null
      '{ "name": "x" }' | Set-Content (Join-Path $repo 'frontend/public/site.webmanifest')
      [void](Invoke-Hook $repo)
      $script:Manifest = Get-Content (Join-Path $repo 'frontend/public/site.webmanifest') -Raw
    }
    It 'The frontend step formats the changed files' {
      $script:PlainA | Should-BeTrue
      $script:PlainB | Should-BeTrue
      Should-BeFalsy -Actual $script:PlainResult.Output
    }
    It 'The frontend step formats a changed .webmanifest file' {
      $script:Manifest | Should-MatchString '// PRETTIER'
    }
  }

  Context 'Lint output filter' {
    BeforeAll {
      $repo = New-FrontendRepo 'lint-line'
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:Result = Invoke-Hook $repo
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }

      $oldFilter = New-ModifiedHooks 'old-lint-filter' 'verify-changed.ps1' `
        "`$_ -match '\S' -and" "`$_ -match 'S' -and"
      $repo = New-FrontendRepo 'proof-lint-line'
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:ProofResult = Invoke-Hook $repo 'test' $oldFilter
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }
    }
    It 'A lint line without a capital S reaches the output' {
      $script:Result.ExitCode | Should-Be 2
      $script:Result.Output.Contains($script:LintLine) | Should-BeTrue
    }
    It 'Proof: with the old pattern S, the same lint line is lost' {
      $script:ProofResult.Output.Contains($script:LintLine) | Should-BeFalse
    }
  }

  Context 'Failed step keeps its tree' {
    BeforeAll {
      $repo = New-FrontendRepo 'lint-keeps-tree'
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        [void](Invoke-Hook $repo)
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }
      [void](Invoke-Hook $repo)
      $script:KeptCount = Get-MarkCount (Join-Path $repo 'frontend/src/a.ts') '// PRETTIER'

      $failedSaves = New-ModifiedHooks 'failed-saves-tree' 'verify-changed.ps1' `
        '-not $_.IsSkipped -and $_.Problems.Count -eq 0 })' '-not $_.IsSkipped })'
      $repo = New-FrontendRepo 'proof-lint-keeps-tree'
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        [void](Invoke-Hook $repo 'test' $failedSaves)
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }
      [void](Invoke-Hook $repo 'test' $failedSaves)
      $script:ProofCount = Get-MarkCount (Join-Path $repo 'frontend/src/a.ts') '// PRETTIER'
    }
    It 'After a lint failure, the next stop formats the same files again' {
      $script:KeptCount | Should-Be 2
    }
    It 'Proof: when a failed step saves its tree, the next stop skips its files' {
      $script:ProofCount | Should-Be 1
    }
  }
}
