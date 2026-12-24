# The session a VS Code window shows: window titles (mocked) matched to rows, the ◆ mark, f, and the cursor
# following a switch in the VS Code window used last. The window reader itself runs on Windows only.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:Ell = [string][char]0x2026
  $script:Mark = [string][char]0x25C6
  function Row([string]$id, [string]$title, [string]$dir = 'c:\dev\src\ctop', [string]$via = 'vscode', [string]$name = $null) {
    [pscustomobject]@{ NAME = $(if ($null -ne $name) { $name } else { $title }); TITLE = $title; VIA = $via; STATE = 'idle'; CWD = $dir; _LaunchCwd = $dir
                       _SessionId = $id; _Parent = $null; _Gone = $null; _Focus = ''; _LiveKids = 0 }
  }
  function Win([string]$label, [string]$folder = 'ctop') { "$label - $folder - Visual Studio Code" }
}

Describe 'ConvertFrom-CodeTitle' {
  It 'splits from the right, so a label with " - " in it stays whole' {
    $t = ConvertFrom-CodeTitle 'fix a - b - c - ctop - Visual Studio Code'
    $t.Label | Should -BeExactly 'fix a - b - c'
    $t.Folder | Should -BeExactly 'ctop'
  }
  It 'reads nothing from <Name>' -ForEach @(
    @{ Name = 'another program'; Title = 'ctop - Visual Studio Code - Google Chrome' }
    @{ Name = 'a window with no folder'; Title = 'Welcome - Visual Studio Code' }
    @{ Name = 'a window with nothing open'; Title = 'Visual Studio Code' }
    @{ Name = 'no title'; Title = '' }
  ) { ConvertFrom-CodeTitle $Title | Should -BeNullOrEmpty }
}

