# What ctop shows while it starts, and what it reads for it: first the sessions, as Claude Code's own record gives
# them, then the live ones in full, then the ended ones and the other agents'.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'a start, layer by layer' {
  BeforeAll {
    Mock Get-GitInfo { @{} }
    $sid = 'l1'
    function Entry([string]$type, $content) { @{ type = $type; timestamp = '2026-12-23T12:00:00Z'; message = @{ role = $type; model = 'm'; id = [guid]::NewGuid().ToString(); content = $content; usage = @{ input_tokens = 5000; output_tokens = 10 } } } | ConvertTo-Json -Compress -Depth 6 }
    function Say([string]$text) { Entry 'assistant' @(@{ type = 'text'; text = $text }) }
    # a live session (this process) with a subagent at work, an ended session, and a Copilot chat
    function Reset-Start([string]$status = 'idle') {
      $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $script:ProjectsDir = $ProjectsDir = Join-Path $root 'projects'
      $t = Join-Path $ProjectsDir "-w/$sid.jsonl"; $a = Join-Path $ProjectsDir "-w/$sid/subagents/agent-a1.jsonl"
      New-Item -ItemType Directory -Force -Path (Split-Path $a) | Out-Null
      [IO.File]::WriteAllText($t, (Say 'all done') + "`n"); [IO.File]::WriteAllText($a, (Entry 'assistant' @(@{ type = 'tool_use'; id = 'c1'; name = 'Read'; input = @{ file_path = '/x' } })) + "`n")
      $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
      $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = $PID; cwd = '/w'; kind = 'interactive'; entrypoint = 'cli'; name = 'one'; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = $status })
      $gone = @{ Session = [pscustomobject]@{ sessionId = 'g1'; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'ended'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' }
      $script:Departed = @{ g1 = $gone }; $script:KeptGone = @($gone); $script:ShowGone = $script:ShowSubagents = $true; $script:ShowJobs = $false; $script:KeepMin = 15
      $script:CopilotRows = @(@{ Act = @{ SessionId = 'c1' }; GoneAt = $null; Written = Get-Date; Running = $true; Cwd = ''; File = [IO.FileInfo]'c1.json' }); $script:ClineRows = $script:CopilotCliRows = @()
      $script:GoneRows = @{}; $script:AgentRows = @{}; $script:History = @{}; $script:RosterAt = $script:HistoryAt = $script:GoneCheckedAt = $script:PollAt = $script:LastSave = Get-Date
      $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = [datetime]::MinValue; $script:HistoryFrom = [datetime]::MinValue
      $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
      $script:AgentFiles = @{}; $script:SidecarCache = @{}; $script:SpawnerCache = @{}; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}
      $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:LaunchedBy = @{}; $script:ShellOwner = @{}; $script:JobMap = @{}; $script:GoneBuildMs = 60000
      $script:Pricing = @(@{ Match = '^m$'; In = 1000; W5 = 0; W1h = 0; Read = 0; Out = 0 }); $script:PriceVer = 2; $script:ScanVer = 2
      $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:SortMode = 0; $script:RowCache = New-RowCache; $script:AutoWidth = @{}
      $script:ClinePending = $script:CopilotPending = $script:CopilotCliPending = 0; $script:RosterUnasked = $false; $script:Unsaved = @{}; $script:ProcTable = $script:ProcJob = $null
      $script:Poll = $script:PollFail = $null; $script:ReadOnly = $script:FeedOwner = $false; $script:Start = 'roster'; $script:LiveRead = @{}; $script:LiveBuildMs = 2000; $script:Launched = $null
    }
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = 'c1'; _Agent = 'copilot'; NAME = 'chat'; STATE = 'idle'; _Gone = $null; _Parent = $null } }
    Mock Read-Roster { }; Mock Start-RosterPoll { }; Mock Read-ProcPoll { }; Mock Start-ProcPoll { $script:ProcTable = @() }; Mock Write-SwallowedErrors { }; Mock Save-ScanCache { }; Mock Load-ScanCache { }
    Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }; Mock Update-CodeFocus { }; Mock Render-Table { $script:Shown = $rows; Get-EmptyTable }; Mock Build-Footer { @{ Line = ''; Items = @() } }
    $other = (Get-Process | Where-Object { $_.Id -gt 0 -and $_.Id -ne $PID } | Select-Object -First 1).Id
    function Add-Session([string]$id, $procId = $null) {
      $t = Join-Path $ProjectsDir "-w/$id.jsonl"; [IO.File]::WriteAllText($t, (Say 'done too') + "`n"); $script:TranscriptIndex[$id] = Get-Item -LiteralPath $t
      $script:Roster += [pscustomobject]@{ sessionId = $id; pid = $procId; cwd = '/w'; kind = 'interactive'; entrypoint = 'cli'; name = $id; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = 'idle' }
    }
    # $n subagents of a session that stopped long ago: not listed, but what they cost counts
    function Add-Agents([string]$id, [int]$n) {
      $dir = Join-Path $ProjectsDir "-w/$id/subagents"; New-Item -ItemType Directory -Force -Path $dir | Out-Null
      foreach ($k in 1..$n) {
        $f = Join-Path $dir "agent-b$k.jsonl"; [IO.File]::WriteAllText($f, (Say 'found it') + "`n"); [IO.File]::SetLastWriteTime($f, (Get-Date).AddHours(-3))
        [IO.File]::WriteAllText((Join-Path $dir "agent-b$k.meta.json"), '{"agentType":"Explore","description":"look","finished":true}')
      }
    }
    function Tree-Cell([string]$id) { $r = $script:Shown | Where-Object { $_._SessionId -eq $id }; (Strip-Ansi (Format-Row @([pscustomobject]@{ Name = 'COST'; Fixed = 7; Width = 7; Align = 'R' }) $r '  ' 2)[1]).Trim() }
    function Loading($packet) { if ((Title $packet) -match '\d   (loading.*?)  ') { $Matches[1] } else { '-' } }
    function Ids($packet) { @($packet.Ids | ForEach-Object { $_ -replace '^sub:.*(agent-\w+)\.jsonl$', '$1' } | Sort-Object) }
    function Title($packet) { [string]$packet.Lines[0].Text }
    function Told([string]$id) { $r = $script:Shown | Where-Object { $_._SessionId -eq $id }; if (-not $r) { 'absent' } elseif ($r.COST -eq '…') { 'listed' } else { 'read' } }
  }
  BeforeEach { $script:FixedSize = @{ W = 200; H = 40 } }
  AfterEach { $script:FixedSize = $script:Start = $null; $script:ReadOnly = $true }

  It 'lists the sessions first, then shows them in full, then everything else' {
    Reset-Start; $view = New-View
    $p = Invoke-Frame $view; Ids $p | Should -Be @('l1'); $p.More | Should -BeTrue
    $p = Invoke-Frame $view; Ids $p | Should -Be @('agent-a1', 'l1'); $p.More | Should -BeTrue
    $p = Invoke-Frame $view; Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1'); $p.More | Should -BeFalse
    $p = Invoke-Frame $view; Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1'); $p.More | Should -BeFalse
  }
  # frames of 0.4 s every 0.25 s kept a processor core busy all the time (24 Dec 2026)
  It 'has a frame left alone twice as long as it took, but not while something is still to come' {
    Mock Update-CodeFocus { Start-Sleep -Milliseconds 30 }
    foreach ($known in $true, $false) {
      Reset-Start; $view = New-View; if ($known) { $script:ProcTable = @() }
      $rest = foreach ($n in 1..4) { $p = Invoke-Frame $view; if ($p.Rest) { ($p.Rest - $script:LastFrameMs) / [math]::Min(2000, $script:LastFrameMs) } else { "$($p.Starting)" } }   # (on a busy computer one took 2.1 s)
      $rest | Should -Be @('True', 'True', 1, 1) -Because "the processes known before the live sessions are read: $known"
    }
    # a longer keep window, whose ended sessions are built some at a time
    foreach ($n in 2..4) { $script:Departed["g$n"] = @{ Session = [pscustomobject]@{ sessionId = "g$n"; pid = $n; cwd = '/w'; kind = 'interactive'; name = 'ended'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-$n); Cleared = $false; Successor = '' } }; $script:GoneBuildMs = 0
    $rest = foreach ($n in 1..4) { $p = Invoke-Frame $view; [bool]$p.Rest }; $rest | Should -Be @($false, $false, $true, $true)
    # a computer that sleeps during a frame: Windows counts that time in what the frame took
    Mock Update-CodeFocus { Start-Sleep -Milliseconds 2300 }
    $p = Invoke-Frame $view; $p.Rest - $script:LastFrameMs | Should -Be 2000
  }
  # with no saved scans every transcript is read from its beginning: over a minute for nine sessions of 1.4 GB (23 Dec 2026)
  It 'fills the sessions in as they are read, where that takes long, and the rest only then' {
    Reset-Start; Add-Session 'l2'; Add-Session 'l3'; $script:LiveBuildMs = 0; $view = New-View
    $read = foreach ($n in 1..5) { $p = Invoke-Frame $view; "$(@($script:Shown | Where-Object { $_.COST -ne '…' -and -not $_._Parent -and $_._SessionId -like 'l*' }).Count) $($p.More) $($p.Ids -contains 'g1')" }
    $read | Should -Be @('0 True False', '1 True False', '2 True False', '3 True False', '3 False True')
  }
  # 17 of 48 s passed before the first of eleven was there (24 Dec 2026): it was the longest one, with all its subagents
  It 'reads the sessions with the least left to read first' {
    Reset-Start; foreach ($n in 2..4) { Add-Session "l$n" }; $script:LiveBuildMs = 0
    foreach ($x in @('l1', 40), @('l2', 20), @('l3', 1), @('l4', 30)) { [IO.File]::WriteAllText($script:TranscriptIndex[$x[0]].FullName, ((Say 'done') + "`n") * $x[1]) }
    $null = Update-Scan (Find-Transcript 'l1') 'l1'; $script:ScanVerified = @{}   # as a run before left it
    $view = New-View; $null = Invoke-Frame $view; $had = @()
    $order = foreach ($n in 1..4) { $null = Invoke-Frame $view; $new = @('l1', 'l2', 'l3', 'l4' | Where-Object { (Told $_) -eq 'read' -and $had -notcontains $_ }); $had += $new; "$new" }
    $order | Should -Be @('l1', 'l3', 'l2', 'l4')
  }
  It 'reads what the subagents cost after the details, a file a frame where that takes long, and shows no part of it' {
    Reset-Start; Add-Session 'l2'; Add-Agents 'l1' 2; Add-Agents 'l2' 1; $script:LiveBuildMs = 0; $view = New-View
    $null = Invoke-Frame $view; $null = Invoke-Frame $view
    $seen = foreach ($n in 1..4) { $p = Invoke-Frame $view; "$(Tree-Cell 'l1') $(Tree-Cell 'l2') $(Loading $p)" }
    $seen | Should -Be @('Σ… Σ… loading other sessions', "Σ… Σ… loading subagents' costs: 2 of 4", "Σ`$20.00 Σ… loading subagents' costs: 3 of 4", 'Σ$20.00 Σ$10.00 -')
  }
  It 'has what the subagents cost with the details where a run before saved it' {
    Reset-Start; Add-Agents 'l1' 3; $script:LiveBuildMs = 0; $view = New-View
    foreach ($f in Get-ChildItem (Join-Path $ProjectsDir '-w/l1/subagents') -Filter *.jsonl) { $null = Update-Scan $f "sub:$($f.FullName)" }; $script:ScanVerified = @{}
    $null = Invoke-Frame $view; $null = Invoke-Frame $view; Tree-Cell 'l1' | Should -Be 'Σ$25.00'
  }
  It 'gives an ended session the whole cost of its subagents in the frame that adds it' {   # its row is built once, and kept
    Reset-Start; Add-Agents 'g1' 3; $t = Join-Path $ProjectsDir '-w/g1.jsonl'; [IO.File]::WriteAllText($t, (Say 'bye') + "`n"); $script:TranscriptIndex['g1'] = Get-Item -LiteralPath $t
    $script:LiveBuildMs = 0; $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view }; $p.Ids | Should -Contain 'g1'; Tree-Cell 'g1' | Should -Be 'Σ$20.00'
  }
  It 'reads all that the subagents cost at once in a snapshot, and once the start is over' {
    Reset-Start; Add-Agents 'l1' 3; $script:LiveBuildMs = 0; $script:Start = $null; $null = Build-Rows; $r = @(Build-Rows)[0]
    $r._AgentsLeft | Should -Be 0; [math]::Round($r._AgentCost, 2) | Should -Be 20
  }
  It 'takes the cost of a launched session it has not read yet for not known, not for $0.00' {
    Reset-Start; Add-Session 'l2' $other; $script:LaunchedBy = @{ $other = @{ SessPid = $PID; JobPid = 1; Label = 'x' } }; $script:LiveBuildMs = 0; $view = New-View
    $null = Invoke-Frame $view; $null = Invoke-Frame $view; $r = $script:Shown | Where-Object { $_._SessionId -eq 'l1' }
    $r.COST | Should -Not -Be '…'; $r._LaunchN, $r._LaunchUnk, (Get-TreeMore $r) | Should -Be @(1, 1, '+')
    $null = Invoke-Frame $view; $r = $script:Shown | Where-Object { $_._SessionId -eq 'l1' }
    $r._LaunchN, $r._LaunchUnk, (Get-TreeMore $r) | Should -Be @(1, 0, ''); $r._LaunchCost | Should -BeGreaterThan 0
  }
  It 'has the log keep who launched a session, for the next ctop' {
    Reset-Start; Add-Session 'l2' $other; $script:LaunchedBy = @{ $other = @{ SessPid = $PID; JobPid = 1; Label = 'x' } }; $script:LoggedLaunches = @{}
    $script:ClosedLogPath = Join-Path $TestDrive 'launch.jsonl'; $view = New-View
    try { foreach ($n in 1..3) { $null = Invoke-Frame $view }; @([IO.File]::ReadAllLines($script:ClosedLogPath) | ForEach-Object { $r = ConvertFrom-Json $_; "$($r.id) $($r.by)" }) | Should -Be @('l2 l1') }
    finally { $script:ClosedLogPath = $null; $script:LoggedLaunches = @{} }
  }
  It 'gives a session it has not read yet no total' {
    Reset-Start; Add-Session 'l2' $other; $script:LaunchedBy = @{ $PID = @{ SessPid = $other; JobPid = 1; Label = 'x' } }; $script:LiveBuildMs = 0; $view = New-View   # l2 launched l1
    $null = Invoke-Frame $view; $null = Invoke-Frame $view; $r = $script:Shown | Where-Object { $_._SessionId -eq 'l2' }
    $r.COST | Should -Be '…'; Test-TreeCost $r | Should -BeFalse
  }
  It 'opens no transcript for the list, and marks what it has not read' {
    $script:Columns = @(foreach ($n in 'NAME', 'TITLE', 'KIND', 'VIA', 'STATE', 'PID', 'AGE', 'IDLE', 'CACHE', 'RECACHE', 'TURN', 'CTX', 'CMP', 'MODEL', 'BRANCH', 'COST', 'RATE', 'ACTIVITY', 'LAST ACTION', 'CWD') { @{ Name = $n } }); $HighlightModel = 'opus'
    Reset-Start; Mock Open-Shared { throw 'a file was opened' }; Mock Get-LastAction { throw 'a transcript was read' } -ParameterFilter { $file }
    $script:Start = 'list'; $r = @(Build-Rows); $r.Count | Should -Be 1
    $r[0].NAME, $r[0].STATE, $r[0].PID, $r[0].VIA | Should -Be @('one', 'idle', $PID, 'cli')
    $r[0].AGE | Should -Match '^\d+m\d\ds$'; $r[0].IDLE | Should -Match '^\d+s$'
    foreach ($c in $script:Columns.Name) { Cell-Color $c $r[0] | Should -BeIn '', 'dim', 'spark' -Because "$c has nothing to warn of" }
    foreach ($c in 'TITLE', 'COST', 'RATE', 'CTX', 'CMP', 'MODEL', 'TURNS', 'TOOLS', 'LAST ACTION', 'CACHE', 'RECACHE', 'BRANCH', 'CWD') { $r[0].$c | Should -Be '…' -Because $c }
  }
  It 'gives a session the state Claude Code records: <Status> <For> is <Want>' -ForEach @(
    @{ Status = 'idle'; For = $null; Want = 'idle' }, @{ Status = 'busy'; For = $null; Want = 'busy' }
    @{ Status = 'busy'; For = 'permission'; Want = 'waiting: permission' }, @{ Status = ''; For = $null; Want = '…' }
  ) {
    Reset-Start $Status; if ($For) { $script:Roster[0] | Add-Member -NotePropertyName waitingFor -NotePropertyValue $For }
    $script:Start = 'list'; @(Build-Rows)[0].STATE | Should -Be $Want
  }
  It 'counts a busy session as working, and says beside the clock what is still to come' {
    Reset-Start 'busy'; $view = New-View
    Title (Invoke-Frame $view) | Should -Match '^  ctop  \d\d:\d\d:\d\d   loading details: 0 of 1 session  +1 session  ·  1 working  ·  0 idle  $'
    Title (Invoke-Frame $view) | Should -Match '^  ctop  \d\d:\d\d:\d\d   loading other sessions  +1 session '
    Title (Invoke-Frame $view) | Should -Match '^  ctop  \d\d:\d\d:\d\d  +2 sessions  ·  '   # the other one a Copilot chat
  }
  It 'counts up as the details are read, then the ended sessions' {
    Reset-Start; Add-Session 'l2'; Add-Session 'l3'; foreach ($n in 2, 3) { $script:Departed["g$n"] = @{ Session = [pscustomobject]@{ sessionId = "g$n"; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'x'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' } }
    $script:LiveBuildMs = 0; $view = New-View
    $said = foreach ($n in 1..7) { if ((Title (Invoke-Frame $view)) -match '\d   (loading.*?)  ') { $Matches[1] } else { '-' } }
    $said | Should -Be @('loading details: 0 of 3 sessions', 'loading details: 1 of 3 sessions', 'loading details: 2 of 3 sessions', 'loading other sessions', 'loading ended sessions: 1 of 3', 'loading ended sessions: 2 of 3', '-')
  }
  # how many of another agent's files hold an ended session is known once they are read: a total before that is too low
  It 'gives no total of the ended sessions while files of another agent are still to be read' {
    Mock Update-CopilotRoster { if ($script:CopilotPending) { $script:CopilotPending-- } }
    Reset-Start; foreach ($n in 2, 3, 4) { $script:Departed["g$n"] = @{ Session = [pscustomobject]@{ sessionId = "g$n"; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'x'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' } }
    $script:CopilotPending = 3; $script:LiveBuildMs = 0; $view = New-View
    $said = foreach ($n in 1..6) { $p = Invoke-Frame $view; "$([bool]$script:CopilotPending) $(if ((Title $p) -match '\d   (loading.*?)  ') { $Matches[1] } else { '-' })" }
    @($said | Where-Object { $_ -match '^True .* of [2-9]' }) | Should -BeNullOrEmpty; $said | Should -Contain 'True loading other sessions'; @($said | Where-Object { $_ -match '^False .*ended sessions: \d of 4' }) | Should -Not -BeNullOrEmpty
    "$said" | Should -Match ' -$'
  }
  It 'counts the ended sessions of every agent, as the title does at its right' {
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = $e.Act.SessionId; _Agent = 'copilot'; NAME = 'chat'; STATE = 'gone 2m'; _Gone = $e.GoneAt; _Parent = $null; IDLE = ''; ACTIVITY = ''; _Copilot = $e; _Dirty = $true } }; Mock Get-ActSignature { '' }
    Reset-Start; $script:Departed['g2'] = @{ Session = [pscustomobject]@{ sessionId = 'g2'; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'x'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' }
    $script:CopilotRows = @(foreach ($n in 1..3) { @{ Act = @{ SessionId = "e$n" }; GoneAt = (Get-Date).AddMinutes(-2); Written = Get-Date; Running = $false; Cwd = ''; File = [IO.FileInfo]"e$n.json" } })
    $script:LiveBuildMs = 0; $view = New-View; foreach ($n in 1, 2) { $null = Invoke-Frame $view }
    Title (Invoke-Frame $view) | Should -Match 'loading ended sessions: 2 of 5 .* 2 gone  $'
    Title (Invoke-Frame $view) | Should -Match 'loading ended sessions: 4 of 5 .* 4 gone  $'
  }
  It 'says only that it loads where the window has no room for more, and drops a count after that (<W> wide)' -ForEach @(
    @{ W = 96; Want = '  ctop  T   loading details: 0 of 1 session 1 session · 1 working · 0 idle · 1 subagent ' }
    @{ W = 95; Want = '  ctop  T   loading…                       1 session · 1 working · 0 idle · 1 subagent ' }
    @{ W = 73; Want = '  ctop  T   loading… 1 session · 1 working · 0 idle · 1 subagent ' }
    @{ W = 60; Want = '  ctop  T   loading… 1 session · 1 working · 0 idle ' }
    @{ W = 59; Want = '  ctop  T   loading…         1 session · 1 working ' }
    @{ W = 50; Want = '  ctop  T   loading…            1 session ' }
    @{ W = 72; Want = '  ctop  T   loading…             1 session · 1 working · 0 idle ' }
  ) {
    Reset-Start 'busy'; $script:FixedSize = @{ W = $W; H = 40 }; $script:Start = 'list'; $l1 = @(Build-Rows)[0]
    $p = Format-Frame (New-View) @($l1, [pscustomobject]@{ _SessionId = 'sub:x'; _Parent = 'l1'; _Agent = 'claude'; NAME = 'a'; STATE = 'working' }) $null
    (Title $p) -replace '\d\d:\d\d:\d\d', 'T' | Should -BeExactly $Want
  }
  It 'reads the saved scans before the first transcript, and polls the other agents last' {
    Reset-Start; $view = New-View
    $null = Invoke-Frame $view; Should -Invoke Load-ScanCache -Times 0 -Exactly; $script:FeedOwner | Should -BeFalse -Because 'what was not loaded must not be saved over'
    $null = Invoke-Frame $view; Should -Invoke Load-ScanCache -Times 1 -Exactly; $script:FeedOwner | Should -BeTrue; Should -Invoke Update-CopilotRoster -Times 0 -Exactly
    $null = Invoke-Frame $view; Should -Invoke Load-ScanCache -Times 1 -Exactly; Should -Invoke Update-CopilotRoster -Times 1 -Exactly
  }
  It 'shows everything at once where no Claude Code session runs' {
    Reset-Start; $script:Roster = @()
    $p = Invoke-Frame (New-View); Ids $p | Should -Be @('c1', 'g1'); $p.More | Should -BeFalse; Should -Invoke Load-ScanCache -Times 1 -Exactly
  }
  It 'keeps the first row selected while more rows come in above it, until a key has chosen one' {
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = 'c1'; _Agent = 'copilot'; NAME = 'chat'; STATE = 'waiting'; _Gone = $null; _Parent = $null } }
    Reset-Start; $view = New-View
    foreach ($want in 'l1', 'l1', 'c1') { $p = Invoke-Frame $view; Sync-View $view $p; $view.SelectedId | Should -Be $want }
    Reset-Start; $view = New-View; Sync-View $view (Invoke-Frame $view); $view.Rev = 1   # a key
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; Sync-View $view $p; $view.SelectedId | Should -Be 'l1' }
  }
  # claude's first answer comes seconds after the registry's list, and can name sessions that the registry did not
  It 'takes one that claude adds before frame <At> by name first and reads it in the next, and hides nothing shown before' -ForEach @(2..5 | ForEach-Object { @{ At = $_ } }) {
    Reset-Start; $script:RosterUnasked = $true; $view = New-View; $all = $false
    foreach ($n in 1..($At + 1)) {
      if ($n -eq $At) { $script:RosterUnasked = $false; Add-Session 'l2' }
      $p = Invoke-Frame $view; Told 'l2' | Should -Be $(if ($n -lt $At) { 'absent' } elseif ($n -eq $At) { 'listed' } else { 'read' }) -Because "frame $n"
      if ($all) { @('c1', 'g1' | Where-Object { $p.Ids -notcontains $_ }) | Should -BeNullOrEmpty -Because "frame $n had them" }; $all = $p.Ids -contains 'g1'
      if ($n -le $At) { Title $p | Should -Match 'loading (details|other)' -Because "frame $n" }
    }
    $p = Invoke-Frame $view; Title $p | Should -Not -Match 'loading'; $p.More | Should -BeFalse; Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1', 'l2')
  }
  It 'shows the rest while claude has not answered yet, says that it is not all, and asks for no frame that has nothing to add' {
    Reset-Start; $was = $script:Roster; $script:Roster = @(); $script:RosterAt = $null; $view = New-View
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; Ids $p | Should -Be @('c1', 'g1'); Title $p | Should -Match 'loading other sessions'; $p.More | Should -BeFalse }
    $script:Roster = $was; $script:RosterAt = Get-Date
    $p = Invoke-Frame $view; Told 'l1' | Should -Be 'listed'; $p.More | Should -BeTrue; Title $p | Should -Match 'loading details: 1 of 2 sessions'
    $p = Invoke-Frame $view; Told 'l1' | Should -Be 'read'; $p.More | Should -BeFalse; Title $p | Should -Not -Match 'loading'
  }
  It 'takes as long over the ended ones as over the live ones: a start waits for them, a frame later on does not' {
    Reset-Start; foreach ($n in 2..4) { $script:Departed["g$n"] = @{ Session = [pscustomobject]@{ sessionId = "g$n"; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'x'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' } }
    $script:GoneBuildMs = 0; $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view }
    Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'g2', 'g3', 'g4', 'l1'); Title $p | Should -Not -Match 'loading'
  }
  # Copilot CLI's ended sessions came one a frame, 2 to 3 s each on a busy machine, while Claude's came many
  It 'takes as long over the other agents'' files too, and gives them their own short time once it is over' {
    Reset-Start; $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view }
    Title $p | Should -Not -Match 'loading'; $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = [datetime]::MinValue; $null = Invoke-Frame $view
    foreach ($poll in 'Update-ClineRoster', 'Update-CopilotRoster', 'Update-CopilotCliRoster') {
      Should -Invoke $poll -Times 2 -Exactly; Should -Invoke $poll -Times 1 -Exactly -ParameterFilter { $PesterBoundParameters['budgetMs'] -eq 2000 }
    }
  }
  It 'does not speak of other sessions where there is none yet' {
    Reset-Start; $script:Roster = $script:CopilotRows = @(); $script:RosterAt = $null; Title (Invoke-Frame (New-View)) | Should -Match '^  ctop  \d\d:\d\d:\d\d   loading sessions  +0 sessions '
  }
  It 'waits for the first look at the processes, which background jobs come from, and takes one that finds none' {
    Mock Start-ProcPoll { }; Reset-Start; $view = New-View; foreach ($n in 1..4) { $p = Invoke-Frame $view }
    Title $p | Should -Match 'loading other sessions'; $p.More | Should -BeFalse
    Set-ProcTable @(); Title (Invoke-Frame $view) | Should -Not -Match 'loading'
  }
  # the processes were looked at after a good answer of claude's only, so a start that waits for them never ended without one
  It 'looks at the processes though claude has failed, and ends (<Case>)' -ForEach @(@{ Case = 'its sessions listed'; Listed = $true }, @{ Case = 'no session listed'; Listed = $false }) {
    Reset-Start; $script:RosterUnasked = $true; $script:PollFail = 'exit 1'; if (-not $Listed) { $script:Roster = @(); $script:RosterAt = $null }
    $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view; if ($n -lt 3 -and $Listed) { Should -Invoke Start-ProcPoll -Times 0 -Exactly -Because "frame $n shows sessions first" } }
    Title $p | Should -Not -Match 'loading'; Should -Invoke Start-ProcPoll -Times 1 -Exactly
  }
  It 'waits no longer once claude has failed: what else there is stands' {
    Reset-Start; $script:RosterUnasked = $true; $script:PollFail = 'exit 1'; $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view }
    Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1'); Title $p | Should -Not -Match 'loading'; $p.More | Should -BeFalse
  }
  It 'says that it is not all while <Of> are still to come' -ForEach @(
    @{ Of = 'ended sessions'; Says = 'loading ended sessions: '; Set = { foreach ($n in 2, 3) { $script:Departed["g$n"] = @{ Session = [pscustomobject]@{ sessionId = "g$n"; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'x'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' } } } }
    @{ Of = 'ended chats'; Says = 'loading ended sessions: '; Set = { $script:CopilotRows = @(foreach ($n in 1..3) { @{ Act = @{ SessionId = "e$n" }; GoneAt = (Get-Date).AddMinutes(-2); Written = Get-Date; Running = $false; Cwd = ''; File = [IO.FileInfo]"e$n.json" } }) } }
    @{ Of = 'files of another agent'; Says = 'loading other sessions'; Set = { $script:CopilotPending = 3 } }
  ) {
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = $e.Act.SessionId; _Agent = 'copilot'; NAME = 'chat'; STATE = 'gone 2m'; _Gone = $e.GoneAt; _Parent = $null; IDLE = ''; ACTIVITY = ''; _Copilot = $e; _Dirty = $true } }; Mock Get-ActSignature { '' }
    Mock Update-CopilotRoster { if ($script:CopilotPending) { $script:CopilotPending-- } }
    Reset-Start; $script:CopilotRows = @(); & $Set; $script:LiveBuildMs = 0; $view = New-View; $null = Invoke-Frame $view; $null = Invoke-Frame $view
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; Title $p | Should -Match $Says -Because "$n" }
    $p = Invoke-Frame $view; Title $p | Should -Not -Match 'loading'; $p.More | Should -BeFalse
  }
  # a peek, a copy and f act on what a row says: of one not read yet they said none, or gave a command that resumes nothing
  It 'reads the one you peek at before all others (<Case>)' -ForEach @(
    @{ Case = 'opened from the list'; First = $true; Peek = { 'l3' } }, @{ Case = 'the worker stopped'; First = $false; Peek = { 'l3' } }
    @{ Case = 'the worker stopped, a subagent''s'; First = $false; Peek = { 'sub:' + (Join-Path $ProjectsDir '-w/l3/subagents/agent-b1.jsonl') } }
  ) {
    Mock Build-Peek { "peek, unread: $([bool]$r._Unread)" }
    Reset-Start; Add-Session 'l2'; Add-Session 'l3'; $script:LiveBuildMs = 0; $view = New-View; if ($First) { $null = Invoke-Frame $view }
    $sub = Join-Path $ProjectsDir '-w/l3/subagents/agent-b1.jsonl'; New-Item -ItemType Directory -Force -Path (Split-Path $sub) | Out-Null; [IO.File]::WriteAllText($sub, (Entry 'assistant' @(@{ type = 'tool_use'; id = 'c1'; name = 'Read'; input = @{ file_path = '/x' } })) + "`n")
    $view.PeekId = $view.SelectedId = & $Peek; $view.Rev = 1
    $p = Invoke-Frame $view; $p.PeekId | Should -Be $view.PeekId; [string]$p.Lines[0] | Should -Be 'peek, unread: False'; Told 'l3' | Should -Be 'read'; Told 'l1' | Should -Be 'listed'; Told 'l2' | Should -Be 'listed'
    Should -Invoke Load-ScanCache -Times 1 -Exactly
  }
  It 'says over a cell that it is not read yet, and nothing of what it would hold' {
    Reset-Start; $null = Invoke-Frame (New-View); $r = $script:Shown[0]
    foreach ($c in 'TITLE', 'COST', 'RATE', 'CTX', 'CMP', 'MODEL', 'TURNS', 'TOOLS', 'LAST ACTION', 'CACHE', 'RECACHE', 'BRANCH', 'CWD') { (Get-HoverParts $r $c).Value | Should -Be 'not read yet' -Because $c }
    (Get-HoverParts $r 'STATE').Value | Should -Be 'idle'
  }
  It 'copies of a session only what it has read, which it reads first' {
    Mock Copy-Text { }; Reset-Start; Add-Session 'l2'
    $script:Roster += [pscustomobject]@{ sessionId = 'p1'; pid = $other; cwd = '/w'; kind = 'interactive'; entrypoint = 'sdk-cli'; name = 'run'; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = 'busy' }
    $script:Unsaved = @{ $other = @{ Id = 'p1'; Model = 'm'; Effort = ''; Title = 'x'; Stream = $null } }   # it saves nothing: there is nothing to resume
    $script:LiveBuildMs = 0; $view = New-View; $p = Invoke-Frame $view; $view.SelectedId = 'p1'; $view.Rev = 1; Invoke-CopyKey 'y' $p $view
    $p = Invoke-Frame $view; Told 'l1' | Should -Be 'listed'; $p.Copy.Id | Should -Be 'p1'; $p.Copy.Resume | Should -Be ''
    Reset-Start; $view = New-View; $view.SelectedId = 'l1'; $view.Rev = 1; (Invoke-Frame $view).Copy | Should -BeNullOrEmpty; (Invoke-Frame $view).Copy.Resume | Should -Be 'claude --resume l1'
  }
  It 'has loaded the saved scans before it reads one for a copy that waited as the worker stopped' {
    Mock Load-ScanCache { $script:ReadBefore = [bool]$script:LiveRead['l1'] }
    Reset-Start; $view = New-View; $view.CopyFor = $view.SelectedId = 'l1'; $view.Rev = 1; (Invoke-Frame $view).Copy.Id | Should -Be 'l1'; Should -Invoke Load-ScanCache -Times 1 -Exactly; $script:ReadBefore | Should -BeFalse
  }
  It 'has f wait until every session is read: a title not read yet can be the one that fits' {
    Reset-Start; Add-Session 'l2'; $script:LiveBuildMs = 0; $script:CodeFront = ''; $script:CodeWhy = 'none fits'; $view = New-View; $p = Invoke-Frame $view; $view.SelectedId = 'l1'; $view.Rev = 1; $view.FrontFor = 1
    $p = Invoke-Frame $view; Complete-Front $p $view; $view.FrontFor | Should -Be 1; $script:Flash | Should -Match 'f waits'
    $script:CodeFront = 'l2'; $p = Invoke-Frame $view; Complete-Front $p $view; $view.FrontFor | Should -BeNullOrEmpty; $view.SelectedId | Should -Be 'l2'
  }
  It 'has f wait for claude''s first answer, which can name the one that fits (<Case>)' -ForEach @(
    @{ Case = 'none did'; Before = ''; After = 'l2' }, @{ Case = 'one did, and now two do'; Before = 'l1'; After = '' }
  ) {
    Mock Update-CodeFocus { $script:CodeFront = $script:Fits; $script:CodeWhy = 'neither is taken' }
    Reset-Start; $script:RosterUnasked = $true; $script:CodeFront = ''; $script:Fits = $Before; $view = New-View; foreach ($n in 1..4) { $p = Invoke-Frame $view }
    $view.FrontFor = 0; Complete-Front $p $view; $view.FrontFor | Should -Be 0; $p.Front | Should -BeNullOrEmpty -Because 'no row is marked as the one VS Code shows till then'
    $script:RosterUnasked = $false; Add-Session 'l2'; $script:Fits = $After; $p = Invoke-Frame $view; Complete-Front $p $view; $view.FrontFor | Should -Be 0 -Because 'l2 is listed, not read'
    $p = Invoke-Frame $view; Complete-Front $p $view; $view.FrontFor | Should -BeNullOrEmpty; [string]$view.SelectedId | Should -Be $After
    $script:Flash | Should -Be $(if ($After) { '' } else { 'neither is taken' }) -Because 'it no longer waits'
  }
  It 'has f answer once claude has failed, and leaves another message alone' {
    Reset-Start; $script:RosterUnasked = $true; $script:PollFail = 'exit 1'; $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view }
    $script:CodeFront = 'l1'; $p = Invoke-Frame $view; $view.FrontFor = 0; Set-Flash 'copied'; Complete-Front $p $view; $view.SelectedId | Should -Be 'l1'; $script:Flash | Should -Be 'copied'
  }
  # whether a claude -p run saves a transcript, and so can be resumed, is in its command line
  It 'gives no resume command of a claude -p run without a transcript before the processes are read (<Case>)' -ForEach @(@{ Case = 'it saves none'; Saves = $false }, @{ Case = 'it has none yet'; Saves = $true }) {
    Mock Start-ProcPoll { }; Reset-Start
    $script:Roster += [pscustomobject]@{ sessionId = 'p1'; pid = $other; cwd = '/w'; kind = 'interactive'; entrypoint = 'sdk-cli'; name = 'run'; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = 'busy' }
    $view = New-View; $view.SelectedId = 'p1'; $view.Rev = 1; foreach ($n in 1..4) { $p = Invoke-Frame $view; $p.Copy | Should -BeNullOrEmpty -Because "frame $n" }
    Title $p | Should -Match 'loading details: 2 of 3 sessions'; $p.More | Should -BeFalse
    $view.PeekId = 'p1'; ((Invoke-Frame $view).Lines -join "`n") | Should -Not -Match 'claude --resume'; $view.PeekId = $null
    $view.SelectedId = 'l1'; (Invoke-Frame $view).Copy.Resume | Should -Be 'claude --resume l1' -Because 'it has a transcript'
    $script:ProcTable = @(); if (-not $Saves) { $script:Unsaved = @{ $other = @{ Id = 'p1'; Model = 'm'; Effort = ''; Title = 'x'; Stream = $null } } }
    $view.SelectedId = 'p1'; $p = Invoke-Frame $view; $p.Copy.Resume | Should -Be $(if ($Saves) { 'claude --resume p1' } else { '' }); Title $p | Should -Not -Match 'loading'
  }
  # while ctop starts, a row that is not in a frame is still to come: here an ended session's, as the worker stopped
  It 'keeps the cursor and an open peek for a row still to come, and lets go of one that never does' {
    Mock Build-Peek { 'peek of ' + $r._SessionId }
    Reset-Start; $view = New-View; $view.PeekId = $view.SelectedId = 'g1'; $view.Rev = 1
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; $p.Ids | Should -Not -Contain 'g1'; $p.PeekId, $p.SelectedId | Should -Be @('g1', 'g1'); Title $p | Should -Match 'loading'; Sync-View $view $p }
    $p = Invoke-Frame $view; $p.PeekId, $p.SelectedId | Should -Be @('g1', 'g1'); [string]$p.Lines[0] | Should -Be 'peek of g1'
    Reset-Start; $view = New-View; $view.PeekId = $view.SelectedId = 'none'; $view.Rev = 1
    foreach ($n in 1, 2) { (Invoke-Frame $view).PeekId | Should -Be 'none' }
    $p = Invoke-Frame $view; $p.PeekId | Should -BeNullOrEmpty; $p.SelectedId | Should -Be $p.Ids[0]; Title $p | Should -Not -Match 'loading'
  }
  # a frame without its row passed for one that fits, and the key was lost (Sol's round 1 on PR #24)
  It 'scrolls an open peek whose row is still to come by the page keys pressed meanwhile, once it is there' {
    Mock Build-Peek { foreach ($i in 0..99) { "line $i" } }; Reset-Start; $view = New-View; $view.PeekId = $view.SelectedId = 'g1'; $view.Rev = 1
    foreach ($n in 1, 2) {
      $p = Invoke-Frame $view; $p.Ids | Should -Not -Contain 'g1'; Sync-View $view $p
      if ($n -eq 1) { Apply-Key $view ([ConsoleKeyInfo]::new([char]0, 'PageDown', $false, $false, $false)) $p | Out-Null }
    }
    $p = Invoke-Frame $view; $p.Ids | Should -Contain 'g1'; $p.PeekPlace.Top | Should -Be ((Get-WindowHeight) - 2)
  }
  It 'keeps the peek at a job, not its launcher''s in its place, while ctop starts' {
    Mock Build-Peek { 'peek of ' + $r._SessionId }; Reset-Start; $view = New-View; $view.PeekId = $view.SelectedId = 'job|7|l1'; $view.Rev = 1
    (Invoke-Frame $view).PeekId | Should -Be 'job|7|l1'; (Invoke-Frame $view).PeekId | Should -Be 'l1' -Because 'the start is over, and the job is not there'
  }
  It 'keeps a copy waiting for a row still to come, and gives up one that never does' {
    Mock Copy-Text { $script:Copied = $text }; $script:Copied = ''; $script:Flash = ''
    Reset-Start; $view = New-View; $view.PendingCopies = @(@{ What = 'y'; Id = 'g1' }); $view.CopyFor = $view.SelectedId = 'g1'; $view.Rev = 1
    foreach ($n in 1, 2) { Complete-PendingCopies (Invoke-Frame $view) $view; @($view.PendingCopies).Count | Should -Be 1; $script:Flash | Should -Be '' }
    Complete-PendingCopies (Invoke-Frame $view) $view; @($view.PendingCopies).Count | Should -Be 0; $script:Copied | Should -Be 'claude --resume g1'
    Reset-Start; $view = New-View; $view.PendingCopies = @(@{ What = 'y'; Id = 'none' }); $view.CopyFor = 'none'; $view.Rev = 1
    foreach ($left in 1, 1, 0) { Complete-PendingCopies (Invoke-Frame $view) $view; @($view.PendingCopies).Count | Should -Be $left }; $script:Flash | Should -Match 'not copied'
  }
  It 'saves no scans before it has loaded them, however long ctop has run (its worker stopped)' {
    Reset-Start; $script:LastSave = (Get-Date).AddMinutes(-5); $null = Invoke-Frame (New-View); Should -Invoke Save-ScanCache -Times 0 -Exactly
  }
  It 'shows everything at once in a snapshot' {
    Reset-Start; $script:ReadOnly = $true
    $p = Invoke-Frame (New-View); Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1'); $p.More | Should -BeFalse
  }
  # a worker's: the display process has drawn the list itself
  It 'begins with the details where the list is drawn already, and lists first what claude adds (<Case>)' -ForEach @(
    @{ Case = 'before the first frame'; At = 1 }, @{ Case = 'between two frames'; At = 2 }
  ) {
    Reset-Start; $script:RosterUnasked = $true; $script:LiveRead = @{ l1 = $false }; $view = New-View
    foreach ($n in 1..($At + 1)) {
      if ($n -eq $At) { $script:RosterUnasked = $false; Add-Session 'l2' }
      $p = Invoke-Frame $view; Told 'l1' | Should -Be 'read' -Because "frame $n"
      Told 'l2' | Should -Be $(if ($n -lt $At) { 'absent' } elseif ($n -eq $At) { 'listed' } else { 'read' }) -Because "frame $n"
    }
    Should -Invoke Load-ScanCache -Times 1 -Exactly
  }
}

