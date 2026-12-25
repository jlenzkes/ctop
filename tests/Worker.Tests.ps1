# The display process and its worker: keys against a view (Apply-Key), and the worker's protocol, run as
# a real process with a fake claude. No terminal needed, so it runs on every CI job, Windows included.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'Apply-Key' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx'); $script:Layouts = @('wrap', 'truncate')
    function Key([string]$name, [char]$ch = [char]0) { [ConsoleKeyInfo]::new($ch, [ConsoleKey]$name, $false, $false, $false) }
    function Char([char]$ch) { [ConsoleKeyInfo]::new($ch, [ConsoleKey]::A, $false, $false, $false) }
    function View { [pscustomobject]@{ Rev = 0; SelectedId = 'b'; PeekId = $null; PeekPlace = $null; PeekSteps = @(); WheelAt = $null; Tick = 250; KeepMin = 15; ShowSubagents = $true; ShowJobs = $true; Compact = $false
                                        SortMode = 0; LayoutMode = 0; ShowGone = $true; Actions = @(); PendingCopy = $null } }
    $packet = @{ Ids = @('a', 'b', 'c', 'd', 'e'); PageRows = 2 }
    function Drawn([int]$max) { Get-PeekFrame $v $packet.Ids $max }
  }
  It 'moves the selection with <Key> to <Want>' -ForEach @(
    @{ Key = 'UpArrow'; Want = 'a' }, @{ Key = 'DownArrow'; Want = 'c' }, @{ Key = 'Home'; Want = 'a' }
    @{ Key = 'End'; Want = 'e' }, @{ Key = 'PageDown'; Want = 'd' }, @{ Key = 'PageUp'; Want = 'a' }
  ) {
    $v = View
    Apply-Key $v (Key $Key) $packet | Should -BeNullOrEmpty
    $v.SelectedId | Should -Be $Want
    $v.Rev | Should -Be 1 -Because 'a change the worker has to draw'
  }
  It 'opens peek on Enter, follows the selection in it, and closes it on q without quitting' {
    $v = View
    Apply-Key $v (Key 'Enter' "`r") $packet | Should -BeNullOrEmpty
    $v.PeekId | Should -Be 'b'
    Apply-Key $v (Key 'DownArrow') $packet | Out-Null
    $v.PeekId | Should -Be 'c'
    Apply-Key $v (Char 'q') $packet | Should -BeNullOrEmpty
    $v.PeekId | Should -BeNullOrEmpty
    Apply-Key $v (Char 'q') $packet | Should -Be 'quit'
  }
  It 'scrolls an open peek with PgDn and PgUp instead of moving to another session' {
    Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 24 }   # 22 lines a page: the footer and the title stay
    $v = View; $v.PeekId = 'b'
    Apply-Key $v (Key 'PageDown') (Drawn 100) | Should -BeNullOrEmpty
    $v.PeekId, $v.SelectedId, $v.Rev, (Drawn 100).PeekPlace.Top | Should -Be @('b', 'b', 1, 22)
    Apply-Key $v (Key 'PageDown') (Drawn 100) | Out-Null
    (Drawn 100).PeekPlace.Top | Should -Be 44
    foreach ($n in 1..3) { Apply-Key $v (Key 'PageUp') (Drawn 100) | Out-Null }
    (Drawn 100).PeekPlace.Top | Should -Be 0
  }
  It 'starts another session''s peek, and a peek opened again, at the top' {
    Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 24 }
    $v = View; $v.PeekId = 'b'
    Apply-Key $v (Key 'PageDown') (Drawn 100) | Out-Null
    Apply-Key $v (Key 'DownArrow') (Drawn 100) | Out-Null
    $v.PeekId, (Drawn 100).PeekPlace.Top | Should -Be @('c', 0)
    Apply-Key $v (Key 'UpArrow') (Drawn 100) | Out-Null
    $v.PeekId, (Drawn 100).PeekPlace.Top | Should -Be @('b', 0) -Because 'the one it came back to starts at the top too'
    Apply-Key $v (Key 'DownArrow') (Drawn 100) | Out-Null
    Apply-Key $v (Key 'PageDown') (Drawn 100) | Out-Null
    (Drawn 100).PeekPlace.Top | Should -Be 22
    Apply-Key $v (Key 'Escape') (Drawn 100) | Out-Null
    Apply-Key $v (Key 'Enter' "`r") (Drawn 100) | Out-Null
    $v.PeekId, (Drawn 100).PeekPlace.Top | Should -Be @('c', 0)
  }
  It 'does nothing at PgDn or PgUp in a peek that fits its window, or is at its end' {
    Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 24 }
    $v = View; $v.PeekId = 'b'
    foreach ($k in 'PageDown', 'PageUp') { Apply-Key $v (Key $k) (Drawn 0) | Out-Null }
    $v.Rev, (Drawn 0).PeekPlace.Top | Should -Be @(0, 0)
    foreach ($n in 1..3) { Apply-Key $v (Key 'PageDown') (Drawn 30) | Out-Null }
    $v.Rev, (Drawn 30).PeekPlace.Top | Should -Be @(2, 30)
  }
  It 'pages from what a peek shows that got shorter, not from where it was scrolled to' {
    Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 24 }
    $v = View; $v.PeekId = 'b'; $v.PeekPlace = @{ Top = 60; W = 80; H = 24 }
    Apply-Key $v (Key 'PageUp') (Drawn 30) | Out-Null
    (Drawn 30).PeekPlace.Top | Should -Be 8
  }
  It 'changes the view for <Ch>' -ForEach @(
    @{ Ch = '+'; Prop = 'KeepMin'; Want = 30 }, @{ Ch = '-'; Prop = 'KeepMin'; Want = 0 }, @{ Ch = 's'; Prop = 'ShowSubagents'; Want = $false }, @{ Ch = 'j'; Prop = 'ShowJobs'; Want = $false }
    @{ Ch = 'c'; Prop = 'Compact'; Want = $true }, @{ Ch = 'g'; Prop = 'ShowGone'; Want = $false }, @{ Ch = 'o'; Prop = 'SortMode'; Want = 1 }
    @{ Ch = 'v'; Prop = 'LayoutMode'; Want = 1 }, @{ Ch = ']'; Prop = 'Tick'; Want = 200 }, @{ Ch = '['; Prop = 'Tick'; Want = 300 }
  ) {
    $v = View
    Apply-Key $v (Char $Ch) $packet | Should -BeNullOrEmpty
    $v.$Prop | Should -Be $Want
    $v.Rev | Should -Be 1
  }
  It 'hands <Ch> to the loop as <Want>' -ForEach @(
    @{ Ch = 'h'; Want = 'help' }, @{ Ch = 'x'; Want = 'closed' }, @{ Ch = 'r'; Want = 'poll' }
    @{ Ch = 'p'; Want = 'copy-p' }, @{ Ch = 't'; Want = 'copy-t' }, @{ Ch = 'y'; Want = 'copy-y' }, @{ Ch = 'n'; Want = 'copy-n' }, @{ Ch = 'd'; Want = 'copy-d' }
  ) {
    Apply-Key (View) (Char $Ch) $packet | Should -Be $Want
  }
  It 'asks the worker for a roster poll on r' {
    $v = View
    Apply-Key $v (Char 'r') $packet | Out-Null
    @($v.Actions) | Should -Contain 'poll'
  }
  It 'leaves the view alone for a key it does not know' {
    $v = View
    Apply-Key $v (Char 'z') $packet | Should -BeNullOrEmpty
    $v.Rev | Should -Be 0
  }
}

