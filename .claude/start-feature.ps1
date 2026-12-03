#Requires -Version 7
# start-feature.ps1 - opens the Claude Code session of one branch (the spec writer, or the quick lane with -Quick) in the
# worktree of the branch, in a Windows Terminal tab. The spec writer runs the executor and the reviewer as subagents
# (.claude/agents/), so the branch needs no other session.
#
# The session runs in the worktree, not in the main checkout, because Claude Code takes the Stop hook script and the
# rules from the project root in which a session starts, and the hook verifies the checkout of its own script file:
# a session that starts in the main checkout never formats, builds, or lints the files of the worktree. The subagents
# work in the checkout of the session.
# The branch name is the first argument. The script adds no prefix and makes no check for a slash.
# Order of the script. Each stop prints its line, exits 1, and creates no branch, no worktree, and no state file:
#   1. git check-ref-format must accept the branch name.
#      Then no refused character: ' ; " | < > $ & a backtick, and U+2018 to U+201B (the tab command or the folder name
#      cannot take them). The script makes no other character check.
#   2. -ReuseBranch needs -Quick: the /spec flow rewrites the history of its branch.
#   3. The main checkout comes from the git common directory of the script folder.
#   4. git fetch origin. A failure prints a note, and the script uses the local refs.
#   5. The branch exists locally (refs/heads/<branch>) and on origin (refs/remotes/origin/<branch>), or in neither place.
#   6. -ReuseBranch creates no branch: a branch that exists in neither place stops the script.
#   7. The worktree: the worktree that has the branch checked out, else a new worktree
#      <main checkout>-worktrees\<folder name of the branch>: from the local branch, from a branch only on origin
#      (--track), or from a new branch (--no-track) at the start point.
#   8. An existing branch with -BaseBranch prints a note: the base branch is not used.
# The start point of a new branch: -BaseBranch <ref> as origin/<ref> when that ref exists, else <ref> when it is a
# commit, else develop (with a note); without -BaseBranch, develop (origin/develop when it exists).
# - Without -Resume: creates the worktree when the branch has none, writes the start state (Write-StartState), then
#   starts the session '<folder name>' with '/spec <folder name>' (effort high), or with -Quick the session
#   '<folder name>-quick' with '/quick <folder name>' (effort medium).
# - With -Resume: reopens the session by name (claude --resume), in the worktree of the branch, and writes no state. It
#   creates the worktree too when the branch has none.
# The tab opens with the Windows Terminal profile -TerminalProfile (name or GUID), runs pwsh with the user profile, and
# stays open after claude exits. --chrome gives the session and its subagents Claude in Chrome for the browser checks.
# -NoSession opens no tab: its last line is "Session command: <command>".
# Usage, from any folder (the script finds the repo from its own location):
#   pwsh .claude/start-feature.ps1 feature/late-fees
#   pwsh .claude/start-feature.ps1 hotfix/0.9.1 -BaseBranch main
#   pwsh .claude/start-feature.ps1 release/0.9.1 -Quick -ReuseBranch
#   pwsh .claude/start-feature.ps1 feature/late-fees -Resume
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Branch,
  [switch]$Quick,
  [switch]$Resume,
  [string]$BaseBranch,
  [switch]$ReuseBranch,
  [switch]$NoSession,
  [string]$TerminalProfile = 'PowerShell'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'hooks/checkout-helpers.ps1')

git check-ref-format --branch $Branch 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host "'$Branch' is no valid branch name."; exit 1 }

# The characters that the tab command or a folder name cannot take, as code points: ' ; " | < > $ & a backtick, and the
# typographic single quotes U+2018 to U+201B (PowerShell reads them as ').
$refusedCharacters = [char[]](0x27, 0x3B, 0x22, 0x7C, 0x3C, 0x3E, 0x24, 0x26, 0x60, 0x2018, 0x2019, 0x201A, 0x201B)
$foundCharacters = @($Branch.ToCharArray() | Where-Object { $refusedCharacters -contains $_ } | Select-Object -Unique)
if ($foundCharacters.Count -gt 0) {
  Write-Host "'$Branch' holds a character that the tab command or the folder name cannot take: $($foundCharacters -join ' ')."
  exit 1
}
if ($ReuseBranch -and -not $Quick) {
  Write-Host '-ReuseBranch needs -Quick: the /spec flow rewrites the history of its branch.'
  exit 1
}

