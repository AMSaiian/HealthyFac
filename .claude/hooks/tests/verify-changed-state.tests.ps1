#Requires -Version 7
# Deterministic check of the step state of the Stop hook (verify-changed.ps1): the tree that a clean step saves.
#
# Cases:
# - Step state as a tree: after a clean stop, the next stop cleans only the files changed since then. Without the saved
#   step tree in a copy of the hook, the next stop cleans the unchanged file again (proof). After the backend state of the
#   tree was saved (Save-StepState), the hook cleans and builds nothing; a later edit of a backend file makes it clean that
#   file again.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    . (Join-Path $script:HooksDir 'checkout-helpers.ps1')
    Install-FakeTools $TestDrive
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Step state as a tree' {
    BeforeAll {
      $repo = New-TestRepo 'state-tree'
      [void](Invoke-Hook $repo 's1')
      Add-Content (Join-Path $repo 'backend/App/B.cs') '// edited after the clean stop'
      [void](Invoke-Hook $repo 's2')
      $script:CleanStopB = Get-MarkCount (Join-Path $repo 'backend/App/B.cs') $script:Marker
      $script:CleanStopA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker

      $noState = New-ModifiedHooks 'no-step-state' 'verify-changed.ps1' 'Save-StepState $worktree $result.Step $finalTree' '$null = $result'
      $repo = New-TestRepo 'proof-state-tree'
      [void](Invoke-Hook $repo 's1' $noState)
      Add-Content (Join-Path $repo 'backend/App/B.cs') '// edited after the clean stop'
      [void](Invoke-Hook $repo 's2' $noState)
      $script:ProofA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker

      $repo = New-TestRepo 'run-state-tree'
      Save-StepState $repo 'backend' (Get-TreeId -Repo $repo)
      [void](Invoke-Hook $repo 's1')
      $script:RunA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker
      $script:RunB = Get-MarkCount (Join-Path $repo 'backend/App/B.cs') $script:Marker
      Add-Content (Join-Path $repo 'backend/App/B.cs') '// edited after the run'
      [void](Invoke-Hook $repo 's2')
      $script:LaterB = Get-MarkCount (Join-Path $repo 'backend/App/B.cs') $script:Marker
      $script:LaterA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker
    }
    It 'After a clean stop, the next stop cleans only the files changed since then' {
      $script:CleanStopB | Should-Be 2
      $script:CleanStopA | Should-Be 1
    }
    It 'Proof: without the saved step tree, the next stop cleans the unchanged file again' {
      $script:ProofA | Should-Be 2
    }
    It 'After the backend state of the tree was saved, the hook cleans and builds nothing' {
      $script:RunA | Should-Be 0
      $script:RunB | Should-Be 0
    }
    It 'A later edit of a backend file makes the hook clean that file again' {
      $script:LaterB | Should-Be 1
      $script:LaterA | Should-Be 0
    }
  }
}
