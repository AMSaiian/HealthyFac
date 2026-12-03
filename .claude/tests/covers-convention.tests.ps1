#Requires -Version 7
# Deterministic check of the Covers convention on the real repo: each test file has one # Covers: line of tooling paths, each
# script has a test file, each file that a covered script loads is named, and the old test functions are gone.
# Covers: .claude/**/*.ps1, .claude/**/*.psm1, scripts/**/*.ps1, scripts/**/*.psm1, .claude/tests/test-helpers.ps1, .claude/run-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'covers-convention' {
  BeforeAll {
    . (Join-Path $ScriptsDir 'run-helpers.ps1')
  }
  Context 'the real repo' {
    BeforeAll {
      $script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
      $all = @(foreach ($folder in '.claude', 'scripts') {
          Get-ChildItem (Join-Path $script:Root $folder) -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1' }
        })
      $script:AllFiles = @($all | ForEach-Object { @{ Full = $_.FullName; Relative = [IO.Path]::GetRelativePath($script:Root, $_.FullName).Replace('\', '/') } })
      # Scripts without a test file, with the reason.
      $script:NoTestScripts = @{ '.claude/start-feature.ps1' = 'it opens a terminal tab' }
      $script:TestFiles = @($script:AllFiles | Where-Object { $_.Relative -like '*.tests.ps1' })
      $script:CoversOf = @{}
      $script:CoversLineCount = @{}
      foreach ($file in $script:TestFiles) {
        $script:CoversOf[$file.Relative] = @(Get-PesterCovers $file.Full)
        $script:CoversLineCount[$file.Relative] = @(Select-String -LiteralPath $file.Full -Pattern '^#\s*Covers:').Count
      }
    }
    It 'each *.tests.ps1 file under .claude/ and scripts/ has exactly one # Covers: line' {
      $wrong = @($script:TestFiles | Where-Object { $script:CoversLineCount[$_.Relative] -ne 1 } | ForEach-Object { $_.Relative })
      ($wrong -join ', ') | Should-BeEmptyString
    }
    It 'each entry of each # Covers: line starts with .claude/ or scripts/, or is CLAUDE.md' {
      $wrong = @(foreach ($testFile in $script:TestFiles) {
          foreach ($entry in $script:CoversOf[$testFile.Relative]) {
            if ($entry -notmatch '^(\.claude/|scripts/)' -and $entry -ne 'CLAUDE.md') { "$($testFile.Relative): $entry" }
          }
        })
      ($wrong -join '; ') | Should-BeEmptyString
    }
    It 'each script outside the tests folders is named by an entry without a wildcard of the Covers line of 1 or more test files' {
      $uncovered = @($script:AllFiles | Where-Object { $_.Relative -notmatch '(^|/)tests/' -and $_.Relative -notin $script:NoTestScripts.Keys } | Where-Object {
          $path = $_.Relative
          @($script:TestFiles | Where-Object { $script:CoversOf[$_.Relative] -contains $path }).Count -eq 0
        } | ForEach-Object { $_.Relative })
      ($uncovered -join ', ') | Should-BeEmptyString
    }
    It 'each script of the exception list exists and no entry without a wildcard names it' {
      $problems = @(foreach ($path in $script:NoTestScripts.Keys) {
          if (-not (Test-Path -LiteralPath (Join-Path $script:Root $path))) { "$path does not exist" }
          if (@($script:TestFiles | Where-Object { $script:CoversOf[$_.Relative] -contains $path }).Count -gt 0) { "$path has a test: remove it from the list" }
        })
      ($problems -join '; ') | Should-BeEmptyString
    }
    It 'each file that a covered script loads matches an entry of the same Covers line, and a test file that loads test-helpers.ps1 names it' {
      $problems = [Collections.Generic.List[string]]::new()
      $loadPattern = '(?m)(?:^|[\s;{])(?:\.|Import-Module)\s+\(Join-Path\s+\$PSScriptRoot\s+''([^'']+)''\)'
      foreach ($testFile in $script:TestFiles) {
        $covers = $script:CoversOf[$testFile.Relative]
        $testText = Get-Content -LiteralPath $testFile.Full -Raw
        if ($testText -match "test-helpers\.ps1'" -and $covers -notcontains '.claude/tests/test-helpers.ps1') {
          $problems.Add("$($testFile.Relative) loads test-helpers.ps1 but does not name it")
        }
        foreach ($entry in $covers | Where-Object { $_ -match '\.(ps1|psm1)$' -and $_ -notmatch '\*' }) {
          $scriptFile = Join-Path $script:Root $entry
          if (-not (Test-Path -LiteralPath $scriptFile)) { continue }
          foreach ($match in [regex]::Matches((Get-Content -LiteralPath $scriptFile -Raw), $loadPattern)) {
            $loaded = [IO.Path]::GetRelativePath($script:Root, [IO.Path]::GetFullPath((Join-Path (Split-Path $scriptFile) $match.Groups[1].Value))).Replace('\', '/')
            $isNamed = @($covers | Where-Object { $loaded -match (ConvertTo-GlobRegex $_) }).Count -gt 0
            if (-not $isNamed) { $problems.Add("$($testFile.Relative): $entry loads $loaded") }
          }
        }
      }
      ($problems -join '; ') | Should-BeEmptyString
    }
    It 'no file defines the old test functions, and only test-helpers.ps1 holds the fake dotnet script name' {
      $oldFunctions = @('function ' + 'Assert-That', 'function ' + 'Test-Section')
      $fakeName = 'fake-' + 'dotnet.ps1'
      $found = @(foreach ($file in $script:AllFiles) {
          $text = Get-Content -LiteralPath $file.Full -Raw
          foreach ($pattern in $oldFunctions) { if ($text.Contains($pattern)) { "$($file.Relative) defines $pattern" } }
          if ($text.Contains($fakeName) -and $file.Relative -ne '.claude/tests/test-helpers.ps1') { "$($file.Relative) holds $fakeName" }
        })
      ($found -join '; ') | Should-BeEmptyString
    }
  }
}
