#Requires -Version 7
# Deterministic check of format-changed.ps1. It builds throw-away git repositories and runs the real script with a fake npx.
#
# Cases:
# - Every call formats every given file again (Prettier and the cleanup); it writes no state file.
# Covers: .claude/format-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'format-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'the frontend files' {
    BeforeAll {
      $formatRepo = New-Repo 'format-skip'
      Set-Content (Join-Path $formatRepo '.gitignore') 'node_modules/'
      New-Item -ItemType Directory -Force (Join-Path $formatRepo 'frontend/src'), (Join-Path $formatRepo 'frontend/node_modules') | Out-Null
      foreach ($file in 'a', 'b') { Set-Content (Join-Path $formatRepo "frontend/src/$file.ts") "export const $file = 1;" }
      Save-Commit $formatRepo 'base'
      foreach ($file in 'a', 'b') { Add-Content (Join-Path $formatRepo "frontend/src/$file.ts") '// edited' }
      $fileA = Join-Path $formatRepo 'frontend/src/a.ts'
      $fileB = Join-Path $formatRepo 'frontend/src/b.ts'
      [void](Invoke-Script $ScriptsDir 'format-changed.ps1' @('-Repo', $formatRepo, '-Files', 'frontend/src/a.ts'))
      $script:FirstCount = Get-MarkCount $fileA '// PRETTIER'
      [void](Invoke-Script $ScriptsDir 'format-changed.ps1' @('-Repo', $formatRepo, '-Files', 'frontend/src/a.ts'))
      $script:SecondCount = Get-MarkCount $fileA '// PRETTIER'
      [void](Invoke-Script $ScriptsDir 'format-changed.ps1' @('-Repo', $formatRepo, '-Files', 'frontend/src/a.ts,frontend/src/b.ts'))
      $script:ThirdCountA = Get-MarkCount $fileA '// PRETTIER'
      $script:ThirdCountB = Get-MarkCount $fileB '// PRETTIER'
      $script:HasStateFile = Test-Path (Join-Path $formatRepo '.git/claude-format-state.json')
    }
    It 'format-changed formats a given file' { $script:FirstCount | Should-Be 1 }
    It 'a second call at the same tree formats the file again' { $script:SecondCount | Should-Be 2 }
    It 'a call with two files formats both' {
      $script:ThirdCountA | Should-Be 3
      $script:ThirdCountB | Should-Be 1
    }
    It 'format-changed writes no claude-format-state.json' { $script:HasStateFile | Should-BeFalse }
  }

  Context 'the cleanup of C# files' {
    BeforeAll {
      # A fake cleanup script in a copy of the scripts counts its calls.
      $formatScripts = Join-Path $TestDrive 'format-scripts'
      New-Item -ItemType Directory -Force (Join-Path $formatScripts 'hooks') | Out-Null
      Copy-Item (Join-Path $ScriptsDir 'format-changed.ps1') $formatScripts
      foreach ($helper in 'checkout-helpers.ps1', 'command-line-batches.ps1') { Copy-Item (Join-Path $ScriptsDir "hooks/$helper") (Join-Path $formatScripts 'hooks') }
      $cleanupCalls = Join-Path $TestDrive 'cleanup-calls.txt'
      Set-Content (Join-Path $formatScripts 'hooks/cleanup-changed.ps1') @('param([string[]]$Files, [string]$Repo)', "Add-Content '$cleanupCalls' ""cleanup `$(`$Files -join ',')""")
      $csRepo = New-Repo 'format-cs'
      Set-Content (Join-Path $csRepo 'a.cs') 'class A {}'
      Save-Commit $csRepo 'base'
      Add-Content (Join-Path $csRepo 'a.cs') '// edited'
      foreach ($call in 1..2) { & pwsh -NoProfile -File (Join-Path $formatScripts 'format-changed.ps1') -Repo $csRepo -Files 'a.cs' | Out-Null }
      $script:CleanupCallCount = @(Get-Content $cleanupCalls).Count
    }
    It 'a second call at the same tree runs the cleanup again' { $script:CleanupCallCount | Should-Be 2 }
  }
}
