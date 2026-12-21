# check-review-routing.ps1 - prints the one allowed handoff target for a review.md, so the
# reviewer routes by a fixed rule (.claude/agents/reviewer.md, Report).
# Usage: pwsh .claude/check-review-routing.ps1 <path to review.md> -Scope <cycle|delta|branch|branch-delta|quick>
# -Scope branch (the task "review branch"): line 4 of review.md must be "Scope: branch" (the review of the whole
# branch). -Scope cycle (the tasks of a cycle): no line of review.md may be "Scope: branch". A mismatch exits 1 with
# "review.md line 4 does not match the scope <scope>: write or remove 'Scope: branch'."
# -Scope quick (the review of a batch of the quick lane) and -Scope delta (a later round of the delta reviewer,
# .claude/agents/reviewer-delta.md): line 4 of review.md must be "Scope: <scope>", else the script exits 1 with
# "review.md line 4 does not match the scope <scope>: write 'Scope: <scope>'.". Any other scope: no line of review.md
# may be "Scope: quick" or "Scope: delta", else "review.md line 4 does not match the scope <scope>: remove 'Scope:
# <line>'.". With -Scope quick the lines are "quick approved (round R)" for APPROVE and "quick findings (round R)" for
# CHANGES_REQUESTED. -Scope delta routes as -Scope cycle, with one more route (see Observations).
# -Scope branch-delta (the fix round of branch findings, "review branch, delta" of the delta reviewer): line 4 of
# review.md must be "Scope: branch-delta". It routes as -Scope branch, with one more route: APPROVE with 1 or more
# observations is "reviewer branch-close (cycle C, round R, observations n)".
# Output: one line "<target> <reason>", where target is "spec", "executor", "artur", "reviewer", "branch", or "quick".
# An APPROVE goes to the executor ("executor approved (...)"): it commits the cycle (.claude/commit-cycle.ps1). With
# -Scope branch the lines are "branch approved (cycle C)" for APPROVE and "branch findings (cycle C)" for
# CHANGES_REQUESTED.
# The script counts the "### F<n> <SEVERITY> [<CODE|SPEC|MANUAL>]" headings of "## Open"; a summary table in review.md
# is ignored. [MANUAL] is a step that only Artur can do (a migration run, a manual check). Routing order for -Scope cycle
# and -Scope delta: "executor approved" (APPROVE); "spec not-converging"; "executor code-fixes (cycle C, round R, open
# [SPEC] n, open [MANUAL] m)" when [CODE] findings are open (each open count only when it is above 0); "spec
# spec-findings (cycle C, round R, open [SPEC] n, open [MANUAL] m)" when [SPEC] but no [CODE] findings are open; "artur
# manual-steps (cycle C, round R, open [MANUAL] m)" when only [MANUAL] findings are open.
# Not converging: a finding in "## Open" with "REOPENED (<count>)" of at least $ReopenLimit (the same finding stays open
# after a fix), or a round of at least $NotConvergingRound.
# Observations: "## Observations" holds one "### O<n> <title>" block per doubt of the delta reviewer, outside its scope.
# An observation never counts as a finding. -Scope delta with APPROVE and 1 or more observations routes "reviewer
# full-close (cycle C, round R, observations n)": the full reviewer closes the cycle. -Scope cycle, -Scope branch, and
# -Scope quick exit 1 with an observation: the full reviewer makes each one a finding or removes it. -Scope
# branch-delta allows observations as -Scope delta does.
# Exit code 1 when review.md lacks the Cycle line, the Round line, the verdict, or the "## Open" section, and when:
# - a "### " heading in "## Open" does not have the form "### F<n> <BLOCKER|MAJOR|MINOR> [<CODE|SPEC|MANUAL>] <title>";
# - a "### " heading in "## Observations" does not have the form "### O<n> <title>";
# - APPROVE has an open BLOCKER or MAJOR.
# Every check above also applies with -Scope branch and -Scope quick.
# REOPENED counts only inside "## Open", so a closed or accepted finding never routes.
param(
  [Parameter(Mandatory = $true)][string]$ReviewPath,
  [Parameter(Mandatory = $true)][ValidateSet('cycle', 'delta', 'branch', 'branch-delta', 'quick')][string]$Scope
)

$NotConvergingRound = 4
$ReopenLimit = 1
$Severities = @('BLOCKER', 'MAJOR', 'MINOR')
$Targets = @('CODE', 'SPEC', 'MANUAL')
$LineFourScopes = @('quick', 'delta', 'branch-delta')

if (-not (Test-Path $ReviewPath)) { Write-Error "No file: $ReviewPath"; exit 1 }
$text = Get-Content -Raw -Path $ReviewPath
$lineFour = @($text -split '\r?\n')[3]

foreach ($lineScope in $LineFourScopes) {
  $hasScopeLine = [regex]::IsMatch($text, "(?m)^Scope:\s*$lineScope\s*$")
  $isLineFourScope = $lineFour -match "^Scope:\s*$lineScope\s*$"
  if ($Scope -eq $lineScope -and -not $isLineFourScope) {
    Write-Error "review.md line 4 does not match the scope ${lineScope}: write 'Scope: $lineScope'."
    exit 1
  }
  if ($Scope -ne $lineScope -and $hasScopeLine) {
    Write-Error "review.md line 4 does not match the scope ${Scope}: remove 'Scope: $lineScope'."
    exit 1
  }
}

