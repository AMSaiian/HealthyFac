#Requires -Version 7
# Deterministic check of next-review.ps1. It builds a throw-away git repository and a feature folder, and runs the real
# script.
#
# Cases: round 1 without review.md and with a review.md of an older cycle; an open [SPEC] or [MANUAL] finding waits; an
# unchanged tree skips; -Revised asks for a full review; a changed package file or migration asks for a full review; any
# other change goes to the delta reviewer with the next round.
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
      Set-Content (Join-Path $folder 'plan.md') @('Cycle: 2', '', '# Plan')
      if (-not $Change['NoReview']) {
        $reviewCycle = if ($Change['ReviewCycle']) { $Change['ReviewCycle'] } else { 2 }
        $tree = Get-ScriptTreeId $ScriptsDir $repo
        $open = if ($Change['Open']) { @($Change['Open'], '*   Status: NEW', '') } else { @() }
        $reviewRound = if ($null -ne $Change['Round']) { $Change['Round'] } else { 3 }
        $scopeLine = if ($Change['Scope']) { "Scope: $($Change['Scope'])" } else { '' }
        Set-Content (Join-Path $folder 'review.md') (@("Cycle: $reviewCycle", "Round: $reviewRound", "Reviewed tree: $tree", $scopeLine,
            '## Open', '') + $open + @('## Closed', '', 'Verdict: CHANGES_REQUESTED'))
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
      $script:AfterBranch = Invoke-NextReview 'after-branch' @{ Scope = 'branch'; Edit = 'src/a.cs' }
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
    It 'a review.md of a branch review means a full round 1' {
      ($script:AfterBranch.Output -join '') | Should-Be 'full round-1 (cycle 2)'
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
  }
}
