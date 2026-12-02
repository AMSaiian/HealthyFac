#Requires -Version 7
# Deterministic check of tree-id.ps1. It builds throw-away git repositories and runs the real script.
#
# Cases:
# - The same ID twice without a change; a new ID after an edit of a tracked file, a new untracked file, and a deletion; an
#   ignored file changes nothing; the index, the status, and HEAD are the same before and after; it works in a git worktree.
# - -Area with -Ref of the base works when the branch has a commit after the base.
# - The tooling area: .claude/, CLAUDE.md, and scripts/ only; the backend ID ignores .claude/ and CLAUDE.md.
# Covers: .claude/tree-id.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

BeforeDiscovery {
  $script:AreaCases = 'backend', 'frontend' | ForEach-Object { @{ Area = $_; Base = '<base>' } }
  $script:ToolFiles = '.claude/tool.ps1', 'CLAUDE.md' | ForEach-Object { @{ ToolFile = $_ } }
}

Describe 'tree-id.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    $script:IdPattern = '^[0-9a-f]{40}$'
  }

  Context 'the tree ID of a checkout' {
    BeforeAll {
      $repo = New-Repo 'tree'
      Set-Content (Join-Path $repo '.gitignore') '*.log'
      New-Item -ItemType Directory -Force (Join-Path $repo 'src') | Out-Null
      Set-Content (Join-Path $repo 'src/a.cs') 'class A {}'
      Set-Content (Join-Path $repo 'src/b.cs') 'class B {}'
      Save-Commit $repo 'base'

      $script:First = Get-ScriptTreeId $ScriptsDir $repo
      $script:Second = Get-ScriptTreeId $ScriptsDir $repo

      Add-Content (Join-Path $repo 'src/a.cs') '// edit'
      $script:AfterEdit = Get-ScriptTreeId $ScriptsDir $repo

      Set-Content (Join-Path $repo 'src/c.cs') 'class C {}'
      $script:AfterNew = Get-ScriptTreeId $ScriptsDir $repo

      Remove-Item (Join-Path $repo 'src/b.cs')
      $script:AfterDelete = Get-ScriptTreeId $ScriptsDir $repo

      Set-Content (Join-Path $repo 'noise.log') 'ignored'
      $script:AfterIgnored = Get-ScriptTreeId $ScriptsDir $repo

      $script:Before = Get-RepoState $repo
      [void](Get-ScriptTreeId $ScriptsDir $repo)
      $script:After = Get-RepoState $repo

      Save-Commit $repo 'second'
      $worktree = Join-Path $TestDrive 'tree-worktree'
      git -C $repo worktree add -q -b other $worktree
      $script:WorktreeFirst = Get-ScriptTreeId $ScriptsDir $worktree
      Set-Content (Join-Path $worktree 'src/w.cs') 'class W {}'
      $script:WorktreeAfter = Get-ScriptTreeId $ScriptsDir $worktree
      $script:MainId = Get-ScriptTreeId $ScriptsDir $repo
    }
    It 'the output is one tree ID' { $script:First | Should-MatchString $script:IdPattern }
    It 'the same ID twice without a change' {
      $script:First | Should-MatchString $script:IdPattern
      $script:Second | Should-Be $script:First
    }
    It 'a new ID after an edit of a tracked file' {
      $script:AfterEdit | Should-MatchString $script:IdPattern
      $script:AfterEdit | Should-NotBe $script:First
    }
    It 'a new ID after a new untracked file' {
      $script:AfterNew | Should-MatchString $script:IdPattern
      $script:AfterNew | Should-NotBe $script:AfterEdit
    }
    It 'a new ID after a deletion' {
      $script:AfterDelete | Should-MatchString $script:IdPattern
      $script:AfterDelete | Should-NotBe $script:AfterNew
    }
    It 'an ignored file changes nothing' {
      $script:AfterDelete | Should-MatchString $script:IdPattern
      $script:AfterIgnored | Should-Be $script:AfterDelete
    }
    It 'the index, the status, HEAD, and the refs are the same before and after' {
      foreach ($key in $script:Before.Keys) { $script:After[$key] | Should-Be $script:Before[$key] }
    }
    It 'nothing is staged after the run' { $script:Before.Cached | Should-BeEmptyString }
    It 'it works in a git worktree' {
      $script:WorktreeFirst | Should-MatchString $script:IdPattern
      $script:WorktreeAfter | Should-MatchString $script:IdPattern
      $script:WorktreeAfter | Should-NotBe $script:WorktreeFirst
    }
    It 'the worktree and the main checkout give the same ID for the same content' {
      $script:WorktreeFirst | Should-MatchString $script:IdPattern
      $script:MainId | Should-Be $script:WorktreeFirst
    }
  }

  Context 'an area with a ref' {
    BeforeAll {
      $areaRepo = New-Repo 'tree-area-ref'
      New-Item -ItemType Directory -Force (Join-Path $areaRepo 'src'), (Join-Path $areaRepo 'frontend') | Out-Null
      Set-Content (Join-Path $areaRepo 'src/a.cs') 'class A {}'
      Set-Content (Join-Path $areaRepo 'frontend/app.ts') 'export const a = 1;'
      Save-Commit $areaRepo 'base'
      $areaBase = git -C $areaRepo rev-parse HEAD
      Add-Content (Join-Path $areaRepo 'src/a.cs') '// committed'
      Add-Content (Join-Path $areaRepo 'frontend/app.ts') '// committed'
      Save-Commit $areaRepo 'feature'
      $script:AtBase = @{}
      foreach ($area in 'backend', 'frontend') {
        $script:AtBase[$area] = Invoke-Script $ScriptsDir 'tree-id.ps1' @('-Repo', $areaRepo, '-Area', $area, '-Ref', $areaBase)
      }
    }
    It '-Area <Area> -Ref <Base> works when the branch has a commit after the base' -ForEach $script:AreaCases {
      $script:AtBase[$Area].Exit | Should-Be 0
      ($script:AtBase[$Area].Output -join '').Trim() | Should-MatchString $script:IdPattern
    }
  }

  Context 'the tooling area' {
    BeforeAll {
      $toolRepo = New-Repo 'tree-tooling'
      foreach ($folder in 'src', '.claude', 'scripts') { New-Item -ItemType Directory -Force (Join-Path $toolRepo $folder) | Out-Null }
      Set-Content (Join-Path $toolRepo 'src/a.cs') 'class A {}'
      Set-Content (Join-Path $toolRepo '.claude/tool.ps1') 'Write-Host 1'
      Set-Content (Join-Path $toolRepo 'scripts/verify.ps1') 'Write-Host 1'
      Set-Content (Join-Path $toolRepo 'CLAUDE.md') 'rules'
      Save-Commit $toolRepo 'base'
      $script:ToolingBefore = Get-AreaTreeId $ScriptsDir $toolRepo 'tooling'
      $backendBefore = Get-AreaTreeId $ScriptsDir $toolRepo 'backend'
      Add-Content (Join-Path $toolRepo 'src/a.cs') '// edit'
      $script:ToolingAfterBackendEdit = Get-AreaTreeId $ScriptsDir $toolRepo 'tooling'
      $script:BackendAfterBackendEdit = Get-AreaTreeId $ScriptsDir $toolRepo 'backend'
      $script:BackendBefore = $backendBefore
      $toolingMark = Get-AreaTreeId $ScriptsDir $toolRepo 'tooling'
      Add-Content (Join-Path $toolRepo 'scripts/verify.ps1') '# edit'
      $script:ToolingMark = $toolingMark
      $script:ToolingAfterScripts = Get-AreaTreeId $ScriptsDir $toolRepo 'tooling'
      $script:BackendMid = Get-AreaTreeId $ScriptsDir $toolRepo 'backend'
      $script:ToolChanges = @{}
      foreach ($toolFile in '.claude/tool.ps1', 'CLAUDE.md') {
        $mark = Get-AreaTreeId $ScriptsDir $toolRepo 'tooling'
        Add-Content (Join-Path $toolRepo $toolFile) '# edit'
        $script:ToolChanges[$toolFile] = @{ Mark = $mark; After = (Get-AreaTreeId $ScriptsDir $toolRepo 'tooling') }
      }
      $script:BackendEnd = Get-AreaTreeId $ScriptsDir $toolRepo 'backend'
    }
    It 'the tooling tree ID does not change with a backend file' {
      $script:ToolingBefore | Should-MatchString $script:IdPattern
      $script:ToolingAfterBackendEdit | Should-Be $script:ToolingBefore
    }
    It 'the backend tree ID changes with a backend file' { $script:BackendAfterBackendEdit | Should-NotBe $script:BackendBefore }
    It 'the tooling tree ID changes with scripts/verify.ps1' { $script:ToolingAfterScripts | Should-NotBe $script:ToolingMark }
    It 'the tooling tree ID changes with <ToolFile>' -ForEach $script:ToolFiles {
      $script:ToolChanges[$ToolFile].After | Should-NotBe $script:ToolChanges[$ToolFile].Mark
    }
    It 'the backend tree ID does not change with .claude/ or CLAUDE.md' { $script:BackendEnd | Should-Be $script:BackendMid }
  }
}