Describe 'the first list, which the display process draws while the worker reads' {
  BeforeAll {
    # the columns and the colors, as ctop.ps1 sets them
    $names = 'Columns', 'Palette', 'DarkPalette', 'LightPalette', 'SortModes', 'Layouts', 'CeilingCache', 'RefreshIds' | ForEach-Object { "`$script:$_" }
    foreach ($s in $ctopAst.EndBlock.Statements) { if ($s.GetType().Name -eq 'AssignmentStatementAst' -and $s.Left.Extent.Text -in $names) { . ([scriptblock]::Create($s.Extent.Text)) } }
    foreach ($c in $script:Columns) { if ($c.Auto) { $c.Floor = $c.Fixed } }; $HighlightModel = 'fable'; $script:CtopVersion = '2026.1.1.1'; Mock Sync-SettingsFiles { '' }
    # what only the feed's owner may do, and what takes long
    foreach ($f in 'Open-Shared', 'Update-TranscriptIndex', 'Read-Roster', 'Start-RosterPoll', 'Start-ProcPoll', 'Load-ScanCache', 'Update-CodeFocus') { Mock $f { throw 'not here' } }
    function Entry([string]$id, [int]$procId, [string]$kind = 'interactive', [string]$status = 'busy') { [pscustomobject]@{ sessionId = $id; pid = $procId; kind = $kind; name = "name-$id"; cwd = '/w'; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = $status } }
    function Text($packet) { @(foreach ($l in $packet.Lines) { Strip-Ansi $(if ($l -is [string]) { $l } else { [string]$l.Text }) }) }
  }
  BeforeEach {
    $script:FixedSize = @{ W = 200; H = 40 }; $script:TranscriptIndex = $script:Start = $script:RosterAt = $script:PollAt = $script:PollFail = $script:Poll = $script:ProcTable = $null; $script:LastFrameMs = 0
    $script:Roster = @(); $script:LiveRead = @{}; $script:LaunchedBy = @{}; $script:JobMap = @{}; $script:KeptGone = @(); $script:Launched = $null; $script:AutoWidth = @{}; $script:HighWater = @{}; $script:RowCache = New-RowCache
    $script:Reg = @((Entry 's1' 11), (Entry 's2' 12 'interactive' 'idle')); Mock Get-RegistryRoster { $script:Reg }; Mock Get-Process { }
  }
  AfterEach { $script:FixedSize = $script:Start = $null; $script:TranscriptIndex = @{}; $All = $false }
  It 'names each session, and gives … for all that only its transcript tells' {
    $p = Get-FirstList (New-View); $p.Ids | Should -Be @('s1', 's2'); $p.SelectedId | Should -Be 's1'
    $t = Text $p; $t[0] | Should -Match 'loading details: 0 of 2 sessions +2 sessions  ·  1 working  ·  1 idle'; ($t -join "`n") | Should -Match 'name-s1'
    $r = New-ListedRow $script:Reg[0] @{}; foreach ($c in 'IDLE', 'TITLE', 'COST', 'CTX', 'LAST ACTION') { $r.$c | Should -Be '…' -Because "$c is not known yet, which - would not say" }
    $t[1] | Should -Match 'frame +… .*roster +… .*poll +…' -Because 'nothing was polled for it'
  }
  It 'lists the kinds of session that the worker will (all: <Every>)' -ForEach @(@{ Every = $false; Want = @('s1', 's2') }, @{ Every = $true; Want = @('s1', 'b1', 's2') }) {
    $script:Reg += Entry 'b1' 13 'background'; $script:Reg[2].startedAt += 5; $All = $Every; (Get-FirstList (New-View)).Ids | Should -Be $Want
  }
  It 'asks for the processes once for all sessions, and gives each its own figures' {
    $script:Reg += Entry 's3' 13; $script:Looks = 0; Mock Format-Frame { $rows }
    Mock Get-Process { $script:Looks++; foreach ($i in 11, 12) { if (-not $Id -or $Id -contains $i) { [pscustomobject]@{ Id = $i; CPU = $i / 4; WorkingSet64 = $i * 1MB } } } }
    @(Get-FirstList (New-View) | ForEach-Object { "$($_.NAME) $($_.'CPU(s)') $($_.'MEM(MB)')" }) | Should -Be @("name-s1 $(2.8) 11", 'name-s2 3 12', 'name-s3 - -') -Because 'the third has ended'
    $script:Looks | Should -Be 1
  }
  It 'has one row for a process that two entries name' {
    $script:Reg += Entry 's3' 11; $script:Reg[2].startedAt += 5; (Get-FirstList (New-View)).Ids | Should -Be @('s3', 's2')
  }
  It 'has each column where the details will have it (a window of <W>)' -ForEach @(100, 120, 160, 200, 250 | ForEach-Object { @{ W = $_ } }) {
    $script:FixedSize = @{ W = $W; H = 40 }; $script:Reg | ForEach-Object { $_.cwd = 'C:/dev/src/tools/some-project' }; $view = New-View
    function Header($packet) { Text $packet | Where-Object { $_ -match '^\s*NAME .*STATE ' } | Select-Object -First 1 }
    $list = Header (Get-FirstList $view); $list | Should -Not -BeNullOrEmpty
    $script:AutoWidth = @{}; $script:HighWater = @{}; $script:RowCache = New-RowCache; $script:Start = 'live'   # the worker's own
    $rows = foreach ($s in $script:Reg) { $r = New-ListedRow $s @{}; $r._Unread = $false; $r._Room = $null; $r.MODEL = 'fable-5-2'; $r.CWD = $s.cwd; $r.'LAST ACTION' = 'Bash: ' + ('git status and more ' * 9); $r.COST = '$12.34'; $r }
    Header (Format-Frame $view @($rows) $null) | Should -Be $list
  }
  # the reviewer's case: short last actions, which leave room for columns that the guess for the list has none for
  It 'leaves no guessed width behind: the details have the columns they would have without it (<After>)' -ForEach @(@{ After = 'the first list' }, @{ After = 'one process, whose first frame lists them' }) {
    function Header($packet) { Text $packet | Where-Object { $_ -match '^\s*NAME .*STATE ' } | Select-Object -First 1 }
    function Details { Format-Frame $view @(foreach ($s in $script:Reg) { $r = New-ListedRow $s @{}; $r._Unread = $false; $r._Room = $null; $r.MODEL = 'opus-4-8'; $r.CWD = '/w'; $r.'LAST ACTION' = 'Read: README.md'; $r }) $null }
    $view = New-View; $script:Start = 'live'; $want = Header (Details); $want | Should -Match 'PID +TURNS .*RATE'
    $script:AutoWidth = @{}; $script:HighWater = @{}; $script:RowCache = New-RowCache
    $null = if ($After -eq 'the first list') { Get-FirstList $view } else { Format-Frame $view @($script:Reg | ForEach-Object { New-ListedRow $_ @{} }) $null }
    $script:Start = 'live'; $null = Details; Header (Details) | Should -Be $want
  }
  # the reviewer's case; the same when the last session of a narrow window ends
  It 'leaves no count of hidden columns to a frame that has no rows, and so no columns' {
    $view = New-View; $script:FixedSize = @{ W = 100; H = 40 }; (Text (Get-FirstList $view))[1] | Should -Match 'hidden \d+ cols'
    (Text (Format-Frame $view @() $null))[1] | Should -Not -Match 'hidden'
  }
  # the count was the last frame's: a window made wider or narrower showed one that its columns belied
  It 'counts the columns hidden in the frame itself, whatever the last one hid' {
    $view = New-View; $rows = @(foreach ($s in $script:Reg) { New-ListedRow $s @{} })
    foreach ($w in 400, 120, 60, 200, 400) {
      $script:FixedSize = @{ W = $w; H = 40 }; $p = Format-Frame $view $rows $null; $t = Text $p
      $n = $script:Columns.Count - @($t[$p.BodyY0 - 1].Trim() -split '\s+').Count
      if ($n) { $t[1] | Should -Match "hidden $n cols" } else { $t[1] | Should -Not -Match 'hidden' }
    }
  }
  # the owner: the change from one look to the other as ctop starts is jarring
  It 'has each session on the lines where its details will have it (a window of <W>, <Name>)' -ForEach @(
    foreach ($w in 120, 160, 208, 250) { foreach ($n in 'short', 'a name that is too long for its own column', 'a name too long even for the two columns that it runs over, NAME and TITLE', 'some-long-project-3f') { @{ W = $w; Name = $n } } }
  ) {
    # Claude Code makes a name up of the folder's and two digits till a session has a title, which never is that name
    $title = if ($Name -eq 'some-long-project-3f') { 'Fix the parser' } else { $Name }
    $WrapLines = 2; $script:FixedSize = @{ W = $W; H = 40 }; $script:Reg[0].name = $Name; $view = New-View
    Mock Get-RowCeiling { if ($r.CTX -ne '…') { @{ Tokens = 967000 } } }
    # which session each line belongs to (-1: the line between two), and what it says up to STATE (up to TITLE for a title of its own)
    function Look($packet) {
      $t = Text $packet; $at = ($t | Where-Object { $_ -match '^\s*NAME .*STATE ' } | Select-Object -First 1).IndexOf($(if ($title -eq $Name) { 'STATE' } else { 'TITLE' }))
      for ($i = 0; $i -lt $packet.BodyMap.Count; $i++) { "$($packet.BodyMap[$i])|" + ($t[$packet.BodyY0 + $i].PadRight($at).Substring(0, $at) -replace '…\s*$|= NAME', '').TrimEnd() }
    }
    $list = Look (Get-FirstList $view); $list -replace '\|.*' | Should -Be @(0, 0, -1, 1, 1)
    $script:RowCache = New-RowCache; $script:Start = 'live'
    $rows = foreach ($s in $script:Reg) { $r = New-ListedRow $s @{}; $r._Unread = $false; $r._Room = $null; $r.TITLE = $(if ($s.name -eq $Name) { $title } else { $s.name }); $r.CTX = '120K'; $r.MODEL = 'fable-5-2'; $r.CWD = $s.cwd; $r.'LAST ACTION' = 'Bash: ' + ('git status and more ' * 9); $r }
    Look (Format-Frame $view @($rows) $null) | Should -Be $list
  }
  # the reviewer's cases (round 1 on PR #22)
  It 'has two lines for a session with no reply yet, whose compaction point is not known, and still has with its details' {
    $WrapLines = 2; $view = New-View; (Get-FirstList $view).BodyMap | Should -Be @(0, 0, -1, 1, 1); $script:Start = 'live'
    $rows = foreach ($s in $script:Reg) { $r = New-ListedRow $s @{}; $r._Unread = $false; $r._Room = $null; $r.TITLE = $s.name; $r.CTX = $r.'LAST ACTION' = $r.MODEL = '-'; $r.CWD = $s.cwd; $r }
    (Format-Frame $view @($rows) $null).BodyMap | Should -Be @(0, 0, -1, 1, 1)
  }
  It 'takes a title for the name again only till it is read (a title that is an ellipsis: <Unread>)' -ForEach @(@{ Unread = $true; Want = 0 }, @{ Unread = $false; Want = -1 }) {
    $r = New-ListedRow $script:Reg[0] @{}; $r.NAME = 'a name longer than its column'; $r._Unread = $Unread
    Find-MergedName @(@{ Name = 'NAME'; Width = 16 }, @{ Name = 'TITLE'; Width = 12 }) $r | Should -Be $Want
  }
  It 'is one line for each session where a row is one line' {
    $WrapLines = 2; $view = New-View; $view.LayoutMode = 1; Mock Get-RowCeiling { }; (Get-FirstList $view).BodyMap | Should -Be @(0, 1)
  }
  It 'is none where no session would have a row' { $script:Reg = @(Entry 'b1' 13 'background'); Get-FirstList (New-View) | Should -BeNullOrEmpty }
  It 'answers nothing but where the cursor is: a copy, a peek and f wait for the worker' {
    $view = New-View; $p = Get-FirstList $view; Sync-View $view $p; $p.Copy | Should -BeNullOrEmpty; $p.Starting, $p.Unread | Should -Be @($true, $true)
    Mock Copy-Text { throw 'copied' }; Invoke-CopyKey 'y' $p $view; $view.CopyFor | Should -Be 's1'
    Apply-Key $view ([ConsoleKeyInfo]::new([char]13, 'Enter', $false, $false, $false)) $p; $view.PeekId | Should -Be 's1'
  }
  It 'leaves the feed as it was: a worker that stops hands over to a start from the beginning' {
    $null = Get-FirstList (New-View); @($script:Roster).Count | Should -Be 0; $script:LiveRead.Count | Should -Be 0; $script:RosterAt | Should -BeNullOrEmpty; $script:TranscriptIndex | Should -BeNullOrEmpty
  }
}

