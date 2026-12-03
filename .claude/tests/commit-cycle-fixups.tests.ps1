#Requires -Version 7
# Deterministic check of the Fixup entries of commit-cycle.ps1: the fixup commit and the autosquash, -Verify, -Squash, and
# each refusal of a Fixup entry. It builds throw-away git repositories and feature folders and runs the real script.
#
# Cases:
# - A Fixup entry is committed with --fixup and folded by the autosquash (same tree, no fixup! commit); a fixup at or below
#   the reviewed SHA stays; a Fixup subject with 0 or 2 matches, a conflict, -Verify, a changed tree, and -Squash.
# - A cancelled Fixup step, a squash base that is no ancestor of HEAD, a cycle of only fixups, a path claimed by two entries.
# Covers: .claude/commit-cycle.ps1, .claude/commit-helpers.ps1, .claude/plan-sections.ps1, .claude/hooks/checkout-helpers.ps1, .claude/run-helpers.ps1, .claude/tree-id.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'commit-cycle.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
    $script:FixedA = 'one|TWO|three|four|five|six|seven|EIGHT'
    function Get-FileText($Case, [string] $Path) { (git -C $Case.Repo show "HEAD:$Path") -join '|' }
  }

  Context 'the fixup commit and the autosquash' {
    BeforeAll {
      $foldCase = New-FixupCase $ScriptsDir 'cc-fold'
      $treeBefore = Get-ScriptTreeId $ScriptsDir $foldCase.Repo
      $script:Folded = Invoke-Commit $ScriptsDir $foldCase
      $script:FoldSubjects = Get-LogSubjects $foldCase
      $script:FoldTreeSame = (Get-ScriptTreeId $ScriptsDir $foldCase.Repo) -eq $treeBefore
      $script:FoldStatusCount = @(git -C $foldCase.Repo status --porcelain).Count
      $script:FoldText = Get-FileText $foldCase 'src/a.cs'
      $script:FoldShort = git -C $foldCase.Repo rev-parse --short HEAD

      $reviewedCase = New-FixupCase $ScriptsDir 'cc-reviewed' @{ Reviewed = $true }
      $script:Kept = Invoke-Commit $ScriptsDir $reviewedCase
      $script:KeptSubjects = Get-LogSubjects $reviewedCase

      $fixupMissing = New-FixupCase $ScriptsDir 'cc-fixup-missing' @{ Subject = 'feature(sample): added z' }
      $script:MissingHead = git -C $fixupMissing.Repo rev-parse HEAD
      $script:Missing = Invoke-Commit $ScriptsDir $fixupMissing
      $script:MissingHeadAfter = git -C $fixupMissing.Repo rev-parse HEAD

      $fixupTwo = New-FixupCase $ScriptsDir 'cc-fixup-two'
      git -C $fixupTwo.Repo commit -q --allow-empty -m 'feature(sample): added a'
      $script:TwoHead = git -C $fixupTwo.Repo rev-parse HEAD
      $script:Two = Invoke-Commit $ScriptsDir $fixupTwo
      $script:TwoHeadAfter = git -C $fixupTwo.Repo rev-parse HEAD

      $twoStepsCase = New-FixupCase $ScriptsDir 'cc-two-steps' @{ TwoSteps = $true }
      $script:TwoSteps = Invoke-Commit $ScriptsDir $twoStepsCase
      $script:TwoStepsSubjects = Get-LogSubjects $twoStepsCase
      $script:TwoStepsStatusCount = @(git -C $twoStepsCase.Repo status --porcelain).Count
      $script:TwoStepsA = Get-FileText $twoStepsCase 'src/a.cs'
      $script:TwoStepsE = git -C $twoStepsCase.Repo show 'HEAD:src/e.cs'

      $cancelledCase = New-FixupCase $ScriptsDir 'cc-cancelled' @{ CancelledFixup = $true }
      $script:Cancelled = Invoke-Commit $ScriptsDir $cancelledCase
      $script:CancelledSubjects = Get-LogSubjects $cancelledCase
      $script:CancelledFiles = @(git -C $cancelledCase.Repo show --name-only --format= HEAD) -join ' '
    }
    It 'a fixup commit folds into its target: 3 commits, no fixup! commit' {
      $script:Folded.Exit | Should-Be 0
      $script:FoldSubjects.Count | Should-Be 3
      $script:FoldSubjects[0] | Should-Be 'feature(sample): added c'
      $script:FoldSubjects[1] | Should-Be 'feature(sample): added b'
      $script:FoldSubjects[2] | Should-Be 'feature(sample): added a'
      @($script:FoldSubjects -match '^fixup!').Count | Should-Be 0
    }
    It 'the tree stays the same after the autosquash' {
      $script:FoldTreeSame | Should-BeTrue
      $script:FoldStatusCount | Should-Be 0
      $script:FoldText | Should-Be $script:FixedA
    }
    It 'a fixup whose target is at or below the reviewed SHA stays a separate commit' {
      $script:Kept.Exit | Should-Be 0
      $script:KeptSubjects.Count | Should-Be 4
      $script:KeptSubjects[1] | Should-Be 'fixup! feature(sample): added a'
    }
    It 'a Fixup subject with no matching commit makes no commit' {
      $script:Missing.Exit | Should-Be 1
      ($script:Missing.Output -join ' ') | Should-BeLikeString "*the Fixup subject 'feature(sample): added z' matches no commit*"
      $script:MissingHeadAfter | Should-Be $script:MissingHead
    }
    It 'a Fixup subject with 2 matching commits makes no commit' {
      $script:Two.Exit | Should-Be 1
      ($script:Two.Output -join ' ') | Should-BeLikeString '*matches 2 commits of*'
      $script:TwoHeadAfter | Should-Be $script:TwoHead
    }
    It 'two Fixup steps with the same subject and different files each get a fixup commit, and the checkout is clean' {
      $script:TwoSteps.Exit | Should-Be 0
      $script:TwoStepsSubjects.Count | Should-Be 3
      $script:TwoStepsStatusCount | Should-Be 0
      $script:TwoStepsA | Should-Be $script:FixedA
      $script:TwoStepsE | Should-Be 'class E {}'
    }
    It 'the printed commit lines hold the SHAs of the history after the autosquash' {
      $script:Folded.Output.Count | Should-Be 1
      $script:Folded.Output[0] | Should-Be "$($script:FoldShort) feature(sample): added c"
    }
    It 'a cancelled Fixup step and a plain step with the same file: the file goes in the group commit' {
      $script:Cancelled.Exit | Should-Be 0
      $script:CancelledSubjects.Count | Should-Be 3
      $script:CancelledSubjects[0] | Should-Be 'feature(sample): added c'
      $script:CancelledFiles | Should-Be 'src/a.cs src/c.cs'
    }
  }

  Context 'a conflict, -Verify, and -Squash' {
    BeforeAll {
      $conflictCase = New-FixupCase $ScriptsDir 'cc-conflict' @{ Conflict = $true }
      $conflictTree = Get-ScriptTreeId $ScriptsDir $conflictCase.Repo
      $script:Conflicted = Invoke-Commit $ScriptsDir $conflictCase
      $gitDir = (git -C $conflictCase.Repo rev-parse --absolute-git-dir)
      $script:RebaseInProgress = Test-Path (Join-Path $gitDir 'rebase-merge')
      try {
        $env:GIT_EDITOR = 'true'
        for ($round = 0; $round -lt 5 -and (Test-Path (Join-Path $gitDir 'rebase-merge')); $round++) {
          Set-Content (Join-Path $conflictCase.Repo 'src/a.cs') @('one', 'deux', 'three', 'four', 'five', 'six', 'seven', 'eight')
          git -C $conflictCase.Repo add -A
          git -C $conflictCase.Repo rebase --continue 2>&1 | Out-Null
        }
      } finally {
        Remove-Item Env:GIT_EDITOR -ErrorAction SilentlyContinue
      }
      $script:Verified = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($conflictCase.Folder, '-Repo', $conflictCase.Repo, '-Verify')
      $script:VerifiedTreeSame = (Get-ScriptTreeId $ScriptsDir $conflictCase.Repo) -eq $conflictTree

      $treeChanged = New-FixupCase $ScriptsDir 'cc-tree'
      [void](Invoke-Commit $ScriptsDir $treeChanged)
      Add-Content (Join-Path $treeChanged.Repo 'src/a.cs') '// edited after the autosquash'
      Save-Commit $treeChanged.Repo 'feature(sample): edited a'
      $script:ChangedVerify = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($treeChanged.Folder, '-Repo', $treeChanged.Repo, '-Verify')

      $squashCase = New-FixupCase $ScriptsDir 'cc-squash' @{ Reviewed = $true }
      [void](Invoke-Commit $ScriptsDir $squashCase)
      $script:Squashed = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($squashCase.Folder, '-Repo', $squashCase.Repo, '-Squash')
      $script:SquashSubjects = Get-LogSubjects $squashCase
      $script:SquashText = Get-FileText $squashCase 'src/a.cs'

      $squashNoResults = New-FixupCase $ScriptsDir 'cc-squash-noresults' @{ Reviewed = $true }
      [void](Invoke-Commit $ScriptsDir $squashNoResults)
      Remove-Item -Recurse -Force (Join-Path $squashNoResults.Repo '.git/claude-runs')
      $script:SquashedNoResults = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($squashNoResults.Folder, '-Repo', $squashNoResults.Repo, '-Squash')
      $script:SquashNoResultsSubjects = Get-LogSubjects $squashNoResults
      $script:SquashNoResultsText = Get-FileText $squashNoResults 'src/a.cs'

      $noTreeCase = New-FixupCase $ScriptsDir 'cc-no-tree'
      $script:NoTree = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($noTreeCase.Folder, '-Repo', $noTreeCase.Repo, '-Verify')
      $script:DirtySquash = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($noTreeCase.Folder, '-Repo', $noTreeCase.Repo, '-Squash')

      $strandedCase = New-FixupCase $ScriptsDir 'cc-stranded'
      $targetSha = git -C $strandedCase.Repo log --format=%H --grep 'added a' -1
      git -C $strandedCase.Repo add -A
      git -C $strandedCase.Repo commit -q --fixup=$targetSha
      $strandedGitDir = git -C $strandedCase.Repo rev-parse --absolute-git-dir
      [IO.File]::WriteAllText((Join-Path $strandedGitDir 'claude-autosquash-tree.txt'),
        "$(git -C $strandedCase.Repo rev-parse 'HEAD^{tree}')`n$($strandedCase.Base)`n")
      $script:Stranded = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($strandedCase.Folder, '-Repo', $strandedCase.Repo, '-Verify')
    }
    It 'an autosquash conflict names the file and leaves the rebase in progress' {
      $script:Conflicted.Exit | Should-Be 1
      $script:Conflicted.Output | Should-ContainCollection 'autosquash conflict: src/a.cs'
      ($script:Conflicted.Output -join ' ') | Should-BeLikeString '*resolve, git add, git -c core.editor=true rebase --continue, then run commit-cycle.ps1 -Verify*'
      $script:RebaseInProgress | Should-BeTrue
    }
    It '-Verify passes after a manual rebase --continue' {
      $script:Verified.Exit | Should-Be 0
      $script:VerifiedTreeSame | Should-BeTrue
    }
    It '-Verify fails when the HEAD tree differs from the stored tree' {
      $script:ChangedVerify.Exit | Should-Be 1
      ($script:ChangedVerify.Output -join ' ') | Should-BeLikeString '*the HEAD tree changed in the autosquash.*'
    }
    It '-Squash folds a fixup below the reviewed SHA and keeps the tree' {
      $script:Squashed.Exit | Should-Be 0
      $script:SquashSubjects.Count | Should-Be 3
      @($script:SquashSubjects -match '^fixup!').Count | Should-Be 0
      $script:SquashText | Should-Be $script:FixedA
    }
    It '-Squash passes without a stored result and folds the fixup' {
      $script:SquashedNoResults.Exit | Should-Be 0
      $script:SquashNoResultsSubjects.Count | Should-Be 3
      @($script:SquashNoResultsSubjects -match '^fixup!').Count | Should-Be 0
      $script:SquashNoResultsText | Should-Be $script:FixedA
    }
    It '-Verify without a stored tree reports it' {
      $script:NoTree.Exit | Should-Be 1
      ($script:NoTree.Output -join ' ') | Should-BeLikeString '*no stored autosquash tree.*'
    }
    It '-Squash on a dirty checkout stops' {
      $script:DirtySquash.Exit | Should-Be 1
      ($script:DirtySquash.Output -join ' ') | Should-BeLikeString '*the checkout is not clean.*'
    }
    It '-Verify fails when a fixup! commit with its target above the squash base stays' {
      $script:Stranded.Exit | Should-Be 1
      ($script:Stranded.Output -join ' ') | Should-BeLikeString '*a fixup! commit stays above *: * fixup! feature(sample): added a*'
    }
  }

  Context 'a squash base that is no ancestor of HEAD' {
    BeforeAll {
      $staleCase = New-FixupCase $ScriptsDir 'cc-stale-mark' @{ StaleMark = $true }
      $script:StaleHead = git -C $staleCase.Repo rev-parse HEAD
      $script:Stale = Invoke-Commit $ScriptsDir $staleCase
      $script:StaleHeadAfter = git -C $staleCase.Repo rev-parse HEAD
      $stalePlan = Join-Path $staleCase.Folder 'plan.md'
      Set-Content $stalePlan (Get-Content $stalePlan | Where-Object { $_ -notmatch '^Reviewed by Artur:' })
      $script:AfterRemoval = Invoke-Commit $ScriptsDir $staleCase
      $script:AfterRemovalCount = (Get-LogSubjects $staleCase).Count

      $staleVerifyCase = New-FixupCase $ScriptsDir 'cc-stale-verify'
      $staleVerifyGitDir = git -C $staleVerifyCase.Repo rev-parse --absolute-git-dir
      [IO.File]::WriteAllText((Join-Path $staleVerifyGitDir 'claude-autosquash-tree.txt'),
        "$(git -C $staleVerifyCase.Repo rev-parse 'HEAD^{tree}')`n0123456789012345678901234567890123456789`n")
      $script:StaleVerify = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($staleVerifyCase.Folder, '-Repo', $staleVerifyCase.Repo, '-Verify')
    }
    It 'a Reviewed by Artur SHA that is no ancestor of HEAD makes no commit' {
      $script:Stale.Exit | Should-Be 1
      $script:Stale.Output | Should-ContainCollection 'the squash base 0123456 is no ancestor of HEAD.'
      $script:StaleHeadAfter | Should-Be $script:StaleHead
    }
    It 'after the mark line is removed, the same plan commits' {
      $script:AfterRemoval.Exit | Should-Be 0
      $script:AfterRemovalCount | Should-Be 3
    }
    It '-Verify fails when the stored squash base is no ancestor of HEAD' {
      $script:StaleVerify.Exit | Should-Be 1
      $script:StaleVerify.Output | Should-ContainCollection 'the squash base 0123456 is no ancestor of HEAD.'
    }
  }

  Context 'a cycle of only fixups and the paths of the entries' {
    BeforeAll {
      $fixupOnlyCase = New-FixupCase $ScriptsDir 'cc-fixup-only' @{ FixupOnly = $true; NoCommitLine = $true }
      $script:FixupOnlyRun = Invoke-Commit $ScriptsDir $fixupOnlyCase
      $script:FixupOnlySubjects = Get-LogSubjects $fixupOnlyCase
      $script:FixupOnlyStatusCount = @(git -C $fixupOnlyCase.Repo status --porcelain).Count
      $script:FixupOnlyText = Get-FileText $fixupOnlyCase 'src/a.cs'

      $noCommitLineCase = New-FixupCase $ScriptsDir 'cc-no-commit-line' @{ NoCommitLine = $true }
      $script:NoCommitHead = git -C $noCommitLineCase.Repo rev-parse HEAD
      $script:NoCommitLine = Invoke-Commit $ScriptsDir $noCommitLineCase
      $script:NoCommitHeadAfter = git -C $noCommitLineCase.Repo rev-parse HEAD

      $twoSubjectsCase = New-FixupCase $ScriptsDir 'cc-two-subjects' @{ TwoSteps = $true; Step3Subject = 'feature(sample): added b'; Step3Files = '`src/a.cs`' }
      $script:TwoSubjectsHead = git -C $twoSubjectsCase.Repo rev-parse HEAD
      $script:TwoSubjects = Invoke-Commit $ScriptsDir $twoSubjectsCase
      $script:TwoSubjectsHeadAfter = git -C $twoSubjectsCase.Repo rev-parse HEAD

      $sameSubjectCase = New-FixupCase $ScriptsDir 'cc-same-subject' @{ TwoSteps = $true; Step3Files = '`src/a.cs`' }
      $script:SameSubject = Invoke-Commit $ScriptsDir $sameSubjectCase

      $inlinePlainCase = New-FixupCase $ScriptsDir 'cc-inline-plain' @{
        DeviationLines = @('*   Inline fix 1: changed c. Fixup: feature(sample): added a; files: `src/c.cs`') }
      $script:InlinePlainHead = git -C $inlinePlainCase.Repo rev-parse HEAD
      $script:InlinePlain = Invoke-Commit $ScriptsDir $inlinePlainCase
      $script:InlinePlainHeadAfter = git -C $inlinePlainCase.Repo rev-parse HEAD

      $browserCase = New-FixupCase $ScriptsDir 'cc-browser-step' @{ FixupOnly = $true; NoCommitLine = $true; BrowserStep = $true }
      $script:Browser = Invoke-Commit $ScriptsDir $browserCase
      $script:BrowserSubjects = Get-LogSubjects $browserCase

      $basedCase = New-FixupCase $ScriptsDir 'cc-plan-base' @{ FixupOnly = $true; BaseLine = $true; CommitLine = 'Commit code: feature(sample): added a' }
      git -C $basedCase.Repo branch -f develop (git -C $basedCase.Repo rev-parse 'HEAD~1')
      $script:Based = Invoke-Commit $ScriptsDir $basedCase

      $stepPlainCase = New-FixupCase $ScriptsDir 'cc-step-plain' @{ PlainShares = $true }
      $script:StepPlainHead = git -C $stepPlainCase.Repo rev-parse HEAD
      $script:StepPlain = Invoke-Commit $ScriptsDir $stepPlainCase
      $script:StepPlainHeadAfter = git -C $stepPlainCase.Repo rev-parse HEAD

      $inlineStepCase = New-FixupCase $ScriptsDir 'cc-inline-step' @{
        DeviationLines = @('*   Inline fix 1: changed a. Fixup: feature(sample): added b; files: `src/a.cs`') }
      $script:InlineStep = Invoke-Commit $ScriptsDir $inlineStepCase
    }
    It 'a fixup-only cycle without a Commit line makes only the fixup commit and folds it' {
      $script:FixupOnlyRun.Exit | Should-Be 0
      $script:FixupOnlySubjects.Count | Should-Be 2
      @($script:FixupOnlySubjects -match '^fixup!').Count | Should-Be 0
      $script:FixupOnlyStatusCount | Should-Be 0
      $script:FixupOnlyText | Should-Be $script:FixedA
    }
    It 'a cycle with a fixup step and a plain step without a Commit line makes no commit' {
      $script:NoCommitLine.Exit | Should-Be 1
      ($script:NoCommitLine.Output -join ' ') | Should-BeLikeString '*src/c.cs needs a Commit code line.*'
      $script:NoCommitHeadAfter | Should-Be $script:NoCommitHead
    }
    It 'a path in two fixup entries with different subjects makes no commit' {
      $script:TwoSubjects.Exit | Should-Be 1
      $script:TwoSubjects.Output | Should-ContainCollection "Cycle 1: src/a.cs is in the Fixup entries of 'feature(sample): added a' and 'feature(sample): added b'."
      $script:TwoSubjectsHeadAfter | Should-Be $script:TwoSubjectsHead
    }
    It 'two fixup entries with the same subject and the same path pass' { $script:SameSubject.Exit | Should-Be 0 }
    It 'a path in an inline fix with Fixup and in a plain step makes no commit' {
      $script:InlinePlain.Exit | Should-Be 1
      $script:InlinePlain.Output | Should-ContainCollection 'Cycle 1: src/c.cs is in an inline fix with Fixup and in Step 2 without Fixup.'
      $script:InlinePlainHeadAfter | Should-Be $script:InlinePlainHead
    }
    It 'a Fixup step and a step with Files: none commit as a fixup only' {
      $script:Browser.Exit | Should-Be 0
      $script:BrowserSubjects.Count | Should-Be 2
      $script:BrowserSubjects[0] | Should-Be 'feature(sample): added b'
    }
    It 'a Commit line without changed files is done by a commit since the Base: line of the plan' { $script:Based.Exit | Should-Be 0 }
    It 'a path in a fixup step and in a plain step makes no commit' {
      $script:StepPlain.Exit | Should-Be 1
      $script:StepPlain.Output | Should-ContainCollection 'Cycle 1: Step 1: src/a.cs is in a Fixup step and in Step 2 without Fixup.'
      $script:StepPlainHeadAfter | Should-Be $script:StepPlainHead
    }
    It 'a path in a fixup step and in an inline fix with another subject makes no commit' {
      $script:InlineStep.Exit | Should-Be 1
      $script:InlineStep.Output | Should-ContainCollection "Cycle 1: src/a.cs is in the Fixup entries of 'feature(sample): added a' and 'feature(sample): added b'."
    }
  }

  Context 'a case-only rename' {
    BeforeAll {
      # A repo with core.ignorecase=true and docs/A.md in a commit; the work tree renames it to docs/a.md (git mv) and
      # changes its text. -IsFixup puts both paths into a Fixup step; else into a plain step with a Commit docs line.
      function New-RenameCase([string] $Name, [bool] $IsFixup) {
        $repoDir = New-Repo "$Name-repo"
        git -C $repoDir config core.ignorecase true
        New-Item -ItemType Directory -Force (Join-Path $repoDir 'docs') | Out-Null
        Set-Content (Join-Path $repoDir 'base.txt') 'base'
        Save-Commit $repoDir 'base'
        git -C $repoDir branch develop
        $base = git -C $repoDir rev-parse HEAD
        Set-Content (Join-Path $repoDir 'docs/A.md') 'old text'
        Save-Commit $repoDir 'feature(sample): added docs'
        git -C $repoDir mv docs/A.md docs/a.md 2>&1 | Out-Null
        Set-Content (Join-Path $repoDir 'docs/a.md') 'new text'

        $folder = Join-Path $TestDrive "$Name-folder"
        New-Item -ItemType Directory -Force $folder | Out-Null
        $stepLines = if ($IsFixup) { @('Spec: **Feature A**, AC1.', '', '- [x] Step 1: Rename docs.', '    *   Files: `docs/A.md`, `docs/a.md`',
            '    *   Fixup: feature(sample): added docs') } else { @('Spec: **Feature A**, AC1.', 'Commit docs: feature(docs): renamed the docs file', '',
            '- [x] Step 1: Rename docs.', '    *   Files: `docs/A.md`, `docs/a.md`') }
        Set-Content (Join-Path $folder 'plan.md') (@('Cycle: 1', '', '# Plan', '', '### Cycle 1', '') + $stepLines + @('', '#### Deviations', ''))
        Set-Content (Join-Path $folder 'review.md') @('Cycle: 1', 'Round: 1', "Reviewed tree: $(Get-ScriptTreeId $ScriptsDir $repoDir)", '',
          '## Open', '', '## Closed', '', '## Summary', '', '| Severity | [CODE] | [SPEC] |', '|---|---|---|',
          '| BLOCKER | 0 | 0 |', '| MAJOR | 0 | 0 |', '| MINOR | 0 | 0 |', '', 'Verdict: APPROVE')
        @{ Folder = $folder; Repo = $repoDir; Base = $base }
      }

      $fixupRename = New-RenameCase 'cc-rename-fixup' $true
      $script:RenameFixupRun = Invoke-Commit $ScriptsDir $fixupRename
      $script:RenameFixupFiles = @(git -C $fixupRename.Repo ls-tree --name-only HEAD docs/)
      $script:RenameFixupStatus = @(git -C $fixupRename.Repo status --porcelain).Count
      $script:RenameFixupText = (git -C $fixupRename.Repo show 'HEAD:docs/a.md') -join '|'

      $plainRename = New-RenameCase 'cc-rename-plain' $false
      $script:RenamePlainRun = Invoke-Commit $ScriptsDir $plainRename
      $script:RenamePlainFiles = @(git -C $plainRename.Repo ls-tree --name-only HEAD docs/)
      $script:RenamePlainStatus = @(git -C $plainRename.Repo status --porcelain).Count
    }
    It 'a fixup step with a case-only rename commits the rename and leaves a clean checkout' {
      $script:RenameFixupRun.Exit | Should-Be 0
      $script:RenameFixupFiles | Should-BeCollection @('docs/a.md')
      $script:RenameFixupText | Should-Be 'new text'
      $script:RenameFixupStatus | Should-Be 0
    }
    It 'a plain step with a case-only rename commits the rename and leaves a clean checkout' {
      $script:RenamePlainRun.Exit | Should-Be 0
      $script:RenamePlainFiles | Should-BeCollection @('docs/a.md')
      $script:RenamePlainStatus | Should-Be 0
    }
  }
}
