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
    @('writeFileSync', "node -e `"require('fs').writeFileSync('a','b')`"")) |
      ForEach-Object { @{ Name = $_[0]; Command = $_[1] } }
  $script:Allowed = @(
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
    @('a stream merge in a pwsh -Command program', 'pwsh -NoProfile -Command "Get-Content a.txt 2>&1"')) |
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
