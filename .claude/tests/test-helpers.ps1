# Shared helpers of the Pester test files. A test file dot-sources this file in its first BeforeAll.
# The functions that build a work folder use $TestDrive, so a test file changes no file of the repo.

$script:HooksDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../hooks'))
$script:Marker = '// CLEANED'
$script:FakeToolsState = $null

# Runs a script in a child pwsh and returns its Output (lines of stdout and stderr) and its Exit code.
function Invoke-TestScript([string] $Script, [string[]] $Arguments = @(), [string] $WorkingDirectory = $PWD.Path) {
  Push-Location -LiteralPath $WorkingDirectory
  try {
    $output = & pwsh -NoProfile -File $Script @Arguments 2>&1
    $exitCode = $LASTEXITCODE
  } finally {
    Pop-Location
  }
  [pscustomobject]@{ Output = @($output | ForEach-Object { "$_" }); Exit = $exitCode }
}

# Writes the fake jb, npx, npm, and dotnet commands into <folder>/bin and puts that folder first on PATH.
# The fake jb appends the marker to each --include file under the solution folder. The environment steers the cases:
# FAKE_JB_TOUCH rewrites a live file, FAKE_JB_DELETE deletes one, FAKE_JB_LOG records the start and the end of the run
# (with FAKE_JB_TAG), FAKE_JB_HOLD names a file that the run waits for, FAKE_JB_SOLUTION_LOG records the solution path.
# -DotnetMode Hooks (default): dotnet.cmd passes each call except `build` to the real dotnet, and uses the fake only when
# FAKE_DOTNET_BUILD is set (FAKE_DOTNET_TEXT and FAKE_DOTNET_TOUCH steer the fake build). -DotnetMode Flow: dotnet.cmd sets
# HF_FAKE_DOTNET_MODE=Flow for the fake, which answers every call like the Microsoft Testing Platform summary. The fake npx,
# npm, and dotnet log each call to FAKE_LOG in both modes (the flow tests read the log; the other switches are in the fake
# scripts: FAKE_ARGS_LOG, FAKE_UNIT_FAIL, FAKE_TOUCH, FAKE_BUILD_FAIL, FAKE_BUILD_WARN, FAKE_PROBE_LOCK, FAKE_NPM_FAIL,
# FAKE_LINT_OUTPUT).
# Remove-FakeTools restores PATH and HF_REAL_DOTNET.
function Install-FakeTools([string] $Folder, [ValidateSet('Hooks', 'Flow')] [string] $DotnetMode = 'Hooks') {
  if ($null -ne $script:FakeToolsState) { throw 'Install-FakeTools ran twice without Remove-FakeTools.' }
  $fakeBin = Join-Path $Folder 'bin'
  New-Item -ItemType Directory -Force $fakeBin | Out-Null
  @'
param()
$include = ($args | Where-Object { $_ -like '--include=*' }) -replace '^--include=', ''
$solution = $args[-1]
$base = Split-Path $solution
if ($env:FAKE_JB_SOLUTION_LOG) { Add-Content $env:FAKE_JB_SOLUTION_LOG $solution }
if ($env:FAKE_JB_LOG) { Add-Content $env:FAKE_JB_LOG "start $([DateTime]::UtcNow.Ticks) $env:FAKE_JB_TAG" }
if ($env:FAKE_JB_HOLD) {
  $deadline = [DateTime]::UtcNow.AddSeconds(180)
  while (-not (Test-Path -LiteralPath $env:FAKE_JB_HOLD) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 100 }
}
if ($env:FAKE_JB_TOUCH) { Set-Content -LiteralPath $env:FAKE_JB_TOUCH -Value '// OTHER WRITER' }
if ($env:FAKE_JB_DELETE) { Remove-Item -LiteralPath $env:FAKE_JB_DELETE -Force }
foreach ($file in $include -split ';') {
  $path = Join-Path $base $file
  if (Test-Path -LiteralPath $path) { Add-Content -LiteralPath $path -Value '// CLEANED' }
}
if ($env:FAKE_JB_LOG) { Add-Content $env:FAKE_JB_LOG "end $([DateTime]::UtcNow.Ticks) $env:FAKE_JB_TAG" }
'@ | Set-Content (Join-Path $fakeBin 'fake-jb.ps1')
  '@pwsh -NoProfile -File "%~dp0fake-jb.ps1" %*' | Set-Content (Join-Path $fakeBin 'jb.cmd') -Encoding ascii
  # The fakes of the flow tests log "<tool> <arguments> @ <folder name>" to FAKE_LOG. The fake npx prettier appends
  # "// PRETTIER" to each file it gets. The fake dotnet answers like the Microsoft Testing Platform summary;
  # FAKE_UNIT_FAIL makes the unit command fail, FAKE_TOUCH names a file that the integration command changes,
  # FAKE_BUILD_FAIL and FAKE_BUILD_WARN name a repo whose build writes a SARIF error or warning, FAKE_PROBE_LOCK names a lock
  # file that the build tries to delete, FAKE_NPM_FAIL names an npm command line that fails, and FAKE_ARGS_LOG records
  # each dotnet argument line and HF_TEST_TAGS.
  @'
param()
$tool = 'npx'
if ($env:FAKE_LOG) { Add-Content $env:FAKE_LOG "$tool $($args -join ' ') @ $(Split-Path -Leaf (Get-Location))" }
if ($env:FAKE_ARGS_LOG -and $env:HF_TEST_TAGS) { Add-Content $env:FAKE_ARGS_LOG "tags $env:HF_TEST_TAGS" }
if ($args[0] -eq 'prettier') { foreach ($file in @($args | Where-Object { $_ -notlike '-*' -and $_ -ne 'prettier' })) { if (Test-Path -LiteralPath $file) { Add-Content -LiteralPath $file '// PRETTIER' } }; exit 0 }
if ($args[1] -eq 'test') { Write-Output '      Tests  3 passed (3)' }
exit 0
'@ | Set-Content (Join-Path $fakeBin 'fake-npx.ps1')
  @'
param()
$tool = 'npm'
if ($env:FAKE_LOG) { Add-Content $env:FAKE_LOG "$tool $($args -join ' ') @ $(Split-Path -Leaf (Get-Location))" }
if ($env:FAKE_LINT_OUTPUT) { Write-Output $env:FAKE_LINT_OUTPUT; exit 1 }
if ($env:FAKE_NPM_FAIL -and ($args -join ' ') -eq $env:FAKE_NPM_FAIL) { Write-Output 'lint error'; exit 1 }
if ($args[0] -eq 'test') { Write-Output ' Tests  2 passed (2)' }
exit 0
'@ | Set-Content (Join-Path $fakeBin 'fake-npm.ps1')
  '@pwsh -NoProfile -File "%~dp0fake-npx.ps1" %*' | Set-Content (Join-Path $fakeBin 'npx.cmd') -Encoding ascii
  '@pwsh -NoProfile -File "%~dp0fake-npm.ps1" %*' | Set-Content (Join-Path $fakeBin 'npm.cmd') -Encoding ascii
  @'
param()
$isFlow = $env:HF_FAKE_DOTNET_MODE -eq 'Flow'
$line = $args -join ' '
if ($env:FAKE_ARGS_LOG) { Add-Content $env:FAKE_ARGS_LOG "dotnet $line" }
$kind = if ($args[0] -eq 'build') { 'build' } elseif ($line -match 'UnitTests') { 'unit' } else { 'integration' }
if ($env:FAKE_LOG) { Add-Content $env:FAKE_LOG "dotnet $kind" }
if ($kind -eq 'build' -and $env:FAKE_BUILD_FAIL) { $folder = Join-Path $env:FAKE_BUILD_FAIL 'backend/App/obj/Debug'; New-Item -ItemType Directory -Force $folder | Out-Null; $uri = 'file:///' + $env:FAKE_BUILD_FAIL.Replace('\', '/') + '/backend/App/A.cs'; @{ version = '2.1.0'; runs = @(@{ results = @(@{ ruleId = 'CS0103'; level = 'error'; message = @{ text = 'The name x does not exist' }; locations = @(@{ physicalLocation = @{ artifactLocation = @{ uri = $uri }; region = @{ startLine = 7; startColumn = 9 } } }) }) }) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $folder 'App.sarif'); exit 1 }
if ($kind -eq 'build' -and $env:FAKE_BUILD_WARN) { $folder = Join-Path $env:FAKE_BUILD_WARN 'backend/App/obj/Debug'; New-Item -ItemType Directory -Force $folder | Out-Null; $uri = 'file:///' + $env:FAKE_BUILD_WARN.Replace('\', '/') + '/backend/App/A.cs'; @{ version = '2.1.0'; runs = @(@{ results = @(@{ ruleId = 'CS0219'; level = 'warning'; message = @{ text = 'The variable is assigned but never used' }; locations = @(@{ physicalLocation = @{ artifactLocation = @{ uri = $uri }; region = @{ startLine = 3; startColumn = 5 } } }) }) }) } | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $folder 'App.sarif') }
if ($kind -eq 'unit' -and $env:FAKE_UNIT_FAIL) { 'failed SampleTests.Unit_Fails (1ms)', '  total: 5', '  failed: 1', '  succeeded: 4'; exit 2 }
if ($kind -eq 'build' -and $env:FAKE_PROBE_LOCK) { try { Remove-Item -LiteralPath $env:FAKE_PROBE_LOCK -Force -ErrorAction Stop; Add-Content $env:FAKE_LOG 'lock delete worked' } catch { Add-Content $env:FAKE_LOG 'lock delete blocked' } }
if ($kind -eq 'build') {
  if ($env:FAKE_DOTNET_TEXT) { Write-Output ($env:FAKE_DOTNET_TEXT -split '\|') }
  foreach ($touched in @($env:FAKE_DOTNET_TOUCH -split '\|' | Where-Object { $_ })) { (Get-Item -LiteralPath $touched).LastWriteTimeUtc = [DateTime]::UtcNow }
  exit ($env:FAKE_DOTNET_BUILD -eq 'fail' ? 1 : 0)
}
if (-not $isFlow) { & $env:HF_REAL_DOTNET @args; exit $LASTEXITCODE }
if ($kind -eq 'unit') { '  total: 5', '  failed: 0', '  succeeded: 5' }
if ($kind -eq 'integration') { if ($env:FAKE_TOUCH) { Add-Content $env:FAKE_TOUCH '// touched during the run' }; '  total: 7', '  failed: 0', '  succeeded: 7' }
exit 0
'@ | Set-Content (Join-Path $fakeBin 'fake-dotnet.ps1')
  if ($DotnetMode -eq 'Flow') {
    @'
@set HF_FAKE_DOTNET_MODE=Flow
@pwsh -NoProfile -File "%~dp0fake-dotnet.ps1" %*
@exit /b %errorlevel%
'@ | Set-Content (Join-Path $fakeBin 'dotnet.cmd') -Encoding ascii
  } else {
    @'
@if "%FAKE_DOTNET_BUILD%"=="" goto real
@pwsh -NoProfile -File "%~dp0fake-dotnet.ps1" %*
@exit /b %errorlevel%
:real
@"%HF_REAL_DOTNET%" %*
'@ | Set-Content (Join-Path $fakeBin 'dotnet.cmd') -Encoding ascii
  }
  $script:FakeToolsState = @{ Path = $env:PATH; RealDotnet = $env:HF_REAL_DOTNET }
  $env:HF_REAL_DOTNET = (Get-Command dotnet -CommandType Application | Select-Object -First 1).Source
  $env:PATH = "$fakeBin$([IO.Path]::PathSeparator)$env:PATH"
}

function Remove-FakeTools {
  $env:PATH = $script:FakeToolsState.Path
  if ($null -eq $script:FakeToolsState.RealDotnet) { Remove-Item Env:HF_REAL_DOTNET -ErrorAction SilentlyContinue } else { $env:HF_REAL_DOTNET = $script:FakeToolsState.RealDotnet }
  $script:FakeToolsState = $null
}

function New-TestRepo([string] $Name) {
  $repo = Join-Path $TestDrive $Name
  $backend = Join-Path $repo 'backend'
  New-Item -ItemType Directory -Force (Join-Path $backend 'App') | Out-Null
  '<Solution><Project Path="App/App.csproj" /></Solution>' | Set-Content (Join-Path $backend 'HealthyFac.slnx')
  '<wpf:ResourceDictionary xmlns:wpf="x" />' | Set-Content (Join-Path $backend 'HealthyFac.sln.DotSettings')
  '<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup></Project>' |
    Set-Content (Join-Path $backend 'App/App.csproj')
  foreach ($file in 'A', 'B') { "namespace Test; public class $file { }" | Set-Content (Join-Path $backend "App/$file.cs") }
  "artifacts/`nbin/`nobj/`n.claude/" | Set-Content (Join-Path $repo '.gitignore')
  git -C $repo init -q 2>&1 | Out-Null
  git -C $repo config user.email t@t 2>&1 | Out-Null
  git -C $repo config user.name t 2>&1 | Out-Null
  git -C $repo config core.autocrlf false 2>&1 | Out-Null
  git -C $repo add -A 2>&1 | Out-Null
  git -C $repo commit -q -m base 2>&1 | Out-Null
  foreach ($file in 'A', 'B') { Add-Content (Join-Path $backend "App/$file.cs") '// edited' }
  $repo
}

function New-FrontendRepo([string] $Name) {
  $repo = New-TestRepo $Name
  Add-Content (Join-Path $repo '.gitignore') 'node_modules/'
  New-Item -ItemType Directory -Force (Join-Path $repo 'frontend/src'), (Join-Path $repo 'frontend/node_modules') | Out-Null
  foreach ($file in 'a', 'b') { "export const $file = 1;" | Set-Content (Join-Path $repo "frontend/src/$file.ts") }
  git -C $repo add -A 2>&1 | Out-Null
  git -C $repo commit -q -m frontend 2>&1 | Out-Null
  foreach ($file in 'a', 'b') { Add-Content (Join-Path $repo "frontend/src/$file.ts") '// edited' }
  $repo
}

# Runs a hook script as Claude Code does: from the .claude/hooks folder of the checkout. It copies the scripts of
# $Hooks (the real ones, or a modified copy) into the checkout first; the test repositories ignore .claude/, so the
# copy changes no git status. $Cwd is the session folder of the hook input (default: the checkout).
function Invoke-Hook(
  [string] $Repo, [string] $Session = 'test', [string] $Hooks = $script:HooksDir, [string] $Script = 'verify-changed.ps1',
  [string] $Cwd = $Repo, [hashtable] $Fields = @{}) {
  $installed = Join-Path $Repo '.claude/hooks'
  New-Item -ItemType Directory -Force $installed | Out-Null
  Copy-Item (Join-Path $Hooks '*.ps1') $installed -Force
  $claudeScripts = if (Test-Path (Join-Path $Hooks 'claude')) { Join-Path $Hooks 'claude' } else { Join-Path $script:HooksDir '..' }
  Copy-Item (Join-Path $claudeScripts '*.ps1') (Join-Path $Repo '.claude') -Force
  $hookFields = @{ session_id = $Session; cwd = $Cwd }
  foreach ($key in $Fields.Keys) { $hookFields[$key] = $Fields[$key] }
  $inputJson = $hookFields | ConvertTo-Json -Compress -Depth 5
  $output = $inputJson | & pwsh -NoProfile -File (Join-Path $installed $Script) 2>&1
  $stderr = @($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
  [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n"); Stderr = ($stderr -join "`n") }
}

function Invoke-ShellHook([string] $Repo, [string] $Script, [string] $Command, [string] $Tool = 'Bash') {
  Invoke-Hook $Repo 's1' $script:HooksDir $Script -Fields @{
    hook_event_name = 'PreToolUse'; tool_name = $Tool; tool_input = @{ command = $Command } }
}

function Invoke-Cleanup([string] $Script, [string] $Repo, [string[]] $Files) {
  $list = ($Files | ForEach-Object { "'$_'" }) -join ','
  & pwsh -NoProfile -Command "& '$Script' -Files $list -Repo '$Repo'" 2>&1 | Out-Null
}

function Test-Cleaned([string] $Repo, [string] $File) {
  [bool]((Get-Content (Join-Path $Repo "backend/App/$File.cs") -Raw) -match [regex]::Escape($script:Marker))
}

function Test-Prettiered([string] $Repo, [string] $File) {
  [bool]((Get-Content (Join-Path $Repo "frontend/src/$File.ts") -Raw) -match '// PRETTIER')
}

# A copy of the hook scripts (and of the scripts of .claude/ in its claude/ folder) with one line replaced, so a check can show
# what the line prevents. $Script is a script of the hooks folder or of .claude/.
function New-ModifiedHooks([string] $Name, [string] $Script, [string] $Line, [string] $Replacement) {
  $dir = Join-Path $TestDrive $Name
  New-Item -ItemType Directory -Force $dir, (Join-Path $dir 'claude') | Out-Null
  Copy-Item (Join-Path $script:HooksDir '*.ps1') $dir
  Copy-Item (Join-Path $script:HooksDir '../*.ps1') (Join-Path $dir 'claude')
  $path = if (Test-Path (Join-Path $dir $Script)) { Join-Path $dir $Script } else { Join-Path $dir "claude/$Script" }
  $text = Get-Content $path -Raw
  if (-not $text.Contains($Line)) { throw "The line to switch off is missing in ${Script}: update the proof in this test." }
  $text.Replace($Line, $Replacement) | Set-Content $path
  $dir
}

function Wait-Until([scriptblock] $Condition, [string] $What) {
  $deadline = [DateTime]::UtcNow.AddSeconds(180)
  while (-not (& $Condition)) {
    if ([DateTime]::UtcNow -gt $deadline) { throw "Timeout while waiting for: $What" }
    Start-Sleep -Milliseconds 100
  }
}

# Runs two cleanups in a row (the first holds the lock inside the fake jb) and returns Runs (the started jb runs) and
# IsOverlapping (the second jb started before the first one ended). The cases compare logged events, never durations.
function Measure-TwoCleanups(
  [string] $RepoOne, [string] $RepoTwo, [string] $FileTwo, [string] $Script = (Join-Path $script:HooksDir 'cleanup-changed.ps1'),
  [switch] $WaitForSecondStart) {
  $id = [Guid]::NewGuid().ToString('N')
  $log = Join-Path $TestDrive "lock-$id.log"
  $release = Join-Path $TestDrive "lock-$id.release"
  $waiting = Join-Path $TestDrive "lock-$id.waiting"
  New-Item -ItemType File $log | Out-Null
  $env:FAKE_JB_LOG = $log
  $env:FAKE_JB_HOLD = $release
  $readLog = { @(Get-Content $log -ErrorAction SilentlyContinue) }
  try {
    $env:FAKE_JB_TAG = 'one'
    $first = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList @(
      '-NoProfile', '-File', $Script, '-Files', 'backend/App/A.cs', '-Repo', $RepoOne)
    Wait-Until { (& $readLog) -match '^start \d+ one$' } 'the first cleanup holds the lock'

    $env:FAKE_JB_TAG = 'two'
    $second = Start-Process pwsh -PassThru -WindowStyle Hidden -RedirectStandardOutput $waiting -ArgumentList @(
      '-NoProfile', '-File', $Script, '-Files', $FileTwo, '-Repo', $RepoTwo, '-Verbose')
    Wait-Until { (Get-Content $waiting -ErrorAction SilentlyContinue) -match 'Waiting for the checkout lock' } `
      'the second cleanup reports that it waits'
    if ($WaitForSecondStart) {
      Wait-Until { (& $readLog) -match '^start \d+ two$' } 'the second cleanup starts its jb'
    }
    Set-Content $release 'go'
    $first.WaitForExit()
    $second.WaitForExit()
  }
  finally {
    Remove-Item Env:FAKE_JB_LOG, Env:FAKE_JB_HOLD, Env:FAKE_JB_TAG -ErrorAction SilentlyContinue
  }
  $events = @(& $readLog | ForEach-Object {
      $parts = $_ -split ' '
      [pscustomobject]@{ Kind = $parts[0]; Ticks = [long]$parts[1]; Tag = $parts[2] }
    })
  $secondStart = $events | Where-Object { $_.Kind -eq 'start' -and $_.Tag -eq 'two' }
  $firstEnd = $events | Where-Object { $_.Kind -eq 'end' -and $_.Tag -eq 'one' }
  [pscustomobject]@{
    Runs = @($events | Where-Object Kind -eq 'start').Count
    IsOverlapping = [bool]($secondStart -and $firstEnd -and $secondStart.Ticks -lt $firstEnd.Ticks)
  }
}

function Get-MarkCount([string] $Path, [string] $Mark) {
  ([regex]::Matches((Get-Content $Path -Raw), [regex]::Escape($Mark))).Count
}

# Runs a flow script of <ScriptsDir> in a child pwsh. Output holds the lines of the script without its base notes
# ("Note: origin/<branch> not found; ..."), which the default base helper writes to the host; Notes holds those lines.
function Invoke-Script([string] $ScriptsDir, [string] $Name, [string[]] $Arguments) {
  $result = Invoke-TestScript (Join-Path $ScriptsDir $Name) $Arguments
  [pscustomobject]@{
    Output = @($result.Output | Where-Object { $_ -notlike 'Note: origin/*' }); Exit = $result.Exit
    Notes = @($result.Output | Where-Object { $_ -like 'Note: origin/*' }) }
}

function New-Repo([string] $Name) {
  $dir = Join-Path $TestDrive $Name
  New-Item -ItemType Directory -Force $dir | Out-Null
  git -C $dir init -q -b main
  git -C $dir config user.email 'test@example.com'
  git -C $dir config user.name 'Test'
  git -C $dir config core.autocrlf false
  $dir
}

function Save-Commit([string] $Dir, [string] $Message) {
  git -C $Dir add -A
  git -C $Dir commit -q -m $Message
}

# The tree ID that tree-id.ps1 of <ScriptsDir> prints for the repo (the flow tests call the script, not the hook function).
function Get-ScriptTreeId([string] $ScriptsDir, [string] $Repo) {
  $result = Invoke-Script $ScriptsDir 'tree-id.ps1' @('-Repo', $Repo)
  ($result.Output -join '').Trim()
}

function Get-AreaTreeId([string] $ScriptsDir, [string] $Repo, [string] $Area) {
  $result = Invoke-Script $ScriptsDir 'tree-id.ps1' @('-Repo', $Repo, '-Area', $Area)
  ($result.Output -join '').Trim()
}

function Get-RepoState([string] $Repo) {
  $index = (git -C $Repo rev-parse --path-format=absolute --git-path index)
  @{
    Cached = (git -C $Repo diff --cached --name-status) -join '|'
    Status = (git -C $Repo status --porcelain) -join '|'
    Head = git -C $Repo rev-parse HEAD
    IndexHash = (Get-FileHash -LiteralPath $index).Hash
    Refs = (git -C $Repo for-each-ref) -join '|'
  }
}

# A repository for the tool tests (-Samples: a map of test file name -> @{ Covers; Test; Check } for .claude/tests/; each file
# logs its name and its process ID to FAKE_LOG, instead of the default samples): sample Pester files with `# Covers:` lines (run-area, commit-cycle, rules, verify-changed-skips,
# agent-chrome). Each sample logs "suite <file name>" to FAKE_LOG and fails when FAKE_SUITE_FAIL names it.
function New-ToolingRepo([string] $Name, [string[]] $Changed, [hashtable] $Samples) {
  $dir = New-Repo $Name
  foreach ($folder in '.claude/rules', '.claude/agents', '.claude/commands', '.claude/hooks/tests', '.claude/tests', 'scripts/tests', 'src') {
    New-Item -ItemType Directory -Force (Join-Path $dir $folder) | Out-Null
  }
  $defaults = if ($Samples) { @{} } else { [ordered]@{
    '.claude/tests/run-area.tests.ps1' = '.claude/run-area.ps1, .claude/hooks/checkout-helpers.ps1'
    '.claude/tests/commit-cycle.tests.ps1' = '.claude/commit-cycle.ps1, .claude/hooks/checkout-helpers.ps1'
    '.claude/tests/rules.tests.ps1' = '.claude/**/*.md, CLAUDE.md'
    '.claude/hooks/tests/verify-changed-skips.tests.ps1' = '.claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1'
    'scripts/tests/agent-chrome.tests.ps1' = 'scripts/agent-chrome.ps1'
  } }
  if (-not $Samples) { $Samples = @{} }
  foreach ($file in $Samples.Keys) {
    $body = "# Covers: $($Samples[$file].Covers)`nDescribe 'sample' { It '$($Samples[$file].Test)' { for (`$try = 0; `$try -lt 40; `$try++) { try { [IO.File]::AppendAllText(`$env:FAKE_LOG, `"$file `$PID`" + [Environment]::NewLine); break } catch { Start-Sleep -Milliseconds 50 } }; $($Samples[$file].Check) } }"
    Set-Content (Join-Path $dir ".claude/tests/$file") $body
  }
  foreach ($path in $defaults.Keys) {
    $leaf = Split-Path $path -Leaf
    Set-Content (Join-Path $dir $path) @("# Covers: $($defaults[$path])",
      "Describe 'sample' { It 'a sample check' { for (`$try = 0; `$try -lt 40; `$try++) { try { [IO.File]::AppendAllText(`$env:FAKE_LOG, 'suite $leaf' + [Environment]::NewLine); break } catch { Start-Sleep -Milliseconds 50 } }; if (`$env:FAKE_SUITE_FAIL -eq '$leaf') { throw 'failed' } } }")
  }
  foreach ($file in $Changed + @('src/a.cs') | Where-Object { -not (Test-Path (Join-Path $dir $_)) }) { Set-Content (Join-Path $dir $file) 'x' }
  Save-Commit $dir 'base'
  git -C $dir tag base
  foreach ($file in $Changed) { Add-Content (Join-Path $dir $file) '# edit' }
  $dir
}

# The stored result of a run script (run-area.ps1: mode full, run-tests.ps1: mode affected) in the git directory of the repo.
function Read-StoredResult([string] $Repo, [string] $Area, [string] $Mode) {
  $path = Join-Path $Repo ".git/claude-runs/result-$Area-$Mode.json"
  if (Test-Path $path) { Get-Content $path -Raw | ConvertFrom-Json }
}

# Stores a run result like the run scripts do, in the git directory of the repo. Mode is full (run-area.ps1), affected or
# filtered (run-tests.ps1), or verify (the verification stage); the kind text comes from $script:RunResultKinds
# (run-helpers.ps1), which the test file of a caller loads itself.
function Write-CaseResult([string] $RepoDir, [string] $Mode, [string] $Area, [string] $Tree, [string] $Status = 'pass') {
  $folder = Join-Path $RepoDir '.git/claude-runs'
  New-Item -ItemType Directory -Force $folder | Out-Null
  [ordered]@{ kind = $script:RunResultKinds[$Mode]; area = $Area; tree = $Tree; status = $Status
    line = "$Area run"; finished = '2026-11-26T09:00:00Z' } | ConvertTo-Json | Set-Content (Join-Path $folder "result-$Area-$Mode.json")
}

# A repo with a plan folder for check-handoff.ps1: a plan with "#### Deviations" in the cycle, and the stored results of the
# runs (the RunMode change picks full or affected). It returns Folder and Repo.
function New-HandoffCase([string] $ScriptsDir, [string] $Name, [hashtable] $Change = @{}) {
  $repoDir = New-Repo "$Name-repo"
  New-Item -ItemType Directory -Force (Join-Path $repoDir 'src') | Out-Null
  Set-Content (Join-Path $repoDir 'src/a.cs') 'class A {}'
  Save-Commit $repoDir 'base'
  git -C $repoDir tag base
  Add-Content (Join-Path $repoDir 'src/a.cs') '// edit'
  Set-Content (Join-Path $repoDir 'src/b.cs') 'class B {}'
  if ($Change['FrontendFile']) {
    New-Item -ItemType Directory -Force (Join-Path $repoDir 'frontend') | Out-Null
    Set-Content (Join-Path $repoDir 'frontend/app.ts') 'export const a = 1;'
  }
  if ($Change['ExtraFile']) { Set-Content (Join-Path $repoDir $Change['ExtraFile']) 'class X {}' }
  if ($Change['ScriptChange']) {
    New-Item -ItemType Directory -Force (Join-Path $repoDir '.claude/tests') | Out-Null
    Set-Content (Join-Path $repoDir '.claude/tree-id.ps1') '# changed'
    Set-Content (Join-Path $repoDir '.claude/tests/flow-scripts.tests.ps1') @('Write-Host "  FAIL the sample check"', 'exit 1')
  }
  $backendTree = Get-AreaTreeId $ScriptsDir $repoDir 'backend'
  $frontendTree = Get-AreaTreeId $ScriptsDir $repoDir 'frontend'
  if ($Change['StaleTree']) { Add-Content (Join-Path $repoDir 'src/b.cs') '// late fix' }
  if ($Change['LateClaudeFile']) {
    New-Item -ItemType Directory -Force (Join-Path $repoDir '.claude/commands') | Out-Null
    Set-Content (Join-Path $repoDir '.claude/commands/late.md') '# a late command change'
  }
  $toolingTree = Get-AreaTreeId $ScriptsDir $repoDir 'tooling'

  $folder = Join-Path $TestDrive "$Name-folder"
  New-Item -ItemType Directory -Force $folder | Out-Null
  $step2Mark = if ($Change['Step2Open']) { ' ' } else { 'x' }
  $lines = @('Cycle: 1', '', '# Plan', '')
  if ($Change['EarlierFrontendRun'] -or $Change['EarlierFilesLine'] -or $Change['EarlierDeviationFile']) {
    $lines += '### Cycle 0', ''
    if ($Change['EarlierFilesLine']) { $lines += '- [x] Step 0: Add the extra file.', "    *   Files: ``$($Change['EarlierFilesLine'])``" }
    if ($Change['EarlierFrontendRun']) { Write-CaseResult $repoDir 'full' 'frontend' $frontendTree }
    if ($Change['EarlierDeviationFile']) { $lines += '', '#### Deviations', "*   Step 0: Added $($Change['EarlierDeviationFile']) because the helper was missing." }
    $lines += ''
  }
  $lines += '### Cycle 1', '', 'Spec: **Feature A**, AC1.', ''
  $stepFiles = '`src/a.cs`, `src/b.cs`, `frontend/app.ts`, `.claude/tree-id.ps1`, `.claude/tests/flow-scripts.tests.ps1`'
  if ($Change['StepFile']) { $stepFiles += ", ``$($Change['StepFile'])``" }
  $lines += '- [x] Step 1: Change the code with a TDD red step.', "    *   Files: $stepFiles"
  if (-not $Change['NoRedLine']) { $lines += '    *   Red: the new test fails first with `Expected 1, found 0`.' }
  $step2Text = if ($Change['Step2Tdd']) { 'Document it with a TDD red step.' } elseif ($Change['Step2ProofRequired']) { 'Test it. Proof required.' } else { 'Document it.' }
  $step2Line = if ($Change['Step2Line']) { $Change['Step2Line'] } else { "- [$step2Mark] Step 2: $step2Text" }
  $lines += $step2Line, '    *   Files: `src/a.cs`'
  if ($Change['Step2Red']) { $lines += '    *   Red: the doc test fails first with `Expected 2, found 0`.' }
  if ($Change['Step2Proof']) { $lines += '    *   Proof: the doc test fails without the guard; restored, checked with git diff' }
  if ($Change['Step2Lines']) { $lines += $Change['Step2Lines'] }
  $lines += ''
  $runMode = if ($Change['RunMode']) { $Change['RunMode'] } else { 'full' }
  if (-not $Change['NoFullRun']) { Write-CaseResult $repoDir $runMode 'backend' $backendTree }
  if ($Change['ToolingRun']) { Write-CaseResult $repoDir 'affected' 'tooling' $toolingTree }
  $lines += '', '#### Deviations', ''
  if ($Change['DeviationFile']) { $lines += "*   Steps 1-2: Added $($Change['DeviationFile']) because the helper was missing." }
  if ($Change['DeviationProof']) { $lines += '*   Step 1: Proof: ATest -> Expected 1, found 0; restored, checked with git diff' }
  if ($Change['DeviationDone']) { $lines += '*   Step 2: done. Files and tests as planned.' }
  if ($Change['PlannedCycle2']) {
    $lines += '', '### Cycle 2', '', 'Spec: **Feature A**, AC1.', '', '- [ ] Step 3: Plan the next thing.', '    *   Files: `src/c.cs`'
  }
  $lines += '', '## Acceptance Criteria Map', ''
  Set-Content (Join-Path $folder 'plan.md') $lines
  @{ Folder = $folder; Repo = $repoDir }
}

function Invoke-Handoff([string] $ScriptsDir, $Case, [string[]] $Extra = @(), [string[]] $Base = @('-Base', 'base')) {
  Invoke-Script $ScriptsDir 'check-handoff.ps1' (@($Case.Folder, '-Repo', $Case.Repo) + $Base + $Extra)
}

# A branch that holds a commit of another feature (a main branch that moved): origin/main points at it, the local main is
# behind.
function New-OriginCase([string] $ScriptsDir, [string] $Name, [bool] $HasOrigin, [bool] $HasBaseLine = $false) {
  $case = New-HandoffCase $ScriptsDir $Name
  if ($HasBaseLine) {
    $planFile = Join-Path $case.Folder 'plan.md'
    $planText = @(Get-Content $planFile)
    Set-Content $planFile (@($planText[0], "Base: $(git -C $case.Repo rev-parse base)") + $planText[1..($planText.Count - 1)])
  }
  git -C $case.Repo switch -q -c feature
  New-Item -ItemType Directory -Force (Join-Path $case.Repo '.claude/commands') | Out-Null
  Set-Content (Join-Path $case.Repo '.claude/commands/other.md') '# another feature'
  git -C $case.Repo add .claude/commands/other.md
  git -C $case.Repo commit -q -m 'another feature' -- .claude/commands/other.md
  if ($HasOrigin) { git -C $case.Repo update-ref refs/remotes/origin/main HEAD }
  $case
}

# Stores a passed result of the run need of each area that a commit sample case changes (the commit guard of commit-cycle.ps1):
# a full run for the backend area, an affected run for the tooling area. The change ResultMode ('full', 'affected', 'filtered',
# or 'verify') stores that mode for every area, and the change NoResults stores nothing.
function Save-CaseRunNeeds([string] $ScriptsDir, [string] $RepoDir, [hashtable] $Change, [string[]] $Areas) {
  if ($Change['NoResults']) { return }
  foreach ($area in $Areas) {
    $mode = if ($Change['ResultMode']) { $Change['ResultMode'] } elseif ($area -eq 'tooling') { 'affected' } else { 'full' }
    Write-CaseResult $RepoDir $mode $area (Get-AreaTreeId $ScriptsDir $RepoDir $area)
  }
}

# A repo with the base commit on main, a branch develop at the base, and a bare remote origin with the base pushed. The
# change: an edited tooling file, a new docs file, an edited, a deleted, and a new code file. The folder holds the plan and
# the review.md of an approved cycle 1; the options change one fact for each failure case.
function New-CommitCase([string] $scriptsDir, [string] $name, [hashtable] $change = @{}) {
  $repoDir = New-Repo "$name-repo"
  foreach ($dir in @('.claude', 'docs', 'src')) { New-Item -ItemType Directory -Force (Join-Path $repoDir $dir) | Out-Null }
  Set-Content (Join-Path $repoDir '.claude/x.ps1') '# x'
  Set-Content (Join-Path $repoDir 'docs/a.md') '# a'
  Set-Content (Join-Path $repoDir 'src/a.cs') 'class A {}'
  Set-Content (Join-Path $repoDir 'src/b.cs') 'class B {}'
  Save-Commit $repoDir 'base'
  git -C $repoDir branch develop
  $remote = Join-Path $TestDrive "$name-remote"
  git init -q --bare $remote
  git -C $repoDir remote add origin $remote
  git -C $repoDir push -q origin main
  $base = git -C $repoDir rev-parse HEAD

  Add-Content (Join-Path $repoDir '.claude/x.ps1') '# changed'
  if (-not $change['NoDocsChange']) { Set-Content (Join-Path $repoDir 'docs/b.md') '# b' }
  Add-Content (Join-Path $repoDir 'src/a.cs') '// changed'
  if ($change['MoveFile']) { git -C $repoDir mv src/b.cs src/d.cs } else { Remove-Item (Join-Path $repoDir 'src/b.cs') }
  Set-Content (Join-Path $repoDir 'src/c.cs') 'class C {}'

  $folder = Join-Path $TestDrive "$name-folder"
  New-Item -ItemType Directory -Force $folder | Out-Null
  $docsLine = if ($change['NoDocsCommit']) { @() } else { @('Commit docs: feature(docs): described b') }
  $waitingLines = if ($change['WaitingBrowser']) { @('- [!] Step 0: Browser check of the page. WAITING: Docker is down; retried: restarted Docker Desktop') }
  elseif ($change['BlockedBrowser']) { @('- [!] Step 0: Browser check of the page. BLOCKED: flow 2 failed; proposal: fix the drawer') } else { @() }
  $nextCycleLines = if ($change['NextCycle']) { @('### Cycle 2', '', 'Spec: **Feature A**, AC1.', '', '- [ ] Step 5: Plan the next thing.') } else { @() }
  $codeSubject = if ($change['BadSubject']) { 'Feature(sample): Changed a' } else { 'feature(sample): changed a and b' }
  $openCycle = if ($change['EarlierWaiting']) { 2 } else { 1 }
  $earlierLines = if ($change['EarlierWaiting']) {
    @('### Cycle 1', '', 'Spec: **Feature A**, AC1.', '',
      '- [!] Step 0: Browser check of the page. WAITING: Docker is down; retried: restarted Docker Desktop', '', '#### Deviations', '')
  } else { @() }
  Set-Content (Join-Path $folder 'plan.md') (@("Cycle: $openCycle", '', '# Plan', '') + $earlierLines + @("### Cycle $openCycle", '', 'Spec: **Feature A**, AC1.',
      'Commit tooling: feature(setup): changed x') + $docsLine + @("Commit code: $codeSubject", '',
      '- [x] Step 1: Change the code.', '    *   Files: `src/a.cs`') + $waitingLines + @('', '#### Deviations', '') + $nextCycleLines)
  $verdict = if ($change['ChangesRequested']) { 'CHANGES_REQUESTED' } else { 'APPROVE' }
  $reviewCycle = if ($change['ReviewCycle']) { $change['ReviewCycle'] } else { $openCycle }
  Set-Content (Join-Path $folder 'review.md') @("Cycle: $reviewCycle", 'Round: 1', "Reviewed tree: $(Get-ScriptTreeId $scriptsDir $repoDir)", '',
    '## Open', '', '## Closed', '', '## Summary', '', '| Severity | [CODE] | [SPEC] |', '|---|---|---|',
    '| BLOCKER | 0 | 0 |', '| MAJOR | 0 | 0 |', '| MINOR | 0 | 0 |', '', "Verdict: $verdict")
  Save-CaseRunNeeds $scriptsDir $repoDir $change @('backend', 'tooling')
  if ($change['LateChange']) { Add-Content (Join-Path $repoDir 'src/a.cs') '// late' }
  @{ Folder = $folder; Repo = $repoDir; Remote = $remote; Base = $base }
}

function Invoke-Commit([string] $ScriptsDir, $Case) {
  Invoke-Script $ScriptsDir 'commit-cycle.ps1' @($Case.Folder, '-Repo', $Case.Repo)
}

# Fixups: a repo with the base on main, develop at the base, and 2 feature commits ("added a" creates src/a.cs, "added b"
# edits its line two). The work tree then edits src/a.cs (the fixup entry) and adds src/c.cs (the code group).
function New-FixupCase([string] $scriptsDir, [string] $name, [hashtable] $change = @{}) {
  $repoDir = New-Repo "$name-repo"
  New-Item -ItemType Directory -Force (Join-Path $repoDir 'src') | Out-Null
  Set-Content (Join-Path $repoDir 'base.txt') 'base'
  Save-Commit $repoDir 'base'
  git -C $repoDir branch develop
  $base = git -C $repoDir rev-parse HEAD
  Set-Content (Join-Path $repoDir 'src/a.cs') @('one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight')
  Save-Commit $repoDir 'feature(sample): added a'
  Set-Content (Join-Path $repoDir 'src/a.cs') @('one', 'TWO', 'three', 'four', 'five', 'six', 'seven', 'eight')
  Save-Commit $repoDir 'feature(sample): added b'
  $reviewed = git -C $repoDir rev-parse HEAD
  $fixedLines = if ($change['Conflict']) { @('one', 'deux', 'three', 'four', 'five', 'six', 'seven', 'eight') } else {
    @('one', 'TWO', 'three', 'four', 'five', 'six', 'seven', 'EIGHT') }
  Set-Content (Join-Path $repoDir 'src/a.cs') $fixedLines
  if (-not $change['FixupOnly']) { Set-Content (Join-Path $repoDir 'src/c.cs') 'class C {}' }
  if ($change['TwoSteps']) { Set-Content (Join-Path $repoDir 'src/e.cs') 'class E {}' }

  $folder = Join-Path $TestDrive "$name-folder"
  New-Item -ItemType Directory -Force $folder | Out-Null
  $subject = if ($change['Subject']) { $change['Subject'] } else { 'feature(sample): added a' }
  $header = @('Cycle: 1')
  if ($change['Reviewed']) { $header += "Reviewed by Artur: $reviewed" }
  if ($change['BaseLine']) { $header += "Base: $base" }
  if ($change['StaleMark']) { $header += 'Reviewed by Artur: 0123456789012345678901234567890123456789' }
  $commitLines = if ($change['NoCommitLine']) { @() } elseif ($change['CommitLine']) { @($change['CommitLine']) } else { @('Commit code: feature(sample): added c') }
  $plainFiles = if ($change['CancelledFixup'] -or $change['PlainShares']) { '`src/a.cs`, `src/c.cs`' } else { '`src/c.cs`' }
  $plainStep = if ($change['FixupOnly']) { @() } else { @('- [x] Step 2: Add c.', "    *   Files: $plainFiles", '') }
  if ($change['BrowserStep']) { $plainStep += @('- [x] Step 4: Browser check.', '    *   Files: none', '') }
  $step1Mark = if ($change['CancelledFixup']) { '~' } else { 'x' }
  $step3Subject = if ($change['Step3Subject']) { $change['Step3Subject'] } else { $subject }
  $step3Files = if ($change['Step3Files']) { $change['Step3Files'] } else { '`src/e.cs`' }
  $step3 = if ($change['TwoSteps']) { @('- [x] Step 3: Fix a again.', "    *   Files: $step3Files", "    *   Fixup: $step3Subject", '') } else { @() }
  $deviationLines = if ($change['DeviationLines']) { $change['DeviationLines'] } else { @() }
  Set-Content (Join-Path $folder 'plan.md') ($header + @('', '# Plan', '', '### Cycle 1', '', 'Spec: **Feature A**, AC1.') +
    $commitLines + @('', "- [$step1Mark] Step 1: Fix a.", '    *   Files: `src/a.cs`', "    *   Fixup: $subject", '') + $plainStep + $step3 +
    @('#### Deviations', '') + $deviationLines)
  Set-Content (Join-Path $folder 'review.md') @('Cycle: 1', 'Round: 1', "Reviewed tree: $(Get-ScriptTreeId $scriptsDir $repoDir)", '',
    '## Open', '', '## Closed', '', '## Summary', '', '| Severity | [CODE] | [SPEC] |', '|---|---|---|',
    '| BLOCKER | 0 | 0 |', '| MAJOR | 0 | 0 |', '| MINOR | 0 | 0 |', '', 'Verdict: APPROVE')
  Save-CaseRunNeeds $scriptsDir $repoDir $change @('backend')
  @{ Folder = $folder; Repo = $repoDir; Base = $base; Reviewed = $reviewed }
}

function Get-LogSubjects($Case) { @(git -C $Case.Repo log --format=%s "$($Case.Base)..HEAD") }

# A repo for run-area.ps1 and run-tests.ps1: a backend file, a frontend file, and a keycloak-theme file, with the base tag.
function New-AreaRepo([string] $Name, [hashtable] $Change = @{}) {
  $dir = New-Repo $Name
  foreach ($folder in 'src', 'frontend', 'keycloak-theme') { New-Item -ItemType Directory -Force (Join-Path $dir $folder) | Out-Null }
  Set-Content (Join-Path $dir 'src/a.cs') 'class A {}'
  Set-Content (Join-Path $dir 'frontend/app.ts') 'export const a = 1;'
  Set-Content (Join-Path $dir 'keycloak-theme/theme.ts') 'export const t = 1;'
  Set-Content (Join-Path $dir '.gitignore') 'node_modules/'
  if ($Change['BackendFile']) {
    New-Item -ItemType Directory -Force (Join-Path $dir 'backend/App') | Out-Null
    Set-Content (Join-Path $dir 'backend/App/A.cs') 'class A {}'
  }
  Save-Commit $dir 'base'
  git -C $dir tag base
  if (-not $Change['NoNodeModules']) {
    foreach ($folder in 'frontend', 'keycloak-theme') { New-Item -ItemType Directory -Force (Join-Path $dir "$folder/node_modules") | Out-Null }
  }
  if ($Change['BackendFile']) { Add-Content (Join-Path $dir 'backend/App/A.cs') '// edit' }
  Add-Content (Join-Path $dir 'src/a.cs') '// edit'
  Set-Content (Join-Path $dir 'src/b.cs') 'class B {}'
  Add-Content (Join-Path $dir 'frontend/app.ts') '// edit'
  if ($Change['ThemeChange']) { Add-Content (Join-Path $dir 'keycloak-theme/theme.ts') '// edit' }
  $dir
}

# The fake format script of the run tests: it logs the sorted files to FAKE_LOG and edits the first file.
function Get-AreaFormatScript {
  $path = Join-Path $TestDrive 'fake-area-format.ps1'
  if (-not (Test-Path $path)) {
    Set-Content $path @(
      'param([string]$Repo, [string[]]$Files)',
      'if ($env:FAKE_LOG) { Add-Content $env:FAKE_LOG "format $(@($Files | Sort-Object) -join '','')" }',
      'if ($Files.Count -gt 0) { Add-Content (Join-Path $Repo $Files[0]) ''// formatted'' }')
  }
  $path
}

# Runs run-area.ps1 for the repo with the fake tools (FAKE_LOG names a new log file). It returns Output, Exit, Log (the lines
# of the fake tools), and Last (the last output line).
function Invoke-Area([string] $ScriptsDir, [string] $RepoDir, [string] $Area, [hashtable] $Environment = @{}, [string[]] $ExtraArguments = @()) {
  $log = Join-Path $TestDrive "area-$([Guid]::NewGuid().ToString('N').Substring(0, 8)).log"
  New-Item -ItemType File $log | Out-Null
  try {
    $env:FAKE_LOG = $log
    foreach ($key in $Environment.Keys) { Set-Item "Env:$key" $Environment[$key] }
    $result = Invoke-Script $ScriptsDir 'run-area.ps1' (@('-Area', $Area, '-Repo', $RepoDir, '-Base', 'base', '-FormatScript', (Get-AreaFormatScript)) + $ExtraArguments)
  } finally {
    Remove-Item Env:FAKE_LOG -ErrorAction SilentlyContinue
    foreach ($key in $Environment.Keys) { Remove-Item "Env:$key" -ErrorAction SilentlyContinue }
  }
  [pscustomobject]@{ Output = $result.Output; Exit = $result.Exit; Log = @(Get-Content $log); Last = @($result.Output)[-1] }
}

function Get-RunLockPath([string] $RepoDir, [string] $Area) {
  [IO.Path]::GetFullPath((Join-Path (git -C $RepoDir rev-parse --git-path claude-runs) "run-$Area.lock"), $RepoDir)
}

# Three features: Alpha (backend src/Alpha, frontend frontend/src/app/alpha), Beta and Gamma (backend only; none in the
# frontend). The fake dotnet and npx log every argument line to the log file; the fake npx also logs HF_TEST_TAGS.
function New-TestsRepo([string] $Name, [string[]] $Changed) {
  $dir = New-Repo $Name
  Set-Content (Join-Path $dir 'test-features.json') (@{ features = @(
        @{ name = 'Alpha'; backend = @('src/Alpha/**'); frontend = @('frontend/src/app/alpha/**') },
        @{ name = 'Beta'; backend = @('src/Beta/**'); frontend = @() },
        @{ name = 'Gamma'; backend = @('src/Gamma/**'); frontend = @() }) } | ConvertTo-Json -Depth 5)
  foreach ($path in $Changed) {
    New-Item -ItemType Directory -Force (Split-Path (Join-Path $dir $path) -Parent) | Out-Null
    Set-Content (Join-Path $dir $path) 'base'
  }
  Set-Content (Join-Path $dir '.gitignore') @('node_modules/', 'obj/')
  Save-Commit $dir 'base'
  git -C $dir tag base
  foreach ($folder in 'frontend', 'keycloak-theme') { New-Item -ItemType Directory -Force (Join-Path $dir "$folder/node_modules") | Out-Null }
  foreach ($path in $Changed) { Add-Content (Join-Path $dir $path) '// edit' }
  $dir
}

# Runs run-tests.ps1 for the repo with the fake tools and a fake format script (no change). It returns Output, Exit, Log (the
# lines of the fake tools), and Last (the last output line).
function Invoke-Tests([string] $ScriptsDir, [string] $RepoDir, [string[]] $Arguments, [hashtable] $Environment = @{}) {
  $format = Join-Path $TestDrive 'fake-tests-format.ps1'
  if (-not (Test-Path $format)) {
    Set-Content $format @('param([string]$Repo, [string[]]$Files)',
      'if ($env:FAKE_LOG) { Add-Content $env:FAKE_LOG "format $(@($Files | Sort-Object) -join '','')" }')
  }
  $log = Join-Path $TestDrive "tests-$([Guid]::NewGuid().ToString('N').Substring(0, 8)).log"
  New-Item -ItemType File $log | Out-Null
  try {
    $env:FAKE_LOG = $log
    $env:FAKE_ARGS_LOG = $log
    foreach ($key in $Environment.Keys) { Set-Item "Env:$key" $Environment[$key] }
    $result = Invoke-Script $ScriptsDir 'run-tests.ps1' (@('-Repo', $RepoDir, '-Base', 'base', '-FormatScript', $format) + $Arguments)
  } finally {
    Remove-Item Env:FAKE_LOG, Env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
    foreach ($key in $Environment.Keys) { Remove-Item "Env:$key" -ErrorAction SilentlyContinue }
  }
  [pscustomobject]@{ Output = $result.Output; Exit = $result.Exit; Log = @(Get-Content $log); Last = @($result.Output)[-1] }
}

# Runs run-area.ps1 for the backend area of the repo with the fake tools and a fake format script (no change).
function Invoke-FullRun([string] $ScriptsDir, [string] $RepoDir, [hashtable] $Environment = @{}) {
  $format = Join-Path $TestDrive 'fake-result-format.ps1'
  if (-not (Test-Path $format)) { Set-Content $format 'param([string]$Repo, [string[]]$Files)' }
  try {
    $env:FAKE_LOG = Join-Path $TestDrive "full-$([Guid]::NewGuid().ToString('N').Substring(0, 8)).log"
    foreach ($key in $Environment.Keys) { Set-Item "Env:$key" $Environment[$key] }
    Invoke-Script $ScriptsDir 'run-area.ps1' @('-Area', 'backend', '-Repo', $RepoDir, '-Base', 'base', '-FormatScript', $format)
  } finally {
    Remove-Item Env:FAKE_LOG -ErrorAction SilentlyContinue
    foreach ($key in $Environment.Keys) { Remove-Item "Env:$key" -ErrorAction SilentlyContinue }
  }
}

# A repo with one backend feature, for the Verification result of a run.
function New-StateRepo([string] $Name) {
  $dir = New-Repo $Name
  New-Item -ItemType Directory -Force (Join-Path $dir 'backend/App') | Out-Null
  Set-Content (Join-Path $dir 'test-features.json') (@{ features = @(@{ name = 'Alpha'; backend = @('backend/App/**'); frontend = @() }) } | ConvertTo-Json -Depth 5)
  Set-Content (Join-Path $dir '.gitignore') 'obj/'
  Set-Content (Join-Path $dir 'backend/App/A.cs') 'class A {}'
  Save-Commit $dir 'base'
  git -C $dir tag base
  Add-Content (Join-Path $dir 'backend/App/A.cs') '// edit'
  $dir
}

# Runs a cleanup of the repo while another process holds the area mutex of the repo (New-AreaMutex <repo> <area>). It returns
# Runs (the started jb runs), ReleasedBeforeStart ($true when the holder released the mutex before the cleanup started its
# jb). For the backend area the cleanup must wait, so the release comes first; for another area it must not wait. The cases
# compare logged events, never durations.
function Measure-CleanupWithHeldMutex([string] $Repo, [string] $Area) {
  $id = [Guid]::NewGuid().ToString('N')
  $log = Join-Path $TestDrive "held-$id.log"
  $held = Join-Path $TestDrive "held-$id.held"
  $release = Join-Path $TestDrive "held-$id.release"
  $waiting = Join-Path $TestDrive "held-$id.waiting"
  New-Item -ItemType File $log | Out-Null
  $holderScript = Join-Path $TestDrive "held-$id.ps1"
  Set-Content $holderScript @(
    'param([string] $Helpers, [string] $Repo, [string] $Area, [string] $Held, [string] $Release, [string] $Log)',
    '$ErrorActionPreference = ''Stop''',
    '. $Helpers',
    '$mutex = New-AreaMutex $Repo $Area',
    '$null = $mutex.WaitOne()',
    'Set-Content $Held ''held''',
    'while (-not (Test-Path $Release)) { Start-Sleep -Milliseconds 50 }',
    'Add-Content $Log "released $([DateTime]::UtcNow.Ticks) holder"',
    '$mutex.ReleaseMutex()')
  $env:FAKE_JB_LOG = $log
  $env:FAKE_JB_TAG = 'cleanup'
  try {
    $holder = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList @('-NoProfile', '-File', $holderScript,
      (Join-Path $script:HooksDir 'checkout-helpers.ps1'), $Repo, $Area, $held, $release, $log)
    Wait-Until { (Test-Path $held) -or $holder.HasExited } 'the holder owns the mutex'
    if (-not (Test-Path $held)) { throw 'The holder process could not take the area mutex.' }
    $cleanup = Start-Process pwsh -PassThru -WindowStyle Hidden -RedirectStandardOutput $waiting -ArgumentList @(
      '-NoProfile', '-File', (Join-Path $script:HooksDir 'cleanup-changed.ps1'), '-Files', 'backend/App/A.cs', '-Repo', $Repo, '-Verbose')
    if ($Area -eq 'backend') {
      Wait-Until { (Get-Content $waiting -ErrorAction SilentlyContinue) -match 'Waiting for the checkout lock' } 'the cleanup reports that it waits'
      # A cleanup that does not wait starts its jb within this time while the holder still owns the mutex.
      $graceEnd = [DateTime]::UtcNow.AddSeconds(5)
      while ([DateTime]::UtcNow -lt $graceEnd -and -not (@(Get-Content $log -ErrorAction SilentlyContinue) -match '^start \d+ cleanup$')) {
        Start-Sleep -Milliseconds 100
      }
    } else {
      Wait-Until { @(Get-Content $log -ErrorAction SilentlyContinue) -match '^start \d+ cleanup$' } 'the cleanup starts its jb'
    }
    Set-Content $release 'go'
    $holder.WaitForExit()
    $cleanup.WaitForExit()
  } finally {
    Remove-Item Env:FAKE_JB_LOG, Env:FAKE_JB_TAG -ErrorAction SilentlyContinue
  }
  $events = @(Get-Content $log | ForEach-Object { $parts = $_ -split ' '; [pscustomobject]@{ Kind = $parts[0]; Ticks = [long]$parts[1] } })
  $released = $events | Where-Object { $_.Kind -eq 'released' }
  $start = $events | Where-Object { $_.Kind -eq 'start' }
  [pscustomobject]@{ Runs = @($start).Count; ReleasedBeforeStart = [bool]($released -and $start -and $released.Ticks -lt $start.Ticks) }
}

# Holds the area mutex of a repo in another process until Stop-MutexHolder is called. It returns the holder.
function Start-MutexHolder([string] $Repo, [string] $Area) {
  $id = [Guid]::NewGuid().ToString('N').Substring(0, 8)
  $held = Join-Path $TestDrive "holder-$id.held"
  $release = Join-Path $TestDrive "holder-$id.release"
  $holderScript = Join-Path $TestDrive "holder-$id.ps1"
  Set-Content $holderScript @(
    'param([string] $Helpers, [string] $Repo, [string] $Area, [string] $Held, [string] $Release)',
    '$ErrorActionPreference = ''Stop''',
    '. $Helpers',
    '$mutex = New-AreaMutex $Repo $Area',
    '$null = $mutex.WaitOne()',
    'Set-Content $Held ''held''',
    'while (-not (Test-Path $Release)) { Start-Sleep -Milliseconds 50 }',
    '$mutex.ReleaseMutex()')
  $process = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList @('-NoProfile', '-File', $holderScript,
    (Join-Path $script:HooksDir 'checkout-helpers.ps1'), $Repo, $Area, $held, $release)
  Wait-Until { (Test-Path $held) -or $process.HasExited } 'the holder owns the mutex'
  if (-not (Test-Path $held)) { throw 'The holder process could not take the area mutex.' }
  [pscustomobject]@{ Release = $release; Process = $process }
}

function Stop-MutexHolder([object] $Holder) {
  Set-Content $Holder.Release 'go'
  $Holder.Process.WaitForExit()
}

# One SARIF result of a warning or an error in backend/App/<File> of the repo, for the SARIF files of the tests.
function New-SarifResult([string] $Repo, [string] $Rule, [string] $Level, [string] $File, [int] $Line) {
  @{ ruleId = $Rule; level = $Level; message = @{ text = "Message of $Rule" }; locations = @(@{ physicalLocation = @{
        artifactLocation = @{ uri = "file:///$($Repo.Replace('\', '/'))/backend/App/$File" }; region = @{ startLine = $Line; startColumn = 5 } } }) }
}

# Writes a SARIF file with the given results to the path (its folder must exist).
function Write-SarifFile([string] $Path, [object[]] $Results) {
  @{ version = '2.1.0'; runs = @(@{ results = $Results }) } | ConvertTo-Json -Depth 10 | Set-Content $Path
}
