#Requires -Version 7
# Deterministic check of the reviewer PreToolUse hook (reviewer-write-scope.ps1): it allows review.md outside the repo
# and a scratch file in artifacts/claude-review/ of the checkout, and it denies a repo file, a review.md inside the repo or
# one of its worktrees, another file outside the repo, a notebook, and a call without a file.
# Covers: .claude/hooks/reviewer-write-scope.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1

BeforeDiscovery {
  # Base: the folder of the path (repo, tree = a worktree of the repo, feature = the feature folder outside the repo).
  # Rel is appended with Join-Path, Suffix as text. Upper writes the path with backslashes and in upper case.
  $script:WriteCases = @(
    @{ Base = 'feature'; Rel = 'review.md'; Exit = 0; Name = 'allows review.md in the feature folder outside the repo' },
    @{ Base = 'repo'; Rel = 'backend/App/A.cs'; Exit = 2; Name = 'denies a repo file' },
    @{ Base = 'repo'; Rel = 'review.md'; Exit = 2; Name = 'denies a review.md inside the repo' },
    @{ Base = 'tree'; Rel = 'docs/review.md'; Exit = 2; Name = 'denies a review.md in a new folder of a worktree of the repo' },
    @{ Base = 'feature'; Rel = 'plan.md'; Exit = 2; Name = 'denies plan.md in the feature folder' },
    @{ Base = 'repo'; Rel = 'artifacts/claude-review/check.ps1'; Exit = 0; Name = 'allows a scratch file in artifacts/claude-review/ of the checkout' },
    @{ Base = 'repo'; Rel = 'artifacts/other.txt'; Exit = 2; Name = 'denies a file in artifacts/ outside claude-review/' },
    @{ Base = 'repo'; Rel = 'artifacts/claude-review'; Suffix = '/../x.txt'; Exit = 2; Name = 'denies a path that leaves artifacts/claude-review/ with ..' },
    @{ Base = 'repo'; Rel = 'artifacts/claude-review/check.ps1'; IsUpper = $true; Exit = 0; Name = 'allows the scratch folder with backslashes and another letter case' })
  foreach ($case in $script:WriteCases) {
    if (-not $case.ContainsKey('Suffix')) { $case.Suffix = '' }
    if (-not $case.ContainsKey('IsUpper')) { $case.IsUpper = $false }
  }
}

Describe 'reviewer-write-scope.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    $script:Repo = New-TestRepo 'write-scope'
    $scopeTree = Join-Path $TestDrive 'write-scope-feature'
    git -C $script:Repo worktree add -q $scopeTree -b feature/scope 2>&1 | Out-Null
    $featureFolder = Join-Path $TestDrive 'specs/HealthyFac/scope'
    New-Item -ItemType Directory -Force $featureFolder | Out-Null
    $script:Bases = @{ repo = $script:Repo; tree = $scopeTree; feature = $featureFolder }

    function Invoke-WriteHook([hashtable] $Fields) {
      Invoke-Hook $script:Repo 's1' $script:HooksDir 'reviewer-write-scope.ps1' -Fields (@{ hook_event_name = 'PreToolUse' } + $Fields)
    }
  }

  Context 'Reviewer write scope' {
    It 'The reviewer write hook <Name>' -ForEach $script:WriteCases {
      $path = (Join-Path $script:Bases[$Base] $Rel) + $Suffix
      if ($IsUpper) { $path = ($path -replace '/', '\').ToUpperInvariant() }
      $result = Invoke-WriteHook @{ tool_name = 'Write'; tool_input = @{ file_path = $path; content = 'x' } }
      $result.ExitCode | Should-Be $Exit
    }
    It 'The reviewer write hook denies a notebook in the repo' {
      $result = Invoke-WriteHook @{ tool_name = 'NotebookEdit'; tool_input = @{ notebook_path = (Join-Path $script:Repo 'n.ipynb') } }
      $result.ExitCode | Should-Be 2
    }
    It 'The reviewer write hook denies a call without a file' {
      $result = Invoke-WriteHook @{ tool_name = 'Write' }
      $result.ExitCode | Should-Be 2
    }
    It 'The repository ignores artifacts/claude-review/' {
      $realRoot = Split-Path (Split-Path $script:HooksDir -Parent) -Parent
      git -C $realRoot check-ignore -q artifacts/claude-review/x.ps1
      $LASTEXITCODE | Should-Be 0
    }
  }
}
