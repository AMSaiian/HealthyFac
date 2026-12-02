#Requires -Version 7
# Cases of the shared helpers of .claude/hooks/checkout-helpers.ps1: the test areas (the tree ID of an area, the
# path test of an area) and their use by check-handoff.ps1.
# Covers: .claude/hooks/checkout-helpers.ps1, .claude/check-handoff.ps1, .claude/tests/test-helpers.ps1, .claude/plan-sections.ps1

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
}
