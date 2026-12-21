#Requires -Version 7
# next-review.ps1 - prints the one allowed next review task of a cycle, so the spec writer chooses the reviewer by a
# fixed rule and never by its own judgement (.claude/commands/spec.md, Routing). The delta reviewer never asks for a
# full review itself: only this script and the routing line "reviewer full-close" do.
# Usage: pwsh .claude/next-review.ps1 <feature folder> [-Repo <path>] [-Revised] [-Branch [-Full]]
#        -Repo: the checkout of the feature (default: the checkout that holds this script file).
#        -Revised: the spec writer changed or added steps of the open cycle since the last round (Revisions).
#        -Branch: the review after the last cycle (executor FEATURE DONE); see Branch output below.
#        -Full: with -Branch, Artur asked for a full branch review.
# Output: one line, in this order of the rules:
# - the lines of a fix round (see Branch output) when review.md is a fix round of branch findings: the cycle of
#   Fixup steps after "branch findings" ends with READY FOR REVIEW, and its review is the branch fix round, never a
#   cycle review that replaces the branch review.md;
# - "full round-1 (cycle C)": review.md belongs to another review: no review.md, its "Cycle:" line differs from the
#   "Cycle:" line of plan.md, or it holds a "Scope: quick", "Scope: branch", or "Scope: branch-delta" line (the last review was a quick or an
#   approved branch review). Its open findings are not findings of this cycle, so this rule comes first. In the last
#   cycle of plan.md (the highest "### Cycle N" heading), round 1 is the branch review instead (the lines of Branch
#   output without a fix round): it reads the same diff and the commits before it, so a cycle review would double it;
# - "wait open-findings (open [SPEC] n, open [MANUAL] m)": an open [SPEC] or [MANUAL] finding in "## Open" of
#   review.md of this cycle (also of a checkpoint); the spec writer settles it first (Revisions, Manual Steps), and no
#   review runs;
# - "full round-1 (cycle C)": review.md holds "Round: 0" (only checkpoints of the cycle ran,
#   .claude/agents/reviewer.md, Check). It comes before the skip: the checkpoint tree can equal the checkout;
# - "skip unchanged-tree (<tree ID>)": the tree of the checkout equals the "Reviewed tree:" line of review.md;
# - "full revised (cycle C)": -Revised;
# - "full contract-change (<paths>)": the diff from the reviewed tree to the checkout names a package file
#   (*.csproj, *.props, package.json, package-lock.json) or a migration (a "Migrations/" folder);
# - "delta (cycle C, round R)": every other case. R is the next round.
# Branch output (-Branch), in this order of the rules:
# - "full branch": -Full, or plan.md has no "Branch reviewed: <tree ID>" line (no branch review approved yet);
# - a fix round: review.md holds "Scope: branch" or "Scope: branch-delta" and "Verdict: CHANGES_REQUESTED" (branch
#   findings that a cycle of Fixup steps fixed). It comes before the approved tree. Its lines are "wait open-findings
#   (...)", "skip unchanged-tree (<tree ID>)", "full branch-since (<Reviewed tree>)" when the fix diff names a package
#   file or a migration, else "delta branch (round R)": the delta reviewer checks the fix diff and the open findings;
# - "skip unchanged-tree (<tree ID>)": the tree of the checkout equals the "Branch reviewed:" tree;
# - "full branch-since (<tree ID>)": the full reviewer reviews only the change after the "Branch reviewed:" tree.
# Exit code 1 when plan.md has no "Cycle:" line, or review.md of the same cycle has no "Reviewed tree:" line.
param(
  [Parameter(Mandatory = $true)][string]$Folder,
  [string]$Repo = (git -C $PSScriptRoot rev-parse --show-toplevel),
  [switch]$Revised,
  [switch]$Branch,
  [switch]$Full
)

$ErrorActionPreference = 'Stop'
$ContractPathPattern = '(?i)(\.csproj$|\.props$|(^|/)package(-lock)?\.json$|(^|/)Migrations/)'

$planPath = Join-Path $Folder 'plan.md'
$reviewPath = Join-Path $Folder 'review.md'
$planText = Get-Content -Raw -LiteralPath $planPath
$planCycle = [regex]::Match($planText, '(?m)^Cycle:\s*(\d+)\s*$')
if (-not $planCycle.Success) { Write-Error "plan.md has no 'Cycle:' line: $planPath"; exit 1 }
$cycle = [int]$planCycle.Groups[1].Value

$reviewText = if (Test-Path -LiteralPath $reviewPath) { Get-Content -Raw -LiteralPath $reviewPath } else { '' }

function Get-OpenWaitLine([string] $text) {
  $openText = [regex]::Match($text, '(?ms)^## Open\s*$(.*?)(?=^## |\z)').Groups[1].Value
  $openSpec = [regex]::Matches($openText, '(?m)^### F\d+ \w+ \[SPEC\]').Count
  $openManual = [regex]::Matches($openText, '(?m)^### F\d+ \w+ \[MANUAL\]').Count
  if ($openSpec + $openManual -gt 0) { "wait open-findings (open [SPEC] $openSpec, open [MANUAL] $openManual)" }
}

