#Requires -Version 7
# Deterministic check of the functions of plan-sections.ps1: the commit group of a path, the cycle of a plan, the browser
# check mark, the commit lines, the commit problems, the Fixup entries of steps and of inline fixes, the Fixup problems,
# the fixup-only cycle, and the reviewed mark.
# Covers: .claude/plan-sections.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

BeforeDiscovery {
  $script:GroupCases = @(
    @('.claude/check-plan.ps1', 'tooling'), @('scripts/verify-stack.ps1', 'tooling'), @('CLAUDE.md', 'tooling'),
    @('docs/architecture.md', 'docs'), @('README.md', 'docs'), @('backend/src/a.cs', 'code'),
    @('frontend/src/app.ts', 'code')) | ForEach-Object { @{ Path = $_[0]; Group = $_[1] } }
  $script:MarkCases = @(
    @('- [!] Step 5: Browser check of the page. WAITING: no Chrome; retried: once', 'waiting'),
    @('- [!] Step 5: Browser check of the page. BLOCKED: flow 2 failed', 'blocked'),
    @('- [!] Step 5: Run the tests. WAITING: step 4', $null),
    @('- [ ] Step 5: Browser check of the page.', $null)) | ForEach-Object { @{ Line = $_[0]; Value = $_[1]; Expected = "$($_[1])" } }
  $script:ProblemCases = @(
    @('no commit line', @(), 'no Commit line.'),
    @('an unknown group', @(, @('tests', 'feature(sample): added b')), "unknown Commit group 'tests'"),
    @('two lines of one group', @(@('code', 'feature(sample): a'), @('code', 'feature(sample): b')), "2 Commit lines for the group 'code'"),
    @('a subject in upper case', @(, @('code', 'Feature(sample): Added b')), 'is not ''<feature|bug>'),
    @('a tooling subject without setup', @(, @('tooling', 'feature(sample): added b')), 'needs the category setup'),
    @('a docs subject without docs', @(, @('docs', 'feature(sample): added b')), 'needs the category docs')) |
      ForEach-Object { @{ Name = $_[0]; Commits = $_[1]; Expected = $_[2] } }
}

