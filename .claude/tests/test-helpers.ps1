# Shared helpers of the Pester test files. A test file dot-sources this file in its first BeforeAll.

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