Describe 'the line between two sessions' {
  BeforeAll {
    $names = 'Columns', 'Palette', 'DarkPalette', 'LightPalette', 'Layouts', 'CeilingCache' | ForEach-Object { "`$script:$_" }
    foreach ($s in $ctopAst.EndBlock.Statements) { if ($s.GetType().Name -eq 'AssignmentStatementAst' -and $s.Left.Extent.Text -in $names) { . ([scriptblock]::Create($s.Extent.Text)) } }
    foreach ($c in $script:Columns) { if ($c.Auto) { $c.Floor = $c.Fixed } }; $HighlightModel = 'fable'; Mock Sync-SettingsFiles { '' }; Mock Get-RowCeiling { }; Mock Get-Process { }
  }
  BeforeEach { $script:FixedSize = @{ W = 200; H = 40 }; $script:LaunchedBy = @{}; $script:TranscriptIndex = @{}; $script:AutoWidth = @{}; $script:HighWater = @{}; $script:RowCache = New-RowCache }
  AfterEach { $script:FixedSize = $null; $script:LayoutMode = 0 }
  # it came with the first subagent and went with the last, and every session moved
  It 'is there with a subagent listed and without, but where a row is one line (<Case>)' -ForEach @(
    @{ Case = 'two lines, alone'; Lines = 2; Mode = 0; Child = $false; Want = 1 }, @{ Case = 'two lines, with one'; Lines = 2; Mode = 0; Child = $true; Want = 1 }
    @{ Case = 'truncated, alone'; Lines = 2; Mode = 1; Child = $false; Want = 0 }, @{ Case = 'truncated, with one'; Lines = 2; Mode = 1; Child = $true; Want = 1 }
    @{ Case = 'truncated, with a job'; Lines = 2; Mode = 1; Child = $true; Job = $true; Want = 1 }
    @{ Case = '-WrapLines 1, alone'; Lines = 1; Mode = 0; Child = $false; Want = 0 }, @{ Case = 'room for one line, alone'; Lines = 2; Mode = 0; Child = $false; Room = 1; Want = 0 }
  ) {
    $WrapLines = $Lines; $script:LayoutMode = $Mode
    $rows = @(foreach ($id in 'a', 'b') { New-ListedRow ([pscustomobject]@{ sessionId = $id; kind = 'interactive'; name = $id; status = 'idle' }) @{} })
    if ($Child) { $k = New-ListedRow ([pscustomobject]@{ sessionId = 'k'; kind = 'subagent'; name = '  └ k'; status = 'idle' }) @{}; $k._Parent = 'a'; if ($Job) { $k | Add-Member _Job $true }; $rows = @($rows[0], $k, $rows[1]) }
    $of = (Render-Table $rows 'a' $(if ($Room) { $Room } else { 30 })).RowOf
    @($of | Where-Object { $_ -eq -1 }).Count | Should -Be $Want; $of[0] | Should -Be 0; $of[-1] | Should -Be ($rows.Count - 1)
  }
}

