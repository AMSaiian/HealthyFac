#Requires -Version 7
# run-area.ps1 - the full run of one test area for the executor (.claude/agents/executor.md, Execution).
# Usage: pwsh .claude/run-area.ps1 -Area backend|frontend|tooling [-Repo <path>] [-Base <ref>] [-MainBranch <name>]
#        [-FormatScript <path>] [-NoFormat] [-LockWaitSeconds <int>]
# Defaults: -Repo is the checkout that holds this script file; -Base is the merge base of HEAD and origin/<MainBranch>
# (develop; the local branch when origin has none, Get-DefaultBase); -FormatScript is format-changed.ps1 next to this file;
# -LockWaitSeconds is the seconds of $script:VerificationLockWait. -NoFormat skips the format step.
# Lock: one full run per area at a time. Before step 1 the script creates run-<area>.lock (an exclusive create, so 2
# runs that start together cannot both pass) with its process ID in the claude-runs folder of the git state. The script
# keeps the file open for the whole run (read share only, so no other process can delete or write it), and it closes
# and deletes the file when the run ends (also after RUN FAILED and an exception). A lock file that no run holds open
# is stale: the next run deletes it. When a run holds the file open, the next run prints "RUN FAILED <area>: another
# run of <area> is active (pid <id>)", leaves the lock, and exits 1 at once.
# Area tooling (.claude/, CLAUDE.md, scripts/): no verification stage. It runs each Pester test file whose "# Covers:"
# line names a path that changed since the base, once (Get-ToolSuites in run-helpers.ps1; the files run at the same time,
# each with its own log). Last line: "Full run tooling: tree <id>; suites <names> -> passed" (or "suites none" when no
# "# Covers:" line matches), or "RUN FAILED tooling: <suite> - <first FAIL line>". The lock applies to it.
# Steps of backend and frontend, in order; the first failure ends the run:
# 1. The verification stage (Invoke-AreaVerification in hooks/area-verification.ps1) with the changed paths of the area
#    since the base (tracked and untracked) and -Always: the format script (notes print as "Formatter: <note>"), then the
#    build (backend) or the lint of the web projects (frontend), and the diagnostics of the changed files. It stores a
#    Verification result (result-<area>-verify.json). Three failure lines end the run: "RUN FAILED <area>: verification
#    failed (<n> problems)" (the problems print first, errors first), "RUN FAILED frontend: <project>/node_modules is
#    missing (npm ci)", and "RUN FAILED <area>: the verification lock was held for <n> seconds".
# 2. The test commands (CLAUDE.md, Build and Test). Backend: the unit and architecture command, then the integration and
#    API command (only when the unit command passes). Frontend: ng build and ng test in frontend/, and npm test in
#    keycloak-theme/ when a keycloak-theme/ path changed. Each command writes its output to a log file in the git
#    directory (claude-runs/) and prints one line with its result and the log path, then the names of its failing tests.
# 3. The area tree again: a change during the run fails it. The tree of the run is the tree of the stage.
# Last line: "Full run <area>: tree <id>; verification, <commands> -> <passed counts> passed, 0 failed" (exit code 0), or
# "RUN FAILED <area>: <reason>" (exit code 1). The script stores its result, pass or fail (Write-RunResult,
# result-<area>-full.json in the git directory), and check-handoff.ps1 reads it; the line goes into no plan.md. It
# runs longer than 180 seconds, so the executor runs it in the foreground with timeout 600000 (never in the background;
# a hook denies that). When the harness moves the run to the background, the executor waits with one foreground loop on
# the output file until the last line shows.
param(
  [Parameter(Mandatory = $true)][ValidateSet('backend', 'frontend', 'tooling')][string]$Area,
  [string]$Repo = (git -C $PSScriptRoot rev-parse --show-toplevel),
  [string]$Base,
  [string]$MainBranch = 'develop',
  [string]$FormatScript = (Join-Path $PSScriptRoot 'format-changed.ps1'),
  [switch]$NoFormat,
  [int]$LockWaitSeconds
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'hooks/area-verification.ps1')

# Stores the result of the run (Write-RunResult), with the tree of the area now when it can be read.
function Save-Result([string] $status, [string] $line) {
  $tree = try { Get-TreeId -Repo $Repo -Area $Area } catch { '' }
  Write-RunResult $Repo 'full' $Area $tree $status $line
}

