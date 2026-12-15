#Requires -Version 7
# Stop and SubagentStop hook: runs the verification stage (Invoke-AreaVerification, area-verification.ps1) for the changed
# files of the checkout and reports the problems back to the agent that stops. For each area (backend, then frontend) the
# stage formats the changed files (format-changed.ps1), builds the solution or lints the web projects, and reads the
# diagnostics of the changed files. A build writes into artifacts/claude-verify (backend), so a test run of another session
# that locks the bin/ DLLs never fails the stop. Exit code 2 blocks the stop and sends stderr to that agent, so a subagent
# fixes its own diagnostics before it reports to the main session.
# The hook uses git only. It verifies the checkout (the main one or a git worktree) that holds this script file:
# "git -C <script folder> rev-parse --show-toplevel". Claude Code runs the script of the project root in which the
# session started, and that root never changes during a session. The hook never reads the hook input cwd (the
# session can move to a folder outside the checkout or into another checkout), CLAUDE_PROJECT_DIR, or a transcript.
# So a session verifies its own checkout only: start each feature session in its feature worktree
# (start-feature.ps1).
# The changed files are the uncommitted paths (Get-ChangedPaths against HEAD). An area with no changed path is skipped. An
# area whose stored Verification result (result-<area>-verify.json, pass or fail) holds the current tree of the area is skipped
# too: a run script or an earlier stop verified that tree. So a failed stop at the same tree does not block again. The hook keeps no state file of its own.
# A web project of the list without node_modules is never verified: the report holds one line for it after the
# problems ("<project>/node_modules is missing: run npm ci in <project>"), and the stop exits 2. The hook never runs
# npm. The line stores no result, so the next stop at the same tree reports it again, unless the stage stored a fail for
# the problems of the verified projects.
# Outputs: Claude Code shows no plain stdout of a Stop or SubagentStop hook that exits 0
# (code.claude.com/docs/en/hooks).
# The hook collects the "Cleanup ..." notes of the stage, the lock skip line, and the report of a repeated failure
# in one list. At exit 0 with 1 or more lines it writes one JSON object {"systemMessage": "<the lines>"} to stdout and
# nothing else; with no line it writes nothing. At exit 2 stderr holds the report and then the notes; stdout stays
# empty.
# The stage takes the area mutex, so one verification of an area per checkout runs
# at a time; a stage that waits too long prints a skip line and the next stop checks the files again.
# The hook does nothing (no build, no cleanup, no report) when the tree ID of the working tree equals the one that
# record-turn-start.ps1 stored at the start of the turn (UserPromptSubmit, by session_id).
# The hook blocks once per stop attempt. When stop_hook_active is set, it reports and lets the turn end,
# so a warning Claude cannot fix does not loop.
# The reviewers and the code scout never edit the repo, so the hook does nothing at the SubagentStop of the agent types
# "reviewer", "reviewer-delta", and "code-scout" (.claude/agents/) and in a session started by hand with
# HEALTHYFAC_SESSION_ROLE=reviewer. They share the checkout with the executor, so a run there would verify its files.
# The Stop of the main session does nothing while an executor subagent is in flight (an entry of background_tasks with
# type "subagent" and agent_type "executor"): the executor verifies its own files at its SubagentStop, and a build of
# its half-done edits would report them to the spec writer, which must not fix them.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'area-verification.ps1')

$hookInput = try { [Console]::In.ReadToEnd() | ConvertFrom-Json } catch { $null }
if ($env:HEALTHYFAC_SESSION_ROLE -eq 'reviewer') { exit 0 }
$ReadOnlyAgentTypes = @('reviewer', 'reviewer-delta', 'code-scout')
if ($hookInput.hook_event_name -eq 'SubagentStop' -and $hookInput.agent_type -in $ReadOnlyAgentTypes) { exit 0 }
$isExecutorInFlight = $hookInput.hook_event_name -eq 'Stop' -and
  @($hookInput.background_tasks | Where-Object { $_.type -eq 'subagent' -and $_.agent_type -eq 'executor' }).Count -gt 0
if ($isExecutorInFlight) { exit 0 }
$solutionPath = 'backend/HealthyFac.slnx'

