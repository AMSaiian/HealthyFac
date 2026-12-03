# checkout-helpers.ps1 - dot-sourced by area-verification.ps1 (so by verify-changed.ps1, run-area.ps1, and run-tests.ps1),
# run-helpers.ps1 (so by check-handoff.ps1), cleanup-changed.ps1, record-turn-start.ps1, tree-id.ps1, check-plan.ps1,
# commit-cycle.ps1, commit-quick.ps1, format-changed.ps1, start-feature.ps1, reviewer-write-scope.ps1, and reviewer-shell-scope.ps1: the one
# definition of the tree ID and the area paths, the main branch ref, the default base, the feature base, the state paths,
# the area mutex (New-AreaMutex), the turn state of the Stop hook (Get-TurnTreePath), the one reader of the changed
# paths (Get-ChangedPaths, Get-AreaChangedPaths), the file patterns of the verification, the scratch folder of the reviewer (ReviewerScratchFolder), the
# folder name of a branch (ConvertTo-FolderName), and the start state of a session (Get-StartStatePath, Write-StartState,
# Get-StartState, Get-CurrentStartState, Test-ReusedBranch). The run
# helpers are in ../run-helpers.ps1. Git only.
# The cleanup and the verification take the same area mutex, so it is re-entrant for the hook and the cleanup in one thread.

# The path lists of the test areas, defined once for Get-TreeId and run-area.ps1: the frontend area, the tooling area,
# and the paths that belong to no area (the backend area is every other path).
$script:AreaPaths = @{
  frontend = @('frontend', 'keycloak-theme')
  tooling = @('.claude', 'CLAUDE.md', 'scripts')
  noArea = @('docs', 'README.md', '.gitignore')
}

# One git tree ID for the working tree of a checkout: every tracked and every untracked file that .gitignore does not
# exclude. Two equal IDs mean the same content. -Area limits the tree to one test area:
#   frontend  the folders frontend/ and keycloak-theme/;
#   backend   every other path, except the paths of the frontend and tooling areas and docs/, README.md, and
#             .gitignore (the paths that belong to no area);
#   tooling   only .claude/, CLAUDE.md, and scripts/ (the agent tools and the verify stack);
#   all       the whole tree.
# -Ref reads the tree of a commit instead of the working tree. The function works on a copy of the index
# (GIT_INDEX_FILE), so the real index, every ref, and every file stay as they are. The written blobs and trees stay as
# loose objects; `git gc` prunes them after 2 weeks. It throws when git fails.
function Get-TreeId([string] $Repo, [string] $Area = 'all', [string] $Ref) {
  $indexPath = (git -C $Repo rev-parse --path-format=absolute --git-path index 2>$null)
  if ($LASTEXITCODE -ne 0 -or -not $indexPath) { throw "No git checkout: $Repo" }
  $indexPath = $indexPath.Trim()

  $temporaryIndex = Join-Path ([IO.Path]::GetTempPath()) "hf-tree-id-$([Guid]::NewGuid().ToString('N')).idx"
  $previousIndex = $env:GIT_INDEX_FILE
  try {
    $env:GIT_INDEX_FILE = $temporaryIndex
    if ($Ref) {
      git -C $Repo read-tree $Ref 2>$null | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "git read-tree $Ref failed." }
    } else {
      if (Test-Path -LiteralPath $indexPath) { Copy-Item -LiteralPath $indexPath -Destination $temporaryIndex }
      git -C $Repo add -A 2>$null | Out-Null
      if ($LASTEXITCODE -ne 0) { throw 'git add failed.' }
    }
    $excluded = @(switch ($Area) {
      'backend' { $script:AreaPaths.frontend + $script:AreaPaths.tooling + $script:AreaPaths.noArea }
      'frontend' { @('.') + @($script:AreaPaths.frontend | ForEach-Object { ":(exclude)$_" }) }
      'tooling' { @('.') + @($script:AreaPaths.tooling | ForEach-Object { ":(exclude)$_" }) }
      'all' { @() }
      default { throw "Unknown area: $Area" }
    })
    if ($excluded.Count -gt 0) {
      # -f: with -Ref, the copy holds the base content, which differs from HEAD and from the files after a commit on the
      # branch, and git rm refuses such entries without it. --cached on a copy of the index touches no file.
      git -C $Repo rm -r -q -f --cached --ignore-unmatch -- @excluded 2>$null | Out-Null
      if ($LASTEXITCODE -ne 0) { throw 'git rm --cached failed.' }
    }
    $tree = git -C $Repo write-tree 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $tree) { throw 'git write-tree failed.' }
    $tree.Trim()
  }
  finally {
    if ($null -eq $previousIndex) { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue } else { $env:GIT_INDEX_FILE = $previousIndex }
    Remove-Item -LiteralPath $temporaryIndex, "$temporaryIndex.lock" -Force -ErrorAction SilentlyContinue
  }
}