Describe 'Test-Ceiling: whether a row has a compaction point, known or not' {
  It 'is <Want> for <Case>, and Get-RowCeiling gives none where it is not' -ForEach @(
    @{ Case = 'a session'; Row = @{ VIA = 'vscode' }; Want = $true }, @{ Case = 'a subagent'; Row = @{ VIA = ''; _Parent = 's' }; Want = $true }
    @{ Case = 'a job'; Row = @{ VIA = ''; _Job = $true }; Want = $false }, @{ Case = 'a Cline session'; Row = @{ VIA = 'cline'; _Agent = 'cline' }; Want = $false }
    @{ Case = 'a Copilot chat'; Row = @{ VIA = 'copilot'; _Agent = 'copilot' }; Want = $false }, @{ Case = 'a Copilot CLI session'; Row = @{ VIA = 'copilot-cli'; _Agent = 'copilot-cli' }; Want = $false }
    @{ Case = 'another agent''s, whatever its VIA'; Row = @{ VIA = 'new'; _Agent = 'new' }; Want = $false }
  ) {
    Mock Get-CompactCeiling { @{ Tokens = 1 } }; $r = [pscustomobject](@{ CWD = '/w'; _Act = @{ Model = 'opus-5-6'; Ctx = 10 } } + $Row)
    Test-Ceiling $r | Should -Be $Want; [bool](Get-RowCeiling $r) | Should -Be $Want
  }
}