$commonDir = git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir 2>$null
if ($LASTEXITCODE -ne 0 -or -not $commonDir) { Write-Host 'This script is not inside a git checkout.'; exit 1 }
$main = (Split-Path $commonDir -Parent) -replace '/', '\'

git -C $main fetch origin 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host 'Note: git fetch origin failed; the script uses the local refs.' }

git -C $main show-ref --verify --quiet "refs/heads/$Branch"
$isLocal = $LASTEXITCODE -eq 0
git -C $main show-ref --verify --quiet "refs/remotes/origin/$Branch"
$isOnOrigin = $LASTEXITCODE -eq 0
$isExisting = $isLocal -or $isOnOrigin
if ($ReuseBranch -and -not $isExisting) { Write-Host "'$Branch' does not exist; -ReuseBranch creates no branch."; exit 1 }

# The worktree that has the branch checked out, or nothing.
function Get-BranchWorktree {
  $path = $null
  foreach ($line in @(git -C $main worktree list --porcelain)) {
    if ($line -like 'worktree *') { $path = $line.Substring(9) }
    elseif ($line -eq "branch refs/heads/$Branch") { return ($path -replace '/', '\') }
  }
}

# The start point of a new branch.
function Get-StartPoint {
  if (-not $BaseBranch) { return Get-MainBranchRef $main 'develop' 'the new branch starts from' }
  git -C $main show-ref --verify --quiet "refs/remotes/origin/$BaseBranch"
  if ($LASTEXITCODE -eq 0) { return "origin/$BaseBranch" }
  git -C $main rev-parse --verify --quiet "$BaseBranch^{commit}" 2>$null | Out-Null
  if ($LASTEXITCODE -eq 0) { return $BaseBranch }
  Write-Host "Note: $BaseBranch not found; the new branch starts from develop."
  return Get-MainBranchRef $main 'develop' 'the new branch starts from'
}

$isNewBranch = $false
$worktree = Get-BranchWorktree
if (-not $worktree) {
  $worktree = Join-Path (Split-Path $main -Parent) "$(Split-Path $main -Leaf)-worktrees\$(ConvertTo-FolderName $Branch)"
  if ($isLocal) { git -C $main worktree add $worktree $Branch }
  elseif ($isOnOrigin) { git -C $main worktree add --track -b $Branch $worktree "origin/$Branch" }
  else {
    $startPoint = Get-StartPoint
    git -C $main worktree add --no-track $worktree -b $Branch $startPoint
  }
  if ($LASTEXITCODE -ne 0) { Write-Host "git worktree add failed for $worktree."; exit 1 }
  if (-not $isExisting) {
    $isNewBranch = $true
    $shortSha = (git -C $main rev-parse --short $startPoint).Trim()
    Write-Host "Created $Branch from $startPoint ($shortSha)."
  }
  Write-Host "Created the worktree $worktree on $Branch. Run 'npm ci' in its frontend folder before the first frontend test (docs/setup.md)."
}
if ($isExisting -and $BaseBranch) { Write-Host "Note: $Branch exists; -BaseBranch is not used." }

$feature = ConvertTo-FolderName $Branch
$kind = if ($Quick) { 'quick' } else { 'spec' }

# -Resume writes no state. A new branch stores its start point and SHA. An existing branch stores no start point and
# keeps the start SHA of the stored state of the same branch.
if (-not $Resume) {
  $startSha = $null
  if ($isNewBranch) { $startSha = (git -C $main rev-parse $startPoint).Trim() }
  else {
    $stored = Get-StartState $worktree
    if ($stored -and $stored.Branch -eq $Branch) { $startSha = $stored.StartSha }
    $startPoint = $null
  }
  Write-StartState $worktree $Branch $kind $ReuseBranch.IsPresent $startPoint $startSha
}

$session = if ($Quick) { "$feature-quick" } else { $feature }
$effort = if ($Quick) { 'medium' } else { 'high' }
$start = if ($Resume) { "--resume '$session'" } else {
  "--name '$session' --model opus '/$(if ($Quick) { 'quick' } else { 'spec' }) $feature'"
}
$command = "claude --chrome --effort $effort $start"

if ($NoSession) { Write-Host "Session command: $command"; exit 0 }

# The tab command holds no semicolon: Windows Terminal reads a semicolon as the separator of its own commands and
# would start the text after it as a new tab.
wt -w 0 new-tab -p $TerminalProfile -d $worktree --title $session pwsh -NoExit -Command $command
