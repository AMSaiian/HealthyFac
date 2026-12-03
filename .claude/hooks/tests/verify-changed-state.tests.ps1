#Requires -Version 7
# Deterministic check of the verified state of the Stop hook (verify-changed.ps1): the hook verifies the uncommitted paths
# once for each tree of an area and reads the stored Verification result as its state. It builds throw-away git
# repositories, replaces the JetBrains tool with a fake `jb`, and answers `dotnet build` with a fake that logs its arguments.
#
# Cases:
# - Committed and uncommitted changes: a stop cleans only the uncommitted file.
# - A stop at a tree whose Verification result holds pass starts no cleanup and no build; with the result check switched
#   off in a copy of the hook, the same stop starts the cleanup (proof). A stop after a passing run-tests.ps1 run starts
#   none either.
# - A failing stop exits 2 with the report on stderr; a second stop at the same tree exits 0, prints nothing, and starts no
#   build; a stop with stop_hook_active that still fails reports as one systemMessage and exits 0. A failing SubagentStop
#   of the executor and a Stop of the main session at the same tree: the Stop prints nothing.
# - The notes and the lock skip line: a passing stop writes a cleanup note, and a stop that waits for a held backend
#   mutex writes the skip line, each as one systemMessage (exit 0); a failing stop with a note exits 2 with the note on
#   stderr after the problems and an empty stdout.
# - A stop writes no claude-verify-*.txt file into the git directory.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/run-tests.ps1, .claude/format-changed.ps1, .claude/plan-sections.ps1