Describe 'Initialize-Feed: the first list comes from the registry, before claude has answered' {
  BeforeEach {
    $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive 'none'; $script:TranscriptIndex = @{}
    $script:Roster = @(); $script:Departed = @{}; $script:Launched = $null; $script:Poll = $script:PollFail = $script:RosterAt = $null; $script:Start = $null; $script:ClaudeCmd = 'claude'
    $script:Reg = @([pscustomobject]@{ sessionId = 'r1'; pid = 11; kind = 'interactive'; name = 'one' })
    Mock Get-RegistryRoster { $script:Reg }; Mock Start-ProcPoll { }; Mock Write-ClosedLog { }
    Mock Start-RosterPoll { $script:Poll = @{ Registry = $script:Later; Started = [Diagnostics.Stopwatch]::StartNew() } }   # claude's answer
  }
  It 'lists them at once, and asks claude too (<Case>)' -ForEach @(@{ Case = 'claude is there'; Cmd = 'claude' }, @{ Case = 'it is not: the registry again'; Cmd = $null }) {
    $script:ClaudeCmd = $Cmd; $script:Later = $script:Reg; Initialize-Feed
    @($script:Roster.sessionId) | Should -Be @('r1'); $script:Poll | Should -Not -BeNullOrEmpty; $script:Start | Should -Be 'roster'; $script:LiveRead.Count | Should -Be 0
  }
  It 'logs no session as closed because only the registry had it, but does once claude has listed it' {
    $script:Later = @(); Initialize-Feed; Read-Roster | Should -BeTrue
    @($script:Roster).Count | Should -Be 0; Should -Invoke Write-ClosedLog -Times 0 -Exactly
    $script:Later = $script:Reg; Start-RosterPoll; $null = Read-Roster; $script:Later = @(); Start-RosterPoll; $null = Read-Roster
    Should -Invoke Write-ClosedLog -Times 1 -Exactly
  }
  It 'takes them for listed where the display process draws their list' { $script:Later = @(); Initialize-Feed $true; $script:LiveRead.r1 | Should -Be $false; $script:LiveRead.Count | Should -Be 1 }
  It 'keeps an ended claude -p run that has a transcript, where no session runs' {
    $script:Reg = @(); $script:Later = @(); $script:HistoryFrom = $null
    $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive 'p1'; New-Item -ItemType Directory -Force -Path "$ProjectsDir/-w" | Out-Null; [IO.File]::WriteAllText("$ProjectsDir/-w/e1.jsonl", "{}`n")
    Mock Read-ClosedHistory { @{ e1 = @{ Session = [pscustomobject]@{ sessionId = 'e1'; kind = 'interactive'; entrypoint = 'sdk-cli' }; GoneAt = Get-Date; Cleared = $false; Successor = '' } } }
    Initialize-Feed; Import-ClosedHistory 15; @($script:Departed.Keys) | Should -Be @('e1')
  }
  Context 'a session launched by another' {
    BeforeAll {
      function Row([string]$id, [int]$procId, [double]$cost, $by = $null) {
        [pscustomobject]@{ _SessionId = $id; _Gone = $null; _StartedAt = [datetime]'2026-12-23'; STATE = 'idle'; NAME = $id; PID = $procId; _Parent = $null; _LaunchedBy = $(if ($by) { @{ SessPid = $by; JobPid = 9; Label = 'claude -p' } })
                           _Spawner = ''; _Order = 0; _Depth = 0; _Act = @{ Cost = $cost; Ctx = '-' }; _AgentCost = 0.0; _Transcript = 'x'; _Dirty = $false }
      }
      function Total([object[]]$rows) { $r = @(Sort-Rows $rows) | Where-Object { $_._SessionId -eq 'r1' }; "$($r._TreeCost)$($r._LaunchMore)" }
    }
    BeforeEach { $script:Reg = @([pscustomobject]@{ sessionId = 'r1'; pid = 11; kind = 'interactive' }, [pscustomobject]@{ sessionId = 'c1'; pid = 12; kind = 'interactive' }); $script:SortMode = 0 }
    It 'leaves nothing in its launcher''s total where claude''s first answer does not have it' {
      $script:Later = @($script:Reg[0]); Initialize-Feed; Total @((Row 'r1' 11 4), (Row 'c1' 12 7 11)) | Should -Be '11'
      $null = Read-Roster; Total @(Row 'r1' 11 4) | Should -Be '4'
    }
    It 'stays in its launcher''s total where claude had listed it before it ended' {
      $script:Later = $script:Reg; Initialize-Feed; $null = Read-Roster; Total @((Row 'r1' 11 4), (Row 'c1' 12 7 11)) | Should -Be '11'
      $script:Later = @($script:Reg[0]); Start-RosterPoll; $null = Read-Roster; Total @(Row 'r1' 11 4) | Should -Be '11'
    }
  }
  It 'waits for claude where the registry has none, and does not say there are none' {
    $script:Reg = @(); $script:Later = @(); Initialize-Feed; $script:RosterAt | Should -BeNullOrEmpty
  }
}

