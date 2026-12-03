#Requires -Version 7
# Deterministic check of the checkout that the Stop hook (verify-changed.ps1) verifies.
#
# Cases:
# - Checkout: the hook verifies the checkout that holds its script file. With the session folder (cwd) in checkout 2,
#   outside every checkout, or with CLAUDE_PROJECT_DIR on checkout 2, the hook of checkout 1 cleans checkout 1 only.
#   With the checkout taken from the session folder in a copy of the hook, the same Stop cleans nothing (proof).
# - Git worktree: the hook of a git worktree cleans the worktree and leaves the main checkout unchanged.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Checkout resolved from the hook script' {
    BeforeAll {
      $first = New-TestRepo 'checkout-one'
      $second = New-TestRepo 'checkout-two'
      [void](Invoke-Hook $first 'test' $script:HooksDir 'verify-changed.ps1' (Join-Path $second 'backend'))
      $script:FirstAIsCleaned = Test-Cleaned $first 'A'
      $script:FirstBIsCleaned = Test-Cleaned $first 'B'
      $script:SecondAIsCleaned = Test-Cleaned $second 'A'
      $script:SecondBIsCleaned = Test-Cleaned $second 'B'

      $outside = Join-Path $TestDrive 'not-a-checkout'
      New-Item -ItemType Directory -Force $outside | Out-Null
      $third = New-TestRepo 'checkout-outside'
      try {
        $env:CLAUDE_PROJECT_DIR = $second
        [void](Invoke-Hook $third 'test' $script:HooksDir 'verify-changed.ps1' $outside)
      } finally {
        Remove-Item Env:CLAUDE_PROJECT_DIR -ErrorAction SilentlyContinue
      }
      $script:ThirdIsCleaned = Test-Cleaned $third 'A'
      $script:SecondIsCleanedAfterProjectDir = Test-Cleaned $second 'A'

      $fromCwd = New-ModifiedHooks 'from-cwd' 'verify-changed.ps1' `
        '$worktree = Get-WorktreeRoot $PSScriptRoot' '$worktree = Get-WorktreeRoot $hookInput.cwd'
      $repo = New-TestRepo 'proof-checkout'
      [void](Invoke-Hook $repo 'test' $fromCwd 'verify-changed.ps1' $outside)
      $script:ProofIsCleaned = Test-Cleaned $repo 'A'
    }
    It 'The hook of checkout 1 cleans checkout 1, with the session folder in checkout 2' {
      $script:FirstAIsCleaned | Should-BeTrue
      $script:FirstBIsCleaned | Should-BeTrue
    }
    It 'The hook of checkout 1 leaves checkout 2 unchanged' {
      $script:SecondAIsCleaned | Should-BeFalse
      $script:SecondBIsCleaned | Should-BeFalse
    }
    It 'The hook cleans its checkout, with the session folder outside every checkout' {
      $script:ThirdIsCleaned | Should-BeTrue
    }
    It 'CLAUDE_PROJECT_DIR on another checkout changes nothing' {
      $script:SecondIsCleanedAfterProjectDir | Should-BeFalse
    }
    It 'Proof: with the checkout taken from the session folder, the same Stop cleans nothing' {
      $script:ProofIsCleaned | Should-BeFalse
    }
  }

  Context 'Git worktree' {
    BeforeAll {
      $main = New-TestRepo 'worktree-main'
      $feature = Join-Path $TestDrive 'worktree-feature'
      git -C $main worktree add -q $feature -b feature/x 2>&1 | Out-Null
      Add-Content (Join-Path $feature 'backend/App/A.cs') '// edited in the worktree'
      [void](Invoke-Hook $feature)
      $script:FeatureIsCleaned = Test-Cleaned $feature 'A'
      $script:MainIsCleaned = Test-Cleaned $main 'A'
    }
    It 'The hook of a worktree cleans the changed file of the worktree' {
      $script:FeatureIsCleaned | Should-BeTrue
    }
    It 'The hook of a worktree leaves the main checkout unchanged' {
      $script:MainIsCleaned | Should-BeFalse
    }
  }
}
