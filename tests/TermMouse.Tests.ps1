# Keys and the mouse in a Linux or macOS terminal: ctop reads the terminal's own bytes (/dev/tty, in
# non-canonical mode) and parses keys and mouse reports from them (Read-TtySequence, Read-TtyInput). These tests
# feed bytes as the terminal sends them (measured 2026-11-30 on PowerShell 7.6.9 under tmux 3.4: an SGR report
# whole, F1 as ESC O P, a legacy report as ESC [ M and three raw bytes, Up as ESC O A or ESC [ A, PgDn as ESC [ 6 ~,
# a paste between ESC [ 200 ~ and ESC [ 201 ~).
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:T0 = [datetime]::new(2026, 11, 30, 12, 0, 0, [DateTimeKind]::Utc)
  # the bytes of $text (UTF-8), with ESC written as `e
  function B([string]$text) { , [Text.Encoding]::UTF8.GetBytes(($text -replace '`e', [string][char]27)) }
  function Reset-Tty {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    $script:TtyBuf = [System.Collections.Generic.List[byte]]::new(); $script:TtyWait = $null; $script:TtyPaste = $false
    $script:TtyDrained = 0; $script:Tty = $null
  }
  # feed $bytes as one read, and return what the queue holds then (taken out)
  function Feed([byte[]]$bytes) {
    $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue($bytes)
    Read-TtyInput { if ($q.Count) { , $q.Dequeue() } }
    $out = @(); while ($script:InQ.Count) { $out += $script:InQ.Dequeue() }; , $out
  }
  function Show($items) { @($items | ForEach-Object { if ($_ -is [ConsoleKeyInfo]) { if ($_.KeyChar -gt ' ') { [string]$_.KeyChar } else { [string]$_.Key } } else { 'mouse' } }) }
  # the terminal's reads: each call gives the next batch, or nothing
  function Batches([object[]]$batches) { $q = [System.Collections.Generic.Queue[object]]::new(); foreach ($b in $batches) { $q.Enqueue($b) }; { if ($q.Count) { , $q.Dequeue() } }.GetNewClosure() }
}

Describe 'ConvertFrom-SgrMouse' {
  BeforeEach { $script:LastPress = $null }
  It 'reads a move with no button as a pointer move at 0-based cells' {
    $e = ConvertFrom-SgrMouse '[<35;10;5M' $T0
    $e.X | Should -Be 9; $e.Y | Should -Be 4; $e.Flags | Should -Be 1; $e.Buttons | Should -Be 0
  }
  It 'reads a left press and its release' {
    (ConvertFrom-SgrMouse '[<0;12;6M' $T0).Buttons | Should -Be 1
    $r = ConvertFrom-SgrMouse '[<0;12;6m' $T0
    $r.Buttons | Should -Be 0; $r.Flags | Should -Be 0
  }
  It 'reads a second left press on the same cell within 500 ms as a double-click, and a third as a click again' {
    (ConvertFrom-SgrMouse '[<0;3;4M' $T0).Flags | Should -Be 0
    (ConvertFrom-SgrMouse '[<0;3;4M' $T0.AddMilliseconds(300)).Flags | Should -Be 2
    (ConvertFrom-SgrMouse '[<0;3;4M' $T0.AddMilliseconds(400)).Flags | Should -Be 0
  }
  It 'does not read presses <What> as a double-click' -ForEach @(
    @{ What = 'on another cell'; Second = '[<0;4;4M'; Ms = 100 }, @{ What = '600 ms apart'; Second = '[<0;3;4M'; Ms = 600 }
  ) {
    $null = ConvertFrom-SgrMouse '[<0;3;4M' $T0
    (ConvertFrom-SgrMouse $Second $T0.AddMilliseconds($Ms)).Flags | Should -Be 0
  }
  It 'gives the wheel''s direction as Windows does, which Resolve-Mouse turns into <Key>' -ForEach @(
    @{ Report = '[<64;5;5M'; Key = 'UpArrow' }, @{ Report = '[<65;5;5M'; Key = 'DownArrow' }
  ) {
    $e = ConvertFrom-SgrMouse $Report $T0
    $e.Flags | Should -Be 4
    (Resolve-Mouse $e '' $false 0).Key.Key | Should -Be $Key
  }
  It 'reads the right and middle buttons as buttons Resolve-Mouse ignores, and a drag as no pointer move' {
    (ConvertFrom-SgrMouse '[<2;5;5M' $T0).Buttons | Should -Be 2
    (ConvertFrom-SgrMouse '[<1;5;5M' $T0).Buttons | Should -Be 4
    Resolve-Mouse (ConvertFrom-SgrMouse '[<2;5;5M' $T0) '' $false 0 | Should -BeNullOrEmpty
    $d = ConvertFrom-SgrMouse '[<32;5;5M' $T0
    $d.Flags | Should -Be 1; $d.Buttons | Should -Be 1
  }
  It 'adds the window''s top line to Y, as the Windows console reports Y' {
    (ConvertFrom-SgrMouse '[<35;1;1M' $T0 7).Y | Should -Be 7
  }
  It 'ignores <What>' -ForEach @(
    @{ What = 'a sideways wheel'; Report = '[<66;5;5M' }, @{ What = 'an extra button'; Report = '[<128;5;5M' }
    @{ What = 'a cell 0'; Report = '[<0;0;5M' }, @{ What = 'anything else'; Report = '[A' }
  ) {
    ConvertFrom-SgrMouse $Report $T0 | Should -BeNullOrEmpty
  }
}

