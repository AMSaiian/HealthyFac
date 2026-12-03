#Requires -Version 7
# Deterministic check of the hook that denies the replaced commands (prefer-cli-tools.ps1): find, sed -i, perl -i, and
# python are denied with their substitute when the substitute is on PATH; quoted text, other commands, and a command
# with a python-lib marker pass without output; without the substitute on PATH nothing is denied.
# Covers: .claude/hooks/prefer-cli-tools.ps1, .claude/hooks/shell-write-forms.ps1, .claude/tests/test-helpers.ps1

Describe 'prefer-cli-tools.ps1' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    $script:Repo = New-TestRepo 'prefer-cli-tools'
    $script:OriginalPath = $env:PATH
    $script:ToolsFolder = Join-Path $script:Repo 'fake-tools'
    New-Item -ItemType Directory -Force $script:ToolsFolder | Out-Null
    foreach ($name in 'fd', 'sd', 'bun') { Set-Content (Join-Path $script:ToolsFolder "$name.cmd") '' }
    $script:PwshFolder = Split-Path (Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
    $separator = [IO.Path]::PathSeparator

    function Invoke-CliHook([string] $Command, [bool] $HasTools = $true) {
      $env:PATH = if ($HasTools) { "$script:ToolsFolder$separator$script:OriginalPath" } else { $script:PwshFolder }
      try { Invoke-ShellHook $script:Repo 'prefer-cli-tools.ps1' $Command }
      finally { $env:PATH = $script:OriginalPath }
    }
  }

  Context 'Denied commands' {
    It 'Denies <Command> and names <Substitute>' -ForEach @(
      @{ Command = 'find . -name x'; Substitute = 'Use fd:' }
      @{ Command = 'cd x && find . -name y'; Substitute = 'Use fd:' }
      @{ Command = "sed -i 's/a/b/' f"; Substitute = 'Use sd:' }
      @{ Command = "perl -i -pe 's/a/b/' f"; Substitute = 'Use sd:' }
      @{ Command = 'python -c "print(1)"'; Substitute = 'Use bun:' }
      @{ Command = 'python scratch.py'; Substitute = 'Use bun:' }
      @{ Command = "python3 - <<EOF"; Substitute = 'Use bun:' }
      @{ Command = 'py x.py'; Substitute = 'Use bun:' }
      @{ Command = 'git status | python -m json.tool'; Substitute = 'Use bun:' }
      @{ Command = "git status`nfind . -type f"; Substitute = 'Use fd:' }
      @{ Command = 'ls; find . -name x'; Substitute = 'Use fd:' }
      @{ Command = "perl -pi -e 's/a/b/' f"; Substitute = 'Use sd:' }
      @{ Command = "sed -Ei 's/a/b/' f"; Substitute = 'Use sd:' }
      @{ Command = "sed --in-place 's/a/b/' f"; Substitute = 'Use sd:' }
      @{ Command = "sed -i.bak 's/a/b/' f"; Substitute = 'Use sd:' }
      @{ Command = 'false || python x.py'; Substitute = 'Use bun:' }
    ) {
      $result = Invoke-CliHook $Command
      $result.ExitCode | Should-Be 0
      $result.Output.Contains('"permissionDecision":"deny"') | Should-BeTrue
      $result.Output.Contains($Substitute) | Should-BeTrue
    }
  }

  Context 'Allowed commands' {
    It 'Allows <Command> without output' -ForEach @(
      @{ Command = 'fd x' }
      @{ Command = "sed 's/a/b/' f" }
      @{ Command = "sed -E 's/a/b/' f" }
      @{ Command = 'perl -I lib x.pl' }
      @{ Command = 'perl -Ilib x.pl' }
      @{ Command = 'perl -Mstrict -e "print 1"' }
      @{ Command = 'perl -MList::Util -e "print 1"' }
      @{ Command = "sed -n '/x/p' f" }
      @{ Command = 'rg "find x"' }
      @{ Command = 'echo "python"' }
      @{ Command = 'git log --grep "sed -i"' }
      @{ Command = 'python x.py # python-lib: openpyxl' }
      @{ Command = 'pwsh -NoProfile -File .claude/run-tests.ps1 -ShowResults' }
      @{ Command = '' }
    ) {
      $result = Invoke-CliHook $Command
      $result.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $result.Output
    }
  }

  Context 'Substitute not on PATH' {
    It 'Allows <Command> without output' -ForEach @(
      @{ Command = 'find . -name x' }
      @{ Command = "sed -i 's/a/b/' f" }
      @{ Command = 'python -c "print(1)"' }
    ) {
      $result = Invoke-CliHook $Command $false
      $result.ExitCode | Should-Be 0
      Should-BeFalsy -Actual $result.Output
    }
  }
}
