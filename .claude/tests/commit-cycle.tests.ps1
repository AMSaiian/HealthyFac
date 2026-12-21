#Requires -Version 7
# Deterministic check of the group commits of commit-cycle.ps1 and of each refusal. It builds throw-away git repositories
# and feature folders and runs the real script.
#
# Cases:
# - An approved cycle is committed as one commit for each group (tooling, docs, code) with the subject only, nothing is
#   pushed, a rerun makes no commit; a file moved with git mv is committed with both paths.
# - The last cycle with a waiting or a blocked browser check step makes no commit; a middle cycle commits.
# - The run need of the changed areas: a last cycle without a passed full run of the current tree of the backend area makes
#   no commit (also with only a Filtered run or a Verification result, or an affected result); a cycle that is not the last
#   one commits with a passed affected result; -Verify reads no result.
# - Each refusal (no APPROVE, another cycle, a changed tree, a changed file without a Commit line, a Commit line without a
#   changed file, a bad subject) changes nothing.
# Covers: .claude/commit-cycle.ps1, .claude/commit-helpers.ps1, .claude/plan-sections.ps1, .claude/hooks/checkout-helpers.ps1, .claude/run-helpers.ps1, .claude/tree-id.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

BeforeDiscovery {
  $script:RefusalCases = @(
    @('cc-verdict', @{ ChangesRequested = $true }, 'no Verdict: APPROVE'),
    @('cc-cycle', @{ ReviewCycle = 2 }, 'is for cycle 2'),
    @('cc-late', @{ LateChange = $true }, 'is not the Reviewed tree'),
    @('cc-nodocscommit', @{ NoDocsCommit = $true }, 'docs/b.md needs a Commit docs line'),
    @('cc-nodocschange', @{ NoDocsChange = $true }, 'the Commit docs line has no changed files'),
    @('cc-subject', @{ BadSubject = $true }, "is not '<feature|bug>")) |
      ForEach-Object { @{ Case = $_[0]; Change = $_[1]; Reason = $_[2] } }
}

