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
      $script:AllAgents = @{}; $script:SidecarCache = @{}; $script:SpawnerCache = @{}; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}
      $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:LaunchedBy = @{}; $script:JobMap = @{}; $script:GoneBuildMs = 60000
      $script:Pricing = @(@{ Match = '^m$'; In = 1000; W5 = 0; W1h = 0; Read = 0; Out = 0 }); $script:PriceVer = 2; $script:ScanVer = 2
      $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:SortMode = 0; $script:RowCache = New-RowCache; $script:AutoWidth = @{}
      $script:ClinePending = $script:CopilotPending = $script:CopilotCliPending = 0; $script:RosterUnasked = $false; $script:Unsaved = @{}; $script:ProcTable = @()
      $script:Poll = $script:PollFail = $null; $script:ReadOnly = $script:FeedOwner = $false; $script:Start = 'roster'; $script:LiveRead = @{}; $script:LiveBuildMs = 2000; $script:Launched = $null
    }
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = 'c1'; _Agent = 'copilot'; NAME = 'chat'; STATE = 'idle'; _Gone = $null; _Parent = $null } }
    Mock Read-Roster { }; Mock Start-RosterPoll { }; Mock Read-ProcPoll { }; Mock Write-SwallowedErrors { }; Mock Save-ScanCache { }; Mock Load-ScanCache { }
    Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }; Mock Update-CodeFocus { }; Mock Render-Table { $script:Shown = $rows; 'header', 'divider' }; Mock Build-Footer { '' }
    $other = (Get-Process | Where-Object { $_.Id -gt 0 -and $_.Id -ne $PID } | Select-Object -First 1).Id
    function Add-Session([string]$id, $procId = $null) {
      $t = Join-Path $ProjectsDir "-w/$id.jsonl"; [IO.File]::WriteAllText($t, (Say 'done too') + "`n"); $script:TranscriptIndex[$id] = Get-Item -LiteralPath $t
      $script:Roster += [pscustomobject]@{ sessionId = $id; pid = $procId; cwd = '/w'; kind = 'interactive'; entrypoint = 'cli'; name = $id; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = 'idle' }
    }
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
  # with no saved scans every transcript is read from its beginning: over a minute for nine sessions of 1.4 GB (23 Dec 2026)
  It 'fills the sessions in as they are read, where that takes long, and the rest only then' {
    Reset-Start; Add-Session 'l2'; Add-Session 'l3'; $script:LiveBuildMs = 0; $view = New-View
    $read = foreach ($n in 1..5) { $p = Invoke-Frame $view; "$(@($script:Shown | Where-Object { $_.COST -ne '…' -and -not $_._Parent -and $_._SessionId -like 'l*' }).Count) $($p.More) $($p.Ids -contains 'g1')" }
    $read | Should -Be @('0 True False', '1 True False', '2 True False', '3 True False', '3 False True')
  }
  It 'takes the cost of a launched session it has not read yet for not known, not for $0.00' {
    Reset-Start; Add-Session 'l2' $other; $script:LaunchedBy = @{ $other = @{ SessPid = $PID; JobPid = 1; Label = 'x' } }; $script:LiveBuildMs = 0; $view = New-View
    $null = Invoke-Frame $view; $null = Invoke-Frame $view; $r = $script:Shown | Where-Object { $_._SessionId -eq 'l1' }
    $r.COST | Should -Not -Be '…'; $r._LaunchN, $r._LaunchUnk, (Get-TreeMore $r) | Should -Be @(1, 1, '+')
    $null = Invoke-Frame $view; $r = $script:Shown | Where-Object { $_._SessionId -eq 'l1' }
    $r._LaunchN, $r._LaunchUnk, (Get-TreeMore $r) | Should -Be @(1, 0, ''); $r._LaunchCost | Should -BeGreaterThan 0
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
  It 'counts a busy session as working, and says that the counts are not whole yet' {
    Reset-Start 'busy'; $view = New-View
    Title (Invoke-Frame $view) | Should -Match '1 session so far +· +1 working +· +0 idle'
    Title (Invoke-Frame $view) | Should -Match '1 session so far'
    Title (Invoke-Frame $view) | Should -Not -Match 'so far'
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
      if ($n -le $At) { Title $p | Should -Match 'so far' -Because "frame $n" }
    }
    $p = Invoke-Frame $view; Title $p | Should -Not -Match 'so far'; $p.More | Should -BeFalse; Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1', 'l2')
  }
  It 'shows the rest while claude has not answered yet, says that it is not all, and asks for no frame that has nothing to add' {
    Reset-Start; $was = $script:Roster; $script:Roster = @(); $script:RosterAt = $null; $view = New-View
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; Ids $p | Should -Be @('c1', 'g1'); Title $p | Should -Match 'so far'; $p.More | Should -BeFalse }
    $script:Roster = $was; $script:RosterAt = Get-Date
    $p = Invoke-Frame $view; Told 'l1' | Should -Be 'listed'; $p.More | Should -BeTrue; Title $p | Should -Match 'so far'
    $p = Invoke-Frame $view; Told 'l1' | Should -Be 'read'; $p.More | Should -BeFalse; Title $p | Should -Not -Match 'so far'
  }
  It 'waits no longer once claude has failed: what else there is stands' {
    Reset-Start; $script:RosterUnasked = $true; $script:PollFail = 'exit 1'; $view = New-View; foreach ($n in 1..3) { $p = Invoke-Frame $view }
    Ids $p | Should -Be @('agent-a1', 'c1', 'g1', 'l1'); Title $p | Should -Not -Match 'so far'; $p.More | Should -BeFalse
  }
  It 'says that it is not all while <Of> are still to come' -ForEach @(
    @{ Of = 'ended sessions'; Set = { foreach ($n in 2, 3) { $script:Departed["g$n"] = @{ Session = [pscustomobject]@{ sessionId = "g$n"; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'x'; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' } } } }
    @{ Of = 'ended chats'; Set = { $script:CopilotRows = @(foreach ($n in 1..3) { @{ Act = @{ SessionId = "e$n" }; GoneAt = (Get-Date).AddMinutes(-2); Written = Get-Date; Running = $false; Cwd = ''; File = [IO.FileInfo]"e$n.json" } }) } }
    @{ Of = 'files of another agent'; Set = { $script:CopilotPending = 3 } }
  ) {
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = $e.Act.SessionId; _Agent = 'copilot'; NAME = 'chat'; STATE = 'gone 2m'; _Gone = $e.GoneAt; _Parent = $null; IDLE = ''; ACTIVITY = ''; _Copilot = $e; _Dirty = $true } }; Mock Get-ActSignature { '' }
    Mock Update-CopilotRoster { if ($script:CopilotPending) { $script:CopilotPending-- } }
    Reset-Start; $script:CopilotRows = @(); & $Set; $script:GoneBuildMs = 0; $view = New-View; $null = Invoke-Frame $view; $null = Invoke-Frame $view
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; Title $p | Should -Match 'so far' -Because "$n" }
    $p = Invoke-Frame $view; Title $p | Should -Not -Match 'so far'; $p.More | Should -BeFalse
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
    Reset-Start; $script:ProcTable = $null
    $script:Roster += [pscustomobject]@{ sessionId = 'p1'; pid = $other; cwd = '/w'; kind = 'interactive'; entrypoint = 'sdk-cli'; name = 'run'; startedAt = [DateTimeOffset]::Now.AddMinutes(-9).ToUnixTimeMilliseconds(); status = 'busy' }
    $view = New-View; $view.SelectedId = 'p1'; $view.Rev = 1; foreach ($n in 1..4) { $p = Invoke-Frame $view; $p.Copy | Should -BeNullOrEmpty -Because "frame $n" }
    Title $p | Should -Not -Match 'so far'; $p.More | Should -BeFalse
    $view.PeekId = 'p1'; ((Invoke-Frame $view).Lines -join "`n") | Should -Not -Match 'claude --resume'; $view.PeekId = $null
    $view.SelectedId = 'l1'; (Invoke-Frame $view).Copy.Resume | Should -Be 'claude --resume l1' -Because 'it has a transcript'
    $script:ProcTable = @(); if (-not $Saves) { $script:Unsaved = @{ $other = @{ Id = 'p1'; Model = 'm'; Effort = ''; Title = 'x'; Stream = $null } } }
    $view.SelectedId = 'p1'; (Invoke-Frame $view).Copy.Resume | Should -Be $(if ($Saves) { 'claude --resume p1' } else { '' })
  }
  # while ctop starts, a row that is not in a frame is still to come: here an ended session's, as the worker stopped
  It 'keeps the cursor and an open peek for a row still to come, and lets go of one that never does' {
    Mock Build-Peek { 'peek of ' + $r._SessionId }
    Reset-Start; $view = New-View; $view.PeekId = $view.SelectedId = 'g1'; $view.Rev = 1
    foreach ($n in 1, 2) { $p = Invoke-Frame $view; $p.Ids | Should -Not -Contain 'g1'; $p.PeekId, $p.SelectedId | Should -Be @('g1', 'g1'); Title $p | Should -Match 'so far'; Sync-View $view $p }
    $p = Invoke-Frame $view; $p.PeekId, $p.SelectedId | Should -Be @('g1', 'g1'); [string]$p.Lines[0] | Should -Be 'peek of g1'
    Reset-Start; $view = New-View; $view.PeekId = $view.SelectedId = 'none'; $view.Rev = 1
    foreach ($n in 1, 2) { (Invoke-Frame $view).PeekId | Should -Be 'none' }
    $p = Invoke-Frame $view; $p.PeekId | Should -BeNullOrEmpty; $p.SelectedId | Should -Be $p.Ids[0]; Title $p | Should -Not -Match 'so far'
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
    $t = Text $p; $t[0] | Should -Match '2 sessions so far +· +1 working +· +1 idle'; ($t -join "`n") | Should -Match 'name-s1'
    $r = New-ListedRow $script:Reg[0]; foreach ($c in 'IDLE', 'TITLE', 'COST', 'CTX', 'LAST ACTION') { $r.$c | Should -Be '…' -Because "$c is not known yet, which - would not say" }
    $t[1] | Should -Match 'frame +… .*roster +… .*poll +…' -Because 'nothing was polled for it'
  }
  It 'lists the kinds of session that the worker will (all: <Every>)' -ForEach @(@{ Every = $false; Want = @('s1', 's2') }, @{ Every = $true; Want = @('s1', 'b1', 's2') }) {
    $script:Reg += Entry 'b1' 13 'background'; $All = $Every; (Get-FirstList (New-View)).Ids | Should -Be $Want
  }
  It 'has one row for a process that two entries name' {
    $script:Reg += Entry 's3' 11; $script:Reg[2].startedAt += 5; (Get-FirstList (New-View)).Ids | Should -Be @('s3', 's2')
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
                           _Spawner = ''; _Order = 0; _Depth = 0; _Act = @{ Cost = $cost; Ctx = '-' }; _AgentCost = 0.0; _Transcript = 'x' }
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
      $script:SidecarCache = @{}; $script:AllAgents = @{}; $script:RosterAt = Get-Date; $script:KeepMin = 15; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}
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
