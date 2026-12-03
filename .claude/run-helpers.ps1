#Requires -Version 7
# run-helpers.ps1 - dot-sourced by hooks/area-verification.ps1 (so by run-area.ps1, run-tests.ps1, and verify-changed.ps1) and by
# check-handoff.ps1, commit-cycle.ps1, and commit-quick.ps1: the helpers of the run scripts. The run results (Write-RunResult, Get-RunResults), the run need of the
# areas (Get-AreaRunNeeds, Get-RunNeedProblems), the passed count and the failed tests of a command (Get-PassedCount,
# Get-FailedTests), the test module constants, Invoke-RunCommand, the tool tests that the changed paths select
# (Get-PesterCovers, Get-ToolSuites, Invoke-ToolSuites), Invoke-ToolingRun, and the run lock of an area (Enter-RunLock,
# Remove-RunLock, Stop-Lock). It loads hooks/checkout-helpers.ps1 itself.
. (Join-Path $PSScriptRoot 'hooks/checkout-helpers.ps1')

# The entries of the "# Covers: <path or glob>[, <path or glob>...]" line of a Pester test file, or $null when the file has
# no such line (covers-convention.tests.ps1 reports it).
function Get-PesterCovers([string] $File) {
  $line = Select-String -LiteralPath $File -Pattern '^#\s*Covers:\s*(.+?)\s*$' | Select-Object -First 1
  if (-not $line) { return $null }
  @($line.Matches[0].Groups[1].Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# The script test suites (paths relative to the repo) that the changed paths select: each Pester test file under .claude/ and
# scripts/ whose own path or whose Covers entries match a changed path. An entry is a repo path or a glob. No suite appears
# twice.
function Get-ToolSuites([string] $Repo, [string[]] $Paths) {
  $suites = [Collections.Generic.List[string]]::new()
  foreach ($folder in '.claude', 'scripts') {
    $root = Join-Path $Repo $folder
    if (-not (Test-Path -LiteralPath $root)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.tests.ps1' | Sort-Object FullName) {
      $relative = [IO.Path]::GetRelativePath($Repo, $file.FullName).Replace('\', '/')
      if ($suites.Contains($relative)) { continue }
      $covers = @(Get-PesterCovers $file.FullName)
      $isSelected = @($Paths | Where-Object {
          $path = $_
          $path -eq $relative -or @($covers | Where-Object { $path -match (ConvertTo-GlobRegex $_) }).Count -gt 0
        }).Count -gt 0
      if ($isSelected) { $suites.Add($relative) }
    }
  }
  @($suites)
}

# Runs the given script test suites, each in its own process with its own log in the claude-runs folder, at most
# [Environment]::ProcessorCount at a time. Every suite is a Pester file: it runs through .claude/tests/run-pester.ps1
# beside the hooks folder. It returns an object with Lines (one
# "<suite>: passed|failed (exit <n>); log <path>" line for each suite) and Failure (the first failing suite with its
# first FAIL line as "<suite> - <line>", else $null).
function Invoke-ToolSuites([string] $Repo, [string[]] $Suites, [string] $LogPrefix) {
  $logFolder = Get-GitStatePath $Repo 'claude-runs'
  New-Item -ItemType Directory -Force $logFolder | Out-Null
  $stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
  $pesterRunner = Join-Path $PSScriptRoot 'tests/run-pester.ps1'
  $pending = [Collections.Generic.Queue[string]]::new([string[]]@($Suites))
  $active = [Collections.Generic.List[object]]::new()
  $runs = [Collections.Generic.List[object]]::new()
  while ($pending.Count -gt 0 -or $active.Count -gt 0) {
    while ($pending.Count -gt 0 -and $active.Count -lt [Environment]::ProcessorCount) {
      $suite = $pending.Dequeue()
      $log = Join-Path $logFolder "$LogPrefix-$stamp-$(Split-Path $suite -Leaf).log"
      $arguments = @('-NoProfile', '-File', $pesterRunner, (Join-Path $Repo $suite))
      $process = Start-Process pwsh -ArgumentList $arguments -WorkingDirectory $Repo `
        -RedirectStandardOutput $log -RedirectStandardError "$log.err" -NoNewWindow -PassThru
      $run = [pscustomobject]@{ Suite = $suite; Log = $log; Process = $process }
      $active.Add($run)
      $runs.Add($run)
    }
    foreach ($run in @($active | Where-Object { $_.Process.HasExited })) { [void]$active.Remove($run) }
    if ($active.Count -gt 0) { Start-Sleep -Milliseconds 100 }
  }
  foreach ($run in $runs) { $run.Process.WaitForExit() }
  $lines = [Collections.Generic.List[string]]::new()
  $failure = $null
  foreach ($run in $runs) {
    $suiteLines = @(Get-Content -LiteralPath $run.Log -ErrorAction SilentlyContinue)
    $exitCode = $run.Process.ExitCode
    $result = if ($exitCode -eq 0) { 'passed' } else { 'failed' }
    $lines.Add("$(Split-Path $run.Suite -Leaf): $result (exit $exitCode); log $($run.Log)")
    if ($exitCode -ne 0 -and -not $failure) {
      $firstFail = @($suiteLines | Where-Object { $_ -match '^\s*FAIL ' } | Select-Object -First 1)
      $reason = if ($firstFail) { $firstFail[0].Trim() } else { @($suiteLines)[-1] }
      $failure = "$(Split-Path $run.Suite -Leaf) - $reason"
    }
  }
  [pscustomobject]@{ Lines = $lines; Failure = $failure }
}

# The kind text of each result mode (the first words of the last line of a run, and the kind of a stored result), defined
# once for Write-RunResult, Invoke-ToolingRun, run-tests.ps1, and Write-CaseResult of the tests.
$script:RunResultKinds = @{ full = 'Full run'; affected = 'Affected run'; filtered = 'Filtered run'; verify = 'Verification' }

# Stores the result of a run script in <git dir>/claude-runs/result-<area>-<mode>.json (each worktree has its own git
# directory). Mode is "full" (run-area.ps1), "affected" (run-tests.ps1 -Changed), "filtered" (run-tests.ps1 -Feature or
# -Project), or "verify" (the verification stage); Status is "pass" or "fail".
function Write-RunResult([string] $Repo, [ValidateSet('full', 'affected', 'filtered', 'verify')][string] $Mode, [string] $Area, [string] $Tree, [string] $Status, [string] $Line) {
  $folder = Get-GitStatePath $Repo 'claude-runs'
  New-Item -ItemType Directory -Force $folder | Out-Null
  [ordered]@{
    kind = $script:RunResultKinds[$Mode]
    area = $Area
    tree = $Tree
    status = $Status
    line = $Line
    finished = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
  } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder "result-$Area-$Mode.json") -Encoding utf8
}

# The stored run results of the checkout as objects (kind, area, tree, status, line, finished).
function Get-RunResults([string] $Repo) {
  $folder = Get-GitStatePath $Repo 'claude-runs'
  if (-not (Test-Path -LiteralPath $folder)) { return @() }
  @(Get-ChildItem -LiteralPath $folder -Filter 'result-*.json' | Sort-Object Name |
      ForEach-Object { try { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json } catch { $null } } | Where-Object { $_ })
}

# The run need of each area (backend, frontend, tooling) of the checkout against the base: an object with Area, Tree (the
# tree of the area now), IsChanged (the tree differs from the tree of the area at the base), Need (none, affected, or
# full), and IsSatisfied. An unchanged area needs no run. In the last cycle a changed backend or frontend area needs a
# full run (satisfied by a passed Full run of the current tree); every other changed area needs an affected run
# (satisfied by a passed Full run or Affected run of the current tree). A Filtered run and a Verification never satisfy a need.
# Command is the command that satisfies the need ($null for none).
function Get-AreaRunNeeds([string] $Repo, [string] $Base, [bool] $IsLastCycle) {
  $results = @(Get-RunResults $Repo)
  foreach ($area in 'backend', 'frontend', 'tooling') {
    $tree = Get-TreeId -Repo $Repo -Area $area
    $isChanged = $tree -ne (Get-TreeId -Repo $Repo -Area $area -Ref $Base)
    $need = if (-not $isChanged) { 'none' } elseif ($IsLastCycle -and $area -ne 'tooling') { 'full' } else { 'affected' }
    $acceptedKinds = if ($need -eq 'full') { @($script:RunResultKinds.full) } else { @($script:RunResultKinds.full, $script:RunResultKinds.affected) }
    $command = switch ($need) {
      'full' { "pwsh .claude/run-area.ps1 -Area $area" }
      'affected' { "pwsh .claude/run-tests.ps1 -Area $area -Changed" }
      default { $null }
    }
    $isSatisfied = $need -eq 'none' -or @($results | Where-Object {
        $_.area -eq $area -and $_.status -eq 'pass' -and $_.tree -eq $tree -and $_.kind -in $acceptedKinds }).Count -gt 0
    [pscustomobject]@{ Area = $area; Tree = $tree; IsChanged = $isChanged; Need = $need; IsSatisfied = $isSatisfied; Command = $command }
  }
}

# The problem lines of the needs that no stored result satisfies (check-handoff.ps1 prints them).
function Get-RunNeedProblems([int] $Cycle, [object[]] $Needs) {
  foreach ($need in @($Needs | Where-Object { -not $_.IsSatisfied })) {
    $runText = if ($need.Need -eq 'full') { 'full run' } else { 'run' }
    "Cycle ${Cycle}: the $($need.Area) area changed, but no passed $runText has the current tree $($need.Tree). Run $($need.Command)."
  }
}

# The passed count of a test command: the "succeeded:" line of the Microsoft Testing Platform summary, or the
# "Tests <n> passed" line of vitest. Nothing for a command without tests.
function Get-PassedCount([string[]] $Lines) {
  $succeeded = @($Lines | Select-String -Pattern '^\s*succeeded:\s*(\d+)' | Select-Object -Last 1)
  if ($succeeded) { return [int]$succeeded[0].Matches[0].Groups[1].Value }
  $vitest = @($Lines | Select-String -Pattern '^\s*Tests\s+(?:\d+ failed \| )?(\d+) passed' | Select-Object -Last 1)
  if ($vitest) { return [int]$vitest[0].Matches[0].Groups[1].Value }
}

function Get-FailedTests([string[]] $Lines) {
  @($Lines | Where-Object { $_ -match '^\s*failed\s+\S' -and $_ -notmatch '^\s*failed:' -or $_ -match '^\s*(FAIL|×)\s' } |
    ForEach-Object { $_.Trim() })
}

# The test modules of the backend commands and the number of integration projects that run at the same time (the
# commands of CLAUDE.md, Build and Test), defined once for run-area.ps1 and run-tests.ps1.
$script:UnitModules = 'backend/tests/**/bin/Debug/net10.0/HealthyFac.*.UnitTests.dll;backend/tests/**/bin/Debug/net10.0/HealthyFac.*.ArchitectureTests.dll'
$script:IntegrationModules = 'backend/tests/**/bin/Debug/net10.0/HealthyFac.*.IntegrationTests.dll;backend/tests/**/bin/Debug/net10.0/HealthyFac.*.ApiTests.dll'
$script:IntegrationParallelModules = 4

# Runs one command of a run script in its folder and writes its output to $Log. It returns an object with Lines (what the
# run script prints, in order: "<label>: passed|failed (exit <n>) -> <count> passed|no test count; log <path>", and for
# a failing command the failed tests), ExitCode, Count (the passed count or $null), and Output (the log lines without ANSI codes).
function Invoke-RunCommand([string] $Repo, [string] $Label, [string] $Folder, [string] $Tool, [string[]] $Arguments,
  [string] $Log) {
  Push-Location (Join-Path $Repo $Folder)
  try {
    & $Tool @Arguments *> $Log
    $exitCode = $LASTEXITCODE
  }
  finally { Pop-Location }
  $output = @(Get-Content -LiteralPath $Log -ErrorAction SilentlyContinue | ForEach-Object { $_ -replace '\x1b\[[0-9;]*m', '' })
  $count = Get-PassedCount $output
  $countText = if ($null -ne $count) { "$count passed" } else { 'no test count' }
  $result = if ($exitCode -eq 0) { 'passed' } else { 'failed' }
  $lines = [Collections.Generic.List[string]]::new()
  $lines.Add("${Label}: $result (exit $exitCode) -> $countText; log $Log")
  if ($exitCode -ne 0) { foreach ($line in @(Get-FailedTests $output)) { $lines.Add($line) } }
  [pscustomobject]@{ Lines = $lines; ExitCode = $exitCode; Count = $count; Output = $output }
}

# The tooling run: the suites that the changed paths select (Get-ToolSuites) run at the same time, once each; the tree
# of the area is read before and after. Mode is "full" (run-area.ps1) or "affected" (run-tests.ps1). It returns an
# object with Lines (the suite lines to print), Failure (the reason of a failed run, else $null), Tree, and LastLine
# (the line of a passing run).
function Invoke-ToolingRun([string] $Repo, [string] $Area, [string[]] $Paths, [ValidateSet('full', 'affected')] [string] $Mode) {
  $treeBefore = Get-TreeId -Repo $Repo -Area $Area
  $suites = @(Get-ToolSuites $Repo $Paths)
  $logPrefix = if ($Mode -eq 'full') { $Area } else { "$Area-affected" }
  $run = Invoke-ToolSuites $Repo $suites $logPrefix
  $failure = $run.Failure
  if (-not $failure -and (Get-TreeId -Repo $Repo -Area $Area) -ne $treeBefore) { $failure = 'the tree changed during the run' }
  $names = if ($suites.Count -gt 0) { @($suites | ForEach-Object { Split-Path $_ -Leaf }) -join ', ' } else { 'none' }
  $kind = $script:RunResultKinds[$Mode]
  [pscustomobject]@{
    Lines = $run.Lines; Failure = $failure; Tree = $treeBefore
    LastLine = "$kind ${Area}: tree $treeBefore; suites $names -> passed"
  }
}

# The run lock of one area (run-<area>.lock in claude-runs of the git directory) for run-area.ps1 and run-tests.ps1.
$script:OwnedLock = $null
$script:LockStream = $null

function Remove-RunLock {
  if ($script:LockStream) {
    $script:LockStream.Dispose()
    $script:LockStream = $null
  }
  if ($script:OwnedLock) {
    Remove-Item -LiteralPath $script:OwnedLock -Force -ErrorAction SilentlyContinue
    $script:OwnedLock = $null
  }
}

# Takes the lock of the area, or ends the run when another run holds it. The lock file is created with an exclusive
# create and stays open (read share only) until the run ends, so a delete of it fails while its run lives. When the
# create fails, the script tries to delete the file: a delete that fails means that a live run holds it, and a delete
# that works removed a stale file, so the next create attempt decides between runs that start together.
function Enter-RunLock([string] $Repo, [string] $Area) {
  $folder = Get-GitStatePath $Repo 'claude-runs'
  New-Item -ItemType Directory -Force $folder | Out-Null
  $path = Join-Path $folder "run-$Area.lock"
  for ($attempt = 0; $attempt -lt 5; $attempt++) {
    $stream = $null
    try {
      $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
      $bytes = [Text.Encoding]::ASCII.GetBytes("$PID")
      $stream.Write($bytes, 0, $bytes.Length)
      $stream.Flush()
      $script:LockStream = $stream
      $script:OwnedLock = $path
      return
    } catch [IO.IOException] {
      if ($stream) { $stream.Dispose() }
      if (-not (Test-Path -LiteralPath $path)) { continue }
      try {
        Remove-Item -LiteralPath $path -Force -ErrorAction Stop
      } catch {
        $text = $null
        try { $text = (Get-Content -LiteralPath $path -ErrorAction Stop | Select-Object -First 1) -as [string] } catch { $text = $null }
        Stop-Lock $Area $(if ([string]::IsNullOrWhiteSpace($text)) { 'unknown' } else { $text.Trim() })
      }
    }
  }
  Stop-Lock $Area 'unknown'
}

function Stop-Lock([string] $Area, [string] $holder) {
  "RUN FAILED ${Area}: another run of $Area is active (pid $holder)"
  exit 1
}
