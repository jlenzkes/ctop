# The mouse in a Linux or macOS terminal: xterm's SGR reports (ESC [ < b ; x ; y M / m) come in on standard
# input, which .NET's ReadKey hands over as Escape and then one key per character (PowerShell 7.6.9 on
# Ubuntu 24.04 under tmux, measured 2026-11-30). ctop puts them back together into the event the Windows
# console would give, so Resolve-Mouse and the hover box serve both.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:T0 = [datetime]::new(2026, 11, 30, 12, 0, 0, [DateTimeKind]::Utc)
  # the keys ReadKey gives for $text: Escape, then each character
  function Keys([string]$text) {
    foreach ($ch in $text.ToCharArray()) {
      if ($ch -eq [char]27) { [ConsoleKeyInfo]::new([char]27, [ConsoleKey]::Escape, $false, $false, $false) }
      else { [ConsoleKeyInfo]::new($ch, [Enum]::ToObject([ConsoleKey], 0), $false, $false, $false) }   # (a cast of 0 to ConsoleKey throws on 5.1)
    }
  }
  # Read-TermInput over a fixed list of keys; what it queued
  function Read-From([object[]]$keys) {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    $q = [System.Collections.Generic.Queue[object]]::new(); foreach ($k in $keys) { $q.Enqueue($k) }
    Read-TermInput { $q.Count -gt 0 } { $q.Dequeue() } -enc ([Text.Encoding]::UTF8)   # as on Linux, whatever this host's console uses
    $out = @(); while ($script:InQ.Count) { $out += $script:InQ.Dequeue() }; , $out
  }
}

