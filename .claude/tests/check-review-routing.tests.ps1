#Requires -Version 7
# Deterministic check of check-review-routing.ps1. It builds sample review files and runs the real script.
#
# Cases:
# - The "## Open" layout routes, counts REOPENED only in ## Open, and fails on a wrong heading, APPROVE with an open MAJOR,
#   or a review.md without "## Open"; a wrong summary table is ignored.
# - A Scope: branch review routes branch approved and branch findings; the scope line must match -Scope.
# - A Scope: quick review routes quick approved and quick findings; the scope line must match -Scope.
# Covers: .claude/check-review-routing.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'check-review-routing.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')

    # The current layout: "## Open" with one block per open finding, "## Closed" with one line per closed finding.
    function New-OpenReviewFile([string] $Name, [hashtable] $Change = @{}) {
      $path = Join-Path $TestDrive "$Name.md"
      $heading = if ($Change['BadHeading']) { '### F1 — MAJOR — The save ignores the row version' } else { '### F1 MAJOR [CODE] The save ignores the row version' }
      $status = if ($Change['OpenReopened']) { '*   Status: REOPENED (2)' } elseif ($Change['ReopenedOnce']) { '*   Status: REOPENED (1)' } else { '*   Status: NEW' }
      $majorCode = if ($Change['WrongTable']) { 2 } elseif ($Change['NoOpen']) { 0 } else { 1 }
      $verdict = if ($Change['Approve']) { 'APPROVE' } else { 'CHANGES_REQUESTED' }
      $scopeLine = if ($Change['Branch']) { 'Scope: branch' } elseif ($Change['Quick']) { 'Scope: quick' } elseif ($Change['Delta']) { 'Scope: delta' } elseif ($Change['BranchDelta']) { 'Scope: branch-delta' } else { '' }
      $lateScope = if ($Change['ScopeLate']) { @('Scope: branch', '') } else { @() }
      $isCodeless = $Change['NoOpen'] -or $Change['OnlySpec'] -or $Change['OnlyManual']
      $codeBlock = if ($isCodeless) { @() } else { @($heading, $status, '*   Where: `src/a.cs:10`', '') }
      $specBlock = if ($Change['SpecFinding'] -or $Change['OnlySpec']) { @('### F3 MINOR [SPEC] The spec has a gap', '*   Status: NEW', '*   Where: `spec.md`', '') } else { @() }
      $manualBlock = if ($Change['ManualFinding'] -or $Change['OnlyManual']) { @('### F4 BLOCKER [MANUAL] The migration is not applied', '*   Status: NEW', '*   Where: `plan.md:66`', '') } else { @() }
      $observationHeading = if ($Change['BadObservation']) { '### Observation: the retry looks wrong' } else { '### O1 The retry count looks too low' }
      $observations = if ($Change['Observation'] -or $Change['BadObservation']) { @('## Observations', '', $observationHeading, '*   Where: `src/b.cs:4`', '') } else { @() }
      $table = if ($Change['NoTable']) { @() } else {
        @('| Severity | [CODE] | [SPEC] |', '|---|---|---|', '| BLOCKER | 0 | 0 |', "| MAJOR | $majorCode | 0 |", '| MINOR | 0 | 0 |', '') }
      $lines = @(
        'Cycle: 1', 'Round: 2', 'Reviewed tree: 0123456789abcdef0123456789abcdef01234567', $scopeLine, '# Review', '') + $lateScope + @(
        '## Open', '') + $codeBlock + $specBlock + $manualBlock + $observations + @(
        '## Closed', '', '*   F2 MINOR [SPEC] An old spec gap: REOPENED (2), then ACCEPTED (Artur, 2026-11-13).', '',
        '## Rounds', '', '*   Cycle 1, round 1: tree 0123456789abcdef0123456789abcdef01234567.', '',
        '## Summary', '') + $table + @("Verdict: $verdict")
      Set-Content $path $lines
      $path
    }

    function Invoke-Routing([string] $Name, [hashtable] $Change, [string] $Scope = 'cycle') {
      Invoke-Script $ScriptsDir 'check-review-routing.ps1' @((New-OpenReviewFile $Name $Change), '-Scope', $Scope)
    }
  }

  Context 'the routes of a review' {
    BeforeAll {
      $oldReview = Join-Path $TestDrive 'review-old-layout.md'
      Set-Content $oldReview @(
        'Cycle: 1', 'Round: 1', '', '# Review', '', '## Open Findings', '',
        '| Severity | [CODE] | [SPEC] |', '|---|---|---|', '| BLOCKER | 0 | 0 |', '| MAJOR | 1 | 0 |', '| MINOR | 0 | 0 |', '',
        'Verdict: CHANGES_REQUESTED')
      $script:OldLayout = Invoke-Script $ScriptsDir 'check-review-routing.ps1' @($oldReview, '-Scope', 'cycle')
      $script:OpenClean = Invoke-Routing 'review-open' @{}
      $script:OpenReopened = Invoke-Routing 'review-open-reopened' @{ OpenReopened = $true }
      $script:WrongTable = Invoke-Routing 'review-open-table' @{ WrongTable = $true }
      $script:NoTable = Invoke-Routing 'review-no-table' @{ NoTable = $true }
      $script:Mixed = Invoke-Routing 'review-mixed' @{ SpecFinding = $true }
      $script:OnlySpec = Invoke-Routing 'review-only-spec' @{ OnlySpec = $true }
      $script:MixedNotConverging = Invoke-Routing 'review-mixed-reopened' @{ SpecFinding = $true; OpenReopened = $true }
      $script:BadHeading = Invoke-Routing 'review-open-heading' @{ BadHeading = $true }
      $script:BadApprove = Invoke-Routing 'review-open-approve' @{ Approve = $true }
      $script:Approved = Invoke-Routing 'review-open-routes-approve' @{ Approve = $true; NoOpen = $true }
    }
    It 'a review.md without "## Open" fails with its line' {
      $script:OldLayout.Exit | Should-Be 1
      ($script:OldLayout.Output -join ' ') | Should-MatchString 'review.md has no "## Open" section'
    }
    It 'an open [CODE] finding routes to the executor; a REOPENED (2) in ## Closed does not count' {
      $script:OpenClean.Exit | Should-Be 0
      ($script:OpenClean.Output -join '') | Should-MatchString '^executor code-fixes'
    }
    It 'a REOPENED (2) in ## Open routes to the spec session' {
      $script:OpenReopened.Exit | Should-Be 0
      ($script:OpenReopened.Output -join '') | Should-MatchString '^spec not-converging'
    }
    It 'a summary table that differs from ## Open is ignored' {
      $script:WrongTable.Exit | Should-Be 0
      ($script:WrongTable.Output -join '') | Should-Be 'executor code-fixes (cycle 1, round 2)'
    }
    It 'a review.md without a summary table routes' {
      $script:NoTable.Exit | Should-Be 0
      ($script:NoTable.Output -join '') | Should-Be 'executor code-fixes (cycle 1, round 2)'
    }
    It 'a round with 1 [CODE] and 1 [SPEC] finding routes to the executor and names the open [SPEC] count' {
      $script:Mixed.Exit | Should-Be 0
      ($script:Mixed.Output -join '') | Should-Be 'executor code-fixes (cycle 1, round 2, open [SPEC] 1)'
    }
    It 'a round with only [SPEC] findings routes to the spec session' {
      $script:OnlySpec.Exit | Should-Be 0
      ($script:OnlySpec.Output -join '') | Should-Be 'spec spec-findings (cycle 1, round 2, open [SPEC] 1)'
    }
    It 'a not-converging round with [CODE] and [SPEC] findings routes to the spec session' {
      $script:MixedNotConverging.Exit | Should-Be 0
      ($script:MixedNotConverging.Output -join '') | Should-MatchString '^spec not-converging'
    }
    It 'a finding heading in another format fails' {
      $script:BadHeading.Exit | Should-Be 1
      ($script:BadHeading.Output -join ' ') | Should-MatchString 'is not .### F<n>'
    }
    It 'APPROVE with an open MAJOR finding fails' {
      $script:BadApprove.Exit | Should-Be 1
      ($script:BadApprove.Output -join ' ') | Should-MatchString 'APPROVE with 1 open'
    }
    It 'an APPROVE routes to the executor' {
      $script:Approved.Exit | Should-Be 0
      ($script:Approved.Output -join '') | Should-MatchString '^executor approved \(cycle 1, round 2\)'
    }
  }

  Context 'the [MANUAL] target and a stuck finding' {
    BeforeAll {
      $script:OnlyManual = Invoke-Routing 'review-only-manual' @{ OnlyManual = $true }
      $script:CodeAndManual = Invoke-Routing 'review-code-manual' @{ ManualFinding = $true }
      $script:SpecAndManual = Invoke-Routing 'review-spec-manual' @{ OnlySpec = $true; ManualFinding = $true }
      $script:ManualApprove = Invoke-Routing 'review-manual-approve' @{ Approve = $true; OnlyManual = $true }
      $script:ReopenedOnce = Invoke-Routing 'review-reopened-once' @{ ReopenedOnce = $true }
    }
    It 'a round with only [MANUAL] findings routes to Artur' {
      $script:OnlyManual.Exit | Should-Be 0
      ($script:OnlyManual.Output -join '') | Should-Be 'artur manual-steps (cycle 1, round 2, open [MANUAL] 1)'
    }
    It 'a round with [CODE] and [MANUAL] findings routes to the executor and names the open [MANUAL] count' {
      $script:CodeAndManual.Exit | Should-Be 0
      ($script:CodeAndManual.Output -join '') | Should-Be 'executor code-fixes (cycle 1, round 2, open [MANUAL] 1)'
    }
    It 'a round with [SPEC] and [MANUAL] findings routes to the spec session with both counts' {
      $script:SpecAndManual.Exit | Should-Be 0
      ($script:SpecAndManual.Output -join '') | Should-Be 'spec spec-findings (cycle 1, round 2, open [SPEC] 1, open [MANUAL] 1)'
    }
    It 'APPROVE with an open BLOCKER [MANUAL] finding fails' {
      $script:ManualApprove.Exit | Should-Be 1
      ($script:ManualApprove.Output -join ' ') | Should-MatchString 'APPROVE with 1 open'
    }
    It 'a finding that is REOPENED once stays open after its fix and routes to the spec session' {
      $script:ReopenedOnce.Exit | Should-Be 0
      ($script:ReopenedOnce.Output -join '') | Should-MatchString '^spec not-converging \(cycle 1, round 2, max REOPENED 1\)'
    }
  }

  Context 'the delta review and its observations' {
    BeforeAll {
      $script:DeltaApproved = Invoke-Routing 'review-delta-approve' @{ Approve = $true; NoOpen = $true; Delta = $true } 'delta'
      $script:DeltaObservation = Invoke-Routing 'review-delta-observation' @{ Approve = $true; NoOpen = $true; Delta = $true; Observation = $true } 'delta'
      $script:DeltaFindings = Invoke-Routing 'review-delta-findings' @{ Delta = $true; Observation = $true } 'delta'
      $script:DeltaMissing = Invoke-Routing 'review-delta-missing' @{ Approve = $true; NoOpen = $true } 'delta'
      $script:CycleDeltaLine = Invoke-Routing 'review-cycle-delta-line' @{ Delta = $true }
      $script:CycleObservation = Invoke-Routing 'review-cycle-observation' @{ Approve = $true; NoOpen = $true; Observation = $true }
      $script:BadObservation = Invoke-Routing 'review-delta-bad-observation' @{ Delta = $true; BadObservation = $true } 'delta'
    }
    It 'a delta APPROVE without observations routes to the executor' {
      $script:DeltaApproved.Exit | Should-Be 0
      ($script:DeltaApproved.Output -join '') | Should-Be 'executor approved (cycle 1, round 2)'
    }
    It 'a delta APPROVE with an observation routes to the full reviewer' {
      $script:DeltaObservation.Exit | Should-Be 0
      ($script:DeltaObservation.Output -join '') | Should-Be 'reviewer full-close (cycle 1, round 2, observations 1)'
    }
    It 'a delta round with a finding routes as a cycle round; the observation waits' {
      $script:DeltaFindings.Exit | Should-Be 0
      ($script:DeltaFindings.Output -join '') | Should-Be 'executor code-fixes (cycle 1, round 2)'
    }
    It '-Scope delta without the Scope: delta line fails' {
      $script:DeltaMissing.Exit | Should-Be 1
      ($script:DeltaMissing.Output -join ' ') | Should-BeLikeString "*review.md line 4 does not match the scope delta: write 'Scope: delta'.*"
    }
    It '-Scope cycle with a Scope: delta line fails' {
      $script:CycleDeltaLine.Exit | Should-Be 1
      ($script:CycleDeltaLine.Output -join ' ') | Should-BeLikeString "*review.md line 4 does not match the scope cycle: remove 'Scope: delta'.*"
    }
    It 'a full review with an observation fails' {
      $script:CycleObservation.Exit | Should-Be 1
      ($script:CycleObservation.Output -join ' ') | Should-MatchString 'holds 1 observations'
    }
    It 'an observation heading in another format fails' {
      $script:BadObservation.Exit | Should-Be 1
      ($script:BadObservation.Output -join ' ') | Should-MatchString 'is not .### O<n>'
    }
  }

  Context 'the delta review of a branch fix round' {
    BeforeAll {
      $script:BranchDeltaApproved = Invoke-Routing 'review-branch-delta-approve' @{ Approve = $true; NoOpen = $true; BranchDelta = $true } 'branch-delta'
      $script:BranchDeltaObservation = Invoke-Routing 'review-branch-delta-observation' @{
        Approve = $true; NoOpen = $true; BranchDelta = $true; Observation = $true } 'branch-delta'
      $script:BranchDeltaFindings = Invoke-Routing 'review-branch-delta-findings' @{ BranchDelta = $true } 'branch-delta'
      $script:BranchDeltaMissing = Invoke-Routing 'review-branch-delta-missing' @{ Approve = $true; NoOpen = $true; Branch = $true } 'branch-delta'
      $script:BranchWithDeltaLine = Invoke-Routing 'review-branch-with-delta-line' @{ BranchDelta = $true } 'branch'
    }
    It 'a branch delta APPROVE without observations is a branch approval' {
      ($script:BranchDeltaApproved.Output -join '') | Should-Be 'branch approved (cycle 1)'
    }
    It 'a branch delta APPROVE with an observation routes to the full reviewer' {
      $script:BranchDeltaObservation.Exit | Should-Be 0
      ($script:BranchDeltaObservation.Output -join '') | Should-Be 'reviewer branch-close (cycle 1, round 2, observations 1)'
    }
    It 'a branch delta round with a finding routes as branch findings' {
      ($script:BranchDeltaFindings.Output -join '') | Should-Be 'branch findings (cycle 1)'
    }
    It 'the Scope line must match the branch delta scope, both ways' {
      $script:BranchDeltaMissing.Exit | Should-Be 1
      ($script:BranchDeltaMissing.Output -join ' ') | Should-BeLikeString "*write 'Scope: branch-delta'*"
      $script:BranchWithDeltaLine.Exit | Should-Be 1
      ($script:BranchWithDeltaLine.Output -join ' ') | Should-BeLikeString "*remove 'Scope: branch-delta'*"
    }
  }

  Context 'the scope of a review' {
    BeforeAll {
      $script:BranchApproved = Invoke-Routing 'review-branch-approve' @{ Approve = $true; NoOpen = $true; Branch = $true } 'branch'
      $script:BranchFindings = Invoke-Routing 'review-branch-findings' @{ Branch = $true } 'branch'
      $script:ScopeLate = Invoke-Routing 'review-scope-late' @{ ScopeLate = $true }
      $script:CycleLeftover = Invoke-Routing 'review-cycle-leftover' @{ Branch = $true }
      $script:BranchMissing = Invoke-Routing 'review-branch-missing' @{} 'branch'
      $script:BranchLate = Invoke-Routing 'review-branch-late' @{ ScopeLate = $true } 'branch'
      $script:BranchBadApprove = Invoke-Routing 'review-branch-bad-approve' @{ Approve = $true; Branch = $true } 'branch'
      $script:QuickApproved = Invoke-Routing 'review-quick-approve' @{ Approve = $true; NoOpen = $true; Quick = $true } 'quick'
      $script:QuickFindings = Invoke-Routing 'review-quick-findings' @{ Quick = $true } 'quick'
      $script:QuickMissing = Invoke-Routing 'review-quick-missing' @{} 'quick'
      $script:CycleQuickLine = Invoke-Routing 'review-cycle-quick-line' @{ Quick = $true }
      $script:BranchQuickLine = Invoke-Routing 'review-branch-quick-line' @{ Quick = $true } 'branch'
      $script:QuickBadApprove = Invoke-Routing 'review-quick-bad-approve' @{ Approve = $true; Quick = $true } 'quick'
    }
    It 'a Scope: branch review with APPROVE routes branch approved' {
      $script:BranchApproved.Exit | Should-Be 0
      ($script:BranchApproved.Output -join '') | Should-Be 'branch approved (cycle 1)'
    }
    It 'a Scope: branch review with CHANGES_REQUESTED routes branch findings' {
      $script:BranchFindings.Exit | Should-Be 0
      ($script:BranchFindings.Output -join '') | Should-Be 'branch findings (cycle 1)'
    }
    It '-Scope cycle with a Scope: branch line below line 4 fails' {
      $script:ScopeLate.Exit | Should-Be 1
      ($script:ScopeLate.Output -join ' ') | Should-BeLikeString "*line 4 does not match the scope cycle: write or remove 'Scope: branch'.*"
    }
    It '-Scope cycle with a leftover Scope: branch line fails' {
      $script:CycleLeftover.Exit | Should-Be 1
      ($script:CycleLeftover.Output -join ' ') | Should-BeLikeString "*line 4 does not match the scope cycle: write or remove 'Scope: branch'.*"
    }
    It '-Scope branch without the Scope: branch line fails' {
      $script:BranchMissing.Exit | Should-Be 1
      ($script:BranchMissing.Output -join ' ') | Should-BeLikeString "*line 4 does not match the scope branch: write or remove 'Scope: branch'.*"
    }
    It '-Scope branch with the line below line 4 fails' {
      $script:BranchLate.Exit | Should-Be 1
      ($script:BranchLate.Output -join ' ') | Should-BeLikeString '*line 4 does not match the scope branch*'
    }
    It 'a Scope: branch review with APPROVE and an open MAJOR still fails' {
      $script:BranchBadApprove.Exit | Should-Be 1
      ($script:BranchBadApprove.Output -join ' ') | Should-MatchString 'APPROVE with 1 open'
    }
    It 'a Scope: quick review with APPROVE routes quick approved' {
      $script:QuickApproved.Exit | Should-Be 0
      ($script:QuickApproved.Output -join '') | Should-Be 'quick approved (round 2)'
    }
    It 'a Scope: quick review with an open MAJOR finding routes quick findings' {
      $script:QuickFindings.Exit | Should-Be 0
      ($script:QuickFindings.Output -join '') | Should-Be 'quick findings (round 2)'
    }
    It '-Scope quick without the Scope: quick line fails' {
      $script:QuickMissing.Exit | Should-Be 1
      ($script:QuickMissing.Output -join ' ') | Should-BeLikeString "*review.md line 4 does not match the scope quick: write 'Scope: quick'.*"
    }
    It '-Scope cycle with a Scope: quick line fails' {
      $script:CycleQuickLine.Exit | Should-Be 1
      ($script:CycleQuickLine.Output -join ' ') | Should-BeLikeString "*review.md line 4 does not match the scope cycle: remove 'Scope: quick'.*"
    }
    It '-Scope branch with a Scope: quick line fails' {
      $script:BranchQuickLine.Exit | Should-Be 1
      ($script:BranchQuickLine.Output -join ' ') | Should-BeLikeString "*review.md line 4 does not match the scope branch: remove 'Scope: quick'.*"
    }
    It 'a Scope: quick review with APPROVE and an open MAJOR still fails' {
      $script:QuickBadApprove.Exit | Should-Be 1
      ($script:QuickBadApprove.Output -join ' ') | Should-MatchString 'APPROVE with 1 open'
    }
  }
}
