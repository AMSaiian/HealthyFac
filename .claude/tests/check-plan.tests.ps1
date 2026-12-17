#Requires -Version 7
# Deterministic check of check-plan.ps1. It builds sample plan folders and throw-away git repositories and runs the real
# script.
#
# Cases:
# - A sample plan with cycles 1 and 2 passes; each problem (Spec line, section name, AC line, map row, spec reference, test
#   step without a proof marker, no "#### Deviations", duplicate AC, a full run in a Verify line, a template or style step
#   without a Look: line, a "Browser check: none" reason quoted in two cycles) fails alone with its line; a problem in
#   cycle 1 does not fail a check of cycle 2.
# - The commit lines of a cycle, the Fixup lines, the inline fix entries, the reviewed mark, and each Fixup problem.
# - The Risk: line of each step, the Owner: Artur steps, the Depends on: lines, and the checkpoints after high steps.
# - -ForRun: the "Plan reviewed: Steps 1-N" line and the steps above it.
# Covers: .claude/check-plan.ps1, .claude/plan-sections.ps1, .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1
param([string] $ScriptsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))

BeforeDiscovery {
  $script:CommitCases = @(
    @('no commit line', @{ Cycle2Commits = @() }, 'Cycle 2: no Commit line.'),
    @('an unknown commit group', @{ Cycle2Commits = @('Commit tests: feature(sample): added b') }, "unknown Commit group 'tests'"),
    @('two lines of one group', @{ Cycle2Commits = @('Commit code: feature(sample): added b', 'Commit code: feature(sample): added c') },
      "2 Commit lines for the group 'code'"),
    @('a subject in upper case', @{ Cycle2Commits = @('Commit code: Feature(sample): Added b') }, "is not '<feature|bug>"),
    @('a tooling subject without setup', @{ Cycle2Commits = @('Commit tooling: feature(sample): added b') }, 'needs the category setup')) |
      ForEach-Object { @{ Name = $_[0]; Change = $_[1]; Expected = $_[2] } }
  $script:Markers = 'TDD', 'Proof required', 'No proof: a rename only' | ForEach-Object { @{ Marker = $_ } }
  $script:VerifyFails = @(
    @('then the full backend run again'),
    @('the filtered tests, then the full commands of the area')) | ForEach-Object { @{ Text = $_[0] } }
  $script:VerifyPasses = @(, @('`dotnet test --project tests/B --filter "FullyQualifiedName~BTests"`')) | ForEach-Object { @{ Text = $_[0] } }
  $script:UiFiles = '`frontend/src/app/b/b.html`', '`frontend/src/app/b/b.css`', '`frontend/src/app/b/` (template, utils)' |
      ForEach-Object { @{ UiFiles = $_ } }
}

