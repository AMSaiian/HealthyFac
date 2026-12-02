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
# Remove-FakeTools restores PATH and HF_REAL_DOTNET.
function Install-FakeTools([string] $Folder) {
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
  @'
param()
foreach ($file in $args | Where-Object { $_ -notlike '-*' -and $_ -ne 'prettier' }) {  if (Test-Path -LiteralPath $file) { Add-Content -LiteralPath $file -Value '// PRETTIER' }}
'@ | Set-Content (Join-Path $fakeBin 'fake-npx.ps1')
  @'
param()
if ($env:FAKE_LINT_OUTPUT) { Write-Output $env:FAKE_LINT_OUTPUT; exit 1 }
exit 0
'@ | Set-Content (Join-Path $fakeBin 'fake-npm.ps1')
  '@pwsh -NoProfile -File "%~dp0fake-npx.ps1" %*' | Set-Content (Join-Path $fakeBin 'npx.cmd') -Encoding ascii
  '@pwsh -NoProfile -File "%~dp0fake-npm.ps1" %*' | Set-Content (Join-Path $fakeBin 'npm.cmd') -Encoding ascii
  @'
param()
if ($args[0] -eq 'build') {
  if ($env:FAKE_DOTNET_TEXT) { Write-Output ($env:FAKE_DOTNET_TEXT -split '\|') }
  foreach ($touched in @($env:FAKE_DOTNET_TOUCH -split '\|' | Where-Object { $_ })) { (Get-Item -LiteralPath $touched).LastWriteTimeUtc = [DateTime]::UtcNow }
  exit ($env:FAKE_DOTNET_BUILD -eq 'fail' ? 1 : 0)
}
& $env:HF_REAL_DOTNET @args
exit $LASTEXITCODE
'@ | Set-Content (Join-Path $fakeBin 'fake-dotnet.ps1')
  @'
@if "%FAKE_DOTNET_BUILD%"=="" goto real
@pwsh -NoProfile -File "%~dp0fake-dotnet.ps1" %*
@exit /b %errorlevel%
:real
@"%HF_REAL_DOTNET%" %*
'@ | Set-Content (Join-Path $fakeBin 'dotnet.cmd') -Encoding ascii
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
  $hookFields = @{ session_id = $Session; cwd = $Cwd }
  foreach ($key in $Fields.Keys) { $hookFields[$key] = $Fields[$key] }
  $inputJson = $hookFields | ConvertTo-Json -Compress -Depth 5
  $output = $inputJson | & pwsh -NoProfile -File (Join-Path $installed $Script) 2>&1
  [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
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

# A copy of the hook scripts with one line replaced, so a check can show what the line prevents.
function New-ModifiedHooks([string] $Name, [string] $Script, [string] $Line, [string] $Replacement) {
  $dir = Join-Path $TestDrive $Name
  New-Item -ItemType Directory -Force $dir | Out-Null
  Copy-Item (Join-Path $script:HooksDir '*.ps1') $dir
  $path = Join-Path $dir $Script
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