# The ref of the main branch: origin/<MainBranch> when that remote-tracking ref exists, else the local <MainBranch>
# (the local branch can be behind origin). It never fetches. It writes the note to the host, not to the output, when it
# falls back ("Note: origin/<MainBranch> not found; <Use> the local <MainBranch>.").
function Get-MainBranchRef(
  [string] $Repo, [string] $MainBranch = 'develop', [string] $Use = 'the base is the merge base with') {
  git -C $Repo rev-parse --verify --quiet "refs/remotes/origin/$MainBranch" 2>$null | Out-Null
  if ($LASTEXITCODE -eq 0) { return "origin/$MainBranch" }
  Write-Host "Note: origin/$MainBranch not found; $Use the local $MainBranch."
  return $MainBranch
}

# The base of a feature: the "Base:" SHA of the plan header (Get-PlanBase of plan-sections.ps1, which the caller
# loads), else Get-DefaultBase.
function Get-FeatureBase([string] $Repo, [string[]] $PlanLines, [string] $MainBranch = 'develop') {
  $planBase = Get-PlanBase $PlanLines
  if ($planBase) { return $planBase }
  return Get-DefaultBase $Repo $MainBranch
}

# The default base of a feature: the merge base of HEAD and origin/<MainBranch> when that remote-tracking ref exists,
# else the merge base with the local <MainBranch> (the local branch can be behind origin, so it can add the commits of
# other features to the diff). It never fetches. It writes the note to the host, not to the output, when it falls back.
# Returns nothing when git finds no merge base.
function Get-DefaultBase([string] $Repo, [string] $MainBranch = 'develop') {
  $ref = Get-MainBranchRef $Repo $MainBranch
  $base = git -C $Repo merge-base HEAD $ref 2>$null
  if ($LASTEXITCODE -ne 0 -or -not $base) { return }
  return $base.Trim()
}

# The output lines and the exit code of a git command that prints paths, with core.quotepath=false (raw UTF-8 paths).
# PowerShell decodes native output with [Console]::OutputEncoding, which is the OEM code page in a redirected process
# (e.g. cp866), so a path with non-ASCII characters would not match its file. The call reads UTF-8 and restores both
# encodings after it.
function Get-GitLines([string] $Repo, [string[]] $Arguments) {
  $previousConsole = [Console]::OutputEncoding
  $previousPipe = $OutputEncoding
  $utf8 = [Text.UTF8Encoding]::new($false)
  try {
    [Console]::OutputEncoding = $utf8
    $OutputEncoding = $utf8
    $lines = @(git -C $Repo -c core.quotepath=false @Arguments 2>$null)
    [pscustomobject]@{ Lines = $lines; ExitCode = $LASTEXITCODE }
  }
  finally {
    [Console]::OutputEncoding = $previousConsole
    $OutputEncoding = $previousPipe
  }
}

