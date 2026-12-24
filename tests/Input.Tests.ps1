# Keys read from the Windows console with the mouse on: the console reports records .NET's ConsoleKey has no
# name for (a lone Alt is key code 18), and ctop must neither crash on them nor let Alt/Ctrl chords act as
# commands. The C# reader is compiled here from ctop.ps1's own source, under another namespace.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  function Ev([int]$vk, [char]$ch = [char]0, [uint32]$ctrl = 0) { [pscustomobject]@{ Kind = 1; Vk = $vk; Ch = $ch; Ctrl = $ctrl; Repeat = 1 } }
  function Drain { $out = @(); while ($script:InQ.Count) { $out += $script:InQ.Dequeue() }; , $out }
}

Describe 'Add-ConsoleInputEvents' {
  BeforeEach { $script:InQ = [System.Collections.Generic.Queue[object]]::new() }
  It 'ignores a lone <Name> key (code <Vk>) instead of stopping ctop' -ForEach @(
    @{ Name = 'Shift'; Vk = 16 }, @{ Name = 'Ctrl'; Vk = 17 }, @{ Name = 'Alt'; Vk = 18 }, @{ Name = 'Caps Lock'; Vk = 20 }
    @{ Name = 'Num Lock'; Vk = 144 }, @{ Name = 'Scroll Lock'; Vk = 145 }, @{ Name = 'Left Shift'; Vk = 160 }, @{ Name = 'Right Alt'; Vk = 165 }
  ) {
    { Add-ConsoleInputEvents @(Ev $Vk) } | Should -Not -Throw
    (Drain).Count | Should -Be 0
  }
  It 'keeps the character of a key ConsoleKey has no name for, with no key identity' {
    Add-ConsoleInputEvents @(Ev 255 ([char]0x00E9))
    $k = (Drain)[0]
    $k.KeyChar | Should -Be ([char]0x00E9)
    [int]$k.Key | Should -Be 0
  }
  It 'drops a key with neither a name nor a character' {
    Add-ConsoleInputEvents @(Ev 255)
    (Drain).Count | Should -Be 0
  }
  It 'passes an ordinary key through, with its modifiers' {
    Add-ConsoleInputEvents @((Ev 0x51 'q'), (Ev 0x51 'q' 0x2))
    $keys = Drain
    $keys[0].Key | Should -Be ([ConsoleKey]::Q)
    $keys[0].Modifiers | Should -Be ([ConsoleModifiers]0)
    $keys[1].Modifiers | Should -Be ([ConsoleModifiers]::Alt)
  }
  It 'passes a mouse event through untouched' {
    $m = [pscustomobject]@{ Kind = 2; X = 3; Y = 4 }
    Add-ConsoleInputEvents @($m)
    (Drain)[0] | Should -Be $m
  }
}

Describe 'Apply-Key with Alt or Ctrl held' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx'); $script:Layouts = @('wrap', 'truncate')
    function View { [pscustomobject]@{ Rev = 0; SelectedId = 'b'; PeekId = $null; Tick = 250; KeepMin = 15; ShowSubagents = $true; Compact = $false
                                        SortMode = 0; LayoutMode = 0; ShowGone = $true; Actions = @(); PendingCopy = $null } }
    function Chord([char]$ch, [ConsoleKey]$key, [bool]$alt, [bool]$ctl) { [ConsoleKeyInfo]::new($ch, $key, $false, $alt, $ctl) }
    $packet = @{ Ids = @('a', 'b', 'c'); PageRows = 2 }
  }
  It 'does not quit on Alt+q' {
    $v = View
    Apply-Key $v (Chord 'q' Q $true $false) $packet | Should -BeNullOrEmpty
    $v.Rev | Should -Be 0
  }
  It 'does not act on Ctrl+<Ch>' -ForEach @(@{ Ch = 'r' }, @{ Ch = 's' }, @{ Ch = 'q' }) {
    $v = View
    Apply-Key $v (Chord $Ch ([ConsoleKey][int][char]$Ch.ToUpper()) $false $true) $packet | Should -BeNullOrEmpty
    $v.Rev | Should -Be 0
  }
  It 'does not move the selection on Alt+Down' {
    $v = View
    Apply-Key $v (Chord ([char]0) DownArrow $true $false) $packet | Out-Null
    $v.SelectedId | Should -Be 'b'
  }
  It 'does not quit on Ctrl+Alt+q reported with its letter (AltGr text is never a letter command)' {
    $v = View
    Apply-Key $v (Chord 'q' Q $true $true) $packet | Should -BeNullOrEmpty
    $v.Rev | Should -Be 0
  }
  It 'takes AltGr text as the character it types (AltGr+9 is ] on a German keyboard)' {
    $v = View
    Apply-Key $v (Chord ']' D9 $true $true) $packet | Should -BeNullOrEmpty
    $v.Tick | Should -Be 200
  }
}

