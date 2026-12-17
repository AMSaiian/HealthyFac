#Requires -Version 7
# Deterministic check of the rule files (CLAUDE.md, Rules). Claude Code reads only the `paths` frontmatter field of a
# rule, loads a rule without `paths` at launch, and loads an `@` import at launch even from a scoped rule. So:
# - a rule file has no frontmatter, or a frontmatter with the one key `paths` and a list of quoted patterns;
# - no rule file imports another file with `@`;
# - CLAUDE.md imports no file with `@` (each import loads in every session);
# - the rule table of CLAUDE.md has one row per rule file, with the same paths ("always loaded" for no paths).
# Run:  pwsh .claude/tests/run-pester.ps1 .claude/tests/rules.tests.ps1 [-Data @{ Repo = '<path>' }]
# Covers: .claude/**/*.md, .claude/**/*.ps1, CLAUDE.md, scripts/*.ps1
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
    '.claude/commands/quick.md', 'CLAUDE.md') | ForEach-Object { @{ Path = $_ } }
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

  Context 'the round number of the reviewer and the next review script' {
    BeforeAll {
      $script:RoundRule = [regex]::Match((Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')),
        '(?s)R is 1 when.*?else the previous R \+ 1').Value
      $script:NextReviewText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/next-review.ps1')
    }
    It 'each review.md mark that makes next-review.ps1 print full round-1 also makes the reviewer start at round 1' -ForEach @(
      @{ Mark = 'Round: 0'; Pattern = 'Round:\\s\*0' }, @{ Mark = 'Scope: quick'; Pattern = 'quick\|branch' },
      @{ Mark = 'Scope: branch'; Pattern = 'quick\|branch' }) {
      $script:NextReviewText | Should-MatchString $Pattern
      $script:RoundRule.Contains($Mark) | Should-BeTrue
    }
    It 'the reset of the round number applies only to a round of a cycle' {
      $script:RoundRule.Contains('only for a round of a cycle') | Should-BeTrue
    }
  }

  Context 'the routing of the executor reports' {
    BeforeAll {
      $executorText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/executor.md')
      $script:SpecCommandText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/commands/spec.md')
      $reportList = [regex]::Match($executorText, '(?s)The first line is exactly one of:(.*?)Then at most').Groups[1].Value
      $script:ReportWords = @([regex]::Matches($reportList, '(?m)^- `([A-Z][A-Z ]*[A-Z])[:`]') | ForEach-Object { $_.Groups[1].Value } |
          Sort-Object -Unique)
    }
    It 'the report list of executor.md names CYCLE COMMITTED and WAITING' {
      $script:ReportWords -contains 'CYCLE COMMITTED' | Should-BeTrue
      $script:ReportWords -contains 'WAITING' | Should-BeTrue
    }
    It 'the routing table of spec.md has a row for each first line of an executor report' {
      foreach ($word in $script:ReportWords | Where-Object { $_ -ne 'STOPPED' }) {
        $script:SpecCommandText -match "(?m)^\|\s*executor[^|]*``$([regex]::Escape($word))" |
          Should-BeTrue -Because "spec.md routes executor ``$word``"
      }
    }
    It 'spec.md asks for /compact and /model only when no agent runs, and starts the next executor after them' {
      $script:SpecCommandText.Contains('give me the lines only when no agent') | Should-BeTrue
      $script:SpecCommandText -match '(?m)^\|\s*executor `CYCLE COMMITTED`[^|]*\|[^|]*Phase Boundaries\*\* first' |
        Should-BeTrue
    }
  }

  Context 'the review of the change since the last approval' {
    BeforeAll {
      $script:SpecText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/commands/spec.md')
      $script:NextText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/next-review.ps1')
      $script:ReviewerText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')
      $script:DeltaText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer-delta.md')
      $script:FeatureDoneRow = [regex]::Match($script:SpecText, '(?m)^\| executor `FEATURE DONE`, plan.md header has no.*$').Value
    }
    It 'the FEATURE DONE row runs next-review.ps1 -Branch and routes each of its branch lines' -ForEach @(
      @{ Line = 'full branch'; Task = 'review branch' }, @{ Line = 'full branch-since'; Task = 'review branch: since tree' },
      @{ Line = 'delta branch'; Task = 'review branch, delta' }) {
      $script:FeatureDoneRow.Contains('next-review.ps1 <feature folder> -Branch') | Should-BeTrue
      $script:NextText.Contains("`"$Line") -or $script:NextText.Contains("'$Line") | Should-BeTrue
      $script:FeatureDoneRow.Contains("``$Line") | Should-BeTrue
      $script:FeatureDoneRow.Contains($Task) | Should-BeTrue
    }
    It 'the READY FOR REVIEW row routes the branch lines of a fix cycle, and branch approved commits that cycle' {
      $readyRow = [regex]::Match($script:SpecText, '(?m)^\| executor `READY FOR REVIEW`.*$').Value
      $approvedRow = [regex]::Match($script:SpecText, '(?m)^\| reviewer `branch approved`.*$').Value
      $readyRow.Contains('`delta branch ...`: delta reviewer `review branch, delta`') | Should-BeTrue
      $readyRow.Contains('`full branch-since (<t>)`: reviewer `review branch: since tree <t>`') | Should-BeTrue
      $approvedRow.Contains('`APPROVED in cycle C - commit the cycle`') | Should-BeTrue
    }
    It 'the last cycle goes to the branch review, its findings are fixed before the commit, and no quick review waits on them' {
      $readyRow = [regex]::Match($script:SpecText, '(?m)^\| executor `READY FOR REVIEW`.*$').Value
      $findingsRow = [regex]::Match($script:SpecText, '(?m)^\| reviewer `branch findings`.*$').Value
      $quickText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/commands/quick.md')
      $readyRow.Contains('`full branch`: reviewer `review branch`') | Should-BeTrue
      $readyRow.Contains('`full ...`: delta reviewer `review cycle C`') | Should-BeTrue
      $script:DeltaText.Contains('- `review cycle C`: round 1 of cycle C.') | Should-BeTrue
      $script:SpecText.Contains('in the Agent call') | Should-BeFalse
      $script:ReviewerText.Contains('Round 1 of a cycle is always yours') | Should-BeFalse
      $script:SpecText.Contains('takes round 1 of each') | Should-BeFalse
      $script:SpecText.Contains('round 1 with `review cycle C`') | Should-BeTrue
      $findingsRow.Contains('`Commit: open cycle C`') | Should-BeTrue
      $script:ReviewerText.Contains('`Commit: open cycle C`') | Should-BeTrue
      $quickText.Contains('holds open branch findings') | Should-BeTrue
    }
    It 'each reviewer gets a fixed tool list and reads a diff file by file' -ForEach @(
      @{ File = 'reviewer.md' }, @{ File = 'reviewer-delta.md' }) {
      $text = Get-Content -Raw -LiteralPath (Join-Path $Repo ".claude/agents/$File")
      $frontmatter = [regex]::Match($text, '(?s)^---\r?\n(.*?)\r?\n---').Groups[1].Value
      $frontmatter | Should-MatchString '(?m)^effort: medium\s*$'
      $frontmatter | Should-MatchString '(?m)^tools: Read, Grep, Glob, Bash, PowerShell, Edit, Write, WebFetch, WebSearch\s*$'
      $frontmatter | Should-NotMatchString '(?m)^disallowedTools:'
      $text.Contains('`git diff --stat`') | Should-BeTrue
      $text.Contains('never Read a saved tool output whole') | Should-BeTrue
    }
    It 'the reviewer knows the since-tree and the steps forms, and the delta reviewer the branch form' {
      $script:ReviewerText.Contains('`review branch: since tree <t>`') | Should-BeTrue
      $script:ReviewerText.Contains('`review plan: steps <list>`') | Should-BeTrue
      $script:DeltaText.Contains('`review branch, delta`') | Should-BeTrue
      $script:DeltaText.Contains('-Scope branch-delta') | Should-BeTrue
    }
    It 'spec.md records the approved branch tree and the reviewed plan steps, and checks the range before a run' {
      $script:SpecText.Contains('Write `Branch reviewed: <the Reviewed tree: line of review.md>`') | Should-BeTrue
      $script:SpecText.Contains('`Plan reviewed: Steps 1-<N>`') | Should-BeTrue
      $script:SpecText.Contains('check-plan.ps1 <feature folder> -ForRun') | Should-BeTrue
    }
  }

  Context 'the research helper' {
    BeforeAll {
      $script:ScoutText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/code-scout.md')
      $script:Settings = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/settings.json') | ConvertFrom-Json
    }
    It 'code-scout.md runs on Sonnet with read-only tools only' {
      $script:ScoutText | Should-MatchString '(?m)^model: sonnet\s*$'
      $tools = [regex]::Match($script:ScoutText, '(?m)^tools:\s*(.+)$').Groups[1].Value
      $tools | Should-MatchString '\bRead\b'
      $tools -match '\b(Edit|Write|NotebookEdit|Agent)\b' | Should-BeFalse
    }
    It 'the code-scout description says when to use it and takes the questions of one topic' {
      $description = [regex]::Match($script:ScoutText, '(?m)^description:\s*(.+)$').Groups[1].Value
      $description | Should-MatchString 'Use it for any question'
      $description | Should-MatchString 'numbered list'
    }
    It 'settings.json denies the built-in Explore agent' {
      @($script:Settings.permissions.deny) -contains 'Agent(Explore)' | Should-BeTrue
    }
  }

  Context 'the delta reviewer prompt' {
    BeforeAll {
      function Get-FrontmatterHooks([string] $Text) {
        $frontmatter = [regex]::Match($Text, '(?s)\A---\r?\n(.*?)\r?\n---').Groups[1].Value
        [regex]::Match($frontmatter, '(?ms)^hooks:.*\z').Value
      }
      $script:FullText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')
      $script:DeltaText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer-delta.md')
      $script:FullHooks = Get-FrontmatterHooks $script:FullText
      $script:DeltaHooks = Get-FrontmatterHooks $script:DeltaText
    }
    It 'reviewer-delta.md has the same write and shell hooks as reviewer.md' {
      $script:FullHooks.Contains('reviewer-write-scope.ps1') | Should-BeTrue
      $script:DeltaHooks | Should-Be $script:FullHooks
    }
    It 'each reviewer.md section that reviewer-delta.md names is a heading of reviewer.md' {
      $sharedLine = [regex]::Match($script:DeltaText, '(?s)## Shared Rules\r?\n(.*?)\r?\n\r?\n').Groups[1].Value
      $names = @([regex]::Matches($sharedLine, '\*\*([^*]+)\*\*') | ForEach-Object { $_.Groups[1].Value })
      $names.Count | Should-BeGreaterThan 0
      foreach ($name in $names) { $script:FullText -match "(?m)^## $([regex]::Escape($name))\s*$" | Should-BeTrue }
    }
  }

  Context 'the texts of the other roles and of the repo for the run scripts' {
    BeforeAll {
      $script:RoleTexts = @{}
      foreach ($path in '.claude/commands/quick.md', '.claude/agents/executor.md', 'CLAUDE.md', 'docs/setup.md') {
        $script:RoleTexts[$path] = Get-Content -Raw -LiteralPath (Join-Path $Repo $path)
      }
    }
    It '<Path> holds the text <Text>' -ForEach @(
      @{ Path = '.claude/commands/quick.md'; Text = 'run-tests.ps1 -Area <area> -Changed -Base HEAD' },
      @{ Path = '.claude/agents/executor.md'; Text = '-ShowResults -Folder' },
      @{ Path = '.claude/agents/executor.md'; Text = 'Filtered run' },
      @{ Path = '.claude/agents/executor.md'; Text = 'run-pester.ps1' },
      @{ Path = 'docs/setup.md'; Text = 'Install-Module Pester -RequiredVersion 6.2.0 -Scope CurrentUser -Force -SkipPublisherCheck' },
      @{ Path = 'CLAUDE.md'; Text = 'Filtered run' },
      @{ Path = 'CLAUDE.md'; Text = '-NoFormat' },
      @{ Path = 'CLAUDE.md'; Text = 'result-<area>-<mode>.json' }) {
      $script:RoleTexts[$Path].Contains($Text) | Should-BeTrue
    }
    It '<Path> does not hold the text <Text>' -ForEach @(
      @{ Path = 'CLAUDE.md'; Text = 'Write-HookState' },
      @{ Path = 'CLAUDE.md'; Text = 'claude-verify-' },
      @{ Path = 'docs/setup.md'; Text = 'Write-HookState' },
      @{ Path = 'docs/setup.md'; Text = 'claude-verify-' }) {
      $script:RoleTexts[$Path].Contains($Text) | Should-BeFalse
    }
  }

  Context 'the quick command' {
    BeforeAll {
      $script:QuickText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/commands/quick.md')
    }
    It '<Path> does not hold the placeholder SPECFILE' -ForEach @(
      @{ Path = '.claude/commands/quick.md' }, @{ Path = '.claude/agents/reviewer.md' }) {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo $Path)).Contains('SPECFILE') | Should-BeFalse
    }
    It '.claude/commands/fix.md does not exist' {
      Test-Path -LiteralPath (Join-Path $Repo '.claude/commands/fix.md') | Should-BeFalse
    }
    It 'quick.md holds the text <Text>' -ForEach @(
      'quick - ', 'generic - ', 'quick anyway', 'Stated result', 'Every AC stays', 'No contract changes', 'No safety code',
      'Known cause', 'Callers', 'commit-quick.ps1', 'quick-log.md', 'Start tree:', 'Unreviewed quick items:',
      'review quick: base tree', 'Quick session for', 'claude-start.json', 'verify-stack.ps1 up', 'spec.md' |
        ForEach-Object { @{ Text = $_ } }) {
      $script:QuickText.Contains($Text) | Should-BeTrue
    }
  }

  Context 'the spec command for the quick lane' {
    BeforeAll {
      $script:SpecCommandText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/commands/spec.md')
    }
    It 'spec.md holds the text <Text>' -ForEach @(
      '/quick', 'review quick: base tree', 'Branch: <branch>', 'claude-start.json',
      'read it whole at the start of this session and at each **Plan Check**',
      'When the feature folder holds `quick-log.md`: read it whole.',
      'from plan.md, review.md, and `quick-log.md` when it exists' | ForEach-Object { @{ Text = $_ } }) {
      $script:SpecCommandText.Contains($Text) | Should-BeTrue
    }
    It 'spec.md does not hold the text <Text>' -ForEach @(
      'relay from Artur', 'Blast Radius', 'feature/<feature-name>' | ForEach-Object { @{ Text = $_ } }) {
      $script:SpecCommandText.Contains($Text) | Should-BeFalse
    }
  }

  Context 'the executor and reviewer prompts for the quick lane' {
    BeforeAll {
      $script:ExecutorPromptText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/executor.md')
      $script:ReviewerPromptText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/agents/reviewer.md')
    }
    It 'reviewer.md holds the text <Text>' -ForEach @(
      'review quick: base tree', 'Scope: quick', '-Scope quick', 'quick-log.md' | ForEach-Object { @{ Text = $_ } }) {
      $script:ReviewerPromptText.Contains($Text) | Should-BeTrue
    }
    It 'reviewer.md does not hold the text relay from Artur' {
      $script:ReviewerPromptText.Contains('relay from Artur') | Should-BeFalse
    }
    It 'executor.md holds the text <Text>' -ForEach @(@{ Text = 'Branch:' }, @{ Text = 'quick-log.md' }) {
      $script:ExecutorPromptText.Contains($Text) | Should-BeTrue
    }
  }

  Context 'the rules and CLAUDE.md for the quick lane' {
    It '<Path> holds the text <Text>' -ForEach @(
      @{ Path = '.claude/rules/git-commits.md'; Text = 'commit-quick.ps1' },
      @{ Path = '.claude/rules/git-commits.md'; Text = '-ReuseBranch' },
      @{ Path = '.claude/rules/testing.md'; Text = 'quick-log.md' },
      @{ Path = 'CLAUDE.md'; Text = '/quick' },
      @{ Path = 'CLAUDE.md'; Text = 'commit-quick.ps1' }) {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo $Path)).Contains($Text) | Should-BeTrue
    }
  }

  Context 'the documents and the removed fix command' {
    It 'no file outside the tests folders names the removed fix command' {
      $files = @(git -C $Repo ls-files --cached --others --exclude-standard .claude CLAUDE.md README.md docs |
          Where-Object { $_ -notmatch '(^|/)tests/' } | Sort-Object -Unique |
          Where-Object { Test-Path -LiteralPath (Join-Path $Repo $_) -PathType Leaf })
      $hits = @(foreach ($file in $files) {
          $number = 0
          foreach ($line in Get-Content -LiteralPath (Join-Path $Repo $file)) {
            $number++
            if ($line -cmatch '/fix\b|\bfix\.md') { "${file}:${number}" }
          }
        })
      ($hits -join ', ') | Should-BeEmptyString
    }
    It 'docs/workflow.md holds the text <Text>' -ForEach @(
      '-Quick', '-BaseBranch', '-ReuseBranch', '-NoSession' | ForEach-Object { @{ Text = $_ } }) {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo 'docs/workflow.md')).Contains($Text) | Should-BeTrue
    }
    It '<Path> does not hold the text <Text>' -ForEach @(
      foreach ($path in 'docs/workflow.md', 'docs/setup.md') {
        foreach ($text in '-MainBranch', '<feature>-spec') { @{ Path = $path; Text = $text } }
      }) {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo $Path)).Contains($Text) | Should-BeFalse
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

  Context 'the shortened rules of backend-general.md and frontend-angular.md' {
    BeforeAll {
      $script:BackendGeneralText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/rules/backend-general.md')
      $script:FrontendAngularText = Get-Content -Raw -LiteralPath (Join-Path $Repo '.claude/rules/frontend-angular.md')
    }
    It 'backend-general.md holds the new bullet <Text>' -ForEach @(
      @{ Text = '*   **Screaming Architecture:** Name folders after what the code does, not after its technical type. Services and Web group by feature; shared projects group by intent (`/IdEncryption/`). A use case is one file in its feature folder (`/Machines/CreateMachine.cs`), or a folder when it has 2 or more files. Feature-wide definitions (`MachineErrors`) stay at the feature root. Root folders are plural (`/Machines/`), so they do not collide with the singular entity (CS0118). Never create technical root folders (`/Services/`, `/Models/`, `/Handlers/`; architecture tests check the names). Move 2 or more files of one narrower sub-intent (a use case, a mechanism, a technical matter such as `Persistence/`) into a sub-folder named after it. Never create a sub-folder for one file, except `Persistence/` and `Seeding/`.' }
      @{ Text = '*   **Documentation (All or Nothing):** Document a type, a member, or a constant only when the code cannot show the reason: a constraint, a unit of measure, a side effect, an ordering requirement, a workaround, or complex logic. Then write all of it: a `<summary>`, a `<typeparam>` and a `<param>` for each one, and a `<returns>` for a non-void result. Never restate the name or the code. Reference symbols with `<see cref="..."/>`. Document only the exceptions that the method throws itself, each with an `<exception cref="...">` and its exact condition. Write no `//` comments that explain what code does, unless the user asks.' }
      @{ Text = '*   **Interfaces vs. Base Classes:** Use an interface to label a type, define a contract, or limit the types an API accepts (`IEntity`). Use a base class only to lock steps that every derived class must follow, never to reuse logic: its public method is non-virtual and calls the `protected abstract` step named with `Internal` before `Async` (`HandleAsync` calls `HandleInternalAsync`; architecture tests check it). `PassThroughPreHandlerCheck<TRequest>` is the one other allowed base class: it labels "no scope rule".' }
      @{ Text = '*   **Formatting:** The verification stage (the Stop hook and the run scripts) runs the JetBrains cleanup on every changed C# file (`.editorconfig`, profile `HealthyFac`): it lays out the code and orders the type members. The build reports the style warnings. Write no layout by hand. Split a string or a one-line XML doc comment over 120 characters by hand (S103): the cleanup never splits them.' }
      @{ Text = '*   **Method Groups:** Pass a method group instead of a lambda that only forwards its parameters, in order, to one method (`.Select(ToResponse)`). The build reports it (IDE0200).' }) {
      $script:BackendGeneralText.Contains($Text) | Should-BeTrue
    }
    It 'backend-general.md does not hold the bullet Method Order' {
      $script:BackendGeneralText.Contains('**Method Order:**') | Should-BeFalse
    }
    It 'backend-general.md still holds the text <Text>' -ForEach @(
      @{ Text = '**Variable Inlining:**' }, @{ Text = '**Early Returns:**' }, @{ Text = '**Blank Lines:**' },
      @{ Text = '**Constant Grouping:**' }, @{ Text = 'Numbers as Digits' }) {
      $script:BackendGeneralText.Contains($Text) | Should-BeTrue
    }
    It 'frontend-angular.md holds the new bullet <Text>' -ForEach @(
      @{ Text = '*   **Tooltips:** Give every `pButton` and `p-tab` a `pTooltip` with `tooltipPosition="bottom"`, and every menu item a `tooltip` field. A field gets no tooltip. Generic actions use `ACTIONS.TOOLTIPS.*`. `tooltips.spec.ts` and `translation-files.spec.ts` check it.' }
      @{ Text = '*   **Field Labels:** A field label and each label of a read-only view carry `hf-field-label`; a choice label after its checkbox, radio, or toggle, and a `<label pButton>`, do not. `field-labels.spec.ts` checks it.' }
      @{ Text = '*   **Field Separators:** A `p-divider` separates every two neighbour field groups of a form or a read-only view: `<p-divider />` in a column, `<p-divider layout="vertical" />` between columns (`grid-cols-[1fr_auto_1fr]`). The parent `gap-4` gives the space. `field-separators.spec.ts` checks it.' }
      @{ Text = '*   **Readable Grids:** Every `p-table` has resizable columns (`[resizableColumns]="true"`, `columnResizeMode="expand"`, `pResizableColumn` on each header cell with a label), and a text cell uses `hf-cell-text`. `grid-resize.spec.ts` checks it.' }
      @{ Text = '*   **Refresh:** A grid store composes `withGridRefresh`, and its grid shows `hf-grid-refresh-button` in the last header cell, bound to `[refreshSecondsLeft]` and `(refreshRequested)`. A hint or an action result reloads the resource directly. `grid-refresh.spec.ts` checks it.' }
      @{ Text = '*   **Select Forms:** A select shows a value in the same form in `#item` and `#selectedItem`: a value with a tag color is a `p-tag` in `#item` and `hf-chip-summary` with the tag appearance in `#selectedItem`; a plain value is plain text in both. `select-templates.spec.ts` checks it.' }
      @{ Text = '*   **Overlays:** Set `appendTo="body"` on every overlay, and `appendTo="self"` inside a column filter menu; the shared pickers take an `appendTo` input. An action opens in a modal `ActionDialog`. `overlay-append.spec.ts` checks it.' }) {
      $script:FrontendAngularText.Contains($Text) | Should-BeTrue
    }
    It 'frontend-angular.md still holds the text <Text>' -ForEach @(
      @{ Text = 'Write the hex colors of' }, @{ Text = '**`@apply`:**' }, @{ Text = '**Component Size:**' },
      @{ Text = '**Confirmations:**' }) {
      $script:FrontendAngularText.Contains($Text) | Should-BeTrue
    }
  }

  Context 'the file names of docs' {
    It 'each file under docs/ has a kebab-case name' {
      $wrong = @(git -C $Repo ls-files docs | Where-Object { $_ -cnotmatch '^docs/[a-z0-9]+(-[a-z0-9]+)*\.md$' })
      ($wrong -join ', ') | Should-BeEmptyString
    }
  }

  Context 'the workflow document' {
    It 'docs/workflow.md names the script <Name>' -ForEach @(
      Get-ChildItem -LiteralPath (Join-Path $Repo '.claude'), (Join-Path $Repo 'scripts') -Filter '*.ps1' -File |
        ForEach-Object { @{ Name = $_.Name } }) {
      $workflow = Get-Content -Raw -LiteralPath (Join-Path $Repo 'docs/workflow.md')
      $workflow.Contains($Name) | Should-BeTrue
    }
  }

  Context 'the slot test file names in the script headers' {
    It '<Path> names the test file <TestFile>' -ForEach @(
      foreach ($path in 'scripts/verify-stack.ps1', 'scripts/verify-slots.psm1') {
        foreach ($testFile in 'verify-slots.tests.ps1', 'verify-compose.tests.ps1', 'new-mailpit-cert.tests.ps1') {
          @{ Path = $path; TestFile = $testFile }
        }
      }) {
      $header = (Get-Content -LiteralPath (Join-Path $Repo $Path) | Where-Object { $_.StartsWith('#') }) -join "`n"
      $header.Contains($TestFile) | Should-BeTrue
    }
  }

  Context 'the names of the slot test files' {
    It '<Path> holds the text <Text>' -ForEach @(
      @{ Path = '.claude/rules/container.md'; Text = 'scripts/tests/verify-compose.tests.ps1' },
      @{ Path = 'docker/config/README.md'; Text = 'scripts/tests/verify-compose.tests.ps1' },
      @{ Path = 'docs/setup.md'; Text = 'run-pester.ps1 scripts/tests/verify-slots.tests.ps1' }) {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo $Path)).Contains($Text) | Should-BeTrue
    }
    It '<Path> does not hold the text verify-slots.tests.ps1' -ForEach @(
      @{ Path = '.claude/rules/container.md' }, @{ Path = 'docker/config/README.md' }) {
      (Get-Content -Raw -LiteralPath (Join-Path $Repo $Path)).Contains('verify-slots.tests.ps1') | Should-BeFalse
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