Describe 'Read-TtyInput: mouse reports' {
  BeforeEach { Reset-Tty }
  It 'reads an SGR report as one mouse event' {
    $out = Feed (B '`e[<35;10;5M')
    $out.Count | Should -Be 1
    $out[0].X | Should -Be 9; $out[0].Flags | Should -Be 1
  }
  It 'keeps the keys around reports, in order' {
    Show (Feed (B 'j`e[<0;2;2M`e[<0;2;2mq')) | Should -Be @('j', 'mouse', 'mouse', 'q')
  }
  It 'joins a report split across reads, past an Escape''s 50 ms, once its ESC [ has come' {
    (Feed (B '`e[<35;1')).Count | Should -Be 0
    Start-Sleep -Milliseconds 120
    (Feed (B '')).Count | Should -Be 0
    Show (Feed (B '0;5M')) | Should -Be @('mouse')
  }
  It 'reads a legacy report (ESC [ M and three raw bytes) as one event, at column 81 and past column 95' {
    $out = Feed ([byte[]](0x1b, 0x5b, 0x4d, 0x43, 0x71, 0x21))    # a move at column 81 (its byte is q), line 1
    $out.Count | Should -Be 1; $out[0].X | Should -Be 80; $out[0].Y | Should -Be 0
    $out = Feed ([byte[]](0x1b, 0x5b, 0x4d, 0x43, 0xc2, 0xa1, 0x71))   # column 162, line 129, then a real q
    Show $out | Should -Be @('mouse', 'q')
    $out[0].X | Should -Be 161; $out[0].Y | Should -Be 128
  }
  It 'joins a legacy report split inside its bytes, so its q is no key' {
    (Feed ([byte[]](0x1b, 0x5b, 0x4d, 0x43))).Count | Should -Be 0
    Start-Sleep -Milliseconds 120
    Show (Feed ([byte[]](0x71, 0x21))) | Should -Be @('mouse')
  }
  It 'leaves no click history from a press inside a paste, so the next click is no double-click' {
    $null = Feed (B '`e[200~`e[<0;3;4M`e[201~')
    $script:LastPress | Should -BeNullOrEmpty
    (Feed (B '`e[<0;3;4M'))[0].Flags | Should -Be 0
  }
  It 'drops a mouse report inside a paste, and gives the pasted text as keys' {
    Show (Feed (B '`e[200~[<65;5;5M`e[<0;1;1M`e[201~')) | Should -Be @('[', '<', '6', '5', ';', '5', ';', '5', 'M')
    $script:TtyPaste | Should -BeFalse
  }
}