Describe 'the console reader (C#, compiled from ctop.ps1)' -Skip:(-not ($IsWindows -or $env:OS -eq 'Windows_NT')) {
  BeforeAll {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    $assign = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:ConSrc' }, $true)
    $src = $assign.Right.Extent.Text -replace "^@'\r?\n", '' -replace "\r?\n'@$", ''
    if (-not ('CtopConTest.Con' -as [type])) { Add-Type -TypeDefinition ($src -replace 'namespace CtopCon', 'namespace CtopConTest') }
    function Rec([int]$vk, [int]$ch = 0, [uint32]$ctrl = 0, [bool]$down = $true) {
      $k = [CtopConTest.KEY_EVENT_RECORD]::new(); $k.bKeyDown = [int]$down; $k.wRepeatCount = 1; $k.wVirtualKeyCode = $vk; $k.UnicodeChar = $ch; $k.dwControlKeyState = $ctrl
      $r = [CtopConTest.INPUT_RECORD]::new(); $r.EventType = 1; $r.Key = $k; $r
    }
  }
  It 'drops a lone modifier key-down' {
    [CtopConTest.Con]::ConvertRecord((Rec 18 0 0x2)) | Should -BeNullOrEmpty
  }
  It 'drops the digits typed with Alt held to compose a character on the number pad' {
    [CtopConTest.Con]::ConvertRecord((Rec 0x61 0 0x2)) | Should -BeNullOrEmpty
  }
  It 'keeps the composed character the console delivers when Alt is released' {
    $e = [CtopConTest.Con]::ConvertRecord((Rec 18 0x00E9 0 $false))
    $e.Ch | Should -Be ([char]0x00E9)
    $e.Vk | Should -Be 0
  }
  It 'drops other key-ups' {
    [CtopConTest.Con]::ConvertRecord((Rec 0x51 0x71 0 $false)) | Should -BeNullOrEmpty
  }
  It 'keeps an ordinary key-down' {
    $e = [CtopConTest.Con]::ConvertRecord((Rec 0x51 0x71))
    $e.Vk | Should -Be 0x51
    $e.Ch | Should -Be 'q'
  }
}

