#Requires -Version 7
# next-review.ps1 - prints the one allowed next review task of a cycle, so the spec writer chooses the reviewer by a
# fixed rule and never by its own judgement (.claude/commands/spec.md, Routing). The delta reviewer never asks for a
# full review itself: only this script and the routing line "reviewer full-close" do.
# Usage: pwsh .claude/next-review.ps1 <feature folder> [-Repo <path>] [-Revised]
#        -Repo: the checkout of the feature (default: the checkout that holds this script file).
#        -Revised: the spec writer changed or added steps of the open cycle since the last round (Revisions).
# Output: one line, in this order of the rules:
# - "full round-1 (cycle C)": review.md belongs to another review: no review.md, its "Cycle:" line differs from the
#   "Cycle:" line of plan.md, or it holds a "Scope: quick" or "Scope: branch" line (the last review was a quick or a
#   branch review). Its open findings are not findings of this cycle, so this rule comes first;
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
# Exit code 1 when plan.md has no "Cycle:" line, or review.md of the same cycle has no "Reviewed tree:" line.
param(
  [Parameter(Mandatory = $true)][string]$Folder,
  [string]$Repo = (git -C $PSScriptRoot rev-parse --show-toplevel),
  [switch]$Revised
)

$ErrorActionPreference = 'Stop'
$ContractPathPattern = '(?i)(\.csproj$|\.props$|(^|/)package(-lock)?\.json$|(^|/)Migrations/)'

$planPath = Join-Path $Folder 'plan.md'
$reviewPath = Join-Path $Folder 'review.md'
$planCycle = [regex]::Match((Get-Content -Raw -LiteralPath $planPath), '(?m)^Cycle:\s*(\d+)\s*$')
if (-not $planCycle.Success) { Write-Error "plan.md has no 'Cycle:' line: $planPath"; exit 1 }
$cycle = [int]$planCycle.Groups[1].Value

$reviewText = if (Test-Path -LiteralPath $reviewPath) { Get-Content -Raw -LiteralPath $reviewPath } else { '' }
$reviewCycle = [regex]::Match($reviewText, '(?m)^Cycle:\s*(\d+)\s*$')
$isOtherReview = [regex]::IsMatch($reviewText, '(?m)^Scope:\s*(quick|branch)\s*$')
$isCheckpointOnly = [regex]::IsMatch($reviewText, '(?m)^Round:\s*0\s*$')
$isOtherReviewFile = -not $reviewCycle.Success -or [int]$reviewCycle.Groups[1].Value -ne $cycle -or $isOtherReview
if ($isOtherReviewFile) {
  "full round-1 (cycle $cycle)"
  exit 0
}

$openText = [regex]::Match($reviewText, '(?ms)^## Open\s*$(.*?)(?=^## |\z)').Groups[1].Value
$openSpec = [regex]::Matches($openText, '(?m)^### F\d+ \w+ \[SPEC\]').Count
$openManual = [regex]::Matches($openText, '(?m)^### F\d+ \w+ \[MANUAL\]').Count
if ($openSpec + $openManual -gt 0) {
  "wait open-findings (open [SPEC] $openSpec, open [MANUAL] $openManual)"
  exit 0
}

if ($isCheckpointOnly) {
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

$changedPaths = @(git -C $Repo diff --name-only $reviewedTree.Groups[1].Value $tree)
$contractPaths = @($changedPaths | Where-Object { $_ -match $ContractPathPattern })
if ($contractPaths.Count -gt 0) {
  "full contract-change ($($contractPaths -join ', '))"
  exit 0
}

$round = [int][regex]::Match($reviewText, '(?m)^Round:\s*(\d+)\s*$').Groups[1].Value
"delta (cycle $cycle, round $($round + 1))"
