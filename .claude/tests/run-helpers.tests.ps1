#Requires -Version 7
# Deterministic check of Get-AreaRunNeeds and Get-RunNeedProblems of run-helpers.ps1: which areas need a run, which run kind
# satisfies the need, and the problem lines of check-handoff.ps1. It builds one throw-away git repository.
#
# Cases:
# - An unchanged area needs no run. In the last cycle a changed backend or frontend area needs a full run; every other
#   changed area needs an affected run (a full run also satisfies it).
# - A result of another tree, a failed result, a Filtered run, a Verification, and a file that is no JSON never satisfy a need.
# Covers: .claude/run-helpers.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

Describe 'run-helpers.ps1 run needs' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'run-helpers.ps1')

    $script:Repo = New-Repo 'needs'
    foreach ($file in 'backend/x.cs', 'frontend/app.ts', '.claude/a.ps1') {
      New-Item -ItemType Directory -Force (Split-Path (Join-Path $script:Repo $file) -Parent) | Out-Null
      Set-Content (Join-Path $script:Repo $file) 'base'
    }
    Save-Commit $script:Repo 'base'
    git -C $script:Repo tag base
    Add-Content (Join-Path $script:Repo 'backend/x.cs') '// edit'
    Add-Content (Join-Path $script:Repo '.claude/a.ps1') '# edit'
    $script:BackendTree = Get-TreeId -Repo $script:Repo -Area backend
    $script:ToolingTree = Get-TreeId -Repo $script:Repo -Area tooling

    # Replaces the stored results by the given ones (Mode, Area, Tree, Status) and reads the needs of the repo by area.
    function Get-Needs([object[]] $Results, [bool] $IsLastCycle) {
      $folder = Join-Path $script:Repo '.git/claude-runs'
      if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }
      foreach ($result in $Results) {
        if ($result.Mode -eq 'broken') {
          New-Item -ItemType Directory -Force $folder | Out-Null
          Set-Content (Join-Path $folder "result-$($result.Area)-full.json") '{ this is no json'
        } else {
          $status = if ($result.ContainsKey('Status')) { $result.Status } else { 'pass' }
          Write-CaseResult $script:Repo $result.Mode $result.Area $result.Tree $status
        }
      }
      $table = @{}
      foreach ($need in @(Get-AreaRunNeeds -Repo $script:Repo -Base base -IsLastCycle $IsLastCycle)) { $table[$need.Area] = $need }
      $table
    }

    $script:Bare = Get-Needs @() $true
    $script:FullDone = Get-Needs @(@{ Mode = 'full'; Area = 'backend'; Tree = $script:BackendTree }) $true
    $script:AffectedOnly = Get-Needs @(@{ Mode = 'affected'; Area = 'backend'; Tree = $script:BackendTree }) $true
    $script:EarlierBare = Get-Needs @() $false
    $script:EarlierAffected = Get-Needs @(@{ Mode = 'affected'; Area = 'backend'; Tree = $script:BackendTree }) $false
    $script:EarlierFull = Get-Needs @(@{ Mode = 'full'; Area = 'backend'; Tree = $script:BackendTree }) $false
    $script:ToolingAffected = Get-Needs @(@{ Mode = 'affected'; Area = 'tooling'; Tree = $script:ToolingTree }) $true
    $script:Filtered = Get-Needs @(@{ Mode = 'filtered'; Area = 'backend'; Tree = $script:BackendTree }) $false
    $script:Verify = Get-Needs @(@{ Mode = 'verify'; Area = 'backend'; Tree = $script:BackendTree }) $false
    $script:Stale = Get-Needs @(@{ Mode = 'full'; Area = 'backend'; Tree = 'oldtree' }) $true
    $script:Failed = Get-Needs @(@{ Mode = 'full'; Area = 'backend'; Tree = $script:BackendTree; Status = 'fail' }) $true
    $script:Broken = Get-Needs @(@{ Mode = 'broken'; Area = 'backend' }) $true
    $script:Problems = @(Get-RunNeedProblems -Cycle 3 -Needs @($script:Bare['backend'], $script:Bare['frontend'], $script:EarlierBare['tooling']))
  }

  It 'an unchanged area needs no run and is satisfied' {
    $script:Bare['frontend'].IsChanged | Should-BeFalse
    $script:Bare['frontend'].Need | Should-Be 'none'
    $script:Bare['frontend'].IsSatisfied | Should-BeTrue
  }
  It 'a changed area has the current tree of the area' {
    $script:Bare['backend'].IsChanged | Should-BeTrue
    $script:Bare['backend'].Tree | Should-Be $script:BackendTree
  }
  It 'in the last cycle a changed backend area needs a full run' {
    $script:Bare['backend'].Need | Should-Be 'full'
    $script:Bare['backend'].IsSatisfied | Should-BeFalse
  }
  It 'in the last cycle a passed Full run of the current tree satisfies the need of the backend' {
    $script:FullDone['backend'].IsSatisfied | Should-BeTrue
  }
  It 'in the last cycle an Affected run does not satisfy the need of the backend' {
    $script:AffectedOnly['backend'].IsSatisfied | Should-BeFalse
  }
  It 'in an earlier cycle a changed area needs an affected run' {
    $script:EarlierBare['backend'].Need | Should-Be 'affected'
    $script:EarlierBare['backend'].IsSatisfied | Should-BeFalse
  }
  It 'in an earlier cycle a passed Affected run of the current tree satisfies the need' {
    $script:EarlierAffected['backend'].IsSatisfied | Should-BeTrue
  }
  It 'in an earlier cycle a passed Full run of the current tree satisfies the need too' {
    $script:EarlierFull['backend'].IsSatisfied | Should-BeTrue
  }
  It 'in the last cycle a changed tooling area needs an affected run only' {
    $script:Bare['tooling'].Need | Should-Be 'affected'
    $script:ToolingAffected['tooling'].IsSatisfied | Should-BeTrue
  }
  It 'a Filtered run never satisfies a need' { $script:Filtered['backend'].IsSatisfied | Should-BeFalse }
  It 'a Verification never satisfies a need' { $script:Verify['backend'].IsSatisfied | Should-BeFalse }
  It 'a result of another tree does not satisfy a need' { $script:Stale['backend'].IsSatisfied | Should-BeFalse }
  It 'a failed result does not satisfy a need' { $script:Failed['backend'].IsSatisfied | Should-BeFalse }
  It 'a result file that is no JSON counts as no result' { $script:Broken['backend'].IsSatisfied | Should-BeFalse }
  It 'a missing need holds the command that satisfies it' {
    $script:Bare['backend'].Command | Should-Be 'pwsh .claude/run-area.ps1 -Area backend'
    $script:Bare['tooling'].Command | Should-Be 'pwsh .claude/run-tests.ps1 -Area tooling -Changed'
    Should-BeNull -Actual $script:Bare['frontend'].Command
  }
  It 'Get-RunNeedProblems gives one line for each unsatisfied need, as check-handoff.ps1 prints it today' {
    $script:Problems.Count | Should-Be 2
    $script:Problems[0] | Should-Be "Cycle 3: the backend area changed, but no passed full run has the current tree $($script:BackendTree). Run pwsh .claude/run-area.ps1 -Area backend."
    $script:Problems[1] | Should-Be "Cycle 3: the tooling area changed, but no passed run has the current tree $($script:ToolingTree). Run pwsh .claude/run-tests.ps1 -Area tooling -Changed."
  }
}
