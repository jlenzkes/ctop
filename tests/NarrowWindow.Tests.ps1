# Text in a narrow or a short window. Help, the closed log and peek lose none of it: what does not fit goes on in the next line.
# The bottom line drops whole hints, and the selected row always shows. The tests here draw at a window's size, and press keys.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  # the columns, the colors and what the keys go through, as ctop.ps1 sets them
  $names = 'Columns', 'Palette', 'DarkPalette', 'LightPalette', 'SortModes', 'Layouts', 'WheelLines', 'CopilotActiveMin', 'CopilotStallMin' | ForEach-Object { "`$script:$_" }
  foreach ($s in $ctopAst.EndBlock.Statements) {
    if ($s.GetType().Name -eq 'AssignmentStatementAst' -and $s.Left.Extent.Text -in $names) { . ([scriptblock]::Create($s.Extent.Text)) }
  }
  foreach ($c in $script:Columns) { if ($c.Auto) { $c.Floor = $c.Fixed } }
  $script:PriceFrom = 'the built-in table, read 22 Dec 2026'; $script:CtopVersion = '2026.1.1.1'; $HighlightModel = 'fable|mythos'
  $script:Clock = [datetime]'2026-12-23T12:00:00'
  function Key([ConsoleKey]$k, [char]$ch = [char]0) { [ConsoleKeyInfo]::new($ch, $k, $false, $false, $false) }
  # the lines a window of that size shows of these, as Write-Frame cuts them
  function Show-In([object[]]$lines, [int]$w, [int]$h) { @($lines | Select-Object -First ($h - 1) | ForEach-Object { (Strip-Ansi (Format-Line $_ ($w - 1))).TrimEnd() }) }
  # text without its blanks and rails: the same whichever way it is laid out
  function Squash([string[]]$lines) { ($lines -join '') -replace '[\s│]', '' }
  function Get-Words([string[]]$lines) { ($lines -join ' ') -replace '[ │]+', ' ' }

  function New-Session([string]$agent) {
    $act = @{ Cost = 12.5; InTok = 123456; OutTok = 234567; CacheR = 34567890; CacheW = 4567890; CacheSaved = 71.25; PricedCalls = 40; UnpricedCalls = 2; Calls = 42
              Ctx = 120; CtxLimit = 1000000; Model = 'opus-5-5'; ModelId = 'claude-opus-5-5'; Effort = 'xhigh'; LastFull = 'Bash npm run build -- --watch --mode production'; ToolMix = 'Bash 12, Edit 7, Read 30'
              Compacts = 2; LastCompactAt = $script:Clock.AddMinutes(-50); LastCompactPreTokens = 366000; LastCompactLeft = 24000; LastCompactIdle = 62; LastCompactKind = 'away'
              Synthetic = $true; ChatState = 1; Credits = 150; Priced = 40; Requests = 42; ShutdownAt = $script:Clock; ShutdownType = 'routine'; Error = 'the request was refused' }
    [pscustomobject]@{ NAME = 'a-session'; TITLE = 'Fix the login page'; STATE = 'working'; KIND = 'interactive'; VIA = 'cli'; PID = 27556; 'CPU(s)' = 321; 'MEM(MB)' = 456; CACHE = '43m'; RECACHE = '$2.20'
      AGE = '1h30m'; IDLE = '4s'; TURN = '12m'; TURNS = 6; TOOLS = 49; CTX = '120K'; CMP = 2; MODEL = 'opus-5-5'; BRANCH = 'fix/the-login-page'; COST = '$12.50'; RATE = '$8.33'
      ACTIVITY = '  ██▒▒ ·· ██████▼█▒▒'; 'LAST ACTION' = 'Bash npm run build'; CWD = 'C:\work\漢字のフォルダー\the login page\a-folder-with-a-name-of-its-own\and-another-one-below-it'
      _SessionId = '11111111-2222-4333-8444-555555555555'; _Agent = $agent; _Parent = $null; _Gone = $null; _Act = $act; _StartedAt = $script:Clock.AddMinutes(-90); _SupStatus = 'busy'; _Focus = '◆'
      _Transcript = 'C:\Users\someone\.claude\projects\C--work-the-login-page-a-folder-with-a-name\11111111-2222-4333-8444-555555555555.jsonl'
      _Cache = @{ Kind = 'warm'; Ttl = '1h'; MinutesLeft = 43; RecacheTokens = 220000; Anchor = $script:Clock.ToUniversalTime().AddMinutes(-17); MsLeft = 2580000 }
      _Src = [pscustomobject]@{ messagingSocketPath = '/tmp/cc-socks/1234.sock' }; _Helpers = 3; _KidJobs = 2; _LaunchCwd = 'C:\work\where-it-was-started'
      _Jobs = @(1, 2 | ForEach-Object { @{ Pid = 4000 + $_; Since = $script:Clock.AddMinutes(-$_); Label = "python worker$_.py --input the-first-file.csv --output the-second-file.csv"; Now = 'python.exe'; Cpu = 12 } }); _Hooks = @()
      _Git = @{ Worktree = $true; Branch = 'fix/the-login-page'; Main = 'C:\work\the login page' }; _Dirty = $true; _Lines = $null; _LinesSig = $null; _Widths = $null
      _Cline = @{ Open = $false; Status = 'failed'; M = [pscustomobject]@{ source = 'vscode'; exit_code = 1; provider = 'anthropic'; pid = 27556 } }
      _Copilot = @{ Product = 'Code - Insiders'; Running = $true }; _CopilotCli = @{ Pid = 27556; Y = @{ client_name = 'github/cli' } } }
  }
  function New-Job { New-JobRow @{ Label = 'python worker.py'; Full = 'python worker.py  --name  "a  b"   --input the-first-file-of-many.csv --output the-second-file-of-many.csv > run.log'
      Since = $script:Clock.AddMinutes(-46); Pid = 4242; Now = 'python.exe'; Cpu = 2.4; Via = 'Bash tool'; Kind = 'bash' } '11111111-2222-4333-8444-555555555555' '11111111-2222-4333-8444-555555555555' $null 1 }
  # one frame of these rows in a window of that size
  function Draw([object[]]$rows, $view, [int]$w, [int]$h) {
    $script:Rows = $rows; $script:FixedSize = @{ W = $w; H = $h }
    foreach ($r in $rows) { $r._Dirty = $true }
    try { Invoke-Frame $view } finally { $script:FixedSize = $null }
  }
  # $down: scrolled that many lines down before its first frame
  function Peek-View($r, [int]$down = 0, [bool]$mouse = $true) { $v = New-View; $v.SelectedId = $v.PeekId = $r._SessionId; $v.PeekSteps = @($down); $v.Mouse = $mouse; $v }
  function Initialize-Frame {   # what a frame reads from outside: nothing
    Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Start-RosterPoll { }; Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }; Mock Update-CodeFocus { }
    Mock Write-SwallowedErrors { }; Mock Import-ClosedHistory { }; Mock Build-Rows { $script:Rows }; Mock Sort-Rows { $rows }; Mock Get-RowCeiling { }; Mock Sync-SettingsFiles { '' }; Mock Get-Date { $script:Clock }
    $script:RosterAt = $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = $script:LastSave = $script:Clock; $script:Poll = $script:PollAt = $script:PollFail = $null
    $script:ClinePending = $script:CopilotPending = $script:CopilotCliPending = 0; $script:Roster = @(); $script:Departed = @{}; $script:ReadOnly = $true
    $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
    $script:RowCache = New-RowCache; $script:AutoWidth = @{}; $script:HighWater = @{}; $script:ScrollTop = 0
    $script:SortMode = $script:LayoutMode = 0; $script:KeepMin = 15; $script:ShowSubagents = $script:ShowJobs = $script:ShowGone = $true; $script:Compact = $false
    Set-Variable -Scope Script -Name WrapLines -Value 2; Set-Variable -Scope Script -Name MaxWidth -Value 0; Set-Variable -Scope Script -Name RosterInterval -Value 10
  }
  # a page opened in a window of $script:W by $script:H, and what each input shows: @{ Lines; Foot; From; To; Of; W; H }. An input can be a block, which changes the window or the theme.
  function Open-Page([scriptblock]$open, [object[]]$inputs, [switch]$toEnd) {   # -toEnd: PgDn until it shows nothing new, then q
    $script:ToEnd = [bool]$toEnd; $script:Drawn = 0
    $script:Shown = [Collections.Generic.List[object]]::new(); $script:Typed = [Collections.Generic.Queue[object]]::new(); foreach ($i in $inputs) { $script:Typed.Enqueue($i) }
    Mock Get-WindowWidth { $script:W }; Mock Get-WindowHeight { $script:H }; Mock Clear-Screen { }; Mock Start-Sleep { }
    Mock Next-Input { if ($script:ToEnd) { if ($script:Drawn -eq $script:Shown.Count) { return (Key Q 'q') }; $script:Drawn = $script:Shown.Count; return (Key PageDown) }
      if (-not $script:Typed.Count) { throw 'the page read past its input: it is still open' }; $x = $script:Typed.Dequeue(); if ($x -is [scriptblock]) { . $x; $null } else { $x } }
    Mock Write-Frame {
      $foot = (Strip-Ansi (Limit-Cells $Footer ($script:W - 1))).TrimEnd(); $m = [regex]::Match($Footer, 'lines (\d+)-(\d+) of (\d+)')
      $script:Shown.Add(@{ Raw = @($lines); Lines = @(Show-In $lines $script:W $script:H); Foot = $foot; From = [int]$m.Groups[1].Value; To = [int]$m.Groups[2].Value; Of = [int]$m.Groups[3].Value; W = $script:W; H = $script:H })
    }
    & $open
  }
  # a page read from its first line to its last with PgDn: every line shown, once
  function Read-Page([scriptblock]$open, [int]$w, [int]$h) {
    $script:W = $w; $script:H = $h
    Open-Page $open @() -toEnd
    $next = 1; foreach ($p in $script:Shown) { $p.Lines | Select-Object -Skip ([math]::Max(0, $next - $p.From)); $next = $p.From + $p.Lines.Count }
  }
  function Set-Clock { Mock Get-Date { $script:Clock } }
}
AfterAll { $script:FixedSize = $null; $script:Color = $false }