# The absolute path of a state file in the git directory of the checkout (relative in the main checkout, absolute in a
# worktree).
function Get-GitStatePath([string] $repo, [string] $name) {
  [IO.Path]::GetFullPath((git -C $repo rev-parse --git-path $name), (Resolve-Path -LiteralPath $repo).ProviderPath)
}

# The file that holds the tree ID of a session at the start of its turn.
function Get-TurnTreePath([string] $repo, [string] $sessionId) {
  $safe = $sessionId -replace '[^A-Za-z0-9_-]', '_'
  Get-GitStatePath $repo "claude-turn-$safe.txt"
}

# Deletes the turn files that no session has written for longer than $maxAge. Each prompt of a live session rewrites
# its file, so only the files of ended sessions age out.
function Remove-StaleTurnStates([string] $repo, [TimeSpan] $maxAge) {
  $directory = Split-Path (Get-GitStatePath $repo 'claude-turn-x.txt')
  if (-not (Test-Path -LiteralPath $directory -PathType Container)) { return }
  $limit = [DateTime]::UtcNow - $maxAge
  Get-ChildItem -LiteralPath $directory -Filter 'claude-turn-*.txt' -File |
    Where-Object { $_.LastWriteTimeUtc -lt $limit } |
    Remove-Item -Force -ErrorAction SilentlyContinue
}

# How long a verification or a cleanup waits for the area mutex.
$script:VerificationLockWait = [TimeSpan]::FromSeconds(480)

# The name of the mutex of one area of a checkout: Local\HealthyFac-verify-<first 16 hex characters of the SHA-256 of the
# canonical path>-<area>. The canonical path is the full path without a trailing separator, in lower case.
function Get-AreaMutexName([string] $Repo, [string] $Area) {
  $canonical = [IO.Path]::GetFullPath($Repo).TrimEnd([char]92, [char]47).ToLowerInvariant()
  $repoHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($canonical)))
  "Local\HealthyFac-verify-$($repoHash.Substring(0, 16))-$Area"
}

# The named mutex of one area of a checkout. The verification stage (area-verification.ps1, so run-area.ps1 and run-tests.ps1,
# both areas) takes it, and cleanup-changed.ps1 and verify-changed.ps1 take the backend mutex. No copy of the name exists
# (Artur, 2026-12-02). The mutex is re-entrant for one thread.
function New-AreaMutex([string] $Repo, [string] $Area) {
  [Threading.Mutex]::new($false, (Get-AreaMutexName $Repo $Area))
}

# The file patterns of the verification (area-verification.ps1): the build runs for a changed backend file that matches
# one, and the lint for a web file.
$script:BackendPatterns = @('*.cs', '*.csproj', '*.props', '*.targets')
$script:WebPatterns = @('*.ts', '*.html', '*.css', '*.json', '*.webmanifest')

# The files that a lint of a web project covers: the web patterns ($script:WebPatterns), without package-lock.json files.
function Get-VerificationWebFiles([string[]] $Paths) {
  @($Paths | Where-Object { $path = $_; $path -notlike '*package-lock.json' -and @($script:WebPatterns | Where-Object { $path -like $_ }).Count -gt 0 })
}

# The folder of the checkout (repo-relative, forward slashes) where the reviewer may write scratch files: both reviewer
# hooks (reviewer-write-scope.ps1, reviewer-shell-scope.ps1) read it. .gitignore ignores artifacts/.
$script:ReviewerScratchFolder = 'artifacts/claude-review'

# True when the repo path (forward slashes) belongs to the test area: backend (every path outside the frontend, tooling,
# and no-area lists), frontend, or tooling.
function Test-PathInArea([string] $Path, [string] $Area) {
  $isFrontend = @($script:AreaPaths.frontend | Where-Object { $Path -eq $_ -or $Path -like "$_/*" }).Count -gt 0
  if ($Area -eq 'frontend') { return $isFrontend }
  if ($Area -eq 'tooling') { return @($script:AreaPaths.tooling | Where-Object { $Path -eq $_ -or $Path -like "$_/*" }).Count -gt 0 }
  $isOtherArea = @($script:AreaPaths.tooling + $script:AreaPaths.noArea |
      Where-Object { $Path -eq $_ -or $Path -like "$_/*" }).Count -gt 0
  return -not $isFrontend -and -not $isOtherArea
}