function Stop-Run([string] $reason) {
  Remove-RunLock
  $line = "RUN FAILED ${Area}: $reason"
  $line
  Save-Result 'fail' $line
  exit 1
}

# Ends a passing run: it releases the lock, stores the pass result with the tree of the Full run line, and prints the line.
function Complete-Run([string] $tree, [string] $line) {
  Remove-RunLock
  Write-RunResult $Repo 'full' $Area $tree 'pass' $line
  $line
}

# The steps of the header. Each failure prints its RUN FAILED line and exits; a throw (a tree ID, the format script,
# a missing tool) reaches the catch below, so the last line is always a Full run or a RUN FAILED line.
function Invoke-AreaRun {
  Enter-RunLock $Repo $Area
  if (-not $Base) {
    $Base = Get-DefaultBase $Repo $MainBranch
    if (-not $Base) { Stop-Run "no merge base of HEAD and $MainBranch. Pass -Base <ref>." }
  }

  $changed = @(Get-AreaChangedPaths $Repo $Base $Area)

  if ($Area -eq 'tooling') {
    $run = Invoke-ToolingRun -Repo $Repo -Area $Area -Paths $changed -Mode full
    $run.Lines
    if ($run.Failure) { Stop-Run $run.Failure }
    Complete-Run $run.Tree $run.LastLine
    return
  }

  $verification = Invoke-RunVerification -Repo $Repo -Area $Area -Files $changed -NoFormat:$NoFormat -FormatScript $FormatScript `
    -LockWaitSeconds $LockWaitSeconds
  $verification.Lines
  if ($verification.Failure) { Stop-Run $verification.Failure }
  $treeBefore = $verification.Tree

  $commands = [Collections.Generic.List[object]]::new()
  if ($Area -eq 'backend') {
    $commands.Add(@{ Label = 'unit+architecture command'; Folder = '.'; Tool = 'dotnet'; Arguments = @('test', '--test-modules', $script:UnitModules) })
    $commands.Add(@{ Label = 'integration+API command'; Folder = '.'; Tool = 'dotnet'
        Arguments = @('test', '--test-modules', $script:IntegrationModules, '--max-parallel-test-modules', "$script:IntegrationParallelModules") })
  } else {
    $commands.Add(@{ Label = 'ng build'; Folder = 'frontend'; Tool = 'npx'; Arguments = @('ng', 'build') })
    $commands.Add(@{ Label = 'ng test'; Folder = 'frontend'; Tool = 'npx'; Arguments = @('ng', 'test', '--watch=false') })
    if (@($changed | Where-Object { $_ -like 'keycloak-theme/*' }).Count -gt 0) {
      $commands.Add(@{ Label = 'keycloak-theme test'; Folder = 'keycloak-theme'; Tool = 'npm'; Arguments = @('test') })
    }
  }

  $logFolder = Get-GitStatePath $Repo 'claude-runs'
  New-Item -ItemType Directory -Force $logFolder | Out-Null
  $stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
  $passed = [Collections.Generic.List[int]]::new()
  $number = 0
  foreach ($command in $commands) {
    $number++
    $log = Join-Path $logFolder "$Area-$stamp-$number.log"
    $run = Invoke-RunCommand -Repo $Repo -Label $command.Label -Folder $command.Folder -Tool $command.Tool `
      -Arguments @($command.Arguments) -Log $log
    $run.Lines
    if ($run.ExitCode -ne 0) { Stop-Run "$($command.Label) failed" }
    $count = $run.Count
    if ($null -ne $count) { $passed.Add($count) }
  }

  $treeAfter = Get-TreeId -Repo $Repo -Area $Area
  if ($treeAfter -ne $treeBefore) { Stop-Run 'the tree changed during the run' }

  Complete-Run $treeBefore "$($script:RunResultKinds.full) ${Area}: tree $treeBefore; $((@('verification') + @($commands | ForEach-Object { $_.Label })) -join ', ') -> $($passed -join ' and ') passed, 0 failed"
}
try { Invoke-AreaRun }
catch {
  Remove-RunLock
  $line = "RUN FAILED ${Area}: $($_.Exception.Message)"
  $line
  Save-Result 'fail' $line
  exit 1
}
exit 0
