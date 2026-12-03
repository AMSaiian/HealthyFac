#Requires -Version 7
# Runs Pester test files with one configuration: Pester 6 or later (below the next major version), no classic Should
# form, strict mode in the test code, no result files, and a short output (one FAIL line per failed test, one summary).
# Usage: pwsh .claude/tests/run-pester.ps1 <test file>[,<test file>...] [-Name <filter>] [-Data <hashtable>]
#        [-MinimumVersion <version>]
# -Data (a hashtable, or its text) reaches the param block of each test file. Exit 1 when a test, a block, or a
# file failed, or when no test ran.
param(
  [Parameter(Mandatory, Position = 0)] [string[]] $Path,
  [string] $Name,
  [object] $Data,
  [version] $MinimumVersion = '6.2.0'
)

$ErrorActionPreference = 'Stop'
$files = @($Path | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$nextMajor = $MinimumVersion.Major + 1

foreach ($file in $files) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
    Write-Host "No test file: $file"
    exit 1
  }
}

$installed = Get-Module Pester -ListAvailable |
    Where-Object { $_.Version -ge $MinimumVersion -and $_.Version.Major -lt $nextMajor } |
    Sort-Object Version -Descending | Select-Object -First 1
try {
  if (-not $installed) { throw 'no Pester' }
  Import-Module Pester -RequiredVersion $installed.Version -ErrorAction Stop
} catch {
  Write-Host "Pester $MinimumVersion or later below $nextMajor is not installed. Run: Install-Module Pester -RequiredVersion $MinimumVersion -Scope CurrentUser -Force -SkipPublisherCheck"
  exit 1
}

$dataTable = if ($Data -is [string]) { & ([scriptblock]::Create($Data)) } else { $Data }

$configuration = New-PesterConfiguration
$resolved = @($files | ForEach-Object { (Resolve-Path -LiteralPath $_).Path })
if ($dataTable) {
  $configuration.Run.Container = @($resolved | ForEach-Object { New-PesterContainer -Path $_ -Data $dataTable })
} else {
  $configuration.Run.Path = $resolved
}
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'None'
$configuration.Should.DisableV5 = $true
if ($Name) { $configuration.Filter.FullName = $Name }

Set-StrictMode -Version Latest
$result = Invoke-Pester -Configuration $configuration
Set-StrictMode -Off

foreach ($test in $result.Failed) {
  Write-Host "FAIL $($test.ExpandedPath)"
  foreach ($record in @($test.ErrorRecord)) {
    foreach ($line in @("$($record.Exception.Message)" -split "`r?`n")) { Write-Host "    $line" }
  }
}
function Write-BlockFailure($Block) {
  if ($Block.ErrorRecord.Count -gt 0) {
    Write-Host "FAIL $($Block.Name)"
    foreach ($record in @($Block.ErrorRecord)) {
      foreach ($line in @("$($record.Exception.Message)" -split "`r?`n")) { Write-Host "    $line" }
    }
  }
  foreach ($child in @($Block.Blocks)) { Write-BlockFailure $child }
}
foreach ($container in @($result.Containers)) { Write-BlockFailure $container }

$names = ($files | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
if (($result.PassedCount + $result.FailedCount) -eq 0 -and $result.FailedContainersCount -eq 0 -and $result.FailedBlocksCount -eq 0) {
  Write-Host 'No test ran.'
  exit 1
}
Write-Host "Tests ${names}: $($result.PassedCount) passed, $($result.FailedCount) failed"
$isFailed = $result.FailedCount -gt 0 -or $result.FailedBlocksCount -gt 0 -or $result.FailedContainersCount -gt 0
exit $(if ($isFailed) { 1 } else { 0 })
