# commit-helpers.ps1 - dot-sourced by commit-cycle.ps1 and commit-quick.ps1: the helper functions of the commit scripts.
# It holds the commit of a path set (Save-Paths), the autosquash (Invoke-Autosquash, Test-AutosquashResult), and its checks
# (Get-StrandedFixups, Get-SquashBaseProblem, Assert-SquashBaseIsAncestor), with Stop-WithLines, Invoke-Git,
# Get-GitDirectory, and the constants $GroupOrder and $TreeFileName. The functions read $Repo of the script that loads
# this file.

$GroupOrder = @('tooling', 'docs', 'code')
$TreeFileName = 'claude-autosquash-tree.txt'

function Stop-WithLines([string[]] $Lines) {
  $Lines | ForEach-Object { Write-Host $_ }
  exit 1
}

function Invoke-Git([string[]] $Arguments) {
  $output = & git -C $Repo -c core.quotepath=false @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) { Stop-WithLines @("git $($Arguments -join ' ') failed: $(($output | ForEach-Object { "$_" }) -join ' ')") }
  return @($output | ForEach-Object { "$_" })
}

function Get-GitDirectory { return @(Invoke-Git @('rev-parse', '--absolute-git-dir'))[0] }

# The "fixup!" commits of <base>..HEAD whose target subject belongs to a commit of the same range.
function Get-StrandedFixups([string] $SquashBase) {
  $subjects = @(Invoke-Git @('log', '--format=%h %s', "$SquashBase..HEAD"))
  $plain = @($subjects | ForEach-Object { $_.Substring($_.IndexOf(' ') + 1) } | Where-Object { $_ -notmatch '^fixup! ' })
  foreach ($entry in $subjects) {
    $subject = $entry.Substring($entry.IndexOf(' ') + 1)
    if ($subject -notmatch '^fixup! (.+)$') { continue }
    if ($Matches[1] -in $plain) { "a fixup! commit stays above ${SquashBase}: $entry" }
  }
}

# The problem line when the squash base is no ancestor of HEAD (the rebase would move the branch onto another
# history), else $null.
function Get-SquashBaseProblem([string] $SquashBase) {
  & git -C $Repo merge-base --is-ancestor $SquashBase HEAD 2>&1 | Out-Null
  if ($LASTEXITCODE -eq 0) { return $null }
  "the squash base $($SquashBase.Substring(0, [Math]::Min(7, $SquashBase.Length))) is no ancestor of HEAD."
}

# Stops with the problem line of Get-SquashBaseProblem.
function Assert-SquashBaseIsAncestor([string] $SquashBase) {
  $problem = Get-SquashBaseProblem $SquashBase
  if ($problem) { Stop-WithLines @($problem) }
}

# Reads the tree and the squash base that Invoke-Autosquash stored before its rebase.
function Test-AutosquashResult {
  $problems = [Collections.Generic.List[string]]::new()
  $treeFile = Join-Path (Get-GitDirectory) $TreeFileName
  if (-not (Test-Path -LiteralPath $treeFile)) { Stop-WithLines @('no stored autosquash tree.') }
  $stored = @(Get-Content -LiteralPath $treeFile)
  $before = $stored[0]
  $SquashBase = $stored[1]
  Assert-SquashBaseIsAncestor $SquashBase
  $after = @(Invoke-Git @('rev-parse', 'HEAD^{tree}'))[0]
  if ($before -ne $after) { $problems.Add('the HEAD tree changed in the autosquash.') }
  foreach ($line in @(Get-StrandedFixups $SquashBase)) { $problems.Add($line) }
  if ($problems.Count -gt 0) { Stop-WithLines $problems }
}