Describe 'plan-sections.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')
    . (Join-Path $ScriptsDir 'plan-sections.ps1')
    function New-Commit([string] $Group, [string] $Subject) { [pscustomobject]@{ Group = $Group; Subject = $Subject } }
  }

  Context 'the commit group of a path' {
    It 'the commit group of <Path> is <Group>' -ForEach $script:GroupCases {
      (Get-CommitGroup $Path) | Should-Be $Group
    }
  }

  Context 'the cycle of a plan' {
    BeforeAll {
      $script:CycleLines = @('Cycle: 1', '', '### Cycle 1', 'Spec: a', '', '### Cycle 2', 'Spec: b')
    }
    It 'cycle 0 reads the Cycle: line of plan.md' { (Get-PlanCycle $script:CycleLines 0).Number | Should-Be 1 }
    It 'cycle 0 without a Cycle: line takes the highest cycle' {
      (Get-PlanCycle ($script:CycleLines | Select-Object -Skip 1) 0).Number | Should-Be 2
    }
    It 'Test-LastCycle is false when the plan has a section for the next cycle' { (Test-LastCycle $script:CycleLines 1) | Should-BeFalse }
    It 'Test-LastCycle is true when the plan has no section for the next cycle' { (Test-LastCycle $script:CycleLines 2) | Should-BeTrue }
  }

  Context 'the browser check mark' {
    It 'Get-BrowserCheckMark returns ''<Expected>'' for ''<Line>''' -ForEach $script:MarkCases {
      $mark = Get-BrowserCheckMark -Step ([pscustomobject]@{ Mark = $Line.Substring(3, 1); Number = '5'; Lines = @($Line) })
      Should-Be -Actual $mark -Expected $Value
    }
  }

  Context 'the commit lines' {
    BeforeAll {
      $commitSection = @('Spec: a', 'Commit code: bug(machines): fixed a', 'Commit docs: feature(docs): described a', '', '- [ ] Step 1: x',
        '#### Deviations', 'Commit tooling: feature(setup): not a commit line')
      $script:Commits = @(Get-CycleCommits $commitSection)
      $script:GoodCommits = @((New-Commit 'tooling' 'feature(setup): added a'), (New-Commit 'docs' 'feature(docs): described a'),
        (New-Commit 'code' 'bug(machines): fixed a'))
    }
    It 'the commit lines of a cycle are read before its first #### heading' {
      $script:Commits.Count | Should-Be 2
      $script:Commits[0].Group | Should-Be 'code'
      $script:Commits[0].Subject | Should-Be 'bug(machines): fixed a'
      $script:Commits[1].Group | Should-Be 'docs'
    }
    It 'three valid commit lines give no commit problem' { @(Get-CommitProblems $script:GoodCommits).Count | Should-Be 0 }
    It 'Get-CommitProblems reports <Name>' -ForEach $script:ProblemCases {
      $commits = @($Commits | ForEach-Object { New-Commit $_[0] $_[1] })
      $problems = @(Get-CommitProblems $commits)
      $problems.Count | Should-Be 1
      $problems[0] | Should-BeLikeString "*$Expected*"
    }
  }

  Context 'the Fixup entries' {
    BeforeAll {
      $fixupSteps = @(
        [pscustomobject]@{ Number = '3'; Mark = ' '; Lines = @('- [ ] Step 3: Fix a.', '    *   Files: `a/b.cs`, `a/c.cs` (new).',
            '    *   Fixup: feature(setup): added a') },
        [pscustomobject]@{ Number = '4'; Mark = ' '; Lines = @('- [ ] Step 4: Plain.', '    *   Files: `d.cs`.') })
      $script:Fixups = @(Get-StepFixups $fixupSteps)
      $script:InlineFixups = @(Get-InlineFixups @('*   Inline fix 1: changed x. Fixup: feature(setup): added a; files: `a/b.cs`, `c.cs`',
          '*   Inline fix 2: changed y.', 'other line'))
      $script:WrappedFixups = @(Get-InlineFixups @('*   Inline fix 1: changed x and y in a long entry that wraps', '    over the second line. Fixup: feature(setup): added a;',
          '    files: `a/b.cs`, `c.cs`', '*   Inline fix 2: changed z. Fixup: feature(setup): added b; files: `d.cs`', 'continuation of fix 2 only'))
      $cancelledSteps = @([pscustomobject]@{ Number = '3'; Mark = '~'; Lines = @('- [~] Step 3: Cancelled.', '    *   Files: `a.cs`',
            '    *   Fixup: feature(setup): added a') })
      $script:CancelledFixups = @(Get-StepFixups $cancelledSteps)
    }
    It 'Get-StepFixups returns the step, subject, and both files of a Fixup step and none for a plain step' {
      $script:Fixups.Count | Should-Be 1
      $script:Fixups[0].Step | Should-Be '3'
      $script:Fixups[0].Subject | Should-Be 'feature(setup): added a'
      @($script:Fixups[0].Files).Count | Should-Be 2
      $script:Fixups[0].Files[0] | Should-Be 'a/b.cs'
      $script:Fixups[0].Files[1] | Should-Be 'a/c.cs'
    }
    It 'Get-InlineFixups returns the subject and files of an inline fix entry with Fixup:' {
      $script:InlineFixups.Count | Should-Be 1
      $script:InlineFixups[0].Subject | Should-Be 'feature(setup): added a'
      @($script:InlineFixups[0].Files).Count | Should-Be 2
      $script:InlineFixups[0].Files[1] | Should-Be 'c.cs'
    }
    It 'Get-InlineFixups joins the continuation lines of an entry, and a continuation never joins the next entry' {
      $script:WrappedFixups.Count | Should-Be 2
      $script:WrappedFixups[0].Subject | Should-Be 'feature(setup): added a'
      @($script:WrappedFixups[0].Files).Count | Should-Be 2
      $script:WrappedFixups[0].Files[1] | Should-Be 'c.cs'
      $script:WrappedFixups[1].Subject | Should-Be 'feature(setup): added b'
      @($script:WrappedFixups[1].Files).Count | Should-Be 1
    }
    It 'Get-StepFixups skips a cancelled step' { $script:CancelledFixups.Count | Should-Be 0 }
  }

  Context 'the Fixup problems' {
    BeforeAll {
      $subjectEntries = @([pscustomobject]@{ Step = '3'; Subject = 'feature(setup): added a'; Files = @('x.cs') },
        [pscustomobject]@{ Subject = 'feature(setup): added z'; Files = @('y.cs') },
        [pscustomobject]@{ Subject = 'feature(setup): added b'; Files = @('z.cs') })
      $script:SubjectProblems = @(Get-FixupSubjectProblems -Entries $subjectEntries -Base 'abc1234' `
          -Subjects @('feature(setup): added a', 'feature(setup): added b', 'feature(setup): added b'))
      $script:StepSubjectProblems = @(Get-FixupSubjectProblems -Entries @($subjectEntries[0]) -Base 'abc1234' -Subjects @())
      $pathSteps = @(
        [pscustomobject]@{ Number = '3'; Mark = ' '; Lines = @('- [ ] Step 3: Fix a.', '    *   Files: `a/b.cs`', '    *   Fixup: feature(setup): added a') },
        [pscustomobject]@{ Number = '4'; Mark = ' '; Lines = @('- [ ] Step 4: Plain.', '    *   Files: `a/b.cs`.') })
      $script:PathProblems = @(Get-FixupPathProblems 2 $pathSteps @())
    }
    It 'Get-FixupSubjectProblems reports an entry with 0 or 2 matching subjects and none for 1 match' {
      $script:SubjectProblems.Count | Should-Be 2
      $script:SubjectProblems[0] | Should-Be "the Fixup subject 'feature(setup): added z' matches no commit of abc1234..HEAD."
      $script:SubjectProblems[1] | Should-Be "the Fixup subject 'feature(setup): added b' matches 2 commits of abc1234..HEAD."
    }
    It 'Get-FixupSubjectProblems names the step of a Fixup step entry' {
      $script:StepSubjectProblems.Count | Should-Be 1
      $script:StepSubjectProblems[0] | Should-Be "Step 3: the Fixup subject 'feature(setup): added a' matches no commit of abc1234..HEAD."
    }
    It 'Get-FixupPathProblems reports a path of a Fixup step that a plain step lists' {
      $script:PathProblems.Count | Should-Be 1
      $script:PathProblems[0] | Should-Be 'Cycle 2: Step 3: a/b.cs is in a Fixup step and in Step 4 without Fixup.'
    }
  }

  Context 'the fixup-only cycle and the reviewed mark' {
    BeforeAll {
      $script:OnlySteps = @(
        [pscustomobject]@{ Number = '3'; Mark = ' '; Lines = @('- [ ] Step 3: Fix a.', '    *   Files: `a.cs`', '    *   Fixup: feature(setup): added a') },
        [pscustomobject]@{ Number = '4'; Mark = ' '; Lines = @('- [ ] Step 4: Browser check.', '    *   Files: none') },
        [pscustomobject]@{ Number = '5'; Mark = ' '; Lines = @('- [ ] Step 5: Browser check list.') })
      $script:PlainSteps = $script:OnlySteps + @([pscustomobject]@{ Number = '6'; Mark = ' '; Lines = @('- [ ] Step 6: Plain.', '    *   Files: `d.cs`') })
      $script:MarkSha = 'a' * 40
    }
    It 'Test-FixupOnlyCycle is true for a Fixup step and steps without files' { (Test-FixupOnlyCycle $script:OnlySteps) | Should-BeTrue }
    It 'Test-FixupOnlyCycle is false when a step with files has no Fixup line' { (Test-FixupOnlyCycle $script:PlainSteps) | Should-BeFalse }
    It 'Test-FixupOnlyCycle is false without a fixup entry' { (Test-FixupOnlyCycle @($script:OnlySteps[1], $script:OnlySteps[2])) | Should-BeFalse }
    It 'Test-FixupOnlyCycle counts an inline fixup entry' {
      (Test-FixupOnlyCycle @($script:OnlySteps[1]) @([pscustomobject]@{ Subject = 'feature(setup): added a'; Files = @('x.cs') })) | Should-BeTrue
    }
    It 'Get-ReviewedMark reads the SHA from the header' {
      (Get-ReviewedMark @('Cycle: 1', "Reviewed by Artur: $($script:MarkSha)")) | Should-Be $script:MarkSha
    }
    It 'Get-PlanBranch reads the name of the Branch line' {
      (Get-PlanBranch @('Cycle: 3', 'Branch: bug/fix-it')) | Should-Be 'bug/fix-it'
    }
    It 'Get-PlanBranch returns null without a Branch line' {
      Should-BeNull -Actual (Get-PlanBranch @('Cycle: 3', 'Goal: x'))
    }
    It 'Get-PlanBranch ignores a Branch line below line 20' {
      Should-BeNull -Actual (Get-PlanBranch (@('Cycle: 1') + (1..25 | ForEach-Object { '' }) + @('Branch: bug/fix-it')))
    }
    It 'Get-ReviewedMark ignores a mark below line 20' {
      Should-BeNull -Actual (Get-ReviewedMark (@('Cycle: 1') + (1..25 | ForEach-Object { '' }) + @("Reviewed by Artur: $($script:MarkSha)")))
    }
  }
}