Describe 'copy keys (t / y / n / d) keep the session selected when the key was pressed' {
  BeforeAll {
    function Copy-For([string]$id) { @{ Id = $id; Transcript = "/$id.jsonl"; Resume = "claude --resume $id"; Contact = "contact $id"; IdText = $id; IdWhat = 'session ID' } }
    function View([string]$sel) { [pscustomobject]@{ Rev = 0; SelectedId = $sel; PendingCopies = @(); CopyFor = $null } }
  }
  BeforeEach { $script:copied = @(); Mock Copy-Text { $script:copied += "$what=$text" } }
  It 'copies at once when the frame on screen is for the selected session' {
    $v = View 'a'
    Invoke-CopyKey 'y' @{ Ids = @('a', 'b'); Copy = (Copy-For 'a') } $v
    $script:copied | Should -Be @('resume command=claude --resume a')
  }
  It 'copies B when y was pressed on B, even after the selection moved on to C' {
    $v = View 'b'
    $shown = @{ Ids = @('a', 'b', 'c'); Copy = (Copy-For 'a') }       # still the frame drawn for A
    Invoke-CopyKey 'y' $shown $v
    $script:copied.Count | Should -Be 0
    $v.CopyFor | Should -Be 'b' -Because 'the next frame must carry what to copy for B'
    $v.SelectedId = 'c'                                                 # moves on before B's frame arrives
    Complete-PendingCopies @{ Ids = @('a', 'b', 'c'); Copy = (Copy-For 'c') } $v   # a frame made before it knew
    $script:copied.Count | Should -Be 0 -Because 'C''s data is not what was asked for'
    Complete-PendingCopies @{ Ids = @('a', 'b', 'c'); Copy = (Copy-For 'b') } $v
    $script:copied | Should -Be @('resume command=claude --resume b')
    @($v.PendingCopies).Count | Should -Be 0
    $v.CopyFor | Should -BeNullOrEmpty
  }
  It 'keeps the order of several copies, each with its own session' {
    $v = View 'b'
    $shown = @{ Ids = @('a', 'b', 'c'); Copy = (Copy-For 'a') }
    Invoke-CopyKey 'y' $shown $v
    $v.SelectedId = 'c'; Invoke-CopyKey 't' $shown $v
    Complete-PendingCopies @{ Ids = @('a', 'b', 'c'); Copy = (Copy-For 'b') } $v
    $v.CopyFor | Should -Be 'c'
    Complete-PendingCopies @{ Ids = @('a', 'b', 'c'); Copy = (Copy-For 'c') } $v
    $script:copied | Should -Be @('resume command=claude --resume b', 'transcript path=/c.jsonl')
  }
  It 'copies nothing, and waits for nothing, where no row is selected yet' {
    $v = View $null; $script:Flash = ''; Invoke-CopyKey 'y' @{ Ids = @() } $v; @($v.PendingCopies).Count | Should -Be 0; $v.CopyFor | Should -BeNullOrEmpty; $script:Flash | Should -Be ''
  }
  It 'drops a copy whose session is no longer listed, and says so, rather than copy another' {
    $v = View 'b'
    Invoke-CopyKey 'n' @{ Ids = @('a', 'b'); Copy = (Copy-For 'a') } $v
    Complete-PendingCopies @{ Ids = @('a'); Copy = (Copy-For 'a') } $v
    $script:copied.Count | Should -Be 0
    @($v.PendingCopies).Count | Should -Be 0
    $script:Flash | Should -Match 'not copied'
  }
}

