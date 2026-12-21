#Requires -Version 7
# Deterministic checks of the pure functions of the verify slots (scripts/verify-slots.psm1). No container starts.
#
# Cases:
# - Slot values: project, domain, ports, and image prefix of a slot.
# - Projects: the lines of `docker ps` become the slot list; the old project and the dev project are ignored; paths
#   compare without case and with / or \ treated the same.
# - Slot range: a slot outside the range fails with the range message.
# - Slot choice: own slot, lowest free slot, a gap, all slots taken, -Slot free / own / foreign, down with no slot.
# - Lock files and stale locks: the first claim wins, a claim of the same root counts, a lock owner wins over a container
#   owner, an empty lock file is never stale.
# - Env file: the worktree .env, the main checkout .env, or none.
# - Seed sign-in: the supervisor email, the worker email, and the password of a company.json.
# - Telemetry switch: the compose calls of up with and without -Telemetry, and the usage error of the other commands.
# Run:  pwsh .claude/tests/run-pester.ps1 scripts/tests/verify-slots.tests.ps1
# Covers: scripts/verify-slots.psm1, scripts/verify-stack.ps1, .claude/tests/test-helpers.ps1

BeforeDiscovery {
  $repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
  Import-Module (Join-Path $repoRoot 'scripts\verify-slots.psm1') -Force
  $script:MaxSlot = (Get-VerifySlotNumbers | Measure-Object -Maximum).Maximum
  $script:BadSlots = 0, ($script:MaxSlot + 1) | ForEach-Object { @{ Bad = $_ } }
  $script:MaxSlotCase = @(@{ Max = $script:MaxSlot })
  $script:OtherCommands = 'status', 'stop', 'reset', 'down' | ForEach-Object { @{ Other = $_ } }
}

