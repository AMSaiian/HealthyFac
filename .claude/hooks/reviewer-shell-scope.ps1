#Requires -Version 7
# PreToolUse hook of the read-only subagents (frontmatter of .claude/agents/reviewer.md, reviewer-delta.md, and
# code-scout.md, matcher Bash|PowerShell): a reviewer writes only review.md with the Edit tool (reviewer-write-scope.ps1),
# and scratch files with the Write tool into artifacts/claude-review/ of the checkout ($script:ReviewerScratchFolder of
# checkout-helpers.ps1, which both reviewer hooks read); the code scout writes no file. None of them writes a file
# through the shell.
# It denies (exit code 2, the reason on stderr) a shell command that holds a known write form: a > or >> redirect to a
# path (also into the scratch folder), tee, New-Item, Copy-Item, Move-Item, Remove-Item, cp, mv, rm, mkdir, or touch as
# a command word (at the start, or after ;, &, |, (, a backtick, or a space), and the forms of shell-write-forms.ps1
# (sed or perl with an in-place option, Set-Content, Add-Content, Out-File, writeFileSync, appendFileSync, write_text,
# .write(, WriteAllText, WriteAllLines, sd, yq -i, ast-grep -U; the handoff guard uses the same list), fd with -x, -X,
# --exec, or --exec-batch, and duckdb with COPY ... TO, EXPORT, .output, .once, ATTACH, or a database file as its first
# argument (any word that does not start with - and is not :memory:). It also denies a git command with a subcommand
# that changes the index, the working tree, the history, or the remote state (add, rm, mv, reset, restore, checkout,
# switch, stash, commit, apply, clean, rebase, merge, cherry-pick, update-index, notes, revert, am, pull, push, fetch,
# read-tree, checkout-index, worktree, tag) at the start of the command or after |, ;, &&, ||, or a line break, also
# with options before the subcommand; its reason differs from the write forms. The read-only forms git worktree list,
# git stash list and show, a bare git tag, git tag -l and --list, and git notes list and show stay allowed. The >
# redirect check reads the command with each single- or double-quoted string replaced by a word, so a > inside an awk
# program or a git format is no redirect. The quoted string that follows -c, -Command, -e, or --eval is a nested
# program: the redirect check also reads it, with its own inner quoted strings replaced. Every other form reads the
# whole command.
# Allowed forms are removed before the match: a redirect to /dev/null, $null, or NUL (>, >>, 2>, *>, with or without a
# space), a stream merge (2>&1, >&2, 1>&2), and Out-Null. A script that the Write tool saved runs with
# pwsh -NoProfile -File artifacts/claude-review/<name>.ps1. A comparison operator in a PowerShell expression (-gt, -ge)
# holds no > and is no redirect.
# Limit: a pattern check. It can deny a valid command (for example, git rm, or git tag -n), and it
# misses a write form that is not in the list (for example, git config, or a duckdb command that runs a script file).
# A redirect inside a quoted string that no -c, -Command, -e, or --eval introduces, or inside a nested program of a
# nested program, passes. No hook checks what a scratch script does when it runs (pwsh -NoProfile -File
# artifacts/claude-review/<name>.ps1), so a write inside it reaches any file; reviewer.md forbids it.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'checkout-helpers.ps1')
. (Join-Path $PSScriptRoot 'shell-write-forms.ps1')
$hookInput = try { [Console]::In.ReadToEnd() | ConvertFrom-Json } catch { $null }
$command = "$($hookInput.tool_input.command)"
if (-not $command) { exit 0 }

$AllowedForms = @(
  '(?i)(?:\d|\*|&)?>{1,2}\s*(?:/dev/null|\$null|NUL)\b',
  '\d*>&\d+',
  '(?i)\bOut-Null\b'
)
$text = $command
foreach ($allowed in $AllowedForms) { $text = $text -replace $allowed, '' }

$RedirectForm = '(?<![=<>-])>{1,2}&?\s*[''"]?[^\s>&=''"]'
$QuotedString = $script:QuotedStringPattern
$NestedProgram = '(?i)(?:^|\s)(?:-c|-Command|-e|--eval)\s+(?:"(?<program>[^"]*)"|''(?<program>[^'']*)'')'
$redirectTexts = @($text) + @([regex]::Matches($text, $NestedProgram) | ForEach-Object { $_.Groups['program'].Value })
$hasRedirect = @($redirectTexts | Where-Object { [regex]::Replace($_, $QuotedString, 'Q') -match $RedirectForm }).Count -gt 0
$WriteForms = @(
  '(?i)\btee\b',
  '(?i)\b(New-Item|Copy-Item|Move-Item|Remove-Item)\b',
  '(?i)(^|[;&|(\s`])(cp|mv|rm|mkdir|touch)\s',
  '(?-i)(^|[;&|(\s`])fd\s(?:[^|;&]*\s)?(-x|-X|--exec|--exec-batch)\b'
) + $script:SharedWriteForms

$DuckDbOptionsWithArgument = '-c', '-cmd', '-s', '-f', '-init', '-separator', '-newline', '-nullvalue', '-format-file',
  '-storage-version', '-manual'
$DuckDbWriteForm = '(?is)\bCOPY\b.*\bTO\b|\bEXPORT\b|\.output\b|\.once\b|\bATTACH\b'
$hasDuckDbWrite = $false
foreach ($part in Get-CommandParts $text) {
  $words = @($part.Stripped.Trim() -split '\s+')
  if ($words[0] -notmatch '^duckdb(?:\.exe)?$') { continue }

  if ($part.Original -match $DuckDbWriteForm) { $hasDuckDbWrite = $true }
  $isArgument = $false
  foreach ($word in $words | Select-Object -Skip 1) {
    if ($isArgument) { $isArgument = $false; continue }
    if ($word -in $DuckDbOptionsWithArgument) { $isArgument = $true; continue }
    if ($word.StartsWith('-') -or $word -eq ':memory:') { continue }
    $hasDuckDbWrite = $true
  }
}
$GitStateForm = '(?i)(?:^|[;&|]|\r?\n)\s*git\s+(?:-\S+\s+(?:[^-\s]\S*\s+)?)*' +
  '(?:(?:add|rm|mv|reset|restore|checkout|switch|commit|apply|clean|rebase|merge|cherry-pick|update-index|' +
  'revert|am|pull|push|fetch|read-tree|checkout-index)(?:\s|$)|' +
  '(?:worktree|notes)(?!\s+(?:list|show)\b)(?:\s|$)|stash(?!\s+(?:list|show)\b)(?:\s|$)|' +
  'tag(?!\s*(?:$|[;&|\r\n])|\s+(?:-l|--list)\b)(?:\s|$))'
if ($text -match $GitStateForm) {
  [Console]::Error.WriteLine(
    'The reviewer changes no git state. To see an untracked file, read it, or use git status --porcelain and ' +
    'git diff --no-index /dev/null <file>.')
  exit 2
}

$isDenied = $hasRedirect -or $hasDuckDbWrite -or @($WriteForms | Where-Object { $text -match $_ }).Count -gt 0
if (-not $isDenied) { exit 0 }

[Console]::Error.WriteLine(
  'This agent writes no file through the shell: this shell command writes a file. A reviewer writes only ' +
  "review.md with the Edit tool, and a scratch file with the Write tool into $script:ReviewerScratchFolder/ of the " +
  'worktree (run it with pwsh -NoProfile -File). The code scout writes no file.')
exit 2
