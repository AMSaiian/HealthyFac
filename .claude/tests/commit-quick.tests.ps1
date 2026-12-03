#Requires -Version 7
# Cases of .claude/commit-quick.ps1: the checks before the commit, the new commit of one item of the quick lane, the
# fixup of an earlier commit, the autosquash, and the conflict path. Each case builds a throw-away repository and runs the
# real script.
# Covers: .claude/commit-quick.ps1, .claude/commit-helpers.ps1, .claude/plan-sections.ps1, .claude/hooks/checkout-helpers.ps1, .claude/run-helpers.ps1, .claude/tree-id.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'commit-quick.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
    . (Join-Path $ScriptsDir 'hooks/checkout-helpers.ps1')

    # A repository with one commit (src/a.cs) and a folder path that need not exist.
    function New-QuickRepo([string] $Name) {
      $repo = New-Repo $Name
      New-Item -ItemType Directory -Force (Join-Path $repo 'src') | Out-Null
      Set-Content (Join-Path $repo 'src/a.cs') 'class A {}'
      Set-Content (Join-Path $repo 'src/b.cs') 'class B {}'
      Save-Commit $repo 'base'
      $repo
    }

    function Set-File([string] $Repo, [string] $Path, [string] $Text) {
      New-Item -ItemType Directory -Force (Split-Path (Join-Path $Repo $Path) -Parent) | Out-Null
      Set-Content (Join-Path $Repo $Path) $Text
    }

    # Stores a passed result of the current tree of the area.
    function Save-Result([string] $Repo, [string] $Area, [string] $Mode = 'affected', [string] $Status = 'pass') {
      Write-CaseResult $Repo $Mode $Area (Get-AreaTreeId $ScriptsDir $Repo $Area) $Status
    }

    function Invoke-Quick([string] $Repo, [string[]] $Arguments) {
      $folder = Join-Path $Repo '../quick-folder'
      Invoke-Script $ScriptsDir 'commit-quick.ps1' (@($folder) + $Arguments + @('-Repo', $Repo))
    }

    # A repository with main (the base commit) and the branch work with the commits "added a" (src/a.cs) and "added b"
    # (src/b.cs). The conflict form lets "added b" change the first line of src/a.cs too.
    function New-FeatureRepo([string] $Name, [switch] $HasConflict) {
      $repo = New-Repo $Name
      Set-File $repo 'README.txt' 'base'
      Save-Commit $repo 'base'
      git -C $repo switch -q -c work
      Set-File $repo 'src/a.cs' "first`nsecond"
      Save-Commit $repo 'feature(sample): added a'
      $shaA = (git -C $repo rev-parse HEAD).Trim()
      Set-File $repo 'src/b.cs' 'class B {}'
      if ($HasConflict) { Set-File $repo 'src/a.cs' "B-first`nsecond" }
      Save-Commit $repo 'feature(sample): added b'
      $folder = Join-Path $TestDrive "$Name-folder"
      New-Item -ItemType Directory -Force $folder | Out-Null
      [pscustomobject]@{
        Repo = $repo
        Folder = $folder
        ShaA = $shaA
        ShaB = (git -C $repo rev-parse HEAD).Trim()
        Base = (git -C $repo rev-parse main).Trim()
      }
    }

    function Invoke-FeatureQuick($Case, [string[]] $Arguments) {
      Invoke-Script $ScriptsDir 'commit-quick.ps1' (@($Case.Folder) + $Arguments + @('-Repo', $Case.Repo, '-MainBranch', 'main'))
    }

    function Get-RangeSubjects($Case) { @(git -C $Case.Repo log --format=%s "$($Case.Base)..HEAD") }

    # Writes a plan of the folder with the header lines.
    function Set-PlanLines($Case, [string[]] $Lines) {
      Set-Content (Join-Path $Case.Folder 'plan.md') $Lines
    }

    function Get-CommitCount([string] $Repo) { @(git -C $Repo log --format=%H).Count }
  }

  Context 'the checks before the commit' {
    It 'stops for a clean checkout' {
      $repo = New-QuickRepo 'q1'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'nothing to commit.'
    }
    It 'stops for a path of -Paths that is not changed' {
      $repo = New-QuickRepo 'q2'
      Set-File $repo 'src/a.cs' 'class A { }'
      Save-Result $repo 'backend'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a', '-Paths', 'src/x.cs')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'src/x.cs is not changed.'
    }
    It 'stops for paths of 2 commit groups' {
      $repo = New-QuickRepo 'q3'
      Set-File $repo 'src/a.cs' 'class A { }'
      Set-File $repo 'docs/a.md' '# a'
      Save-Result $repo 'backend'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'the paths belong to 2 commit groups (docs, code): commit each group with -Paths.'
    }
    It 'stops for a subject of the wrong form' {
      $repo = New-QuickRepo 'q4'
      Set-File $repo 'src/a.cs' 'class A { }'
      Save-Result $repo 'backend'
      $r = Invoke-Quick $repo @('-Subject', 'Fixed A')
      $r.Exit | Should-Be 1
      ($r.Output -join "`n") | Should-MatchString "the Commit subject 'Fixed A' is not '<feature\|bug>"
    }
    It 'stops for a tooling subject without the category setup' {
      $repo = New-QuickRepo 'q5'
      Set-File $repo '.claude/a.ps1' '# a'
      Save-Result $repo 'tooling'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'the Commit tooling subject needs the category setup.'
    }
    It 'stops for a docs subject without the category docs' {
      $repo = New-QuickRepo 'q6'
      Set-File $repo 'docs/a.md' '# a'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'the Commit docs subject needs the category docs.'
    }
    It 'stops for a changed area without a stored result and makes no commit' {
      $repo = New-QuickRepo 'q7'
      Set-File $repo 'src/a.cs' 'class A { }'
      $before = Get-CommitCount $repo
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'backend has no passed run of the current tree. Run: pwsh .claude/run-tests.ps1 -Area backend -Changed -Base HEAD'
      Get-CommitCount $repo | Should-Be $before
    }
    It 'stops for the result <Name>' -ForEach @(
      @{ Name = 'of a filtered run'; Mode = 'filtered'; Status = 'pass'; IsOldTree = $false }
      @{ Name = 'of another tree'; Mode = 'affected'; Status = 'pass'; IsOldTree = $true }
      @{ Name = 'with the status fail'; Mode = 'affected'; Status = 'fail'; IsOldTree = $false }
    ) {
      $repo = New-QuickRepo "q8-$($Mode)-$($Status)-$IsOldTree"
      Set-File $repo 'src/a.cs' 'class A { }'
      if ($IsOldTree) { Write-CaseResult $repo $Mode 'backend' ('0' * 40) $Status }
      else { Save-Result $repo 'backend' $Mode $Status }
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'backend has no passed run of the current tree. Run: pwsh .claude/run-tests.ps1 -Area backend -Changed -Base HEAD'
    }
    It 'asks for the tooling result although -Paths names only a backend path' {
      $repo = New-QuickRepo 'q13'
      Set-File $repo 'src/a.cs' 'class A { }'
      Set-File $repo '.claude/a.ps1' '# a'
      Save-Result $repo 'backend'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a', '-Paths', 'src/a.cs')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'tooling has no passed run of the current tree. Run: pwsh .claude/run-tests.ps1 -Area tooling -Changed -Base HEAD'
    }
  }

  Context 'the new commit' {
    It 'commits a docs change without a stored result' {
      $repo = New-QuickRepo 'q9'
      Set-File $repo 'docs/a.md' '# a'
      $before = Get-CommitCount $repo
      $r = Invoke-Quick $repo @('-Subject', 'feature(docs): described a')
      $r.Exit | Should-Be 0
      Get-CommitCount $repo | Should-Be ($before + 1)
    }
    It 'commits a code change with a stored <Mode> result as the subject alone' -ForEach @(
      @{ Mode = 'affected' }, @{ Mode = 'full' }) {
      $repo = New-QuickRepo "q10-$Mode"
      Set-File $repo 'src/a.cs' 'class A { }'
      Save-Result $repo 'backend' $Mode
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a')
      $body = git -C $repo log -1 --format=%B
      $status = git -C $repo status --porcelain
      $r.Exit | Should-Be 0
      "$body".Trim() | Should-Be 'bug(machines): fixed a'
      $r.Output[-1] | Should-MatchString '^[0-9a-f]{7} bug\(machines\): fixed a$'
      $status | Should-BeNull
    }
    It 'commits only the paths of -Paths and keeps another staged path staged' {
      $repo = New-QuickRepo 'q12'
      Set-File $repo 'src/a.cs' 'class A { }'
      Set-File $repo 'src/b.cs' 'class B { }'
      git -C $repo add src/b.cs
      Save-Result $repo 'backend'
      $r = Invoke-Quick $repo @('-Subject', 'bug(machines): fixed a', '-Paths', 'src/a.cs')
      $committed = @(git -C $repo show --name-only --format= HEAD)
      $staged = @(git -C $repo diff --cached --name-only)
      $r.Exit | Should-Be 0
      $committed | Should-BeCollection @('src/a.cs')
      $staged | Should-BeCollection @('src/b.cs')
    }
  }

  Context 'the fixup' {
    It 'folds the fixup into the target commit and keeps the HEAD tree' {
      $case = New-FeatureRepo 'f1'
      Set-File $case.Repo 'src/a.cs' "first`nsecond`nthird"
      Save-Result $case.Repo 'backend'
      $treeBefore = Get-ScriptTreeId $ScriptsDir $case.Repo
      $r = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a')
      $subjects = Get-RangeSubjects $case
      $content = git -C $case.Repo show "$((git -C $case.Repo log --format=%H --grep='added a' -1).Trim()):src/a.cs"
      $treeAfter = (git -C $case.Repo rev-parse 'HEAD^{tree}').Trim()
      $r.Exit | Should-Be 0
      $subjects.Count | Should-Be 2
      @($subjects | Where-Object { $_ -like 'fixup!*' }).Count | Should-Be 0
      ($content -join '|') | Should-Be 'first|second|third'
      $treeAfter | Should-Be $treeBefore
      $r.Output[-1] | Should-MatchString '^[0-9a-f]{7} feature\(sample\): added a$'
    }
    It 'refuses a fixup on a reused branch' {
      $case = New-FeatureRepo 'f2'
      Write-StartState $case.Repo 'work' 'quick' $true '' ''
      Set-File $case.Repo 'src/a.cs' 'changed'
      Save-Result $case.Repo 'backend'
      $before = Get-CommitCount $case.Repo
      $r = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'this branch is reused: a quick item is a new commit (-Subject).'
      Get-CommitCount $case.Repo | Should-Be $before
    }
    It 'stops for a Fixup subject that matches no commit or 2 commits' {
      $case = New-FeatureRepo 'f3'
      Set-File $case.Repo 'src/c.cs' 'class C {}'
      Save-Commit $case.Repo 'feature(sample): added b'
      Set-File $case.Repo 'src/a.cs' 'changed'
      Save-Result $case.Repo 'backend'
      $none = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added z')
      $two = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added b')
      ($none.Output -join "`n") | Should-MatchString "the Fixup subject 'feature\(sample\): added z' matches no commit of [0-9a-f]+\.\.HEAD\."
      ($two.Output -join "`n") | Should-MatchString "the Fixup subject 'feature\(sample\): added b' matches 2 commits of [0-9a-f]+\.\.HEAD\."
    }
    It 'takes the base of the plan: a target at the base is no target' {
      $case = New-FeatureRepo 'f4'
      Set-PlanLines $case @('Cycle: 1', "Base: $($case.ShaA)")
      Set-File $case.Repo 'src/a.cs' 'changed'
      Save-Result $case.Repo 'backend'
      $r = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a')
      ($r.Output -join "`n") | Should-MatchString "matches no commit of $($case.ShaA)\.\.HEAD\."
    }
    It 'takes the start SHA of the state of the current branch as the base' {
      $case = New-FeatureRepo 'f5'
      Write-StartState $case.Repo 'work' 'quick' $false 'main' $case.ShaA
      Set-File $case.Repo 'src/a.cs' 'changed'
      Save-Result $case.Repo 'backend'
      $r = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a')
      ($r.Output -join "`n") | Should-MatchString "matches no commit of $($case.ShaA)\.\.HEAD\."
    }
    It 'stops for a fixup without a merge base' {
      $case = New-FeatureRepo 'f6'
      Set-File $case.Repo 'src/a.cs' 'changed'
      Save-Result $case.Repo 'backend'
      $r = Invoke-Script $ScriptsDir 'commit-quick.ps1' @($case.Folder, '-Fixup', 'feature(sample): added a', '-Repo', $case.Repo, '-MainBranch', 'nope')
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'no merge base of HEAD and nope.'
    }
    It 'keeps the fixup commit when the squash base is above its target' {
      $case = New-FeatureRepo 'f7'
      Set-PlanLines $case @('Cycle: 1', "Reviewed by Artur: $($case.ShaB)")
      Set-File $case.Repo 'src/a.cs' 'changed'
      Save-Result $case.Repo 'backend'
      $r = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a')
      $r.Exit | Should-Be 0
      (Get-RangeSubjects $case) | Should-ContainCollection 'fixup! feature(sample): added a'
      $r.Output[-1] | Should-MatchString '^[0-9a-f]{7} fixup! feature\(sample\): added a$'
    }
    It 'leaves a fixup unfolded while the checkout is not clean and folds both later' {
      $case = New-FeatureRepo 'f8'
      Set-File $case.Repo 'src/a.cs' 'changed a'
      Set-File $case.Repo 'src/b.cs' 'changed b'
      Save-Result $case.Repo 'backend'
      $first = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a', '-Paths', 'src/a.cs')
      $hasPending = @(Get-RangeSubjects $case | Where-Object { $_ -like 'fixup!*' }).Count
      $second = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added b')
      $first.Exit | Should-Be 0
      $first.Output | Should-ContainCollection 'fixup not folded: the checkout is not clean.'
      $hasPending | Should-Be 1
      $second.Exit | Should-Be 0
      @(Get-RangeSubjects $case | Where-Object { $_ -like 'fixup!*' }).Count | Should-Be 0
    }
    It 'folds a pending fixup after a new commit' {
      $case = New-FeatureRepo 'f9'
      Set-File $case.Repo 'src/a.cs' 'changed'
      git -C $case.Repo add -A
      git -C $case.Repo commit -q --fixup=$($case.ShaA)
      Set-File $case.Repo 'docs/a.md' '# a'
      $r = Invoke-FeatureQuick $case @('-Subject', 'feature(docs): described a')
      $subjects = Get-RangeSubjects $case
      $r.Exit | Should-Be 0
      @($subjects | Where-Object { $_ -like 'fixup!*' }).Count | Should-Be 0
      $subjects | Should-ContainCollection 'feature(docs): described a'
    }
    It 'aborts the rebase on a conflict and leaves the fixup commit' {
      $case = New-FeatureRepo 'f10' -HasConflict
      Set-File $case.Repo 'src/a.cs' "F-first`nsecond"
      Save-Result $case.Repo 'backend'
      $r = Invoke-FeatureQuick $case @('-Fixup', 'feature(sample): added a')
      $gitDir = (git -C $case.Repo rev-parse --absolute-git-dir).Trim()
      $r.Exit | Should-Be 1
      $r.Output | Should-ContainCollection 'autosquash conflict: src/a.cs'
      ($r.Output -join "`n") | Should-MatchString 'the fixup stays unfolded: [0-9a-f]{7} fixup! feature\(sample\): added a'
      Test-Path (Join-Path $gitDir 'rebase-merge') | Should-BeFalse
      (git -C $case.Repo log -1 --format=%s) | Should-Be 'fixup! feature(sample): added a'
    }
    It 'leaves a pending fixup on a reused branch' {
      $case = New-FeatureRepo 'f11'
      Write-StartState $case.Repo 'work' 'quick' $true '' ''
      Set-File $case.Repo 'src/a.cs' 'changed'
      git -C $case.Repo add -A
      git -C $case.Repo commit -q --fixup=$($case.ShaA)
      Set-File $case.Repo 'docs/a.md' '# a'
      $r = Invoke-FeatureQuick $case @('-Subject', 'feature(docs): described a')
      $r.Exit | Should-Be 0
      (Get-RangeSubjects $case) | Should-ContainCollection 'fixup! feature(sample): added a'
    }
    It 'stops for a squash base that is no ancestor of HEAD' {
      $case = New-FeatureRepo 'f12'
      git -C $case.Repo switch -q -c other main
      Set-File $case.Repo 'other.txt' 'other'
      Save-Commit $case.Repo 'other commit'
      $otherSha = (git -C $case.Repo rev-parse HEAD).Trim()
      git -C $case.Repo switch -q work
      Set-PlanLines $case @('Cycle: 1', "Base: $otherSha")
      Set-File $case.Repo 'docs/a.md' '# a'
      $before = Get-CommitCount $case.Repo
      $r = Invoke-FeatureQuick $case @('-Subject', 'feature(docs): described a')
      $r.Exit | Should-Be 1
      ($r.Output -join "`n") | Should-MatchString 'the squash base [0-9a-f]{7} is no ancestor of HEAD\.'
      Get-CommitCount $case.Repo | Should-Be $before
    }
    It 'commits a new commit without a base and runs no autosquash' {
      $case = New-FeatureRepo 'f13'
      Set-File $case.Repo 'docs/a.md' '# a'
      $before = Get-CommitCount $case.Repo
      $r = Invoke-Script $ScriptsDir 'commit-quick.ps1' @($case.Folder, '-Subject', 'feature(docs): described a', '-Repo', $case.Repo, '-MainBranch', 'nope')
      $r.Exit | Should-Be 0
      Get-CommitCount $case.Repo | Should-Be ($before + 1)
    }
  }
}