Describe 'Read-TtyInput: keys' {
  BeforeEach { Reset-Tty }
  It 'reads <Name> as <Key>' -ForEach @(
    @{ Name = 'ESC [ A'; Bytes = '`e[A'; Key = 'UpArrow' }, @{ Name = 'ESC O A'; Bytes = '`eOA'; Key = 'UpArrow' }
    @{ Name = 'ESC [ B'; Bytes = '`e[B'; Key = 'DownArrow' }, @{ Name = 'ESC O B'; Bytes = '`eOB'; Key = 'DownArrow' }
    @{ Name = 'ESC [ 5 ~'; Bytes = '`e[5~'; Key = 'PageUp' }, @{ Name = 'ESC [ 6 ~'; Bytes = '`e[6~'; Key = 'PageDown' }
    @{ Name = 'ESC [ H'; Bytes = '`e[H'; Key = 'Home' }, @{ Name = 'ESC [ 1 ~'; Bytes = '`e[1~'; Key = 'Home' }, @{ Name = 'ESC O H'; Bytes = '`eOH'; Key = 'Home' }
    @{ Name = 'ESC [ F'; Bytes = '`e[F'; Key = 'End' }, @{ Name = 'ESC [ 4 ~'; Bytes = '`e[4~'; Key = 'End' }
    @{ Name = 'CR'; Bytes = "`r"; Key = 'Enter' }, @{ Name = 'LF (Ctrl+J, as .NET reads it)'; Bytes = "`n"; Key = 'J' }
    @{ Name = 'DEL'; Bytes = [string][char]0x7f; Key = 'Backspace' }, @{ Name = 'TAB'; Bytes = "`t"; Key = 'Tab' }
    @{ Name = 'ESC O P (F1)'; Bytes = '`eOP'; Key = 'F1' }, @{ Name = 'ESC [ 15 ~ (F5)'; Bytes = '`e[15~'; Key = 'F5' }
    @{ Name = 'ESC [ 24 ~ (F12)'; Bytes = '`e[24~'; Key = 'F12' }, @{ Name = 'ESC [ a (rxvt Shift+Up)'; Bytes = '`e[a'; Key = 'UpArrow' }
  ) {
    $out = Feed (B $Bytes)
    $out.Count | Should -Be 1
    [string]$out[0].Key | Should -Be $Key
  }
  It 'reads F1 followed by keys as F1 and those keys, so q still quits' {
    Show (Feed (B '`eOPqrr')) | Should -Be @('F1', 'q', 'r', 'r')
  }
  It 'carries Ctrl from a modified key (ESC [ 1 ; 5 A), which ctop then ignores' {
    $k = (Feed (B '`e[1;5A'))[0]
    $k.Key | Should -Be ([ConsoleKey]::UpArrow)
    $k.Modifiers | Should -Be ([ConsoleModifiers]::Control)
  }
  It 'reads a control byte as Ctrl and its letter' {
    $k = (Feed ([byte[]](0x03)))[0]
    $k.Key | Should -Be ([ConsoleKey]::C); $k.Modifiers | Should -Be ([ConsoleModifiers]::Control)
  }
  It 'reads ESC and a character as Alt and that character, which ctop ignores' {
    $k = (Feed (B '`eq'))[0]
    $k.KeyChar | Should -Be 'q'; $k.Modifiers | Should -Be ([ConsoleModifiers]::Alt)
  }
  It 'reads a UTF-8 character whole, also when it is split across reads' {
    Show (Feed (B 'é')) | Should -Be @('é')
    (Feed ([byte[]](0xc3))).Count | Should -Be 0
    Show (Feed ([byte[]](0xa9))) | Should -Be @('é')
  }
  It 'reads an Escape on its own once 50 ms pass with nothing after it' {
    (Feed (B '`e')).Count | Should -Be 0
    Start-Sleep -Milliseconds 80
    Show (Feed (B '')) | Should -Be @('Escape')
  }
  It 'reads Escape before a key''s sequence (ESC ESC [ B) as Alt and that key, as .NET does (which ctop ignores)' {
    $out = Feed (B '`e`e[B')
    $out.Count | Should -Be 1
    $out[0].Key | Should -Be ([ConsoleKey]::DownArrow); $out[0].Modifiers | Should -Be ([ConsoleModifiers]::Alt)
    $k = (Feed (B '`e`eOP'))[0]
    $k.Key | Should -Be ([ConsoleKey]::F1); $k.Modifiers | Should -Be ([ConsoleModifiers]::Alt)
  }
  It 'reads Escape before a mouse report as Escape and the report, the report read once' {
    Show (Feed (B '`e`e[<35;10;5M')) | Should -Be @('Escape', 'mouse')
    Show (Feed ([byte[]](0x1b, 0x1b, 0x5b, 0x4d, 0x43, 0x71, 0x21))) | Should -Be @('Escape', 'mouse')
  }
  It 'reads two Escapes typed together as two Escapes' {
    (Feed (B '`e`e')).Count | Should -Be 0
    Start-Sleep -Milliseconds 80
    Show (Feed (B '')) | Should -Be @('Escape')
    Start-Sleep -Milliseconds 80
    Show (Feed (B '')) | Should -Be @('Escape')
  }
  It 'reads the Linux console''s F1 to F5 (ESC [ [ A to E), and drops ESC [ [ with anything else' {
    Show (Feed (B '`e[[A`e[[E')) | Should -Be @('F1', 'F5')
    Show (Feed (B '`e[[Zq')) | Should -Be @('Z', 'q')
  }
  It 'reads an unfinished SS3 (ESC O) before a legacy report as Alt+O and the report, so the report''s q is no key' {
    $out = Feed ([byte[]](0x1b, 0x4f, 0x1b, 0x5b, 0x4d, 0x43, 0x71, 0x21))
    Show $out | Should -Be @('O', 'mouse')
    $out[0].Modifiers -band [ConsoleModifiers]::Alt | Should -Be ([ConsoleModifiers]::Alt)
  }
  It 'drops a sequence ctop has no key for, and keeps what follows' {
    Show (Feed (B '`e[99~q')) | Should -Be @('q')
  }
  It 'reads the application keypad (ESC O and a letter) as .NET does: operators, and navigation for its digits' {
    Show (Feed (B '`eOk`eOm`eOj`eOo')) | Should -Be @('+', '-', '*', '/')
    Show (Feed (B '`eOy`eOs`eOp`eOn`eOq`eOx`eOr')) | Should -Be @('PageUp', 'PageDown', 'Insert', 'Delete', 'End', 'UpArrow', 'DownArrow')
    Show (Feed (B '`eOT`eO[')) | Should -Be @('F5', 'F12')
    # ESC O w: End, and Home on rxvt (as .NET: MapKeyIdOXterm's isRxvt, from TERM)
    $term = $env:TERM
    try {
      $env:TERM = 'xterm-256color'; Show (Feed (B '`eOw')) | Should -Be @('End')
      $env:TERM = 'rxvt-unicode-256color'; Show (Feed (B '`eOw')) | Should -Be @('Home')
    } finally { $env:TERM = $term }
    $k = (Feed (B '`eOa'))[0]
    $k.Key | Should -Be ([ConsoleKey]::UpArrow); $k.Modifiers | Should -Be ([ConsoleModifiers]::Shift)
  }
  It 'reads a lone ESC and one character (ESC O, ESC [) as Alt and that character once its wait is over, as .NET does' {
    (Feed (B '`eO')).Count | Should -Be 0
    Start-Sleep -Milliseconds 80
    $k = (Feed (B ''))[0]
    $k.KeyChar | Should -Be 'O'; $k.Modifiers -band [ConsoleModifiers]::Alt | Should -Be ([ConsoleModifiers]::Alt)
  }
  It 'drops ESC [ < with what is no mouse report after it, and is no mouse report' {
    $r = Read-TtySequence ([System.Collections.Generic.List[byte]]::new([byte[]](B '`e[<q'))) 0
    $r.Len | Should -Be 4; $r.Mouse | Should -BeNullOrEmpty
  }
  It 'keeps a report after an unfinished ESC [ (Alt+[ typed just before it)' {
    Show (Feed (B '`e[`e[<35;10;5M')) | Should -Be @('mouse')
  }
  It 'reads a broken UTF-8 lead byte as U+FFFD and keeps the byte after it (C3 71 is U+FFFD and q)' {
    $out = Feed ([byte[]](0xc3, 0x71))
    $out.Count | Should -Be 2
    [int]$out[0].KeyChar | Should -Be 0xFFFD
    $out[1].KeyChar | Should -Be 'q'
  }
  It 'gives a character past U+FFFF as its two halves' {
    (Feed ([Text.Encoding]::UTF8.GetBytes([char]::ConvertFromUtf32(0x1F600)))).Count | Should -Be 2
  }
}

