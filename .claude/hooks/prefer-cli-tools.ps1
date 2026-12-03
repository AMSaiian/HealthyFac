#Requires -Version 7
# PreToolUse hook (matcher Bash|PowerShell): deny a command that a tool of CLAUDE.md, Command Line Tools, replaces.
# The hook reads the PreToolUse JSON from stdin and checks tool_input.command. It removes each quoted part ("..." and
# '...') first, so text inside quotes never counts. A command word is the first word of the command, or the first word
# after |, ;, &&, ||, or a line break. It denies these command words, only when the substitute is on PATH:
#   find                          -> fd   (always)
#   sed, perl                     -> sd   (the same command part holds an in-place option: -i, -i.bak, a group of
#                                          options without an argument before i (perl -pi, sed -Ei), or
#                                          --in-place; -I, -M, and -m are none)
#   python, python3, py (.exe ok) -> bun  (the whole command holds no "# python-lib: <library>")
# Deny form: the JSON of executor-run-foreground.ps1 on stdout, exit code 0. Every other command: no output, exit 0.
# Limits: (1) text inside quotes is not read, so a command inside quotes passes; (2) the hook does not look into a
# nested shell program (pwsh -Command "find ..."); (3) it denies only when the substitute is an application on PATH.
# jq, yq, duckdb, and ast-grep replace no command that the hook can name, so the hook does not check them.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'shell-write-forms.ps1')
$hookInput = try { [Console]::In.ReadToEnd() | ConvertFrom-Json } catch { $null }
$command = "$($hookInput.tool_input.command)"
if (-not $command.Trim()) { exit 0 }

$PythonMarker = '# python-lib:\s*\S'
$Rules = @(
  @{
    Word = '(?i)find'; Substitute = 'fd'; Needs = $null
    Reason = 'Use fd: fd <pattern> [path] (-e <extension>, -t f, --changed-within 1d), or the Glob tool.'
  }
  @{
    Word = '(?i)sed'; Substitute = 'sd'; Needs = $script:SedInPlaceOption
    Reason = "Use sd: sd '<old>' '<new>' <files>, or the Edit tool for one file."
  }
  @{
    Word = '(?i)perl'; Substitute = 'sd'; Needs = $script:PerlInPlaceOption
    Reason = "Use sd: sd '<old>' '<new>' <files>, or the Edit tool for one file."
  }
  @{
    Word = '(?i)(?:python|python3|py)(?:\.exe)?'; Substitute = 'bun'; Needs = $null
    Reason = 'Use bun: bun -e ''<code>'' or bun <file>.ts; jq, yq, or duckdb for data. Python is allowed only for a ' +
      'library that Bun lacks: end the command with # python-lib: <library>.'
  }
)

$parts = Get-CommandParts $command
$hasMarker = $command -match $PythonMarker

foreach ($part in $parts) {
  $trimmed = $part.Stripped.TrimStart()
  foreach ($rule in $Rules) {
    if ($trimmed -notmatch "^$($rule.Word)(?:\s|$)") { continue }
    if ($rule.Needs -and $trimmed -notmatch $rule.Needs) { continue }
    if ($rule.Substitute -eq 'bun' -and $hasMarker) { continue }
    if (-not (Get-Command $rule.Substitute -CommandType Application -ErrorAction SilentlyContinue)) { continue }

    @{
      hookSpecificOutput = @{
        hookEventName            = 'PreToolUse'
        permissionDecision       = 'deny'
        permissionDecisionReason = $rule.Reason
      }
    } | ConvertTo-Json -Compress -Depth 5
    exit 0
  }
}
exit 0
