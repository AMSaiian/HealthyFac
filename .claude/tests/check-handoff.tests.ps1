#Requires -Version 7
# Deterministic check of the text checks of check-handoff.ps1. It builds throw-away git repositories and feature folders in
# a temp folder and runs the real script.
#
# Cases:
# - A clean case passes; each problem fails alone with its line; each TDD step is checked on its own; the cycle Deviations;
#   a Proof: line or a "done" log in the Deviations; the Files: lines (a glob, an earlier cycle, a Deviations entry); the
#   default base (merge base with the main branch, origin/main, a Base: line of the plan, an explicit -Base); the browser
#   flow lines (a pass line without seen:, a pass line with a caveat, a transient fail without retried:; a retry note and
#   step prose pass).
# Covers: .claude/check-handoff.ps1, .claude/plan-sections.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1, .claude/run-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

BeforeDiscovery {
  $script:FlowCases = @(
    @('ho-flow-noseen', '    *   pass: the drawer opens over the board', "has no 'seen:"),
    @('ho-flow-script', '    *   pass: drags were sent as mouse events from the page; seen: 1280 x 600 light', 'a pass line has a caveat'),
    @('ho-flow-zoom', '    *   pass: full HD through a root zoom; seen: 1920 x 1080 dark', 'a pass line has a caveat'),
    @('ho-flow-timeout', '    *   pass: labels inside the board, the screenshot timed out; seen: 1280 x 600 light', 'a pass line has a caveat'),
    @('ho-flow-stub', '    *   pass: pointer events on the handle (pointer capture stubbed); seen: 1280 x 600 light', 'a pass line has a caveat'),
    @('ho-flow-transient', '    *   fail: Chrome screenshots timed out', "a transient error without 'retried:'")) |
      ForEach-Object { @{ Case = $_[0]; Line = $_[1]; Trimmed = $_[1].Trim(); Expected = $_[2] } }
}