Describe 'Read-PageKey in a terminal' {
  BeforeEach { Reset-Tty }
  It 'takes one key, skips a mouse move before it, and leaves the key after it for the table' {
    $k = Read-PageKey (Batches @((B ''), (B '`e[<35;10;5Mqq')))
    $k.KeyChar | Should -Be 'q'
    $script:InQ.Count | Should -Be 1
    $script:InQ.Peek().KeyChar | Should -Be 'q'
  }
  It 'drops an Escape the drain found, as it drops what came before the page' {
    $k = Read-PageKey (Batches @((B '`e'), (B ''), (B ''), (B ''), (B ''), (B ''), (B ''), (B 'q')))
    $k.KeyChar | Should -Be 'q'
  }
  It 'takes a q right after a drained Escape as the page key, not as Alt+q' {
    $k = Read-PageKey (Batches @((B '`e'), (B 'q')))
    $k.KeyChar | Should -Be 'q'
    $k.Modifiers | Should -Be ([ConsoleModifiers]0)
  }
  It 'reads a report that makes no event (<What>) whose start the drain found as that report, not as page keys' -ForEach @(
    @{ What = 'legacy, sideways wheel'; First = [byte[]](0x1b, 0x5b, 0x4d, 0x62); Rest = [byte[]](0x71, 0x21) }
    @{ What = 'SGR, sideways wheel'; First = [Text.Encoding]::ASCII.GetBytes("$([char]27)[<66;5"); Rest = [Text.Encoding]::ASCII.GetBytes(';5M') }
  ) {
    $k = Read-PageKey (Batches @($First, $Rest, (B 'x')))
    $k.KeyChar | Should -Be 'x'
  }
  It 'takes a fresh q after a drained ESC [ < as the page key (no report is made of them)' {
    $k = Read-PageKey (Batches @((B '`e[<'), (B 'q')))
    $k.KeyChar | Should -Be 'q'
  }
  It 'reads a report whose start the drain found and whose rest came after as the report, not as page keys' {
    $k = Read-PageKey (Batches @((B '`e[<35;1'), (B '0;5M'), (B 'q')))
    $k.KeyChar | Should -Be 'q'
  }
}