Describe 'a peek in a narrow window' {
  BeforeEach { Initialize-Frame; $script:Color = $false }
  AfterEach { $script:Color = $false }
  It 'loses nothing at <W> columns (<Agent>)' -ForEach @(foreach ($a in '', 'cline', 'copilot', 'copilot-cli', 'job') { foreach ($w in 40, 80, 120) { @{ Agent = $a; W = $w } } }) {
    $r = if ($Agent -eq 'job') { New-Job } else { New-Session $Agent }
    $rows = @((New-Session ''), $r); if ($Agent -ne 'job') { $rows = @($r) }
    $whole = Show-In (Draw $rows (Peek-View $r) 3000 900).Lines 3000 900
    $whole.Count | Should -BeGreaterThan 7
    $lines = Show-In (Draw $rows (Peek-View $r) $W 900).Lines $W 900
    Squash $lines | Should -BeExactly (Squash $whole)
  }
  # a click can come while the frame of a peek just closed is still on the screen
  It 'has none of the table''s keys to click in its bottom line' {
    $r = New-Session ''; $view = Peek-View $r
    (Draw @($r) $view 120 40).Clicks.Count | Should -Be 0
    $view.PeekId = $null; (Draw @($r) $view 120 40).Clicks.Press | Should -Contain 'q'
  }
  It 'goes on under the value, and breaks no word that fits in a line' {
    $r = New-Session ''; $at = { param([int]$w) Show-In (Draw @($r) (Peek-View $r) $w 900).Lines $w 900 }
    $lines = & $at 80
    $labels = @($lines | Where-Object { $_ -match '^  [A-Z][A-Z ]{1,10}  ' }).Count; $labels | Should -BeGreaterThan 20
    foreach ($l in @($lines | Select-Object -Skip 2 | Where-Object { $_ -and $_ -notmatch '^  [A-Z][A-Z ]{1,10}  |^  resume' })) { $l | Should -Match '^ {15}(\S|[├└│ ] \S)' -Because "'$l' goes on from a line above it" }
    $words = ' ' + (Get-Words $lines) + ' '
    foreach ($word in @((Get-Words (& $at 3000)) -split ' ' | Where-Object { $_ -and (Get-CellWidth $_) -le 62 })) { $words.Contains(" $word ") | Should -BeTrue -Because "'$word' fits in a line" }
  }
  It 'keeps the sparkline in one piece, blank samples too, and each sign beside its word (<W> columns)' -ForEach @(@{ W = 30 }, @{ W = 40 }, @{ W = 50 }, @{ W = 66 }, @{ W = 80 }) {
    $r = New-Session ''
    $lines = @(Show-In (Draw @($r) (Peek-View $r) $W 900).Lines $W 900 | ForEach-Object { $_.Replace([string][char]0xA0, ' ') })
    @($lines | Where-Object { $_.Contains($r.ACTIVITY.TrimStart()) }).Count | Should -Be 1
    foreach ($s in '█ working', '▒ thinking', '· idle', '▁ waiting on you', '▼ compaction') { @($lines | Where-Object { $_.Contains($s) }).Count | Should -Be 1 -Because $s }
  }
  It 'keeps the colors of what goes on in the next line' {
    $script:Color = $true; $r = New-Session ''; $r.CACHE = '3m'; $r._Cache.MsLeft = 180000
    $cells = { param([int]$w) @((Draw @($r) (Peek-View $r) $w 900).Lines | Select-Object -Skip 1 | ForEach-Object { Read-Cells (Format-Line $_ ($w - 1)) } | Where-Object { $_.Ch -notmatch '[\s│]' } | ForEach-Object { "$($_.Ch)$($_.Sgr)" }) -join '|' }
    $narrow = & $cells 60
    $narrow | Should -BeExactly (& $cells 3000)
    $narrow | Should -Match '\|t33\|o33\|k33\|e33\|n33\|s33\|\)33\|' -Because 'the CACHE line is yellow to its end'
  }
  It 'shows a job''s command as it is written, every space of it (<W> columns)' -ForEach @(17, 19, 22, 25, 26, 40, 80 | ForEach-Object { @{ W = $_ } }) {   # 25: Sol's round 1 on PR #19
    $lines = Show-In (Draw @((New-Session ''), ($j = New-Job)) (Peek-View $j) $W 900).Lines $W 900
    $from = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l -match '^  COMMAND' }); $value = [math]::Max(1, $W - 17)
    ($lines[$from..($lines.Count - 1)] | ForEach-Object { $_.PadRight(15).Substring(15).PadRight($value) }) -join '' | Should -Match ([regex]::Escape($j._JobRec.Full))
  }
  # Sol's round 2 on PR #19: with the place found again at each width, the start of the line it was in, it crept up by lines
  It 'is back at its text when the window has been dragged narrower and back' {
    $j = New-Job; $j._JobRec.Full = (1..230 | ForEach-Object { 'cmd{0:d3}' -f $_ }) -join ' '; $rows = @((New-Session ''), $j)
    $v = Peek-View $j 9999; $p = Draw $rows $v 80 7; Sync-View $v $p; $was = Show-In $p.Lines 80 7
    foreach ($w in @(79..60) + @(61..80)) { $p = Draw $rows $v $w 7; Sync-View $v $p }
    $was[1] | Should -Match 'cmd190'
    Show-In $p.Lines 80 7 | Should -Be $was
  }
  It 'counts the lines it draws: PgDn and the wheel reach the last, and the packet gives its length' {
    $r = New-Session ''; $r._Act.Effort = $null   # (no THINKING line: it goes onto the line above where the window is short)
    $all = @((Draw @($r) (Peek-View $r) 80 900).Lines)
    $v = Peek-View $r; $p = Draw @($r) $v 80 24; $seen = [Collections.Generic.List[string]]::new(); foreach ($l in (Show-In $p.Lines 80 24)) { $seen.Add($l) }
    $p.PeekMax | Should -Be ($all.Count - 23)
    $script:W = 80; $script:H = 24; Mock Get-WindowHeight { $(if ($script:FixedSize) { $script:FixedSize.H } else { 24 }) }; Mock Get-WindowWidth { $(if ($script:FixedSize) { $script:FixedSize.W } else { 80 }) }
    for ($n = 0; $n -lt 9; $n++) { $null = Apply-Key $v (Key PageDown) $p; $p = Draw @($r) $v 80 24; foreach ($l in (Show-In $p.Lines 80 24)) { $seen.Add($l) } }
    $p.Footer | Should -Match "lines \d+–$($all.Count) of $($all.Count) "
    foreach ($l in (Show-In $all 80 900)) { $seen.Contains($l) | Should -BeTrue -Because "'$l' can be scrolled to" }
  }
  It 'shows every character of a job''s command, two cells wide or one, down to 17 columns' {
    $j = New-Job; $j._JobRec.Full = '漢字のab フォルダー'
    foreach ($w in 17, 18, 19, 40) {
      $lines = @(Get-PeekText $j -width $w); $at = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l -match '^  COMMAND' })
      Squash (-join $lines[$at..($lines.Count - 1)]) | Should -BeLike '*漢字のabフォルダー' -Because "at $w columns"
      foreach ($l in $lines) { Get-CellWidth $l | Should -BeLessThan $w }
    }
  }
  It 'looks as it did in a window as wide as its text' {
    $r = New-Session 'cline'
    $lines = Show-In (Draw @($r) (Peek-View $r) 240 900).Lines 240 900
    $lines | Should -Be @(foreach ($l in (Get-PeekText $r)) { $l.TrimEnd() })
  }
}

