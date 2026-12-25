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
# What Save-ScanCache counts the days back from, and Sync-SettingsFiles its hour
$script:LastSave = $script:CeilingFrom = Get-Date
# The launches that the closed-sessions log holds, which Sort-Rows asks for each ended session's: none
$script:LoggedLaunches = @{}
# What Add-Sample adds to: a sample falls due 2 s after the last, so on a slow machine in the middle of any test that builds rows
$script:History = @{}; $script:CompactSeen = @{}; $script:SparkLen = 20
# A row's peek as text: each line of it, or, with a width, each line that a window so wide draws of it
function Get-PeekText($row, $owner = $null, [int]$width = 0) {
  $lines = Build-Peek $row $owner; if ($width) { $lines = (Fit-Peek $lines $width 9999).Lines }
  foreach ($l in $lines) { Strip-Ansi $(if ($l -is [string]) { $l } else { $l.Text }) }
}
# What a frame of the view as it is now settles, where its open peek can be scrolled $max lines: the packet, taken over by the view
function Get-PeekFrame($view, [string[]]$ids, [int]$max) {
  $w = Get-WindowWidth; $h = Get-WindowHeight
  $p = @{ Ids = $ids; PageRows = 2; SelectedId = $view.SelectedId; PeekId = $view.PeekId; PeekMax = $max; W = $w; H = $h; Rev = $view.Rev
          PeekPlace = (Step-Place $view.PeekPlace $view.PeekSteps @() @{ Max = $max } $w $h) }
  Sync-View $view $p; $p
}
# What Render-Table gives, with no line for any row: for the tests of what a frame does beside its table
function Get-EmptyTable { @{ Cols = @(); Hidden = 0; Head = @('header', 'divider'); Body = [Collections.Generic.List[object]]::new(); RowOf = [Collections.Generic.List[int]]::new(); Selected = $null } }
# For the tests of what is painted:
# a painted line as cells: each character with the codes in force there since the last reset
function Read-Cells([string]$line) {
  $sgr = ''
  foreach ($m in [regex]::Matches($line, '\x1b\[([0-9;]*)m|[\s\S]')) {
    if (-not $m.Groups[1].Success) { [pscustomobject]@{ Ch = $m.Value; Sgr = $sgr.Trim(';') } }
    elseif ($m.Groups[1].Value -match '^0?(;|$)') { $sgr = $m.Groups[1].Value -replace '^0?;?', '' } else { $sgr += ';' + $m.Groups[1].Value }
  }
}