Describe 'verify-changed.ps1 state' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow

    # Writes the SARIF file of the hook build (artifacts/claude-verify/obj) with a warning in backend/App/A.cs.
    function Write-WarningSarif([string] $Repo) {
      $folder = Join-Path $Repo 'artifacts/claude-verify/obj/App'
      New-Item -ItemType Directory -Force $folder | Out-Null
      Write-SarifFile (Join-Path $folder 'App.sarif') @(New-SarifResult $Repo 'CS0219' 'warning' 'A.cs' 3)
    }
    # Runs a stop with the given environment variables (and removes them again) and returns the result with BuildCount (the
    # logged build calls of this stop).
    function Invoke-Stop([string] $Repo, [string] $Session, [hashtable] $Environment = @{}, [hashtable] $Fields = @{}, [string] $Hooks = $script:HooksDir) {
      $argsLog = Join-Path $TestDrive "stop-$([Guid]::NewGuid().ToString('N').Substring(0, 8)).log"
      New-Item -ItemType File $argsLog | Out-Null
      try {
        $env:FAKE_ARGS_LOG = $argsLog
        foreach ($key in $Environment.Keys) { Set-Item "Env:$key" $Environment[$key] }
        $result = Invoke-Hook $Repo $Session $Hooks -Fields $Fields
      } finally {
        Remove-Item Env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
        foreach ($key in $Environment.Keys) { Remove-Item "Env:$key" -ErrorAction SilentlyContinue }
      }
      [pscustomobject]@{ ExitCode = $result.ExitCode; Output = $result.Output; Stderr = $result.Stderr; BuildCount = @(Get-Content $argsLog | Where-Object { $_ -like 'dotnet build*' }).Count }
    }
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'committed and uncommitted changes' {
    BeforeAll {
      $repo = New-TestRepo 'state-commit'
      git -C $repo add backend/App/A.cs
      git -C $repo commit -q -m 'a commit after the base'
      $script:CommitStop = Invoke-Stop $repo 's1'
      $script:CommitA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker
      $script:CommitB = Get-MarkCount (Join-Path $repo 'backend/App/B.cs') $script:Marker
    }
    It 'a stop cleans the uncommitted file' { $script:CommitB | Should-Be 1 }
    It 'a stop does not clean the file of a commit after the base' { $script:CommitA | Should-Be 0 }
  }

  Context 'the stored Verification result as the state' {
    BeforeAll {
      $repo = New-TestRepo 'state-tree'
      $script:First = Invoke-Stop $repo 's1'
      $script:Second = Invoke-Stop $repo 's2'
      $script:SecondA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker
      Add-Content (Join-Path $repo 'backend/App/B.cs') '// edited after the clean stop'
      $script:Third = Invoke-Stop $repo 's3'
      $script:ThirdB = Get-MarkCount (Join-Path $repo 'backend/App/B.cs') $script:Marker
      $script:ThirdA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker

      $noCheck = New-ModifiedHooks 'no-result-check' 'verify-changed.ps1' 'if ($isVerified) { continue }' 'if ($false) { continue }'
      $proofRepo = New-TestRepo 'proof-state-tree'
      $null = Invoke-Stop $proofRepo 's1' @{} @{} $noCheck
      $script:ProofSecond = Invoke-Stop $proofRepo 's2' @{} @{} $noCheck
      $script:ProofA = Get-MarkCount (Join-Path $proofRepo 'backend/App/A.cs') $script:Marker

      $gitDir = git -C $repo rev-parse --absolute-git-dir
      $script:StateFiles = @(Get-ChildItem -LiteralPath $gitDir -Filter 'claude-verify-*.txt' -File -ErrorAction SilentlyContinue)
    }
    It 'a first stop cleans and builds once' {
      $script:First.ExitCode | Should-Be 0
      $script:First.BuildCount | Should-Be 1
    }
    It 'a stop at a tree whose Verification result holds pass starts no cleanup and no build' {
      $script:Second.ExitCode | Should-Be 0
      $script:Second.BuildCount | Should-Be 0
      $script:SecondA | Should-Be 1
    }
    It 'a stop after an edit runs the stage again for the uncommitted files' {
      $script:ThirdB | Should-Be 2
      $script:Third.BuildCount | Should-Be 1
    }
    It 'Proof: with the result check switched off, the same stop starts the cleanup again' {
      $script:ProofA | Should-Be 2
      $script:ProofSecond.BuildCount | Should-Be 1
    }
    It 'a stop writes no claude-verify-*.txt file into the git directory' {
      $script:StateFiles.Count | Should-Be 0
    }
  }

  Context 'after a run script' {
    BeforeAll {
      $repo = New-TestRepo 'state-run'
      Set-Content (Join-Path $repo 'test-features.json') (@{ features = @(@{ name = 'Alpha'; backend = @('backend/**'); frontend = @() }) } | ConvertTo-Json -Depth 5)
      git -C $repo add test-features.json
      git -C $repo commit -q -m 'features'
      git -C $repo tag base HEAD~1
      $argsLog = Join-Path $TestDrive 'state-run.log'
      New-Item -ItemType File $argsLog | Out-Null
      try {
        $env:FAKE_ARGS_LOG = $argsLog
        $script:RunOutput = Invoke-Script (Join-Path $PSScriptRoot '../..') 'run-tests.ps1' @('-Area', 'backend', '-Kind', 'unit', '-Changed', '-Repo', $repo, '-Base', 'base')
      } finally { Remove-Item Env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue }
      $script:RunA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker
      $script:RunStop = Invoke-Stop $repo 's1'
      $script:RunStopA = Get-MarkCount (Join-Path $repo 'backend/App/A.cs') $script:Marker
    }
    It 'a passing run-tests.ps1 run cleans the changed file once' {
      $script:RunOutput.Exit | Should-Be 0
      $script:RunA | Should-Be 1
    }
    It 'a stop after that run starts no cleanup and no build' {
      $script:RunStop.ExitCode | Should-Be 0
      $script:RunStop.BuildCount | Should-Be 0
      $script:RunStopA | Should-Be 1
    }
  }

  Context 'the notes and the lock skip line of a stop' {
    BeforeAll {
      $repo = New-TestRepo 'state-note-pass'
      $script:NotePass = Invoke-Stop $repo 's1' @{ FAKE_JB_TOUCH = (Join-Path $repo 'backend/App/A.cs') }

      $repo = New-TestRepo 'state-note-fail'
      Write-WarningSarif $repo
      $script:NoteFail = Invoke-Stop $repo 's1' @{ FAKE_JB_TOUCH = (Join-Path $repo 'backend/App/A.cs') }

      $shortLock = New-ModifiedHooks 'short-lock' 'checkout-helpers.ps1' '[TimeSpan]::FromSeconds(480)' '[TimeSpan]::FromSeconds(1)'
      $repo = New-TestRepo 'state-lock'
      $holder = Start-MutexHolder $repo 'backend'
      try { $script:LockStop = Invoke-Stop $repo 's1' @{} @{} $shortLock }
      finally { Stop-MutexHolder $holder }
    }
    It 'a passing stop with a cleanup note exits 0 and writes the note as one systemMessage' {
      $script:NotePass.ExitCode | Should-Be 0
      $message = $script:NotePass.Output | ConvertFrom-Json
      @($message.PSObject.Properties).Count | Should-Be 1
      $message.systemMessage | Should-MatchString 'Cleanup result dropped for backend/App/A.cs'
    }
    It 'a failing stop with a cleanup note exits 2 with the note on stderr after the problems and nothing on stdout' {
      $script:NoteFail.ExitCode | Should-Be 2
      $script:NoteFail.Stderr.IndexOf('Cleanup result dropped for backend/App/A.cs') | Should-BeGreaterThan $script:NoteFail.Stderr.IndexOf('warning CS0219')
      $stdout = $script:NoteFail.Output.Replace($script:NoteFail.Stderr, '').Trim()
      Should-BeFalsy -Actual $stdout
    }
    It 'a stop that waits for the held backend mutex exits 0 and writes the skip line as one systemMessage' {
      $script:LockStop.ExitCode | Should-Be 0
      $message = $script:LockStop.Output | ConvertFrom-Json
      $message.systemMessage | Should-MatchString 'skipped: another run held the lock'
    }
  }

  Context 'a failing stop' {
    BeforeAll {
      $repo = New-TestRepo 'state-fail'
      Write-WarningSarif $repo
      $script:FailFirst = Invoke-Stop $repo 's1'
      $script:FailSecond = Invoke-Stop $repo 's2'
      Add-Content (Join-Path $repo 'backend/App/A.cs') '// an edit that does not fix it'
      $script:FailActive = Invoke-Stop $repo 's3' @{} @{ stop_hook_active = $true }

      $stdoutHook = New-ModifiedHooks 'report-on-stdout' 'verify-changed.ps1' '[Console]::Error.WriteLine((@($Report) + @($messageLines)) -join [Environment]::NewLine)' 'Write-Output $Report'
      $stdoutRepo = New-TestRepo 'state-stdout'
      Write-WarningSarif $stdoutRepo
      $script:OutProof = Invoke-Stop $stdoutRepo 's1' @{} @{} $stdoutHook

      $executorRepo = New-TestRepo 'state-executor'
      Write-WarningSarif $executorRepo
      $script:ExecutorStop = Invoke-Stop $executorRepo 's1' @{} @{ hook_event_name = 'SubagentStop'; agent_type = 'executor'; agent_id = 'a1' }
      $script:MainStop = Invoke-Stop $executorRepo 's1' @{} @{ hook_event_name = 'Stop' }
    }
    It 'a failing stop exits 2 with the report' {
      $script:FailFirst.ExitCode | Should-Be 2
      $script:FailFirst.Output | Should-MatchString 'Changed files in '
      $script:FailFirst.Output | Should-MatchString 'warning CS0219'
    }
    It 'a failing stop writes the report to stderr' {
      $script:FailFirst.Stderr | Should-MatchString 'Changed files in '
      $script:FailFirst.Stderr | Should-MatchString 'warning CS0219'
    }
    It 'Proof: with the report on stdout, the stderr check finds nothing' {
      $script:OutProof.ExitCode | Should-Be 2
      $script:OutProof.Stderr | Should-NotMatchString 'Changed files in '
    }
    It 'a second stop at the same tree exits 0, prints nothing, and starts no build' {
      $script:FailSecond.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:FailSecond.Output
      $script:FailSecond.BuildCount | Should-Be 0
    }
    It 'a stop with stop_hook_active that still fails reports after one fix attempt and exits 0' {
      $script:FailActive.ExitCode | Should-Be 0
      $message = $script:FailActive.Output | ConvertFrom-Json
      $message.systemMessage | Should-MatchString '^Verification still fails after one fix attempt:'
      @($message.PSObject.Properties).Count | Should-Be 1
    }
    It 'a failing SubagentStop of the executor exits 2' { $script:ExecutorStop.ExitCode | Should-Be 2 }
    It 'a Stop of the main session at the same tree exits 0 and prints nothing' {
      $script:MainStop.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:MainStop.Output
    }
  }
}