Describe 'the process table, where it is read on the spot (no Start-ThreadJob: Windows PowerShell 5.1)' {
  It 'is not read before the first list, but is once claude has answered' {
    $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive 'none'; $script:TranscriptIndex = @{}; $script:Roster = @(); $script:Departed = @{}; $script:Launched = $null
    $script:Poll = $script:PollFail = $script:RosterAt = $script:ProcJob = $null; $script:Start = $null; $script:ClaudeCmd = 'claude'; $script:Scans = 0; $script:ProcScript = { $script:Scans++ }
    Mock Get-RegistryRoster { [pscustomobject]@{ sessionId = 'r1'; pid = 11; kind = 'interactive'; name = 'one' } }; Mock Update-JobMap { }; Mock Get-Command { } -ParameterFilter { $Name -eq 'Start-ThreadJob' }
    Mock Start-RosterPoll { $script:Poll = @{ Registry = @(Get-RegistryRoster); Started = [Diagnostics.Stopwatch]::StartNew() } }   # claude's answer
    Initialize-Feed; @($script:Roster).Count | Should -Be 1; $script:Scans | Should -Be 0
    $null = Read-Roster; $script:Scans | Should -Be 0 -Because 'claude has answered before the first frame'
    Start-RosterPoll; $script:Start = 'list'; $null = Read-Roster; $script:Scans | Should -Be 1
  }
}

