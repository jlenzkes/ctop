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
  $script:PriceFrom = 'the built-in table, read 22 Dec 2026'; $script:CtopVersion = '2026.12.23.5'; $HighlightModel = 'fable|mythos'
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
  function Open-Page([scriptblock]$open, [object[]]$inputs) {
    $script:Shown = [Collections.Generic.List[object]]::new(); $script:Typed = [Collections.Generic.Queue[object]]::new(); foreach ($i in $inputs) { $script:Typed.Enqueue($i) }
    Mock Get-WindowWidth { $script:W }; Mock Get-WindowHeight { $script:H }; Mock Clear-PendingInput { }; Mock Clear-Screen { }; Mock Start-Sleep { }
    Mock Next-Input { if (-not $script:Typed.Count) { throw 'the page read past its input: it is still open' }; $x = $script:Typed.Dequeue(); if ($x -is [scriptblock]) { . $x; $null } else { $x } }
    Mock Write-Frame {
      $foot = (Strip-Ansi (Limit-Cells $Footer ($script:W - 1))).TrimEnd(); $m = [regex]::Match($Footer, 'lines (\d+)-(\d+) of (\d+)')
      $script:Shown.Add(@{ Raw = @($lines); Lines = @(Show-In $lines $script:W $script:H); Foot = $foot; From = [int]$m.Groups[1].Value; To = [int]$m.Groups[2].Value; Of = [int]$m.Groups[3].Value; W = $script:W; H = $script:H })
    }
    & $open
  }
  # a page read from its first line to its last with PgDn: every line shown, once
  function Read-Page([scriptblock]$open, [int]$w, [int]$h) {
    $script:W = $w; $script:H = $h
    Open-Page $open (@(1..900 | ForEach-Object { Key PageDown }) + (Key Q 'q'))
    $next = 1; foreach ($p in $script:Shown) { $p.Lines | Select-Object -Skip ([math]::Max(0, $next - $p.From)); $next = $p.From + $p.Lines.Count }
  }
  function Set-Clock { Mock Get-Date { $script:Clock } }
}
AfterAll { $script:FixedSize = $null; $script:Color = $false }

Describe 'the bottom line in a narrow window' {
  BeforeEach { Initialize-Frame; $script:Color = $false }
  It 'drops whole hints from the table''s, the copying keys before what the arrows do, and q quit last' {
    $line = { param([int]$w) $script:FixedSize = @{ W = $w; H = 40 }; $f = Build-Footer; $script:FixedSize = $null; (Limit-Cells (Strip-Ansi $f) ($w - 1)).TrimEnd() }
    $of = { param([int]$w) (& $line $w).Trim() -split ' {3}' }
    $all = & $of 400; $all.Count | Should -BeGreaterOrEqual 16
    $long = (& $line 400).Length; @(& $of ($long + 1)).Count | Should -Be $all.Count -Because 'they all fit'; @(& $of $long).Count | Should -Be ($all.Count - 1)
    foreach ($w in (10..70) + (75..180 | Where-Object { $_ % 5 -eq 0 })) {
      $got = @(& $of $w)
      @($got | Where-Object { $all -notcontains $_ }) | Should -BeNullOrEmpty -Because "at $w columns: $($got -join ' | ')"
      $got[-1] | Should -BeExactly 'q quit' -Because "at $w columns"
      if (@($got -match '^(p peer|t/y/n/d)').Count) { $got | Should -Contain '↑↓ select' -Because "at $w columns: $($got -join ' | ')" }
    }
  }
  It 'drops whole hints from a peek''s, the copying keys first and the way out never (<Case>)' -ForEach @(
    @{ Case = 'fits'; Agent = ''; H = 900; Top = 0; Way = 'esc/enter close' }, @{ Case = 'scrolled'; Agent = ''; H = 12; Top = 9; Way = 'esc close' }, @{ Case = 'a job''s'; Agent = 'job'; H = 900; Top = 0; Way = 'esc close' }
  ) {
    $r = if ($Agent) { New-Job } else { New-Session '' }; $rows = if ($Agent) { @((New-Session ''), $r) } else { @($r) }
    $of = { param([int]$w) (Limit-Cells (Draw $rows (Peek-View $r $Top) $w $H).Footer ($w - 1)).Trim() -split ' {3}' -replace '^lines \d+–\d+ of \d+$', 'lines' }
    $all = @(& $of 400); $all.Count | Should -BeGreaterOrEqual 6
    foreach ($w in 18, 30, 40, 50, 60, 70, 80, 90, 100, 110, 130) {
      $got = @(& $of $w)
      @($got | Where-Object { $all -cnotcontains $_ }) | Should -BeNullOrEmpty -Because "at $w columns: $($got -join ' | ')"
      $got | Should -Contain $Way -Because "at $w columns"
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
  It 'shows, whichever it is, in a window of 100 by <H>' -ForEach @(7..14 | ForEach-Object { @{ H = $_ } }) {
    $rows = @(foreach ($n in 'first', 'middle', 'last-one') { $r = New-Session ''; $r.NAME = $n; $r._SessionId = $n; $r._Src = $null; $r.TITLE = ('a title of many words ' * 7).Trim(); $r })
    foreach ($r in $rows + $rows[1] + $rows[0]) {
      $v = New-View; $v.SelectedId = $r._SessionId
      $lines = Show-In (Draw $rows $v 100 $H).Lines 100 $H
      @($lines | Select-Object -Skip 5 | Where-Object { $_.StartsWith($r.NAME) }).Count | Should -Be 1 -Because "$($r.NAME) is selected: $($lines -join ' / ')"
    }
  }
}
