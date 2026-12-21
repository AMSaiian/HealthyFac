#Requires -Version 7
# Deterministic check of the frontend stage of the Stop hook (verify-changed.ps1) with a fake npx and a fake npm.
#
# Cases:
# - Frontend Prettier and lint: the step formats changed files, including .webmanifest.
# - Lint output filter: a lint line without a capital S reaches the output. With the old pattern S in a copy of the
#   hook, the same lint line is lost (proof).
# - A failed lint is stored as the result of the tree: a second stop at the same tree formats nothing; after an edit of a
#   frontend file, the next stop formats again. With the result check switched off in a copy of the hook, the second stop
#   formats again (proof).
# - A stop with changes only under frontend/ completes while another process holds the backend mutex and starts no backend step.
# - A project without node_modules: a stop with web files in frontend/ and keycloak-theme/ and no keycloak-theme/node_modules
#   lints and formats only frontend/ and reports its lint failure; the failure is stored as the result of the tree, so a second
#   stop prints nothing; a passing lint stores no result. With the early return for any missing project in a copy of the
#   stage, the same stop reports no lint failure (proof). A project without node_modules makes the stop exit 2 with a
#   missing line.
# Covers: .claude/hooks/verify-changed.ps1, .claude/hooks/checkout-helpers.ps1, .claude/hooks/command-line-batches.ps1, .claude/hooks/cleanup-changed.ps1, .claude/hooks/record-turn-start.ps1, .claude/tests/test-helpers.ps1, .claude/hooks/area-verification.ps1, .claude/run-helpers.ps1, .claude/format-changed.ps1

