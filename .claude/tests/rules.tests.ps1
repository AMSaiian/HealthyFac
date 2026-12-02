#Requires -Version 7
# Deterministic check of the rule files (CLAUDE.md, Rules). Claude Code reads only the `paths` frontmatter field of a
# rule, loads a rule without `paths` at launch, and loads an `@` import at launch even from a scoped rule. So:
# - a rule file has no frontmatter, or a frontmatter with the one key `paths` and a list of quoted patterns;
# - no rule file imports another file with `@`;
# - CLAUDE.md imports no file with `@` (each import loads in every session);
# - the rule table of CLAUDE.md has one row per rule file, with the same paths ("always loaded" for no paths).
# Run:  pwsh .claude/tests/run-pester.ps1 .claude/tests/rules.tests.ps1 [-Data @{ Repo = '<path>' }]
# Covers: .claude/**/*.md, .claude/**/*.ps1, CLAUDE.md
param([string] $Repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..')))

BeforeDiscovery {
  $script:RuleCases = @(Get-ChildItem -LiteralPath (Join-Path $Repo '.claude/rules') -Filter '*.md' -Recurse |
      Sort-Object BaseName | ForEach-Object { @{ Name = $_.BaseName } })
  $ruleNames = @($script:RuleCases | ForEach-Object { $_.Name })
  $rowNames = @(Get-Content -LiteralPath (Join-Path $Repo 'CLAUDE.md') |
      ForEach-Object { [regex]::Match($_, '^\|\s*`([a-z0-9-]+)`\s*\|\s*(.+?)\s*\|\s*$') } |
      Where-Object { $_.Success } | ForEach-Object { $_.Groups[1].Value })
  $script:RowCases = @($ruleNames | Where-Object { $_ -in $rowNames } | Sort-Object | ForEach-Object { @{ Name = $_ } })
  $script:GitCommitsFiles = @('.claude/agents/executor.md', '.claude/agents/reviewer.md', '.claude/commands/spec.md',
    '.claude/commands/fix.md', 'CLAUDE.md') | ForEach-Object { @{ Path = $_ } }
}

Describe 'rules.tests.ps1' {
  BeforeAll {
    $script:Rules = @{}
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Repo '.claude/rules') -Filter '*.md' -Recurse) {
      $lines = @(Get-Content -LiteralPath $file.FullName)
      $paths = @()
      $bodyStart = 0
      $isFrontmatterValid = $true
      if ($lines.Count -gt 0 -and $lines[0] -eq '---') {
        $close = [Array]::IndexOf($lines, '---', 1)
        if ($close -lt 2 -or $lines[1] -ne 'paths:') { $isFrontmatterValid = $false } else {
          foreach ($line in $lines[2..($close - 1)]) {
            $item = [regex]::Match($line, '^  - "([^"]+)"\s*$')
            if ($item.Success) { $paths += $item.Groups[1].Value } else { $isFrontmatterValid = $false }
          }
          $bodyStart = $close + 1
        }
        if ($paths.Count -eq 0) { $isFrontmatterValid = $false }
      }
      $imports = @($lines | Select-Object -Skip $bodyStart | Where-Object { $_ -match '^\s*@\S' })
      $script:Rules[$file.BaseName] = @{ Paths = $paths; IsFrontmatterValid = $isFrontmatterValid; ImportCount = $imports.Count }
    }

    $script:Claude = @(Get-Content -LiteralPath (Join-Path $Repo 'CLAUDE.md'))
    $script:Rows = @{}
    foreach ($line in $script:Claude) {
      $row = [regex]::Match($line, '^\|\s*`([a-z0-9-]+)`\s*\|\s*(.+?)\s*\|\s*$')
      if (-not $row.Success) { continue }
      $cell = $row.Groups[2].Value
      $script:Rows[$row.Groups[1].Value] = if ($cell -eq 'always loaded') { @() } else {
        @([regex]::Matches($cell, '`([^`]+)`') | ForEach-Object { $_.Groups[1].Value })
      }
    }
  }

  Context 'each rule file' {
    It '<Name>: the frontmatter is absent, or holds only ''paths:'' with a list of quoted patterns' -ForEach $script:RuleCases {
      $script:Rules[$Name].IsFrontmatterValid | Should-BeTrue
    }
    It '<Name>: no @ import' -ForEach $script:RuleCases {
      $script:Rules[$Name].ImportCount | Should-Be 0
    }
  }

  Context 'CLAUDE.md' {
    It 'CLAUDE.md imports no file with @' {
      @($script:Claude | Where-Object { $_ -match '^\s*@\S' }).Count | Should-Be 0
    }
  }

  Context 'the rule table' {
    BeforeAll {
      $script:MissingRows = @($script:Rules.Keys | Where-Object { -not $script:Rows.ContainsKey($_) } | Sort-Object)
      $script:ExtraRows = @($script:Rows.Keys | Where-Object { -not $script:Rules.ContainsKey($_) } | Sort-Object)
    }
    It 'every rule file has a row in the table of CLAUDE.md' {
      ($script:MissingRows -join ', ') | Should-BeEmptyString
    }
    It 'every row of the table names a rule file' {
      ($script:ExtraRows -join ', ') | Should-BeEmptyString
    }
    It '<Name>: the table row equals the paths of the file' -ForEach $script:RowCases {
      (@($script:Rules[$Name].Paths) -join '|') | Should-Be (@($script:Rows[$Name]) -join '|')
    }
  }

  Context 'git-commits.md' {
    BeforeAll {
      $script:CommitAfterStep = @(Get-ChildItem -LiteralPath (Join-Path $Repo '.claude') -Recurse -File -Include '*.md', '*.ps1' |
          Where-Object { $_.Name -ne 'git-commits.md' -and $_.Name -ne 'rules.tests.ps1' } |
          Select-String -Pattern 'commit after each step' -SimpleMatch)
      $script:HistoryRule = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/rules/git-commits.md')
    }
    It '<Path> names git-commits.md' -ForEach $script:GitCommitsFiles {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo $Path)) | Should-MatchString 'git-commits\.md'
    }
    It 'no file under .claude/ except git-commits.md holds the text "commit after each step"' {
      $script:CommitAfterStep.Count | Should-Be 0
    }
    It 'git-commits.md holds **History:**' {
      $script:HistoryRule | Should-MatchString ([regex]::Escape('**History:**'))
    }
  }
}