# Where a reader was: the count of characters, blanks and rails aside, before the first line under the title. It is the same at every
# width, so what these tests ask does not go by how ctop finds the place.
Describe 'a peek you have scrolled, as the window changes its size' {
  BeforeAll {
    function New-Peeked([string]$kind) {
      $r = New-Session $(if ($kind -in 'cline', 'copilot', 'copilot-cli') { $kind }); $r._Act.Effort = $null   # (no THINKING line to fold: it has a test of its own)
      if ($kind -eq 'question') {   # two that offer the same
        $r._Act.Questions = @(foreach ($q in 'Which color should the button have, now that the page is dark?', 'And the link under it?') { @{ Header = 'Color'; Text = $q; Options = @('The same as before', 'The same as before'); Multi = $true } })
      }
      if ($kind -eq 'job') { $r = New-Job; $r._JobRec.Full = (1..60 | ForEach-Object { 'word{0:d2}' -f $_ }) -join ' ' }
      $r
    }
    function Get-Rows($r) { if ($r._Job) { New-Session '' }; $r }   # a job's under its session
    # a window dragged through these sizes, a frame drawn at each: the view and the frame cross to the worker and back as they do in ctop
    function Send($what) { ConvertFrom-Json (ConvertTo-AsciiJson $what) }
    function Drag($r, $v, [object[]]$sizes) { foreach ($s in $sizes) { $p = Draw @(Get-Rows $r) (Send $v) $s[0] $s[1]; Sync-View $v (Send $p) }; $p }
    # the whole page at that width: its lines, and how many characters come before each
    function Get-Page($r, [int]$w) {
      $lines = Show-In (Draw @(Get-Rows $r) (Peek-View $r) $w 900).Lines $w 900; $n = 0
      @{ Lines = $lines; Before = @(foreach ($l in $lines) { $n; $n += (Squash $l).Length }) + $n }
    }
    # keys and turns of the wheel (a number: that many notches, down below 0), read together in a window of that size
    function Enter-Keys($v, $p, [object[]]$inputs, [object[]]$size) {
      $script:InQ = [Collections.Generic.Queue[object]]::new(); $script:FixedSize = @{ W = $size[0]; H = $size[1] }
      foreach ($i in $inputs) {
        if ($i -isnot [int]) { $script:InQ.Enqueue((Key $i)); continue }
        foreach ($n in 1..[math]::Abs($i)) { $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = 5; Y = 5; Buttons = [uint32]([long]((120 * [math]::Sign($i)) -band 0xFFFF) -shl 16); Flags = [uint32]4 }) }
      }
      Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
      try { $null = Read-Keys $v $p } finally { $script:FixedSize = $null }
    }
  }
  BeforeEach { Initialize-Frame; $script:Color = $false; $script:ShownClicks = @() }

  It 'keeps the text at every width, and is back at its line at the first (<Kind>)' -ForEach @('', 'cline', 'copilot', 'copilot-cli', 'question', 'job' | ForEach-Object { @{ Kind = $_ } }) {
    $r = New-Peeked $Kind; $page = @{}; foreach ($w in 34, 80, 120) { $page[$w] = Get-Page $r $w }
    $v = Peek-View $r; $max = (Drag $r $v @(, (80, 9))).PeekMax; $max | Should -BeGreaterThan 2
    for ($top = 1; $top -le $max; $top += 3) {   # (every line takes a minute)
      $v = Peek-View $r $top; $first = Drag $r $v @(, (80, 9)); $first.PeekPlace.Top | Should -Be $top
      $at = $page[80].Before[$top + 1]; $blank = -not $page[80].Lines[$top + 1]
      foreach ($w in 34, 120) {
        $p = Drag $r $v @(, ($w, 9)); $to = $p.PeekPlace.Top + 1; $before = $page[$w].Before; $why = "line $top of 80 columns, at ${w}: '$($page[80].Lines[$top + 1])' is not in '$($page[$w].Lines[$to])'"
        $before[$to] | Should -BeLessOrEqual $at -Because $why
        if ($p.PeekPlace.Top -lt $p.PeekMax) { if ($blank) { $page[$w].Lines[$to] | Should -BeNullOrEmpty -Because $why } else { $before[$to + 1] | Should -BeGreaterThan $at -Because $why } }
      }
      $p = Drag $r $v @(, (80, 9)); $p.PeekPlace.Top | Should -Be $top; Show-In $p.Lines 80 9 | Should -Be (Show-In $first.Lines 80 9)
    }
  }
  It 'stays where it is in a drag, a column at a time' {
    $r = New-Peeked ''; $v = Peek-View $r 14; $was = Drag $r $v @(, (80, 9)); $page = Get-Page $r 60; $at = (Get-Page $r 80).Before[15]
    $p = Drag $r $v @(foreach ($w in 79..60) { , ($w, 9) }); $page.Before[$p.PeekPlace.Top + 1] | Should -BeLessOrEqual $at; $page.Before[$p.PeekPlace.Top + 2] | Should -BeGreaterThan $at
    $p = Drag $r $v @(for ($w = 63; $w -lt 120; $w += 3) { , ($w, 9) }; for ($w = 119; $w -ge 80; $w -= 3) { , ($w, 9) }); Show-In $p.Lines 80 9 | Should -Be (Show-In $was.Lines 80 9)
  }
  It 'is back at its line after a size that all of it fits in' {
    $r = New-Peeked 'job'; $v = Peek-View $r 3; $was = Drag $r $v @(, (34, 14)); $was.PeekPlace.Top | Should -Be 3
    $p = Drag $r $v @(, (200, 14)); $p.PeekMax | Should -Be 0
    $p = Drag $r $v @(, (34, 14)); Show-In $p.Lines 34 14 | Should -Be (Show-In $was.Lines 34 14)
  }
  # In a short window THINKING goes onto the line above where that saves one (at 61 to 88 columns here, not at 90, 58 or 44): that page has
  # its text in another order
  It 'keeps the text where THINKING goes onto the MODEL line or comes off it (from <From> columns: <Text>)' -ForEach @(
    @{ From = 64; Text = '^ +\(xhigh effort\)'; To = @{ 58 = '^  THINKING +xhigh'; 90 = '^  THINKING +xhigh'; 80 = 'MODEL mythos-5 \(xhigh effort\)' } }
    @{ From = 58; Text = '^  THINKING +xhigh'; To = @{ 64 = '^ +\(xhigh effort\)'; 80 = 'MODEL mythos-5 \(xhigh effort\)'; 71 = 'MODEL mythos-5 \(xhigh$'; 44 = '^  THINKING +xhigh' } }
    @{ From = 58; Text = '^ +BRANCH fix'; To = @{ 64 = '\)      BRANCH fix'; 80 = '^ +BRANCH fix'; 44 = 'mythos-5      BRANCH$' } }
    @{ From = 80; Text = '^ +BRANCH fix'; To = @{ 58 = '^ +BRANCH fix'; 64 = '\)      BRANCH fix'; 90 = 'MODEL mythos-5      BRANCH fix' } }
    @{ From = 50; Text = '^ +mythos-5 \(xhigh effort\)'; To = @{ 58 = 'MODEL mythos-5$'; 44 = '^ +MODEL mythos-5'; 80 = 'MODEL mythos-5 \(' } }
  ) {
    $script:Color = $true; $r = New-Session ''; $r.MODEL = 'mythos-5'   # (painted: the colors are not text)
    $top = 0; do { $top++; $top | Should -BeLessThan 60; $v = Peek-View $r $top; $p = Drag $r $v @(, ($From, 9)) } until ((Show-In $p.Lines $From 9)[1] -match $Text)
    foreach ($w in $To.Keys) {
      (Show-In (Drag $r $v @(, ($w, 9))).Lines $w 9)[1] | Should -Match $To[$w] -Because "at $w columns"
      (Drag $r $v @(, ($From, 9))).PeekPlace.Top | Should -Be $top
    }
  }
  It 'shows a cut value''s last line for text past its cut, and that text again where there is room for it' {
    $r = New-Session 'cline'; $r._Act.LastFull = (1..200 | ForEach-Object { 'w{0:d3}' -f $_ }) -join ' '   # 12 lines: 144 words at 80 columns, 48 at 40
    $top = [array]::FindIndex([string[]](Get-Page $r 80).Lines, [Predicate[string]] { param($l) $l -match 'w100' }) - 1
    $v = Peek-View $r $top; $was = Drag $r $v @(, (80, 9)); $word = [regex]::Match((Show-In $was.Lines 80 9)[1], 'w\d+').Value; $word | Should -BeGreaterThan 'w080'
    $p = Drag $r $v @(, (40, 9)); (Show-In $p.Lines 40 9)[1] | Should -Match '^ {2,15}w0.*…$'
    $p = Drag $r $v @(, (200, 9)); (Show-In $p.Lines 200 9) -join ' ' | Should -Match $word
    $p = Drag $r $v @(, (80, 9)); Show-In $p.Lines 80 9 | Should -Be (Show-In $was.Lines 80 9)
  }
  It 'keeps its line in a job''s command of blanks and empty lines' {
    $r = New-Job; $r._JobRec.Full = (@(foreach ($n in 1..12) { "a$n" + ' ' * 70 + "b$n"; ''; '    ' }) -join "`n")
    foreach ($down in 9, 10, 11, 13, 16, 19, 22, 26, 30) {
      $v = Peek-View $r $down; $was = Drag $r $v @(, (60, 9))
      foreach ($w in 34, 100, 60) { $p = Drag $r $v @(, ($w, 9)) }; $p.PeekPlace.Top | Should -Be $down
    }
    $v = Peek-View $r 17; $p = Drag $r $v @(, (60, 9)); $n = [regex]::Match(((Show-In $p.Lines 60 9) -join ' '), 'b\d+').Value
    $p = Drag $r $v @(, (100, 9)); (Show-In $p.Lines 100 9) -join ' ' | Should -Match "$n\b"
  }
  It 'takes keys and the wheel pressed before the frame of the new size from there (<Case>)' -ForEach @(
    @{ Case = 'down a page'; Keys = @('PageDown') }, @{ Case = 'a notch'; Keys = @(-1) }, @{ Case = 'up, then two notches down'; Keys = @('PageUp', -1, -1) }, @{ Case = 'past the end and back'; Keys = @('PageDown') * 9 + @('PageUp') }
  ) {
    $r = New-Peeked ''; $v = Peek-View $r 99; $old = Drag $r $v @(, (120, 9)); $old.PeekPlace.Top | Should -Be $old.PeekMax   # its end there; at 34 there is more below
    $w = Peek-View $r 99; $q = Drag $r $w @((120, 9), (34, 9)); Enter-Keys $w $q $Keys (34, 9); $want = Drag $r $w @(, (34, 9))
    Enter-Keys $v $old $Keys (34, 9); $v.PeekId | Should -Be $r._SessionId -Because 'the wheel stays with a peek that has more to read'
    $late = Draw @($r) $v 120 9; $late.Rev = $v.Rev - 1   # one of the size before: shown, but not taken over
    $p = Drag $r $v @(, (34, 9)); $p.PeekPlace.Top | Should -Be $want.PeekPlace.Top; $p.PeekPlace.Top | Should -Not -Be $q.PeekPlace.Top
  }
  It 'takes a page key before another row''s peek is drawn within its length' {   # Sol, round 2 on PR #18
    $a = New-Session ''; $b = New-Peeked 'cline'; $b._SessionId = 'b'; $v = Peek-View $a; $p = Draw @($a, $b) $v 80 14; Sync-View $v $p
    Enter-Keys $v $p @('DownArrow', 'PageDown', 'PageDown', 'PageDown', 'PageUp') (80, 14); $q = Draw @($a, $b) $v 80 14
    $q.PeekId | Should -Be 'b'; $q.PeekMax | Should -BeGreaterThan 0; $q.PeekPlace.Top | Should -Be ([math]::Max(0, $q.PeekMax - 12))
  }
  It 'stays at its top where it was not scrolled, and starts there when it is opened again' {
    $r = New-Peeked ''; $v = Peek-View $r; $p = Drag $r $v @((120, 9), (34, 9), (80, 9)); $p.PeekPlace.Top | Should -Be 0
    Enter-Keys $v $p @('PageDown') (80, 9); $p = Drag $r $v @((80, 9), (34, 9)); $p.PeekPlace.Top | Should -BeGreaterThan 0
    Enter-Keys $v $p @('Escape', 'Enter') (34, 9); $p = Drag $r $v @((34, 9), (80, 9)); $p.PeekPlace.Top | Should -Be 0
  }
  It 'keeps the number of its line at one size, where the text gets shorter and longer again' {   # as a live peek does by itself
    $r = New-Peeked 'job'; $long = $r._JobRec.Full; $v = Peek-View $r 99; $p = Drag $r $v @(, (34, 9)); $end = $p.PeekMax; $p.PeekPlace.Top | Should -Be $end
    $r._JobRec.Full = $long.Substring(0, 200); $p = Drag $r $v @(, (34, 9)); $p.PeekMax | Should -BeLessThan $end; $p.PeekPlace.Top | Should -Be ($short = $p.PeekMax)
    $r._JobRec.Full = $long; foreach ($n in 1, 2) { (Drag $r $v @(, (34, 9))).PeekPlace.Top | Should -Be $short }
    (Drag $r $v @((80, 9), (34, 9))).PeekPlace.Top | Should -Be $short -Because 'that is what was on the screen before the window changed'
  }
  It 'starts at the top of the owner''s peek when a job''s becomes that' {
    $j = New-Peeked 'job'; $v = Peek-View $j 3; (Drag $j $v @(, (34, 9))).PeekPlace.Top | Should -Be 3
    $s = New-Session ''; $p = Draw @($s) (Send $v) 34 9; $p.PeekId | Should -Be $s._SessionId; $p.PeekPlace.Top | Should -Be 0
  }
  It 'keeps its place through frames without its row, while ctop starts' {
    $r = New-Peeked ''; $v = Peek-View $r 5; $p = Drag $r $v @(, (80, 9)); Enter-Keys $v $p @(-1) (80, 9)
    $other = New-Session ''; $other._SessionId = 'other'; $script:Start = 'live'
    $script:FixedSize = @{ W = 80; H = 9 }; Set-View $v
    try { $p = Format-Frame $v @($other) $r._SessionId; $p.PeekId | Should -Be $r._SessionId; Sync-View $v $p } finally { $script:Start = $script:FixedSize = $null }
    (Drag $r $v @(, (80, 9))).PeekPlace.Top | Should -Be 8
  }
}

