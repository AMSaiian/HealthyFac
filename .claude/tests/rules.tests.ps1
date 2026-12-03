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
      ForEach-Object { [regex]::Match($_, '^\|\s*`([a-z0-9-]+)`\s*\|\s*([^|]+?)\s*\|\s*$') } |
      Where-Object { $_.Success } | ForEach-Object { $_.Groups[1].Value })
  $script:RowCases = @($ruleNames | Where-Object { $_ -in $rowNames } | Sort-Object | ForEach-Object { @{ Name = $_ } })
  $script:GitCommitsFiles = @('.claude/agents/executor.md', '.claude/agents/reviewer.md', '.claude/commands/spec.md',
    '.claude/commands/fix.md', 'CLAUDE.md') | ForEach-Object { @{ Path = $_ } }
  $script:ReviewerTexts = 'differs from the base', 'never stops at the first', 'Search:', 'Late:' | ForEach-Object { @{ Text = $_ } }
  $script:Severities = 'BLOCKER:', 'MAJOR:', 'MINOR:' | ForEach-Object { @{ Severity = $_ } }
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
      $row = [regex]::Match($line, '^\|\s*`([a-z0-9-]+)`\s*\|\s*([^|]+?)\s*\|\s*$')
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

  Context 'the test runner in the rules and the scripts' {
    BeforeAll {
      $files = @(Get-ChildItem -LiteralPath (Join-Path $Repo '.claude') -Recurse -File |
          Where-Object { $_.Extension -eq '.md' -or ($_.Extension -eq '.ps1' -and $_.FullName.Replace('\', '/') -notmatch '/tests/') }) +
        @(Get-Item -LiteralPath (Join-Path $Repo 'CLAUDE.md'))
      $script:RunnerTexts = @($files | ForEach-Object { @{ Name = $_.Name; Text = (Get-Content -Raw -LiteralPath $_.FullName) } })
    }
    It 'no .md file under .claude/, no .ps1 file under .claude/ outside the tests folders, and not CLAUDE.md names the -Only switch of a test file' {
      $found = @($script:RunnerTexts | Where-Object { $_.Text.Contains('.tests.ps1 -Only') -or $_.Text.Contains('-Only <') } | ForEach-Object { $_.Name })
      ($found -join ', ') | Should-BeEmptyString
    }
    It 'none of those files names flow-scripts.tests.ps1 or hook-scope.tests.ps1' {
      $found = @($script:RunnerTexts | Where-Object { $_.Text.Contains('flow-scripts.tests.ps1') -or $_.Text.Contains('hook-scope.tests.ps1') } | ForEach-Object { $_.Name })
      ($found -join ', ') | Should-BeEmptyString
    }
  }

  Context 'the reviewer prompt' {
    BeforeAll {
      $script:ReviewerText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')
    }
    It 'reviewer.md holds the text <Text>' -ForEach $script:ReviewerTexts {
      $script:ReviewerText.Contains($Text) | Should-BeTrue
    }
    It 'reviewer.md holds one bullet line that starts with <Severity>' -ForEach $script:Severities {
      [regex]::Matches($script:ReviewerText, "(?m)^\s*[-*]\s+$([regex]::Escape($Severity))").Count | Should-Be 1
    }
    It 'reviewer.md does not hold the old report sentence' {
      $script:ReviewerText.Contains('report that you got it') | Should-BeFalse
    }
    It 'reviewer.md holds the text <Text>' -ForEach @(@{ Text = '-NoFormat' }, @{ Text = '-ShowResults -Folder' }) {
      $script:ReviewerText.Contains($Text) | Should-BeTrue
    }
    It 'reviewer.md does not hold the text <Text>' -ForEach @(@{ Text = 'dotnet test --test-modules' }, @{ Text = 'the full commands of' }) {
      $script:ReviewerText.Contains($Text) | Should-BeFalse
    }
  }

  Context 'the texts of the other roles and of the repo for the run scripts' {
    BeforeAll {
      $script:RoleTexts = @{}
      foreach ($path in '.claude/commands/fix.md', '.claude/agents/executor.md', 'CLAUDE.md', 'docs/local-setup.md') {
        $script:RoleTexts[$path] = Get-Content -Raw -LiteralPath (Join-Path $Repo $path)
      }
    }
    It '<Path> holds the text <Text>' -ForEach @(
      @{ Path = '.claude/commands/fix.md'; Text = 'run-tests.ps1 -Area backend -Project' },
      @{ Path = '.claude/agents/executor.md'; Text = '-ShowResults -Folder' },
      @{ Path = '.claude/agents/executor.md'; Text = 'Filtered run' },
      @{ Path = '.claude/agents/executor.md'; Text = 'run-pester.ps1' },
      @{ Path = 'docs/local-setup.md'; Text = 'Install-Module Pester -RequiredVersion 6.2.0 -Scope CurrentUser -Force -SkipPublisherCheck' },
      @{ Path = 'CLAUDE.md'; Text = 'Filtered run' },
      @{ Path = 'CLAUDE.md'; Text = '-NoFormat' },
      @{ Path = 'CLAUDE.md'; Text = 'result-<area>-<mode>.json' }) {
      $script:RoleTexts[$Path].Contains($Text) | Should-BeTrue
    }
    It '<Path> does not hold the text <Text>' -ForEach @(
      @{ Path = 'CLAUDE.md'; Text = 'Write-HookState' },
      @{ Path = 'CLAUDE.md'; Text = 'claude-verify-' },
      @{ Path = 'docs/local-setup.md'; Text = 'Write-HookState' },
      @{ Path = 'docs/local-setup.md'; Text = 'claude-verify-' }) {
      $script:RoleTexts[$Path].Contains($Text) | Should-BeFalse
    }
  }

  Context 'the executor prompt, the browser procedures, and the routing rule' {
    BeforeAll {
      $script:ExecutorText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/executor.md')
      $script:ReviewerPrompt = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')
      $script:BrowserChecksText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/browser-checks.md')
      $script:SpecText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/commands/spec.md')
    }
    It 'executor.md holds the text <Text>' -ForEach @(@{ Text = 'BLOCKED: environment' }, @{ Text = 'Search:' }, @{ Text = 'check tool' }) {
      $script:ExecutorText.Contains($Text) | Should-BeTrue
    }
    It 'executor.md holds the definition of the base once' {
      [regex]::Matches($script:ExecutorText, [regex]::Escape('git merge-base HEAD origin/develop')).Count | Should-Be 1
    }
    It '<File> does not hold the text <Text>' -ForEach @(
      @{ File = 'executor'; Text = 'verify-stack.ps1 reset' }, @{ File = 'executor'; Text = 'localStorage.clear' },
      @{ File = 'reviewer'; Text = 'verify-stack.ps1 reset' }, @{ File = 'reviewer'; Text = 'localStorage.clear' }) {
      $source = if ($File -eq 'executor') { $script:ExecutorText } else { $script:ReviewerPrompt }
      $source.Contains($Text) | Should-BeFalse
    }
    It 'browser-checks.md has the heading <Heading>' -ForEach @(@{ Heading = '## Executor' }, @{ Heading = '## Reviewer' }) {
      [regex]::IsMatch($script:BrowserChecksText, "(?m)^$([regex]::Escape($Heading))\s*$") | Should-BeTrue
    }
    It 'spec.md holds the routing text for open MINOR [CODE] findings' {
      $script:SpecText.Contains('open MINOR [CODE]') | Should-BeTrue
    }
  }

  Context 'the Command Line Tools section and the reviewer shell list' {
    BeforeAll {
      $script:ClaudeText = Get-Content -Raw -LiteralPath (Join-Path $Repo 'CLAUDE.md')
      $script:ReviewerShellText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')
      $script:ReviewerShellList = [regex]::Match($script:ReviewerShellText, '(?ms)^- Test runs.*?(?=^- )').Value
    }
    It 'CLAUDE.md holds the heading Command Line Tools' {
      [regex]::IsMatch($script:ClaudeText, '(?m)^## Command Line Tools\s*$') | Should-BeTrue
    }
    It 'CLAUDE.md holds a table row that starts with the tool <Tool>' -ForEach (
      'fd', 'jq', 'yq', 'duckdb', 'sd', 'ast-grep', 'bun' | ForEach-Object { @{ Tool = $_ } }) {
      [regex]::IsMatch($script:ClaudeText, "(?m)^\|\s*``$([regex]::Escape($Tool))``\s*\|") | Should-BeTrue
    }
    It 'CLAUDE.md holds the text <Text>' -ForEach (
      '# python-lib:', 'prefer-cli-tools.ps1', 'Zero hits prove nothing alone', 'git diff --stat' |
        ForEach-Object { @{ Text = $_ } }) {
      $script:ClaudeText.Contains($Text) | Should-BeTrue
    }
    It 'CLAUDE.md does not hold the text built-in tool first' {
      $script:ClaudeText.Contains('built-in tool first') | Should-BeFalse
    }
    It 'reviewer.md names the tool <Tool> in its shell list' -ForEach (
      'fd', 'jq', 'yq', 'duckdb', 'ast-grep' | ForEach-Object { @{ Tool = $_ } }) {
      [string]::IsNullOrEmpty($script:ReviewerShellList) | Should-BeFalse
      [regex]::IsMatch($script:ReviewerShellList, "(?<![\w-])$([regex]::Escape($Tool))(?![\w-])") | Should-BeTrue
    }
    It 'reviewer.md holds the text <Text>' -ForEach (
      'never a regex with wildcards', 'two searches of different forms', 'Never change the git index' |
        ForEach-Object { @{ Text = $_ } }) {
      $script:ReviewerShellText.Contains($Text) | Should-BeTrue
    }
  }
}
