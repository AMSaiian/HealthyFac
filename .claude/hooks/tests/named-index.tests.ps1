#Requires -Version 7
# Deterministic check of Get-NamedIndexArguments (the NAMED_INDEX check of checkout-helpers.ps1): named index arguments are
# found; attribute targets, strings, comments, and positional indexes are not; a Migrations folder is skipped.
# Covers: .claude/hooks/checkout-helpers.ps1, .claude/tests/test-helpers.ps1

Describe 'Get-NamedIndexArguments' {
  BeforeAll {
    . (Join-Path $PSScriptRoot '../../tests/test-helpers.ps1')
    . (Join-Path $script:HooksDir 'checkout-helpers.ps1')
  }

  Context 'Named index arguments' {
    BeforeAll {
      $namedRepo = Join-Path $TestDrive 'named-index'
      New-Item -ItemType Directory -Force (Join-Path $namedRepo 'src/Migrations') | Out-Null
      $found = @{
        'Found.cs' = @('var a = list[index: 0];', 'var b = map[key: "x"];', 'var c = new Dictionary<string, int> { [key: "z"] = 4 };',
          'var d = items?[index: 1];', 'var e = Get()[index: 2];', 'var f = $"v{list[index: 0]}";',
          'var g = $@"x{map[key: ""y""]}";', 'var j = rows["a"]!', '    [propertyName: "at"] = 1;')
        'Clean.cs' = @('[assembly: InternalsVisibleTo("X")]', '[return: NotNull]', 'var a = list[0];', 'var b = "a[b: c]";',
          '// x[y: 1]', 'var c = @"x[y: 1]";', 'var d = $"v{list[0]}";', '/* x[y: 1] */', 'var e = M(name: 1);', 'var h = $"{{list[index: 0]}}";', 'var i = $"{list[0]}";', '[Fact]', '[return: NotNull]', 'return [first: 1];', '[field: Obsolete]')
      }
      foreach ($name in $found.Keys) { $found[$name] | Set-Content (Join-Path $namedRepo "src/$name") }
      'var m = list[index: 0];' | Set-Content (Join-Path $namedRepo 'src/Migrations/M.cs')
      $script:Hits = @(Get-NamedIndexArguments -Repo $namedRepo -Files @('src/Found.cs', 'src/Clean.cs', 'src/Migrations/M.cs', 'src/Missing.cs'))
    }
    It 'eight named index arguments are found, nothing in strings, comments, attributes, or Migrations' {
      $script:Hits.Count | Should-Be 8
    }
    It 'the NAMED_INDEX line names the path, the line, and the column' {
      $script:Hits[0] | Should-Be 'src/Found.cs(1,14): error NAMED_INDEX: the index access names its argument; write list[0], not list[index: 0].'
    }
    It 'every hit is in the file with the named arguments' {
      @($script:Hits | Where-Object { $_ -notlike 'src/Found.cs(*' }).Count | Should-Be 0
    }
  }
}