Describe 'a line that cannot be wrapped' {
  It 'is drawn cut, and the frame goes on' {   # no text is known to do it: the failure is put in
    Initialize-Frame; $script:Color = $false; $r = New-Session 'cline'; Mock Get-LineBreak { throw 'no' }
    $lines = Show-In (Draw @($r) (Peek-View $r) 40 900).Lines 40 900
    $lines | Should -Be (Show-In (Draw @($r) (Peek-View $r) 3000 900).Lines 40 900)
  }
}

Describe 'help and the closed log in a narrow or a short window' {
  BeforeAll {
    $log = Join-Path $TestDrive 'a-folder-with-a-long-name-for-the-log-of-closed-sessions/ctop-closed.jsonl'; New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
    [IO.File]::WriteAllLines($log, [string[]]@(1..4 | ForEach-Object {
      @{ closedAt = $script:Clock.AddMinutes($_ - 60).ToString('o'); why = 'cleared'; name = "session-$_"; title = "Fix the login page, take $_, 漢字の題名, and then everything that turned up while the first of it was being read"
         sessionId = "$_" * 8 + '-2222-4333-8444-555555555555'; cwd = 'C:\work\the login page\a-folder-with-a-name-of-its-own\and-another-one-below-it' } | ConvertTo-Json -Compress }))
  }
  BeforeEach { $script:ClosedLogPath = $log; $script:Color = $false; $script:Mouse = $false; $script:ThemeNow = 'dark'; Mock Update-TranscriptIndex { }; Mock Find-Transcript { 'on disk' } }
  AfterEach { $script:Color = $false; $script:Palette = $script:DarkPalette; $script:ThemeNow = 'dark' }
  It 'loses nothing of <Name> at <W> columns, and breaks no word of help' -ForEach @(
    foreach ($w in 50, 80, 120) { @{ Name = 'help'; W = $w; Open = { Show-Help } }; @{ Name = 'the closed log'; W = $w; Open = { Show-Closed } } }
  ) {
    $whole = Read-Page $Open 900 900; $lines = Read-Page $Open $W 24
    Squash $lines | Should -BeExactly (Squash $whole)
    if ($Name -eq 'help') { (Get-Words $lines).Trim() | Should -BeExactly (Get-Words $whole).Trim() }
  }
  It 'goes on under a line''s own text, past its label' {
    $lines = Read-Page { Show-Help } 80 24
    $under = { param([string]$start) $i = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l.StartsWith($start) }); $i | Should -BeGreaterThan 0; ($lines[$i + 1] -replace '\S.*').Length }
    & $under '  CWD         T  where' | Should -Be 17
    & $under '  thinking   the model is generating' | Should -Be 13
    & $under '  TURN yellow at 10m' | Should -Be 2 -Because 'it has no label'
  }
  It 'names in the bottom line the lines it draws, and PgDn skips none, in a window of <H> lines' -ForEach @(2..9 | ForEach-Object { @{ H = $_ } }) {
    $null = Read-Page { Show-Help } 200 $H
    $next = 1
    foreach ($p in $script:Shown) {
      $p.Lines.Count | Should -Be ($p.To - $p.From + 1) -Because $p.Foot
      $p.From | Should -BeLessOrEqual $next; $next = $p.To + 1
    }
    $next | Should -Be ($script:Shown[0].Of + 1)
  }
  It 'names only keys that close a page as closing it (<Case>)' -ForEach @(@{ Case = 'on a page that fits'; H = 40; Before = 0 }, @{ Case = 'on the last of several'; H = 8; Before = 5 }) {
    $keys = @{ 'q' = { Key Q 'q' }; 'space' = { Key Spacebar ' ' } }
    $scroll = @((Key UpArrow), (Key DownArrow), (Key PageUp), (Key PageDown), [pscustomobject]@{ Kind = 2; X = 5; Y = 5; Buttons = [uint32]([long](-120 -band 0xFFFF) -shl 16); Flags = [uint32]4 })
    $script:W = 200; $script:H = $H; $first = @(for ($i = 0; $i -lt $Before; $i++) { Key PageDown })
    Open-Page { Show-Closed } ($first + $scroll + (Key PageDown) + (Key Q 'q'))   # throws if one of them closed it, or q did not
    $script:Typed.Count | Should -Be 0
    $said = @([regex]::Matches($script:Shown[-1].Foot, '(\S+): close') | ForEach-Object { $_.Groups[1].Value })
    $said | Should -Be 'space', 'q'
    foreach ($k in $said) {
      $keys.ContainsKey($k) | Should -BeTrue -Because "the bottom line says '$k' closes it: $($script:Shown[-1].Foot)"
      Open-Page { Show-Closed } ($first + (& $keys[$k])); $script:Typed.Count | Should -Be 0
    }
  }
  It 'cuts no hint in the bottom line, and always gives a way out (<W> columns)' -ForEach @(12, 18, 20, 40, 60, 70, 80, 90 | ForEach-Object { @{ W = $_ } }) {   # 18: Sol's round 1 on PR #19
    $hints = { foreach ($p in $script:Shown) { $p.Foot.Trim() -split ' {3}' -replace '^lines \d+-\d+ of \d+$', 'lines' } }
    $null = Read-Page { Show-Help } 400 24; $all = @(& $hints | Select-Object -Unique); $all | Should -Contain 'q: close'
    $null = Read-Page { Show-Help } $W $(if ($W -lt 20) { 200 } else { 24 })
    @(& $hints | Where-Object { $all -cnotcontains $_ } | Select-Object -Unique) | Should -BeNullOrEmpty
    foreach ($p in $script:Shown) { $p.Foot | Should -Match 'close$' }
  }
  It 'shows a new width at once, and stays at the text it was at' {
    $script:W = 200; $script:H = 24
    Open-Page { Show-Help } ((1..4 | ForEach-Object { Key PageDown }) + { $script:W = 80 } + { $script:W = 60 } + { $script:W = 200 } + (Key Q 'q'))
    $was = $script:Shown[4]; $shown = @($script:Shown | Select-Object -Last 3)
    @($shown | ForEach-Object { $_.W }) | Should -Be @(80, 60, 200)
    $was.Lines[0].Length | Should -BeGreaterThan 20
    foreach ($p in $shown) {
      $p.Lines[0].Trim() | Should -Not -BeNullOrEmpty
      $was.Lines[0].StartsWith($p.Lines[0]) | Should -BeTrue -Because "'$($p.Lines[0])' is where the reader was"
      foreach ($l in $p.Raw) { Get-CellWidth (Strip-Ansi $(if ($l -is [string]) { $l } else { $l.Text })) | Should -BeLessThan $p.W }
    }
  }
  It 'is back at its text when the window has been dragged narrower and back, a column at a time (<Name>, <Down> lines down)' -ForEach @(
    @{ Name = 'help'; Down = 90 }, @{ Name = 'the closed log'; Down = 6 }, @{ Name = 'the closed log'; Down = 10 }, @{ Name = 'the closed log'; Down = 30 }) {
    $script:ClosedLogPath = Join-Path $TestDrive 'long-titles.jsonl'
    [IO.File]::WriteAllLines($script:ClosedLogPath, [string[]]@(1..9 | ForEach-Object { $n = $_; $title = (1..60 | ForEach-Object { 's{0}w{1:d2}' -f $n, $_ }) -join ' '
      @{ closedAt = $script:Clock.AddMinutes($n - 60).ToString('o'); why = 'cleared'; name = "session-$n"; title = $title; sessionId = "$n" * 8 + '-2222-4333-8444-555555555555'; cwd = 'C:\work' } | ConvertTo-Json -Compress }))
    $script:W = 80; $script:H = 9
    Open-Page $(if ($Name -eq 'help') { { Show-Help } } else { { Show-Closed } }) (@(1..$Down | ForEach-Object { Key DownArrow }) + @(1..20 | ForEach-Object { { $script:W-- } }) + @(1..20 | ForEach-Object { { $script:W++ } }) + (Key Q 'q'))
    $script:Shown.Count | Should -Be ($Down + 41)
    $script:Shown[$Down + 20].W | Should -Be 60
    $script:Shown[-1].Lines | Should -Be $script:Shown[$Down].Lines
  }
  It 'is back at its text when the window has been so tall that all of it showed (<Name>)' -ForEach @(@{ Name = 'help'; Open = { Show-Help } }, @{ Name = 'the closed log'; Open = { Show-Closed } }) {
    $script:W = 80; $script:H = 9
    Open-Page $Open (@(1..5 | ForEach-Object { Key DownArrow }) + { $script:H = 900 } + { $script:H = 12 } + { $script:H = 9 } + (Key Q 'q'))
    $script:Shown[6].To - $script:Shown[6].From + 1 | Should -Be $script:Shown[6].Of
    @($script:Shown | Select-Object -Skip 5 | ForEach-Object { $_.From }) | Should -Be 6, 1, 6, 6
    $script:H = 9; Open-Page $Open (@(1..5 | ForEach-Object { Key DownArrow }) + { $script:H = 900 } + (Key DownArrow) + { $script:H = 9 } + (Key Q 'q'))
    $script:Shown[-1].From | Should -Be 6 -Because 'a key that moved nothing is not where the reader scrolled to'
  }
  It 'stays as far into a long line as it was' {
    $script:ClosedLogPath = Join-Path $TestDrive 'long-title.jsonl'; $title = (1..60 | ForEach-Object { 'w{0:d2}' -f $_ }) -join ' '
    [IO.File]::WriteAllLines($script:ClosedLogPath, [string[]]@(1..9 | ForEach-Object {
      @{ closedAt = $script:Clock.AddMinutes($_ - 60).ToString('o'); why = 'cleared'; name = "session-$_"; title = $title; sessionId = "$_" * 8 + '-2222-4333-8444-555555555555'; cwd = 'C:\work' } | ConvertTo-Json -Compress }))
    $script:W = 41; $script:H = 9; $down = 1..60 | ForEach-Object { Key DownArrow }
    Open-Page { Show-Closed } ($down + (Key Q 'q'))
    $n = [array]::FindIndex([object[]]$script:Shown.ToArray(), [Predicate[object]] { param($p) $p.Lines[0] -match '^ +w4' }); $n | Should -BeGreaterThan 0 -Because 'the end of a long title can be scrolled to'
    $word = $script:Shown[$n].Lines[0].Trim().Substring(0, 3)
    foreach ($w in 81, 66, 121, 51) {
      $script:W = 41; $script:To = $w; Open-Page { Show-Closed } (@($down | Select-Object -First $n) + { $script:W = $script:To } + (Key Q 'q'))
      $script:Shown[-1].W | Should -Be $w; $script:Shown[-1].Lines[0] | Should -Match $word -Because "at $w columns"
    }
  }
  It 'takes the light colors at once when the terminal''s answer comes while it is open' {
    $script:Color = $true; $script:Palette = $script:DarkPalette; $script:BoundParams = @{}; $script:W = 100; $script:H = 24
    Open-Page { Show-Help } @((Key DownArrow), { Set-Theme 'light' }, (Key Q 'q'))
    $page = { param($p) @($p.Raw | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.Text } }) -join "`n" }
    $dark = & $page $script:Shown[1]; $light = & $page $script:Shown[-1]
    $dark.Contains("$([char]27)[31mwaiting") | Should -BeTrue
    $light.Contains("$($script:LightPalette.red)waiting") | Should -BeTrue
    $light.Contains("$([char]27)[31mwaiting") | Should -BeFalse
    Strip-Ansi $light | Should -BeExactly (Strip-Ansi $dark) -Because 'the reader stays where they were'
  }
}