# The changed paths of the checkout since the base (git diff plus untracked files), with forward slashes, sorted, unique,
# without empty lines. Paths are raw UTF-8 text (Get-GitLines). The one reader of the changed paths for the flow scripts.
function Get-ChangedPaths([string] $Repo, [string] $Base) {
  @(@((Get-GitLines $Repo @('diff', '--name-only', '--no-renames', $Base)).Lines) +
    @((Get-GitLines $Repo @('ls-files', '--others', '--exclude-standard')).Lines) |
      Where-Object { $_ } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object -Unique)
}

# The changed paths of the test area since the base.
function Get-AreaChangedPaths([string] $Repo, [string] $Base, [string] $Area) {
  @(Get-ChangedPaths $Repo $Base | Where-Object { Test-PathInArea $_ $Area })
}

# The regex of a glob of a Files line or of test-features.json: "**/" any folders (or none), "**" any path, "*" a name
# part. The regex matches a whole repo path (forward slashes).
function ConvertTo-GlobRegex([string] $Glob) {
  '^' + ([regex]::Escape($Glob) -replace '\\\*\\\*/', '(.*/)?' -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*') + '$'
}

# The folder name of a branch: the branch name without a leading "feature/", then "-" for each "/".
function ConvertTo-FolderName([string] $Branch) {
  ($Branch -creplace '^feature/', '') -replace '/', '-'
}

# The file that holds the start state of a checkout (start-feature.ps1 writes it).
function Get-StartStatePath([string] $Repo) {
  Get-GitStatePath $Repo 'claude-start.json'
}

# Writes the start state: the branch, the kind of the session (spec or quick), whether the call reused an existing
# branch, and the start point and its SHA of a new branch. An empty start point or SHA is stored as null.
function Write-StartState(
  [string] $Repo, [string] $Branch, [ValidateSet('spec', 'quick')] [string] $Kind, [bool] $IsReused,
  [string] $StartPoint, [string] $StartSha) {
  $state = [ordered]@{
    branch = $Branch
    kind = $Kind
    isReused = $IsReused
    startPoint = if ($StartPoint) { $StartPoint } else { $null }
    startSha = if ($StartSha) { $StartSha } else { $null }
  }
  [IO.File]::WriteAllText((Get-StartStatePath $Repo), ($state | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}

# The start state of a checkout (Branch, Kind, IsReused, StartPoint, StartSha), or $null when the file is missing or
# holds no JSON object.
function Get-StartState([string] $Repo) {
  $path = Get-StartStatePath $Repo
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
  try { $json = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop } catch { return $null }
  if ($json -isnot [pscustomobject]) { return $null }
  [pscustomobject]@{
    Branch = $json.branch
    Kind = $json.kind
    IsReused = [bool] $json.isReused
    StartPoint = $json.startPoint
    StartSha = $json.startSha
  }
}

# The start state, but only when it names the branch that the checkout has now, else $null. The one rule for "the start
# state counts".
function Get-CurrentStartState([string] $Repo) {
  $state = Get-StartState $Repo
  if ($null -eq $state) { return $null }
  $current = git -C $Repo branch --show-current 2>$null
  if ($state.Branch -ne "$current".Trim()) { return $null }
  return $state
}

# True only when the start state exists, marks a reused branch, and names the branch that the checkout has now.
function Test-ReusedBranch([string] $Repo) {
  $state = Get-CurrentStartState $Repo
  return $null -ne $state -and $state.IsReused
}
