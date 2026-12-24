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
  function Peek-View($r, [int]$top = 0, [bool]$mouse = $true) { $v = New-View; $v.SelectedId = $v.PeekId = $r._SessionId; $v.PeekTop = $top; $v.Mouse = $mouse; $v }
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
    Mock Get-WindowWidth { $script:W }; Mock Get-WindowHeight { $script:H }; Mock Clear-PendingInput { }; Mock Clear-Screen { }; Mock Start-Sleep { }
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
  # Sol's round 1 on PR #19: it kept the number of the line, which was other text once the lines above it were wrapped anew
  It 'stays at the text it was at when the window goes from <From> to <To> (<Case>)' -ForEach @(foreach ($c in 'a session''s', 'a long job''s') {
    foreach ($s in @(80, 24, 60, 24), @(60, 24, 80, 24), @(120, 16, 45, 16), @(60, 24, 60, 14), @(60, 14, 60, 24)) { @{ Case = $c; From = $s[0..1]; To = $s[2..3] } }
  }) {
    $r = New-Session ''; $rows = @($r)
    if ($Case -match 'job') { $r = New-Job; $r._JobRec.Full = (1..300 | ForEach-Object { 'w{0:d3}' -f $_ }) -join ' '; $rows = @($rows[0], $r) }
    $max = (Draw $rows (Peek-View $r) $From[0] $From[1]).PeekMax; $max | Should -BeGreaterThan 5; $tried = 0
    $whole = (Show-In (Draw $rows (Peek-View $r) $To[0] 900).Lines $To[0] 900) -join "`n"
    foreach ($top in @(1..$max) | Sort-Object { ($_ * 7) % $max }) {   # in no order, till four of them have a word to tell the place by
      if ($tried -eq 4) { break }
      $v = Peek-View $r $top; $p = Draw $rows $v $From[0] $From[1]; Sync-View $v $p
      $first = Show-In $p.Lines[1] $From[0] 900; $word = [regex]::Match($first, '[A-Za-z0-9][\w.:-]{3,}').Value
      if (-not $word -or [regex]::Matches($whole, "(?<![\w.:-])$([regex]::Escape($word))(?![\w.:-])").Count -ne 1) { continue }   # one word tells the place
      $tried++; $p = Draw $rows $v $To[0] $To[1]; $lines = Show-In $p.Lines $To[0] $To[1]
      $at = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l.Contains($word) })
      $at | Should -BeGreaterThan 0 -Because "'$first' was first in view, and now '$($lines[1])' is"
      if ($p.PeekTop -lt $p.PeekMax) { $at | Should -BeLessOrEqual 2 -Because "'$first' was first in view, and now '$($lines[1])' is" }   # its first character's line, or the word is cut there
    }
    $tried | Should -Be 4
  }
  It 'counts the lines it draws: PgDn and the wheel reach the last, and the packet gives its length' {
    $r = New-Session ''; $r._Act.Effort = $null   # (no THINKING line: it goes onto the line above where the window is short)
    $all = @((Draw @($r) (Peek-View $r) 80 900).Lines)
    $v = Peek-View $r; $p = Draw @($r) $v 80 24; $seen = [Collections.Generic.List[string]]::new(); foreach ($l in (Show-In $p.Lines 80 24)) { $seen.Add($l) }
    $p.PeekMax | Should -Be ($all.Count - 23)
    $script:W = 80; $script:H = 24; Mock Get-WindowHeight { $(if ($script:FixedSize) { $script:FixedSize.H } else { 24 }) }
    for ($n = 0; $n -lt 9; $n++) { $null = Apply-Key $v (Key PageDown) $p; $p = Draw @($r) $v 80 24; foreach ($l in (Show-In $p.Lines 80 24)) { $seen.Add($l) } }
    $p.Footer | Should -Match "lines \d+–$($all.Count) of $($all.Count) "
    foreach ($l in (Show-In $all 80 900)) { $seen.Contains($l) | Should -BeTrue -Because "'$l' can be scrolled to" }
  }
  It 'looks as it did in a window as wide as its text' {
    $r = New-Session 'cline'
    $lines = Show-In (Draw @($r) (Peek-View $r) 240 900).Lines 240 900
    $script:FixedSize = @{ W = 240; H = 900 }
    $want = @(foreach ($l in (Build-Peek $r)) { (Strip-Ansi $(if ($l -is [string]) { $l } else { $l.Text })).TrimEnd() })
    $script:FixedSize = $null; $lines | Should -Be $want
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
    $line = { param([int]$w) $script:FixedSize = @{ W = $w; H = 40 }; $f = Build-Footer; $script:FixedSize = $null; (Limit-Cells (Strip-Ansi $f) ($w - 1)).TrimEnd() }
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
