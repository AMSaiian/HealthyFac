#Requires -Version 7
# shell-write-forms.ps1 - dot-sourced by reviewer-shell-scope.ps1, handoff-write-guard.ps1, and prefer-cli-tools.ps1.
# $script:SharedWriteForms is the one list of the shell write forms that name no file (the hook that uses it adds its
# own file-bound forms): sed or perl with an in-place option (-i, -i.bak, a group of options without an argument before
# i such as perl -pi or sed -Ei, or --in-place; -I, -M, and -m are none), Set-Content, Add-Content, Out-File,
# writeFileSync, appendFileSync, write_text, .write(, WriteAllText, WriteAllLines, the command word sd, yq with -i or
# --inplace, and ast-grep or sg with -U or --update-all.
# Get-CommandParts is the one definition of a command part: it replaces each quoted string, splits the command at
# |, ;, &&, ||, and a line break, and returns each part as Stripped (quoted strings replaced by "") and Original.
$script:QuotedStringPattern = '"[^"]*"|''[^'']*'''

function Get-CommandParts([string] $Command) {
  $quoted = [Collections.Generic.List[string]]::new()
  $masked = [regex]::Replace($Command, $script:QuotedStringPattern, {
      param($match)
      $quoted.Add($match.Value)
      "$([char]1)$($quoted.Count - 1)$([char]1)"
    })
  foreach ($part in [regex]::Split($masked, '\|\||&&|\||;|\r?\n')) {
    [pscustomobject]@{
      Stripped = [regex]::Replace($part, "$([char]1)\d+$([char]1)", '""')
      Original = [regex]::Replace($part, "$([char]1)(\d+)$([char]1)", {
          param($match)
          $quoted[[int]$match.Groups[1].Value]
        })
    }
  }
}
$script:SedInPlaceOption = '(?-i:\s-[nrsuzE]*i|\s--in-place)'
$script:PerlInPlaceOption = '(?-i:\s-[aclnpsTtuUwWE0-9]*i|\s--in-place)'
$script:SharedWriteForms = @(
  "(?i)\bsed\b[^|;&]*$script:SedInPlaceOption",
  "(?i)\bperl\b[^|;&]*$script:PerlInPlaceOption",
  '(?i)\b(Set-Content|Add-Content|Out-File)\b',
  '(?i)\b(writeFileSync|appendFileSync|write_text|WriteAllText|WriteAllLines)\b',
  '(?i)\.write\(',
  '(?i)(^|[;&|(\s`])sd\s',
  '(?-i)\byq\b[^|;&]*\s(-i|--inplace)\b',
  '(?-i)(^|[;&|(\s`])(ast-grep|sg)\s(?:[^|;&]*\s)?(-U|--update-all)\b'
)
