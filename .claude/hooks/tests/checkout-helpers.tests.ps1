#Requires -Version 7
# Cases of the shared helpers of .claude/hooks/checkout-helpers.ps1: the test areas (the tree ID of an area, the
# path test of an area) and their use by check-handoff.ps1.
# Covers: .claude/hooks/checkout-helpers.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/verify-changed.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/area-verification.ps1, .claude/check-handoff.ps1, .claude/tests/test-helpers.ps1, .claude/plan-sections.ps1, .claude/run-helpers.ps1

BeforeDiscovery {
  $script:NoBackendChange = @('docs/architecture.md', 'README.md', '.gitignore', 'scripts/verify-stack.ps1') |
      ForEach-Object { @{ Path = $_ } }
  $script:BackendChange = @('backend/x.cs', 'docker-compose.yml') | ForEach-Object { @{ Path = $_ } }
  $script:BackendPaths = @('docs/a.md', 'README.md', '.gitignore', 'scripts/a.ps1') | ForEach-Object { @{ Path = $_ } }
}

Describe 'checkout-helpers.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../checkout-helpers.ps1')
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    $script:CheckHandoff = Join-Path $PSScriptRoot '../../check-handoff.ps1'

    # True for a line that lists the untracked files: ls-files with --others, or -o as a whole argument.
    function Test-ListsOthers([string] $Line) {
      $Line.Contains('ls-files') -and $Line -match "--others|(^|[\s'`"])-o([\s'`"]|$)"
    }

    function New-AreaRepo([string] $Name) {
      $dir = Join-Path $TestDrive $Name
      New-Item -ItemType Directory -Force $dir | Out-Null
      git -C $dir init -q -b main
      git -C $dir config user.email 'test@example.com'
      git -C $dir config user.name 'Test'
      git -C $dir config core.autocrlf false
      foreach ($file in 'docs/architecture.md', 'docs/a.md', 'README.md', '.gitignore', 'scripts/verify-stack.ps1',
        'scripts/verify.ps1', 'backend/x.cs', 'docker-compose.yml') {
        New-Item -ItemType Directory -Force (Split-Path (Join-Path $dir $file) -Parent) | Out-Null
        Set-Content -LiteralPath (Join-Path $dir $file) 'base'
      }
      git -C $dir add -A
      git -C $dir commit -q -m base
      git -C $dir tag base
      $dir
    }

    # The tree ID of the area before and after an edit of one file.
    function Get-TreeChange([string] $Repo, [string] $Area, [string] $Path) {
      $before = Get-TreeId -Repo $Repo -Area $Area
      Add-Content -LiteralPath (Join-Path $Repo $Path) '# edit'
      $after = Get-TreeId -Repo $Repo -Area $Area
      git -C $Repo checkout -q -- $Path
      @{ Before = $before; After = $after }
    }
  }

  Context 'the backend tree ID' {
    BeforeAll {
      $repo = New-AreaRepo 'tree'
      $script:Changes = @{}
      foreach ($path in 'docs/architecture.md', 'README.md', '.gitignore', 'scripts/verify-stack.ps1', 'backend/x.cs', 'docker-compose.yml') {
        $script:Changes[$path] = Get-TreeChange $repo 'backend' $path
      }
      $script:ToolingChange = Get-TreeChange $repo 'tooling' 'scripts/verify.ps1'
    }
    It 'is equal before and after a change of <Path>' -ForEach $script:NoBackendChange {
      $script:Changes[$Path].After | Should-Be $script:Changes[$Path].Before
    }
    It 'differs after a change of <Path>' -ForEach $script:BackendChange {
      $script:Changes[$Path].After | Should-NotBe $script:Changes[$Path].Before
    }
    It 'the tooling tree ID of the area helper changes with scripts/verify.ps1' {
      $script:ToolingChange.After | Should-NotBe $script:ToolingChange.Before
    }
  }

  Context 'Test-PathInArea' {
    It 'is false for <Path> in the area backend' -ForEach $script:BackendPaths {
      (Test-PathInArea $Path 'backend') | Should-BeFalse
    }
    It 'is true for scripts/a.ps1 in the area tooling' {
      (Test-PathInArea 'scripts/a.ps1' 'tooling') | Should-BeTrue
    }
  }

  Context 'check-handoff.ps1' {
    BeforeAll {
      function New-PlanFolder([string] $Name, [string] $ChangedFile) {
        $folder = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Force $folder | Out-Null
        $plan = @('Cycle: 1', '', '# Plan: sample', '', '## Cycles', '', '### Cycle 1', '', '- [x] Step 1: A change.', "  - Files: ``$ChangedFile``",
          '', '#### Deviations', '', '### Cycle 2', '')
        Set-Content -LiteralPath (Join-Path $folder 'plan.md') $plan
        $folder
      }
      $docsRepo = New-AreaRepo 'handoff-docs'
      Add-Content -LiteralPath (Join-Path $docsRepo 'docs/architecture.md') '# edit'
      $script:DocsResult = Invoke-TestScript $script:CheckHandoff @((New-PlanFolder 'plan-docs' 'docs/architecture.md'), '-Repo', $docsRepo, '-Base', 'base')
      $scriptsRepo = New-AreaRepo 'handoff-scripts'
      Add-Content -LiteralPath (Join-Path $scriptsRepo 'scripts/verify-stack.ps1') '# edit'
      $script:ScriptsResult = Invoke-TestScript $script:CheckHandoff @((New-PlanFolder 'plan-scripts' 'scripts/verify-stack.ps1'), '-Repo', $scriptsRepo, '-Base', 'base')
    }
    It 'passes without a stored result for a change of only docs/architecture.md' {
      $script:DocsResult.Output | Should-BeCollection @()
      $script:DocsResult.Exit | Should-Be 0
    }
    It 'prints only the line of the tooling area for a change of only scripts/verify-stack.ps1' {
      $script:ScriptsResult.Output.Count | Should-Be 1
      $script:ScriptsResult.Output[0] | Should-MatchString '^Cycle 1: the tooling area changed, but no passed run has the current tree'
    }
  }

  Context 'the area mutex' {
    BeforeAll {
      $script:NameOne = Get-AreaMutexName 'D:/x/Repo' 'backend'
      $script:NameTwo = Get-AreaMutexName 'D:\x\Repo\' 'backend'
      $script:NameThree = Get-AreaMutexName 'd:\X\repo' 'backend'
      $script:NameFrontend = Get-AreaMutexName 'D:/x/Repo' 'frontend'
      $script:NameOther = Get-AreaMutexName 'D:/x/Other' 'backend'
      $script:DefinitionFiles = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '../..') -Recurse -File -Filter '*.ps1' |
          Where-Object { $_.FullName.Replace('\', '/') -notmatch '/tests/' -and (Get-Content -Raw -LiteralPath $_.FullName).Contains('HealthyFac-verify-') })
    }
    It 'gives one name to D:/x/Repo, D:\x\Repo\, and d:\X\repo' {
      $script:NameTwo | Should-Be $script:NameOne
      $script:NameThree | Should-Be $script:NameOne
    }
    It 'gives another area another name' { $script:NameFrontend | Should-NotBe $script:NameOne }
    It 'gives another checkout another name' { $script:NameOther | Should-NotBe $script:NameOne }
    It 'has the name formula of 16 hex characters of the repo hash and the area' {
      $script:NameOne | Should-MatchString '^Local\\HealthyFac-verify-[0-9A-F]{16}-backend$'
    }
    It 'holds the text HealthyFac-verify- in exactly 1 .ps1 file outside the tests folders' {
      $script:DefinitionFiles.Count | Should-Be 1
    }
    It 'waits for the mutex 480 seconds' { $script:VerificationLockWait | Should-Be ([TimeSpan]::FromSeconds(480)) }
  }
  Context 'the places of the functions' {
    BeforeAll {

      $claudeRoot = Join-Path $PSScriptRoot '../..'
      $script:ScriptFiles = @(Get-ChildItem -LiteralPath $claudeRoot -Recurse -File -Filter '*.ps1' |
          Where-Object { $_.FullName.Replace('\', '/') -notmatch '/tests/' } |
          ForEach-Object { @{ Name = $_.Name; Text = (Get-Content -Raw -LiteralPath $_.FullName) } })
      $script:RuleFiles = @(Get-ChildItem -LiteralPath (Join-Path $claudeRoot 'rules') -File |
          ForEach-Object { @{ Name = $_.Name; Text = (Get-Content -Raw -LiteralPath $_.FullName) } })
    }
    It 'the scan of the untracked files matches <Text>' -ForEach @(
      @{ Text = "@('ls-files', '-o', '--exclude-standard')" }, @{ Text = 'git ls-files -o --exclude-standard' }, @{ Text = 'git ls-files --others' }) {
      (Test-ListsOthers $Text) | Should-BeTrue
    }
    It 'the scan of the untracked files does not match <Text>' -ForEach @(
      @{ Text = "@('ls-files', '--', $path)" }, @{ Text = 'git diff --name-only -o x' }) {
      (Test-ListsOthers $Text) | Should-BeFalse
    }
    It 'verify-changed.ps1 reads the lock wait from the one constant: no removed variable and no 480 in its texts' {
      $text = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '../verify-changed.ps1')
      @([regex]::Matches($text, [regex]::Escape('$script:VerificationLockWait.TotalSeconds'))).Count | Should-Be 1
      $text.Contains('$lockWait') | Should-BeFalse
      $text.Contains('480') | Should-BeFalse
    }
    It 'cleanup-changed.ps1 reads the lock wait from the one constant: no 480 in its texts' {
      $text = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '../cleanup-changed.ps1')
      @([regex]::Matches($text, [regex]::Escape('$script:VerificationLockWait.TotalSeconds'))).Count | Should-Be 1
      $text.Contains('480') | Should-BeFalse
    }
    It '<Function> is defined in exactly 1 .ps1 file outside the tests folders, and not in checkout-helpers.ps1' -ForEach @(
      @{ Function = 'Get-SarifDiagnostics' }, @{ Function = 'Write-RunResult' }, @{ Function = 'Invoke-RunCommand' }) {
      $definitions = @($script:ScriptFiles | Where-Object { $_.Text -match "(?m)^function $Function\b" })
      $definitions.Count | Should-Be 1
      $definitions[0].Name | Should-NotBe 'checkout-helpers.ps1'
    }
    It 'no script outside the tests folders and no rule file holds <Text>' -ForEach @(
      @{ Text = 'NAMED_INDEX' }, @{ Text = 'Get-NamedIndexArguments' }, @{ Text = 'Get-MaskedCSharp' }, @{ Text = 'Write-HookState' },
      @{ Text = 'Hook check' }, @{ Text = 'claude-verify-tree' }, @{ Text = 'claude-verify-$' }, @{ Text = 'Save-StepState' },
      @{ Text = 'Get-StepChanges' }) {
      $holders = @(@($script:ScriptFiles) + @($script:RuleFiles) | Where-Object { $_.Text.Contains($Text) } | ForEach-Object { $_.Name })
      ($holders -join ', ') | Should-BeEmptyString
    }
  }

  Context 'Get-ChangedPaths' {
    BeforeAll {
      $changedRepo = New-AreaRepo 'changed-paths'
      Add-Content (Join-Path $changedRepo 'README.md') 'edit'
      Remove-Item (Join-Path $changedRepo 'docs/a.md')
      Set-Content (Join-Path $changedRepo 'backend/new.cs') 'class N {}'
      Set-Content (Join-Path $changedRepo 'backend/Üñí-ß.cs') 'class U {}'
      $script:ChangedPaths = @(Get-ChangedPaths $changedRepo 'base')

      $scanFiles = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '../..') -Recurse -File -Filter '*.ps1' |
          Where-Object { $_.FullName.Replace('\', '/') -notmatch '/tests/' -and $_.Name -ne 'checkout-helpers.ps1' })
      $script:ScanLines = @(foreach ($file in $scanFiles) {
          foreach ($line in Get-Content -LiteralPath $file.FullName) {
            if ($line.TrimStart().StartsWith('#')) { continue }
            if ($line.Contains('--name-only') -and -not $line.Contains('--diff-filter')) { "$($file.Name): $($line.Trim())" }
            if (Test-ListsOthers $line) { "$($file.Name): $($line.Trim())" }
          }
        })
    }
    It 'returns a changed tracked file once' { @($script:ChangedPaths | Where-Object { $_ -eq 'README.md' }).Count | Should-Be 1 }
    It 'returns an untracked file once' { @($script:ChangedPaths | Where-Object { $_ -eq 'backend/new.cs' }).Count | Should-Be 1 }
    It 'returns a deleted file once' { @($script:ChangedPaths | Where-Object { $_ -eq 'docs/a.md' }).Count | Should-Be 1 }
    It 'returns a file with a non-ASCII name as raw text' { $script:ChangedPaths | Should-ContainCollection 'backend/Üñí-ß.cs' }
    It 'returns the paths sorted and unique' { ($script:ChangedPaths -join '|') | Should-Be ((@($script:ChangedPaths | Sort-Object -Unique)) -join '|') }
    It 'is the only reader of the changed paths: no script outside checkout-helpers.ps1 lists them itself' {
      ($script:ScanLines -join '; ') | Should-BeEmptyString
    }
  }

  Context "the start state and the folder name" {
    BeforeAll {
      function New-StartRepo([string] $Name) {
        $dir = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Force $dir | Out-Null
        git -C $dir init -q -b feature/one
        git -C $dir config user.email "test@example.com"
        git -C $dir config user.name "Test"
        git -C $dir commit -q --allow-empty -m base
        $dir
      }
    }
    It "converts the branch <Branch> to the folder name <Folder>" -ForEach @(
      @{ Branch = "feature/late-fees"; Folder = "late-fees" }
      @{ Branch = "bug/fix-something"; Folder = "bug-fix-something" }
      @{ Branch = "release/0.9.1"; Folder = "release-0.9.1" }
      @{ Branch = "late-fees"; Folder = "late-fees" }
      @{ Branch = "feature/a/b"; Folder = "a-b" }
      @{ Branch = "Feature/late-fees"; Folder = "Feature-late-fees" }
    ) { ConvertTo-FolderName $Branch | Should-Be $Folder }
    It "reads back the state that Write-StartState wrote" {
      $repo = New-StartRepo "state-roundtrip"
      Write-StartState $repo "feature/one" "quick" $true "origin/develop" ("a" * 40)
      $state = Get-StartState $repo
      $state.Branch | Should-Be "feature/one"
      $state.Kind | Should-Be "quick"
      $state.IsReused | Should-BeTrue
      $state.StartPoint | Should-Be "origin/develop"
      $state.StartSha | Should-Be ("a" * 40)
    }
    It "stores an empty start point and an empty start SHA as null" {
      $repo = New-StartRepo "state-null"
      Write-StartState $repo "feature/one" "spec" $false "" ""
      $state = Get-StartState $repo
      $state.StartPoint | Should-BeNull
      $state.StartSha | Should-BeNull
    }
    It "returns null when no state file exists" {
      Get-StartState (New-StartRepo "state-missing") | Should-BeNull
    }
    It "returns null when the state file holds no JSON" {
      $repo = New-StartRepo "state-bad"
      Set-Content -LiteralPath (Get-StartStatePath $repo) "not json"
      Get-StartState $repo | Should-BeNull
    }
    It "returns the current start state when it names the current branch" {
      $repo = New-StartRepo "state-current"
      Write-StartState $repo "feature/one" "quick" $true "origin/develop" ("a" * 40)
      $state = Get-CurrentStartState $repo
      $state.Branch | Should-Be "feature/one"
      $state.Kind | Should-Be "quick"
      $state.IsReused | Should-BeTrue
      $state.StartPoint | Should-Be "origin/develop"
      $state.StartSha | Should-Be ("a" * 40)
    }
    It "returns no current start state after a switch to another branch" {
      $repo = New-StartRepo "state-current-switch"
      Write-StartState $repo "feature/one" "quick" $true "" ""
      git -C $repo switch -q -c other
      Get-CurrentStartState $repo | Should-BeNull
    }
    It "returns no current start state without a file" {
      Get-CurrentStartState (New-StartRepo "state-current-missing") | Should-BeNull
    }
    It "tests the reused branch only for the current branch with a reused state" {
      $repo = New-StartRepo "state-reused"
      Test-ReusedBranch $repo | Should-BeFalse
      Write-StartState $repo "feature/one" "quick" $true "" ""
      Test-ReusedBranch $repo | Should-BeTrue
      git -C $repo switch -q -c other
      Test-ReusedBranch $repo | Should-BeFalse
      Write-StartState $repo "other" "quick" $false "" ""
      Test-ReusedBranch $repo | Should-BeFalse
    }
  }
}