Describe 'commit-cycle.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
  }

  Context 'a waiting or a blocked browser check step' {
    BeforeAll {
      $waitingLast = New-CommitCase $ScriptsDir 'cc-waiting-last' @{ WaitingBrowser = $true }
      $script:WaitingLastHead = git -C $waitingLast.Repo rev-parse HEAD
      $script:WaitingLastRun = Invoke-Commit $ScriptsDir $waitingLast
      $script:WaitingLastHeadAfter = git -C $waitingLast.Repo rev-parse HEAD

      $waitingEarlier = New-CommitCase $ScriptsDir 'cc-waiting-earlier' @{ EarlierWaiting = $true }
      $script:WaitingEarlierHead = git -C $waitingEarlier.Repo rev-parse HEAD
      $script:WaitingEarlierRun = Invoke-Commit $ScriptsDir $waitingEarlier
      $script:WaitingEarlierHeadAfter = git -C $waitingEarlier.Repo rev-parse HEAD

      $blockedLast = New-CommitCase $ScriptsDir 'cc-blocked-last' @{ BlockedBrowser = $true }
      $script:BlockedLastHead = git -C $blockedLast.Repo rev-parse HEAD
      $script:BlockedLastRun = Invoke-Commit $ScriptsDir $blockedLast
      $script:BlockedLastHeadAfter = git -C $blockedLast.Repo rev-parse HEAD

      $blockedMiddle = New-CommitCase $ScriptsDir 'cc-blocked-middle' @{ BlockedBrowser = $true; NextCycle = $true }
      $script:BlockedMiddleRun = Invoke-Commit $ScriptsDir $blockedMiddle
      $script:BlockedMiddleCount = @(git -C $blockedMiddle.Repo log --format=%s "$($blockedMiddle.Base)..HEAD").Count

      $waitingMiddle = New-CommitCase $ScriptsDir 'cc-waiting-middle' @{ WaitingBrowser = $true; NextCycle = $true }
      $script:WaitingMiddleRun = Invoke-Commit $ScriptsDir $waitingMiddle
      $script:WaitingMiddleCount = @(git -C $waitingMiddle.Repo log --format=%s "$($waitingMiddle.Base)..HEAD").Count
    }
    It 'the last cycle with a waiting browser check step makes no commit' {
      $script:WaitingLastRun.Exit | Should-Be 1
      $script:WaitingLastRun.Output | Should-ContainCollection 'Step 0 is a waiting browser check: the last cycle commits after its flows pass.'
      $script:WaitingLastHeadAfter | Should-Be $script:WaitingLastHead
    }
    It 'the last cycle with a waiting browser check step of an earlier cycle makes no commit' {
      $script:WaitingEarlierRun.Exit | Should-Be 1
      $script:WaitingEarlierRun.Output | Should-ContainCollection 'Step 0 is a waiting browser check: the last cycle commits after its flows pass.'
      $script:WaitingEarlierHeadAfter | Should-Be $script:WaitingEarlierHead
    }
    It 'the last cycle with a blocked browser check step makes no commit' {
      $script:BlockedLastRun.Exit | Should-Be 1
      $script:BlockedLastRun.Output | Should-ContainCollection 'Step 0 is a blocked browser check: the last cycle commits after its flows pass.'
      $script:BlockedLastHeadAfter | Should-Be $script:BlockedLastHead
    }
    It 'a middle cycle with a blocked browser check step commits' {
      $script:BlockedMiddleRun.Exit | Should-Be 0
      $script:BlockedMiddleCount | Should-Be 3
    }
    It 'a middle cycle with a waiting browser check step commits' {
      $script:WaitingMiddleRun.Exit | Should-Be 0
      $script:WaitingMiddleCount | Should-Be 3
    }
  }

  Context 'the group commits' {
    BeforeAll {
      $commitCase = New-CommitCase $ScriptsDir 'cc-ok'
      $script:Committed = Invoke-Commit $ScriptsDir $commitCase
      $script:Subjects = @(git -C $commitCase.Repo log --format=%s "$($commitCase.Base)..HEAD")
      $shas = @(git -C $commitCase.Repo log --format=%H "$($commitCase.Base)..HEAD")
      $script:ShaCount = $shas.Count
      $expectedFiles = @('src/a.cs src/b.cs src/c.cs', 'docs/b.md', '.claude/x.ps1')
      $script:CommitFiles = @(for ($i = 0; $i -lt $shas.Count; $i++) { (git -C $commitCase.Repo show --name-only --format= $shas[$i]) -join ' ' })
      $script:ExpectedFiles = $expectedFiles
      $script:BodyProblems = @(foreach ($sha in $shas) {
          $subject = (git -C $commitCase.Repo log -1 --format=%s $sha)
          if (((git -C $commitCase.Repo log -1 --format=%B $sha) -join "`n").Trim() -ne $subject) { "body of $sha" }
          if ((git -C $commitCase.Repo log -1 --format=%an $sha) -ne 'Test') { "author of $sha" }
        })
      $script:StatusCount = @(git -C $commitCase.Repo status --porcelain).Count
      $script:RemoteMain = git -C $commitCase.Remote rev-parse main
      $script:CaseBase = $commitCase.Base

      $beforeRerun = git -C $commitCase.Repo rev-parse HEAD
      $script:Rerun = Invoke-Commit $ScriptsDir $commitCase
      $script:RerunHeadSame = (git -C $commitCase.Repo rev-parse HEAD) -eq $beforeRerun

      $renameCase = New-CommitCase $ScriptsDir 'cc-rename' @{ MoveFile = $true }
      $script:Renamed = Invoke-Commit $ScriptsDir $renameCase
      $renameShas = @(git -C $renameCase.Repo log --format=%H "$($renameCase.Base)..HEAD")
      $script:CodeFiles = if ($renameShas.Count -eq 3) { (git -C $renameCase.Repo show --name-only --no-renames --format= $renameShas[0]) -join ' ' } else { '' }
      $script:RenameStatusCount = @(git -C $renameCase.Repo status --porcelain).Count
    }
    It 'a commit group is committed in the order tooling, docs, code (newest first: code, docs, tooling)' {
      $script:Committed.Exit | Should-Be 0
      $script:Subjects.Count | Should-Be 3
      $script:Subjects[0] | Should-Be 'feature(sample): changed a and b'
      $script:Subjects[1] | Should-Be 'feature(docs): described b'
      $script:Subjects[2] | Should-Be 'feature(setup): changed x'
    }
    It 'each commit holds exactly the files of its group' {
      $script:ShaCount | Should-Be 3
      for ($i = 0; $i -lt 3; $i++) { $script:CommitFiles[$i] | Should-Be $script:ExpectedFiles[$i] }
    }
    It 'each commit message is the subject only, and the author is the git identity of the repo' {
      $script:ShaCount | Should-Be 3
      ($script:BodyProblems -join ', ') | Should-BeEmptyString
    }
    It 'the checkout is clean after the commits' { $script:StatusCount | Should-Be 0 }
    It 'the script pushes nothing' { $script:RemoteMain | Should-Be $script:CaseBase }
    It 'a second run prints no SHA and makes no commit' {
      $script:Rerun.Exit | Should-Be 0
      $script:Rerun.Output.Count | Should-Be 0
      $script:RerunHeadSame | Should-BeTrue
    }
    It 'a file moved with git mv is committed with its old and its new path, and the checkout is clean' {
      $script:Renamed.Exit | Should-Be 0
      $script:CodeFiles | Should-Be 'src/a.cs src/b.cs src/c.cs src/d.cs'
      $script:RenameStatusCount | Should-Be 0
    }
  }

  Context 'the run need of the changed areas' {
    BeforeAll {
      $noResultCase = New-CommitCase $ScriptsDir 'cc-need-none' @{ NoResults = $true }
      $script:NoResultHead = git -C $noResultCase.Repo rev-parse HEAD
      $script:NoResultRun = Invoke-Commit $ScriptsDir $noResultCase
      $script:NoResultHeadAfter = git -C $noResultCase.Repo rev-parse HEAD
      $script:NoResultBackendTree = Get-AreaTreeId $ScriptsDir $noResultCase.Repo 'backend'

      $filteredCase = New-CommitCase $ScriptsDir 'cc-need-filtered' @{ ResultMode = 'filtered' }
      $script:FilteredHead = git -C $filteredCase.Repo rev-parse HEAD
      $script:FilteredRun = Invoke-Commit $ScriptsDir $filteredCase
      $script:FilteredHeadAfter = git -C $filteredCase.Repo rev-parse HEAD

      $verifyCase = New-CommitCase $ScriptsDir 'cc-need-verify' @{ ResultMode = 'verify' }
      $script:VerifyHead = git -C $verifyCase.Repo rev-parse HEAD
      $script:VerifyRun = Invoke-Commit $ScriptsDir $verifyCase
      $script:VerifyHeadAfter = git -C $verifyCase.Repo rev-parse HEAD

      $affectedLast = New-CommitCase $ScriptsDir 'cc-need-affected-last' @{ ResultMode = 'affected' }
      $script:AffectedLastRun = Invoke-Commit $ScriptsDir $affectedLast

      $affectedMiddle = New-CommitCase $ScriptsDir 'cc-need-affected-middle' @{ ResultMode = 'affected'; NextCycle = $true }
      $script:AffectedMiddleRun = Invoke-Commit $ScriptsDir $affectedMiddle
      $script:AffectedMiddleCount = @(git -C $affectedMiddle.Repo log --format=%s "$($affectedMiddle.Base)..HEAD").Count

      $verifyOnlyCase = New-CommitCase $ScriptsDir 'cc-need-verify-flag'
      $script:FirstCommit = Invoke-Commit $ScriptsDir $verifyOnlyCase
      Remove-Item -Recurse -Force (Join-Path $verifyOnlyCase.Repo '.git/claude-runs')
      $script:VerifyFlagRun = Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($verifyOnlyCase.Folder, '-Repo', $verifyOnlyCase.Repo, '-Verify')
    }
    It 'the last cycle without a stored result names the full run of the backend area and makes no commit' {
      $script:NoResultRun.Exit | Should-Be 1
      $script:NoResultRun.Output | Should-ContainCollection "Cycle 1: the backend area changed, but no passed full run has the current tree $($script:NoResultBackendTree). Run pwsh .claude/run-area.ps1 -Area backend."
      $script:NoResultHeadAfter | Should-Be $script:NoResultHead
    }
    It 'a Filtered run result does not satisfy the need and no commit is made' {
      $script:FilteredRun.Exit | Should-Be 1
      ($script:FilteredRun.Output -join ' ') | Should-BeLikeString '*no passed full run has the current tree*'
      $script:FilteredHeadAfter | Should-Be $script:FilteredHead
    }
    It 'a Verification result does not satisfy the need and no commit is made' {
      $script:VerifyRun.Exit | Should-Be 1
      ($script:VerifyRun.Output -join ' ') | Should-BeLikeString '*no passed full run has the current tree*'
      $script:VerifyHeadAfter | Should-Be $script:VerifyHead
    }
    It 'the last cycle needs a full run for the backend area: an affected result does not satisfy it' {
      $script:AffectedLastRun.Exit | Should-Be 1
      ($script:AffectedLastRun.Output -join ' ') | Should-BeLikeString '*the backend area changed, but no passed full run has the current tree*'
    }
    It 'a cycle that is not the last one commits with a passed affected result' {
      $script:AffectedMiddleRun.Exit | Should-Be 0
      $script:AffectedMiddleCount | Should-Be 3
    }
    It '-Verify passes without a stored result' {
      $script:FirstCommit.Exit | Should-Be 0
      $script:VerifyFlagRun.Exit | Should-Be 0
    }
  }
  Context 'the refusals' {
    It 'commit-cycle refuses with its reason and changes nothing: <Reason>' -ForEach $script:RefusalCases {
      $failCase = New-CommitCase $ScriptsDir $Case $Change
      $headBefore = git -C $failCase.Repo rev-parse HEAD
      $statusBefore = (git -C $failCase.Repo status --porcelain) -join '|'
      $failed = Invoke-Commit $ScriptsDir $failCase
      $failed.Exit | Should-Be 1
      ($failed.Output -join ' ') | Should-BeLikeString "*$Reason*"
      (git -C $failCase.Repo rev-parse HEAD) | Should-Be $headBefore
      ((git -C $failCase.Repo status --porcelain) -join '|') | Should-Be $statusBefore
    }
  }
}
