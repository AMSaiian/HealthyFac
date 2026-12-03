#Requires -Version 7
# Deterministic check of the cleanup script (cleanup-changed.ps1): the private copy of the solution, the lost update, the
# deleted file, the guard, and the lock. It builds throw-away git repositories and uses a fake `jb` that appends
# "// CLEANED" to every file it is asked to clean.
#
# Cases:
# - Short private copy: the copy lives under cs/ of the git common directory, so its path holds no worktree name. With the
#   old copy path in a copy of the script, the path holds the worktree name (proof).
# - Lost update: a file that another writer changes during the cleanup keeps that content.
# - Deleted file: a file deleted during the cleanup is not created again.
# - Proof: the same two cases with the guard switched off in a copy of the script.
# - Skipped cleanup: a failed restore of the private copy prints a "Cleanup skipped" line and cleans nothing.
# - Lock: two cleanups of one checkout run one after the other; cleanups of two checkouts run at the same time.
#   The cases compare the order of logged events, never durations.
# Covers: .claude/hooks/cleanup-changed.ps1, .claude/hooks/command-line-batches.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/checkout-helpers.ps1

Describe 'cleanup-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive
    $script:Cleanup = Join-Path $script:HooksDir 'cleanup-changed.ps1'

    # Runs the cleanup with the given environment variables and removes them again, also when the call throws.
    function Invoke-CleanupWithEnvironment([hashtable] $Variables, [string] $Script, [string] $Repo, [string[]] $Files) {
      try {
        foreach ($name in $Variables.Keys) { Set-Item "Env:$name" $Variables[$name] }
        Invoke-Cleanup $Script $Repo $Files
      } finally {
        foreach ($name in $Variables.Keys) { Remove-Item "Env:$name" -ErrorAction SilentlyContinue }
      }
    }

    $main = New-TestRepo 'short-main'
    $script:LongName = 'adjust-action-store-to-introduce-correct-return-actions'
    $script:LongFeature = Join-Path $TestDrive $script:LongName
    git -C $main worktree add -q $script:LongFeature -b feature/long 2>&1 | Out-Null
    Add-Content (Join-Path $script:LongFeature 'backend/App/A.cs') '// edited in the worktree'
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Short private copy' {
    BeforeAll {
      $commonDir = (git -C $script:LongFeature rev-parse --path-format=absolute --git-common-dir)
      Invoke-CleanupWithEnvironment @{ FAKE_JB_SOLUTION_LOG = Join-Path $TestDrive 'solution-short.log' } $script:Cleanup $script:LongFeature @('backend/App/A.cs')
      $script:CopyPath = [IO.Path]::GetFullPath((Get-Content (Join-Path $TestDrive 'solution-short.log') | Select-Object -First 1))
      $script:CommonCs = [IO.Path]::GetFullPath((Join-Path $commonDir 'cs'))
    }
    It 'The cleanup copy lives under cs/ of the git common directory' {
      $script:CopyPath.StartsWith($script:CommonCs, [StringComparison]::OrdinalIgnoreCase) | Should-BeTrue
    }
    It 'The path of the cleanup copy does not hold the worktree name' {
      $script:CopyPath.Contains($script:LongName) | Should-BeFalse
    }
    It 'A file of the long-named worktree is cleaned' {
      (Test-Cleaned $script:LongFeature 'A') | Should-BeTrue
    }
  }

  Context 'Proof: the copy under the old git path holds the worktree name' {
    BeforeAll {
      $oldPathDir = New-ModifiedHooks 'old-copy-path' 'cleanup-changed.ps1' `
        '--git-common-dir) ''cs''' '--git-path claude-cleanup-shadow) ''x'''
      Invoke-CleanupWithEnvironment @{ FAKE_JB_SOLUTION_LOG = Join-Path $TestDrive 'solution-old.log' } (Join-Path $oldPathDir 'cleanup-changed.ps1') $script:LongFeature @('backend/App/A.cs')
      $script:OldPath = Get-Content (Join-Path $TestDrive 'solution-old.log') | Select-Object -First 1
    }
    It 'Proof: with the old copy path, the path holds the worktree name' {
      $script:OldPath.Contains($script:LongName) | Should-BeTrue
    }
  }

  Context 'Lost update' {
    BeforeAll {
      $repo = New-TestRepo 'lost'
      $live = Join-Path $repo 'backend/App/A.cs'
      Invoke-CleanupWithEnvironment @{ FAKE_JB_TOUCH = $live } $script:Cleanup $repo @('backend/App/A.cs', 'backend/App/B.cs')
      $script:LiveText = (Get-Content $live -Raw).Trim()
      $script:IsOtherCleaned = Test-Cleaned $repo 'B'
    }
    It 'A file changed during the cleanup keeps the other writer content' {
      $script:LiveText | Should-Be '// OTHER WRITER'
    }
    It 'The other file of the same run is still cleaned' {
      $script:IsOtherCleaned | Should-BeTrue
    }
  }

  Context 'Deleted file' {
    BeforeAll {
      $repo = New-TestRepo 'deleted'
      $live = Join-Path $repo 'backend/App/A.cs'
      Invoke-CleanupWithEnvironment @{ FAKE_JB_DELETE = $live } $script:Cleanup $repo @('backend/App/A.cs')
      $script:Exists = Test-Path $live
    }
    It 'A file deleted during the cleanup is not created again' {
      $script:Exists | Should-BeFalse
    }
  }

  Context 'Proof: the same cases with the guard switched off' {
    BeforeAll {
      $unguardedDir = New-ModifiedHooks 'unguarded' 'cleanup-changed.ps1' `
        'if ($copied[$target] -ne $before[$target] -or (Get-FileHashText $live) -ne $before[$target]) {' 'if ($false) {'
      $unguarded = Join-Path $unguardedDir 'cleanup-changed.ps1'
      $text = (Get-Content $unguarded -Raw).Replace('if (-not (Test-Path -LiteralPath $live)) {', 'if ($false) {')
      Set-Content $unguarded $text
      $repo = New-TestRepo 'proof-lost'
      $live = Join-Path $repo 'backend/App/A.cs'
      Invoke-CleanupWithEnvironment @{ FAKE_JB_TOUCH = $live } $unguarded $repo @('backend/App/A.cs')
      $script:ProofLiveText = (Get-Content $live -Raw).Trim()
      $repo = New-TestRepo 'proof-deleted'
      $live = Join-Path $repo 'backend/App/A.cs'
      Invoke-CleanupWithEnvironment @{ FAKE_JB_DELETE = $live } $unguarded $repo @('backend/App/A.cs')
      $script:ProofExists = Test-Path $live
    }
    It 'Proof: without the guard, the cleanup overwrites the other writer content' {
      $script:ProofLiveText | Should-NotBe '// OTHER WRITER'
    }
    It 'Proof: without the guard, the cleanup creates the deleted file again' {
      $script:ProofExists | Should-BeTrue
    }
  }

  Context 'Skipped cleanup is reported' {
    BeforeAll {
      $repo = New-TestRepo 'restore-fails'
      Set-Content (Join-Path $repo 'backend/App/App.csproj') '<Project><this is not xml'
      $script:Output = (& pwsh -NoProfile -Command "& '$($script:Cleanup)' -Files 'backend/App/A.cs' -Repo '$repo'" 2>&1) -join "`n"
      $script:IsCleaned = Test-Cleaned $repo 'A'
    }
    It 'A failed restore of the private copy prints a "Cleanup skipped" line' {
      $script:Output | Should-MatchString 'Cleanup skipped: dotnet restore'
    }
    It 'A failed restore of the private copy cleans no file' {
      $script:IsCleaned | Should-BeFalse
    }
  }

  Context 'Lock' {
    BeforeAll {
      $same = New-TestRepo 'lock-same'
      $script:SameResult = Measure-TwoCleanups $same $same 'backend/App/B.cs'
      $one = New-TestRepo 'lock-one'
      $two = New-TestRepo 'lock-two'
      $script:TwoResult = Measure-TwoCleanups $one $two 'backend/App/A.cs' -WaitForSecondStart
    }
    It 'Two cleanups of one checkout run one after the other' {
      $script:SameResult.Runs | Should-Be 2
      $script:SameResult.IsOverlapping | Should-BeFalse
    }
    It 'Cleanups of two checkouts do not wait for each other' {
      $script:TwoResult.Runs | Should-Be 2
      $script:TwoResult.IsOverlapping | Should-BeTrue
    }
  }

  Context 'The area mutex' {
    BeforeAll {
      $script:BackendHeld = Measure-CleanupWithHeldMutex (New-TestRepo 'mutex-backend') 'backend'
      $script:FrontendHeld = Measure-CleanupWithHeldMutex (New-TestRepo 'mutex-frontend') 'frontend'
    }
    It 'A cleanup waits while another process holds the backend mutex of the checkout and runs after the release' {
      $script:BackendHeld.Runs | Should-Be 1
      $script:BackendHeld.ReleasedBeforeStart | Should-BeTrue
    }
    It 'A cleanup does not wait while another process holds the frontend mutex of the same checkout' {
      $script:FrontendHeld.Runs | Should-Be 1
      $script:FrontendHeld.ReleasedBeforeStart | Should-BeFalse
    }
  }
}
