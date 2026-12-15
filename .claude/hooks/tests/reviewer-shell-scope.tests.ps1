#Requires -Version 7
# Deterministic check of the reviewer shell hook (reviewer-shell-scope.ps1): it denies the known shell write forms of the
# reviewer and allows the reads. Each case list is a -ForEach data list.
# Covers: .claude/hooks/reviewer-shell-scope.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/shell-write-forms.ps1, .claude/tests/test-helpers.ps1

BeforeDiscovery {
  $script:Denied = @(
    @('a heredoc redirect', "cat > /tmp/a.ps1 <<EOF`nx`nEOF"),
    @('a >> redirect', 'echo x >> notes.txt'),
    @('a >& redirect to a file', 'echo x >&out.txt'),
    @('a > redirect to a file', 'echo x > out.txt'),
    @('a redirect to artifacts/ outside claude-review/', 'echo x > artifacts/x.txt'),
    @('a > redirect into the scratch folder', 'git diff > artifacts/claude-review/diff.txt'),
    @('a >> redirect into the scratch folder with ./', 'git log >> ./artifacts/claude-review/log.txt'),
    @('a quoted > redirect into the scratch folder', 'git diff > "artifacts/claude-review/d d.txt"'),
    @('a write command word after a backtick (touch)', 'echo `touch b.txt`'),
    @('a write command word after a backtick (rm)', 'echo `rm -rf backend`'),
    @('Set-Content in the scratch folder', 'Set-Content artifacts/claude-review/a.txt x'),
    @('rm in the scratch folder', 'rm artifacts/claude-review/a.txt'),
    @('a command after the scratch path with ;', 'echo x > artifacts/claude-review/a;rm -rf backend'),
    @('a command after the scratch path with &&', 'echo x > artifacts/claude-review/a&&touch b.txt'),
    @('a pipe after the scratch path', 'echo x > artifacts/claude-review/a|tee b.txt'),
    @('cp after the scratch path', 'echo x > artifacts/claude-review/a;cp a b'),
    @('a $(rm) substitution in a quoted scratch path', 'echo x > "artifacts/claude-review/$(rm -rf backend)"'),
    @('a $(Remove-Item) substitution in a quoted scratch path', 'echo x > "artifacts/claude-review/$(Remove-Item backend -Recurse)"'),
    @('a backtick substitution in a quoted scratch path', 'echo x > "artifacts/claude-review/`touch b.txt`"'),
    @('a backtick substitution in an unquoted scratch path', 'echo x > artifacts/claude-review/`touch b.txt`'),
    @('a wildcard in a scratch path', 'echo x > artifacts/claude-review/a*'),
    @('a second redirect after the scratch path', 'echo x >artifacts/claude-review/a>b.txt'),
    @('a redirect in a pwsh -Command program', "pwsh -NoProfile -Command `"'x' > a.txt`""),
    @('a redirect in a bash -c program', 'bash -c "echo x > a"'),
    @('a .write( call', "python -c `"open('a','w').write('b')`""),
    @('Set-Content', '"x" | Set-Content a.txt'),
    @('Out-File', "'x' | Out-File a.txt"),
    @('New-Item', 'New-Item -ItemType File a.txt'),
    @('sed -i', "sed -i 's/a/b/' f"),
    @('tee', 'echo x | tee log.txt'),
    @('rm', 'rm -f a'),
    @('mkdir', 'mkdir scratch'),
    @('writeFileSync', "node -e `"require('fs').writeFileSync('a','b')`""),
    @('sd', 'sd a b f.cs'),
    @('perl -pi', "perl -pi -e 's/a/b/' f.cs"),
    @('sed --in-place', "sed --in-place 's/a/b/' f.cs"),
    @('yq -i', "yq -i '.a = 1' f.yml"),
    @('ast-grep -U', 'ast-grep run -p a -r b -U src'),
    @('fd -x', 'fd -x rm'),
    @('duckdb COPY TO', "duckdb -c `"COPY t TO 'f.csv'`""),
    @('duckdb with a database file', 'duckdb new.db -c "select 1"'),
    @('duckdb with a database file after an option', 'duckdb -csv new.db -c "select 1"'),
    @('duckdb with a database file after a pipe', 'echo x | duckdb new.db'),
    @('duckdb COPY TO after a semicolon in a quoted program', "duckdb -c `"select 1; COPY t TO 'f.csv'`""),
    @('duckdb ATTACH', "duckdb -c `"ATTACH 'x.db' AS x`"")) |
      ForEach-Object { @{ Name = $_[0]; Command = $_[1] } }
  $script:GitDenied = @(
    @('git add -N', 'git add -N .'),
    @('git -C . add', 'git -C . add -N x'),
    @('git reset', 'git reset -q -- x'),
    @('git stash after &&', 'git status && git stash push -m x'),
    @('git checkout', 'git checkout -- x'),
    @('git revert', 'git revert HEAD'),
    @('git am', 'git am x.patch'),
    @('git pull', 'git pull'),
    @('git push', 'git push'),
    @('git read-tree', 'git read-tree HEAD'),
    @('git checkout-index', 'git checkout-index -a'),
    @('git worktree', 'git worktree add x'),
    @('git tag', 'git tag v1'),
    @('git stash push', 'git stash push -m x'),
    @('git tag -d', 'git tag -d v1'),
    @('git notes add', 'git notes add -m x')) |
      ForEach-Object { @{ Name = $_[0]; Command = $_[1] } }
  $script:Allowed = @(
    @('git diff against a commit', 'git diff ce964cef -- x'),
    @('git status --porcelain', 'git status --porcelain'),
    @('git log', 'git log --oneline -3'),
    @('git show', 'git show HEAD:x'),
    @('git diff --no-index', 'git diff --no-index /dev/null x'),
    @('a search of the text git add', 'rg "git add"'),
    @('git status', 'git status'),
    @('a stream merge', 'git diff --stat 2>&1'),
    @('a redirect to /dev/null', 'git log > /dev/null'),
    @('a redirect to $null', 'Get-Content a.txt > $null'),
    @('Out-Null', 'dotnet --info | Out-Null'),
    @('a comparison operator', 'if ($a -gt 1) { ''x'' }'),
    @('a flow script', 'pwsh -NoProfile -File .claude/check-handoff.ps1 E:/x'),
    @('a search of the text rm', 'grep -rn "rm" .claude'),
    @('a > inside an awk program', "awk '{ if (length > 120) print }' a.txt"),
    @('a > inside a git format', "git log -1 --format='%an <%ae>'"),
    @('a script run from the scratch folder', 'pwsh -NoProfile -File artifacts/claude-review/check.ps1'),
    @('a git format in a pwsh -Command program', "pwsh -NoProfile -Command `"git log -1 --format='%an <%ae>'`""),
    @('a stream merge in a pwsh -Command program', 'pwsh -NoProfile -Command "Get-Content a.txt 2>&1"'),
    @('jq', 'jq . f.json'),
    @('yq without -i', "yq '.a' f.yml"),
    @('yq with the indent option -I', "yq -I 2 '.a' f.yml"),
    @('fd', 'fd x'),
    @('ast-grep without -U', 'ast-grep run -p a src'),
    @('a duckdb query', 'duckdb -c "select 1"'),
    @('a duckdb query with a stream merge', 'duckdb -c "select 1" 2>&1'),
    @('a duckdb query with a redirect to /dev/null', 'duckdb -c "select 1" 2>/dev/null'),
    @('a bare git tag with a stream merge', 'git tag 2>&1'),
    @('an export search after a duckdb query', 'duckdb -c "select 1"; rg -i export docs'),
    @('an export search after a duckdb search', 'rg -l duckdb docs | rg -i export'),
    @('a duckdb in-memory database', 'duckdb :memory: -c "select 1"'),
    @('git worktree list', 'git worktree list'),
    @('git worktree list with an option before', 'git -C . worktree list'),
    @('git stash list', 'git stash list'),
    @('git stash show', 'git stash show'),
    @('a bare git tag', 'git tag'),
    @('git tag -l', 'git tag -l'),
    @('git notes list', 'git notes list'),
    @('perl -Ilib', 'perl -Ilib x.pl'),
    @('perl -Mstrict', 'perl -Mstrict -e "print 1"'),
    @('perl -MList::Util', 'perl -MList::Util -e "print 1"'),
    @('a search of the word duckdb', 'rg duckdb .claude'),
    @('a search of a phrase with duckdb', 'rg "use duckdb for queries" docs'),
    @('a git grep of a phrase with duckdb', 'git log --grep "run duckdb tests"'),
    @('a duckdb option with an argument', 'duckdb -separator , -c "select 1"')) |
      ForEach-Object { @{ Name = $_[0]; Command = $_[1] } }
}

Describe 'reviewer-shell-scope.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    $script:Repo = New-TestRepo 'reviewer-shell'
  }

  Context 'Reviewer shell scope' {
    It 'The reviewer shell hook denies <Name>' -ForEach $script:Denied {
      $result = Invoke-ShellHook $script:Repo 'reviewer-shell-scope.ps1' $Command
      $result.ExitCode | Should-Be 2
      $result.Output | Should-MatchString 'writes only review.md'
      $result.Output | Should-MatchString 'The code scout writes no file'
    }
    It 'The reviewer shell hook denies <Name> as a change of the git state' -ForEach $script:GitDenied {
      $result = Invoke-ShellHook $script:Repo 'reviewer-shell-scope.ps1' $Command
      $result.ExitCode | Should-Be 2
      $result.Output | Should-MatchString 'changes no git state'
    }
    It 'The reviewer shell hook allows <Name>' -ForEach $script:Allowed {
      $result = Invoke-ShellHook $script:Repo 'reviewer-shell-scope.ps1' $Command
      $result.ExitCode | Should-Be 0
    }
    It 'The reviewer shell hook allows an empty command' {
      $result = Invoke-ShellHook $script:Repo 'reviewer-shell-scope.ps1' ''
      $result.ExitCode | Should-Be 0
    }
  }
}