Describe 'ConvertTo-AsciiJson (what the two processes send each other)' {
  It 'sends <Name> as ASCII, and it reads back the same' -ForEach @(
    @{ Name = 'accents and CJK'; Text = "caf$([char]0xE9) $([char]0x6279)$([char]0x51C6)"; Json = 'caf\u00e9 \u6279\u51c6' }
    @{ Name = 'an emoji'; Text = [char]::ConvertFromUtf32(0x1F600); Json = '\ud83d\ude00' }
    @{ Name = 'a color sequence, quotes and a path'; Text = "$([char]27)[31m`"C:\a`""; Json = '\u001b[31m\"C:\\a\"' }
    @{ Name = 'line separators'; Text = "a$([char]0x2028)b`n"; Json = 'a\u2028b\n' }
    @{ Name = 'DEL and a C1 control'; Text = "$([char]0x7F)$([char]0x9B)"; Json = $null }
  ) {
    $j = ConvertTo-AsciiJson @{ T = $Text }
    $j | Should -Not -Match '[^\x00-\x7F]'
    if ($Json) { $j | Should -BeExactly "{`"T`":`"$Json`"}" }
    (ConvertFrom-Json -InputObject $j).T | Should -BeExactly $Text
  }
}

Describe 'Invoke-InProcessLoop (one process)' {
  It 'starts a frame every tick, counting the frame''s own time in it (tick 250 ms, frames of 150 ms)' {
    $script:starts = [Collections.Generic.List[double]]::new(); $script:clock = [Diagnostics.Stopwatch]::StartNew()
    Mock Invoke-Frame { $script:starts.Add($script:clock.Elapsed.TotalMilliseconds); Start-Sleep -Milliseconds 150; @{ Ids = @(); SelectedId = $null; PeekId = $null } }
    Mock Show-Packet { }
    Mock Complete-PendingCopies { }
    Mock Read-Keys { if ($script:starts.Count -ge 8) { 'quit' } else { $null } }
    Mock Get-WindowWidth { 120 }; Mock Get-WindowHeight { 40 }
    $script:Poll = $null
    Invoke-InProcessLoop ([pscustomobject]@{ Tick = 250; Actions = @(); SelectedId = $null; PeekId = $null; PeekPlace = $null; PeekSteps = @(); PendingCopies = @(); CopyFor = $null })
    $gaps = @(for ($i = 1; $i -lt $script:starts.Count; $i++) { $script:starts[$i] - $script:starts[$i - 1] })
    Write-Host ("    frame starts every: {0} ms" -f (($gaps | ForEach-Object { [int]$_ }) -join ' '))
    # The median of 7 gaps: one slow scheduling slot on a shared CI runner (a 354 ms gap has been seen on
    # Windows PowerShell 5.1) is not the bug. The bug (a tick counted from frame end) makes every gap ~400 ms or more.
    $median = @($gaps | Sort-Object)[[math]::Floor($gaps.Count / 2)]
    $median | Should -BeLessThan 330 -Because 'a tick from frame start to frame start, not tick + frame'
  }
  It 'leaves a frame alone as long as it says, where that is more than the tick' {
    $script:starts = [Collections.Generic.List[double]]::new(); $script:clock = [Diagnostics.Stopwatch]::StartNew(); $script:Poll = $null
    Mock Invoke-Frame { $script:starts.Add($script:clock.Elapsed.TotalMilliseconds); @{ Ids = @(); SelectedId = $null; PeekId = $null; Rest = 900; Rev = 0 } }
    Mock Show-Packet { }; Mock Complete-PendingCopies { }; Mock Get-WindowWidth { 120 }; Mock Get-WindowHeight { 40 }
    Mock Read-Keys { if ($script:starts.Count -ge 3) { 'quit' } elseif ($script:starts.Count -eq 2) { 'draw' } }   # a key after the second frame
    $view = New-View; $view.Tick = 250; Invoke-InProcessLoop $view
    $script:starts[1] | Should -BeGreaterOrEqual 890 -Because 'the clock runs since before the first frame, whose mock can take 60 ms to start'
    $script:starts[2] - $script:starts[1] | Should -BeLessThan 600 -Because 'a key does not wait'
  }
  It 'builds the next frame at once where the last one says that more is to come' {
    $script:starts = [Collections.Generic.List[double]]::new(); $script:clock = [Diagnostics.Stopwatch]::StartNew(); $script:Poll = $null
    Mock Invoke-Frame { $script:starts.Add($script:clock.Elapsed.TotalMilliseconds); @{ Ids = @(); SelectedId = $null; PeekId = $null; Rest = 0; More = $true; Rev = 0 } }
    Mock Show-Packet { }; Mock Complete-PendingCopies { }; Mock Get-WindowWidth { 120 }; Mock Get-WindowHeight { 40 }
    Mock Read-Keys { if ($script:starts.Count -ge 2) { 'quit' } }
    $view = New-View; $view.Tick = 4000; Invoke-InProcessLoop $view
    $script:starts[1] - $script:starts[0] | Should -BeLessThan 2000
  }
  # frames came back to back before ctop rested between them
  It 'does not leave <Name> for the end of a rest' -ForEach @(
    @{ Name = 'the row that f moved to'; Frames = 2; Does = { $view.Rev++ } }
    @{ Name = 'a window of another width'; Frames = 2; Does = { $script:W = 100 } }
    @{ Name = 'a window of another height'; Frames = 2; Does = { $script:H = 30 } }
    @{ Name = 'a message that has run out'; Frames = 1; Does = { $script:ShownFooter = '  ► copied' } }
  ) {
    $script:starts = 0; $script:draws = 0; $script:W = 120; $script:H = 40; $script:clock = [Diagnostics.Stopwatch]::StartNew(); $script:Poll = $null; $script:FlashUntil = [datetime]::MinValue; $script:ShownFooter = ''
    Mock Invoke-Frame { $script:starts++; @{ Ids = @(); SelectedId = $null; PeekId = $null; Rest = 4000; Rev = $view.Rev } }
    Mock Complete-Front { if ($script:starts -eq 1) { . $Does } }; Mock Show-Packet { $script:draws++; $script:ShownFooter = 'f' }; Mock Clear-Screen { }
    Mock Complete-PendingCopies { }; Mock Complete-Follow { }; Mock Get-WindowWidth { $script:W }; Mock Get-WindowHeight { $script:H }
    # (the message is on the line once the frame is drawn)
    Mock Read-Keys { if ($Frames -eq 1 -and $script:draws -eq 1 -and -not $script:shown) { $script:shown = $true; . $Does }; if ($script:clock.Elapsed.TotalMilliseconds -gt 1200) { 'quit' } }
    $script:shown = $false; Invoke-InProcessLoop (New-View)
    $script:starts, $script:draws | Should -Be @($Frames, 2)
  }
  Context 'the pointer over the window' {
    BeforeEach {
      $script:starts = [Collections.Generic.List[double]]::new(); $script:over = [Collections.Generic.List[int]]::new(); $script:clock = [Diagnostics.Stopwatch]::StartNew()
      Mock Invoke-Frame { $script:starts.Add($script:clock.Elapsed.TotalMilliseconds); $script:over.Add($(if ($view.Hover) { $view.Hover.X } else { 0 })); @{ Ids = @('a', 'b'); SelectedId = 'a'; PeekId = $null; Rev = $view.Rev } }
      Mock Show-Packet { }; Mock Complete-PendingCopies { }; Mock Get-WindowWidth { 120 }; Mock Get-WindowHeight { 40 }
      $script:Poll = $null; $script:Mouse = $false; $script:ThemeNow = ''; $script:ShownClicks = @(); $script:BodyY0 = 5; $script:BodyMap = @(0, 1)
      $q = [ConsoleKeyInfo]::new('q', [ConsoleKey]::Q, $false, $false, $false)
      $view = New-View
    }
    It 'starts no frame before the tick for a move, and the one drawn then has where it is' {
      # it moves at every look for keys, until the third frame
      $script:x = 0
      Mock Next-Input {
        if ($script:starts.Count -ge 3) { return $q }
        $script:x++; if ($script:x % 2) { [pscustomobject]@{ Kind = 2; X = $script:x; Y = 9; Buttons = [uint32]0; Flags = [uint32]1 } }
      }
      $view.Tick = 600; Invoke-InProcessLoop $view
      for ($i = 1; $i -lt 3; $i++) { $script:starts[$i] - $script:starts[$i - 1] | Should -BeGreaterThan 250 -Because 'the tick is 600 ms' }
      $script:over[1] | Should -BeGreaterThan 0
      $script:over[2] | Should -BeGreaterThan $script:over[1]
    }
    It 'starts one at once for <Name>' -ForEach @(
      @{ Name = 'a key'; Makes = { [ConsoleKeyInfo]::new([char]0, [ConsoleKey]::DownArrow, $false, $false, $false) } }
      @{ Name = 'a click on a row'; Makes = { [pscustomobject]@{ Kind = 2; X = 3; Y = 6 + $top; Buttons = [uint32]1; Flags = [uint32]0 } } }
      @{ Name = 'the wheel'; Makes = { [pscustomobject]@{ Kind = 2; X = 3; Y = 6; Buttons = [uint32]([long]0xFF88 -shl 16); Flags = [uint32]4 } } }
    ) {
      $top = try { [Console]::WindowTop } catch { 0 }
      $script:InQ = [System.Collections.Generic.Queue[object]]::new(); $script:InQ.Enqueue((& $Makes))
      Mock Next-Input { if ($script:starts.Count -ge 2) { $q } elseif ($script:InQ.Count) { $script:InQ.Dequeue() } }
      $view.Tick = 5000; Invoke-InProcessLoop $view
      $script:starts[1] - $script:starts[0] | Should -BeLessThan 2500 -Because 'the tick is 5 s'
    }
  }
}

Describe 'Invoke-Fallback (no worker)' {
  It 'says all of why, whatever the worker said last' {
    Mock Stop-Worker { }; Mock Initialize-Feed { }; Mock Invoke-InProcessLoop { }; Mock Write-Frame { }
    Invoke-Fallback (New-View) "worker did not start: bad$([char]27)[3"
    Show-Packet ([pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Ids = @(); BodyMap = @(); BodyY0 = 0 })
    $script:FlashUntil = [datetime]::MinValue
    $script:ShownFooter | Should -BeExactly '  ► worker did not start: bad[3; running in one process'
  }
}

Describe 'Read-WorkerFrame: what the display accepts from the worker' {
  It 'takes a frame' {
    $p = Read-WorkerFrame '{"Lines":["a",{"Text":"b","Inverse":true}],"Footer":"f","Ids":["x"],"Rev":3,"BodyMap":[],"BodyY0":1}'
    $p | Should -Not -BeNullOrEmpty
    [int]$p.Rev | Should -Be 3
  }
  It 'refuses <Name>' -ForEach @(
    @{ Name = 'text that is not JSON';  Line = 'Exception: something broke' }
    @{ Name = 'a JSON number';          Line = '42' }
    @{ Name = 'a JSON list';            Line = '[1,2]' }
    @{ Name = 'a frame without Lines';  Line = '{"Rev":1}' }
    @{ Name = 'Lines that are text';    Line = '{"Lines":"a","Rev":1}' }
    @{ Name = 'a line that is a number'; Line = '{"Lines":[1],"Rev":1}' }
    @{ Name = 'no Rev';                 Line = '{"Lines":["a"]}' }
    @{ Name = 'a Rev that is text';     Line = '{"Lines":["a"],"Rev":"1"}' }
    @{ Name = 'Clicks that are no list'; Line = '{"Lines":["a"],"Rev":1,"Clicks":"q"}' }
    @{ Name = 'a Footer that is a list'; Line = '{"Lines":["a"],"Rev":1,"Footer":[1]}' }
    @{ Name = 'Ids that are text';      Line = '{"Lines":["a"],"Rev":1,"Ids":"x"}' }
  ) {
    Read-WorkerFrame $Line | Should -BeNullOrEmpty
  }
}

Describe 'Invoke-FrontendLoop against a worker that misbehaves' {
  BeforeAll {
    # a stand-in worker: answers the first request with the given line, then reads on and never answers again
    function Start-FakeWorker([string]$reply, [int]$afterMs = 0) {
      $f = Join-Path $TestDrive "fake-$([guid]::NewGuid()).ps1"; $r = Join-Path $TestDrive "reply-$([guid]::NewGuid()).txt"
      [IO.File]::WriteAllText($r, $reply)
      [IO.File]::WriteAllText($f, "`$null = [Console]::In.ReadLine(); Start-Sleep -Milliseconds $afterMs; [Console]::Out.WriteLine([IO.File]::ReadAllText('$r')); [Console]::Out.Flush(); while (`$null -ne [Console]::In.ReadLine()) { }")
      $psi = [Diagnostics.ProcessStartInfo]::new()
      $psi.FileName = (Get-Process -Id $PID).Path
      $psi.Arguments = '-NoProfile -NonInteractive ' + $(if ($IsWindows -or $env:OS -eq 'Windows_NT') { '-ExecutionPolicy Bypass ' }) + "-File `"$f`""
      $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
      $p = [Diagnostics.Process]::Start($psi)
      @{ Proc = $p; Err = $p.StandardError.ReadToEndAsync(); Reply = $null }
    }
  }
  BeforeEach {
    $script:notes = [Collections.Generic.List[string]]::new(); $script:why = $null; $script:clock = [Diagnostics.Stopwatch]::StartNew()
    Mock Show-Packet { $script:notes.Add([string]$note); $script:drawn.Add(($packet.Ids -join ',')) }; $script:drawn = [Collections.Generic.List[string]]::new(); Mock Get-FirstList { }
    Mock Get-WindowWidth { 120 }; Mock Get-WindowHeight { 40 }
    Mock Invoke-Fallback { $script:why = $why }
  }
  It 'quits when the worker write fails while waiting for a pending copy' {
    $stdin = [IO.StringWriter]::new(); $stdin.Dispose()
    $script:EarlyWorker = @{ Proc = @{ HasExited = $false; StandardInput = $stdin }; Reply = $null }
    Mock Read-Keys { $view.PendingCopies = @(@{ What = 't'; Id = 's1' }); 'quit' }
    Mock Stop-Worker {}
    { Invoke-FrontendLoop } | Should -Not -Throw
    Should -Invoke Stop-Worker -Times 1 -Exactly
    Should -Invoke Invoke-Fallback -Times 0 -Exactly
  }
  It 'gives up on the worker and runs in one process when it sends something that is not a frame' {
    $script:EarlyWorker = Start-FakeWorker 'Exception: something broke'
    Mock Read-Keys { if ($script:clock.Elapsed.TotalSeconds -gt 20) { 'quit' } }
    try { Invoke-FrontendLoop } finally { try { $script:EarlyWorker.Proc.Kill() } catch {} }
    $script:why | Should -Be 'worker sent an unreadable frame'
  }
  It 'says how old the screen is once a frame it asked for is 5 s late, and counts up' {
    $script:EarlyWorker = Start-FakeWorker '{"Lines":["frame one"],"Footer":"f","Ids":[],"Rev":0,"BodyMap":[],"BodyY0":1}'
    Mock Read-Keys { if (@($script:notes | Where-Object { $_ -match 'not updated for 6 s' }).Count -or $script:clock.Elapsed.TotalSeconds -gt 20) { 'quit' } }
    try { Invoke-FrontendLoop } finally { try { $script:EarlyWorker.Proc.Kill() } catch {} }
    $script:why | Should -BeNullOrEmpty
    $stale = @($script:notes | Where-Object { $_ -match 'not updated' })
    $stale[0] | Should -Match 'not updated for 5 s: the worker is busy'
    $stale | Should -Contain ($stale[0] -replace '5 s', '6 s')
    $script:clock.Elapsed.TotalSeconds | Should -BeLessThan 15
  }
  It 'asks for no frame sooner than the last one says, but for a key at once' {
    $script:asked = [Collections.Generic.List[double]]::new()
    $in = [pscustomobject]@{} | Add-Member -PassThru ScriptMethod WriteLine { $script:asked.Add($script:clock.Elapsed.TotalMilliseconds) } | Add-Member -PassThru ScriptMethod Flush { }
    # answers at once, with the view it was last asked for
    $out = [pscustomobject]@{} | Add-Member -PassThru ScriptMethod ReadLineAsync { [Threading.Tasks.Task]::FromResult([string]('{"Lines":["a frame"],"Footer":"f","Ids":[],"Rev":' + $script:rev + ',"BodyMap":[],"BodyY0":1,"Rest":900}')) }
    $script:EarlyWorker = @{ Proc = @{ HasExited = $false; StandardInput = $in; StandardOutput = $out }; Reply = $null }; $script:rev = 0; Mock Stop-Worker { }
    Mock Read-Keys { if ($script:asked.Count -ge 3 -or $script:clock.Elapsed.TotalSeconds -gt 20) { 'quit' } elseif ($script:asked.Count -eq 2 -and -not $view.Rev) { $view.Rev = $script:rev = 1 } }
    Invoke-FrontendLoop
    $script:asked[1] - $script:asked[0] | Should -BeGreaterOrEqual 890 -Because 'that is longer than the tick'
    $script:asked[2] - $script:asked[1] | Should -BeLessThan 600
  }
  # a copy leaves the view as it is, and Esc over the table closes the box over a cell only
  It 'takes a key that leaves the view as it is at once too: <Name>' -ForEach @(
    @{ Name = 'what it copied is said'; Key = [ConsoleKeyInfo]::new('p', [ConsoleKey]::P, $false, $false, $false); Says = '  ► no peer ID: only*' }
    @{ Name = 'a new frame is asked for'; Key = [ConsoleKeyInfo]::new([char]27, [ConsoleKey]::Escape, $false, $false, $false); Says = '' }
  ) {
    $script:asked = [Collections.Generic.List[double]]::new(); $script:keyAt = $script:saidAt = $null; $script:FlashUntil = [datetime]::MinValue; $script:Mouse = $false; $script:ThemeNow = ''
    $in = [pscustomobject]@{} | Add-Member -PassThru ScriptMethod WriteLine { $script:asked.Add($script:clock.Elapsed.TotalMilliseconds) } | Add-Member -PassThru ScriptMethod Flush { }
    $out = [pscustomobject]@{} | Add-Member -PassThru ScriptMethod ReadLineAsync {
      if ($script:asked.Count -gt 1) { return [Threading.Tasks.TaskCompletionSource[string]]::new().Task }   # the second frame takes long
      [Threading.Tasks.Task]::FromResult([string]'{"Lines":["a frame"],"Footer":"f","Ids":["a"],"SelectedId":"a","Copy":{"Id":"a","PeerId":""},"Rev":0,"BodyMap":[],"BodyY0":1,"Rest":4000}')
    }
    $script:EarlyWorker = @{ Proc = @{ HasExited = $false; StandardInput = $in; StandardOutput = $out }; Reply = $null }; Mock Stop-Worker { }
    Mock Show-Packet { if ($null -eq $script:saidAt -and (Test-Flash) -and "  ► $($script:Flash)" -like $Says) { $script:saidAt = $script:clock.Elapsed.TotalMilliseconds } }
    Mock Next-Input {
      if ($null -eq $script:keyAt) { if ($script:asked.Count -eq 1 -and $script:clock.Elapsed.TotalMilliseconds -gt $script:asked[0] + 200) { $script:keyAt = $script:clock.Elapsed.TotalMilliseconds; return $Key } }
      elseif ($script:clock.Elapsed.TotalMilliseconds -gt $script:keyAt + 1500) { [ConsoleKeyInfo]::new('q', [ConsoleKey]::Q, $false, $false, $false) }
    }
    try { Invoke-FrontendLoop } finally { $script:FlashUntil = [datetime]::MinValue }
    if ($Says) { $script:saidAt | Should -Not -BeNullOrEmpty }
    $script:asked.Count | Should -Be 2 -Because 'the last frame is to be left alone for 4 s'
  }
  # the list the display draws itself, while the worker reads
  Context 'the first list' {
    BeforeAll {
      $reply = '{"Lines":["frame one"],"Footer":"f","Ids":["w1"],"Rev":0,"BodyMap":[],"BodyY0":1,"SelectedId":"w1"}'
      function Run-Loop { try { Invoke-FrontendLoop } finally { try { $script:EarlyWorker.Proc.Kill() } catch {} } }
      function List { [pscustomobject]@{ Lines = @('list'); Footer = 'f'; Ids = @('l1', 'l2'); SelectedId = 'l1'; PeekId = $null; Rev = 0; BodyMap = @(); BodyY0 = 1; Starting = $true; Unread = $true } }
    }
    It 'is drawn, with its first row selected, while the worker has not answered, and the worker''s frame after it' {
      Mock Get-FirstList { List }; $script:EarlyWorker = Start-FakeWorker $reply 3000
      Mock Read-Keys { if ($packet.Ids -contains 'l1') { $script:sel = $view.SelectedId }; if ($packet.Ids -contains 'w1' -or $script:clock.Elapsed.TotalSeconds -gt 20) { 'quit' } }
      Run-Loop; $script:sel | Should -Be 'l1'; @($script:drawn | Where-Object { $_ }) | Select-Object -Unique | Should -Be @('l1,l2', 'w1')
      Should -Invoke Get-FirstList -Times 1 -Exactly
    }
    It 'is not drawn over a frame that came while it was made' {
      Mock Get-FirstList { $null = $w.Reply.Wait(15000); List }; $script:EarlyWorker = Start-FakeWorker $reply
      Mock Read-Keys { if ($script:drawn -contains 'w1' -or $script:clock.Elapsed.TotalSeconds -gt 20) { 'quit' } }
      Run-Loop; $script:drawn | Should -Contain 'w1'; $script:drawn | Should -Not -Contain 'l1,l2'
    }
    It 'draws nothing where there is no session to list' {
      $script:EarlyWorker = Start-FakeWorker $reply 1000; Mock Read-Keys { if ($script:drawn -contains 'w1' -or $script:clock.Elapsed.TotalSeconds -gt 20) { 'quit' } }
      Run-Loop; @($script:drawn | Select-Object -Unique) | Should -Be @('', 'w1')
    }
  }
}

Describe 'the worker process (ctop.ps1 -Worker)' {
  BeforeAll {
    $onWindows = $IsWindows -or $env:OS -eq 'Windows_NT'
    $root = Join-Path ([IO.Path]::GetTempPath()) "ctop-worker-$PID"
    $cfg = Join-Path $root 'cfg'; $bin = Join-Path $root 'bin'
    New-Item -ItemType Directory -Force -Path $bin, (Join-Path $cfg 'projects') | Out-Null
    $sid = '11111111-1111-4111-8111-111111111111'
    $start = [DateTimeOffset]::UtcNow.AddHours(-1).ToUnixTimeMilliseconds()
    # a name outside ASCII (é, 日), written as JSON escapes so even a .cmd file can echo it
    $name = "live-$([char]0xE9)$([char]0x65E5)"
    $roster = '[{"sessionId":"' + $sid + '","name":"live-\u00e9\u65e5","kind":"interactive","cwd":"/w","pid":' + $PID + ',"startedAt":' + $start + ',"status":"idle"}]'
    if ($onWindows) { [IO.File]::WriteAllText((Join-Path $bin 'claude.cmd'), "@echo off`r`necho $roster`r`n") }
    else { $f = Join-Path $bin 'claude'; [IO.File]::WriteAllText($f, "#!/bin/sh`necho '$roster'`n"); & chmod +x $f }
    $closed = Join-Path $root 'closed.jsonl'; [IO.File]::WriteAllText($closed, '')
    $ctop = Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'

    function Start-TestWorker([hashtable]$with = @{}) {
      $psi = [Diagnostics.ProcessStartInfo]::new()
      $psi.FileName = (Get-Process -Id $PID).Path
      $psi.Arguments = '-NoProfile -NonInteractive ' + $(if ($onWindows) { '-ExecutionPolicy Bypass ' }) + "-File `"$ctop`" -Worker"
      $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
      $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
      $psi.EnvironmentVariables['CLAUDE_CONFIG_DIR'] = $cfg
      $psi.EnvironmentVariables['CLINE_SESSION_DATA_DIR'] = Join-Path $cfg 'no-cline'   # not this machine's Cline
      $psi.EnvironmentVariables['VSCODE_APPDATA'] = Join-Path $cfg 'no-vscode'          # nor its VS Code chats
      $psi.EnvironmentVariables['VSCODE_PORTABLE'] = ''
      $psi.EnvironmentVariables['COPILOT_HOME'] = Join-Path $cfg 'no-copilot'           # nor its Copilot CLI sessions
      $psi.EnvironmentVariables['PATH'] = $bin + [IO.Path]::PathSeparator + $env:PATH
      foreach ($k in $with.Keys) { $psi.EnvironmentVariables[$k] = $with[$k] }
      $p = [Diagnostics.Process]::Start($psi)
      @{ P = $p; Err = $p.StandardError.ReadToEndAsync() }   # stderr drained from the start: reading it later can block
    }
    # One reply line, or a failure within the deadline: a worker that stops answering is killed (it keeps
    # stderr open while it lives) before what it wrote to stderr is reported.
    function Read-Reply($w, [int]$seconds) {
      $t = $w.P.StandardOutput.ReadLineAsync()
      if (-not $t.Wait($seconds * 1000)) {
        try { $w.P.Kill() } catch {}
        $null = $w.P.WaitForExit(5000)
        $err = if ($w.Err.Wait(2000)) { $w.Err.Result } else { '(stderr still open)' }
        throw "no reply within $seconds s; stderr: $err"
      }
      return $t.Result
    }
  }
  AfterAll { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }

  It 'lists the sessions in Claude Code''s registry without waiting for claude to answer' {
    $slow = Join-Path $root 'slow'; $reg = Join-Path $root 'reg'; New-Item -ItemType Directory -Force -Path $slow, "$reg/sessions", "$reg/projects" | Out-Null
    # a claude that takes a minute
    if ($onWindows) { [IO.File]::WriteAllText("$slow/claude.cmd", "@echo off`r`nping -n 61 127.0.0.1 >nul`r`n") } else { [IO.File]::WriteAllText("$slow/claude", "#!/bin/sh`nexec sleep 60`n"); & chmod +x "$slow/claude" }
    [IO.File]::WriteAllText("$reg/sessions/$PID.json", ($roster.Trim('[', ']') -replace '"startedAt":\d+', "`"startedAt`":$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())"))
    $w = Start-TestWorker @{ CLAUDE_CONFIG_DIR = $reg; PATH = $slow + [IO.Path]::PathSeparator + $env:PATH }
    try {
      $w.P.StandardInput.WriteLine('{}')
      $w.P.StandardInput.WriteLine((ConvertTo-AsciiJson @{ W = 150; H = 30; View = (New-View) })); $w.P.StandardInput.Flush()
      $f = Read-Reply $w 40 | ConvertFrom-Json
      $f.Ids | Should -Be @($sid); $f.More | Should -BeTrue; $f.PollBusy | Should -BeTrue -Because 'claude has not answered yet'
      $row = @($f.Lines | ForEach-Object { Strip-Ansi $(if ($_ -is [string]) { $_ } else { [string]$_.Text }) } | Where-Object { $_ -match 'live-' })
      $row.Count | Should -BeGreaterThan 0; $row -join "`n" | Should -Not -Match '…' -Because 'the display draws the list: the worker''s first frame has what it read'
    } finally { $w.P.StandardInput.Close(); if (-not $w.P.WaitForExit(10000)) { $w.P.Kill() } }
  }
  It 'gives up on a worker that never answers, within its deadline, and leaves no child running' {
    # the harness itself: a child that reads its input and then just sits there, stdout and stderr open
    $psi = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path, '-NoProfile -NonInteractive -Command "$null = [Console]::In.ReadLine(); Start-Sleep 300"')
    $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $w = @{ P = $p; Err = $p.StandardError.ReadToEndAsync() }
    try {
      $p.StandardInput.WriteLine('{}')
      $sw = [Diagnostics.Stopwatch]::StartNew()
      { Read-Reply $w 2 } | Should -Throw -ExpectedMessage '*no reply within 2 s*'
      $sw.Elapsed.TotalSeconds | Should -BeLessThan 12
      $p.HasExited | Should -BeTrue
    } finally { if (-not $p.HasExited) { $p.Kill() } }
  }
  It 'draws a frame for a view it is sent, as one line of ASCII JSON, then saves its cache and exits when its input closes' {
    $w = Start-TestWorker; $p = $w.P
    try {
      $p.StandardInput.WriteLine('{"Keep":"inf","ClosedLog":' + (ConvertTo-Json $closed) + '}')
      $view = @{ Rev = 7; SelectedId = $null; PeekId = $null; Tick = 250; KeepMin = -1; ShowSubagents = $true; Compact = $false
                 SortMode = 0; LayoutMode = 0; ShowGone = $true; Actions = @('poll'); PendingCopy = $null }
      # the first frames can come before the roster, and the next ones before all is read: ask until the session is in one that is whole
      $packet = $null
      for ($i = 0; $i -lt 40 -and -not ($packet -and @($packet.Ids) -contains $sid -and -not $packet.More); $i++) {
        $p.StandardInput.WriteLine((ConvertTo-Json -Compress -Depth 5 @{ W = 160; H = 40; View = $view }))
        $line = Read-Reply $w 60
        $line | Should -Match '^[\x20-\x7E]*$' -Because 'the reply is escaped to ASCII, whatever the console encodings'
        $packet = ConvertFrom-Json -InputObject $line
        if (-not (@($packet.Ids) -contains $sid)) { Start-Sleep -Milliseconds 250 }
      }
      @($packet.Ids) | Should -Contain $sid
      [int]$packet.Rev | Should -Be 7 -Because 'the frame says which view it drew'
      $packet.SelectedId | Should -Be $sid
      (@($packet.Lines) | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.Text } }) -join "`n" | Should -Match ([regex]::Escape($name)) -Because 'the name crosses the pipe intact, as \u escapes'
      $packet.Copy.Contact | Should -Match ([regex]::Escape("(address: $name)"))
      $p.StandardInput.Close()
      $p.WaitForExit(30000) | Should -BeTrue
      $p.ExitCode | Should -Be 0 -Because $(if ($w.Err.Wait(2000)) { $w.Err.Result })
      Test-Path -LiteralPath (Join-Path $cfg 'ctop-scancache.json') | Should -BeTrue -Because 'the worker owns the scan cache and saves it on the way out'
    } finally { if (-not $p.HasExited) { $p.Kill() } }
  }
}