# Runs git rebase --autosquash onto the squash base. Without -AbortOnConflict a conflict prints the conflict lines, leaves
# the rebase in progress, and exits 1. With -AbortOnConflict a conflict runs git rebase --abort and returns the conflict
# paths; without a conflict it returns nothing.
function Invoke-Autosquash([string] $SquashBase, [switch] $AbortOnConflict) {
  $treeFile = Join-Path (Get-GitDirectory) $TreeFileName
  [IO.File]::WriteAllText($treeFile, "$(@(Invoke-Git @('rev-parse', 'HEAD^{tree}'))[0])`n$SquashBase`n")
  $version = [regex]::Match((git --version), '(\d+)\.(\d+)')
  $isModern = [int]$version.Groups[1].Value -gt 2 -or ([int]$version.Groups[1].Value -eq 2 -and [int]$version.Groups[2].Value -ge 44)
  $previousSequenceEditor = $env:GIT_SEQUENCE_EDITOR
  $previousEditor = $env:GIT_EDITOR
  $env:GIT_EDITOR = 'true'
  try {
    if ($isModern) {
      $output = & git -C $Repo rebase --no-autostash --autosquash $SquashBase 2>&1
    } else {
      $env:GIT_SEQUENCE_EDITOR = 'true'
      $output = & git -C $Repo rebase -i --no-autostash --autosquash $SquashBase 2>&1
    }
    $exit = $LASTEXITCODE
  } finally {
    $env:GIT_SEQUENCE_EDITOR = $previousSequenceEditor
    $env:GIT_EDITOR = $previousEditor
  }
  if ($exit -eq 0) { return }
  $conflicts = @(& git -C $Repo -c core.quotepath=false diff --name-only --diff-filter=U)
  if ($conflicts.Count -eq 0) { Stop-WithLines @("git rebase --autosquash failed: $(($output | ForEach-Object { "$_" }) -join ' ')") }
  if ($AbortOnConflict) {
    [void](Invoke-Git @('rebase', '--abort'))
    return @($conflicts)
  }
  $lines = @($conflicts | ForEach-Object { "autosquash conflict: $_" })
  $lines += 'resolve, git add, git -c core.editor=true rebase --continue, then run commit-cycle.ps1 -Verify'
  Stop-WithLines $lines
}

# Commits the paths of one step or group: it stages them, takes every other staged path out of the index for the commit,
# makes a plain commit, and stages the other paths again, so a staged file of another step stays out of the commit.
# "git commit --only" is no option: with core.ignorecase=true (Windows) it matches the old and the new name of a
# case-only rename to the same path, commits the new content under the old name, and leaves the rename staged.
function Save-Paths([string[]] $Paths, [string[]] $CommitArguments) {
  $addFile = Join-Path ([IO.Path]::GetTempPath()) "hf-commit-cycle-$([Guid]::NewGuid().ToString('N')).txt"
  $otherFile = Join-Path ([IO.Path]::GetTempPath()) "hf-commit-cycle-$([Guid]::NewGuid().ToString('N')).txt"
  try {
    # With core.ignorecase=true the changed paths can name only the old case of a renamed path: the index names (the new
    # case) join the list. A path that is gone from the work tree and the index (the old path of "git mv") has nothing to
    # add: its deletion is already staged.
    if ((& git -C $Repo config --get core.ignorecase) -eq 'true') {
      $Paths = @(@($Paths) + @($Paths | ForEach-Object { Invoke-Git @('ls-files', '--', ":(icase,literal)$_") }) |
          Sort-Object -Unique -CaseSensitive)
    }
    $toAdd = @($Paths | Where-Object {
        (Test-Path -LiteralPath (Join-Path $Repo $_)) -or @(Invoke-Git @('ls-files', '--', $_)).Count -gt 0 })
    [IO.File]::WriteAllLines($addFile, [string[]]$toAdd)
    if ($toAdd.Count -gt 0) { [void](Invoke-Git @('add', '-A', "--pathspec-from-file=$addFile")) }

    $staged = @(Invoke-Git @('diff', '--cached', '--name-status', '--no-renames') | ForEach-Object { ($_ -split "`t", 2)[1] })
    $others = @($staged | Where-Object { $path = $_; @($Paths | Where-Object { $_ -ieq $path }).Count -eq 0 })
    if ($others.Count -gt 0) {
      [IO.File]::WriteAllLines($otherFile, [string[]]$others)
      [void](Invoke-Git @('reset', '-q', "--pathspec-from-file=$otherFile"))
    }
    try { [void](Invoke-Git (@('commit', '-q') + $CommitArguments)) }
    finally {
      if ($others.Count -gt 0) { [void](Invoke-Git @('add', '-A', "--pathspec-from-file=$otherFile")) }
    }
  } finally {
    Remove-Item -LiteralPath $addFile, $otherFile -Force -ErrorAction SilentlyContinue
  }
}