Describe 'a pager in a terminal' {
  It 'forgets a press seen in a pager, so the table''s next click is no double-click' {
    $script:TermMouse = $false
    $null = ConvertFrom-SgrMouse '[<0;3;4M' ([datetime]::UtcNow)
    Resume-TermMouse
    (ConvertFrom-SgrMouse '[<0;3;4M' ([datetime]::UtcNow)).Flags | Should -Be 0
  }
}

Describe 'Enable-Mouse and Disable-Mouse in a terminal' {
  It 'leaves the mouse off on Linux and macOS without -Mouse' -Skip:($IsWindows -or $env:OS -eq 'Windows_NT') {
    $script:TermMouse = $false; $script:TtyPending = $false
    $NoMouse = $false; $Mouse = $false
    Enable-Mouse
    $script:TermMouse | Should -BeFalse
    $script:TtyPending | Should -BeFalse
  }
  It 'leaves the keys to .NET on a terminal with SCO keys, also with -Mouse (its F1 is ESC [ M)' -Skip:($IsWindows -or $env:OS -eq 'Windows_NT') {
    $script:TermMouse = $false; $script:TtyPending = $false; $script:Tty = $false
    $NoMouse = $false; $Mouse = $true
    $term = $env:TERM
    try {
      $env:TERM = 'putty-sco'
      Mock Start-Tty { }
      Enable-Mouse
      Should -Invoke Start-Tty -Times 0
      $script:TtyPending | Should -BeFalse
      $script:TermMouse | Should -BeFalse
    } finally { $env:TERM = $term }
  }
  It 'writes nothing and stays off with -NoMouse, also with -Mouse' {
    $script:TermMouse = $false; $script:TtyPending = $false
    $NoMouse = $true; $Mouse = $true
    Enable-Mouse
    $script:TtyPending | Should -BeFalse
    $script:TermMouse | Should -BeFalse
  }
  It 'turns nothing off on exit when it turned nothing on' {
    $script:TermMouse = $false; $script:ConModeOld = $null; $script:Tty = $null
    { Disable-Mouse } | Should -Not -Throw
    $script:TermMouse | Should -BeFalse
  }
}