Describe 'verify-changed.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    . (Join-Path $script:HooksDir 'checkout-helpers.ps1')
    Install-FakeTools $TestDrive -DotnetMode Flow
    $script:LintLine = '3:7  error  foo  42'
  }

  AfterAll {
    Remove-FakeTools
  }

  Context 'Frontend Prettier and lint' {
    BeforeAll {
      $repo = New-FrontendRepo 'prettier-plain'
      $script:PlainResult = Invoke-Hook $repo
      $script:PlainA = Test-Prettiered $repo 'a'
      $script:PlainB = Test-Prettiered $repo 'b'

      $repo = New-FrontendRepo 'prettier-manifest'
      New-Item -ItemType Directory -Force (Join-Path $repo 'frontend/public') | Out-Null
      '{ "name": "x" }' | Set-Content (Join-Path $repo 'frontend/public/site.webmanifest')
      [void](Invoke-Hook $repo)
      $script:Manifest = Get-Content (Join-Path $repo 'frontend/public/site.webmanifest') -Raw
    }
    It 'The frontend step formats the changed files' {
      $script:PlainA | Should-BeTrue
      $script:PlainB | Should-BeTrue
      Should-BeFalsy -Actual $script:PlainResult.Output
    }
    It 'The frontend step formats a changed .webmanifest file' {
      $script:Manifest | Should-MatchString '// PRETTIER'
    }
  }

  Context 'Lint output filter' {
    BeforeAll {
      $repo = New-FrontendRepo 'lint-line'
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:Result = Invoke-Hook $repo
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }

      $oldFilter = New-ModifiedHooks 'old-lint-filter' 'area-verification.ps1' `
        "`$_ -match '\S' -and" "`$_ -match 'S' -and"
      $repo = New-FrontendRepo 'proof-lint-line'
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:ProofResult = Invoke-Hook $repo 'test' $oldFilter
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }
    }
    It 'A lint line without a capital S reaches the output' {
      $script:Result.ExitCode | Should-Be 2
      $script:Result.Output.Contains($script:LintLine) | Should-BeTrue
    }
    It 'Proof: with the old pattern S, the same lint line is lost' {
      $script:ProofResult.Output.Contains($script:LintLine) | Should-BeFalse
    }
  }

  Context 'A failed lint is stored as the result of the tree' {
    BeforeAll {
      function Invoke-LintStop([string] $Repo, [string] $Session, [string] $Hooks = $script:HooksDir) {
        try {
          $env:FAKE_LINT_OUTPUT = $script:LintLine
          Invoke-Hook $Repo $Session $Hooks
        } finally {
          Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
        }
      }

      $repo = New-FrontendRepo 'lint-keeps-result'
      $script:LintFirst = Invoke-LintStop $repo 's1'
      $script:FirstCount = Get-MarkCount (Join-Path $repo 'frontend/src/a.ts') '// PRETTIER'
      $script:LintSecond = Invoke-LintStop $repo 's2'
      $script:SecondCount = Get-MarkCount (Join-Path $repo 'frontend/src/a.ts') '// PRETTIER'
      Add-Content (Join-Path $repo 'frontend/src/a.ts') '// an edit'
      [void](Invoke-LintStop $repo 's3')
      $script:EditCount = Get-MarkCount (Join-Path $repo 'frontend/src/a.ts') '// PRETTIER'

      $noCheck = New-ModifiedHooks 'lint-no-result-check' 'verify-changed.ps1' 'if ($isVerified) { continue }' 'if ($false) { continue }'
      $repo = New-FrontendRepo 'proof-lint-result'
      [void](Invoke-LintStop $repo 's1' $noCheck)
      [void](Invoke-LintStop $repo 's2' $noCheck)
      $script:ProofCount = Get-MarkCount (Join-Path $repo 'frontend/src/a.ts') '// PRETTIER'
    }
    It 'a lint failure blocks the first stop and formats the changed files once' {
      $script:LintFirst.ExitCode | Should-Be 2
      $script:FirstCount | Should-Be 1
    }
    It 'a second stop at the same tree formats nothing and prints nothing' {
      $script:LintSecond.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:LintSecond.Output
      $script:SecondCount | Should-Be 1
    }
    It 'after an edit of a frontend file, the next stop formats again' {
      $script:EditCount | Should-Be 2
    }
    It 'Proof: with the result check switched off, the second stop formats the same files again' {
      $script:ProofCount | Should-Be 2
    }
  }

  Context 'A frontend-only stop and the backend mutex' {
    BeforeAll {
      $repo = New-FrontendRepo 'frontend-only'
      git -C $repo checkout -- backend
      $holder = Start-MutexHolder $repo 'backend'
      $argsLog = Join-Path $TestDrive 'frontend-only.log'
      New-Item -ItemType File $argsLog | Out-Null
      try {
        $env:FAKE_ARGS_LOG = $argsLog
        $script:OnlyResult = Invoke-Hook $repo
      } finally {
        Remove-Item Env:FAKE_ARGS_LOG -ErrorAction SilentlyContinue
        Stop-MutexHolder $holder
      }
      $script:OnlyBuilds = @(Get-Content $argsLog | Where-Object { $_ -like 'dotnet build*' }).Count
      $script:OnlyFormatted = Test-Prettiered $repo 'a'
    }
    It 'a stop with changes only under frontend/ completes while another process holds the backend mutex' {
      $script:OnlyResult.ExitCode | Should-Be 0
      $script:OnlyFormatted | Should-BeTrue
    }
    It 'a stop with changes only under frontend/ starts no backend step' { $script:OnlyBuilds | Should-Be 0 }
  }

  Context 'A project without node_modules' {
    BeforeAll {
      function New-TwoProjectRepo([string] $Name) {
        $repo = New-FrontendRepo $Name
        New-Item -ItemType Directory -Force (Join-Path $repo 'keycloak-theme/src') | Out-Null
        'export const t = 1;' | Set-Content (Join-Path $repo 'keycloak-theme/src/t.ts')
        git -C $repo add keycloak-theme 2>&1 | Out-Null
        git -C $repo commit -q -m theme 2>&1 | Out-Null
        Add-Content (Join-Path $repo 'keycloak-theme/src/t.ts') '// edited'
        $repo
      }

      $repo = New-TwoProjectRepo 'two-projects'
      git -C $repo checkout -- backend
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:Partial = Invoke-Hook $repo
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }
      $script:PartialFormatted = Test-Prettiered $repo 'a'
      $script:ThemeFormatted = (Get-Content (Join-Path $repo 'keycloak-theme/src/t.ts') -Raw) -match '// PRETTIER'
      $script:PartialStored = Read-StoredResult $repo 'frontend' 'verify'
      $script:PartialTree = Get-TreeId -Repo $repo -Area frontend
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:PartialSecond = Invoke-Hook $repo 's2'
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }

      $repo = New-TwoProjectRepo 'two-projects-pass'
      git -C $repo checkout -- backend
      $script:PassResult = Invoke-Hook $repo
      $script:PassStored = Read-StoredResult $repo 'frontend' 'verify'

      $script:MissingLine = 'keycloak-theme/node_modules is missing: run npm ci in keycloak-theme'
      $repo = New-TwoProjectRepo 'theme-only'
      git -C $repo checkout -- backend frontend
      $themeLog = Join-Path $TestDrive 'theme-only.log'
      New-Item -ItemType File $themeLog | Out-Null
      try {
        $env:FAKE_LOG = $themeLog
        $script:ThemeOnlyFirst = Invoke-Hook $repo 'theme1'
        $script:ThemeOnlyStored = Read-StoredResult $repo 'frontend' 'verify'
        $script:ThemeOnlyNpm = @(Get-Content $themeLog | Where-Object { $_ -like 'npm *' })
        $script:ThemeOnlySecond = Invoke-Hook $repo 'theme2'
        New-Item -ItemType Directory -Force (Join-Path $repo 'keycloak-theme/node_modules') | Out-Null
        $script:ThemeOnlyThird = Invoke-Hook $repo 'theme3'
        $script:ThemeOnlyLog = @(Get-Content $themeLog)
      } finally {
        Remove-Item Env:FAKE_LOG -ErrorAction SilentlyContinue
      }

      $earlyReturn = New-ModifiedHooks 'early-unverified' 'area-verification.ps1' '-and ($Always -or $missing.Count -eq $projects.Count)' ''
      $repo = New-TwoProjectRepo 'two-projects-proof'
      git -C $repo checkout -- backend
      try {
        $env:FAKE_LINT_OUTPUT = $script:LintLine
        $script:EarlyProof = Invoke-Hook $repo 'test' $earlyReturn
      } finally {
        Remove-Item Env:FAKE_LINT_OUTPUT -ErrorAction SilentlyContinue
      }
    }
    It 'a stop with web files in both projects and no node_modules in keycloak-theme reports the lint failure of frontend' {
      $script:Partial.ExitCode | Should-Be 2
      $script:Partial.Output.Contains($script:LintLine) | Should-BeTrue
      $script:Partial.Output.IndexOf($script:MissingLine) | Should-BeGreaterThan $script:Partial.Output.IndexOf($script:LintLine)
    }
    It 'that stop formats the frontend file and not the keycloak-theme file' {
      $script:PartialFormatted | Should-BeTrue
      $script:ThemeFormatted | Should-BeFalse
    }
    It 'that stop stores a fail result with the tree of the area' {
      $script:PartialStored.status | Should-Be 'fail'
      $script:PartialStored.tree | Should-Be $script:PartialTree
    }
    It 'a second stop at the same tree exits 0 and prints nothing' {
      $script:PartialSecond.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $script:PartialSecond.Output
    }
    It 'a stop with a passing lint of frontend and no node_modules in keycloak-theme exits 2 with the missing line and stores no result' {
      $script:PassResult.ExitCode | Should-Be 2
      $script:PassResult.Output.Contains($script:MissingLine) | Should-BeTrue
      $script:PassStored | Should-BeNull
    }
    It 'a stop with only keycloak-theme files and no node_modules exits 2 with the missing line, stores no result, and calls no npm' {
      $script:ThemeOnlyFirst.ExitCode | Should-Be 2
      $script:ThemeOnlyFirst.Stderr.Contains($script:MissingLine) | Should-BeTrue
      $script:ThemeOnlyStored | Should-BeNull
      $script:ThemeOnlyNpm.Count | Should-Be 0
    }
    It 'a second stop at the same tree exits 2 with the same line' {
      $script:ThemeOnlySecond.ExitCode | Should-Be 2
      $script:ThemeOnlySecond.Stderr.Contains($script:MissingLine) | Should-BeTrue
    }
    It 'after node_modules exists, the next stop lints keycloak-theme' {
      $script:ThemeOnlyThird.ExitCode | Should-Be 0
      $script:ThemeOnlyLog | Should-ContainCollection 'npm run lint @ keycloak-theme'
    }
    It 'Proof: with the early return for any missing project, the same stop reports no lint failure' {
      $script:EarlyProof.ExitCode | Should-Be 2
      $script:EarlyProof.Output.Contains($script:LintLine) | Should-BeFalse
    }
  }
}