$hasBranchLine = [regex]::IsMatch($text, '(?m)^Scope:\s*branch\s*$')
$isLineFourBranch = $lineFour -match '^Scope:\s*branch\s*$'
if (($Scope -eq 'branch' -and -not $isLineFourBranch) -or ($Scope -ne 'branch' -and $hasBranchLine)) {
  Write-Error "review.md line 4 does not match the scope ${Scope}: write or remove 'Scope: branch'."
  exit 1
}

$cycle = [regex]::Match($text, '(?m)^Cycle:\s*(\d+)\s*$')
$round = [regex]::Match($text, '(?m)^Round:\s*(\d+)\s*$')
$verdict = [regex]::Match($text, '(?m)^Verdict:\s*(APPROVE|CHANGES_REQUESTED)\s*$')
if (-not $cycle.Success -or -not $round.Success -or -not $verdict.Success) {
  Write-Error 'review.md needs the lines "Cycle: C", "Round: R", and "Verdict: APPROVE|CHANGES_REQUESTED".'
  exit 1
}

$openSection = [regex]::Match($text, '(?ms)^## Open\s*$(.*?)(?=^## |\z)')
if (-not $openSection.Success) {
  Write-Error 'review.md has no "## Open" section.'
  exit 1
}


$openText = $openSection.Groups[1].Value
$errors = [Collections.Generic.List[string]]::new()
$counts = @{}
foreach ($severity in $Severities) { foreach ($target in $Targets) { $counts["$severity $target"] = 0 } }
foreach ($heading in [regex]::Matches($openText, '(?m)^### (.*)$')) {
  $finding = [regex]::Match($heading.Groups[1].Value, '^F\d+ (BLOCKER|MAJOR|MINOR) \[(CODE|SPEC|MANUAL)\] \S')
  if (-not $finding.Success) {
    $errors.Add("The heading '### $($heading.Groups[1].Value.Trim())' in ## Open is not '### F<n> <SEVERITY> [<TARGET>] <title>'.")
    continue
  }
  $counts["$($finding.Groups[1].Value) $($finding.Groups[2].Value)"]++
}

$observationSection = [regex]::Match($text, '(?ms)^## Observations\s*$(.*?)(?=^## |\z)')
$observationCount = 0
if ($observationSection.Success) {
  foreach ($heading in [regex]::Matches($observationSection.Groups[1].Value, '(?m)^### (.*)$')) {
    if ($heading.Groups[1].Value -notmatch '^O\d+ \S') {
      $errors.Add("The heading '### $($heading.Groups[1].Value.Trim())' in ## Observations is not '### O<n> <title>'.")
      continue
    }
    $observationCount++
  }
}
if ($Scope -notin 'delta', 'branch-delta' -and $observationCount -gt 0) {
  $errors.Add("review.md holds $observationCount observations: a full review makes each one a finding or removes it.")
}

$blocking = 0
foreach ($target in $Targets) { $blocking += $counts["BLOCKER $target"] + $counts["MAJOR $target"] }
if ($verdict.Groups[1].Value -eq 'APPROVE' -and $blocking -gt 0) {
  $errors.Add("Verdict: APPROVE with $blocking open BLOCKER or MAJOR findings.")
}
if ($errors.Count -gt 0) { $errors | ForEach-Object { Write-Error $_ -ErrorAction Continue }; exit 1 }
$open = @{}
foreach ($target in $Targets) { $open[$target] = $counts["BLOCKER $target"] + $counts["MAJOR $target"] + $counts["MINOR $target"] }

$reopenCounts = [regex]::Matches($openText, 'REOPENED\s*\((\d+)\)') | ForEach-Object { [int]$_.Groups[1].Value }
$maxReopened = ($reopenCounts | Measure-Object -Maximum).Maximum
if ($null -eq $maxReopened) { $maxReopened = 0 }

$isBranchReview = $Scope -in 'branch', 'branch-delta'
$isQuickReview = $Scope -eq 'quick'
$r = [int]$round.Groups[1].Value
$c = [int]$cycle.Groups[1].Value
$openSuffix = (@(foreach ($target in 'SPEC', 'MANUAL') { if ($open[$target] -gt 0) { ", open [$target] $($open[$target])" } })) -join ''

if ($isQuickReview) {
  if ($verdict.Groups[1].Value -eq 'APPROVE') { "quick approved (round $r)" } else { "quick findings (round $r)" }
} elseif ($isBranchReview -and $verdict.Groups[1].Value -eq 'APPROVE' -and $observationCount -gt 0) {
  "reviewer branch-close (cycle $c, round $r, observations $observationCount)"
} elseif ($isBranchReview) {
  if ($verdict.Groups[1].Value -eq 'APPROVE') { "branch approved (cycle $c)" } else { "branch findings (cycle $c)" }
} elseif ($verdict.Groups[1].Value -eq 'APPROVE' -and $observationCount -gt 0) {
  "reviewer full-close (cycle $c, round $r, observations $observationCount)"
} elseif ($verdict.Groups[1].Value -eq 'APPROVE') {
  "executor approved (cycle $c, round $r)"
} elseif ($maxReopened -ge $ReopenLimit -or $r -ge $NotConvergingRound) {
  "spec not-converging (cycle $c, round $r, max REOPENED $maxReopened)"
} elseif ($open['SPEC'] -gt 0 -and $open['CODE'] -eq 0) {
  "spec spec-findings (cycle $c, round $r$openSuffix)"
} elseif ($open['MANUAL'] -gt 0 -and $open['CODE'] -eq 0) {
  "artur manual-steps (cycle $c, round $r$openSuffix)"
} else {
  "executor code-fixes (cycle $c, round $r$openSuffix)"
}
