#Requires -Version 7
# Deterministic check of the batches of long file lists (command-line-batches.ps1).
#
# Cases:
# - Long file lists: with 400 changed files in each area (longer than one command line), the hook passes, and the
#   cleanup and Prettier change every file. The proofs pass the whole list to jb or Prettier on one command line.
# Covers: .claude/hooks/command-line-batches.ps1, .claude/hooks/verify-changed.ps1, .claude/hooks/cleanup-changed.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'command-line-batches.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow

    function New-LongListRepo([string] $Name) {
      $repo = New-FrontendRepo $Name
      $folder = 'generated_with_a_long_folder_name_so_that_the_file_list_passes_the_command_line_limit'
      $backend = New-Item -ItemType Directory -Force (Join-Path $repo "backend/App/$folder")
      $frontend = New-Item -ItemType Directory -Force (Join-Path $repo "frontend/src/$folder")
      foreach ($index in 0..399) {
        $number = $index.ToString('000')
        "namespace Test; public class C$number { }" | Set-Content (Join-Path $backend "Class$number.cs")
        "export const c$number = 1;" | Set-Content (Join-Path $frontend "file-$number.ts")
      }
      $repo
    }

    function Get-UnmarkedCount([string] $Repo, [string] $Pattern, [string] $Mark) {
      @(Get-ChildItem (Join-Path $Repo $Pattern) | Where-Object { (Get-Content $_.FullName -Raw) -notmatch [regex]::Escape($Mark) }).Count
    }
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Long file lists' {
    BeforeAll {
      $repo = New-LongListRepo 'long-lists'
      $script:Result = Invoke-Hook $repo
      $script:CleanedMissing = Get-UnmarkedCount $repo 'backend/App/generated*/*.cs' $script:Marker
      $script:PrettierMissing = Get-UnmarkedCount $repo 'frontend/src/generated*/*.ts' '// PRETTIER'

      $oneJbCall = New-ModifiedHooks 'one-jb-call' 'cleanup-changed.ps1' `
        'Split-ArgumentBatches $includes (Get-ArgumentBudget $jb)' ', $includes'
      $repo = New-LongListRepo 'proof-one-jb-call'
      [void](Invoke-Hook $repo 'test' $oneJbCall)
      $script:OneJbMissing = Get-UnmarkedCount $repo 'backend/App/generated*/*.cs' $script:Marker

      $onePrettierCall = New-ModifiedHooks 'one-prettier-call' 'format-changed.ps1' `
        "Split-ArgumentBatches `$relative (Get-ArgumentBudget 'npx.cmd')" ', $relative'
      $repo = New-LongListRepo 'proof-one-prettier-call'
      [void](Invoke-Hook $repo 'test' $onePrettierCall)
      $script:OnePrettierMissing = Get-UnmarkedCount $repo 'frontend/src/generated*/*.ts' '// PRETTIER'
    }
    It 'The hook passes with 400 changed files in each area' {
      $script:Result.ExitCode | Should-Be 0 -Because $script:Result.Output
    }
    It 'The cleanup cleans each of 400 changed C# files' {
      $script:CleanedMissing | Should-Be 0
    }
    It 'Prettier formats each of 400 changed frontend files' {
      $script:PrettierMissing | Should-Be 0
    }
    It 'Proof: with one jb call for all files, no file is cleaned' {
      $script:OneJbMissing | Should-Be 400
    }
    It 'Proof: with one Prettier call for all files, no file is formatted' {
      $script:OnePrettierMissing | Should-Be 400
    }
  }
}
