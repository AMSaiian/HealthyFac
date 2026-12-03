#Requires -Version 7
# Deterministic check of the foreground hook of the executor (executor-run-foreground.ps1): a background run-area.ps1 or
# run-tests.ps1 command is denied with its reason; a foreground run and a background dotnet build pass without output.
# Covers: .claude/hooks/executor-run-foreground.ps1, .claude/tests/test-helpers.ps1

Describe 'executor-run-foreground.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    $script:Repo = New-TestRepo 'run-foreground'

    function Invoke-RunHook([string] $Command, [bool] $IsBackground) {
      Invoke-Hook $script:Repo 's1' $script:HooksDir 'executor-run-foreground.ps1' -Fields @{
        hook_event_name = 'PreToolUse'; tool_name = 'Bash'; tool_input = @{ command = $Command; run_in_background = $IsBackground } }
    }
  }

  Context 'Executor run in the foreground' {
    BeforeAll {
      $script:DenyText = 'Run run-area.ps1 and run-tests.ps1 in the foreground with timeout 600000'
      $script:AreaBackground = Invoke-RunHook 'pwsh .claude/run-area.ps1 -Area backend' $true
      $script:TestsBackground = Invoke-RunHook 'pwsh .claude/run-tests.ps1 -Area backend -Changed' $true
      $script:AreaForeground = Invoke-RunHook 'pwsh .claude/run-area.ps1 -Area backend' $false
      $script:BuildBackground = Invoke-RunHook 'dotnet build backend/HealthyFac.slnx' $true
    }
    It 'A background run-area.ps1 command is denied with its reason' {
      $script:AreaBackground.ExitCode | Should-Be 0
      $script:AreaBackground.Output.Contains('"permissionDecision":"deny"') | Should-BeTrue
      $script:AreaBackground.Output.Contains($script:DenyText) | Should-BeTrue
    }
    It 'A background run-tests.ps1 command is denied' {
      $script:TestsBackground.ExitCode | Should-Be 0
      $script:TestsBackground.Output.Contains('"permissionDecision":"deny"') | Should-BeTrue
    }
    It 'A foreground run-area.ps1 command passes without output' {
      $script:AreaForeground.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:AreaForeground.Output
    }
    It 'A background dotnet build passes without output' {
      $script:BuildBackground.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:BuildBackground.Output
    }
  }
}
