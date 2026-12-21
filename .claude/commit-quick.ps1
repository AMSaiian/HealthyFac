#Requires -Version 7
# commit-quick.ps1 - commits one item of the quick lane (.claude/commands/quick.md) as a new commit or as a fixup.
# Usage: pwsh .claude/commit-quick.ps1 <folder> (-Subject <subject> | -Fixup <subject of the target commit>)
#   [-Paths <path>[,<path>...]] [-Repo <path>] [-MainBranch <name>]
# -Subject and -Fixup are two parameter sets. -Repo is the checkout that holds this script file (not the current
# folder); -MainBranch is develop. The folder need not exist.
# The changed paths are the paths that differ from HEAD (git diff plus untracked files). The paths of the commit are
# the changed paths, or the paths of -Paths.
# The base: the "Base:" SHA of plan.md in the folder when the file exists, else the StartSha of the start state when its
# branch is the current branch, else the default base (Get-DefaultBase). The squash base: the "Reviewed by Artur:" SHA of
# plan.md when the file has one, else the base.
# Checks, all before the commit (the script collects every problem line, prints them, makes no commit, and exits 1):
# - at least 1 changed path ("nothing to commit.");
# - each path of -Paths is a changed path;
# - with -Subject: the paths of the commit belong to 1 commit group (tooling, docs, code), and the subject is right for
#   that group (Get-CommitProblems);
# - with -Fixup: the branch is no reused branch (a quick item there is a new commit), a base exists, and the subject
#   matches exactly 1 commit subject of <base>..HEAD;
# - when the branch is no reused branch and a squash base exists: the squash base is an ancestor of HEAD;
# - each changed area (backend, frontend, tooling) has a passed Full run or Affected run of the current tree
#   (Get-AreaRunNeeds against HEAD). A Filtered run and a Verification never satisfy it. A path of no area needs no
#   result. The check covers all changed paths, not only -Paths.
# Commit: Save-Paths with the subject alone, or with --fixup=<SHA of the target>. No body, no trailer, no --no-verify,
# no --author, no push, no amend.
# Autosquash: after the commit of either form, when the branch is no reused branch, a "fixup!" commit of
# <squash base>..HEAD has its target in that range, and the checkout is clean (git status --porcelain prints nothing):
# git rebase --autosquash onto the squash base (Invoke-Autosquash -AbortOnConflict). When the checkout is not clean the
# script prints "fixup not folded: the checkout is not clean." and makes no rebase. On a conflict the rebase is aborted;
# the script prints "autosquash conflict: <path>" for each path and "the fixup stays unfolded: <short SHA> <subject>",
# and exits 1.
# Output on success: the last line is "<short SHA> <subject>", read after the autosquash: the target commit for a folded
# fixup, else the commit of the new subject or of the fixup! commit. Exit code 0.
[CmdletBinding(DefaultParameterSetName = 'Subject')]
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Folder,
  [Parameter(Mandatory = $true, ParameterSetName = 'Subject')][string]$Subject,
  [Parameter(Mandatory = $true, ParameterSetName = 'Fixup')][string]$Fixup,
  [string[]]$Paths,
  [string]$Repo = (git -C $PSScriptRoot rev-parse --show-toplevel),
  [string]$MainBranch = 'develop'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'plan-sections.ps1')
. (Join-Path $PSScriptRoot 'hooks/checkout-helpers.ps1')
. (Join-Path $PSScriptRoot 'run-helpers.ps1')
. (Join-Path $PSScriptRoot 'commit-helpers.ps1')

$isFixup = $PSCmdlet.ParameterSetName -eq 'Fixup'
$problems = [Collections.Generic.List[string]]::new()
$changed = @(Get-ChangedPaths $Repo 'HEAD')
$commitPaths = if ($Paths) { @($Paths | ForEach-Object { $_ -replace '\\', '/' }) } else { $changed }
if ($changed.Count -eq 0) { Stop-WithLines @('nothing to commit.') }
foreach ($path in $commitPaths | Where-Object { $_ -notin $changed }) { $problems.Add("$path is not changed.") }

