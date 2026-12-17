#Requires -Version 7
# Cases of .claude/start-feature.ps1: the branch from the call, the base branch, the reused branch, the worktree, the
# session command, and the start state. Each case runs a copy of the script with -NoSession, so no terminal tab opens.
# Covers: .claude/start-feature.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1

Describe 'start-feature.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../hooks/checkout-helpers.ps1')
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    $script:SourceScript = Join-Path $PSScriptRoot '../start-feature.ps1'
    $script:SourceHelpers = Join-Path $PSScriptRoot '../hooks/checkout-helpers.ps1'

    function Invoke-Git([string] $Repo, [string[]] $Arguments) {
      $output = & git -C $Repo -c user.email=test@example.com -c user.name=Test @Arguments 2>&1
      if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed: $output" }
      $output
    }

    # A bare origin with develop (commit A), main (commit B, another tree), and release/0.9.2, and a clone with the
    # local branch develop and a copy of the start script.
    function New-StartFixture([string] $Name) {
      $root = Join-Path $TestDrive $Name
      $origin = Join-Path $root 'origin.git'
      $seed = Join-Path $root 'seed'
      $clone = Join-Path $root 'clone'
      New-Item -ItemType Directory -Force $root | Out-Null
      git init -q --bare -b develop $origin
      git init -q -b develop $seed
      Set-Content -LiteralPath (Join-Path $seed 'a.txt') 'A'
      Invoke-Git $seed @('add', '-A')
      Invoke-Git $seed @('commit', '-q', '-m', 'A')
      Invoke-Git $seed @('branch', 'release/0.9.2')
      Invoke-Git $seed @('switch', '-q', '-c', 'main')
      Set-Content -LiteralPath (Join-Path $seed 'b.txt') 'B'
      Invoke-Git $seed @('add', '-A')
      Invoke-Git $seed @('commit', '-q', '-m', 'B')
      Invoke-Git $seed @('remote', 'add', 'origin', $origin)
      Invoke-Git $seed @('push', '-q', 'origin', 'develop', 'main', 'release/0.9.2')
      git clone -q $origin $clone 2>&1 | Out-Null
      New-Item -ItemType Directory -Force (Join-Path $clone '.claude/hooks') | Out-Null
      Copy-Item -LiteralPath $script:SourceScript -Destination (Join-Path $clone '.claude/start-feature.ps1')
      Copy-Item -LiteralPath $script:SourceHelpers -Destination (Join-Path $clone '.claude/hooks/checkout-helpers.ps1')
      [pscustomobject]@{
        Root = $root
        Clone = $clone
        Worktrees = Join-Path $root 'clone-worktrees'
        Script = Join-Path $clone '.claude/start-feature.ps1'
        ShaA = (Invoke-Git $clone @('rev-parse', 'origin/develop')).Trim()
        ShaB = (Invoke-Git $clone @('rev-parse', 'origin/main')).Trim()
      }
    }

    function Invoke-Start($Fixture, [string[]] $Arguments) {
      $result = Invoke-TestScript $Fixture.Script (@($Arguments) + '-NoSession') $Fixture.Clone
      [pscustomobject]@{ Text = ($result.Output -join "`n"); Lines = $result.Output; Exit = $result.Exit }
    }

    function Get-BranchSha($Fixture, [string] $Branch) {
      $sha = git -C $Fixture.Clone rev-parse --verify --quiet "refs/heads/$Branch" 2>$null
      if ($LASTEXITCODE -eq 0) { "$sha".Trim() }
    }
  }

  Context 'the branch and the worktree' {
    It 'creates feature/late-fees from origin/develop in the worktree late-fees' {
      $f = New-StartFixture 'p1'
      $r = Invoke-Start $f @('feature/late-fees')
      $r.Exit | Should-Be 0
      Get-BranchSha $f 'feature/late-fees' | Should-Be $f.ShaA
      git -C $f.Clone config --get 'branch.feature/late-fees.remote' | Should-BeNull
      (git -C (Join-Path $f.Worktrees 'late-fees') branch --show-current) | Should-Be 'feature/late-fees'
      $r.Text | Should-MatchString 'Created feature/late-fees from origin/develop \([0-9a-f]{7,}\)\.'
    }
    It 'adds no prefix to the branch late-fees' {
      $f = New-StartFixture 'p2'
      $r = Invoke-Start $f @('late-fees')
      $r.Exit | Should-Be 0
      (git -C (Join-Path $f.Worktrees 'late-fees') branch --show-current) | Should-Be 'late-fees'
    }
    It 'starts hotfix/0.9.1 from origin/main with -BaseBranch main' {
      $f = New-StartFixture 'p3'
      $r = Invoke-Start $f @('hotfix/0.9.1', '-BaseBranch', 'main')
      $r.Exit | Should-Be 0
      Get-BranchSha $f 'hotfix/0.9.1' | Should-Be $f.ShaB
      Test-Path (Join-Path $f.Worktrees 'hotfix-0.9.1') | Should-BeTrue
      $r.Text | Should-MatchString 'Created hotfix/0.9.1 from origin/main'
    }
    It 'falls back to develop for a base branch that does not exist' {
      $f = New-StartFixture 'p4'
      $r = Invoke-Start $f @('bug/x', '-BaseBranch', 'mian')
      $r.Text | Should-MatchString 'Note: mian not found; the new branch starts from develop\.'
      Get-BranchSha $f 'bug/x' | Should-Be $f.ShaA
    }
    It 'starts from a local branch that origin does not have' {
      $f = New-StartFixture 'p5'
      Invoke-Git $f.Clone @('branch', 'local-only', 'develop') | Out-Null
      $r = Invoke-Start $f @('bug/y', '-BaseBranch', 'local-only')
      $r.Text | Should-MatchString 'Created bug/y from local-only'
    }
    It 'reuses a local branch without a worktree with -Quick -ReuseBranch' {
      $f = New-StartFixture 'p6'
      Invoke-Git $f.Clone @('branch', 'release/0.9.1', 'origin/develop') | Out-Null
      $r = Invoke-Start $f @('release/0.9.1', '-Quick', '-ReuseBranch')
      $r.Exit | Should-Be 0
      Test-Path (Join-Path $f.Worktrees 'release-0.9.1') | Should-BeTrue
      $r.Text | Should-NotMatchString 'Created release/0.9.1 from'
    }
    It 'tracks a branch that exists only on origin with -Quick -ReuseBranch' {
      $f = New-StartFixture 'p7'
      $seed = Join-Path $f.Root 'seed'
      Invoke-Git $seed @('switch', '-q', 'release/0.9.2') | Out-Null
      Invoke-Git $seed @('commit', '-q', '--allow-empty', '-m', 'pushed after the clone') | Out-Null
      Invoke-Git $seed @('push', '-q', 'origin', 'release/0.9.2') | Out-Null
      $pushed = (Invoke-Git $seed @('rev-parse', 'HEAD')).Trim()
      $r = Invoke-Start $f @('release/0.9.2', '-Quick', '-ReuseBranch')
      $r.Exit | Should-Be 0
      Get-BranchSha $f 'release/0.9.2' | Should-Be $pushed
      git -C $f.Clone config --get 'branch.release/0.9.2.remote' | Should-Be 'origin'
      git -C $f.Clone config --get 'branch.release/0.9.2.merge' | Should-Be 'refs/heads/release/0.9.2'
    }
    It 'stops for -ReuseBranch on a branch that exists nowhere' {
      $f = New-StartFixture 'p8'
      $r = Invoke-Start $f @('release/9.9.9', '-Quick', '-ReuseBranch')
      $r.Exit | Should-Be 1
      $r.Text | Should-MatchString "'release/9\.9\.9' does not exist; -ReuseBranch creates no branch\."
      Get-BranchSha $f 'release/9.9.9' | Should-BeNull
      Test-Path (Join-Path $f.Worktrees 'release-9.9.9') | Should-BeFalse
    }
    It 'stops for -ReuseBranch without -Quick' {
      $f = New-StartFixture 'p9'
      Invoke-Git $f.Clone @('branch', 'release/0.9.1', 'origin/develop') | Out-Null
      $r = Invoke-Start $f @('release/0.9.1', '-ReuseBranch')
      $r.Exit | Should-Be 1
      $r.Text | Should-MatchString '-ReuseBranch needs -Quick: the /spec flow rewrites the history of its branch\.'
      Test-Path (Join-Path $f.Worktrees 'release-0.9.1') | Should-BeFalse
    }
    It 'stops for a branch name that git rejects' {
      $f = New-StartFixture 'p10'
      $r = Invoke-Start $f @('bad..name')
      $r.Exit | Should-Be 1
      $r.Text | Should-MatchString "'bad\.\.name' is no valid branch name\."
    }
    It 'ignores -BaseBranch for a branch that exists' {
      $f = New-StartFixture 'p11'
      Invoke-Git $f.Clone @('branch', 'exists-local', 'develop') | Out-Null
      $r = Invoke-Start $f @('exists-local', '-BaseBranch', 'main')
      $r.Text | Should-MatchString 'Note: exists-local exists; -BaseBranch is not used\.'
      Get-BranchSha $f 'exists-local' | Should-Be $f.ShaA
    }
    It 'uses the same worktree for a second call' {
      $f = New-StartFixture 'p12'
      Invoke-Start $f @('feature/late-fees') | Out-Null
      $r = Invoke-Start $f @('feature/late-fees')
      $r.Exit | Should-Be 0
      @(git -C $f.Clone worktree list --porcelain | Where-Object { $_ -like 'worktree *' }).Count | Should-Be 2
    }
    It 'uses the local refs when the fetch fails' {
      $f = New-StartFixture 'p13'
      Invoke-Git $f.Clone @('remote', 'set-url', 'origin', (Join-Path $f.Root 'missing')) | Out-Null
      $r = Invoke-Start $f @('feature/late-fees')
      $r.Exit | Should-Be 0
      $r.Text | Should-MatchString 'Note: git fetch origin failed; the script uses the local refs\.'
    }
    It 'has the parameter BaseBranch and no parameter MainBranch' {
      $f = New-StartFixture 'p14'
      $keys = @((Get-Command $f.Script).Parameters.Keys)
      $keys | Should-NotContainCollection 'MainBranch'
      $keys | Should-ContainCollection 'BaseBranch'
    }
    It 'prints a session command without a semicolon' {
      $f = New-StartFixture 'p15'
      $r = Invoke-Start $f @('feature/late-fees')
      $line = @($r.Lines | Where-Object { $_ -like 'Session command:*' })
      $line.Count | Should-Be 1
      $line[0] | Should-NotMatchString ';'
    }
  }

  Context 'the session and the start state' {
    BeforeAll {
      function Get-LastLine($Result) { @($Result.Lines | Where-Object { $_ })[-1] }
    }
    It 'names the spec session after the folder and stores the start state of a new branch' {
      $f = New-StartFixture 's1'
      $r = Invoke-Start $f @('feature/late-fees')
      $state = Get-StartState (Join-Path $f.Worktrees 'late-fees')
      Get-LastLine $r | Should-Be "Session command: claude --chrome --effort medium --name 'late-fees' --model opus '/spec late-fees'"
      $state.Branch | Should-Be 'feature/late-fees'
      $state.Kind | Should-Be 'spec'
      $state.IsReused | Should-BeFalse
      $state.StartPoint | Should-Be 'origin/develop'
      $state.StartSha | Should-Be $f.ShaA
    }
    It 'names the quick session and stores its kind and start SHA' {
      $f = New-StartFixture 's2'
      $r = Invoke-Start $f @('hotfix/0.9.1', '-Quick', '-BaseBranch', 'main')
      $state = Get-StartState (Join-Path $f.Worktrees 'hotfix-0.9.1')
      Get-LastLine $r | Should-Be "Session command: claude --chrome --effort medium --name 'hotfix-0.9.1-quick' --model opus '/quick hotfix-0.9.1'"
      $state.Kind | Should-Be 'quick'
      $state.StartSha | Should-Be $f.ShaB
    }
    It 'stores a reused branch without a start point and a start SHA' {
      $f = New-StartFixture 's3'
      Invoke-Git $f.Clone @('branch', 'release/0.9.1', 'origin/develop') | Out-Null
      Invoke-Start $f @('release/0.9.1', '-Quick', '-ReuseBranch') | Out-Null
      $state = Get-StartState (Join-Path $f.Worktrees 'release-0.9.1')
      $state.IsReused | Should-BeTrue
      $state.StartPoint | Should-BeNull
      $state.StartSha | Should-BeNull
    }
    It 'keeps the start SHA of the stored state for a second call of the same branch' {
      $f = New-StartFixture 's4'
      Invoke-Start $f @('feature/late-fees') | Out-Null
      Invoke-Start $f @('feature/late-fees', '-Quick') | Out-Null
      $state = Get-StartState (Join-Path $f.Worktrees 'late-fees')
      $state.Kind | Should-Be 'quick'
      $state.StartPoint | Should-BeNull
      $state.StartSha | Should-Be $f.ShaA
    }
    It 'drops the start SHA of a stored state that names another branch' {
      $f = New-StartFixture 's4b'
      Invoke-Start $f @('feature/late-fees') | Out-Null
      $worktree = Join-Path $f.Worktrees 'late-fees'
      Invoke-Git $worktree @('switch', '-q', '-c', 'feature/other') | Out-Null
      Invoke-Start $f @('feature/other') | Out-Null
      $state = Get-StartState $worktree
      $state.Branch | Should-Be 'feature/other'
      $state.StartSha | Should-BeNull
    }
    It 'resumes the session by name and writes no state' {
      $f = New-StartFixture 's5'
      Invoke-Start $f @('feature/late-fees') | Out-Null
      $path = Get-StartStatePath (Join-Path $f.Worktrees 'late-fees')
      $before = Get-Content -LiteralPath $path -Raw
      $spec = Invoke-Start $f @('feature/late-fees', '-Resume')
      $quick = Invoke-Start $f @('feature/late-fees', '-Quick', '-Resume')
      Get-LastLine $spec | Should-Be "Session command: claude --chrome --effort medium --resume 'late-fees'"
      Get-LastLine $quick | Should-Be "Session command: claude --chrome --effort medium --resume 'late-fees-quick'"
      (Get-Content -LiteralPath $path -Raw) | Should-Be $before
    }
    It 'never names a session with -spec' {
      $f = New-StartFixture 's6'
      $r = Invoke-Start $f @('feature/late-fees')
      $q = Invoke-Start $f @('feature/late-fees', '-Quick')
      $x = Invoke-Start $f @('feature/late-fees', '-Resume')
      @($r.Lines + $q.Lines + $x.Lines | Where-Object { $_ -like 'Session command:*-spec*' }).Count | Should-Be 0
    }
  }

  Context 'the refused characters' {
    BeforeDiscovery {
      $script:Refused = @(0x27, 0x3B, 0x22, 0x7C, 0x3C, 0x3E, 0x24, 0x26, 0x60, 0x2018, 0x2019, 0x201A, 0x201B) |
          ForEach-Object { @{ Code = $_ } }
    }
    It 'stops for the character U+<Code> in a branch name' -ForEach $script:Refused {
      $f = New-StartFixture "r$Code"
      $character = [string][char]$Code
      $name = "bug/a$($character)b"
      $previousEncoding = [Console]::OutputEncoding
      try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        $r = Invoke-Start $f @($name)
      }
      finally { [Console]::OutputEncoding = $previousEncoding }
      $r.Exit | Should-Be 1
      $r.Text | Should-MatchString ([regex]::Escape("'$name' holds a character that the tab command or the folder name cannot take: $character."))
      Get-BranchSha $f $name | Should-BeNull
      Test-Path $f.Worktrees | Should-BeFalse
    }
    It 'lists each refused character once in the order of its first position' {
      $f = New-StartFixture 'r-order'
      $name = "bug/a;b$([char]0x27)c;d"
      $r = Invoke-Start $f @($name)
      $r.Exit | Should-Be 1
      $r.Text | Should-MatchString ([regex]::Escape("cannot take: ; $([char]0x27)."))
    }
    It 'accepts the name <Name>' -ForEach @(@{ Name = 'release/1.0+fix'; Folder = 'release-1.0+fix' }, @{ Name = 'bug/#12-x'; Folder = 'bug-#12-x' }) {
      $f = New-StartFixture "r-ok$($Folder.Length)"
      $r = Invoke-Start $f @($Name)
      $r.Exit | Should-Be 0
      Test-Path (Join-Path $f.Worktrees $Folder) | Should-BeTrue
    }
  }
}