function Get-BranchLine([string] $tree) {
  $approvedTree = [regex]::Match($planText, '(?m)^Branch reviewed:\s*([0-9a-f]{40})\s*$')
  if ($Full -or -not $approvedTree.Success) { return 'full branch' }
  if ($tree -eq $approvedTree.Groups[1].Value) { return "skip unchanged-tree ($tree)" }
  "full branch-since ($($approvedTree.Groups[1].Value))"
}

function Get-ContractPaths([string] $fromTree, [string] $toTree) {
  @(git -C $Repo diff --name-only $fromTree $toTree | Where-Object { $_ -match $ContractPathPattern })
}

$isBranchFixRound = [regex]::IsMatch($reviewText, '(?m)^Scope:\s*(branch|branch-delta)\s*$') -and
  [regex]::IsMatch($reviewText, '(?m)^Verdict:\s*CHANGES_REQUESTED\s*$')
if ($Branch -or $isBranchFixRound) {
  $tree = "$(& (Join-Path $PSScriptRoot 'tree-id.ps1') -Repo $Repo)".Trim()
  if ($isBranchFixRound -and -not $Full) {
    $waitLine = Get-OpenWaitLine $reviewText
    if ($waitLine) { $waitLine; exit 0 }
    $fixBase = [regex]::Match($reviewText, '(?m)^Reviewed tree:\s*([0-9a-f]{40})\s*$')
    if (-not $fixBase.Success) { Write-Error "review.md has no 'Reviewed tree:' line: $reviewPath"; exit 1 }
    if ($tree -eq $fixBase.Groups[1].Value) { "skip unchanged-tree ($tree)"; exit 0 }
    if ((Get-ContractPaths $fixBase.Groups[1].Value $tree).Count -gt 0) { "full branch-since ($($fixBase.Groups[1].Value))"; exit 0 }
    $branchRound = [int][regex]::Match($reviewText, '(?m)^Round:\s*(\d+)\s*$').Groups[1].Value
    "delta branch (round $($branchRound + 1))"
    exit 0
  }
  Get-BranchLine $tree
  exit 0
}
$reviewCycle = [regex]::Match($reviewText, '(?m)^Cycle:\s*(\d+)\s*$')
$isOtherReview = [regex]::IsMatch($reviewText, '(?m)^Scope:\s*(quick|branch|branch-delta)\s*$')
$isCheckpointOnly = [regex]::IsMatch($reviewText, '(?m)^Round:\s*0\s*$')
$isOtherReviewFile = -not $reviewCycle.Success -or [int]$reviewCycle.Groups[1].Value -ne $cycle -or $isOtherReview
$cycleNumbers = @([regex]::Matches($planText, '(?m)^#{2,3} Cycle (\d+)\b') | ForEach-Object { [int]$_.Groups[1].Value })
$isLastCycle = $cycleNumbers.Count -gt 0 -and $cycle -eq ($cycleNumbers | Measure-Object -Maximum).Maximum
if ($isOtherReviewFile) {
  if ($isLastCycle) { Get-BranchLine "$(& (Join-Path $PSScriptRoot 'tree-id.ps1') -Repo $Repo)".Trim(); exit 0 }
  "full round-1 (cycle $cycle)"
  exit 0
}

$waitLine = Get-OpenWaitLine $reviewText
if ($waitLine) {
  $waitLine
  exit 0
}

if ($isCheckpointOnly) {
  if ($isLastCycle) { Get-BranchLine "$(& (Join-Path $PSScriptRoot 'tree-id.ps1') -Repo $Repo)".Trim(); exit 0 }
  "full round-1 (cycle $cycle)"
  exit 0
}

$reviewedTree = [regex]::Match($reviewText, '(?m)^Reviewed tree:\s*([0-9a-f]{40})\s*$')
if (-not $reviewedTree.Success) { Write-Error "review.md has no 'Reviewed tree:' line: $reviewPath"; exit 1 }
$tree = "$(& (Join-Path $PSScriptRoot 'tree-id.ps1') -Repo $Repo)".Trim()
if ($tree -eq $reviewedTree.Groups[1].Value) {
  "skip unchanged-tree ($tree)"
  exit 0
}

if ($Revised) {
  "full revised (cycle $cycle)"
  exit 0
}

$contractPaths = @(Get-ContractPaths $reviewedTree.Groups[1].Value $tree)
if ($contractPaths.Count -gt 0) {
  "full contract-change ($($contractPaths -join ', '))"
  exit 0
}

$round = [int][regex]::Match($reviewText, '(?m)^Round:\s*(\d+)\s*$').Groups[1].Value
"delta (cycle $cycle, round $($round + 1))"
