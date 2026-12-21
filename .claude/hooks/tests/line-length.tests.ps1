#Requires -Version 7
# Deterministic check that the maximumLineLength of backend/SonarLint.xml equals max_line_length of .editorconfig.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/cleanup-changed.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'line-length' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
  }

  Context 'Line length' {
    BeforeAll {
      $repoRoot = Split-Path (Split-Path $script:HooksDir -Parent) -Parent
      $script:SonarLimit = [regex]::Match((Get-Content (Join-Path $repoRoot 'backend/SonarLint.xml') -Raw),
        '(?s)<Key>maximumLineLength</Key>\s*<Value>(\d+)</Value>').Groups[1].Value
      $script:EditorConfigLimit = [regex]::Match((Get-Content (Join-Path $repoRoot '.editorconfig') -Raw),
        '(?m)^max_line_length\s*=\s*(\d+)').Groups[1].Value
    }
    It 'The maximumLineLength of backend/SonarLint.xml equals max_line_length of .editorconfig' {
      $script:SonarLimit | Should-NotBeEmptyString
      $script:SonarLimit | Should-Be $script:EditorConfigLimit
    }
  }
}