Describe 'the subagents of a live session, at a start' {
  BeforeAll {
    function Reset-Agents([int]$n) {
      $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $dir = Join-Path $ProjectsDir '-w/s1/subagents'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
      $old = [datetime]::UtcNow.AddHours(-5)
      for ($i = 1; $i -le $n; $i++) {
        $f = Join-Path $dir "agent-a$i.jsonl"; [IO.File]::WriteAllText($f, '{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"t","name":"Bash","input":{}}]}}' + "`n"); [IO.File]::SetLastWriteTimeUtc($f, $old)
        $m = Join-Path $dir "agent-a$i.meta.json"; [IO.File]::WriteAllText($m, $(if ($i -gt 1) { '{"agentType":"x","finished":true}' } else { '{"agentType":"x"}' })); [IO.File]::SetLastWriteTimeUtc($m, $old)
      }
      $script:SidecarCache = @{}; $script:AgentFiles = @{}; $script:RosterAt = Get-Date; $script:KeepMin = 15; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}
      $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:Pricing = @(); $script:PriceVer = 2; $script:ScanVer = 2
    }
  }
  It 'opens the transcript of none that Claude Code has marked finished' {
    Reset-Agents 4; Mock Read-TailLines { '{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"t","name":"Bash","input":{}}]}}' }
    @(Find-Subagents $null 's1' | ForEach-Object { $_.Name }) | Should -Be @('agent-a1.jsonl') -Because 'the one with no mark still has a call open'
    Should -Invoke Read-TailLines -Times 1 -Exactly
  }
  It 'reads one marked finished again once it has been written to since' {
    Reset-Agents 2; $f = Get-ChildItem -LiteralPath $ProjectsDir -Recurse -Filter 'agent-a2.jsonl'; [IO.File]::SetLastWriteTimeUtc($f.FullName, [datetime]::UtcNow.AddHours(-4))
    @(Find-Subagents $null 's1' | ForEach-Object { $_.Name }) | Should -Be @('agent-a1.jsonl', 'agent-a2.jsonl')
  }
  It 'opens no transcript whose saved scan has its length and write time' {
    Reset-Agents 1; $f = Get-ChildItem -LiteralPath $ProjectsDir -Recurse -Filter 'agent-a1.jsonl'; $null = Update-Scan $f 'k'; $script:ScanVerified = @{}
    Mock Open-Shared { throw 'opened' }; (Update-Scan $f 'k').Tools | Should -Be 1
  }
  It 'finds the folder of a session whose ID it has in other letter case, on Windows, as Windows does' {
    if (-not ($IsWindows -or $env:OS -eq 'Windows_NT')) { Set-ItResult -Skipped -Because 'names differ by case here'; return }
    Reset-Agents 1; @(Get-AgentFiles $null 'S1' | ForEach-Object { $_.Name }) | Should -Be @('agent-a1.jsonl')
  }
  # On Windows, PowerShell 7 hands the text of each .NET call's arguments to the virus scanner: a call for each line took
  # 47 of the 70 s that 1.4 GB of transcripts needed. Measured against the same lines in one call and in a call each,
  # the best of three.
  It 'reads a long transcript with one call for all its lines, where a call for each costs more' {
    Reset-Agents 1; $f = Get-ChildItem -LiteralPath $ProjectsDir -Recurse -Filter 'agent-a1.jsonl'
    if ((Get-EntryReader) -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
    if ($PSVersionTable.PSVersion.Major -lt 7) { Set-ItResult -Skipped -Because 'Windows PowerShell hands no call to the scanner'; return }   # a busy machine made it look so once
    $line = '{"type":"progress","data":"' + ('x' * 100000) + '"}'; [IO.File]::WriteAllText($f.FullName, (($line + "`n") * 300)); $f.Refresh()
    $sw = [Diagnostics.Stopwatch]::new(); $one = $each = $all = [double]::MaxValue
    foreach ($n in 1..3) {
      $sw.Restart(); $null = [CtopJson.Reader]::ReadAll([IO.File]::ReadAllText($f.FullName).Split("`n")); $one = [math]::Min($one, $sw.Elapsed.TotalMilliseconds)
      $sw.Restart(); foreach ($l in [IO.File]::ReadAllText($f.FullName).Split("`n")) { $null = [CtopJson.Reader]::ReadAll(@($l)) }; $each = [math]::Min($each, $sw.Elapsed.TotalMilliseconds)
      $script:ScanCache = @{}; $sw.Restart(); $st = Update-Scan $f 'k'; $all = [math]::Min($all, $sw.Elapsed.TotalMilliseconds)
    }
    $st.Offset | Should -Be $f.Length
    if ($each -lt 2 * $one) { Set-ItResult -Skipped -Because "a call for each line costs no more here ($([int]$each) ms against $([int]$one))"; return }
    $all | Should -BeLessThan (($one + $each) / 2)
  }
  It 'looks at the project folders once for all sessions, till the next roster' {
    Reset-Agents 1; $null = Get-AgentFiles $null 's1'; $late = Join-Path $ProjectsDir '-w/s2/subagents'; New-Item -ItemType Directory -Force -Path $late | Out-Null; [IO.File]::WriteAllText((Join-Path $late 'agent-b1.jsonl'), "{}`n")
    @(Get-AgentFiles $null 's2' | ForEach-Object { $_ }).Count | Should -Be 0
    $script:RosterAt = (Get-Date).AddSeconds(2); @(Get-AgentFiles $null 's2' | ForEach-Object { $_.Name }) | Should -Be @('agent-b1.jsonl')
  }
}

