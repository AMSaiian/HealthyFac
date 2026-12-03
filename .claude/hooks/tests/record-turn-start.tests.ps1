#Requires -Version 7
# Deterministic check of the turn start (record-turn-start.ps1) and the turn tree of the Stop hook.
#
# Cases:
# - Turn tree of non-ASCII paths: an edit of an untracked file with a non-ASCII name changes the turn tree ID, and the
#   Stop hook cleans that file.
# - Stale turn trees: a turn tree file older than 1 day goes at the start of a turn; a younger one and the new one stay.
# Covers: .claude/hooks/record-turn-start.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/verify-changed.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'record-turn-start.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    . (Join-Path $script:HooksDir 'checkout-helpers.ps1')
    Install-FakeTools $TestDrive
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Turn tree of non-ASCII paths' {
    BeforeAll {
      $repo = New-TestRepo 'turn-tree-ascii'
      $odd = Join-Path $repo "backend/App/$([char]0x00DC)ber.cs"
      [IO.File]::WriteAllText($odd, 'namespace Test; public class Uber { }')
      $script:TreeBefore = Get-TreeId -Repo $repo
      [IO.File]::WriteAllText($odd, 'namespace Test; public class Uber { public int X; }')
      $script:TreeAfter = Get-TreeId -Repo $repo
      [void](Invoke-Hook $repo 's1')
      $script:IsCleaned = Test-Cleaned $repo "$([char]0x00DC)ber"
    }
    It 'An edit of an untracked file with a non-ASCII name changes the turn tree ID' {
      $script:TreeBefore | Should-MatchString '^[0-9a-f]{40}$'
      $script:TreeAfter | Should-NotBe $script:TreeBefore
    }
    It 'The Stop hook cleans an edited file with a non-ASCII name' {
      $script:IsCleaned | Should-BeTrue
    }
  }

  Context 'Stale turn trees' {
    BeforeAll {
      $repo = New-TestRepo 'stale-turns'
      $script:TurnOld = Get-TurnTreePath $repo 'ended-session'
      $script:TurnRecent = Get-TurnTreePath $repo 'recent-session'
      New-Item -ItemType Directory -Force (Split-Path $script:TurnOld) | Out-Null
      foreach ($path in $script:TurnOld, $script:TurnRecent) { Set-Content $path 'x' }
      (Get-Item $script:TurnOld).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-2)
      (Get-Item $script:TurnRecent).LastWriteTimeUtc = [DateTime]::UtcNow.AddHours(-23)
      [void](Invoke-Hook $repo 'new-session' $script:HooksDir 'record-turn-start.ps1')
      $script:NewTurn = Get-TurnTreePath $repo 'new-session'
    }
    It 'A turn tree file older than 1 day is deleted at the start of a turn' {
      (Test-Path $script:TurnOld) | Should-BeFalse
    }
    It 'A younger turn tree file and the new one stay' {
      (Test-Path $script:TurnRecent) | Should-BeTrue
      (Test-Path $script:NewTurn) | Should-BeTrue
    }
  }
}
