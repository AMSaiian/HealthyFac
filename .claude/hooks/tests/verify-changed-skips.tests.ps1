#Requires -Version 7
# Deterministic check of the skips of the Stop hook (verify-changed.ps1). It builds throw-away git repositories, replaces
# the JetBrains tool with a fake `jb` that appends "// CLEANED" to every file it is asked to clean, and runs the real hook.
#
# Cases:
# - Turn skip: a turn that changes no file does nothing; a turn that changes a .cs file runs the cleanup. A first Stop
#   without a stored turn tree runs the cleanup; a Stop on a verified working tree does nothing. With the skip switched
#   off in a copy of the hook, the turn without changes runs the cleanup (proof).
# - Reviewer: a session with HEALTHYFAC_SESSION_ROLE=reviewer does nothing; the same Stop without it runs the cleanup.
#   A SubagentStop of the reviewer, reviewer-delta, or code-scout subagent does nothing; the same SubagentStop of the
#   executor runs the cleanup.
# - Executor in flight: a Stop of the main session with an executor subagent in background_tasks does nothing; the same
#   Stop with only a shell task in flight runs the cleanup.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Turn skip' {
    BeforeAll {
      $repo = New-TestRepo 'turn-none'
      [void](Invoke-Hook $repo 's1' $script:HooksDir 'record-turn-start.ps1')
      $script:NoneResult = Invoke-Hook $repo 's1'
      $script:NoneRepo = $repo

      $repo = New-TestRepo 'turn-change'
      [void](Invoke-Hook $repo 's1' $script:HooksDir 'record-turn-start.ps1')
      Add-Content (Join-Path $repo 'backend/App/A.cs') '// changed in the turn'
      [void](Invoke-Hook $repo 's1')
      $script:ChangeRepo = $repo

      $repo = New-TestRepo 'turn-verified'
      [void](Invoke-Hook $repo 's1')
      $script:VerifiedFirstRepo = $repo
      $script:VerifiedFirstIsCleaned = Test-Cleaned $repo 'A'
      $script:VerifiedResult = Invoke-Hook $repo 's2'
      $script:VerifiedCount = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker

      $noSkip = New-ModifiedHooks 'noskip' 'verify-changed.ps1' `
        'if ($isUnchangedInTurn) { exit 0 }' 'if ($false) { exit 0 }'
      $repo = New-TestRepo 'proof-turn'
      [void](Invoke-Hook $repo 's1' $script:HooksDir 'record-turn-start.ps1')
      [void](Invoke-Hook $repo 's1' $noSkip)
      $script:ProofRepo = $repo
    }
    It 'A turn that changes no file exits 0 and prints nothing' {
      $script:NoneResult.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:NoneResult.Output
    }
    It 'A turn that changes no file runs no cleanup' {
      (Test-Cleaned $script:NoneRepo 'A') | Should-BeFalse
      (Test-Cleaned $script:NoneRepo 'B') | Should-BeFalse
    }
    It 'A turn that changes a .cs file runs the cleanup' {
      (Test-Cleaned $script:ChangeRepo 'A') | Should-BeTrue
    }
    It 'A first Stop without a stored turn tree runs the cleanup' {
      $script:VerifiedFirstIsCleaned | Should-BeTrue
    }
    It 'A Stop on a working tree that was verified already does nothing' {
      $script:VerifiedResult.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:VerifiedResult.Output
      $script:VerifiedCount | Should-Be 1
    }
    It 'Proof: with the skip switched off, a turn without changes runs the cleanup' {
      (Test-Cleaned $script:ProofRepo 'A') | Should-BeTrue
    }
  }

  Context 'Reviewer session' {
    BeforeAll {
      $repo = New-TestRepo 'reviewer'
      try {
        $env:HEALTHYFAC_SESSION_ROLE = 'reviewer'
        $script:Result = Invoke-Hook $repo 's1'
      } finally {
        Remove-Item Env:HEALTHYFAC_SESSION_ROLE -ErrorAction SilentlyContinue
      }
      $script:IsCleanedAfterReviewer = Test-Cleaned $repo 'A'
      [void](Invoke-Hook $repo 's1')
      $script:IsCleanedWithoutRole = Test-Cleaned $repo 'A'
    }
    It 'A Stop of a reviewer session does nothing' {
      $script:Result.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:Result.Output
      $script:IsCleanedAfterReviewer | Should-BeFalse
    }
    It 'Proof: the same Stop without the reviewer role runs the cleanup' {
      $script:IsCleanedWithoutRole | Should-BeTrue
    }
  }

  Context 'Reviewer subagent' {
    BeforeAll {
      $repo = New-TestRepo 'reviewer-subagent'
      $script:ReadOnlyResults = @(foreach ($agentType in 'reviewer', 'reviewer-delta', 'code-scout') {
          Invoke-Hook $repo 's1' -Fields @{ hook_event_name = 'SubagentStop'; agent_type = $agentType; agent_id = "a-$agentType" }
        })
      $script:IsCleanedAfterReviewer = Test-Cleaned $repo 'A'
      [void](Invoke-Hook $repo 's1' -Fields @{ hook_event_name = 'SubagentStop'; agent_type = 'executor'; agent_id = 'a2' })
      $script:IsCleanedAfterExecutor = Test-Cleaned $repo 'A'
    }
    It 'A SubagentStop of the reviewer, the delta reviewer, or the code scout does nothing' {
      foreach ($result in $script:ReadOnlyResults) {
        $result.ExitCode | Should-Be 0
        Should-BeFalsy -Actual $result.Output
      }
      $script:IsCleanedAfterReviewer | Should-BeFalse
    }
    It 'Proof: the same SubagentStop of the executor runs the cleanup' {
      $script:IsCleanedAfterExecutor | Should-BeTrue
    }
  }

  Context 'Executor in flight' {
    BeforeAll {
      $repo = New-TestRepo 'executor-in-flight'
      $executorTask = @{ id = 't1'; type = 'subagent'; status = 'running'; description = 'run'; agent_type = 'executor' }
      $script:Result = Invoke-Hook $repo 's1' -Fields @{ hook_event_name = 'Stop'; background_tasks = @($executorTask) }
      $script:IsCleanedWithExecutor = Test-Cleaned $repo 'A'
      $shellTask = @{ id = 't2'; type = 'shell'; status = 'running'; description = 'tail'; command = 'tail -f log' }
      [void](Invoke-Hook $repo 's1' -Fields @{ hook_event_name = 'Stop'; background_tasks = @($shellTask) })
      $script:IsCleanedWithShell = Test-Cleaned $repo 'A'
    }
    It 'A Stop of the main session with the executor in flight does nothing' {
      $script:Result.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:Result.Output
      $script:IsCleanedWithExecutor | Should-BeFalse
    }
    It 'Proof: the same Stop with only a shell task in flight runs the cleanup' {
      $script:IsCleanedWithShell | Should-BeTrue
    }
  }
}
