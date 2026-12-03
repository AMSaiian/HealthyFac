#Requires -Version 7
# Deterministic check of the stored run results that check-handoff.ps1 reads. It builds throw-away git repositories and
# feature folders in a temp folder and runs the real script.
#
# Cases:
# - The area full runs and the affected runs: a missing result, a stale result, a failed result, the frontend result of an
#   earlier cycle, the tooling result, a .claude change after the backend result, and the middle and the last cycle.
# - An old "Full run: tree" line of the plan counts for nothing; the text checks run first, and the script formats nothing.
# Covers: .claude/check-handoff.ps1, .claude/plan-sections.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1, .claude/run-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'check-handoff.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
  }

  Context 'the stored backend result' {
    BeforeAll {
      $script:NoRun = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-norun' @{ NoFullRun = $true })
      $oldRun = New-HandoffCase $ScriptsDir 'ho-old-run' @{ NoFullRun = $true }
      $oldPlan = Join-Path $oldRun.Folder 'plan.md'
      $oldText = (Get-Content $oldPlan -Raw).Replace('#### Deviations', "*   Full run: tree $(Get-ScriptTreeId $ScriptsDir $oldRun.Repo); dotnet test -> 12 passed, 0 failed`n`n#### Deviations")
      Set-Content $oldPlan $oldText
      $script:OldRunResult = Invoke-Handoff $ScriptsDir $oldRun
      $script:PlannedCycle = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-planned' @{ PlannedCycle2 = $true })
      $script:AreaStale = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-area-stale' @{ StaleTree = $true })
      $failedResult = New-HandoffCase $ScriptsDir 'ho-fail-result' @{ NoFullRun = $true }
      Write-CaseResult $failedResult.Repo 'full' 'backend' (Get-AreaTreeId $ScriptsDir $failedResult.Repo 'backend') 'fail'
      $script:FailedResultRun = Invoke-Handoff $ScriptsDir $failedResult
      $filteredCase = New-HandoffCase $ScriptsDir 'ho-filtered-result' @{ NoFullRun = $true }
      $caseTree = Get-AreaTreeId $ScriptsDir $filteredCase.Repo 'backend'
      Write-CaseResult $filteredCase.Repo 'filtered' 'backend' $caseTree
      Write-CaseResult $filteredCase.Repo 'verify' 'backend' $caseTree
      $script:FilteredOnly = Invoke-Handoff $ScriptsDir $filteredCase
    }
    It 'a Filtered run and a Verification of the current tree do not count' {
      $script:FilteredOnly.Exit | Should-Be 1
      $script:FilteredOnly.Output[0] | Should-MatchString 'no passed full run has the current tree'
    }
    It 'a missing stored backend result fails with its line' {
      $script:NoRun.Exit | Should-Be 1
      $script:NoRun.Output.Count | Should-Be 1
      $script:NoRun.Output[0] | Should-MatchString 'no passed full run has the current tree .*run-area.ps1 -Area backend'
    }
    It 'a Full run line of plan.md without a stored result does not count' {
      $script:OldRunResult.Exit | Should-Be 1
      $script:OldRunResult.Output.Count | Should-Be 1
      $script:OldRunResult.Output[0] | Should-MatchString 'no passed full run has the current tree'
    }
    It 'a planned cycle 2 below the open cycle 1 does not fail the handoff of cycle 1' {
      $script:PlannedCycle.Exit | Should-Be 0
      $script:PlannedCycle.Output.Count | Should-Be 0
    }
    It 'a stale backend result (an old tree) fails with its line' {
      $script:AreaStale.Exit | Should-Be 1
      $script:AreaStale.Output.Count | Should-Be 1
      $script:AreaStale.Output[0] | Should-MatchString 'no passed full run has the current tree'
    }
    It 'a failed result does not count' {
      $script:FailedResultRun.Exit | Should-Be 1
      $script:FailedResultRun.Output[0] | Should-MatchString 'no passed full run has the current tree'
    }
  }

  Context 'the frontend and tooling results' {
    BeforeAll {
      $script:AreaFrontend = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-area-fe' @{ FrontendFile = $true })
      $script:AreaEarlier = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-area-earlier' @{ FrontendFile = $true; EarlierFrontendRun = $true })
      $script:LateClaude = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-late-claude' @{ LateClaudeFile = $true; ToolingRun = $true; DeviationFile = '.claude/commands/late.md' })
      $script:ToolingNoRun = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-tooling-norun' @{ ScriptChange = $true })
      $script:ToolingRun = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-tooling-run' @{ ScriptChange = $true; ToolingRun = $true })
    }
    It 'a changed frontend without its stored result fails' {
      $script:AreaFrontend.Exit | Should-Be 1
      $script:AreaFrontend.Output.Count | Should-Be 1
      $script:AreaFrontend.Output[0] | Should-MatchString 'frontend area changed, but no passed full run has the current tree'
    }
    It 'a stored full frontend result with the current tree passes' {
      $script:AreaEarlier.Exit | Should-Be 0
      $script:AreaEarlier.Output.Count | Should-Be 0
    }
    It 'a .claude change after the backend result keeps the backend result current' {
      $script:LateClaude.Exit | Should-Be 0
      $script:LateClaude.Output.Count | Should-Be 0
    }
    It 'a changed .claude/ file without a stored tooling result fails with its line, and no script test suite runs' {
      $script:ToolingNoRun.Exit | Should-Be 1
      $script:ToolingNoRun.Output.Count | Should-Be 1
      $script:ToolingNoRun.Output[0] | Should-MatchString 'tooling area changed, but no passed run has the current tree .*run-tests.ps1 -Area tooling -Changed'
    }
    It 'a stored tooling result with the current tree passes' {
      $script:ToolingRun.Exit | Should-Be 0
      $script:ToolingRun.Output.Count | Should-Be 0
    }
  }

  Context 'the text checks first, the middle cycle, and the last cycle' {
    BeforeAll {
      $corruptCase = New-HandoffCase $ScriptsDir 'ho-text-first' @{ Step2Open = $true }
      Set-Content (Join-Path $corruptCase.Repo '.git/claude-runs/result-backend-full.json') 'this is not json'
      $script:TextFirst = Invoke-Handoff $ScriptsDir $corruptCase
      $script:FormatMentions = @(Select-String -Path (Join-Path $ScriptsDir 'check-handoff.ps1') -Pattern 'format-changed|FormatScript')
      $script:MiddleOk = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-middle-ok' @{ PlannedCycle2 = $true; RunMode = 'affected' })
      $script:MiddleNone = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-middle-none' @{ PlannedCycle2 = $true; NoFullRun = $true })
      $script:LastAffected = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-last-affected' @{ RunMode = 'affected' })
    }
    It 'a missing tick exits with the Text checks failed line and reads no result file' {
      $script:TextFirst.Exit | Should-Be 1
      $script:TextFirst.Output.Count | Should-Be 2
      $script:TextFirst.Output[0] | Should-MatchString 'Step 2 is not done'
      $script:TextFirst.Output[1] | Should-Be 'Text checks failed: the run results were not checked.'
    }
    It 'check-handoff starts no format script' { $script:FormatMentions.Count | Should-Be 0 }
    It 'a middle cycle passes with an affected result' {
      $script:MiddleOk.Exit | Should-Be 0
      $script:MiddleOk.Output.Count | Should-Be 0
    }
    It 'a middle cycle without a stored result fails with the run-tests line' {
      $script:MiddleNone.Exit | Should-Be 1
      $script:MiddleNone.Output.Count | Should-Be 1
      $script:MiddleNone.Output[0] | Should-MatchString 'backend area changed, but no passed run has the current tree .*run-tests.ps1 -Area backend -Changed'
    }
    It 'the last cycle fails with only an affected backend result' {
      $script:LastAffected.Exit | Should-Be 1
      $script:LastAffected.Output.Count | Should-Be 1
      $script:LastAffected.Output[0] | Should-MatchString 'backend area changed, but no passed full run has the current tree .*run-area.ps1 -Area backend'
    }
  }
}