# The notes of the stage and the skip lines: one list. Claude Code shows no plain stdout of a hook that exits 0, so an
# exit 0 with lines writes them as one systemMessage; an exit 2 writes the report and then the lines to stderr.
$messageLines = [Collections.Generic.List[string]]::new()

# The one function that writes the stdout and ends the hook.
function Stop-Hook([int] $ExitCode, [string] $Report) {
  if ($ExitCode -eq 0) {
    if ($messageLines.Count -gt 0) { Write-Output (@{ systemMessage = $messageLines -join [Environment]::NewLine } | ConvertTo-Json -Compress) }
    exit 0
  }
  [Console]::Error.WriteLine((@($Report) + @($messageLines)) -join [Environment]::NewLine)
  exit $ExitCode
}

# The checkout (main or worktree) that holds the directory, or nothing when the directory is not inside a checkout.
function Get-WorktreeRoot([string] $directory) {
  if (-not $directory -or -not (Test-Path -LiteralPath $directory -PathType Container)) { return }
  $root = git -C $directory rev-parse --show-toplevel 2>$null
  if ($LASTEXITCODE -ne 0 -or -not $root) { return }
  [IO.Path]::GetFullPath($root).TrimEnd([char]92, [char]47)
}

$worktree = Get-WorktreeRoot $PSScriptRoot
if (-not $worktree -or -not (Test-Path (Join-Path $worktree $solutionPath))) { exit 0 }

$currentTree = try { Get-TreeId -Repo $worktree } catch { $null }
if (-not $currentTree) {
  $messageLines.Add("Verification of $worktree skipped: git could not read the tree of the checkout.")
  Stop-Hook 0
}
$turnPath = if ($hookInput.session_id) { Get-TurnTreePath $worktree $hookInput.session_id }
$isUnchangedInTurn = $turnPath -and (Test-Path -LiteralPath $turnPath) -and
  ((Get-Content -LiteralPath $turnPath -Raw).Trim() -eq $currentTree)
if ($isUnchangedInTurn) { exit 0 }

$changed = @(Get-ChangedPaths $worktree 'HEAD')
$failed = [Collections.Generic.List[object]]::new()
$missingProjects = [Collections.Generic.List[string]]::new()
foreach ($area in 'backend', 'frontend') {
  $pathsOfArea = @($changed | Where-Object { Test-PathInArea $_ $area })
  if ($pathsOfArea.Count -eq 0) { continue }
  $areaTree = Get-TreeId -Repo $worktree -Area $area
  $isVerified = @(Get-RunResults $worktree | Where-Object { $_.kind -eq $script:RunResultKinds.verify -and $_.area -eq $area -and $_.tree -eq $areaTree }).Count -gt 0
  if ($isVerified) { continue }

  $stageArguments = @{ Repo = $worktree; Area = $area; Files = $pathsOfArea }
  if ($area -eq 'backend') { $stageArguments.ArtifactsPath = Join-Path $worktree 'artifacts/claude-verify' }
  $stage = Invoke-AreaVerification @stageArguments
  foreach ($note in $stage.Notes) { $messageLines.Add($note) }
  if ($stage.Status -eq 'locked') {
    $messageLines.Add("Verification of $area in $worktree skipped: another run held the lock for $($script:VerificationLockWait.TotalSeconds) seconds. The next stop checks the files again.")
  }
  if ($stage.Status -eq 'fail') { $failed.Add($stage) }
  foreach ($project in @($stage.Missing)) { if ($project -and $project -notin $missingProjects) { $missingProjects.Add($project) } }
}
if ($failed.Count -eq 0 -and $missingProjects.Count -eq 0) { Stop-Hook 0 }

$report = @(
  'The build or the frontend lint reports problems in the changed files of the checkout. ' +
    'Fix every item before you finish.'
  "Changed files in ${worktree}:"
  foreach ($stage in $failed) { $stage.Problems }
  foreach ($project in $missingProjects) { "$project/node_modules is missing: run npm ci in $project" }
) -join [Environment]::NewLine

if ($hookInput.stop_hook_active) {
  $messageLines.Insert(0, "Verification still fails after one fix attempt:$([Environment]::NewLine)$report")
  Stop-Hook 0
}

Stop-Hook 2 $report
