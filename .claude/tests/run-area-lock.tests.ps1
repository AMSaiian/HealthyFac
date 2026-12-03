#Requires -Version 7
# Deterministic check of the run lock of run-area.ps1. It builds throw-away git repositories and runs the real script with
# fake dotnet, npm, and npx commands.
#
# Cases:
# - The lock of a passed and of a failed run is gone; a run holds its lock file open, so no other process can delete it.
# - A run while another run holds the lock file open fails at once, names the holder, and leaves the lock.
# - A lock file that no run holds open (a dead process ID, an empty file) is stale: it does not block.
# Covers: .claude/run-area.ps1, .claude/hooks/checkout-helpers.ps1, .claude/format-changed.ps1, .claude/tree-id.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/run-helpers.ps1, .claude/hooks/area-verification.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'run-area.ps1 lock' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'the lock of a finished run' {
    BeforeAll {
      $areaRepo = New-AreaRepo 'ra-backend'
      $null = Invoke-Area $ScriptsDir $areaRepo 'backend'
      $script:PassedLockExists = Test-Path (Get-RunLockPath $areaRepo 'backend')
      $unitFailRepo = New-AreaRepo 'ra-lock-fail'
      $null = Invoke-Area $ScriptsDir $unitFailRepo 'backend' @{ FAKE_UNIT_FAIL = '1' }
      $script:FailedLockExists = Test-Path (Get-RunLockPath $unitFailRepo 'backend')
      $probeRepo = New-AreaRepo 'ra-lock-probe'
      $script:ProbeRun = Invoke-Area $ScriptsDir $probeRepo 'backend' @{ FAKE_PROBE_LOCK = (Get-RunLockPath $probeRepo 'backend') }
    }
    It 'the lock of a passed run is gone' { $script:PassedLockExists | Should-BeFalse }
    It 'the lock of a failed run is gone' { $script:FailedLockExists | Should-BeFalse }
    It 'a run holds its lock file open, so no other process can delete it while the run lives' {
      $script:ProbeRun.Exit | Should-Be 0
      $script:ProbeRun.Log | Should-ContainCollection 'lock delete blocked'
      $script:ProbeRun.Log | Should-NotContainCollection 'lock delete worked'
    }
  }

  Context 'a lock that another run holds open' {
    BeforeAll {
      $liveRepo = New-AreaRepo 'ra-lock-live'
      $holder = Start-Process pwsh -ArgumentList '-NoProfile', '-Command', 'Start-Sleep -Seconds 120' -PassThru
      $script:HolderId = $holder.Id
      $liveLock = Get-RunLockPath $liveRepo 'backend'
      New-Item -ItemType Directory -Force (Split-Path $liveLock) | Out-Null
      $liveStream = [IO.File]::Open($liveLock, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
      try {
        $liveBytes = [Text.Encoding]::ASCII.GetBytes("$($holder.Id)")
        $liveStream.Write($liveBytes, 0, $liveBytes.Length)
        $liveStream.Flush()
        $script:LiveRun = Invoke-Area $ScriptsDir $liveRepo 'backend'
      } finally {
        $liveStream.Dispose()
        Stop-Process -Id $holder.Id -Force -ErrorAction SilentlyContinue
      }
      $script:LiveLockExists = Test-Path $liveLock

      $deadProcess = Start-Process pwsh -ArgumentList '-NoProfile', '-Command', 'exit 0' -PassThru
      $deadProcess.WaitForExit()
      $staleOpenRepo = New-AreaRepo 'ra-lock-stale-open'
      $staleOpenLock = Get-RunLockPath $staleOpenRepo 'backend'
      New-Item -ItemType Directory -Force (Split-Path $staleOpenLock) | Out-Null
      $staleOpenStream = [IO.File]::Open($staleOpenLock, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
      try {
        $staleOpenBytes = [Text.Encoding]::ASCII.GetBytes("$($deadProcess.Id)")
        $staleOpenStream.Write($staleOpenBytes, 0, $staleOpenBytes.Length)
        $staleOpenStream.Flush()
        $script:StaleOpenRun = Invoke-Area $ScriptsDir $staleOpenRepo 'backend'
      } finally {
        $staleOpenStream.Dispose()
      }
      $script:StaleOpenLockExists = Test-Path $staleOpenLock

      $openRepo = New-AreaRepo 'ra-lock-open'
      $openLock = Get-RunLockPath $openRepo 'backend'
      New-Item -ItemType Directory -Force (Split-Path $openLock) | Out-Null
      $openStream = [IO.File]::Open($openLock, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
      try {
        $script:OpenRun = Invoke-Area $ScriptsDir $openRepo 'backend'
      } finally {
        $openStream.Dispose()
      }
      $script:OpenLockExists = Test-Path $openLock

      $deadRepo = New-AreaRepo 'ra-lock-dead'
      $deadLock = Get-RunLockPath $deadRepo 'backend'
      New-Item -ItemType Directory -Force (Split-Path $deadLock) | Out-Null
      Set-Content $deadLock "$($deadProcess.Id)"
      $script:DeadRun = Invoke-Area $ScriptsDir $deadRepo 'backend'
      $script:DeadLockExists = Test-Path $deadLock

      $emptyRepo = New-AreaRepo 'ra-lock-empty'
      $emptyLock = Get-RunLockPath $emptyRepo 'backend'
      New-Item -ItemType Directory -Force (Split-Path $emptyLock) | Out-Null
      Set-Content $emptyLock ''
      $script:EmptyRun = Invoke-Area $ScriptsDir $emptyRepo 'backend'
      $script:EmptyLockExists = Test-Path $emptyLock
    }
    It 'a run while another run holds the lock file open fails at once, names the holder, and leaves the lock' {
      $script:LiveRun.Exit | Should-Be 1
      $script:LiveRun.Last | Should-Be "RUN FAILED backend: another run of backend is active (pid $($script:HolderId))"
      $script:LiveLockExists | Should-BeTrue
      $script:LiveRun.Log | Should-NotContainCollection 'dotnet build'
    }
    It 'a lock file that no run holds open is stale: it does not block and is gone after the run' {
      $script:DeadRun.Exit | Should-Be 0
      $script:DeadRun.Last | Should-BeLikeString 'Full run backend:*'
      $script:DeadLockExists | Should-BeFalse
    }
    It 'an empty lock file that no run holds open does not block' {
      $script:EmptyRun.Exit | Should-Be 0
      $script:EmptyRun.Last | Should-BeLikeString 'Full run backend:*'
      $script:EmptyLockExists | Should-BeFalse
    }
    It 'a lock with the ID of a dead process that another run holds open is left alone and the run fails' {
      $script:StaleOpenRun.Exit | Should-Be 1
      $script:StaleOpenRun.Last | Should-BeLikeString 'RUN FAILED backend: another run of backend is active*'
      $script:StaleOpenLockExists | Should-BeTrue
      $script:StaleOpenRun.Log | Should-NotContainCollection 'dotnet build'
    }
    It 'a run while another run holds the lock file open with an exclusive create fails at once and leaves the lock' {
      $script:OpenRun.Exit | Should-Be 1
      $script:OpenRun.Last | Should-BeLikeString 'RUN FAILED backend: another run of backend is active*'
      $script:OpenLockExists | Should-BeTrue
      $script:OpenRun.Log | Should-NotContainCollection 'dotnet build'
    }
  }

  Context 'the verification lock' {
    BeforeAll {
      $heldRepo = New-AreaRepo 'ra-verify-lock'
      $holder = Start-MutexHolder $heldRepo 'backend'
      try {
        $script:HeldRun = Invoke-Area $ScriptsDir $heldRepo 'backend' @{} @('-LockWaitSeconds', '1')
      } finally { Stop-MutexHolder $holder }
      $script:HeldResult = Read-StoredResult $heldRepo 'backend' 'full'
    }
    It '-LockWaitSeconds 1 while another process holds the backend mutex ends with the verification lock line' {
      $script:HeldRun.Exit | Should-Be 1
      $script:HeldRun.Last | Should-Be 'RUN FAILED backend: the verification lock was held for 1 seconds'
      $script:HeldRun.Log | Should-NotContainCollection 'dotnet build'
      $script:HeldResult.status | Should-Be 'fail'
    }
  }
}