Describe 'check-handoff.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
  }

  Context 'the step ticks and the browser flow lines' {
    BeforeAll {
      $script:Clean = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-clean')
      $script:GoodFlows = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-flows-ok' @{ Step2Lines = @(
            '    *   pass: the drawer opens over the board; seen: 1280 x 600 light, 1920 x 1080 dark',
            '    *   round 2: pass: the chip follows the cursor; seen: 1280 x 600 light; retried: the screenshot timed out once',
            '    *   Flow assign: pass; the toast shows; seen: 1920 x 1080 dark',
            '    *   fail: the badge sits above the button',
            '    *   Pass the token to the call.') })
      $script:RetriedFail = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-flow-retried' @{ Step2Lines = @('    *   fail: the slot did not start; retried: up') })
      $script:WaitingTransient = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-waiting-transient' @{
          Step2Line = '- [!] Step 2: Browser check of the page. WAITING: Chrome timed out' })
      $script:WaitingCheck = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-waiting' @{
          Step2Line = '- [!] Step 2: Browser check of the page. WAITING: Docker is down; retried: restarted Docker Desktop' })
      $script:WaitingNoRetry = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-waiting-noretry' @{
          Step2Line = '- [!] Step 2: Browser check of the page. WAITING: Docker is down' })
      $script:WaitingOther = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-waiting-other' @{
          Step2Line = '- [!] Step 2: Document it. WAITING: step 1; retried: none' })
      $script:OpenStep = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-open' @{ Step2Open = $true })
    }
    It 'a clean case passes' {
      $script:Clean.Exit | Should-Be 0
      $script:Clean.Output.Count | Should-Be 0
    }
    It 'pass lines with seen: (also after a retry), a fail line without a transient error, and step prose pass' {
      $script:GoodFlows.Exit | Should-Be 0
      $script:GoodFlows.Output.Count | Should-Be 0
    }
    It 'the flow line ''<Trimmed>'' fails with its line' -ForEach $script:FlowCases {
      $result = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir $Case @{ Step2Lines = @($Line) })
      $result.Exit | Should-Be 1
      $result.Output.Count | Should-Be 2
      $result.Output[1] | Should-BeLikeString 'Text checks failed*'
      $result.Output[0] | Should-BeLikeString "Step 2: *$Expected*"
    }
    It 'a fail line of a transient error with retried: passes' {
      $script:RetriedFail.Exit | Should-Be 0
      $script:RetriedFail.Output.Count | Should-Be 0
    }
    It 'a waiting browser check step with a transient error and no retried: fails with its line' {
      $script:WaitingTransient.Exit | Should-Be 1
      @($script:WaitingTransient.Output | Where-Object { $_ -like "Step 2: a transient error without 'retried:'*" }).Count | Should-Be 1
    }
    It 'a waiting browser check step with retried: passes' {
      $script:WaitingCheck.Exit | Should-Be 0
      $script:WaitingCheck.Output.Count | Should-Be 0
    }
    It 'a waiting browser check step without retried: fails' {
      $script:WaitingNoRetry.Exit | Should-Be 1
      $script:WaitingNoRetry.Output[0] | Should-Be 'Step 2 is not done ([!]).'
    }
    It 'a waiting step that is no browser check fails' {
      $script:WaitingOther.Exit | Should-Be 1
      $script:WaitingOther.Output[0] | Should-Be 'Step 2 is not done ([!]).'
    }
    It 'a step that is not done fails with its line' {
      $script:OpenStep.Exit | Should-Be 1
      $script:OpenStep.Output.Count | Should-Be 2
      $script:OpenStep.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:OpenStep.Output[0] | Should-MatchString 'Step 2 is not done'
    }
  }

  Context 'the Red and Proof lines' {
    BeforeAll {
      $script:NoRed = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-nored' @{ NoRedLine = $true })
      $script:SecondNoRed = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-second' @{ Step2Tdd = $true })
      $script:MentionsTdd = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-mentions-tdd' @{
          Step2Lines = @('    *   A TDD step needs `Red: <test>` and not only Proof: lines.', '    *   Proof: the guard test fails without it; restored, checked with git diff') })
      $script:TddProofOnly = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-tdd-proof-only' @{ Step2Tdd = $true; Step2Proof = $true })
      $script:TddRedAndProof = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-tdd-red-proof' @{ Step2Tdd = $true; Step2Red = $true; Step2Proof = $true })
      $script:RequiredProof = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-required-proof' @{ Step2ProofRequired = $true; Step2Proof = $true })
      $script:BothRed = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-both' @{ Step2Tdd = $true; Step2Red = $true })
      $script:ProofRequired = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-proof-required' @{ Step2ProofRequired = $true })
    }
    It 'a TDD step without a Red: line fails with its line' {
      $script:NoRed.Exit | Should-Be 1
      $script:NoRed.Output.Count | Should-Be 2
      $script:NoRed.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:NoRed.Output[0] | Should-MatchString 'Step 1 names TDD, Red, or Proof required'
    }
    It 'a second TDD step without a Red: line fails, although the first step has one' {
      $script:SecondNoRed.Exit | Should-Be 1
      $script:SecondNoRed.Output.Count | Should-Be 2
      $script:SecondNoRed.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:SecondNoRed.Output[0] | Should-MatchString 'Step 2 names TDD, Red, or Proof required'
    }
    It 'a step without TDD on its first line that mentions TDD, Red:, and Proof: in its text passes' {
      $script:MentionsTdd.Exit | Should-Be 0
      $script:MentionsTdd.Output.Count | Should-Be 0
    }
    It 'a TDD step with only a Proof: line fails with its line' {
      $script:TddProofOnly.Exit | Should-Be 1
      $script:TddProofOnly.Output[0] | Should-Be 'Step 2 is TDD, but its block has only Proof: lines: a TDD step needs the Red: line of its red run.'
    }
    It 'a TDD step with a Red: line and a Proof: line passes' {
      $script:TddRedAndProof.Exit | Should-Be 0
      $script:TddRedAndProof.Output.Count | Should-Be 0
    }
    It 'a Proof required step with a Proof: line passes' {
      $script:RequiredProof.Exit | Should-Be 0
      $script:RequiredProof.Output.Count | Should-Be 0
    }
    It 'two TDD steps that each have a Red: line pass' {
      $script:BothRed.Exit | Should-Be 0
      $script:BothRed.Output.Count | Should-Be 0
    }
    It 'a Proof required step without a Red: or Proof: line fails with its line' {
      $script:ProofRequired.Exit | Should-Be 1
      $script:ProofRequired.Output.Count | Should-Be 2
      $script:ProofRequired.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:ProofRequired.Output[0] | Should-MatchString 'Step 2 names TDD, Red, or Proof required'
    }
  }

  Context 'the Files lines and the Deviations' {
    BeforeAll {
      $script:Extra = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-extra' @{ ExtraFile = 'src/extra.cs' })
      $script:Logged = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-logged' @{ ExtraFile = 'src/extra.cs'; DeviationFile = 'src/extra.cs' })
      $script:GlobFile = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-glob' @{ ExtraFile = 'src/extra.cs'; EarlierFilesLine = 'src/**/*.cs' })
      $script:OtherGlob = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-glob-other' @{ ExtraFile = 'src/extra.cs'; EarlierFilesLine = 'other/**/*.cs' })
      $script:EarlierFiles = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-earlier-files' @{ ExtraFile = 'src/extra.cs'; EarlierFilesLine = 'src/extra.cs' })
      $script:EarlierDeviation = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-earlier-dev' @{ ExtraFile = 'src/extra.cs'; EarlierDeviationFile = 'src/extra.cs' })
      $script:CycleLogged = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-cycle-dev' @{ ExtraFile = 'src/extra.cs'; DeviationFile = 'src/extra.cs' })
      $planWide = New-HandoffCase $ScriptsDir 'ho-plan-wide' @{ ExtraFile = 'src/extra.cs' }
      Add-Content (Join-Path $planWide.Folder 'plan.md') @('', '## Deviations', '', '*   Steps 1-2: Added src/extra.cs because the helper was missing.')
      $script:PlanWide = Invoke-Handoff $ScriptsDir $planWide
      $script:NonAscii = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-non-ascii' @{ ExtraFile = 'src/Résumé-ü.cs'; DeviationFile = 'src/Résumé-ü.cs' })
      $script:NonAsciiFiles = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-non-ascii-files' @{ ExtraFile = 'src/Résumé-ü.cs'; StepFile = 'src/Résumé-ü.cs' })
      $quickLogged = New-HandoffCase $ScriptsDir 'ho-quick-log' @{ ExtraFile = 'src/extra.cs' }
      Set-Content (Join-Path $quickLogged.Folder 'quick-log.md') @('# Quick log', '', '*   Item 1: changed src\extra.cs, committed.')
      $script:QuickLogged = Invoke-Handoff $ScriptsDir $quickLogged
      $script:DevProof = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-dev-proof' @{ DeviationProof = $true })
      $script:DevDone = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-dev-done' @{ DeviationDone = $true })
    }
    It 'a changed file that no Files: line names fails with its line' {
      $script:Extra.Exit | Should-Be 1
      $script:Extra.Output.Count | Should-Be 2
      $script:Extra.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:Extra.Output[0] | Should-MatchString 'src/extra.cs is in no Files'
    }
    It 'a changed file that only the quick log names passes' {
      $script:QuickLogged.Exit | Should-Be 0
      $script:QuickLogged.Output.Count | Should-Be 0
    }
    It 'a changed file in a Deviations entry passes' {
      $script:Logged.Exit | Should-Be 0
      $script:Logged.Output.Count | Should-Be 0
    }
    It 'a changed file with a non-ASCII name that a Files: line names passes' {
      $script:NonAsciiFiles.Exit | Should-Be 0
      $script:NonAsciiFiles.Output.Count | Should-Be 0
    }
    It 'a changed file with a non-ASCII name that a Deviations entry names passes' {
      $script:NonAscii.Exit | Should-Be 0
      $script:NonAscii.Output.Count | Should-Be 0
    }
    It 'a changed file under a Files: glob passes' {
      $script:GlobFile.Exit | Should-Be 0
      $script:GlobFile.Output.Count | Should-Be 0
    }
    It 'a changed file outside a Files: glob fails with its line' {
      $script:OtherGlob.Exit | Should-Be 1
      $script:OtherGlob.Output[0] | Should-MatchString 'src/extra.cs is in no Files'
    }
    It 'a changed file in a Files: line of an earlier cycle passes (the default base holds the earlier cycles)' {
      $script:EarlierFiles.Exit | Should-Be 0
      $script:EarlierFiles.Output.Count | Should-Be 0
    }
    It 'a changed file in the #### Deviations of an earlier cycle passes' {
      $script:EarlierDeviation.Exit | Should-Be 0
      $script:EarlierDeviation.Output.Count | Should-Be 0
    }
    It 'a changed file in the #### Deviations of the cycle passes' {
      $script:CycleLogged.Exit | Should-Be 0
      $script:CycleLogged.Output.Count | Should-Be 0
    }
    It 'a changed file that only an old plan-wide ## Deviations entry names fails' {
      $script:PlanWide.Exit | Should-Be 1
      $script:PlanWide.Output.Count | Should-Be 2
      $script:PlanWide.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:PlanWide.Output[0] | Should-MatchString 'src/extra.cs is in no Files'
    }
    It 'a Proof: line in the Deviations fails, and it does not count for the step block' {
      $script:DevProof.Exit | Should-Be 1
      $script:DevProof.Output.Count | Should-Be 2
      $script:DevProof.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:DevProof.Output[0] | Should-MatchString 'holds a Red: or Proof: line'
    }
    It 'a "Step N: done" entry in the Deviations fails with its line' {
      $script:DevDone.Exit | Should-Be 1
      $script:DevDone.Output.Count | Should-Be 2
      $script:DevDone.Output[1] | Should-BeLikeString 'Text checks failed*'
      $script:DevDone.Output[0] | Should-MatchString 'only logs a run'
    }
  }

  Context 'the default base' {
    BeforeAll {
      $script:DefaultBase = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-default-base' @{}) @() @('-MainBranch', 'main')
      $script:OriginBase = Invoke-Handoff $ScriptsDir (New-OriginCase $ScriptsDir 'ho-origin' $true) @() @('-MainBranch', 'main')
      $script:NoOrigin = Invoke-Handoff $ScriptsDir (New-OriginCase $ScriptsDir 'ho-no-origin' $false) @() @('-MainBranch', 'main')
      $script:PlanBaseLine = Invoke-Handoff $ScriptsDir (New-OriginCase $ScriptsDir 'ho-plan-base' $true $true) @() @('-MainBranch', 'main')
      $script:ExplicitBase = Invoke-Handoff $ScriptsDir (New-OriginCase $ScriptsDir 'ho-explicit-base' $true) @() @('-Base', 'base', '-MainBranch', 'main')
      $script:NoBase = Invoke-Handoff $ScriptsDir (New-HandoffCase $ScriptsDir 'ho-no-base' @{}) @() @('-MainBranch', 'nope')
    }
    It 'without -Base, the merge base of HEAD and the main branch is the base' {
      $script:DefaultBase.Exit | Should-Be 0
      $script:DefaultBase.Output.Count | Should-Be 0
    }
    It 'with origin/main ahead of the local main, the base is the merge base with origin/main and only the files of the branch count' {
      $script:OriginBase.Exit | Should-Be 0
      $script:OriginBase.Output.Count | Should-Be 0
      $script:OriginBase.Notes.Count | Should-Be 0
    }
    It 'without origin/main, the base is the merge base with the local main and the note is printed' {
      $script:NoOrigin.Exit | Should-Be 1
      $script:NoOrigin.Output[0] | Should-BeLikeString '*.claude/commands/other.md is in no Files*'
      $script:NoOrigin.Notes.Count | Should-Be 1
      $script:NoOrigin.Notes[0] | Should-Be 'Note: origin/main not found; the base is the merge base with the local main.'
    }
    It 'a Base: line of the plan wins over origin/main' {
      $script:PlanBaseLine.Exit | Should-Be 1
      $script:PlanBaseLine.Output[0] | Should-BeLikeString '*.claude/commands/other.md is in no Files*'
      $script:PlanBaseLine.Notes.Count | Should-Be 0
    }
    It 'an explicit -Base wins over origin/main' {
      $script:ExplicitBase.Exit | Should-Be 1
      $script:ExplicitBase.Output[0] | Should-BeLikeString '*.claude/commands/other.md is in no Files*'
      $script:ExplicitBase.Notes.Count | Should-Be 0
    }
    It 'without -Base and without the main branch, the check fails with a message' {
      $script:NoBase.Exit | Should-Be 1
      ($script:NoBase.Output -join ' ') | Should-MatchString 'No merge base'
    }
  }
}