# A click on a footer item presses its key: every "<key> <label>" item, whatever its label, and each key of an
# item that names several ("t/y/n/d copy", "+/- keep", "↑↓ select"), on that key's own cells.
Describe 'Resolve-Mouse on the footer' {
  BeforeAll {
    Mock Get-WindowHeight { 40 }
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:Layouts = @('wrap', 'truncate')
    $script:SortMode = 0; $script:Compact = $false; $script:ShowSubagents = $false; $script:ShowJobs = $true; $script:ShowGone = $true; $script:KeepMin = 60
    function Click($packet, [int]$x) {   # on the bottom line of a frame that came as the worker's do; the key pressed
      Mock Write-Frame { }; Show-Packet (Read-WorkerFrame (ConvertTo-AsciiJson $packet)); $script:Pressed = ''
      Mock Apply-Key { $script:Pressed = if ([int]$k.KeyChar -gt 32) { [string]$k.KeyChar } else { [string]$k.Key } }
      $top = try { [Console]::WindowTop } catch { 0 }
      $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = $x; Y = 39 + $top; Buttons = [uint32]1; Flags = [uint32]0 })
      Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
      $null = Read-Keys (New-View) $packet; $script:Pressed
    }
    function Packet { $f = Build-Footer; @{ Lines = @('x'); Footer = $f.Line; Clicks = @(Get-ClickCells $f.Items); Ids = @('a'); PageRows = 1; Rev = 1; BodyMap = @(); BodyY0 = 0 } }
  }
  It 'presses <Key> for a click on "<Item>"' -ForEach @(
    @{ Layout = 0; Item = 'v wrap'; Key = 'v' }, @{ Layout = 1; Item = 'v truncate'; Key = 'v' },
    @{ Layout = 0; Item = 'o sort:activity'; Key = 'o' }, @{ Layout = 0; Item = 'p peer ID'; Key = 'p' }, @{ Layout = 0; Item = 'x closed'; Key = 'x' }, @{ Layout = 0; Item = 'j jobs'; Key = 'j' }, @{ Layout = 0; Item = 'enter peek'; Key = 'Enter' }, @{ Layout = 0; Item = 'q quit'; Key = 'q' }
  ) {
    Mock Get-WindowWidth { 300 }
    $script:LayoutMode = $Layout
    $p = Packet; $plain = Strip-Ansi $p.Footer
    $at = $plain.IndexOf($Item); $at | Should -BeGreaterOrEqual 0 -Because $plain
    foreach ($x in $at, ($at + 1), ($at + $Item.Length - 1)) { Click $p $x | Should -Be $Key -Because "column $x of '$Item'" }
    foreach ($x in ($at - 1), ($at + $Item.Length)) { Click $p $x | Should -Be '' -Because "the blanks beside '$Item' are not its text" }
  }
  # the arrows and PgUp/PgDn named keys that no click could press
  It 'presses the key clicked in "<Item>", and none beside them (<Width> columns)' -ForEach @(
    @{ Width = 300; Item = 't/y/n/d copy'; Keys = @('t', '', 'y', '', 'n', '', 'd', '', '') }
    @{ Width = 300; Item = '+/- keep'; Keys = @('+', '', '-', '', '') }
    @{ Width = 300; Item = '↑↓ select'; Keys = @('UpArrow', 'DownArrow', '', '') }
    @{ Width = 300; Item = 'PgUp/PgDn'; Keys = @('PageUp', 'PageUp', 'PageUp', 'PageUp', '', 'PageDown', 'PageDown', 'PageDown', 'PageDown', '') }
    @{ Width = 120; Item = '+/- keep'; Keys = @('+', '', '-', '', '') }
  ) {
    Mock Get-WindowWidth { $Width }
    $script:LayoutMode = 0
    $p = Packet; $plain = Strip-Ansi $p.Footer
    $at = $plain.IndexOf($Item); $at | Should -BeGreaterOrEqual 0 -Because $plain
    for ($i = 0; $i -lt $Keys.Count; $i++) { Click $p ($at + $i) | Should -BeExactly $Keys[$i] -Because "cell $i of '$Item'" }
  }
  It 'presses no key on a line that shows something else in the keys'' place' {
    Mock Get-WindowWidth { 300 }; $p = Packet; $at = (Strip-Ansi $p.Footer).IndexOf('q quit')
    try { Set-Flash 'a message'; Click $p $at | Should -Be '' } finally { Set-Flash '' 0 }
    Click $p $at | Should -Be 'q'
  }
}

Describe 'Copy-From y' {
  It 'says so when the session has no resume command, instead of doing nothing' {
    $script:Flash = ''
    Copy-From 'y' @{ Resume = '' }
    $script:Flash | Should -Match 'no resume command'
  }
}