Describe 'check-plan.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot 'test-helpers.ps1')

    function New-PlanFolder([string] $Name, [hashtable] $Change = @{}) {
      $folder = Join-Path $TestDrive $Name
      New-Item -ItemType Directory -Force $folder | Out-Null
      $specLines = @(
        '# Spec', '', '## Feature A', '', '*   **AC1:** one', '*   **AC2:** two', '',
        '## Feature B', '', '*   **AC3:** three')
      if ($Change['DropAc3Line']) { $specLines = $specLines | Where-Object { $_ -notmatch 'AC3' } }
      if ($Change['DuplicateAc2']) { $specLines += '*   **AC2:** two again' }
      $specLine1 = if ($Change['Cycle1Spec']) { $Change['Cycle1Spec'] } else { 'Spec: **Feature A**, AC1-AC2.' }
      $specLine2 = if ($Change['Cycle2Spec']) { $Change['Cycle2Spec'] } else { 'Spec: **Feature B**, AC3.' }
      $step2 = if ($Change['Step2Text']) { $Change['Step2Text'] } else { 'Step 2: Do the second thing with the value 5.' }
      $step2Files = if ($Change['Step2Files']) { $Change['Step2Files'] } else { '`src/b.cs`' }
      $cycle1Commits = if ($null -ne $Change['Cycle1Commits']) { $Change['Cycle1Commits'] } else { @('Commit code: feature(sample): added a') }
      $cycle2Commits = if ($null -ne $Change['Cycle2Commits']) { $Change['Cycle2Commits'] } else { @('Commit code: feature(sample): added b') }
      $firstLine = if ($Change['FirstLine']) { $Change['FirstLine'] } else { 'Cycle: 2' }
      $planLines = @($firstLine)
      if ($Change['HeaderLines']) { $planLines += $Change['HeaderLines'] }
      $planLines += '', '# Plan', '', '### Cycle 1', ''
      $planLines += $specLine1
      $planLines += $cycle1Commits
      if ($Change['Cycle1Lines']) { $planLines += $Change['Cycle1Lines'] }
      $planLines += '', '- [x] Step 1: Do the first thing.', '    *   Files: `src/a.cs`', '    *   Risk: normal', '', '#### Deviations', ''
      $planLines += '### Cycle 2', ''
      if (-not $Change['NoCycle2Spec']) { $planLines += $specLine2 }
      $planLines += $cycle2Commits
      if ($Change['Cycle2Lines']) { $planLines += $Change['Cycle2Lines'] }
      $planLines += ''
      $step2Mark = if ($Change['Step2Mark']) { $Change['Step2Mark'] } else { ' ' }
      $planLines += "- [$step2Mark] $step2", "    *   Files: $step2Files"
      $step2Risk = if ($Change.ContainsKey('Step2Risk')) { $Change['Step2Risk'] } else { 'normal' }
      if ($step2Risk) { $planLines += "    *   Risk: $step2Risk" }
      if ($Change['Step2Fixup']) { $planLines += "    *   Fixup: $($Change['Step2Fixup'])" }
      if ($Change['Step2Look']) { $planLines += "    *   Look: $($Change['Step2Look'])" }
      if ($Change['Step2Verify']) { $planLines += "    *   Verify: $($Change['Step2Verify'])" }
      if ($Change['Step2Extra']) { $planLines += $Change['Step2Extra'] }
      if ($Change['Step3Files']) { $planLines += '', '- [ ] Step 3: Do the third thing.', "    *   Files: $($Change['Step3Files'])", '    *   Risk: normal' }
      if ($Change['Step3Extra']) { $planLines += $Change['Step3Extra'] }
      if ($Change['Step3Fixup']) { $planLines += "    *   Fixup: $($Change['Step3Fixup'])" }
      $planLines += ''
      if (-not $Change['NoCycle2Deviations']) { $planLines += '#### Deviations', '' }
      if ($Change['DeviationLines']) { $planLines += $Change['DeviationLines'] }
      $planLines += '## Acceptance Criteria Map', '', '| AC | Steps |', '| --- | --- |', '| AC1, AC2 | 1 |'
      if (-not $Change['DropAc3Row']) { $planLines += '| AC3 | 2 |' }
      Set-Content (Join-Path $folder 'spec.md') $specLines
      Set-Content (Join-Path $folder 'plan.md') $planLines
      $folder
    }

    function Invoke-CheckPlan([string] $Name, [hashtable] $Change = @{}, [string[]] $Extra = @()) {
      Invoke-Script $ScriptsDir 'check-plan.ps1' (@((New-PlanFolder $Name $Change)) + $Extra)
    }

    function New-FixupRepo([string] $Name) {
      $dir = New-Repo $Name
      Set-Content (Join-Path $dir 'a.txt') 'a'
      Save-Commit $dir 'base'
      git -C $dir branch develop
      git -C $dir checkout -q -b feature
      Add-Content (Join-Path $dir 'a.txt') 'b'
      Save-Commit $dir 'feature(sample): added a'
      $dir
    }

    function Invoke-PlanInRepo([string] $Name, [hashtable] $Change, [string] $Repo) {
      Invoke-CheckPlan $Name $Change @('-Repo', $Repo)
    }

    $script:NoCheck = 'Browser check: none (Artur, 2026-11-23: "you can perform no UI check, I will do just ask").'
  }

  Context 'a sample plan' {
    BeforeAll {
      $clean = New-PlanFolder 'plan-clean'
      $script:CleanDefault = Invoke-Script $ScriptsDir 'check-plan.ps1' @($clean)
      $script:CleanOne = Invoke-Script $ScriptsDir 'check-plan.ps1' @($clean, '-Cycle', '1')
    }
    It 'a sample plan passes (the Cycle: line by default)' {
      $script:CleanDefault.Exit | Should-Be 0
      $script:CleanDefault.Output.Count | Should-Be 0
    }
    It 'a sample plan passes (cycle 1)' {
      $script:CleanOne.Exit | Should-Be 0
      $script:CleanOne.Output.Count | Should-Be 0
    }
  }

  Context 'the problems of a plan' {
    BeforeAll {
      $script:NoSpecLine = Invoke-CheckPlan 'plan-nospec' @{ NoCycle2Spec = $true }
      $script:BadName = Invoke-CheckPlan 'plan-badname' @{ Cycle2Spec = 'Spec: **Feature C**, AC3.' }
      $script:NoAcLine = Invoke-CheckPlan 'plan-noacline' @{ DropAc3Line = $true; DropAc3Row = $false }
      $script:NoAcRow = Invoke-CheckPlan 'plan-noacrow' @{ DropAc3Row = $true }
      $script:SpecRef = Invoke-CheckPlan 'plan-specref' @{ Step2Text = 'Step 2: Do it as in spec.md.' }
      $script:RedSpec = Invoke-CheckPlan 'plan-redspec' @{ Step2Extra = @('    *   Red: a step with the line the spec -> 1 failed; message') }
      $script:ProofSpec = Invoke-CheckPlan 'plan-proofspec' @{ Step2Extra = @('    *   Proof: a plan line with spec.md -> failed; restored') }
      $script:QualifiedSpec = Invoke-CheckPlan 'plan-qualifiedspec' @{ Step2Extra = @('    *   Proof (round 1, F1): the plan names the spec -> failed; restored') }
      $script:SpecCommand = Invoke-CheckPlan 'plan-speccommand' @{ Step2Files = '`.claude/commands/spec.md`' }
    }
    It 'a cycle without a Spec line fails with its line' {
      $script:NoSpecLine.Exit | Should-Be 1
      $script:NoSpecLine.Output.Count | Should-Be 1
      $script:NoSpecLine.Output[0] | Should-MatchString 'no Spec: line'
    }
    It 'a section name that is no heading of spec.md fails with its line' {
      $script:BadName.Exit | Should-Be 1
      $script:BadName.Output.Count | Should-Be 1
      $script:BadName.Output[0] | Should-MatchString "'Feature C'"
    }
    It 'an AC without a line in spec.md fails with its line' {
      $script:NoAcLine.Exit | Should-Be 1
      $script:NoAcLine.Output.Count | Should-Be 1
      $script:NoAcLine.Output[0] | Should-MatchString 'AC3 has no .* line in spec.md'
    }
    It 'an AC without a map row fails with its line' {
      $script:NoAcRow.Exit | Should-Be 1
      $script:NoAcRow.Output.Count | Should-Be 1
      $script:NoAcRow.Output[0] | Should-MatchString 'AC3 has no row'
    }
    It 'a step that names spec.md fails with its line' {
      $script:SpecRef.Exit | Should-Be 1
      $script:SpecRef.Output.Count | Should-Be 1
      $script:SpecRef.Output[0] | Should-MatchString 'Step 2 names the spec'
    }
    It 'a Red: line that matches the pattern the spec passes' {
      $script:RedSpec.Exit | Should-Be 0
      $script:RedSpec.Output.Count | Should-Be 0
    }
    It 'a Proof: line that matches the pattern spec.md passes' {
      $script:ProofSpec.Exit | Should-Be 0
      $script:ProofSpec.Output.Count | Should-Be 0
    }
    It 'a Proof (round 1, F1): line that matches the pattern the spec passes' {
      $script:QualifiedSpec.Exit | Should-Be 0
      $script:QualifiedSpec.Output.Count | Should-Be 0
    }
    It 'a step that names the path .claude/commands/spec.md passes' {
      $script:SpecCommand.Exit | Should-Be 0
      $script:SpecCommand.Output.Count | Should-Be 0
    }
  }

  Context 'the commit lines' {
    It 'a cycle with <Name> fails with its line' -ForEach $script:CommitCases {
      $result = Invoke-CheckPlan "plan-commit-$([Guid]::NewGuid().ToString('N').Substring(0, 6))" $Change
      $result.Exit | Should-Be 1
      $result.Output.Count | Should-Be 1
      $result.Output[0] | Should-BeLikeString "*$Expected*"
    }
  }

  Context 'the cycle of the check' {
    BeforeAll {
      $script:OpenCycleOne = Invoke-CheckPlan 'plan-open1-ok' @{ FirstLine = 'Cycle: 1'; Cycle2Commits = @() }
      $script:OpenCycleOneBroken = Invoke-CheckPlan 'plan-open1-bad' @{ FirstLine = 'Cycle: 1'; Cycle1Commits = @() }
      $cycleOneBroken = New-PlanFolder 'plan-cycle1' @{ Cycle1Spec = 'Spec: **Nope**, AC1-AC2.' }
      $script:BrokenOne = Invoke-Script $ScriptsDir 'check-plan.ps1' @($cycleOneBroken, '-Cycle', '1')
      $script:BrokenTwo = Invoke-Script $ScriptsDir 'check-plan.ps1' @($cycleOneBroken, '-Cycle', '2')
      $script:BrokenDefault = Invoke-Script $ScriptsDir 'check-plan.ps1' @($cycleOneBroken)
    }
    It 'with Cycle: 1 as the first line, a problem only in cycle 2 does not fail the default check' {
      $script:OpenCycleOne.Exit | Should-Be 0
      $script:OpenCycleOne.Output.Count | Should-Be 0
    }
    It 'with Cycle: 1 as the first line, a problem in cycle 1 fails the default check' {
      $script:OpenCycleOneBroken.Exit | Should-Be 1
      $script:OpenCycleOneBroken.Output[0] | Should-BeLikeString 'Cycle 1: no Commit line.*'
    }
    It 'a problem in cycle 1 fails the check of cycle 1' { $script:BrokenOne.Exit | Should-Be 1 }
    It 'a problem in cycle 1 does not fail the check of cycle 2' {
      $script:BrokenTwo.Exit | Should-Be 0
      $script:BrokenTwo.Output.Count | Should-Be 0
      $script:BrokenDefault.Exit | Should-Be 0
    }
  }

  Context 'the test steps and the Verify lines' {
    BeforeAll {
      $script:TestStep = Invoke-CheckPlan 'plan-teststep' @{ Step2Files = '`tests/BTests.cs`' }
      $script:NoDeviations = Invoke-CheckPlan 'plan-nodev' @{ NoCycle2Deviations = $true }
      $script:VerifyProse = Invoke-CheckPlan 'plan-verify-prose' @{
        Step2Text = 'Step 2: Say that the Verify line never asks for a full run.'; Step2Verify = '`dotnet test --filter BTests`' }
      $script:DuplicateAc = Invoke-CheckPlan 'plan-dupac' @{ DuplicateAc2 = $true }
    }
    It 'a step that changes a test file without a proof marker fails with its line' {
      $script:TestStep.Exit | Should-Be 1
      $script:TestStep.Output.Count | Should-Be 1
      $script:TestStep.Output[0] | Should-MatchString 'Step 2 changes a test file'
    }
    It 'a test step with the marker ''<Marker>'' passes' -ForEach $script:Markers {
      $result = Invoke-CheckPlan "plan-marker-$([Guid]::NewGuid().ToString('N').Substring(0, 6))" @{
        Step2Files = '`frontend/src/b.spec.ts`'; Step2Text = "Step 2: Test the second thing. $Marker" }
      $result.Exit | Should-Be 0
      $result.Output.Count | Should-Be 0
    }
    It 'a cycle without its Deviations heading fails with its line' {
      $script:NoDeviations.Exit | Should-Be 1
      $script:NoDeviations.Output.Count | Should-Be 1
      $script:NoDeviations.Output[0] | Should-MatchString "no '#### Deviations' heading"
    }
    It 'a Verify line ''<Text>'' fails with its line' -ForEach $script:VerifyFails {
      $result = Invoke-CheckPlan "plan-verify-$([Guid]::NewGuid().ToString('N').Substring(0, 6))" @{ Step2Verify = $Text }
      $result.Exit | Should-Be 1
      $result.Output.Count | Should-Be 1
      $result.Output[0] | Should-Be 'Cycle 2: Step 2 asks for a full run in its Verify line. Name test filters; the executor runs the full run once.'
    }
    It 'a Verify line ''<Text>'' passes' -ForEach $script:VerifyPasses {
      $result = Invoke-CheckPlan "plan-verify-ok-$([Guid]::NewGuid().ToString('N').Substring(0, 6))" @{ Step2Verify = $Text }
      $result.Exit | Should-Be 0
      $result.Output.Count | Should-Be 0
    }
    It 'a step text that names the Verify line and a full run passes; only the Verify: bullet counts' {
      $script:VerifyProse.Exit | Should-Be 0
      $script:VerifyProse.Output.Count | Should-Be 0
    }
    It 'an AC number with two lines in spec.md fails with its line' {
      $script:DuplicateAc.Exit | Should-Be 1
      $script:DuplicateAc.Output.Count | Should-Be 1
      $script:DuplicateAc.Output[0] | Should-MatchString '2 lines for AC2'
    }
  }

  Context 'the Look lines and the Browser check lines' {
    BeforeAll {
      $script:WithLook = Invoke-CheckPlan 'plan-look' @{
        Step2Files = '`frontend/src/app/b/b.html`'; Step2Look = 'as develop `frontend/src/app/b/b.html`' }
      $script:RepeatedNone = Invoke-CheckPlan 'plan-none-repeat' @{ Cycle1Lines = @($script:NoCheck); Cycle2Lines = @($script:NoCheck) }
      $script:SingleNone = Invoke-CheckPlan 'plan-none-single' @{ Cycle2Lines = @($script:NoCheck) }
      $script:OtherNone = Invoke-CheckPlan 'plan-none-other' @{
        Cycle1Lines = @($script:NoCheck); Cycle2Lines = @('Browser check: none (Artur, 2026-11-24: "skip the browser for this lint cycle").') }
      $script:UnquotedNone = Invoke-CheckPlan 'plan-none-unquoted' @{
        Cycle1Lines = @('Browser check: none (spec files and lint only).'); Cycle2Lines = @('Browser check: none (spec files and lint only).') }
    }
    It 'a step with <UiFiles> in its Files: line and no Look: line fails with its line' -ForEach $script:UiFiles {
      $result = Invoke-CheckPlan "plan-nolook-$([Guid]::NewGuid().ToString('N').Substring(0, 6))" @{ Step2Files = $UiFiles }
      $result.Exit | Should-Be 1
      $result.Output.Count | Should-Be 1
      $result.Output[0] | Should-MatchString 'Step 2 changes a template or a style file, but has no Look: line'
    }
    It 'a template step with a Look: line passes' {
      $script:WithLook.Exit | Should-Be 0
      $script:WithLook.Output.Count | Should-Be 0
    }
    It 'a Browser check: none line that quotes the reason of an earlier cycle fails with its line' {
      $script:RepeatedNone.Exit | Should-Be 1
      $script:RepeatedNone.Output.Count | Should-Be 1
      $script:RepeatedNone.Output[0] | Should-MatchString "Cycle 2: 'Browser check: none' repeats the reason of cycle 1"
    }
    It 'one Browser check: none reason, another reason per cycle, and an unquoted reason pass' {
      $script:SingleNone.Exit | Should-Be 0
      $script:OtherNone.Exit | Should-Be 0
      $script:UnquotedNone.Exit | Should-Be 0
    }
  }

  Context 'the Fixup steps' {
    BeforeAll {
      $fixupRepo = New-FixupRepo 'fixup-repo'
      $script:FixupOk = Invoke-PlanInRepo 'plan-fixup-ok' @{ Step2Fixup = 'feature(sample): added a' } $fixupRepo
      $script:FixupNone = Invoke-PlanInRepo 'plan-fixup-none' @{ Step2Fixup = 'feature(sample): added z' } $fixupRepo

      $fixupTwice = New-FixupRepo 'fixup-repo-twice'
      Add-Content (Join-Path $fixupTwice 'a.txt') 'c'
      Save-Commit $fixupTwice 'feature(sample): added a'
      $script:FixupMany = Invoke-PlanInRepo 'plan-fixup-many' @{ Step2Fixup = 'feature(sample): added a' } $fixupTwice

      $script:FixupShared = Invoke-PlanInRepo 'plan-fixup-shared' @{
        Step2Fixup = 'feature(sample): added a'; Step2Files = '`src/b.cs`'; Step3Files = '`src/b.cs`' } $fixupRepo
      $script:FixupOtherFile = Invoke-PlanInRepo 'plan-fixup-other' @{
        Step2Fixup = 'feature(sample): added a'; Step2Files = '`src/b.cs`'; Step3Files = '`src/c.cs`' } $fixupRepo

      $headSha = git -C $fixupRepo rev-parse HEAD
      $script:MarkOk = Invoke-PlanInRepo 'plan-mark-ok' @{ HeaderLines = @("Reviewed by Artur: $headSha") } $fixupRepo
      $script:OtherSha = '0123456789012345678901234567890123456789'
      $script:MarkBad = Invoke-PlanInRepo 'plan-mark-bad' @{ HeaderLines = @("Reviewed by Artur: $($script:OtherSha)") } $fixupRepo

      $script:BranchOk = Invoke-PlanInRepo 'plan-branch-ok' @{ HeaderLines = @('Branch: feature') } $fixupRepo
      $script:BranchBad = Invoke-PlanInRepo 'plan-branch-bad' @{ HeaderLines = @('Branch: bug/other') } $fixupRepo

      $script:CancelledPlan = Invoke-PlanInRepo 'plan-fixup-cancelled' @{
        Step2Mark = '~'; Step2Fixup = 'feature(sample): added a'; Step2Files = '`src/b.cs`'; Step3Files = '`src/b.cs`' } $fixupRepo
    }
    It 'a Fixup step whose subject matches one commit passes' {
      $script:FixupOk.Exit | Should-Be 0
      $script:FixupOk.Output.Count | Should-Be 0
    }
    It 'a Fixup subject that matches no commit fails with its line' {
      $script:FixupNone.Exit | Should-Be 1
      $script:FixupNone.Output.Count | Should-Be 1
      $script:FixupNone.Output[0] | Should-BeLikeString "Cycle 2: Step 2: the Fixup subject 'feature(sample): added z' matches no commit of *..HEAD."
    }
    It 'a Fixup subject that matches 2 commits fails with its line' {
      $script:FixupMany.Exit | Should-Be 1
      $script:FixupMany.Output.Count | Should-Be 1
      $script:FixupMany.Output[0] | Should-BeLikeString "Cycle 2: Step 2: the Fixup subject 'feature(sample): added a' matches 2 commits of *..HEAD."
    }
    It 'a path in a Fixup step and in a step without Fixup fails with its line' {
      $script:FixupShared.Exit | Should-Be 1
      $script:FixupShared.Output.Count | Should-Be 1
      $script:FixupShared.Output[0] | Should-Be 'Cycle 2: Step 2: src/b.cs is in a Fixup step and in Step 3 without Fixup.'
    }
    It 'a Fixup step and a plain step with different files pass' {
      $script:FixupOtherFile.Exit | Should-Be 0
      $script:FixupOtherFile.Output.Count | Should-Be 0
    }
    It 'a Reviewed by Artur SHA that is an ancestor of HEAD passes' {
      $script:MarkOk.Exit | Should-Be 0
      $script:MarkOk.Output.Count | Should-Be 0
    }
    It 'a Reviewed by Artur SHA that is no ancestor of HEAD fails with its line' {
      $script:MarkBad.Exit | Should-Be 1
      $script:MarkBad.Output.Count | Should-Be 1
      $script:MarkBad.Output[0] | Should-Be "plan.md: the Reviewed by Artur SHA $($script:OtherSha) is no ancestor of HEAD."
    }
    It 'a Branch line with the branch of the checkout passes' {
      $script:BranchOk.Exit | Should-Be 0
      $script:BranchOk.Output.Count | Should-Be 0
    }
    It 'a Branch line with another branch fails with its line' {
      $script:BranchBad.Exit | Should-Be 1
      $script:BranchBad.Output.Count | Should-Be 1
      $script:BranchBad.Output[0] | Should-Be 'plan.md names the branch bug/other, but the checkout is on feature.'
    }
    It 'a plan without a Branch line passes' {
      $script:FixupOk.Exit | Should-Be 0
    }
    It 'a cancelled Fixup step and a plain replacing step with the same file report no shared path' {
      $script:CancelledPlan.Exit | Should-Be 0
      $script:CancelledPlan.Output.Count | Should-Be 0
    }
  }

  Context 'a cycle of only Fixup steps' {
    BeforeAll {
      $fixupRepo = New-FixupRepo 'fixup-repo-only'
      $script:FixupOnly = Invoke-PlanInRepo 'plan-fixup-only' @{ Step2Fixup = 'feature(sample): added a'; Cycle2Commits = @() } $fixupRepo
      $script:FixupBrowser = Invoke-PlanInRepo 'plan-fixup-browser' @{
        Step2Fixup = 'feature(sample): added a'; Step3Files = 'none'; Cycle2Commits = @() } $fixupRepo
      $mainRepo = New-Repo 'fixup-origin-main'
      Set-Content (Join-Path $mainRepo 'a.txt') 'a'
      Save-Commit $mainRepo 'base'
      git -C $mainRepo update-ref refs/remotes/origin/main HEAD
      git -C $mainRepo checkout -q -b feature
      Add-Content (Join-Path $mainRepo 'a.txt') 'b'
      Save-Commit $mainRepo 'feature(sample): added a'
      git -C $mainRepo branch -f main HEAD
      $script:MainBranchRun = Invoke-CheckPlan 'plan-main-branch' @{ Step2Fixup = 'feature(sample): added a'; Cycle2Commits = @() } @('-Repo', $mainRepo, '-MainBranch', 'main')
      $script:FixupAndPlain = Invoke-PlanInRepo 'plan-fixup-plain-nocommit' @{
        Step2Fixup = 'feature(sample): added a'; Step3Files = '`src/c.cs`'; Cycle2Commits = @() } $fixupRepo
      $script:FixupBadCommit = Invoke-PlanInRepo 'plan-fixup-bad-commit' @{
        Step2Fixup = 'feature(sample): added a'; Cycle2Commits = @('Commit code: Feature(sample): Bad') } $fixupRepo
    }
    It 'a cycle of only Fixup steps without a Commit line passes' {
      $script:FixupOnly.Exit | Should-Be 0
      $script:FixupOnly.Output.Count | Should-Be 0
    }
    It 'a Fixup step and a step with Files: none pass without a Commit line' {
      $script:FixupBrowser.Exit | Should-Be 0
      $script:FixupBrowser.Output.Count | Should-Be 0
    }
    It 'check-plan -MainBranch main takes the base from origin/main, not from the local main' {
      $script:MainBranchRun.Exit | Should-Be 0
      $script:MainBranchRun.Output.Count | Should-Be 0
      $script:MainBranchRun.Notes.Count | Should-Be 0
    }
    It 'a cycle with a Fixup step and a plain step without a Commit line fails' {
      $script:FixupAndPlain.Exit | Should-Be 1
      $script:FixupAndPlain.Output.Count | Should-Be 1
      $script:FixupAndPlain.Output[0] | Should-Be 'Cycle 2: no Commit line.'
    }
    It 'a fixup-only cycle with a bad Commit line still reports the Commit line problem' {
      $script:FixupBadCommit.Exit | Should-Be 1
      $script:FixupBadCommit.Output.Count | Should-Be 1
      $script:FixupBadCommit.Output[0] | Should-BeLikeString "*is not '<feature|bug>*"
    }
  }

  Context 'a path claimed by two Fixup entries' {
    BeforeAll {
      $fixupRepo = New-FixupRepo 'fixup-repo-claims'
      $fixupTwoSubjects = New-FixupRepo 'fixup-repo-two-subjects'
      Add-Content (Join-Path $fixupTwoSubjects 'a.txt') 'z'
      Save-Commit $fixupTwoSubjects 'feature(sample): added z'
      $script:TwoEntries = Invoke-PlanInRepo 'plan-fixup-two-entries' @{
        Step2Fixup = 'feature(sample): added a'; Step2Files = '`src/b.cs`'; Step3Files = '`src/b.cs`'
        Step3Fixup = 'feature(sample): added z'; Cycle2Commits = @() } $fixupTwoSubjects
      $script:SameEntries = Invoke-PlanInRepo 'plan-fixup-same-entries' @{
        Step2Fixup = 'feature(sample): added a'; Step2Files = '`src/b.cs`'; Step3Files = '`src/b.cs`'
        Step3Fixup = 'feature(sample): added a'; Cycle2Commits = @() } $fixupTwoSubjects
      $script:InlineVsPlain = Invoke-PlanInRepo 'plan-inline-plain' @{
        Step3Files = '`src/c.cs`'
        DeviationLines = @('*   Inline fix 1: changed c. Fixup: feature(sample): added a; files: `src/c.cs`') } $fixupTwoSubjects
      $script:InlineUnknown = Invoke-PlanInRepo 'plan-inline-unknown' @{
        DeviationLines = @('*   Inline fix 1: changed c. Fixup: feature(sample): added z; files: `src/c.cs`') } $fixupRepo
      $script:InlineVsStep = Invoke-PlanInRepo 'plan-inline-step' @{
        Step2Fixup = 'feature(sample): added a'; Step2Files = '`src/b.cs`'; Cycle2Commits = @()
        DeviationLines = @('*   Inline fix 1: changed b. Fixup: feature(sample): added z; files: `src/b.cs`') } $fixupTwoSubjects
    }
    It 'a path in two Fixup steps with different subjects fails with its line' {
      $script:TwoEntries.Exit | Should-Be 1
      $script:TwoEntries.Output.Count | Should-Be 1
      $script:TwoEntries.Output[0] | Should-Be "Cycle 2: src/b.cs is in the Fixup entries of 'feature(sample): added a' and 'feature(sample): added z'."
    }
    It 'two Fixup steps with the same subject and the same path pass' {
      $script:SameEntries.Exit | Should-Be 0
      $script:SameEntries.Output.Count | Should-Be 0
    }
    It 'a path in an inline fix with Fixup and in a plain step fails with its line' {
      $script:InlineVsPlain.Exit | Should-Be 1
      $script:InlineVsPlain.Output.Count | Should-Be 1
      $script:InlineVsPlain.Output[0] | Should-Be 'Cycle 2: src/c.cs is in an inline fix with Fixup and in Step 3 without Fixup.'
    }
    It 'an inline fix with an unknown Fixup subject fails with its line' {
      $script:InlineUnknown.Exit | Should-Be 1
      $script:InlineUnknown.Output.Count | Should-Be 1
      $script:InlineUnknown.Output[0] | Should-BeLikeString "Cycle 2: the Fixup subject 'feature(sample): added z' matches no commit of *..HEAD."
    }
    It 'a path in a Fixup step and in an inline fix with another subject fails with its line' {
      $script:InlineVsStep.Exit | Should-Be 1
      $script:InlineVsStep.Output.Count | Should-Be 1
      $script:InlineVsStep.Output[0] | Should-Be "Cycle 2: src/b.cs is in the Fixup entries of 'feature(sample): added a' and 'feature(sample): added z'."
    }
  }

  Context 'the risk labels, the manual steps, the dependencies, and the checkpoints' {
    BeforeAll {
      $script:NoRisk = Invoke-CheckPlan 'plan-norisk' @{ Step2Risk = $null }
      $script:HighNoReason = Invoke-CheckPlan 'plan-high-noreason' @{ Step2Risk = 'high' }
      $script:HighReason = Invoke-CheckPlan 'plan-high-reason' @{ Step2Risk = 'high - a new message contract' }
      $script:OddRisk = Invoke-CheckPlan 'plan-oddrisk' @{ Step2Risk = 'medium' }
      $script:CancelledNoRisk = Invoke-CheckPlan 'plan-cancelled-norisk' @{ Step2Risk = $null; Step2Mark = '~' }
      $script:ArturFiles = Invoke-CheckPlan 'plan-artur-files' @{ Step2Extra = @('    *   Owner: Artur') }
      $script:ArturNone = Invoke-CheckPlan 'plan-artur-none' @{ Step2Files = 'none'; Step2Extra = @('    *   Owner: Artur') }
      $script:DependsEarlier = Invoke-CheckPlan 'plan-depends-earlier' @{ Step2Extra = @('    *   Depends on: Step 1') }
      $script:DependsLater = Invoke-CheckPlan 'plan-depends-later' @{ Step3Files = '`src/c.cs`'; Step2Extra = @('    *   Depends on: Step 3') }
      $script:CheckpointHigh = Invoke-CheckPlan 'plan-checkpoint-high' @{
        Step2Risk = 'high - a new message contract'; Cycle2Lines = @('Checkpoints: after Step 2.')
        Step3Files = '`src/c.cs`'; Step3Extra = '    *   Depends on: Step 2' }
      $script:CheckpointEarlierGroup = Invoke-CheckPlan 'plan-checkpoint-earlier-group' @{
        Step2Risk = 'high - a new message contract'; Cycle2Lines = @('Checkpoints: after Step 2, after Step 4.')
        Step3Files = '`src/c.cs`'; Step3Extra = @('    *   Depends on: Step 2', '',
          '- [ ] Step 4: Do the fourth thing.', '    *   Files: `src/d.cs`', '    *   Risk: high - a new table', '',
          '- [ ] Step 5: Do the fifth thing.', '    *   Files: `src/e.cs`', '    *   Risk: normal', '    *   Depends on: Step 2') }
      $script:CheckpointNoDependent = Invoke-CheckPlan 'plan-checkpoint-no-dependent' @{
        Step2Risk = 'high - a new message contract'; Cycle2Lines = @('Checkpoints: after Step 2.'); Step3Files = '`src/c.cs`' }
      $script:CheckpointNormal = Invoke-CheckPlan 'plan-checkpoint-normal' @{ Cycle2Lines = @('Checkpoints: after Step 2.') }
    }
    It 'a step without a Risk: line fails with its line' {
      $script:NoRisk.Exit | Should-Be 1
      $script:NoRisk.Output | Should-Be 'Cycle 2: Step 2 has no Risk: line (Risk: normal, or Risk: high - <reason>).'
    }
    It 'a high step without a reason fails, and with a reason passes' {
      $script:HighNoReason.Exit | Should-Be 1
      $script:HighNoReason.Output | Should-MatchString "neither 'normal' nor 'high - <reason>'"
      $script:HighReason.Exit | Should-Be 0
    }
    It 'a Risk: value other than normal or high fails' {
      $script:OddRisk.Exit | Should-Be 1
      $script:OddRisk.Output | Should-MatchString "neither 'normal' nor"
    }
    It 'a cancelled step needs no Risk: line' {
      $script:CancelledNoRisk.Output | Where-Object { $_ -match 'Risk:' } | Should-BeFalsy
    }
    It 'an Owner: Artur step with files fails, and with Files: none passes' {
      $script:ArturFiles.Exit | Should-Be 1
      $script:ArturFiles.Output | Should-MatchString 'is an Owner: Artur step, but its Files: line names files'
      $script:ArturNone.Exit | Should-Be 0
    }
    It 'a dependency on an earlier step passes, and on a later step fails' {
      $script:DependsEarlier.Exit | Should-Be 0
      $script:DependsLater.Exit | Should-Be 1
      $script:DependsLater.Output | Should-Be 'Cycle 2: Step 2 depends on Step 3, which is no earlier step of the plan.'
    }
    It 'a checkpoint after a high step passes, and after a normal step fails' {
      $script:CheckpointHigh.Exit | Should-Be 0
      $script:CheckpointEarlierGroup.Exit | Should-Be 1
      $script:CheckpointEarlierGroup.Output | Should-MatchString 'no later step of the cycle depends on the checkpoint after Step 4'
      $script:CheckpointNoDependent.Exit | Should-Be 1
      $script:CheckpointNoDependent.Output | Should-MatchString 'no later step of the cycle depends on the checkpoint after Step 2'
      $script:CheckpointNormal.Exit | Should-Be 1
      $script:CheckpointNormal.Output | Should-MatchString 'the checkpoint after Step 2 follows no .Risk: high. step'
    }
  }

  Context 'the plan review before a run (-ForRun)' {
    BeforeAll {
      $step3 = @{ Step3Files = '`src/c.cs`' }
      $script:ReviewedAll = Invoke-CheckPlan 'plan-run-reviewed' ($step3 + @{ HeaderLines = @('Plan reviewed: Steps 1-3') }) @('-ForRun')
      $script:ReviewedPart = Invoke-CheckPlan 'plan-run-part' ($step3 + @{ Step2Risk = 'high - a new message contract'
          HeaderLines = @('Plan reviewed: Steps 1-1') }) @('-ForRun')
      $script:NormalAbove = Invoke-CheckPlan 'plan-run-normal' ($step3 + @{ HeaderLines = @('Plan reviewed: Steps 1-1') }) @('-ForRun')
      $script:NoReviewLine = Invoke-CheckPlan 'plan-run-none' $step3 @('-ForRun')
      $script:CancelledAbove = Invoke-CheckPlan 'plan-run-cancelled' @{ Step2Mark = '~'; HeaderLines = @('Plan reviewed: Steps 1-1') } @('-ForRun')
      $script:WithoutForRun = Invoke-CheckPlan 'plan-no-forrun' ($step3 + @{ HeaderLines = @('Plan reviewed: Steps 1-1') })
    }
    It 'a cycle inside the reviewed steps passes' {
      $script:ReviewedAll.Exit | Should-Be 0
    }
    It 'a high step above the reviewed range fails and names the plan review task' {
      $script:ReviewedPart.Exit | Should-Be 1
      $script:ReviewedPart.Output | Should-Be "Cycle 2: high Steps 2 are above 'Plan reviewed: Steps 1-1'. Send the reviewer 'review plan: steps 2' first."
    }
    It 'normal steps above the reviewed range need no plan review' {
      $script:NormalAbove.Exit | Should-Be 0
    }
    It 'a plan without a Plan reviewed line fails' {
      $script:NoReviewLine.Exit | Should-Be 1
      $script:NoReviewLine.Output | Should-MatchString "no 'Plan reviewed: Steps 1-<N>' line"
    }
    It 'a cancelled step above the range needs no review' {
      $script:CancelledAbove.Exit | Should-Be 0
    }
    It 'without -ForRun the range is not checked' {
      $script:WithoutForRun.Exit | Should-Be 0
    }
  }
}
