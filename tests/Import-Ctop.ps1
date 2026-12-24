# Defines ctop.ps1's top-level functions in the caller's scope WITHOUT running the script: no parameter
# binding, no `claude` lookup, no main loop. Test files dot-source it in BeforeAll:
#   BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }
$ctopPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'
$parseErrors = $null
$ctopAst = [System.Management.Automation.Language.Parser]::ParseFile($ctopPath, [ref]$null, [ref]$parseErrors)
if ($parseErrors) { throw "ctop.ps1 does not parse: $($parseErrors[0].Message) (line $($parseErrors[0].Extent.StartLineNumber))" }
# $false: don't descend into script blocks, so only top-level definitions are found
foreach ($def in $ctopAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
  . ([scriptblock]::Create($def.Extent.Text))
}
# What Add-Sample adds to: a sample falls due 2 s after the last, so on a slow machine in the middle of any test that builds rows
$script:History = @{}; $script:CompactSeen = @{}; $script:SparkLen = 20
# For the tests of what is painted:
# a painted line as cells: each character with the codes in force there since the last reset
function Read-Cells([string]$line) {
  $sgr = ''
  foreach ($m in [regex]::Matches($line, '\x1b\[([0-9;]*)m|[\s\S]')) {
    if (-not $m.Groups[1].Success) { [pscustomobject]@{ Ch = $m.Value; Sgr = $sgr.Trim(';') } }
    elseif ($m.Groups[1].Value -match '^0?(;|$)') { $sgr = $m.Groups[1].Value -replace '^0?;?', '' } else { $sgr += ';' + $m.Groups[1].Value }
  }
}
