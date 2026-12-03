#Requires -Version 7
# Deterministic check of the handoff write guard (handoff-write-guard.ps1): the PreToolUse hook of every session denies
# each listed shell write form on spec.md, plan.md, and review.md, and allows the reads, a read redirected to another
# file, .claude/commands/spec.md, and the flow scripts.
# Covers: .claude/hooks/handoff-write-guard.ps1, .claude/hooks/shell-write-forms.ps1, .claude/tests/test-helpers.ps1

BeforeDiscovery {
  $handoff = 'E:/specs/HealthyFac/feature'
  $script:Denied = @(
    @('a > redirect', "echo x > $handoff/plan.md"),
    @('a >> redirect', "echo x >> `"$handoff/review.md`""),
    @('tee', "echo x | tee -a $handoff/plan.md"),
    @('sed -i', "sed -i 's/a/b/' $handoff/plan.md"),
    @('perl -i', "perl -i -pe 's/a/b/' $handoff/plan.md"),
    @('Set-Content', "Set-Content $handoff/plan.md 'x'"),
    @('Add-Content', "Add-Content $handoff/review.md 'x'"),
    @('Out-File', "'x' | Out-File $handoff/plan.md"),
    @('writeFileSync', "node -e `"require('fs').writeFileSync('$handoff/plan.md', 'x')`""),
    @('appendFileSync', "node -e `"require('fs').appendFileSync('$handoff/plan.md', 'x')`""),
    @('write_text', "python -c `"import pathlib; pathlib.Path('$handoff/spec.md').write_text('x')`""),
    @('.write(', "python - <<'E'`np='$handoff/plan.md'`ns=open(p).read()`nopen(p, 'w').write(s)`nE"),
    @('WriteAllText', "[IO.File]::WriteAllText('$handoff/plan.md', 'x')"),
    @('WriteAllLines', "[IO.File]::WriteAllLines('$handoff/plan.md', @('x'))"),
    @('mv', "mv /tmp/x.md $handoff/plan.md"),
    @('cp', "cp /tmp/x.md $handoff/review.md"),
    @('rm', "rm $handoff/review.md"),
    @('Move-Item', "Move-Item x.md $handoff/plan.md"),
    @('Copy-Item', "Copy-Item x.md $handoff/spec.md"),
    @('Remove-Item', "Remove-Item $handoff/plan.md"),
    @('sd', "sd a b $handoff/plan.md"),
    @('perl -pi', "perl -pi -e 's/a/b/' $handoff/plan.md"),
    @('sed -Ei', "sed -Ei 's/a/b/' $handoff/plan.md"),
    @('sed --in-place', "sed --in-place 's/a/b/' $handoff/review.md"),
    @('yq -i', "yq -i '.a = 1' $handoff/review.md"),
    @('ast-grep -U', "ast-grep run -p a -r b -U $handoff/plan.md")) |
      ForEach-Object { @{ Name = $_[0]; Command = $_[1] } }
  $script:Allowed = @(
    @('cat', "cat $handoff/plan.md"),
    @('grep', "grep -n 'Step' $handoff/plan.md"),
    @('head', "head -20 $handoff/plan.md"),
    @('Get-Content', "Get-Content $handoff/plan.md -TotalCount 20"),
    @('Select-String', "Select-String -Path $handoff/plan.md -Pattern 'Step'"),
    @('a read redirected to another file', "grep x $handoff/plan.md > /tmp/out.txt 2>&1"),
    @('sed -i on .claude/commands/spec.md', "sed -i 's/a/b/' .claude/commands/spec.md"),
    @('jq', "jq . $handoff/plan.md"),
    @('sed -n', "sed -n '1,5p' $handoff/plan.md"),
    @('perl -Ilib', "perl -Ilib x.pl $handoff/plan.md"),
    @('perl -Mstrict', "perl -Mstrict -e `"print 1`" $handoff/plan.md"),
    @('perl -MList::Util', "perl -MList::Util -e `"print 1`" $handoff/plan.md"),
    @('sd on a file that is no handoff file', 'sd a b src/file.cs'),
    @('check-handoff on the folder', "pwsh .claude/check-handoff.ps1 $handoff"),
    @('check-review-routing on review.md', "pwsh .claude/check-review-routing.ps1 $handoff/review.md")) |
      ForEach-Object { @{ Name = $_[0]; Command = $_[1] } }
}

Describe 'handoff-write-guard.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    $script:Repo = New-TestRepo 'handoff-guard'
  }

  Context 'Handoff write guard' {
    It 'The handoff guard denies <Name> on a handoff file' -ForEach $script:Denied {
      $result = Invoke-ShellHook $script:Repo 'handoff-write-guard.ps1' $Command
      $result.ExitCode | Should-Be 2
      $result.Output | Should-MatchString 'Edit tool'
    }
    It 'The handoff guard denies a write in the PowerShell tool' {
      $result = Invoke-ShellHook $script:Repo 'handoff-write-guard.ps1' "Set-Content E:/specs/HealthyFac/feature/plan.md 'x'" 'PowerShell'
      $result.ExitCode | Should-Be 2
    }
    It 'The handoff guard allows <Name>' -ForEach $script:Allowed {
      $result = Invoke-ShellHook $script:Repo 'handoff-write-guard.ps1' $Command
      $result.ExitCode | Should-Be 0
    }
  }
}