# The help screen and the closed-sessions log page through lines longer than the window. The wheel (Windows,
# mouse on) and the arrows scroll; PgUp/PgDn move a page; any other key pages forward and closes on the last
# page; q and Esc close. Clicks and pointer moves do nothing there.
Describe 'paging help and the closed-sessions log' {
  BeforeAll {
    function Key([ConsoleKey]$k, [char]$ch = [char]0) { [ConsoleKeyInfo]::new($ch, $k, $false, $false, $false) }
    function Wheel([int]$delta) { [pscustomobject]@{ Kind = 2; X = 5; Y = 5; Buttons = [uint32]([long]($delta -band 0xFFFF) -shl 16); Flags = [uint32]4 } }
    $script:WheelLines = 3
  }
  It 'reads a wheel notch <Delta> as <Want>' -ForEach @(@{ Delta = 120; Want = 1 }, @{ Delta = -120; Want = -1 }, @{ Delta = 240; Want = 2 }, @{ Delta = -360; Want = -3 }, @{ Delta = 30; Want = 1 }, @{ Delta = -15; Want = -1 }) {
    Get-WheelNotches (Wheel $Delta) | Should -Be $Want
  }
  It 'reads no notch from a click or a pointer move' {
    Get-WheelNotches ([pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]1; Flags = [uint32]0 }) | Should -Be 0
    Get-WheelNotches ([pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]0; Flags = [uint32]1 }) | Should -Be 0
  }
  It 'still moves the cursor one row per wheel event in the table' {
    (Resolve-Mouse (Wheel -120) @() $false 0).Key.Key | Should -Be ([ConsoleKey]::DownArrow)
    (Resolve-Mouse (Wheel 120) @() $false 0).Key.Key | Should -Be ([ConsoleKey]::UpArrow)
  }
  It 'steps <What> from line <Top> to <Want>' -ForEach @(
    @{ What = 'wheel down';  Top = 0;  Inp = { Wheel -120 };                         Want = 3;  Close = $false }
    @{ What = 'wheel down, near the end'; Top = 19; Inp = { Wheel -120 };            Want = 20; Close = $false }
    @{ What = 'wheel down, at the end'; Top = 20; Inp = { Wheel -120 };              Want = 20; Close = $false }
    @{ What = 'wheel up';    Top = 10; Inp = { Wheel 120 };                          Want = 7;  Close = $false }
    @{ What = 'wheel up, at the top'; Top = 1; Inp = { Wheel 240 };                  Want = 0;  Close = $false }
    @{ What = 'Down';        Top = 4;  Inp = { Key DownArrow };                      Want = 5;  Close = $false }
    @{ What = 'Up';          Top = 4;  Inp = { Key UpArrow };                        Want = 3;  Close = $false }
    @{ What = 'PageDown';    Top = 4;  Inp = { Key PageDown };                       Want = 14; Close = $false }
    @{ What = 'PageUp';      Top = 4;  Inp = { Key PageUp };                         Want = 0;  Close = $false }
    @{ What = 'space';       Top = 0;  Inp = { Key Spacebar ' ' };                   Want = 10; Close = $false }
    @{ What = 'space, before the last page'; Top = 15; Inp = { Key Spacebar ' ' };   Want = 20; Close = $false }
    @{ What = 'space, on the last page'; Top = 20; Inp = { Key Spacebar ' ' };       Want = 20; Close = $true }
    @{ What = 'q';           Top = 3;  Inp = { Key Q 'q' };                          Want = 3;  Close = $true }
    @{ What = 'Esc';         Top = 3;  Inp = { Key Escape ([char]27) };              Want = 3;  Close = $true }
  ) {
    $s = Step-Pager $Top 10 30 (& $Inp)   # 30 lines, 10 a page: the last page starts at line 20
    $s.Top | Should -Be $Want
    $s.Close | Should -Be $Close
  }
  It 'ignores a click and a pointer move' {
    Step-Pager 4 10 30 ([pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]1; Flags = [uint32]0 }) | Should -BeNullOrEmpty
    Step-Pager 4 10 30 ([pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]0; Flags = [uint32]1 }) | Should -BeNullOrEmpty
  }
  It 'closes on any key when everything fits on one page' {
    (Step-Pager 0 10 4 (Key Spacebar ' ')).Close | Should -BeTrue
    (Step-Pager 0 10 4 (Wheel -120)).Close | Should -BeFalse
  }
  It 'opens one page for <Typed>, typed in one go, and shows line <Want> of it' -ForEach @(
    @{ Typed = 'hq'; Want = '1' }       # its q was dropped, and took a second press
    @{ Typed = 'xq'; Want = '1' }
    @{ Typed = 'h q'; Want = '1 11' }
    @{ Typed = 'hhhq'; Want = '1' }     # a held key's repeats, which came while ctop was busy: not for the page
    @{ Typed = 'xxq'; Want = '1' }
    @{ Typed = 'xm.xq'; Want = '1' }    # a pointer move (m) and a click (.) between them do nothing in the page
    @{ Typed = 'hmhmq'; Want = '1' }
    @{ Typed = 'hwhq'; Want = '1 4 14' }   # the wheel does: the h after it is for the page
  ) {
    $script:InQ = [Collections.Generic.Queue[object]]::new(); $script:Waiting = [Collections.Generic.Queue[object]]::new(); $script:Tops = @()
    foreach ($c in $Typed.ToCharArray()) {
      $script:Waiting.Enqueue($(switch ($c) { 'm' { [pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]0; Flags = [uint32]1 } } '.' { [pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]1; Flags = [uint32]0 } }
                                             'w' { Wheel -120 } ' ' { Key Spacebar $c } default { Key "$c".ToUpper() $c } }))
    }
    Mock Add-WaitingInput { while ($script:Waiting.Count) { $script:InQ.Enqueue($script:Waiting.Dequeue()) } }
    Mock Start-Sleep { throw 'the page is still open, and waits for a key' }
    Mock Get-WindowHeight { 13 }; Mock Get-WindowWidth { 80 }; Mock Clear-Screen { }   # 10 lines a page
    Mock Write-Frame { $script:Tops += [regex]::Match($Footer, 'lines (\d+)-').Groups[1].Value }
    Mock Get-HelpCheatSheet { 1..60 | ForEach-Object { "line $_" } }; Mock Update-TranscriptIndex { }; Mock Read-ClosedLog { }; Mock Get-ClosedLines { 1..60 | ForEach-Object { "line $_" } }
    Read-Keys (New-View) @{ Ids = @(); PageRows = 1 } | Should -Be 'keys' -Because 'the q was the page''s'
    $script:Tops -join ' ' | Should -Be $Want
    $script:InQ.Count + $script:Waiting.Count | Should -Be 0
  }
  It 'redraws the page at the new height after a resize' {
    $script:Frames = [Collections.Generic.List[object]]::new()
    $script:H = 13; $script:Polls = 0
    Mock Get-WindowHeight { $script:H }
    Mock Get-WindowWidth { 80 }
    Mock Clear-Screen { }
    Mock Start-Sleep { }
    Mock Next-Input { $script:Polls++; if ($script:Polls -eq 1) { $script:H = 23; $null } else { Key Q 'q' } }
    Mock Write-Frame { $script:Frames.Add(@{ Lines = @($lines); Footer = $Footer }) }
    Show-Pager { 1..30 | ForEach-Object { "line $_" } }
    @($script:Frames | ForEach-Object { $_.Lines.Count }) | Should -Be @(10, 20)
    Should -Invoke Clear-Screen -Times 1 -Exactly
  }
  It 'draws the lines the wheel scrolls to, and closes on q' {
    $script:Frames = [Collections.Generic.List[object]]::new()
    $script:Feed = [Collections.Generic.Queue[object]]::new()
    foreach ($e in @((Wheel -120), (Wheel -120), ([pscustomobject]@{ Kind = 2; X = 1; Y = 1; Buttons = [uint32]1; Flags = [uint32]0 }), (Wheel 120), (Key Q 'q'))) { $script:Feed.Enqueue($e) }
    Mock Get-WindowHeight { 13 }   # 10 lines a page
    Mock Next-Input { if ($script:Feed.Count) { $script:Feed.Dequeue() } else { throw 'the pager read past its input' } }
    Mock Write-Frame { $script:Frames.Add(@{ Lines = @($lines); Footer = $Footer }) }
    Mock Get-WindowWidth { 80 }
    Show-Pager { 1..30 | ForEach-Object { "line $_" } }
    @($script:Frames | ForEach-Object { $_.Lines[0] }) | Should -Be @('line 1', 'line 4', 'line 7', 'line 4')
    $script:Frames[0].Lines.Count | Should -Be 10
    $script:Frames[1].Footer | Should -Match 'lines 4-13 of 30'
  }
}
