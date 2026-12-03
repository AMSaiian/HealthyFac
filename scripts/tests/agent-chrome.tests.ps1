#Requires -Version 7
# Deterministic checks of scripts/agent-chrome.ps1 that start no Chrome and touch no window.
#
# Cases:
# - No HEALTHYFAC_AGENT_CHROME_DIR (missing or empty) in the env file: status, restore, and start exit 1 and name the
#   setting.
# - A folder that no Chrome uses: status and restore exit 1 and name the start command.
# - start with a source profile that does not exist: exit 1, names the folder, and creates no user data folder.
# Red: run it against a copy of agent-chrome.ps1 that always exits 0 to see each case fail.
# Run:  pwsh .claude/tests/run-pester.ps1 scripts/tests/agent-chrome.tests.ps1
# Covers: scripts/agent-chrome.ps1, scripts/verify-slots.psm1, .claude/tests/test-helpers.ps1

BeforeDiscovery {
  $script:NoSetting = foreach ($envLines in @(@('OTHER=1'), @('HEALTHYFAC_AGENT_CHROME_DIR='))) {
    foreach ($command in 'status', 'restore', 'start') {
      @{ Command = $command; EnvLines = $envLines; EnvText = ($envLines -join ' ') }
    }
  }
  $script:Unused = foreach ($command in 'status', 'restore') { @{ Command = $command } }
}

Describe 'agent-chrome.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../.claude/tests/test-helpers.ps1')
    $script:Script = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../agent-chrome.ps1'))

    function Invoke-AgentChrome([string] $Command, [string[]] $EnvLines) {
      $envFile = Join-Path $TestDrive "env-$([Guid]::NewGuid().ToString('N').Substring(0, 6))"
      Set-Content -LiteralPath $envFile $EnvLines
      $result = Invoke-TestScript $script:Script @($Command, '-EnvFile', $envFile)
      [pscustomobject]@{ Text = ($result.Output -join "`n"); Exit = $result.Exit }
    }
  }

  Context 'no folder setting' {
    BeforeAll {
      $script:NoSettingResults = @{}
      foreach ($case in @(
          @{ Command = 'status'; EnvLines = @('OTHER=1') }, @{ Command = 'restore'; EnvLines = @('OTHER=1') },
          @{ Command = 'start'; EnvLines = @('OTHER=1') },
          @{ Command = 'status'; EnvLines = @('HEALTHYFAC_AGENT_CHROME_DIR=') },
          @{ Command = 'restore'; EnvLines = @('HEALTHYFAC_AGENT_CHROME_DIR=') },
          @{ Command = 'start'; EnvLines = @('HEALTHYFAC_AGENT_CHROME_DIR=') })) {
        $script:NoSettingResults["$($case.Command)|$($case.EnvLines -join ' ')"] = Invoke-AgentChrome $case.Command $case.EnvLines
      }
    }
    It '<Command> without a folder setting (''<EnvText>'') exits 1 and names the setting' -ForEach $script:NoSetting {
      $result = $script:NoSettingResults["$Command|$EnvText"]
      $result.Exit | Should-Be 1
      $result.Text | Should-MatchString 'Set HEALTHYFAC_AGENT_CHROME_DIR'
    }
  }

  Context 'a folder that no Chrome uses' {
    BeforeAll {
      $unused = Join-Path $TestDrive 'unused-chrome-data'
      $script:UnusedResults = @{}
      foreach ($command in 'status', 'restore') {
        $script:UnusedResults[$command] = Invoke-AgentChrome $command @("HEALTHYFAC_AGENT_CHROME_DIR=$unused")
      }
    }
    It '<Command> for a folder that no Chrome uses exits 1 and names the start command' -ForEach $script:Unused {
      $result = $script:UnusedResults[$Command]
      $result.Exit | Should-Be 1
      $result.Text | Should-MatchString 'does not run'
      $result.Text | Should-MatchString 'agent-chrome\.ps1 start'
    }
  }

  Context 'start with a source profile that does not exist' {
    BeforeAll {
      $script:Fresh = Join-Path $TestDrive 'fresh-chrome-data'
      $script:Missing = "No Such Profile $([Guid]::NewGuid().ToString('N').Substring(0, 6))"
      $script:StartResult = Invoke-AgentChrome 'start' @("HEALTHYFAC_AGENT_CHROME_DIR=$($script:Fresh)", "HEALTHYFAC_AGENT_CHROME_SOURCE_PROFILE=$($script:Missing)")
    }
    It 'start with a missing source profile exits 1, names it, and creates no folder' {
      $script:StartResult.Exit | Should-Be 1
      $script:StartResult.Text | Should-MatchString ([regex]::Escape($script:Missing))
      (Test-Path $script:Fresh) | Should-BeFalse
    }
  }
}