$planPath = Join-Path $Folder 'plan.md'
$planLines = if (Test-Path -LiteralPath $planPath) { @(Get-Content -LiteralPath $planPath) } else { @() }
$isReused = Test-ReusedBranch $Repo
$base = Get-PlanBase $planLines
if (-not $base) {
  $state = Get-CurrentStartState $Repo
  if ($state -and $state.StartSha) { $base = $state.StartSha }
}
if (-not $base) { $base = Get-DefaultBase $Repo $MainBranch }
$reviewedSha = Get-ReviewedMark $planLines
$squashBase = if ($reviewedSha) { $reviewedSha } else { $base }

$targetSha = $null
if ($isFixup) {
  if ($isReused) { $problems.Add('this branch is reused: a quick item is a new commit (-Subject).') }
  if (-not $base) { $problems.Add("no merge base of HEAD and $MainBranch.") }
  else {
    $entries = @(Invoke-Git @('log', '--format=%H%x09%s', "$base..HEAD"))
    $subjects = @($entries | ForEach-Object { $_.Substring($_.IndexOf("`t") + 1) })
    foreach ($text in @(Get-FixupSubjectProblems @([pscustomobject]@{ Subject = $Fixup }) $subjects $base)) { $problems.Add($text) }
    $matched = @($entries | Where-Object { $_.Substring($_.IndexOf("`t") + 1) -ceq $Fixup })
    if ($matched.Count -eq 1) { $targetSha = $matched[0].Substring(0, $matched[0].IndexOf("`t")) }
  }
} else {
  $groups = @($commitPaths | Where-Object { $_ -in $changed } | ForEach-Object { Get-CommitGroup $_ } | Select-Object -Unique)
  if ($groups.Count -gt 1) {
    $names = @($GroupOrder | Where-Object { $_ -in $groups }) -join ', '
    $problems.Add("the paths belong to $($groups.Count) commit groups ($names): commit each group with -Paths.")
  } elseif ($groups.Count -eq 1) {
    $commit = [pscustomobject]@{ Group = $groups[0]; Subject = $Subject }
    foreach ($text in @(Get-CommitProblems @($commit))) { $problems.Add($text) }
  }
}

if (-not $isReused -and $squashBase) {
  $squashBaseProblem = Get-SquashBaseProblem $squashBase
  if ($squashBaseProblem) { $problems.Add($squashBaseProblem) }
}
foreach ($need in @(Get-AreaRunNeeds $Repo 'HEAD' $false | Where-Object { -not $_.IsSatisfied })) {
  $problems.Add("$($need.Area) has no passed run of the current tree. Run: pwsh .claude/run-tests.ps1 -Area $($need.Area) -Changed -Base HEAD")
}
if ($problems.Count -gt 0) { Stop-WithLines $problems }

$commitArguments = if ($isFixup) { @("--fixup=$targetSha") } else { @('-m', $Subject) }
Save-Paths $commitPaths $commitArguments

if (-not $isReused -and $squashBase -and @(Get-StrandedFixups $squashBase).Count -gt 0) {
  if (@(Invoke-Git @('status', '--porcelain')).Count -gt 0) { Write-Host 'fixup not folded: the checkout is not clean.' }
  else {
    $conflicts = @(Invoke-Autosquash $squashBase -AbortOnConflict)
    if ($conflicts.Count -gt 0) {
      $lines = @($conflicts | ForEach-Object { "autosquash conflict: $_" })
      $lines += "the fixup stays unfolded: $(@(Invoke-Git @('log', '-1', '--format=%h %s'))[0])"
      Stop-WithLines $lines
    }
    Test-AutosquashResult
  }
}

$rangeBase = if ($squashBase) { "$squashBase..HEAD" } else { 'HEAD' }
$finalEntries = @(Invoke-Git @('log', '--format=%h %s', $rangeBase))
$wantedSubjects = if ($isFixup) { @("fixup! $Fixup", $Fixup) } else { @($Subject) }
foreach ($wanted in $wantedSubjects) {
  $final = $finalEntries | Where-Object { $_.Substring($_.IndexOf(' ') + 1) -ceq $wanted } | Select-Object -First 1
  if ($final) { Write-Host $final; break }
}