Describe 'the bottom line in a narrow window' {
  BeforeEach { Initialize-Frame; $script:Color = $false }
  It 'drops whole hints from the table''s, the arrows before the peer ID key and the keep window, and q quit last' {
    $line = { param([int]$w) $script:FixedSize = @{ W = $w; H = 40 }; $f = (Build-Footer).Line; $script:FixedSize = $null; (Limit-Cells (Strip-Ansi $f) ($w - 1)).TrimEnd() }
    $of = { param([int]$w) (& $line $w).Trim() -split ' {3}' }
    $all = & $of 400; $all.Count | Should -BeGreaterOrEqual 16
    $long = (& $line 400).Length; @(& $of ($long + 1)).Count | Should -Be $all.Count -Because 'they all fit'; @(& $of $long).Count | Should -Be ($all.Count - 1)
    foreach ($w in (10..70) + (75..180 | Where-Object { $_ % 5 -eq 0 })) {
      $got = @(& $of $w)
      @($got | Where-Object { $all -notcontains $_ }) | Should -BeNullOrEmpty -Because "at $w columns: $($got -join ' | ')"
      $got[-1] | Should -BeExactly 'q quit' -Because "at $w columns"
      if ($got -contains '↑↓ select') { foreach ($k in 'p peer ID', '+/- keep 15m') { $got | Should -Contain $k -Because "at $w columns: $($got -join ' | ')" } }
    }
  }
  It 'drops whole hints from a peek''s, the copying keys first and the way out never (<Case>)' -ForEach @(
    @{ Case = 'fits'; Agent = ''; H = 900; Top = 0; Way = 'esc/enter close' }, @{ Case = 'scrolled'; Agent = ''; H = 12; Top = 9; Way = 'esc close' }, @{ Case = 'a job''s'; Agent = 'job'; H = 900; Top = 0; Way = 'esc close' }
  ) {
    $r = if ($Agent) { New-Job } else { New-Session '' }; $rows = if ($Agent) { @((New-Session ''), $r) } else { @($r) }
    $of = { param([int]$w) (Limit-Cells (Draw $rows (Peek-View $r $Top) $w $H).Footer ($w - 1)).Trim() -split ' {3}' -replace '^lines \d+–\d+ of \d+$', 'lines' }
    $all = @(& $of 400); $all.Count | Should -BeGreaterOrEqual 6
    foreach ($w in 12, 14, 17, 18, 30, 40, 50, 60, 70, 80, 90, 100, 110, 130) {
      $got = @(& $of $w); $out = if ($w -lt 18) { 'esc close' } else { $Way }   # the longer one takes 17 cells
      @($got | Where-Object { $_ -cne 'esc close' -and $all -cnotcontains $_ }) | Should -BeNullOrEmpty -Because "at $w columns: $($got -join ' | ')"
      $got | Should -Contain $out -Because "at $w columns"
      if (@($got -match '^(p peer|t path|y |n |d |t/y/n)').Count) { ($got -join ' ') | Should -Match '↑↓/wheel other row' -Because "at $w columns the arrows come before the copying keys" }
    }
  }
  It 'has the way out of a peek whole at 80 columns, past line 100 of it' {
    $r = New-Session ''; $r._Jobs = @(1..90 | ForEach-Object { @{ Pid = 4000 + $_; Since = $script:Clock.AddMinutes(-$_); Label = "sleep $_"; Now = ''; Cpu = $null } })
    $p = Draw @($r) (Peek-View $r 500) 80 30
    $foot = (Limit-Cells $p.Footer 79).TrimEnd()
    $foot | Should -Match '^  lines \d{2,3}–\d{3} of \d{3} '
    $foot | Should -Match ' esc close( |$)'; $foot | Should -Match 'PgUp/PgDn/wheel scroll'
  }
}

Describe 'the selected row in a short window' {
  BeforeEach { Initialize-Frame; $script:Color = $false; Set-Variable -Scope Script -Name WrapLines -Value 6 }
  It 'shows, whichever it is, in a window of 100 by <H>' -ForEach @(4..14 | ForEach-Object { @{ H = $_ } }) {
    $rows = @(foreach ($n in 'first', 'middle', 'last-one') { $r = New-Session ''; $r.NAME = $n; $r._SessionId = $n; $r._Src = $null; $r.TITLE = ('a title of many words ' * 7).Trim(); $r })
    foreach ($r in $rows + $rows[1] + $rows[0]) {
      $v = New-View; $v.SelectedId = $r._SessionId
      $p = Draw $rows $v 100 $H; $lines = Show-In $p.Lines 100 $H
      @($lines | Where-Object { $_.StartsWith($r.NAME) }).Count | Should -Be 1 -Because "$($r.NAME) is selected: $($lines -join ' / ')"
      $at = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l.StartsWith($r.NAME) })
      $p.Ids[$p.BodyMap[$at - $p.BodyY0]] | Should -Be $r._SessionId -Because 'a click there means this row'
    }
  }
}