# A session can have run hundreds of subagents. One that has ended, and is past the keep window, is settled: its cost
# counts in the session's total, and nothing else of it is shown. What ctop remembers of it is right only as long as
# nothing has changed that a ctop just started would see: each case here compares the two.
Describe 'the subagents of a session that are settled' {
  BeforeAll {
    $keepReader = $script:EntryReader
    function Call([int]$tokens, [string]$key = 'message') { '{"type":"assistant","timestamp":"2026-12-23T12:00:00Z","' + $key + '":{"role":"assistant","model":"m","id":"' + [guid]::NewGuid() + '","content":[{"type":"tool_use","id":"t","name":"Bash","input":{}}],"usage":{"input_tokens":' + $tokens + ',"output_tokens":0}}}' }
    function Set-Agent([string]$name, [string]$text, [double]$minutesAgo = 300) { $f = Join-Path $dir "agent-$name.jsonl"; [IO.File]::WriteAllText($f, $text); [IO.File]::SetLastWriteTimeUtc($f, $at.AddMinutes(-$minutesAgo)) }
    function Set-Marks([string]$name, [bool]$finished = $true, [double]$minutesAgo = 300) { $m = Join-Path $dir "agent-$name.meta.json"; [IO.File]::WriteAllText($m, $(if ($finished) { '{"agentType":"x","finished":true}' } else { '{"agentType":"x"}' })); [IO.File]::SetLastWriteTimeUtc($m, $at.AddMinutes(-$minutesAgo)) }
    function Clear-Memory { $script:SidecarCache = @{}; $script:AgentFiles = @{}; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}; $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{} }
    # which subagents are listed, and what all of them cost
    function Look { $l = @(Find-Subagents $null 's1' | ForEach-Object { $_.BaseName }) -join ' '; "[$l] $((Get-AgentCost 's1').ToString('0.0000', [Globalization.CultureInfo]::InvariantCulture))" }
    function Restart { Save-ScanCache; Clear-Memory; Load-ScanCache }
  }
  BeforeEach {
    $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $dir = Join-Path $ProjectsDir '-w/s1/subagents'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $script:ScanCachePath = Join-Path $ProjectsDir 'scans.json'; $script:CacheDays = 2; $script:RosterAt = Get-Date; $script:KeepMin = 15
    $script:Pricing = @(@{ Match = '^m$'; In = 1000; W5 = 0; W1h = 0; Read = 0; Out = 0 }); $script:PriceVer = 2; $script:ScanVer = 2; Clear-Memory
    $at = [datetime]::UtcNow; $at = $at.AddTicks(-($at.Ticks % 10000000)); $script:Now = $at.ToLocalTime(); Mock Get-Date { $script:Now }; $script:Fail = 'none'; $script:Refused = 0
    Mock Open-Shared { if ($path -like $script:Fail) { $script:Refused++; throw 'not now' }; [IO.File]::Open($path, 'Open', 'Read', [IO.FileShare]'ReadWrite, Delete') }
    $one = (Call 1000) + "`n"; Set-Agent 'a1' $one; Set-Marks 'a1'; Set-Agent 'a2' ((Call 2000) + "`n"); Set-Marks 'a2'
  }
  AfterEach { $script:EntryReader = $keepReader }
  It 'count in the total, and none of their files is opened again: not in the next frame, nor by the next ctop' {
    Look | Should -Be '[] 3.0000'
    $script:Fail = '*'; Look | Should -Be '[] 3.0000'; $script:Fail = 'none'
    Restart; $script:Fail = '*'; Look | Should -Be '[] 3.0000'; $script:Refused | Should -Be 0
  }
  It 'are looked into again when <Case> (after a restart: <Again>)' -ForEach @(foreach ($again in $false, $true) {
      @{ Again = $again; Case = 'nothing has changed'; Change = { }; Want = '[] 3.0000' }
      @{ Again = $again; Case = 'one has gone on'; Change = { Set-Agent 'a1' ($one + (Call 500) + "`n") 200 }; Want = '[agent-a1] 3.5000' }
      @{ Again = $again; Case = 'one has gone on, and ended again'; Change = { Set-Agent 'a1' ($one + (Call 500) + "`n") 200; Set-Marks 'a1' $true 200 }; Want = '[] 3.5000' }
      @{ Again = $again; Case = 'one was written again at the same length'; Change = { Set-Agent 'a1' ($one -replace '1000', '7000') 299.99 }; Want = '[] 9.0000' }
      @{ Again = $again; Case = 'one was cut short'; Change = { Set-Agent 'a1' '' }; Want = '[] 2.0000' }
      @{ Again = $again; Case = 'one is gone'; Change = { Remove-Item (Join-Path $dir 'agent-a1.jsonl') }; Want = '[] 2.0000' }
      @{ Again = $again; Case = 'there is one more'; Change = { Set-Agent 'a3' ((Call 4000) + "`n"); Set-Marks 'a3' }; Want = '[] 7.0000' }
      @{ Again = $again; Case = 'its mark is gone'; Change = { Remove-Item (Join-Path $dir 'agent-a1.meta.json') }; Want = $(if ($again) { '[agent-a1] 3.0000' } else { '[] 3.0000' }) }   # (gone in the middle of a rewrite, for all that ctop knows: it keeps the one it had)
      @{ Again = $again; Case = 'its mark says that it runs'; Change = { Set-Marks 'a1' $false 100 }; Want = '[agent-a1] 3.0000' }
      @{ Again = $again; Case = 'its mark was written again'; Change = { Set-Marks 'a1' $true 100 }; Want = '[] 3.0000' }
      @{ Again = $again; Case = 'the keep window reaches back to them'; Change = { $script:KeepMin = 300 }; Want = '[agent-a1 agent-a2] 3.0000' }
      @{ Again = $again; Case = 'the keep window ends just after them'; Change = { $script:KeepMin = 299 }; Want = '[] 3.0000' }
      @{ Again = $again; Case = 'all are kept'; Change = { $script:KeepMin = -1 }; Want = '[agent-a1 agent-a2] 3.0000' }
      @{ Again = $again; Case = 'none is kept'; Change = { $script:KeepMin = 0 }; Want = '[] 3.0000' }
      @{ Again = $again; Case = 'one''s time is still to come'; Change = { Set-Agent 'a1' $one -60 }; Want = '[agent-a1] 3.0000' }
    }) {
    $null = Look; if ($Again) { Restart }; . $Change; Look | Should -Be $Want; Look | Should -Be $Want -Because 'the next frame has it too'
    if ($Again -or $Case -ne 'its mark is gone') { Clear-Memory; Look | Should -Be $Want -Because 'a ctop just started says so' }
  }
  It 'are read again by the other reader, where that is the one there is' {
    if ((Get-EntryReader) -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
    Set-Agent 'a1' ($one + (Call 500 'mess\u0061ge') + "`n"); Look | Should -Be '[] 3.5000'
    Restart; $script:EntryReader = 'rx'; Look | Should -Be '[] 3.0000' -Because 'it does not read an escaped key'
  }
  It 'are not settled before all of them is read: <Case>' -ForEach @(
    @{ Case = 'a line half written'; First = { Set-Agent 'a1' ($one + (Call 500).Substring(0, 60)) }; Then = { Set-Agent 'a1' ($one + (Call 500) + "`n") }; Before = '[] 3.0000'; Want = '[] 3.5000' }
    @{ Case = 'a file that could not be opened'; First = { $script:Fail = '*.jsonl' }; Then = { $script:Fail = 'none' }; Before = '[] 0.0000'; Want = '[] 3.0000' }
  ) { . $First; Look | Should -Be $Before; . $Then; Look | Should -Be $Want }
  It 'cost the same to the cent whichever of them are settled' {
    $script:Pricing[0].In = 1; $n = 750, 500, 3750; foreach ($i in 0..2) { Set-Agent "a$($i + 1)" ((Call $n[$i]) + "`n"); Set-Marks "a$($i + 1)" ($i -ne 1) }
    $null = Get-AgentFiles $null 's1'; $first = Get-AgentCost 's1'; $null = Look; $null = Look; Get-AgentCost 's1' | Should -Be $first -Because 'half a cent is the same half however it was added up'
  }
  It 'are told from those listed at one moment: none is neither as the keep window''s edge reaches it' {
    $null = Look; $script:KeepMin = 300; $script:Reads = 0; Mock Get-Date { $script:Reads++; $script:Now.AddTicks($script:Reads - 1) }
    Look | Should -Be '[agent-a1 agent-a2] 3.0000'
  }
  It 'give an ended session a total no older than the key its row is kept under' {
    $null = Look; $null = Get-AgentFiles $null 's1'; Set-Agent 'a1' ($one + (Call 500) + "`n") 200   # written to after its files were found
    $null = Get-AgentSig 's1'; Get-AgentCost 's1' | Should -Be 3.5
  }
  It 'have their marks read for a live session alone: an ended one lists none of them' {
    $script:Fail = '*.meta.json'; $null = Get-AgentFiles $null 's1'; Get-AgentCost 's1' | Should -Be 3; $script:Refused | Should -Be 0
  }
  It 'count in the last cost of a launched session, which no frame asks for before' { $null = Get-AgentFiles $null 's1'; Get-AgentCost 's1' | Should -Be 3; $null = Get-AgentFiles $null 's1'; Get-AgentCost 's1' | Should -Be 3 }
  It 'are told apart where their names differ in letter case alone, and the system tells them apart' {
    if ($IsWindows -or $env:OS -eq 'Windows_NT' -or $IsMacOS) { Set-ItResult -Skipped -Because 'they are one file here'; return }
    Set-Agent 'A1' ((Call 4000) + "`n"); Set-Marks 'A1'; Look | Should -Be '[] 7.0000'; Look | Should -Be '[] 7.0000'
  }
  It 'stay in the saved scans for as long as they count' {
    $null = Look; $old = $script:Now; $script:Now = $script:Now.AddDays(3); $null = Look; Restart; $script:Fail = '*'; Look | Should -Be '[] 3.0000'; $script:Now = $old
  }
}
