#Requires -Version 7
# Deterministic check of next-review.ps1. It builds a throw-away git repository and a feature folder, and runs the real
# script.
#
# Cases: round 1 without review.md and with a review.md of an older cycle; an open [SPEC] or [MANUAL] finding waits; an
# unchanged tree skips; -Revised asks for a full review; a changed package file or migration asks for a full review; any
# other change goes to the delta reviewer with the next round. -Branch: a full branch review without an approved tree or
# with -Full; the change since the approved tree; a skip of an unchanged tree; the fix round of branch findings goes to
# the delta reviewer, waits for an open [SPEC] finding, and goes to the full reviewer for a package change.
# Covers: .claude/next-review.ps1, .claude/tree-id.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'next-review.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')

    # A repo with one commit, a feature folder with plan.md (Cycle: 2), and review.md of cycle 2 that reviewed the
    # current tree. $Change: NoReview, ReviewCycle, Open (a heading line in ## Open), Edit (a path to change after the
    # review).
    function New-ReviewCase([string] $Name, [hashtable] $Change = @{}) {
      $repo = New-Repo "$Name-repo"
      New-Item -ItemType Directory -Force (Join-Path $repo 'src/Migrations') | Out-Null
      Set-Content (Join-Path $repo 'src/a.cs') 'a'
      Set-Content (Join-Path $repo 'src/App.csproj') '<Project />'
      Set-Content (Join-Path $repo 'src/Migrations/0001.cs') 'm'
      Save-Commit $repo 'base'
      $folder = Join-Path $TestDrive "$Name-folder"
      New-Item -ItemType Directory -Force $folder | Out-Null
      $branchLine = if ($Change['BranchReviewed']) { "Branch reviewed: $(Get-ScriptTreeId $ScriptsDir $repo)" } else { '' }
      $cycleHeadings = if ($Change['CycleHeadings']) { $Change['CycleHeadings'] } else { @() }
      Set-Content (Join-Path $folder 'plan.md') (@('Cycle: 2', $branchLine, '', '# Plan') + $cycleHeadings)
      if (-not $Change['NoReview']) {
        $reviewCycle = if ($Change['ReviewCycle']) { $Change['ReviewCycle'] } else { 2 }
        $tree = Get-ScriptTreeId $ScriptsDir $repo
        $open = if ($Change['Open']) { @($Change['Open'], '*   Status: NEW', '') } else { @() }
        $reviewRound = if ($null -ne $Change['Round']) { $Change['Round'] } else { 3 }
        $scopeLine = if ($Change['Scope']) { "Scope: $($Change['Scope'])" } else { '' }
        Set-Content (Join-Path $folder 'review.md') (@("Cycle: $reviewCycle", "Round: $reviewRound", "Reviewed tree: $tree", $scopeLine,
            '## Open', '') + $open + @('## Closed', '', "Verdict: $(if ($Change['Verdict']) { $Change['Verdict'] } else { 'CHANGES_REQUESTED' })"))
      }
      if ($Change['Edit']) { Add-Content (Join-Path $repo $Change['Edit']) 'changed' }
      @{ Repo = $repo; Folder = $folder }
    }

    function Invoke-NextReview([string] $Name, [hashtable] $Change = @{}, [string[]] $Extra = @()) {
      $case = New-ReviewCase $Name $Change
      Invoke-Script $ScriptsDir 'next-review.ps1' (@($case.Folder, '-Repo', $case.Repo) + $Extra)
    }
  }

  Context 'the next review task' {
    BeforeAll {
      $script:NoReview = Invoke-NextReview 'no-review' @{ NoReview = $true }
      $script:OldCycle = Invoke-NextReview 'old-cycle' @{ ReviewCycle = 1; Edit = 'src/a.cs' }
      $script:OpenSpec = Invoke-NextReview 'open-spec' @{ Open = '### F2 MAJOR [SPEC] The spec has a gap'; Edit = 'src/a.cs' }
      $script:OpenManual = Invoke-NextReview 'open-manual' @{ Open = '### F3 BLOCKER [MANUAL] The migration is not applied' }
      $script:OpenCode = Invoke-NextReview 'open-code' @{ Open = '### F1 MAJOR [CODE] The save ignores the version'; Edit = 'src/a.cs' }
      $script:Unchanged = Invoke-NextReview 'unchanged'
      $script:Revised = Invoke-NextReview 'revised' @{ Edit = 'src/a.cs' } @('-Revised')
      $script:Package = Invoke-NextReview 'package' @{ Edit = 'src/App.csproj' }
      $script:Migration = Invoke-NextReview 'migration' @{ Edit = 'src/Migrations/0001.cs' }
      $script:AfterQuick = Invoke-NextReview 'after-quick' @{ Scope = 'quick'; Open = '### F2 MAJOR [SPEC] The spec has a gap'; Edit = 'src/a.cs' }
      $script:AfterBranch = Invoke-NextReview 'after-branch' @{ Scope = 'branch'; Verdict = 'APPROVE'; Edit = 'src/a.cs' }
      $script:BranchFixCycle = Invoke-NextReview 'branch-fix-cycle' @{
        Scope = 'branch'; ReviewCycle = 1; Open = '### F7 MAJOR [CODE] The helper is a duplicate'; Edit = 'src/a.cs' }
      $script:BranchFixCyclePackage = Invoke-NextReview 'branch-fix-cycle-package' @{
        Scope = 'branch-delta'; Open = '### F7 MAJOR [CODE] The helper is a duplicate'; Edit = 'src/App.csproj' }
      $script:AfterCheckpoint = Invoke-NextReview 'after-checkpoint' @{ Round = 0; Edit = 'src/a.cs' }
      $script:CheckpointManual = Invoke-NextReview 'checkpoint-manual' @{
        Round = 0; Open = '### F3 BLOCKER [MANUAL] The migration is not applied'; Edit = 'src/a.cs' }
      $script:CheckpointUnchanged = Invoke-NextReview 'checkpoint-unchanged' @{ Round = 0 }
    }
    It 'a checkpoint [MANUAL] finding of the cycle waits, also before round 1' {
      ($script:CheckpointManual.Output -join '') | Should-Be 'wait open-findings (open [SPEC] 0, open [MANUAL] 1)'
    }
    It 'checkpoints only, with the checkpoint tree equal to the checkout, still means a full round 1' {
      ($script:CheckpointUnchanged.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'a review.md of a quick review means a full round 1, before its open findings' {
      ($script:AfterQuick.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'a review.md of an approved branch review means a full round 1' {
      ($script:AfterBranch.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'the fix cycle of branch findings goes to the branch fix round, not to a cycle review' {
      ($script:BranchFixCycle.Output -join '') | Should-Be 'delta branch (round 4)'
      ($script:BranchFixCyclePackage.Output -join '') | Should-MatchString '^full branch-since \([0-9a-f]{40}\)$'
    }
    It 'a review.md of checkpoints only (Round: 0) means a full round 1' {
      ($script:AfterCheckpoint.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'without review.md the round is a full round 1' {
      $script:NoReview.Exit | Should-Be 0
      ($script:NoReview.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'a review.md of an older cycle means a full round 1' {
      ($script:OldCycle.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'an open [SPEC] finding waits, also when the code changed' {
      ($script:OpenSpec.Output -join '') | Should-Be 'wait open-findings (open [SPEC] 1, open [MANUAL] 0)'
    }
    It 'an open [MANUAL] finding waits' {
      ($script:OpenManual.Output -join '') | Should-Be 'wait open-findings (open [SPEC] 0, open [MANUAL] 1)'
    }
    It 'an open [CODE] finding with a changed tree goes to the delta reviewer with the next round' {
      $script:OpenCode.Exit | Should-Be 0
      ($script:OpenCode.Output -join '') | Should-Be 'delta (cycle 2, round 4)'
    }
    It 'an unchanged tree skips the review' {
      ($script:Unchanged.Output -join '') | Should-MatchString '^skip unchanged-tree \([0-9a-f]{40}\)$'
    }
    It '-Revised asks for a full review' {
      ($script:Revised.Output -join '') | Should-Be 'full revised (cycle 2)'
    }
    It 'a changed package file or migration asks for a full review' {
      ($script:Package.Output -join '') | Should-Be 'full contract-change (src/App.csproj)'
      ($script:Migration.Output -join '') | Should-Be 'full contract-change (src/Migrations/0001.cs)'
    }
    It 'round 1 of the last cycle is the branch review, and a cycle before it keeps its cycle review' {
      $last = @('### Cycle 1', '### Cycle 2')
      $notLast = @('### Cycle 1', '### Cycle 2', '### Cycle 3')
      $first = Invoke-NextReview 'last-cycle-first' @{ NoReview = $true; CycleHeadings = $last }
      $since = Invoke-NextReview 'last-cycle-since' @{ ReviewCycle = 1; Verdict = 'APPROVE'; BranchReviewed = $true
        Edit = 'src/a.cs'; CycleHeadings = $last }
      $checkpoint = Invoke-NextReview 'last-cycle-checkpoint' @{ Round = 0; Verdict = 'APPROVE'; Edit = 'src/a.cs'; CycleHeadings = $last }
      $middle = Invoke-NextReview 'middle-cycle' @{ NoReview = $true; CycleHeadings = $notLast }
      ($first.Output -join '') | Should-Be 'full branch'
      ($since.Output -join '') | Should-MatchString '^full branch-since \([0-9a-f]{40}\)$'
      ($checkpoint.Output -join '') | Should-Be 'full branch'
      ($middle.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
    It 'a review.md of an approved branch delta review means a full round 1' {
      $result = Invoke-NextReview 'after-branch-delta' @{ Scope = 'branch-delta'; Verdict = 'APPROVE'; Edit = 'src/a.cs' }
      ($result.Output -join '') | Should-Be 'full round-1 (cycle 2)'
    }
  }

  Context 'the branch review task (-Branch)' {
    BeforeAll {
      $approved = @{ Scope = 'branch'; Verdict = 'APPROVE'; BranchReviewed = $true }
      $script:FirstBranch = Invoke-NextReview 'branch-first' @{ Scope = 'branch'; Verdict = 'APPROVE'; Edit = 'src/a.cs' } @('-Branch')
      $script:SinceApproved = Invoke-NextReview 'branch-since' ($approved + @{ Edit = 'src/a.cs' }) @('-Branch')
      $script:ApprovedUnchanged = Invoke-NextReview 'branch-unchanged' $approved @('-Branch')
      $script:FullAsked = Invoke-NextReview 'branch-full' ($approved + @{ Edit = 'src/a.cs' }) @('-Branch', '-Full')
      $fixRound = @{ Scope = 'branch'; Open = '### F7 MAJOR [CODE] The helper is a duplicate' }
      $script:FixDelta = Invoke-NextReview 'branch-fix' ($fixRound + @{ Edit = 'src/a.cs' }) @('-Branch')
      $script:FixDeltaAgain = Invoke-NextReview 'branch-fix-again' @{ Scope = 'branch-delta'
        Open = '### F7 MAJOR [CODE] The helper is a duplicate'; Edit = 'src/a.cs' } @('-Branch')
      $script:FixUnchanged = Invoke-NextReview 'branch-fix-unchanged' $fixRound @('-Branch')
      $script:FixPackage = Invoke-NextReview 'branch-fix-package' ($fixRound + @{ Edit = 'src/App.csproj' }) @('-Branch')
      $script:FixSpec = Invoke-NextReview 'branch-fix-spec' @{ Scope = 'branch'
        Open = '### F8 MAJOR [SPEC] The spec has a gap'; Edit = 'src/a.cs' } @('-Branch')
      $script:FixFull = Invoke-NextReview 'branch-fix-full' ($fixRound + @{ Edit = 'src/a.cs'; BranchReviewed = $true }) @('-Branch', '-Full')
    }
    It 'without a Branch reviewed line the branch review is full' {
      ($script:FirstBranch.Output -join '') | Should-Be 'full branch'
    }
    It 'after an approved branch review only the change since the approved tree is reviewed' {
      ($script:SinceApproved.Output -join '') | Should-MatchString '^full branch-since \([0-9a-f]{40}\)$'
    }
    It 'an approved tree equal to the checkout skips the review' {
      ($script:ApprovedUnchanged.Output -join '') | Should-MatchString '^skip unchanged-tree \([0-9a-f]{40}\)$'
    }
    It '-Full gives a full branch review, also in a fix round' {
      ($script:FullAsked.Output -join '') | Should-Be 'full branch'
      ($script:FixFull.Output -join '') | Should-Be 'full branch'
    }
    It 'the fix round of branch findings goes to the delta reviewer with the next round' {
      ($script:FixDelta.Output -join '') | Should-Be 'delta branch (round 4)'
      ($script:FixDeltaAgain.Output -join '') | Should-Be 'delta branch (round 4)'
    }
    It 'an unchanged fix round skips, and an open [SPEC] branch finding waits' {
      ($script:FixUnchanged.Output -join '') | Should-MatchString '^skip unchanged-tree \([0-9a-f]{40}\)$'
      ($script:FixSpec.Output -join '') | Should-Be 'wait open-findings (open [SPEC] 1, open [MANUAL] 0)'
    }
    It 'a fix round that changes a package file goes to the full reviewer since the reviewed tree' {
      ($script:FixPackage.Output -join '') | Should-MatchString '^full branch-since \([0-9a-f]{40}\)$'
    }
  }
}
