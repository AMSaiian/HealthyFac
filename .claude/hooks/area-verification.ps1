#Requires -Version 7
# area-verification.ps1 - dot-sourced by run-area.ps1, run-tests.ps1, and verify-changed.ps1: the verification of the
# changed files of an area. It holds the SARIF reader (Get-SarifDiagnostics). It loads checkout-helpers.ps1 and
# ../run-helpers.ps1; run-helpers.ps1 never loads this file.
. (Join-Path $PSScriptRoot 'checkout-helpers.ps1')
. (Join-Path $PSScriptRoot '../run-helpers.ps1')

# The diagnostics of the build as typed lines, one per warning or error:
#   <repo path>(<line>,<column>): <level> <rule>: <message>
# The lines come from every *.sarif file under -Root (the compiler writes one per project into obj/, see
# backend/Directory.Build.props), sorted, without duplicates (a shared file shows in the SARIF of each project that
# compiles it). A suppressed result and a result under /obj/ (generated code) are out, and so is a result of another
# level than warning or error (the SARIF also holds the info and hidden diagnostics). The path is relative to -Repo with
# forward slashes. -Files keeps only the results of those repo paths (an empty -Files keeps every result, so a caller with an
# empty file list passes -OnlyBuildOutput: no SARIF result is read, only the lines of -BuildOutput). Each line of -BuildOutput with an NU or MSB
# warning or error is added without its trailing [<project>] (NuGet and MSBuild write no SARIF); with
# -BuildOutputLevel error, only the errors of those lines. -Since reads only the *.sarif files that were written at
# or after that time: after a failed build, MSBuild does not rewrite the file of a project that it skipped, so an old
# file holds results of an earlier build. Without -Since, every file counts.
function Get-SarifDiagnostics(
  [string] $Repo, [string] $Root, [string[]] $BuildOutput = @(), [string[]] $Files = @(),
  [ValidateSet('error', 'all')] [string] $BuildOutputLevel = 'all', [object] $Since = $null, [switch] $OnlyBuildOutput) {
  $sinceUtc = if ($null -ne $Since) { ([datetime]$Since).ToUniversalTime() }
  $repoFull = [IO.Path]::GetFullPath($Repo).TrimEnd('\', '/').Replace('\', '/')
  $wanted = @($Files | ForEach-Object { $_.Replace('\', '/').ToLowerInvariant() })
  $lines = [Collections.Generic.HashSet[string]]::new()

  $sarifFiles = if (-not $OnlyBuildOutput -and (Test-Path -LiteralPath $Root -PathType Container)) {
    @(Get-ChildItem -LiteralPath $Root -Filter '*.sarif' -File -Recurse |
        Where-Object { $null -eq $sinceUtc -or $_.LastWriteTimeUtc -ge $sinceUtc })
  } else { @() }
  foreach ($sarifFile in $sarifFiles) {
    $log = Get-Content -LiteralPath $sarifFile.FullName -Raw | ConvertFrom-Json
    foreach ($result in @($log.runs[0].results)) {
      if (-not $result -or $result.PSObject.Properties['suppressions']?.Value -or $result.level -notin 'warning', 'error') { continue }
      $location = @($result.locations)[0].physicalLocation
      if (-not $location) { continue }
      $uri = $location.artifactLocation.uri
      if ($uri -match '/obj/') { continue }
      $path = [Uri]::new($uri).LocalPath.Replace('\', '/')
      if ($path.StartsWith("$repoFull/", [StringComparison]::OrdinalIgnoreCase)) { $path = $path.Substring($repoFull.Length + 1) }
      if ($wanted.Count -gt 0 -and $wanted -notcontains $path.ToLowerInvariant()) { continue }
      $message = $result.message.text -replace '\s*[\r\n]+\s*', ' '
      [void]$lines.Add("$path($($location.region.startLine),$($location.region.startColumn)): $($result.level) $($result.ruleId): $message")
    }
  }
  $repoPrefix = '^' + [regex]::Escape($repoFull).Replace('/', '[\\/]') + '[\\/]'
  foreach ($line in $BuildOutput) {
    $levels = if ($BuildOutputLevel -eq 'error') { 'error' } else { 'warning|error' }
    if ($line -notmatch ": ($levels) (NU|MSB)\d+") { continue }
    $text = $line -replace ' \[[^\]]+\]$', ''
    $text = $text -replace $repoPrefix
    if ($text -match '^(?<path>.*?)(?<rest> ?: (warning|error) .*)$') { $text = $Matches.path.Replace('\', '/') + $Matches.rest }
    [void]$lines.Add($text)
  }
  @($lines | Sort-Object { $_ })
}

# The files that a lint of a web project covers: the web patterns ($script:WebPatterns), without package-lock.json files.
function Get-VerificationWebFiles([string[]] $Paths) {
  @($Paths | Where-Object { $path = $_; $path -notlike '*package-lock.json' -and @($script:WebPatterns | Where-Object { $path -like $_ }).Count -gt 0 })
}

# Stores the result of one verification (Write-RunResult, mode verify) and returns the result object.
function New-VerificationResult([string] $Repo, [string] $Area, [string] $Status, [string[]] $Problems, [string[]] $Notes, [string] $Tree, [switch] $NoStore) {
  if ($Status -in 'pass', 'fail' -and -not $NoStore) {
    $line = if ($Problems.Count -eq 0) { "Verification ${Area}: tree $Tree; passed" } else { "Verification ${Area}: tree $Tree; $($Problems.Count) problems" }
    Write-RunResult $Repo 'verify' $Area $Tree $Status $line
  }
  [pscustomobject]@{ Status = $Status; Problems = @($Problems); Notes = @($Notes); Tree = $Tree; Missing = $null }
}

# The one verification stage of an area (backend or frontend) for the listed files of a checkout: the format step, the
# build (backend) or the lint of the web projects (frontend), and the diagnostics of the changed files. It takes the
# area mutex (New-AreaMutex), waits -LockWait, and releases it also after an exception. It returns an object with Status
# (pass, fail, none: nothing to do, unverified: a web project without node_modules, locked: the mutex was not taken), Problems
# (lines), Notes (the "Cleanup ..." lines of the format step), Tree (the tree of the area after the format step), and Missing
# (the web project without node_modules). A pass or a fail is stored (mode verify, result-<area>-verify.json); the other
# statuses store nothing. -Always runs the build (backend) or the lint of frontend/ (frontend) also for a list without a
# matching file. -ArtifactsPath is the artifacts folder of the build (the hook builds into its own folder). -NoFormat
# skips the format script. A web project without node_modules: with -Always, or when no listed project has it, the status is
# unverified; otherwise the stage skips that project, verifies the others, and stores a fail result only when there are problems (the skipped project is
# not verified), but it still returns the problems.
function Invoke-AreaVerification(
  [string] $Repo, [ValidateSet('backend', 'frontend')][string] $Area, [string[]] $Files, [string] $ArtifactsPath,
  [switch] $Always, [switch] $NoFormat, [string] $FormatScript = (Join-Path $PSScriptRoot '../format-changed.ps1'),
  [TimeSpan] $LockWait = $script:VerificationLockWait) {
  $paths = @($Files | Where-Object { $_ } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object -Unique)
  $existing = @($paths | Where-Object { Test-Path -LiteralPath (Join-Path $Repo $_) -PathType Leaf })
  $none = [pscustomobject]@{ Status = 'none'; Problems = @(); Notes = @(); Tree = $null; Missing = $null }
  $locked = [pscustomobject]@{ Status = 'locked'; Problems = @(); Notes = @(); Tree = $null; Missing = $null }

  if ($Area -eq 'backend') {
    $isBuildNeeded = $Always -or @($paths | Where-Object { $path = $_; @($script:BackendPatterns | Where-Object { $path -like $_ }).Count -gt 0 }).Count -gt 0
    if (-not $isBuildNeeded) { return $none }
  } else {
    $projects = @('frontend', 'keycloak-theme' | Where-Object {
        $project = $_
        ($Always -and $project -eq 'frontend') -or @(Get-VerificationWebFiles $paths | Where-Object { $_ -like "$project/*" }).Count -gt 0 })
    if ($projects.Count -eq 0) { return $none }
    $missing = @($projects | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Repo "$_/node_modules")) })
    if ($missing.Count -gt 0 -and ($Always -or $missing.Count -eq $projects.Count)) {
      return [pscustomobject]@{ Status = 'unverified'; Problems = @(); Notes = @(); Tree = $null; Missing = $missing[0] }
    }
    $isPartial = $missing.Count -gt 0
    $projects = @($projects | Where-Object { $_ -notin $missing })
  }

  $mutex = New-AreaMutex $Repo $Area
  $hasLock = try { $mutex.WaitOne($LockWait) } catch [Threading.AbandonedMutexException] { $true }
  if (-not $hasLock) {
    $mutex.Dispose()
    return $locked
  }
  try {
    $notes = @()
    $filesToFormat = @(if ($Area -eq 'backend') { $existing } else { Get-VerificationWebFiles $existing | Where-Object { $file = $_; @($missing | Where-Object { $file -like "$_/*" }).Count -eq 0 } })
    if (-not $NoFormat -and $filesToFormat.Count -gt 0) {
      $notes = @(& $FormatScript -Repo $Repo -Files $filesToFormat | Where-Object { $_ -like 'Cleanup *' })
    }
    $tree = Get-TreeId -Repo $Repo -Area $Area
    $problems = @()
    if ($Area -eq 'backend') {
      $startedAt = [DateTime]::UtcNow
      $buildArguments = @('build', (Join-Path $Repo 'backend/HealthyFac.slnx'), '-v:q', '-nologo', '-clp:NoSummary')
      if ($ArtifactsPath) { $buildArguments += @('--artifacts-path', $ArtifactsPath) }
      $output = @(& dotnet @buildArguments 2>&1 | ForEach-Object { "$_" })
      $isBuildFailed = $LASTEXITCODE -ne 0
      $logFolder = Get-GitStatePath $Repo 'claude-runs'
      New-Item -ItemType Directory -Force $logFolder | Out-Null
      Set-Content -LiteralPath (Join-Path $logFolder "backend-verify-$([DateTime]::Now.ToString('yyyyMMdd-HHmmss')).log") -Value $output

      $sarifRoot = if ($ArtifactsPath) { Join-Path $ArtifactsPath 'obj' } else { Join-Path $Repo 'backend' }
      $sinceArguments = if ($isBuildFailed) { @{ Since = $startedAt } } else { @{} }
      $diagnostics = @(Get-SarifDiagnostics -Repo $Repo -Root $sarifRoot -BuildOutput $output -BuildOutputLevel error `
          -Files $existing -OnlyBuildOutput:($existing.Count -eq 0) @sinceArguments)
      if ($isBuildFailed) {
        $diagnostics = @($diagnostics + @(Get-SarifDiagnostics -Repo $Repo -Root $sarifRoot @sinceArguments |
            Where-Object { $_ -match '\): error ' }))
      }
      $diagnostics = @($diagnostics | Sort-Object -Unique)
      $problems = @(@($diagnostics | Where-Object { $_ -match ': error ' }) + @($diagnostics | Where-Object { $_ -notmatch ': error ' }))
      if ($isBuildFailed -and $problems.Count -eq 0) { $problems = @($output | Select-Object -Last 20) }
    } else {
      foreach ($project in $projects) {
        Push-Location (Join-Path $Repo $project)
        try {
          $lintOutput = @(& npm run lint 2>&1 | ForEach-Object { "$_" })
          $isLintFailed = $LASTEXITCODE -ne 0
        } finally { Pop-Location }
        if ($isLintFailed) {
          $problems += @("Lint failed (npm run lint in $project/):") +
            @($lintOutput | Where-Object { $_ -match '\S' -and $_ -notmatch '^> ' } | Select-Object -First 40)
        }
      }
    }
    return New-VerificationResult $Repo $Area $(if ($problems.Count -gt 0) { 'fail' } else { 'pass' }) $problems $notes $tree -NoStore:($Area -eq 'frontend' -and $isPartial -and $problems.Count -eq 0)
  } finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
  }
}

# The verification stage for a run script (run-area.ps1, run-tests.ps1): the stage with -Always, the lock wait from
# -LockWaitSeconds (default: $script:VerificationLockWait), and the lines to print. It returns an object with Lines (the
# "Formatter: <note>" lines, and the problems of a failed stage in their print order), Failure (the reason of a failed run:
# "verification failed (<n> problems)", "<project>/node_modules is missing (npm ci)", or "the verification lock was held for
# <n> seconds"; $null when the stage passed), and Tree (the tree of the stage, else the tree of the area now).
function Invoke-RunVerification(
  [string] $Repo, [string] $Area, [string[]] $Files, [switch] $NoFormat, [string] $FormatScript, [int] $LockWaitSeconds) {
  $lockWait = [TimeSpan]::FromSeconds($(if ($LockWaitSeconds -gt 0) { $LockWaitSeconds } else { $script:VerificationLockWait.TotalSeconds }))
  $stageArguments = @{ Repo = $Repo; Area = $Area; Files = $Files; Always = $true; NoFormat = $NoFormat; LockWait = $lockWait }
  if ($FormatScript) { $stageArguments.FormatScript = $FormatScript }
  $stage = Invoke-AreaVerification @stageArguments
  $lines = @($stage.Notes | ForEach-Object { "Formatter: $_" })
  $failure = $null
  if ($stage.Status -eq 'fail') {
    $lines += @($stage.Problems)
    $failure = "verification failed ($($stage.Problems.Count) problems)"
  }
  if ($stage.Status -eq 'unverified') { $failure = "$($stage.Missing)/node_modules is missing (npm ci)" }
  if ($stage.Status -eq 'locked') { $failure = "the verification lock was held for $($lockWait.TotalSeconds) seconds" }
  $tree = if ($stage.Tree) { $stage.Tree } else { Get-TreeId -Repo $Repo -Area $Area }
  [pscustomobject]@{ Lines = $lines; Failure = $failure; Tree = $tree }
}