Describe 'Find-CodeSessions' {
  It 'matches a whole title exactly' {
    $m = Find-CodeSessions @((Win 'short title')) @((Row 'a' 'short title'), (Row 'b' 'other'))
    $m.Marked | Should -Be @('a')
    $m.Front | Should -Be 'a'
  }
  It 'matches a title past 24 characters by its first 24 and the ellipsis VS Code shows' {
    $m = Find-CodeSessions @((Win ('ctop VS Code focus propo' + $Ell))) @((Row 'a' 'ctop VS Code focus proposal'))
    $m.Front | Should -Be 'a'
  }
  It 'does not take a 24-character cut with a plain dot, or a shorter prefix' -ForEach @(
    @{ Label = 'ctop VS Code focus propo.' }, @{ Label = 'ctop VS Code' }, @{ Label = ('ctop VS Code focus prop' + [string][char]0x2026) }
  ) {
    $m = Find-CodeSessions @((Win $Label)) @((Row 'a' 'ctop VS Code focus proposal'))
    $m.Marked.Count | Should -Be 0
    $m.Front | Should -BeNullOrEmpty
  }
  It 'marks nothing while a file tab is active, though a session is titled after that file' {
    $rows = @((Row 'a' 'PROPOSAL.md in ctop-bg-tasks'))
    $m = Find-CodeSessions @((Win 'PROPOSAL.md')) $rows
    $m.Marked.Count | Should -Be 0
    $m.Front | Should -BeNullOrEmpty
    $m.Why | Should -Match 'no Claude Code session'
  }
  It 'marks neither of two sessions that fit one label, and says so' {
    $m = Find-CodeSessions @((Win 'same title')) @((Row 'a' 'same title'), (Row 'b' 'same title'))
    $m.Marked.Count | Should -Be 0
    $m.Front | Should -BeNullOrEmpty
    $m.Why | Should -Match 'two sessions'
  }
  It 'marks neither of two sessions with one label in two folders of the same name' {
    $m = Find-CodeSessions @((Win 'same title' 'app')) @((Row 'a' 'same title' 'c:\one\app'), (Row 'b' 'same title' 'd:\two\app'))
    $m.Marked.Count | Should -Be 0
  }
  It 'needs the window''s folder to be the session''s' {
    (Find-CodeSessions @((Win 'title' 'other')) @((Row 'a' 'title'))).Marked.Count | Should -Be 0
    (Find-CodeSessions @((Win 'title' 'CTOP')) @((Row 'a' 'title' 'c:\dev\src\ctop\'))).Front | Should -Be 'a'
    (Find-CodeSessions @((Win 'title' 'ctop')) @((Row 'a' 'title' '/home/u/ctop'))).Front | Should -Be 'a'
  }
  It 'marks nothing for a window whose folder name two listed folders share, though only one session fits' {
    $m = Find-CodeSessions @((Win 'only here' 'app')) @((Row 'a' 'only here' 'c:\one\app'), (Row 'b' 'other' 'd:\two\app'))
    $m.Marked.Count | Should -Be 0
    $m.Front | Should -BeNullOrEmpty
    $m.Why | Should -Match 'two folders named app'
  }
  It 'says all of why, whatever the folder''s name holds (<Name>)' -ForEach @(
    @{ Name = 'a title sequence with no end';        Folder = "app$([char]27)]0;t";  Shown = 'app]0;t' }
    @{ Name = 'one that starts with U+009D';         Folder = "app$([char]0x9D)0;t"; Shown = 'app 0;t' }
    @{ Name = 'a color sequence cut short';          Folder = "app$([char]27)[3";    Shown = 'app[3' }
    @{ Name = 'one that starts with U+009B';         Folder = "app$([char]0x9B)3";   Shown = 'app 3' }
    @{ Name = 'a whole title sequence and a color';  Folder = "app$([char]27)]0;t$([char]7)$([char]27)[31m"; Shown = 'app' }
  ) {
    Mock Write-Frame { }
    $m = Find-CodeSessions @((Win 'only here' $Folder)) @((Row 'a' 'only here' "c:\one\$Folder"), (Row 'b' 'other' "d:\two\$Folder"))
    Set-Flash $m.Why; Show-Packet ([pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Ids = @(); BodyMap = @(); BodyY0 = 0 })
    $script:ShownFooter | Should -BeExactly "  ► sessions in two folders named $Shown are listed here: ctop can't tell which the VS Code window used last shows"
  }
  It 'matches a title holding " - "' {
    (Find-CodeSessions @((Win 'review - round 2')) @((Row 'a' 'review - round 2'))).Front | Should -Be 'a'
  }
  It 'matches the session''s name when its title is another' {
    (Find-CodeSessions @((Win 'my name')) @((Row 'a' 'generated title' -name 'my name'))).Front | Should -Be 'a'
  }
  It 'marks the session each window shows, and goes to the one the window used last shows' {
    $m = Find-CodeSessions @((Win 'two'), (Win 'one'), (Win 'README.md')) @((Row 'a' 'one'), (Row 'b' 'two'))
    @($m.Marked | Sort-Object) | Should -Be @('a', 'b')
    $m.Front | Should -Be 'b'
  }
  It 'goes nowhere when the window used last shows a file, though another window shows a session' {
    $m = Find-CodeSessions @((Win 'notes.md'), (Win 'one')) @((Row 'a' 'one'))
    $m.Marked | Should -Be @('a')
    $m.Front | Should -BeNullOrEmpty
  }
  It 'matches only a live session started in VS Code: not <Name>' -ForEach @(
    @{ Name = 'a CLI session'; Set = { param($r) $r.VIA = 'cli' } }
    @{ Name = 'a gone session'; Set = { param($r) $r._Gone = Get-Date } }
    @{ Name = 'a subagent'; Set = { param($r) $r._Parent = 'p' } }
    @{ Name = 'a Copilot chat'; Set = { param($r) $r | Add-Member -NotePropertyName _Agent -NotePropertyValue 'copilot' } }
  ) {
    $r = Row 'a' 'title'; & $Set $r
    (Find-CodeSessions @((Win 'title')) @($r)).Marked.Count | Should -Be 0
  }
  It 'says why with no VS Code window, and off Windows' {
    $none = Find-CodeSessions @() @((Row 'a' 'title'))
    $none.Front | Should -BeNullOrEmpty
    $none.Why | Should -Match 'no VS Code window'
    (Find-CodeSessions $null @((Row 'a' 'title'))).Why | Should -Match 'Windows only'
  }
}

Describe 'Update-CodeFocus' {
  BeforeEach {
    $script:CodeLast = $null; $script:Follow = $null; $script:FollowN = 0; $script:PeekId = $null
    $script:wins = @()
    $script:read = { ,@($script:wins) }
    $script:rows = @((Row 'a' 'one'), (Row 'b' 'two'), (Row 'c' 'three'))
    function Step([string[]]$titles) {
      $script:wins = $titles
      foreach ($r in $script:rows) { $r._Focus = '' }
      Update-CodeFocus $script:rows $script:read
      $script:Follow
    }
  }
  It 'marks the row and notes what f goes to' {
    Step @((Win 'two')) | Out-Null
    ($script:rows | Where-Object _Focus)._SessionId | Should -Be 'b'
    $script:CodeFront | Should -Be 'b'
  }
  It 'marks the session the window used last shows with ◆, the other windows'' with ◇, and swaps them on a switch' {
    Step @((Win 'two'), (Win 'one')) | Out-Null
    $script:rows[1]._Focus | Should -BeExactly $Mark
    $script:rows[0]._Focus | Should -BeExactly ([string][char]0x25C7)
    $script:rows[2]._Focus | Should -BeExactly ''
    Step @((Win 'one'), (Win 'two')) | Out-Null
    $script:rows[0]._Focus | Should -BeExactly $Mark
    $script:rows[1]._Focus | Should -BeExactly ([string][char]0x25C7)
  }
  It 'gives no row ◆ while the window used last shows a file' {
    Step @((Win 'notes.md'), (Win 'one')) | Out-Null
    $script:rows[0]._Focus | Should -BeExactly ([string][char]0x25C7)
    @($script:rows | Where-Object { $_._Focus -eq $Mark }).Count | Should -Be 0
  }
  It 'moves nothing for the first session seen, and moves once on a switch' {
    Step @((Win 'one')) | Should -BeNullOrEmpty
    $f = Step @((Win 'two'))
    $f.Id | Should -Be 'b'
    $seq = $f.Seq
    (Step @((Win 'two'))).Seq | Should -Be $seq -Because 'the same session again is no new move'
  }
  It 'does not move for a file tab and back to the same session' {
    Step @((Win 'one')) | Out-Null
    Step @((Win 'notes.md')) | Should -BeNullOrEmpty
    Step @((Win 'one')) | Should -BeNullOrEmpty
  }
  It 'does not move for a rename of the session shown' {
    Step @((Win 'one')) | Out-Null
    $script:rows[0].TITLE = 'one, renamed'; $script:rows[0].NAME = 'one, renamed'
    Step @((Win 'one')) | Should -BeNullOrEmpty -Because 'the tab still shows the old label for a moment'
    Step @((Win 'one, renamed')) | Should -BeNullOrEmpty
  }
  It 'does not move for a change in a window not used last' {
    Step @((Win 'one'), (Win 'two')) | Out-Null
    Step @((Win 'one'), (Win 'three')) | Should -BeNullOrEmpty
  }
  It 'does not move for a switch seen while a peek is open, nor once it closes' {
    Step @((Win 'one')) | Out-Null
    $script:PeekId = 'a'
    Step @((Win 'two')) | Should -BeNullOrEmpty
    $script:PeekId = $null
    Step @((Win 'two')) | Should -BeNullOrEmpty
  }
  It 'moves when another VS Code window, showing another session, is used' {
    Step @((Win 'one'), (Win 'two')) | Out-Null
    (Step @((Win 'two'), (Win 'one'))).Id | Should -Be 'b'
  }
  It 'reads no windows while no session started in VS Code is listed' {
    $script:rows = @((Row 'a' 'one' -via 'cli'))
    $script:calls = 0; $script:read = { $script:calls++; ,@() }
    Update-CodeFocus $script:rows $script:read
    $script:calls | Should -Be 0
    $script:CodeFront | Should -BeNullOrEmpty
  }
}

Describe 'f and the follow, in the display' {
  BeforeAll {
    function View { $v = New-View; $v.SelectedId = 'a'; $v.PeekTop = 7; $v }
    function F { [ConsoleKeyInfo]::new('f', [ConsoleKey]::F, $false, $false, $false) }
  }
  BeforeEach { $script:Flash = $null; $script:FlashUntil = [datetime]::MinValue }
  It 'f puts the cursor on the session the frame drawn after it finds, not the one on screen when it was pressed' {
    $v = View
    Apply-Key $v (F) @{ Ids = @('a', 'b'); Front = 'a'; Rev = 0 } | Should -BeNullOrEmpty
    $v.Rev | Should -Be 1 -Because 'a frame must be drawn for it'
    Complete-Front @{ Ids = @('a', 'b'); Front = 'a'; Rev = 0 } $v   # an older frame, from before the switch
    $v.SelectedId | Should -Be 'a'
    Complete-Front @{ Ids = @('a', 'b'); Front = 'b'; Rev = 1 } $v
    $v.SelectedId | Should -Be 'b'
    $v.FrontFor | Should -BeNullOrEmpty
    Complete-Front @{ Ids = @('a', 'b'); Front = 'a'; Rev = 2 } $v
    $v.SelectedId | Should -Be 'b' -Because 'one key, one move'
  }
  It 'f in a peek takes the peek there too' {
    $v = View; $v.PeekId = 'a'
    Apply-Key $v (F) @{ Ids = @('a', 'b') } | Out-Null
    Complete-Front @{ Ids = @('a', 'b'); Front = 'b'; Rev = 1 } $v
    $v.PeekId, $v.PeekTop | Should -Be @('b', 0)
  }
  It 'f says why and stays when nothing matches' {
    $v = View
    Apply-Key $v (F) @{ Ids = @('a', 'b') } | Out-Null
    Complete-Front @{ Ids = @('a', 'b'); Front = ''; FrontWhy = 'no VS Code window is open'; Rev = 1 } $v
    $v.SelectedId | Should -Be 'a'
    $v.Rev | Should -Be 1
    $script:Flash | Should -Be 'no VS Code window is open'
  }
  It 'takes a move once' {
    $v = View
    $p = @{ Ids = @('a', 'b'); Follow = @{ Seq = '1-1'; Id = 'b' } }
    Complete-Follow $p $v
    $v.SelectedId | Should -Be 'b'
    $v.SelectedId = 'a'
    Complete-Follow $p $v
    $v.SelectedId | Should -Be 'a' -Because 'you move freely after it'
  }
  It 'drops a move while a peek is open, and does not take it later' {
    $v = View; $v.PeekId = 'a'
    $p = @{ Ids = @('a', 'b'); Follow = @{ Seq = '1-1'; Id = 'b' } }
    Complete-Follow $p $v
    $v.SelectedId | Should -Be 'a'
    $v.PeekId = $null
    Complete-Follow $p $v
    $v.SelectedId | Should -Be 'a'
  }
  It 'drops a move to a session no longer listed' {
    $v = View
    Complete-Follow @{ Ids = @('a'); Follow = @{ Seq = '1-1'; Id = 'b' } } $v
    $v.SelectedId | Should -Be 'a'
    $v.Rev | Should -Be 0
  }
}

Describe 'the mark in peek' {
  BeforeAll {
    Mock Get-WindowWidth { 100 }
    function Peek($r) { foreach ($l in (Build-Peek $r)) { Strip-Ansi $(if ($l -is [hashtable]) { $l.Text } else { $l }) } }
  }
  It 'shows it on a line of its own under STATE, with what it means in words (<Focus>)' -ForEach @(
    @{ Focus = '◆'; Words = 'the window you used last' }
    @{ Focus = '◇'; Words = 'a window, not the one you used last' }
  ) {
    $lines = @(Peek ([pscustomobject]@{ NAME = 'a'; STATE = 'idle'; _SupStatus = 'idle'; _Focus = $Focus; _Act = @{} }))
    $at = [array]::IndexOf($lines, '  STATE        idle      supervisor says: idle')   # not here: a long STATE would push it off the line
    $at | Should -BeGreaterThan 0
    $lines[$at + 1] | Should -BeExactly "  VS CODE      $Focus open in $Words"
  }
  It 'says nothing of VS Code for a session no window shows' {
    $lines = @(Peek ([pscustomobject]@{ NAME = 'a'; STATE = 'idle'; _Focus = ''; _Act = @{} }))
    $lines | Should -Contain '  STATE        idle'
    $lines | Should -Not -Match 'VS CODE'
  }
}

Describe 'the mark in STATE' {
  BeforeAll {
    $script:Color = $false
    $cols = @([pscustomobject]@{ Name = 'STATE'; Width = 12; Align = 'L'; Fixed = 12 })
  }
  It 'draws <Want> and keeps the cell to its width' -ForEach @(
    @{ Kids = 0; Focus = '◆'; Want = 'idle ◆' }
    @{ Kids = 0; Focus = '◇'; Want = 'idle ◇' }
    @{ Kids = 2; Focus = '◆'; Want = 'idle +2 ◆' }
    @{ Kids = 0; Focus = '';  Want = 'idle' }
  ) {
    $r = [pscustomobject]@{ STATE = 'idle'; _LiveKids = $Kids; _Focus = $Focus }
    $line = @(Format-Row $cols $r '  ' 1)[0]
    $line.TrimEnd() | Should -BeExactly $Want
    Get-CellWidth $line | Should -Be 12
  }
  It 'never writes the mark into STATE itself' {
    $r = [pscustomobject]@{ STATE = 'idle'; _LiveKids = 0; _Focus = '◆' }
    $null = Format-Row $cols $r '  ' 1
    $r.STATE | Should -BeExactly 'idle'
  }
  It 'draws a row again when its mark changes from ◆ to ◇, ◇ to none, though nothing else did (the row cache)' {
    $script:RowCache = New-RowCache
    $seen = foreach ($f in '◆', '◇', '') {
      $r = [pscustomobject]@{ STATE = 'idle'; _LiveKids = 0; _Focus = $f }   # a new row each frame, as Build-Rows makes them
      (@(Get-RowLines $cols $r '  ' 1 'sig')[0]).TrimEnd()
    }
    $seen | Should -Be @('idle ◆', 'idle ◇', 'idle')
  }
}

# Compiled under a namespace of its own: loading CtopCon itself here would make Robustness.Tests.ps1's compile test,
# later in the same process, skip.
Describe 'the window reader (C#, compiled from ctop.ps1)' -Skip:(-not ($IsWindows -or $env:OS -eq 'Windows_NT')) {
  BeforeAll {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    $src = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:ConSrc' }, $true).Right.Expression.Value
    if (-not ('CtopConFocus.Win' -as [type])) { Add-Type -TypeDefinition ($src -replace 'namespace CtopCon', 'namespace CtopConFocus') }
  }
  It 'lists a program''s window titles, and none for a program with no window' {
    foreach ($x in @([CtopConFocus.Win]::Titles('Code.exe'))) { $x | Should -BeOfType [string] }   # none without VS Code
    @([CtopConFocus.Win]::Titles('no-such-program.exe')).Count | Should -Be 0
  }
  It 'says whether the pointer is over the terminal''s window' {
    $over = [CtopConFocus.Win]::PointerOver()
    $over | Should -BeOfType [int]; $over | Should -BeIn 1, 0, -1   # over it, elsewhere, cannot tell
  }
}

Describe 'Get-CodeWindowTitles off Windows' -Skip:($IsWindows -or $env:OS -eq 'Windows_NT') {
  It 'reads nothing, so f says Windows only' { Get-CodeWindowTitles | Should -BeNullOrEmpty }
}