Describe 'verify-slots.psm1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../.claude/tests/test-helpers.ps1')
    $script:Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
    Import-Module (Join-Path $script:Repo 'scripts\verify-slots.psm1') -Force

    function Get-Failure([scriptblock] $Action) {
      try { & $Action | Out-Null } catch { return $_.Exception.Message }
      return $null
    }

    function New-Project([int] $Slot, [string] $Dir) { [pscustomobject]@{ Slot = $Slot; WorkingDir = $Dir } }

    $script:Mine = 'D:\Repo'
    $script:Other = 'D:\Other'
    $script:Max = (Get-VerifySlotNumbers | Measure-Object -Maximum).Maximum
  }

  Context 'Slot values' {
    BeforeAll {
      $script:V = Get-VerifySlotValues -Slot 3
    }
    It 'slot 3 project' { $script:V.Project | Should-Be 'healthyfac-verify-3' }
    It 'slot 3 domain' { $script:V.Domain | Should-Be 's3.hfverify.test' }
    It 'slot 3 gateway port is 9443 + 3' { $script:V.GatewayPort | Should-Be 9446 }
    It 'slot 3 mailpit port is 8026 + 3' { $script:V.MailpitPort | Should-Be 8029 }
    It 'slot 3 grafana port is 3000 + 3' { $script:V.GrafanaPort | Should-Be 3003 }
    It 'slot 3 rabbitmq port is 15672 + 3' { $script:V.RabbitMqUiPort | Should-Be 15675 }
    It 'slot 3 keycloak port is 8180 + 3' { $script:V.KeycloakPort | Should-Be 8183 }
    It 'slot 3 simulator port is 8200 + 3' { $script:V.SimulatorPort | Should-Be 8203 }
    It 'slot 3 image prefix' { $script:V.ImagePrefix | Should-Be 'healthyfac-verify-3' }
  }

  Context 'Projects' {
    BeforeAll {
      $lines = @(
        'healthyfac-verify-2|d:/repo/',
        'healthyfac-verify-2|d:/repo/',
        'healthyfac|D:\Dev',
        'healthyfac-verify|D:\Old',
        'healthyfac-verify-9|D:\Far',
        'healthyfac-verify-10|D:\Far10',
        'healthyfac-verify-1|D:\Other',
        ''
      )
      $script:Projects = @(ConvertTo-VerifyProjects -Lines $lines)
    }
    It 'the old project, the dev project, an out-of-range slot, and blanks are ignored' {
      $script:Projects.Count | Should-Be 2
    }
    It 'the working dir is kept' {
      ($script:Projects | Where-Object Slot -eq 2).WorkingDir | Should-Be 'd:/repo/'
    }
  }

  Context 'Slot range' {
    BeforeAll {
      $script:Failures = @{}
      foreach ($bad in 0, ($script:Max + 1)) {
        $script:Failures[$bad] = @{
          First = Get-Failure { Get-VerifySlotValues -Slot $bad }
          Second = Get-Failure { Select-VerifySlot -Command up -WorkingDir $script:Mine -Projects @() -Slot $bad }
        }
      }
    }
    It 'slot <Bad> fails with the range message' -ForEach $script:BadSlots {
      $script:Failures[$Bad].First | Should-Be "Slot must be from 1 to $($script:Max)."
      $script:Failures[$Bad].Second | Should-Be $script:Failures[$Bad].First
    }
    It 'slot <Max> passes' -ForEach $script:MaxSlotCase {
      (Get-VerifySlotValues -Slot $Max).Slot | Should-Be $Max
      (Select-VerifySlot -Command up -WorkingDir $script:Mine -Projects @() -Slot $Max) | Should-Be $Max
    }
  }

  Context 'Slot choice' {
    BeforeAll {
      $mine = $script:Mine
      $other = $script:Other
      $p = @(New-Project 2 'd:/repo/')
      $script:OwnSlot = Select-VerifySlot -Command up -WorkingDir $mine -Projects $p
      $script:Gap = Select-VerifySlot -Command up -WorkingDir $other -Projects $p
      $p = @(New-Project 1 $other)
      $script:NoProject = Select-VerifySlot -Command up -WorkingDir $mine -Projects @()
      $script:LowestFree = Select-VerifySlot -Command up -WorkingDir $mine -Projects $p
      $all = Get-VerifySlotNumbers | ForEach-Object { New-Project $_ "D:\Wt$_" }
      $script:AllTaken = Get-Failure { Select-VerifySlot -Command up -WorkingDir $mine -Projects $all }
      $script:SlotFree = Select-VerifySlot -Command up -WorkingDir $mine -Projects $p -Slot 3
      $p = @(New-Project 3 'd:/repo')
      $script:SlotOwn = Select-VerifySlot -Command down -WorkingDir $mine -Projects $p -Slot 3
      $p = @(New-Project 3 $other)
      $script:ForeignUp = Get-Failure { Select-VerifySlot -Command up -WorkingDir $mine -Projects $p -Slot 3 }
      $script:ForeignDown = Get-Failure { Select-VerifySlot -Command down -WorkingDir $mine -Projects $p -Slot 3 }
      $script:ForeignStatus = Get-Failure { Select-VerifySlot -Command status -WorkingDir $mine -Projects $p -Slot 3 }
      $script:DownNoOwn = Select-VerifySlot -Command down -WorkingDir $mine -Projects $p
      $script:StatusNoOwn = Select-VerifySlot -Command status -WorkingDir $mine -Projects $p
      $script:DownFree = Select-VerifySlot -Command down -WorkingDir $mine -Projects @() -Slot 2
    }
    It 'own slot reused (path forms D:\Repo and d:/repo/)' { $script:OwnSlot | Should-Be 2 }
    It 'a gap: slot 1 free, slot 2 taken gives slot 1' { $script:Gap | Should-Be 1 }
    It 'no project gives slot 1' { $script:NoProject | Should-Be 1 }
    It 'lowest free slot after slot 1' { $script:LowestFree | Should-Be 2 }
    It 'all slots taken: the error lists the owners' {
      $script:AllTaken | Should-MatchString 'D:\\Wt1'
      $script:AllTaken | Should-MatchString 'D:\\Wt4'
    }
    It '-Slot free' { $script:SlotFree | Should-Be 3 }
    It '-Slot own' { $script:SlotOwn | Should-Be 3 }
    It '-Slot foreign fails for up and names the owner' { $script:ForeignUp | Should-MatchString 'D:\\Other' }
    It '-Slot foreign fails for down' { $script:ForeignDown | Should-NotBeNull }
    It '-Slot foreign fails for status' { $script:ForeignStatus | Should-NotBeNull }
    It 'down with no own slot returns $null' { Should-BeNull -Actual $script:DownNoOwn }
    It 'status with no own slot returns $null' { Should-BeNull -Actual $script:StatusNoOwn }
    It 'down -Slot free returns $null' { Should-BeNull -Actual $script:DownFree }
  }

  Context 'Lock files' {
    BeforeAll {
      $mine = $script:Mine
      $other = $script:Other
      $lockFolder = Join-Path $TestDrive "hf-locks-$([guid]::NewGuid().ToString('N'))"
      $script:NoLocks = Get-VerifySlotLocks -LockFolder $lockFolder
      $script:FirstClaim = Request-VerifySlotLock -LockFolder $lockFolder -Slot 1 -WorktreeRoot $mine
      $script:OtherClaim = Request-VerifySlotLock -LockFolder $lockFolder -Slot 1 -WorktreeRoot $other
      $script:SameClaim = Request-VerifySlotLock -LockFolder $lockFolder -Slot 1 -WorktreeRoot 'd:/repo/'
      $script:Locks = @(Get-VerifySlotLocks -LockFolder $lockFolder)
      $owners = @(Merge-VerifyOwners -Locks $script:Locks -Projects @())
      $script:OtherChoice = Select-VerifySlot -Command up -WorkingDir $other -Projects $owners
      $script:OwnerChoice = Select-VerifySlot -Command up -WorkingDir $mine -Projects $owners
      $script:Merged = @(Merge-VerifyOwners -Locks $script:Locks -Projects @(New-Project 1 $other))
      Set-Content -LiteralPath (Join-Path $lockFolder 'slot2.lock') -Value '' -NoNewline
      $script:EmptyStale = Get-StaleVerifySlotLocks -Locks @(Get-VerifySlotLocks -LockFolder $lockFolder | Where-Object Slot -eq 2) -Projects @() -FolderExists { param($d) $false }
    }
    It 'no lock folder gives no locks' { Should-BeNull -Actual $script:NoLocks }
    It 'the first claim of slot 1 wins' { $script:FirstClaim | Should-Be $true }
    It 'a claim of slot 1 from another root fails' { $script:OtherClaim | Should-Be $false }
    It 'a claim from the same root counts as claimed' { $script:SameClaim | Should-Be $true }
    It 'the lock file holds the first root' {
      $script:Locks.Count | Should-Be 1
      $script:Locks[0].Slot | Should-Be 1
      $script:Locks[0].WorkingDir | Should-Be $script:Mine
    }
    It 'the choice with a lock of another root on slot 1 gives slot 2' { $script:OtherChoice | Should-Be 2 }
    It 'the lock owner reuses its slot' { $script:OwnerChoice | Should-Be 1 }
    It 'a lock owner wins over a container owner' {
      $script:Merged.Count | Should-Be 1
      $script:Merged[0].WorkingDir | Should-Be $script:Mine
    }
    It 'an empty lock file is never stale' { Should-BeNull -Actual $script:EmptyStale }
  }

  Context 'Stale locks' {
    BeforeAll {
      $lockA = [pscustomobject]@{ Slot = 1; WorkingDir = 'D:\Gone'; Path = 'a' }
      $lockB = [pscustomobject]@{ Slot = 2; WorkingDir = 'D:\Here'; Path = 'b' }
      $lockC = [pscustomobject]@{ Slot = 3; WorkingDir = 'D:\Gone3'; Path = 'c' }
      $exists = { param($d) $d -eq 'D:\Here' }
      $script:Stale = @(Get-StaleVerifySlotLocks -Locks @($lockA, $lockB, $lockC) -Projects @(New-Project 3 'D:\Gone3') -FolderExists $exists)
    }
    It 'a lock with a missing folder and no container is stale; a lock with a container or an existing folder is kept' {
      $script:Stale.Count | Should-Be 1
      $script:Stale[0].Slot | Should-Be 1
    }
  }

  Context 'Env file' {
    BeforeAll {
      $main = 'D:\Main'
      $tree = 'D:\Tree'
      $both = { param($path) $true }
      $none = { param($path) $false }
      $onlyMain = { param($path) $path -like 'D:\Main*' }
      $script:TreeWins = Resolve-VerifyEnvFile -WorktreeRoot $tree -MainRoot $main -Exists $both
      $script:Fallback = Resolve-VerifyEnvFile -WorktreeRoot $tree -MainRoot $main -Exists $onlyMain
      $script:NoEnv = Get-Failure { Resolve-VerifyEnvFile -WorktreeRoot $tree -MainRoot $main -Exists $none }
    }
    It 'the worktree .env wins' { $script:TreeWins | Should-Be 'D:\Tree\.env' }
    It 'fallback to the main checkout .env' { $script:Fallback | Should-Be 'D:\Main\.env' }
    It 'no .env: the error names both paths' {
      $script:NoEnv | Should-MatchString 'D:\\Tree\\\.env'
      $script:NoEnv | Should-MatchString 'D:\\Main\\\.env'
    }
  }

  Context 'Seed sign-in' {
    BeforeAll {
      $signInDir = Join-Path $TestDrive ('verify-sign-in-' + [guid]::NewGuid().ToString('N'))
      New-Item -ItemType Directory -Path $signInDir | Out-Null
      $signInFile = Join-Path $signInDir 'company.json'
      Set-Content -Path $signInFile -Value '{ "password": "Test-Password-1!", "people": [ { "key": "nadiia", "email": "sup@test.example", "role": "supervisor" }, { "key": "andrii", "email": "work@test.example", "role": "worker" } ] }'
      $script:SignIn = Get-SeedSignIn -Path $signInFile
      $script:MissingPath = Join-Path $signInDir 'missing.json'
      $script:MissingMessage = Get-Failure { Get-SeedSignIn -Path $script:MissingPath }
      $script:Committed = Get-SeedSignIn -Path (Join-Path $script:Repo 'backend\seed\demo\company.json')
    }
    It 'the sign-in reader returns the supervisor email (nadiia)' { $script:SignIn.SupervisorEmail | Should-Be 'sup@test.example' }
    It 'the sign-in reader returns the worker email (andrii)' { $script:SignIn.WorkerEmail | Should-Be 'work@test.example' }
    It 'the sign-in reader returns the password' { $script:SignIn.Password | Should-Be 'Test-Password-1!' }
    It 'a missing company.json fails with its path' { $script:MissingMessage | Should-BeLikeString "*$($script:MissingPath)*" }
    It 'the sign-in reader reads the committed company.json' {
      $script:Committed.SupervisorEmail | Should-BeTruthy
      $script:Committed.WorkerEmail | Should-BeTruthy
      $script:Committed.Password | Should-BeTruthy
    }
  }

  Context 'Telemetry switch' {
    BeforeAll {
      $script:WithTelemetry = @(Get-VerifyUpComposeCalls -Telemetry)
      $script:WithoutTelemetry = @(Get-VerifyUpComposeCalls)
      $script:UpUsage = Get-VerifyTelemetryUsageError -Command 'up' -IsTelemetry $true
      $script:StopUsage = Get-VerifyTelemetryUsageError -Command 'stop' -IsTelemetry $false
      $script:Usage = @{}
      foreach ($other in 'status', 'stop', 'reset', 'down') {
        $script:Usage[$other] = Get-VerifyTelemetryUsageError -Command $other -IsTelemetry $true
      }
      $script:ScriptOutput = & pwsh -NoProfile -File (Join-Path $script:Repo 'scripts\verify-stack.ps1') stop -Telemetry 2>&1
      $script:ScriptExit = $LASTEXITCODE
    }
    It '-Telemetry gives 2 compose calls' { $script:WithTelemetry.Count | Should-Be 2 }
    It '-Telemetry runs the seeder with --telemetry first' { ($script:WithTelemetry[0] -join ' ') | Should-Be 'run --rm --build seeder --telemetry' }
    It '-Telemetry then starts the stack with up -d --build' { ($script:WithTelemetry[1] -join ' ') | Should-Be 'up -d --build' }
    It 'without -Telemetry the only compose call is up -d --build' {
      $script:WithoutTelemetry.Count | Should-Be 1
      ($script:WithoutTelemetry[0] -join ' ') | Should-Be 'up -d --build'
    }
    It 'without -Telemetry no seeder run' {
      @($script:WithoutTelemetry | Where-Object { $_ -contains 'seeder' }).Count | Should-Be 0
    }
    It '-Telemetry with up has no usage error' { Should-BeNull -Actual $script:UpUsage }
    It 'stop without -Telemetry has no usage error' { Should-BeNull -Actual $script:StopUsage }
    It '-Telemetry with <Other> gives the usage message' -ForEach $script:OtherCommands {
      $script:Usage[$Other] | Should-MatchString 'only with up'
    }
    It 'verify-stack.ps1 stop -Telemetry fails with the usage message' {
      $script:ScriptExit | Should-NotBe 0
      ($script:ScriptOutput -join ' ') | Should-MatchString 'only with up'
    }
  }
}