Describe 'ConvertFrom-SgrMouse' {
  BeforeEach { $script:LastPress = $null }
  It 'reads a move with no button as a pointer move at 0-based cells' {
    $e = ConvertFrom-SgrMouse '[<35;10;5M' $T0
    $e.X | Should -Be 9; $e.Y | Should -Be 4; $e.Flags | Should -Be 1; $e.Buttons | Should -Be 0
  }
  It 'reads a left press and its release' {
    $p = ConvertFrom-SgrMouse '[<0;12;6M' $T0
    $p.Buttons | Should -Be 1; $p.Flags | Should -Be 0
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
  It 'reads the right and middle buttons as buttons Resolve-Mouse ignores' {
    (ConvertFrom-SgrMouse '[<2;5;5M' $T0).Buttons | Should -Be 2
    (ConvertFrom-SgrMouse '[<1;5;5M' $T0).Buttons | Should -Be 4
    Resolve-Mouse (ConvertFrom-SgrMouse '[<2;5;5M' $T0) '' $false 0 | Should -BeNullOrEmpty
  }
  It 'reads a drag (a move with the left button held) as no pointer move' {
    $e = ConvertFrom-SgrMouse '[<32;5;5M' $T0
    $e.Flags | Should -Be 1; $e.Buttons | Should -Be 1
  }
  It 'adds the window''s top line to Y, as the Windows console reports Y' {
    (ConvertFrom-SgrMouse '[<35;1;1M' $T0 7).Y | Should -Be 7
  }
  It 'ignores <What>' -ForEach @(
    @{ What = 'a sideways wheel'; Report = '[<66;5;5M' }, @{ What = 'an extra button'; Report = '[<128;5;5M' }
    @{ What = 'a cell 0 (not SGR)'; Report = '[<0;0;5M' }, @{ What = 'anything else'; Report = '[A' }
  ) {
    ConvertFrom-SgrMouse $Report $T0 | Should -BeNullOrEmpty
  }
}

Describe 'Read-TermInput' {
  It 'puts a report''s keys back together into one mouse event' {
    $out = Read-From @(Keys "$([char]27)[<35;10;5M")
    $out.Count | Should -Be 1
    $out[0] | Should -Not -BeOfType [ConsoleKeyInfo]
    $out[0].X | Should -Be 9
  }
  It 'keeps the keys around reports, in order' {
    $out = Read-From @(Keys "j$([char]27)[<0;2;2M$([char]27)[<0;2;2mq")
    $out.Count | Should -Be 4
    $out[0].KeyChar | Should -Be 'j'
    $out[1].Buttons | Should -Be 1
    $out[2].Buttons | Should -Be 0
    $out[3].KeyChar | Should -Be 'q'
  }
  It 'passes a lone Escape through as Escape' {
    $out = Read-From @(Keys "$([char]27)")
    $out.Count | Should -Be 1
    $out[0].Key | Should -Be ([ConsoleKey]::Escape)
  }
  It 'passes Escape and other keys through as the keys they were' {
    $out = Read-From @(Keys "$([char]27)[x")
    @($out | ForEach-Object { [int]$_.KeyChar }) | Should -Be @(27, [int][char]'[', [int][char]'x')
  }
  It 'reads a legacy report (ESC [ M and three characters) as a mouse event, not keys' {
    $out = Read-From @(Keys "$([char]27)[M !!")
    $out.Count | Should -Be 1
    $out[0].X | Should -Be 0; $out[0].Y | Should -Be 0; $out[0].Buttons | Should -Be 1
  }
  It 'reads a legacy report that .NET gave as F1 and three characters, so a pointer at column 81 types no q' {
    $f1 = [ConsoleKeyInfo]::new([char]0, [ConsoleKey]::F1, $false, $false, $false)
    $out = Read-From @(@($f1) + @(Keys 'Cq!'))
    $out.Count | Should -Be 1
    $out[0].Flags | Should -Be 1; $out[0].X | Should -Be 80; $out[0].Y | Should -Be 0
  }
  It 'passes F1 through when no report follows it' {
    $f1 = [ConsoleKeyInfo]::new([char]0, [ConsoleKey]::F1, $false, $false, $false)
    $out = Read-From @($f1)
    $out.Count | Should -Be 1
    $out[0].Key | Should -Be ([ConsoleKey]::F1)
  }
  It 'reads a legacy release (button code 3) as a release' {
    ConvertTo-SgrText ('#!!'.ToCharArray()) | Should -Be '[<0;1;1m'
    ConvertTo-SgrText ('`!!'.ToCharArray()) | Should -Be '[<64;1;1M'
  }
  It 'keeps keys that only look like the start of a report (Escape [ < M) as keys' {
    $out = Read-From @(Keys "$([char]27)[<M")
    @($out | ForEach-Object { [int]$_.KeyChar }) | Should -Be @(27, [int][char]'[', [int][char]'<', [int][char]'M')
  }
  It 'keeps an Escape typed just before a report, and the report' {
    $out = Read-From @(Keys "$([char]27)$([char]27)[<35;10;5M")
    $out.Count | Should -Be 2
    $out[0].Key | Should -Be ([ConsoleKey]::Escape)
    $out[1].X | Should -Be 9
  }
  It 'keeps text like [<65;5;5M typed or pasted with no Escape before it as keys' {
    $out = Read-From @(Keys '[<65;5;5M')
    $out.Count | Should -Be 9
    @($out | Where-Object { $_ -isnot [ConsoleKeyInfo] }).Count | Should -Be 0
  }
  It 'waits for no report after an F1 typed on its own, so the keys typed after it stay keys' {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    $q = [System.Collections.Generic.Queue[object]]::new()
    $q.Enqueue(@{ At = 0; K = [ConsoleKeyInfo]::new([char]0, [ConsoleKey]::F1, $false, $false, $false) })
    foreach ($k in @(Keys 'qrr')) { $q.Enqueue(@{ At = 20; K = $k }) }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Read-TermInput { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
    while ($clock.ElapsedMilliseconds -lt 30) { Start-Sleep -Milliseconds 5 }
    Read-TermInput { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
    @($script:InQ.ToArray() | ForEach-Object { if ($_ -is [ConsoleKeyInfo]) { if ($_.Key -eq [ConsoleKey]::F1) { 'F1' } else { [string]$_.KeyChar } } else { 'mouse' } }) | Should -Be @('F1', 'q', 'r', 'r')
  }
  It 'does not wait past a report''s deadline for its rest' {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    $q = [System.Collections.Generic.Queue[object]]::new()
    $q.Enqueue(@{ At = 0; K = (Keys "$([char]27)")[0] })
    foreach ($k in @(Keys '[<35;10;5M')) { $q.Enqueue(@{ At = 300; K = $k }) }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Read-TermInput { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
    $script:InQ.Count | Should -Be 1
    $script:InQ.Peek().Key | Should -Be ([ConsoleKey]::Escape)
  }
  It 'waits for nothing after an F1 read with one key, so keys typed after it stay keys' {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    # no clock: rr arrive at the reader's third look at an empty input, which only a reader that waits after F1 makes
    $q = [System.Collections.Generic.Queue[object]]::new(); $looks = @{ Empty = 0 }
    $q.Enqueue([ConsoleKeyInfo]::new([char]0, [ConsoleKey]::F1, $false, $false, $false)); $q.Enqueue((Keys 'q')[0])
    $avail = { if ($q.Count -eq 0) { $looks.Empty++; if ($looks.Empty -eq 3) { foreach ($k in @(Keys 'rr')) { $q.Enqueue($k) } } }; $q.Count -gt 0 }
    Read-TermInput $avail { $q.Dequeue() }
    Read-TermInput { $q.Count -gt 0 } { $q.Dequeue() }
    foreach ($k in @(Keys 'rr')) { if ($looks.Empty -lt 3) { $q.Enqueue($k) } }   # the reader never looked again: rr come now
    Read-TermInput { $q.Count -gt 0 } { $q.Dequeue() }
    @($script:InQ.ToArray() | ForEach-Object { if ($_ -is [ConsoleKeyInfo]) { if ($_.Key -eq [ConsoleKey]::F1) { 'F1' } else { [string]$_.KeyChar } } else { 'mouse' } }) | Should -Be @('F1', 'q', 'r', 'r')
  }
  It 'counts a legacy report''s bytes in the console''s encoding: under Latin-1 one character is one byte' {
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $keys = [System.Collections.Generic.List[object]]::new()
    $keys.Add([ConsoleKeyInfo]::new([char]0, [ConsoleKey]::F1, $false, $false, $false))
    foreach ($k in @(Keys "C$([char]0x80)q")) { $keys.Add($k) }
    $r = Find-MouseReport $keys 0 $latin1
    $r.Len | Should -Be 4       # the report's q (its line, 81) is the report's, not a key
    $r.Sgr | Should -BeNullOrEmpty   # column 96: past what the legacy form is read for, dropped whole
  }
  It 'keeps one 50 ms deadline for a report however many reads its rest comes in' {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    $q = [System.Collections.Generic.Queue[object]]::new(); $at = 0
    foreach ($k in @(Keys "$([char]27)[<35;10;5M")) { $q.Enqueue(@{ At = $at; K = $k }); $at += 30 }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Read-TermInput { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
    $clock.ElapsedMilliseconds | Should -BeLessThan 150
    $script:InQ.Peek().Key | Should -Be ([ConsoleKey]::Escape)
  }
  It 'drops a legacy report whose two bytes .NET joined into one character whole, and keeps the key after it' {
    $f1 = [ConsoleKeyInfo]::new([char]0, [ConsoleKey]::F1, $false, $false, $false)
    $out = Read-From @(@($f1) + @(Keys "C$([char]0x00A1)q"))
    $out.Count | Should -Be 1
    $out[0].KeyChar | Should -Be 'q'
  }
  It 'keeps a [ typed on its own as a key' {
    $out = Read-From @(Keys '[')
    $out.Count | Should -Be 1
    $out[0].KeyChar | Should -Be '['
  }
  It 'waits for a report cut after its Escape, and reads it whole when the rest comes' {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
    $q = [System.Collections.Generic.Queue[object]]::new()
    foreach ($k in @(Keys "$([char]27)")) { $q.Enqueue(@{ At = 0; K = $k }) }
    foreach ($k in @(Keys '[<35;10;5M')) { $q.Enqueue(@{ At = 20; K = $k }) }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Read-TermInput { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
    $script:InQ.Count | Should -Be 1
    $script:InQ.Peek().X | Should -Be 9
  }
  It 'drops a legacy report it cannot read (past column 95) whole, so its line byte types no q' {
    $out = Read-From @(Keys "$([char]27)[M $([char]0xFFFD)q")
    $out.Count | Should -Be 0
  }
  It 'gives up on a report cut short after 50 ms, and passes its keys through' {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $out = Read-From @(Keys "$([char]27)[<35;1")
    $clock.ElapsedMilliseconds | Should -BeLessThan 1000
    $out.Count | Should -Be 7
    $out[0].Key | Should -Be ([ConsoleKey]::Escape)
  }
}

Describe 'Enable-Mouse and Disable-Mouse in a terminal' {
  It 'writes nothing and stays off with -NoMouse' {
    $script:TermMouse = $false
    $NoMouse = $true
    Enable-Mouse
    $script:TermMouse | Should -BeFalse
  }
  It 'turns the modes off on exit only when it turned them on' {
    $script:TermMouse = $false; $script:ConModeOld = $null
    { Disable-Mouse } | Should -Not -Throw
    $script:TermMouse | Should -BeFalse
  }
}

Describe 'Read-PageKey in a terminal' {
  It 'does not drop a key that comes just after the page opens, after a lone Escape' {
    $script:TermMouse = $true
    try {
      $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
      $q = [System.Collections.Generic.Queue[object]]::new()
      $q.Enqueue(@{ At = 0; K = (Keys "$([char]27)")[0] }); $q.Enqueue(@{ At = 20; K = (Keys 'q')[0] })
      $clock = [Diagnostics.Stopwatch]::StartNew()
      $k = Read-PageKey { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
      $k.KeyChar | Should -Be 'q'
    } finally { $script:TermMouse = $false }
  }
  It 'reads a report whose Escape the drain took and whose rest came after as the report, not as page keys' {
    $script:TermMouse = $true
    try {
      $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null; $script:TermCarry = $null
      $q = [System.Collections.Generic.Queue[object]]::new()
      $q.Enqueue(@{ At = 0; K = (Keys "$([char]27)")[0] })
      foreach ($k in @(Keys '[<35;10;5M')) { $q.Enqueue(@{ At = 20; K = $k }) }
      $q.Enqueue(@{ At = 60; K = (Keys 'q')[0] })
      $clock = [Diagnostics.Stopwatch]::StartNew()
      $k = Read-PageKey { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
      $k.KeyChar | Should -Be 'q'
    } finally { $script:TermMouse = $false; $script:TermCarry = $null }
  }
  It 'drops a lone Escape the drain took, as the drain drops what came before the page' {
    $script:TermMouse = $true
    try {
      $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null; $script:TermCarry = $null
      $q = [System.Collections.Generic.Queue[object]]::new()
      $q.Enqueue(@{ At = 0; K = (Keys "$([char]27)")[0] }); $q.Enqueue(@{ At = 120; K = (Keys 'q')[0] })
      $clock = [Diagnostics.Stopwatch]::StartNew()
      $k = Read-PageKey { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge $q.Peek().At } { $q.Dequeue().K }
      $k.KeyChar | Should -Be 'q'
    } finally { $script:TermMouse = $false; $script:TermCarry = $null }
  }
  It 'takes one key, skips the mouse move before it, and leaves the key after it for the table' {
    $script:TermMouse = $true
    try {
      $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:LastPress = $null
      # nothing waits when the page is drawn; 30 ms later a move, q and q arrive together
      $q = [System.Collections.Generic.Queue[object]]::new()
      foreach ($k in @(Keys "$([char]27)[<35;10;5Mqq")) { $q.Enqueue($k) }
      $clock = [Diagnostics.Stopwatch]::StartNew()
      $k = Read-PageKey { $q.Count -gt 0 -and $clock.ElapsedMilliseconds -ge 30 } { $q.Dequeue() }
      $k.KeyChar | Should -Be 'q'
      $script:InQ.Count | Should -Be 1
      $script:InQ.Peek().KeyChar | Should -Be 'q'
    } finally { $script:TermMouse = $false }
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
