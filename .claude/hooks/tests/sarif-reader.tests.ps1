#Requires -Version 7
# Deterministic check of Get-SarifDiagnostics (area-verification.ps1) with the sample files in .claude/hooks/tests/sarif/:
# it skips suppressed results, results under /obj/, and results of the level note; the same result of two files is one
# line; a path is relative to the repo; a message of several lines is one line; NU and MSB build text lines come in
# without their [project] suffix; -Since and -Files limit the result.
# Covers: .claude/hooks/area-verification.ps1, .claude/hooks/checkout-helpers.ps1, .claude/run-helpers.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/tests/sarif/*

Describe 'Get-SarifDiagnostics' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    . (Join-Path $script:HooksDir 'area-verification.ps1')

    function New-SarifRoot([string] $Repo, [string] $Name) {
      $root = Join-Path $TestDrive $Name
      New-Item -ItemType Directory -Force $root | Out-Null
      $repoUri = $Repo.Replace('\', '/')
      foreach ($sample in Get-ChildItem (Join-Path $PSScriptRoot 'sarif') -Filter 'two-projects-*.sarif') {
        (Get-Content $sample.FullName -Raw).Replace('@REPO@', $repoUri) | Set-Content (Join-Path $root $sample.Name)
      }
      $root
    }
  }

  Context 'SARIF reader' {
    BeforeAll {
      $script:SarifRepo = Join-Path $TestDrive 'sarif-repo'
      $script:SarifRoot = New-SarifRoot $script:SarifRepo 'sarif-root'
      $script:SarifLines = @(Get-SarifDiagnostics -Repo $script:SarifRepo -Root $script:SarifRoot)
      $buildText = @(
        "$($script:SarifRepo)\backend\App\App.csproj : warning NU1903: Package 'X' 1.0 has a known vulnerability. [$($script:SarifRepo)\backend\App\App.csproj]",
        'noise: warning CS0000: not an NU or MSB line')
      $script:WithText = @(Get-SarifDiagnostics -Repo $script:SarifRepo -Root $script:SarifRoot -BuildOutput $buildText)
      $script:SlashText = @(Get-SarifDiagnostics -Repo $script:SarifRepo.Replace('\', '/') -Root $script:SarifRoot -BuildOutput $buildText)
      $oldFile = Join-Path $script:SarifRoot 'two-projects-a.sarif'
      (Get-Item $oldFile).LastWriteTimeUtc = [DateTime]::UtcNow.AddDays(-2)
      $script:SinceLines = @(Get-SarifDiagnostics -Repo $script:SarifRepo -Root $script:SarifRoot -Since ([DateTime]::UtcNow.AddDays(-1)))
      (Get-Item $oldFile).LastWriteTimeUtc = [DateTime]::UtcNow
      $script:OnlyA = @(Get-SarifDiagnostics -Repo $script:SarifRepo -Root $script:SarifRoot -Files 'backend/App/A.cs')
      $script:NuLine = "backend/App/App.csproj : warning NU1903: Package 'X' 1.0 has a known vulnerability."
    }
    It 'The reader returns the 4 reported diagnostics of the two sample files' {
      $script:SarifLines.Count | Should-Be 4
    }
    It 'The reader skips a suppressed result' {
      @($script:SarifLines -match 'CA1822').Count | Should-Be 0
    }
    It 'The reader skips a result under /obj/' {
      @($script:SarifLines -match 'CS8618').Count | Should-Be 0
    }
    It 'The reader skips a result of the level note' {
      @($script:SarifLines -match 'IDE0058').Count | Should-Be 0
    }
    It 'The same result in both files is one line' {
      @($script:SarifLines -match 'CS0219').Count | Should-Be 1
    }
    It 'The path is relative to the repo, and the line has the typed form' {
      $script:SarifLines | Should-ContainCollection 'backend/Other/B.cs(20,9): warning CS0162: Unreachable code detected'
    }
    It 'A message of several lines is one line' {
      $script:SarifLines | Should-ContainCollection "backend/App/A.cs(12,4): error CS0168: The variable 'e' is declared but never used"
    }
    It 'An NU1903 text line is in, without its [project] suffix' {
      $script:WithText.Count | Should-Be 5
      @($script:WithText -match 'NU1903').Count | Should-Be 1
    }
    It 'The text line has no trailing [project]' {
      @($script:WithText -match '\[').Count | Should-Be 0
    }
    It 'The text line of a backslash path loses the backslash repo prefix' {
      $script:WithText | Should-ContainCollection $script:NuLine
    }
    It 'The text line of a backslash path loses the repo prefix of a forward-slash -Repo' {
      $script:SlashText | Should-ContainCollection $script:NuLine
    }
    It '-Since reads only the files written at or after that time' {
      $script:SinceLines.Count | Should-Be 2
      @($script:SinceLines -match 'CS0162').Count | Should-Be 1
      @($script:SinceLines -match 'IDE0007|CS0168').Count | Should-Be 0
    }
    It '-Files keeps only the results of the named file' {
      $script:OnlyA.Count | Should-Be 2
      @($script:OnlyA -match 'B\.cs|Util\.cs').Count | Should-Be 0
    }
  }
}
