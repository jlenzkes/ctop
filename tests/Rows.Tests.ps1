# Build-Rows on gone sessions: the real row construction, scanner and caches, with a config dir in
# TestDrive. Only Get-GitInfo is replaced (no git here). Which transcript a session has comes from the
# transcript index, as it does in ctop (rebuilt on roster polls).
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'Build-Rows: a gone row''s cache' {
  BeforeAll {
    Mock Get-GitInfo { @{} }
    $sid = 'g1'
    function Reply([string]$text, [int]$inTok = 0) {
      $m = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'text'; text = $text }) }
      if ($inTok) { $m.usage = @{ input_tokens = $inTok; output_tokens = 0 } }
      @{ type = 'assistant'; sessionId = $sid; timestamp = '2026-10-31T05:19:00Z'; message = $m } | ConvertTo-Json -Compress -Depth 6
    }
    function Reset-State([string]$root) {
      $script:ProjectsDir = Join-Path $root 'projects'
      New-Item -ItemType Directory -Force -Path $script:ProjectsDir | Out-Null
      $rec = @{ Session = [pscustomobject]@{ sessionId = $sid; pid = 1; cwd = '/w'; kind = 'interactive'; name = 'g-one'; startedAt = 1793400000000 }
                GoneAt = (Get-Date).AddMinutes(-3); Cleared = $false; Successor = '' }
      $script:Departed = @{ $sid = $rec }; $script:KeptGone = @($rec); $script:Roster = @()
      $script:ShowGone = $true; $script:ShowSubagents = $false
      $script:GoneRows = @{}; $script:History = @{}; $script:HistoryAt = Get-Date
      $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
      [void]$script:RefreshIds.Add($sid)                  # on screen: checked every frame
      $script:GoneCheckedAt = Get-Date; $script:GoneBuildMs = 60000
      $script:AgentFiles = @{}; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}; $script:SidecarCache = @{}; $script:RosterAt = Get-Date
      $script:LaunchedBy = @{}; $script:JobMap = @{}; $script:SpawnerCache = @{}
      $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:PriceVer = 2; $script:ScanVer = 2
      $script:Pricing = @(@{ Match = '^m$'; In = 1000000; W5 = 0; W1h = 0; Read = 0; Out = 0 })   # $1 an input token
    }
    function Row { @(Build-Rows) | Where-Object { $_._SessionId -eq $sid } | Select-Object -First 1 }
    # a transcript of prompts, each with its reply 3 s later: $asks holds minutes from $start, and the reply's cost
    function Set-Runs([datetime]$start, [object[]]$asks) {
      $a = Join-Path $script:ProjectsDir "-a/$sid.jsonl"; New-Item -ItemType Directory -Force -Path (Split-Path $a) | Out-Null
      $lines = foreach ($k in $asks) {
        $at = $start.AddMinutes($k[0]).ToUniversalTime()
        @{ type = 'user'; sessionId = $sid; timestamp = $at.ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); message = @{ role = 'user'; content = 'do this' } } | ConvertTo-Json -Compress
        (Reply 'done' $k[1]).Replace('2026-10-31T05:19:00Z', $at.AddSeconds(3).ToString('yyyy-MM-ddTHH:mm:ss.fffZ'))
      }
      [IO.File]::WriteAllText($a, ($lines -join "`n") + "`n")
      $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $a }
    }
    # (the main script's own value, which Import-Ctop does not run)
    foreach ($a in $ctopAst.FindAll({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' }, $false)) { if ($a.Left.Extent.Text -eq '$script:PollRx') { . ([scriptblock]::Create($a.Extent.Text)) } }
  }

  It 'reads the transcript the index now names, when it has the same size and time as the old one' {
    Reset-State (Join-Path $TestDrive 'switch')
    $when = [datetime]::UtcNow.AddMinutes(-5)
    $a = Join-Path $script:ProjectsDir "-a/$sid.jsonl"; $b = Join-Path $script:ProjectsDir "-b/$sid.jsonl"
    foreach ($p in $a, $b) { New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null }
    [IO.File]::WriteAllText($a, (Reply 'alpha final') + "`n"); [IO.File]::SetLastWriteTimeUtc($a, $when)
    [IO.File]::WriteAllText($b, (Reply 'bravo final') + "`n"); [IO.File]::SetLastWriteTimeUtc($b, $when)
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $a }
    (Row).'LAST ACTION' | Should -Be 'text: alpha final'
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $b }   # the session's newest transcript is now b
    $r = Row
    $r._Transcript | Should -Be $b
    $r.'LAST ACTION' | Should -Be 'text: bravo final'
  }

  # the owner, 23 Dec 2026: an age is a lifespan, not a timer that runs on from the start
  It 'gives a gone session the age it had when it closed, and its cost an hour over that time, now and later' {
    Reset-State (Join-Path $TestDrive 'lifespan')
    $start = $script:KeptGone[0].GoneAt.AddMinutes(-30); $script:KeptGone[0].Session.startedAt = ([DateTimeOffset]$start).ToUnixTimeMilliseconds()
    Set-Runs $start (, @(1, 6))
    foreach ($time in 'built', 'refreshed') {
      $r = Row
      $r.AGE | Should -Be '30m00s' -Because $time
      $r.RATE | Should -Be '$12.00' -Because $time
      $r.STATE | Should -Be 'gone 3m' -Because $time
    }
  }

  # Sol's round 2 on 0c853aa: $187 spent before a resume, over the 2 minutes since, read $5,640 an hour
  It 'gives a session that ran before this start no RATE, for its cost is not all of this run (first prompt <Min> min from the start)' -ForEach @(
    @{ Min = -120; Rate = '-' }, @{ Min = 0.2; Rate = '$12.00' }
    @{ Min = -0.42; Rate = '-' }        # reopened 25 s after its first prompt (his round 3, on 8e4723f)
    @{ Min = -0.0005; Rate = '$12.00' } # a new one's first prompt can be stamped 0.03 s before its start
  ) {
    Reset-State (Join-Path $TestDrive "resumed$Min")
    $start = $script:KeptGone[0].GoneAt.AddMinutes(-30); $script:KeptGone[0].Session.startedAt = ([DateTimeOffset]$start).ToUnixTimeMilliseconds()
    $a = Join-Path $script:ProjectsDir "-a/$sid.jsonl"; New-Item -ItemType Directory -Force -Path (Split-Path $a) | Out-Null
    $ask = @{ type = 'user'; sessionId = $sid; timestamp = $start.AddMinutes($Min).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); message = @{ role = 'user'; content = 'do this' } } | ConvertTo-Json -Compress
    [IO.File]::WriteAllText($a, $ask + "`n" + (Reply 'done' 6) + "`n")
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $a }
    $r = Row
    "$($r.AGE) $($r.COST) $($r.RATE)" | Should -Be "30m00s `$6.00 $Rate"
  }

  # Asks: minutes from this start, and what the reply cost. This run closed 30 minutes after its start.
  It 'divides what this run cost by the time it ran: <Case>' -ForEach @(
    @{ Case = 'a session resumed twice'; Asks = @(-300, 100), @(-120, 50), @(1, 2), @(10, 4); Want = '30m00s $156.00 $12.00' }
    @{ Case = 'its first prompt 0.03 s before its start'; Asks = @(-120, 50), @(-0.0005, 6); Want = '30m00s $56.00 $12.00' }
    @{ Case = 'run once more after it closed, with no ctop to see it'; Asks = @(1, 6), @(40, 9); Want = '30m00s $15.00 $12.00' }
    @{ Case = 'nothing asked since it was resumed'; Asks = , @(-120, 50); Want = '30m00s $50.00 -' }
    @{ Case = 'its start not known'; Asks = @(-120, 50), @(1, 6); NoStart = $true; Want = '- $56.00 -' }
  ) {
    $keep = Get-EntryReader
    try {
      foreach ($reader in 'cs', 'rx') {
        if ($reader -eq 'cs' -and $keep -ne 'cs') { continue }   # no C# compiler here
        $script:EntryReader = $reader
        Reset-State (Join-Path $TestDrive "runs-$reader")
        $start = $script:KeptGone[0].GoneAt.AddMinutes(-30)
        $script:KeptGone[0].Session.startedAt = if (-not $NoStart) { ([DateTimeOffset]$start).ToUnixTimeMilliseconds() }
        Set-Runs $start $Asks
        $r = Row
        "$($r.AGE) $($r.COST) $($r.RATE)" | Should -Be $Want -Because "the $reader reader"
      }
    } finally { $script:EntryReader = $keep }
  }

  It 'gives a session resumed while ctop runs the rate of its new run, from its first cost on' {
    Reset-State (Join-Path $TestDrive 'resumedlive')
    $script:KeptGone = @(); $script:Departed = @{}
    $now = Get-Date; $first = $now.AddMinutes(-120); $second = $now.AddMinutes(-10)
    $s = [pscustomobject]@{ sessionId = $sid; pid = $PID; cwd = '/w'; kind = 'interactive'; name = 'g-one'; startedAt = ([DateTimeOffset]$first).ToUnixTimeMilliseconds() }
    $script:Roster = @($s)
    Set-Runs $second (, @(-109, 50))
    $r = Row; "$($r.COST) $($r.RATE)" | Should -Match '^\$50\.00 \$(25\.00|24\.99)$'
    $s = $s.PSObject.Copy(); $s.startedAt = ([DateTimeOffset]$second).ToUnixTimeMilliseconds(); $script:Roster = @($s)
    $r = Row; "$($r.COST) $($r.RATE)" | Should -Be '$50.00 -'   # resumed, its transcript as it was
    Set-Runs $second @(-109, 50), @(1, 6)
    $r = Row; "$($r.COST) $($r.RATE)" | Should -Match '^\$56\.00 \$3[56]\.\d\d$'
  }

  It 'keeps what each run cost in the saved scan state (<Prompts> prompts)' -ForEach @(
    @{ Prompts = 1; Asks = , @(1, 6) }, @{ Prompts = 2; Asks = @(-120, 50), @(1, 6) }   # one: a list of one must come back a list
  ) {
    Reset-State (Join-Path $TestDrive 'savedruns')
    $script:CacheDays = 2; $script:ScanCachePath = Join-Path $TestDrive 'savedruns.json'
    $start = $script:KeptGone[0].GoneAt.AddMinutes(-30); $script:KeptGone[0].Session.startedAt = ([DateTimeOffset]$start).ToUnixTimeMilliseconds()
    Set-Runs $start $Asks
    (Row).RATE | Should -Be '$12.00'
    Save-ScanCache; $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:GoneRows = @{}
    Load-ScanCache
    Mock New-ScanState { throw 'read again from the start' }
    (Row).RATE | Should -Be '$12.00' -Because 'read back'
  }

  It 'counts a subagent write that lands while the row is being built, once the row is checked again' {
    Reset-State (Join-Path $TestDrive 'race')
    $t = Join-Path $script:ProjectsDir "-w/$sid.jsonl"
    $agent = Join-Path $script:ProjectsDir "-w/$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($t, (Reply 'parent done') + "`n")
    [IO.File]::WriteAllText($agent, (Reply 'one' 1) + "`n")                                  # $1
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
    # the agent writes again after the build has scanned it, before the row is stored: the _LiveKids
    # Add-Member comes right after the row (and its _AgentCost) is built
    $script:appended = $false
    Mock Add-Member -ParameterFilter { $NotePropertyName -eq '_LiveKids' } {
      if (-not $script:appended) { $script:appended = $true; [IO.File]::AppendAllText($agent, (Reply 'two' 1) + "`n") }   # +$1
      $InputObject.PSObject.Properties.Add([psnoteproperty]::new('_LiveKids', $NotePropertyValue))
    }
    [double](Row)._AgentCost | Should -Be 1 -Because 'built from what was there when it was scanned'
    $script:appended | Should -BeTrue
    [double](Row)._AgentCost | Should -Be 2 -Because 'the next check must see the agent file changed since that scan'
  }

  It 'fills RECACHE where it fills CACHE: the session and its subagent' {
    Reset-State (Join-Path $TestDrive 'recache')
    # a live session this time (a gone one lists no subagents), with no process to look up
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; cwd = '/w'; kind = 'interactive'; name = 'g-one'; startedAt = 1793400000000 })
    $script:Departed = @{}; $script:KeptGone = @(); $script:ShowSubagents = $true; $script:KeepMin = 15
    $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}
    $script:Pricing = @(@{ Match = '^m$'; In = 5; W5 = 6.25; W1h = 10; Read = 0.5; Out = 25 })
    $ts = [DateTimeOffset]::UtcNow.AddMinutes(-10).ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    function Cached([string]$id, [long]$cr) {   # a call that read $cr tokens from a 1-hour cache and wrote 20,000
      '{"type":"assistant","sessionId":"' + $sid + '","timestamp":"' + $ts + '","message":{"id":"' + $id + '","model":"m","usage":{"input_tokens":0,' +
        '"cache_creation_input_tokens":20000,"cache_read_input_tokens":' + $cr + ',"cache_creation":{"ephemeral_1h_input_tokens":20000,"ephemeral_5m_input_tokens":0},"output_tokens":5}}}'
    }
    $t = Join-Path $script:ProjectsDir "-w/$sid.jsonl"
    $agent = Join-Path $script:ProjectsDir "-w/$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($t, (Cached 'msg_1' 200000) + "`n")       # 220,000 x $10/MTok
    [IO.File]::WriteAllText($agent, (Cached 'msg_2' 80000) + "`n")    # 100,000 x $10/MTok
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
    $rows = @(Build-Rows)
    $own = $rows | Where-Object { $_._SessionId -eq $sid -and -not $_._Parent } | Select-Object -First 1
    $kid = $rows | Where-Object { $_._Parent -eq $sid } | Select-Object -First 1
    $own.RECACHE | Should -Be '$2.20'
    $kid | Should -Not -BeNullOrEmpty
    $kid.RECACHE | Should -Be '$1.00'
  }

  # The launcher's Σ counts what a launched session cost. Its last reply can come after the last frame that showed it,
  # and with ended sessions hidden no later frame reads it.
  It 'reads the cost of a launched session once more as it leaves the roster (<Case>)' -ForEach @(
    @{ Case = 'the process that was launched'; Launched = '42'; Want = 0.54025 }   # (20,000 x $10 + 200,000 x $0.50 + 5 x $25) + (20,000 x $10 + 80,000 x $0.50 + 5 x $25), per million
    @{ Case = 'resumed since, in another process: not the launcher''s'; Launched = '41'; Want = 0.1 }
    @{ Case = 'its transcript emptied: what was seen last stays'; Launched = '42'; Want = 0.1; Emptied = $true }
    @{ Case = 'on a model with no price: a least amount'; Launched = '42'; Want = 0.1; Unpriced = $true }
  ) {
    Reset-State (Join-Path $TestDrive "leaves$Launched$Emptied$Unpriced")
    $script:Pricing = @(@{ Match = $(if ($Unpriced) { '^other$' } else { '^m$' }); In = 5; W5 = 6.25; W1h = 10; Read = 0.5; Out = 25 }); $All = $false
    function Reply([string]$id, [long]$cr) {
      '{"type":"assistant","sessionId":"' + $sid + '","timestamp":"2026-10-31T05:19:00Z","message":{"id":"' + $id + '","model":"m","usage":{"input_tokens":0,' +
        '"cache_creation_input_tokens":20000,"cache_read_input_tokens":' + $cr + ',"cache_creation":{"ephemeral_1h_input_tokens":20000,"ephemeral_5m_input_tokens":0},"output_tokens":5}}}'
    }
    $t = Join-Path $script:ProjectsDir "-w/$sid.jsonl"; $agent = Join-Path $script:ProjectsDir "-w/$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($t, (Reply 'msg_1' 200000) + "`n"); [IO.File]::WriteAllText($agent, (Reply 'msg_2' 80000) + "`n")
    if ($Emptied) { [IO.File]::WriteAllText($t, ''); [IO.File]::WriteAllText($agent, '') }
    Mock Update-TranscriptIndex { $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t } }
    Mock Write-ClosedLog { }; Mock Start-ProcPoll { }
    $script:ShowGone = $false; $script:Departed = @{}
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 42; cwd = '/w'; kind = 'interactive'; name = 'g-one' })
    $script:Launched = @{ $sid = @{ By = 'launcher'; Pid = $Launched; Cost = 0.1 } }
    $script:Poll = @{ Started = [Diagnostics.Stopwatch]::StartNew(); Registry = @() }
    try {
      Read-Roster | Should -BeTrue
      [math]::Round($script:Launched[$sid].Cost, 6), [bool]$script:Launched[$sid].Least | Should -Be @($Want, [bool]$Unpriced)
    } finally { $script:Launched = $null; $script:Roster = @(); $script:Departed = @{} }
  }

  # it went to the ended ones, and a ctop started later did not know whose it was
  It 'lists a claude -p run that ended under the session that launched it, also after ctop is started again' {
    Reset-State (Join-Path $TestDrive 'launched'); $All = $false; $script:ReadOnly = $script:RosterUnasked = $false; $script:KeepMin = 15; $script:Start = $null
    $script:Pricing = @(@{ Match = '^m$'; In = 1; W5 = 1; W1h = 1; Read = 1; Out = 1 }); $modes = $script:SortModes, $script:SortMode; $script:SortModes = @('activity'); $script:SortMode = 0
    foreach ($id in 'boss', $sid) { [IO.File]::WriteAllText((Join-Path $script:ProjectsDir "$id.jsonl"), (Reply 'done' 1000000) + "`n") }
    Mock Update-TranscriptIndex { foreach ($id in 'boss', $sid) { $script:TranscriptIndex[$id] = Get-Item -LiteralPath (Join-Path $script:ProjectsDir "$id.jsonl") } }; Mock Start-ProcPoll { }; Mock Get-Process { }
    $script:TranscriptIndex = @{}; Update-TranscriptIndex; $script:ClosedLogPath = Join-Path $TestDrive 'launched.jsonl'; $script:LoggedLaunches = @{}; $script:Launched = $null; $script:Departed = @{}
    $boss = [pscustomobject]@{ sessionId = 'boss'; pid = 42; cwd = '/w'; kind = 'interactive'; name = 'boss'; entrypoint = 'cli'; startedAt = 1793400000000 }
    $script:Roster = @($boss, [pscustomobject]@{ sessionId = $sid; pid = 43; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli'; startedAt = 1793400123456 })
    $script:LaunchedBy = @{ 43 = @{ SessPid = 42; JobPid = 9; Label = 'claude -p' } }
    function Frame { $script:KeptGone = @(Get-KeptDeparted $script:Departed (Get-Date) 15); $x = @(Sort-Rows @(Build-Rows)); Write-Launches; "$(@($x | ForEach-Object { $_.NAME }) -join ', '); $($x[0]._LaunchN) for `$$($x[0]._LaunchCost)" }
    try {
      $script:KeptGone = @(); Frame | Should -Be 'boss,   └ run-1; 1 for $1'
      $script:Poll = @{ Started = [Diagnostics.Stopwatch]::StartNew(); Registry = @($boss) }; Read-Roster | Should -BeTrue
      foreach ($n in 1, 2) { Frame | Should -Be 'boss,   └ run-1; 1 for $1' -Because "it has ended, frame $n" }
      $script:Departed = @{}; $script:Launched = $null; $script:LoggedLaunches = @{}; $script:GoneRows = @{}; $script:LaunchedBy = @{}; $script:HistoryFrom = [datetime]::MaxValue
      Import-ClosedHistory 15; foreach ($n in 1, 2) { Frame | Should -Be 'boss,   └ run-1; 1 for $1' -Because "ctop was started again, frame $n" }
      @(Read-ClosedLog | ForEach-Object { $_.sessionId }) | Should -Be @($sid)
    } finally {
      $script:Roster = @(); $script:Departed = @{}; $script:Launched = $null; $script:LoggedLaunches = @{}; $script:KeptGone = @(); $script:SortModes, $script:SortMode = $modes
      $script:ClosedLogPath = $null; $script:HistoryFrom = [datetime]::MaxValue; $script:ReadOnly = $true
    }
  }
  # one bad value stopped ctop: a number is made of each where the record is read
  It 'lists a session whose pid is no number (<Bad>)' -ForEach @(@{ Bad = 'abc' }, @{ Bad = 99999999999 }, @{ Bad = @(1, 2) }) {
    Reset-State (Join-Path $TestDrive ([guid]::NewGuid())); $All = $false
    Mock Update-TranscriptIndex { $script:TranscriptIndex = @{} }; Mock Start-ProcPoll { }; Mock Write-ClosedLog { }; Mock Get-Process { }
    $script:Departed = @{}; $script:KeptGone = @(); $script:Launched = $null; $script:ProcTable = @(); $script:Unsaved = @{}; $script:ShellOwner = @{}
    $script:JobCpuPrev = @{}; $script:ProcCpuPrev = @{}; $modes = $script:SortModes, $script:SortMode
    $script:SortModes = @('activity'); $script:SortMode = 0
    $script:Poll = @{ Started = [Diagnostics.Stopwatch]::StartNew()
                      Registry = @([pscustomobject]@{ sessionId = $sid; pid = $Bad; cwd = '/w'; kind = 'interactive'; name = 'one' }
                                   [pscustomobject]@{ sessionId = 'other'; pid = 2147483646; cwd = '/w'; kind = 'interactive'; name = 'two' }) }
    try {
      $null = Read-Roster; Update-JobMap
      @(Sort-Rows @(Build-Rows) | ForEach-Object { "$($_.NAME) $($_.PID)" } | Sort-Object) | Should -Be @('one -', 'two 2147483646')
    } finally { $script:Roster = @(); $script:Departed = @{}; $script:Launched = $null; $script:SortModes, $script:SortMode = $modes }
  }
  It 'indents a subagent by the depth its metadata gives (<Depth>), and as one the session launched where that is no sensible one' -ForEach @(
    @{ Depth = '2'; Cells = 4 }, @{ Depth = '"deep"'; Cells = 2 }, @{ Depth = '99999999999'; Cells = 2 }, @{ Depth = '-1'; Cells = 2 }, @{ Depth = '2.5'; Cells = 2 }
  ) {
    Reset-State (Join-Path $TestDrive ([guid]::NewGuid()))
    $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}; $script:ShowSubagents = $true; $script:KeepMin = 15
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; cwd = '/w'; kind = 'interactive'; name = 'one'; startedAt = 1793400000000 })
    $script:Departed = @{}; $script:KeptGone = @()
    $t = Join-Path $script:ProjectsDir "-w/$sid.jsonl"; $agent = Join-Path $script:ProjectsDir "-w/$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($t, (Reply 'parent') + "`n"); [IO.File]::WriteAllText($agent, (Reply 'child') + "`n")
    [IO.File]::WriteAllText(($agent -replace 'jsonl$', 'meta.json'), '{"agentType":"Explore","toolUseId":"toolu_1","spawnDepth":' + $Depth + '}')
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
    @(Build-Rows | ForEach-Object { $_.NAME }) | Should -Be @('one', "$(' ' * $Cells)└ Explore (a1)")
  }

  # claude -p --no-session-persistence: every cell a transcript fills was blank, and what the run cost was in no total
  It 'says of a running claude -p that saves no transcript what its command line tells' {
    Reset-State (Join-Path $TestDrive 'unsaved'); $script:TranscriptIndex = @{}
    $script:Departed = @{}; $script:KeptGone = @(); Mock Get-Process { }
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 0; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli'; status = 'busy' })
    $script:Roster[0].pid = 2147483646; $script:Unsaved = @{ 2147483646 = @{ Model = 'opus-5-6' } }
    $r = Row
    "$($r.VIA) | $($r.MODEL) | $($r.'LAST ACTION') | $($r.COST)" | Should -Be 'claude -p | opus-5-6 | one prompt, saves no transcript | -'
  }
  # what a normal row has, for one with --output-format json or text: nothing of it is on disk until it ends
  It 'fills what the command line and the running command tell of a claude -p run (<Case>)' -ForEach @(
    @{ Case = 'no command of its own running'; Jobs = @(); State = 'thinking'; Last = 'one prompt, saves no transcript'; Full = '' }
    @{ Case = 'a Bash command'; Jobs = @(@{ Kind = 'bash'; Full = "ping  -n 25`n127.0.0.1"; Label = 'ping'; Pid = 7; Since = (Get-Date).AddSeconds(-9) }); State = 'working'; Last = 'Bash ping -n 25 127.0.0.1'; Full = 'Bash ping -n 25 127.0.0.1' }
    @{ Case = 'a PowerShell command, whose text cannot be read'; Jobs = @(@{ Kind = 'ps'; Full = ''; Label = 'PING.EXE -n 25'; Pid = 7; Since = (Get-Date).AddSeconds(-9) }); State = 'working'; Last = 'PowerShell PING.EXE -n 25'; Full = 'PowerShell PING.EXE -n 25' }
  ) {
    Reset-State (Join-Path $TestDrive 'told'); $script:TranscriptIndex = @{}; $script:Departed = @{}; $script:KeptGone = @(); Mock Get-Process { }; Mock Get-WindowWidth { 160 }
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 2147483646; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli'; status = 'busy'; startedAt = [DateTimeOffset]::UtcNow.AddSeconds(-300).ToUnixTimeMilliseconds() })
    $script:Unsaved = @{ 2147483646 = @{ Model = 'opus-5-6'; Title = 'Say which is best'; Effort = 'high' } }
    $script:JobMap = @{ 2147483646 = @{ Jobs = $Jobs; Helpers = 0; Hooks = @() } }
    $r = Row
    "$($r.TITLE) | $($r.STATE) | $($r.'LAST ACTION') | $($r._Act.LastFull) | $($r.TURNS) | $($r.TURN) | $($r.CTX)" | Should -Be "Say which is best | $State | $Last | $Full | 1 | 5m | -"
    Get-ThinkingLevel $r._Act | Should -Be 'high'
    $peek = @(Get-PeekText $r) -join "`n"
    $peek | Should -Match '(?m)^  TRANSCRIPT   none: the run was started with --no-session-persistence'
    $peek | Should -Not -Match 'resume' -Because 'nothing is saved to resume'
    ($peek -replace '\s+', ' ') | Should -Match ' COST not known while it runs' -Because 'it said "- at list price", and 0 tokens'
    $peek | Should -Not -Match 'tokens: in'
    if ($Jobs) { $peek | Should -Match '(?m)^  LAST ACTION  running .*pid 7'; $peek | Should -Not -Match '(?m)^  JOBS' }
    Get-ResumeCommand $r | Should -Be ''
  }
  # its subagents write no transcript either, but their .meta.json is there (3 of 3 in free runs, 23 Dec 2026)
  It 'lists the subagents of a claude -p run that saves no transcript' {
    Reset-State (Join-Path $TestDrive 'agents'); $script:TranscriptIndex = @{}; $script:Departed = @{}; $script:KeptGone = @(); $script:MetaCache = @{}; $script:AgentBorn = @{}; $script:KeepMin = 15; Mock Get-Process { }; Mock Get-WindowWidth { 160 }
    $script:ShowSubagents = $true; $dir = Join-Path $script:ProjectsDir "p/$sid/subagents"; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    function Agent([string]$id, [string]$more, [int]$ago) {
      $f = Join-Path $dir "agent-$id.meta.json"; [IO.File]::WriteAllText($f, '{"agentType":"Explore","description":"Look at ' + $id[0] + '","spawnDepth":1,"requestShape":"foreground","model":"claude-opus-5-6"' + $more + '}')
      [IO.File]::SetCreationTimeUtc($f, [datetime]::UtcNow.AddMinutes(-$ago - 1)); [IO.File]::SetLastWriteTimeUtc($f, [datetime]::UtcNow.AddMinutes(-$ago))
    }
    Agent 'aaaaaaaaaa1' '' 40; Agent 'bbbbbbbbbb1' ',"finished":true' 2; Agent 'cccccccccc1' ',"finished":true' 40
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 2147483646; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli'; status = 'busy'; startedAt = [DateTimeOffset]::UtcNow.AddSeconds(-3000).ToUnixTimeMilliseconds() })
    $script:Unsaved = @{ 2147483646 = @{ Model = 'opus-5-6'; Title = 'Say which is best'; Effort = 'high' } }
    $kids = @(Build-Rows | Where-Object { $_._Parent } | Sort-Object NAME)
    @($kids | ForEach-Object { "$(([string]$_.NAME).Trim()) | $($_.TITLE) | $($_.STATE) | $($_.MODEL) | $($_.'LAST ACTION') | $($_.CTX) | $($_.TOOLS) | $($_.COST)" }) |
      Should -Be @('└ Explore (aaaaaaaa) | Look at a | thinking | opus-5-6 | saves no transcript | - | - | -', '└ Explore (bbbbbbbb) | Look at b | stopped | opus-5-6 | saves no transcript | - | - | -')
    if (-not $IsLinux) { "$($kids[0].AGE) $($kids[0].TURN)" | Should -Be '41m 41m' }   # .NET gives no creation time there
    # Claude Code makes the file anew as the agent ends: how long it ran is known only of one seen running
    "$($kids[1].AGE) $($kids[1].TURN)" | Should -Be '- '
    Agent 'bbbbbbbbbb1' '' 5; $null = Build-Rows; Agent 'bbbbbbbbbb1' ',"finished":true' 2
    $was = @(Build-Rows | Where-Object { $_.NAME -like '*bbbbbbbb*' })[0]
    if (-not $IsLinux) { "$($was.STATE) $($was.AGE)" | Should -Be 'stopped 4m' }
    $peek = @(Get-PeekText $kids[0]) -join "`n"
    $peek | Should -Match '(?m)^  TRANSCRIPT   none: '
    $peek | Should -Match '(?m)^  COST         not known: it is in its run''s'
    $peek | Should -Match '(?m)^  LAST WRITE   -'
    $peek | Should -Not -Match 'resume|\.jsonl|tokens: in'
    Get-ResumeCommand $kids[0] | Should -Be ''
    (Format-Contact $kids[0] 'box') | Should -Match '(?m)^Agent ID: +aaaaaaaaaa1$'; (Format-Contact $kids[0] 'box') | Should -Not -Match 'Transcript'
    # with a transcript, it is an agent like any other, once
    [IO.File]::WriteAllText((Join-Path $dir 'agent-aaaaaaaaaa1.jsonl'), '{"type":"user","message":{"role":"user","content":"go"},"timestamp":"2026-12-23T10:00:00Z"}' + "`n")
    @(Build-Rows | Where-Object { $_._Parent -and $_.NAME -like '*aaaaaaaa*' }).Count | Should -Be 1
  }
  It 'fills a claude -p run''s row from its stream-json output, as it grows' {
    Reset-State (Join-Path $TestDrive 'stream'); $script:TranscriptIndex = @{}; $script:Departed = @{}; $script:KeptGone = @(); Mock Get-Process { }; Mock Get-WindowWidth { 160 }
    $script:Pricing = @(@{ Match = '^claude-m$'; In = 5; W5 = 6.25; W1h = 10; Read = 0.5; Out = 25 })
    $out = Join-Path $TestDrive 'stream/out.jsonl'
    function At([int]$ago) { [DateTimeOffset]::UtcNow.AddSeconds(-$ago).ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
    function Say([string]$id, [string]$content, [int]$read, [int]$ago, [string]$parent = 'null') {
      '{"type":"assistant","message":{"id":"' + $id + '","type":"message","role":"assistant","model":"claude-m","content":[' + $content + '],"usage":{"input_tokens":10,"cache_creation_input_tokens":2000,"cache_read_input_tokens":' + $read + ',"cache_creation":{"ephemeral_1h_input_tokens":2000,"ephemeral_5m_input_tokens":0},"output_tokens":1}},"parent_tool_use_id":' + $parent + ',"session_id":"' + $sid + '","timestamp":"' + (At $ago) + '"}'
    }
    function Tool([string]$id, [string]$cmd) { '{"type":"tool_use","id":"' + $id + '","name":"Bash","input":{"command":"' + $cmd + '"}}' }
    $result = '{"type":"user","message":{"role":"user","content":[{"tool_use_id":"t1","type":"tool_result","content":"ok"}]},"parent_tool_use_id":null,"session_id":"' + $sid + '","timestamp":"' + (At 200) + '"}'
    [IO.File]::WriteAllText($out, '{"type":"system","subtype":"init","cwd":"/w","session_id":"' + $sid + '","model":"claude-m"}' + "`n" + (Say 'msg_1' (Tool 't1' 'make') 30000 250) + "`n")
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 2147483646; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli'; status = 'busy'; startedAt = [DateTimeOffset]::UtcNow.AddSeconds(-300).ToUnixTimeMilliseconds() })
    $script:Unsaved = @{ 2147483646 = @{ Model = 'opus'; Title = 'Say which is best'; Effort = 'high'; Stream = (Find-OutputStream $sid (Split-Path $out) (Get-Date).AddMinutes(-9)) } }
    $r = Row
    "$($r.TITLE) | $($r.STATE) | $($r.'LAST ACTION') | $($r.CTX) | $($r.CACHE) | $($r.TOOLS) | $($r.TURNS) | $($r.TURN) | $($r.MODEL) | $($r.COST)" | Should -Be 'Say which is best | working | Bash make | 32K | 56m | 1 | 1 | 5m | m | $0.04+'
    $r.RATE | Should -Match '^\$0\.4\d\+$'
    # a subagent's calls come in the same stream: they count in the cost, as the run's own result counts them, and nowhere else
    [IO.File]::AppendAllText($out, $result + "`n" + (Say 'msg_2' (Tool 't2' 'test') 50000 100) + "`n" + (Say 'msg_3' (Tool 't3' 'find') 90000 90 '"t2"') + "`n")
    $r = Row
    "$($r.STATE) | $($r.'LAST ACTION') | $($r.CTX) | $($r.TOOLS) | $($r._Act.CacheR) | $($r.COST)" | Should -Be 'working | Bash test | 52K | 2 | 170000 | $0.15+'
    $peek = @(Get-PeekText $r) -join "`n"
    $peek | Should -Match 'LAST WRITE +\S+ ago, to its output'
    $peek | Should -Match ([regex]::Escape('out.jsonl'))
    $peek | Should -Match '  out 3\+  ' -Because 'they are as each reply began'
    $peek | Should -Not -Match 'resume'
    # its running command, and a background one, are known by their calls
    $script:JobMap = @{ 2147483646 = @{ Helpers = 0; Hooks = @(); Jobs = @(foreach ($j in @('make', -249, 6), @('test', -99, 7)) { @{ Kind = 'bash'; Label = $j[0]; Full = $j[0]; Since = (Get-Date).AddSeconds($j[1]); Pid = $j[2] } }) } }
    $peek = @(Get-PeekText (Row)) -join "`n"; $script:JobMap = @{}
    $peek | Should -Match '(?m)^  LAST ACTION  running .*pid 7'; $peek | Should -Match '(?m)^  JOBS .*\r?\n?.*pid 6'
    # several runs in one call, their output not redirected: one file has the records of all, and a row its own run's
    [IO.File]::AppendAllText($out, (('{"type":"system","subtype":"init","cwd":"/x","session_id":"' + $sid + '"}'), (Say 'msg_8' (Tool 't8' 'theirs') 70000 80), ('{"type":"later","cwd":"/x","session_id":"' + $sid + '"}') -join "`n").Replace($sid, 'another') + "`n")
    $r = Row
    "$($r.STATE) | $($r.'LAST ACTION') | $($r.CTX) | $($r.TOOLS) | $($r._Act.CacheR) | $($r.COST) | $($r.CWD)" | Should -Be "working | Bash test | 52K | 2 | 170000 | `$0.15+ | $(Normalize-Path '/w')"
    # two calls made at once, and the later one done: the first still runs
    [IO.File]::AppendAllText($out, $result.Replace('t1', 't2') + "`n" + (Say 'msg_4' ((Tool 't4' 'make slow') + ',' + (Tool 't5' 'fast')) 60000 70) + "`n" + $result.Replace('t1', 't5') + "`n")
    $r = Row
    "$($r.STATE) | $($r.'LAST ACTION') | $($r._Act.LastFull)" | Should -Be 'working | Bash make slow | Bash make slow'
  }
  It 'says of a claude -p run whose stream has no reply yet that its cost is not known, not that it is nothing' {
    Reset-State (Join-Path $TestDrive 'early'); $script:TranscriptIndex = @{}; $script:Departed = @{}; $script:KeptGone = @(); Mock Get-Process { }; Mock Get-WindowWidth { 160 }
    $out = Join-Path $TestDrive 'early/out.jsonl'; [IO.File]::WriteAllText($out, '{"type":"system","subtype":"init","cwd":"/w","session_id":"' + $sid + '"}' + "`n")
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 2147483646; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli'; status = 'busy' })
    $script:Unsaved = @{ 2147483646 = @{ Model = 'opus'; Title = 'Say which is best'; Stream = (Find-OutputStream $sid (Split-Path $out) (Get-Date).AddMinutes(-9)) } }
    $peek = @(Get-PeekText (Row)) -join "`n"
    $peek | Should -Match '(?m)^  COST         not known yet'
    $peek | Should -Not -Match 'tokens: in'
    # a reply by a model whose prices are not known: its tokens are
    [IO.File]::AppendAllText($out, '{"type":"assistant","message":{"id":"m1","role":"assistant","model":"another","content":[{"type":"text","text":"hi"}],"usage":{"input_tokens":1000,"output_tokens":7}},"parent_tool_use_id":null,"session_id":"' + $sid + '","timestamp":"2026-12-23T10:00:00Z"}' + "`n")
    (@(Get-PeekText (Row)) -join "`n") | Should -Match 'tokens: in 1000  out 7\+'
  }
  It 'puts a run that goes on without its shell under its session, and not one that you talk to (while starting: <Starting>)' -ForEach @(@{ Starting = $false }, @{ Starting = $true }) {
    Reset-State (Join-Path $TestDrive ([guid]::NewGuid())); $script:TranscriptIndex = $script:LiveRead = @{}; $script:Departed = @{}; $script:KeptGone = @(); Mock Get-Process { }
    $script:Unsaved = @{}; $script:LaunchedBy = @{}; foreach ($i in 11, 12, 13) { $script:LaunchedBy[$i] = @{ SessPid = 10; JobPid = 20; Label = 'batch'; Left = $i -ne 13 } }
    $script:Roster = @(foreach ($x in @(11, 'sdk-cli'), @(12, 'cli'), @(13, 'cli')) { [pscustomobject]@{ sessionId = "s$($x[0])"; pid = $x[0]; cwd = '/w'; kind = 'interactive'; name = "n$($x[0])"; status = 'idle'; entrypoint = $x[1] } })
    try {
      if ($Starting) { $script:Start = 'live' }
      @(Build-Rows | ForEach-Object { "$($_.NAME) $($_._LaunchedBy.SessPid)" }) | Should -Be @('n11 10', 'n12 ', 'n13 10') -Because 'the shell of the third still runs'
    } finally { $script:Start = $null; $script:Roster = @(); $script:LiveRead = @{}; $script:LaunchedBy = @{} }
  }
  # each look for one process lists all of them on Windows: 6 ms for each session, up to four times a second
  It 'asks for the processes once for all sessions, and gives each its own figures (while starting: <Starting>)' -ForEach @(@{ Starting = $false }, @{ Starting = $true }) {
    Reset-State (Join-Path $TestDrive ([guid]::NewGuid())); $script:TranscriptIndex = $script:LiveRead = @{}; $script:Departed = @{}; $script:KeptGone = @(); $script:Listings = 0
    Mock Get-Process { $script:Listings++; foreach ($i in 11, 12, 14) { if (-not $Id -or $Id -contains $i) { [pscustomobject]@{ Id = $i; CPU = $(if ($i -lt 14) { $i / 4 } else { $null }); WorkingSet64 = $i * 1MB } } } }
    $script:Roster = @(foreach ($i in 11, 12, 13, 14) { [pscustomobject]@{ sessionId = "s$i"; pid = $i; cwd = '/w'; kind = 'interactive'; name = "n$i"; status = 'idle' } }) + [pscustomobject]@{ sessionId = 's0'; cwd = '/w'; kind = 'interactive'; name = 'none' }
    try {
      if ($Starting) { $script:Start = 'live' }
      @(Build-Rows | ForEach-Object { "$($_.NAME) $($_.'CPU(s)') $($_.'MEM(MB)')" }) | Should -Be @("n11 $(2.8) 11", 'n12 3 12', 'n13 - -', 'n14 - 14', 'none - -') -Because 'the third has ended, the fourth''s CPU time cannot be read, and the last one''s process is not known'
    } finally { $script:Start = $null; $script:Roster = @(); $script:LiveRead = @{} }
    $script:Listings | Should -Be 1
  }
  It 'gives an ended session no figures of a process that has its PID now' {
    Reset-State (Join-Path $TestDrive 'pidagain'); $script:TranscriptIndex = @{}; Mock Get-Process { [pscustomobject]@{ Id = 1; CPU = 7.5; WorkingSet64 = 9MB } }
    $r = Row
    "$($r.NAME) $($r.'CPU(s)') $($r.'MEM(MB)')" | Should -Be 'g-one - -'
  }
  It 'reads a transcript''s own records, whatever a tool''s input or result in it names' {
    Reset-State (Join-Path $TestDrive 'names'); $script:Departed = @{}; $script:KeptGone = @(); Mock Get-Process { }
    $t = Join-Path $script:ProjectsDir "-w/$sid.jsonl"; New-Item -ItemType Directory -Force -Path (Split-Path $t) | Out-Null
    [IO.File]::WriteAllText($t, '{"type":"assistant","sessionId":"' + $sid + '","message":{"id":"m1","role":"assistant","model":"claude-m","content":[{"type":"tool_use","id":"t1","name":"Relay","input":{"parent_tool_use_id":"x","session_id":"y"}}],"usage":{"input_tokens":33000,"output_tokens":3}},"timestamp":"2026-12-23T10:00:00Z"}' + "`n")
    $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 42; cwd = '/w'; kind = 'interactive'; name = 'one'; entrypoint = 'cli'; status = 'busy' })
    $r = Row
    "$($r.'LAST ACTION') | $($r.CTX) | $($r.TOOLS)" | Should -Match '^Relay.* \| 33K \| 1$'
  }
  # `claude agents` still lists a run that has just ended, with its registry entry gone already (3 of 3 in a trial on
  # 23 Dec 2026): it lost its entrypoint in its last poll, and with it, that it was a claude -p run
  It 'keeps what a session runs in, and its peer ID, when its registry entry goes before it does' {
    Reset-State (Join-Path $TestDrive 'lastpoll'); $script:TranscriptIndex = @{}; $All = $false; $ConfigDir = Join-Path $TestDrive 'lastpoll/none'
    Mock Update-TranscriptIndex { }; Mock Start-ProcPoll { }; Mock Write-ClosedLog { }
    $script:Departed = @{}
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 42; kind = 'interactive'; entrypoint = 'sdk-cli'; messagingSocketPath = '/tmp/s' })
    $done = [pscustomobject]@{ HasExited = $true; ExitCode = 0 }; $done | Add-Member -MemberType ScriptMethod -Name Dispose -Value { }
    $script:Poll = @{ Started = [Diagnostics.Stopwatch]::StartNew(); Proc = $done; Err = @{ IsCompleted = $false }
                      Out = @{ IsCompleted = $true; Result = '[{"sessionId":"' + $sid + '","pid":42,"kind":"interactive","status":"busy"}]' } }
    try {
      Read-Roster | Should -BeTrue
      "$($script:Roster[0].entrypoint) $($script:Roster[0].messagingSocketPath) $($script:Roster[0].status)" | Should -Be 'sdk-cli /tmp/s busy'
    } finally { $script:Roster = @(); $script:Departed = @{} }
  }
  It 'drops one from the table as it ends, with its cost by its own output in its launcher''s total and in the closed log (<Case>)' -ForEach @(
    @{ Case = 'found'; Cost = 1.25 }
    @{ Case = 'not found'; Cost = $null }
  ) {
    Reset-State (Join-Path $TestDrive "ends$Cost"); $script:TranscriptIndex = @{}; $All = $false
    Mock Update-TranscriptIndex { }; Mock Start-ProcPoll { }; $script:Told = $Cost; Mock Get-OutputCost { $script:Told }
    $script:ClosedLogPath = Join-Path $TestDrive "ends$Cost.jsonl"; $script:ReadOnly = $false
    $script:Departed = @{}
    $script:Roster = @([pscustomobject]@{ sessionId = $sid; pid = 42; cwd = '/w'; kind = 'interactive'; name = 'run-1'; entrypoint = 'sdk-cli' }
                       [pscustomobject]@{ sessionId = 'other'; pid = 43; cwd = '/w'; kind = 'interactive'; name = 'two'; entrypoint = 'cli' })
    $script:Launched = @{ $sid = @{ By = 'launcher'; Pid = '42'; Cost = $null; Least = $true } }
    $script:Poll = @{ Started = [Diagnostics.Stopwatch]::StartNew(); Registry = @() }
    try {
      Read-Roster | Should -BeTrue
      @($script:Departed.Keys) | Should -Be @('other') -Because 'nothing is left of the run to read or resume'
      Should -Invoke Get-OutputCost -Times 1 -Exactly
      $script:Launched[$sid].Cost | Should -Be $Cost
      [bool]$script:Launched[$sid].Least | Should -Be ($null -eq $Cost) -Because 'its own result is the whole of it'
      $log = @(Read-ClosedLog)
      @($log | ForEach-Object { $_.sessionId } | Sort-Object) | Should -Be @($sid, 'other')
      ($log | Where-Object { $_.sessionId -eq $sid }).cost | Should -Be $Cost
      # the next start of ctop reads the log
      $script:Roster = @(); $script:Departed = @{}; $script:HistoryFrom = [datetime]::MaxValue
      Import-ClosedHistory 15; @($script:Departed.Keys) | Should -Be @('other')
      # one that saved its transcript is listed as any other
      $t = Join-Path $script:ProjectsDir "$sid.jsonl"; [IO.File]::WriteAllText($t, (Reply 'done') + "`n"); $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
      $script:Departed = @{}; $script:HistoryFrom = [datetime]::MaxValue
      Import-ClosedHistory 15; @($script:Departed.Keys | Sort-Object) | Should -Be @($sid, 'other')
    } finally { $script:Launched = $null; $script:Roster = @(); $script:Departed = @{} }
  }
}

# A frame builds gone rows for GoneBuildMs, one at least: here for no time at all (GoneBuildMs 0).
Describe 'Build-Rows: a gone row is built on every frame, however long the frame has taken' {
  BeforeAll {
    Mock Get-GitInfo { @{} }
    function Reset-Gone([int]$n) {
      $script:ProjectsDir = Join-Path $TestDrive 'none'
      $script:KeptGone = @(for ($i = 1; $i -le $n; $i++) { @{ Session = [pscustomobject]@{ sessionId = "g$i"; pid = $i; cwd = '/w'; kind = 'interactive'; name = "gone $i"; startedAt = 1793400000000 }; GoneAt = (Get-Date).AddMinutes(-$i); Cleared = $false; Successor = '' } })
      $script:Departed = @{}; foreach ($k in $script:KeptGone) { $script:Departed[$k.Session.sessionId] = $k }
      $script:Roster = @(); $script:ShowGone = $true; $script:ShowSubagents = $false
      $script:GoneRows = @{}; $script:AgentRows = @{}; $script:History = @{}; $script:HistoryAt = $script:GoneCheckedAt = $script:RosterAt = Get-Date
      $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
      $script:TranscriptIndex = @{}; $script:AgentFiles = @{}; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}; $script:SidecarCache = @{}; $script:LaunchedBy = @{}; $script:JobMap = @{}; $script:SpawnerCache = @{}
      $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:Pricing = @()
      $script:ClineRows = $script:CopilotRows = $script:CopilotCliRows = @()
      $script:GoneBuildMs = 0
    }
  }
  It 'builds one Claude Code row a frame, newest first, until all are in' {
    Reset-Gone 3
    @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('g1')
    $script:GonePending | Should -Be 2
    @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('g1', 'g2')
    @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('g1', 'g2', 'g3')
    $script:GonePending | Should -Be 0
  }
  # the owner's start, 24 Dec 2026: 16 live sessions took 0.4 to 1 s of each frame, and 29 ended ones of 10 to 30 ms each came one a frame
  It 'counts only the time that gone rows take, not that of the live ones before them' {
    Reset-Gone 4; $script:GoneBuildMs = 1000
    $script:Roster = @([pscustomobject]@{ sessionId = 'l1'; cwd = '/slow'; kind = 'interactive'; name = 'live'; startedAt = 1793400000000 })
    Mock Get-GitInfo { if ($dir -match 'slow') { Start-Sleep -Milliseconds 1100 }; @{} }
    @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('l1', 'g1', 'g2', 'g3', 'g4'); $script:GonePending | Should -Be 0
  }
  It 'still shows live sessions alone on the frame that first has them in full' {
    Reset-Gone 2
    $script:Roster = @([pscustomobject]@{ sessionId = 'l1'; cwd = '/w'; kind = 'interactive'; name = 'live'; startedAt = 1793400000000 }); $script:Start = 'live'; $script:LiveRead = @{}; $script:LiveBuildMs = 2000
    try { @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('l1') } finally { $script:Start = $null }
  }
  It 'builds one row a frame of the other agents'' too, though a Claude Code one was built' {
    Reset-Gone 1
    $script:CopilotRows = @(foreach ($id in 'c1', 'c2') { @{ Act = @{ SessionId = $id }; GoneAt = Get-Date; Written = Get-Date; Running = $false; Cwd = ''; File = [IO.FileInfo]"$id.json" } })
    Mock New-CopilotRow { [pscustomobject]@{ _SessionId = $e.Act.SessionId; _Agent = 'copilot' } }
    @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('g1', 'c1')
    @(foreach ($r in @(Build-Rows)) { $r._SessionId }) | Should -Be @('g1', 'c1', 'c2')
  }
}

Describe 'the feed list' {
  # a name that is wrong here is read as nothing, with no error: the feed's rows, or its "not read yet", would never show
  It 'names only variables and functions that are there, and the agent its rows carry' {
    $set = @($ctopAst.EndBlock.Statements | Where-Object { $_.GetType().Name -eq 'AssignmentStatementAst' } | ForEach-Object { $_.Left.Extent.Text })
    foreach ($feed in (Get-Feeds)) {
      foreach ($k in 'Rows', 'At', 'Pending', 'Budget') { $set | Should -Contain "`$script:$($feed[$k])" -Because "it is $($feed.Agent)'s $k" }
      foreach ($k in 'Poll', 'Row', 'Peek') { Get-Command -CommandType Function -Name $feed[$k] -ErrorAction Ignore | Should -Not -BeNullOrEmpty -Because "$($feed.Agent)'s $k is $($feed[$k])" }
      $tag = (Get-Command $feed.Row).ScriptBlock.Ast.FindAll({ param($n) $n.GetType().Name -eq 'HashtableAst' }, $true).KeyValuePairs | Where-Object { [string]$_.Item1 -eq '_Agent' }
      @($tag | ForEach-Object { [string]$_.Item2 }) | Should -Be "'$($feed.Agent)'"
    }
  }
  It 'polls, builds rows and peeks, and supplies a resume command from one added entry' -Tag 'Step5Witness' {
    $feeds = Get-Feeds -ErrorAction Stop
    @($feeds | ForEach-Object { $_.Agent }) | Should -Be @('cline', 'copilot', 'copilot-cli')
    Mock Start-RosterPoll { }; Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Write-SwallowedErrors { }; Mock Build-Footer { @{ Line = ''; Items = @() } }
    Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }
    $now = Get-Date; $RosterInterval = 30
    $script:RosterAt = $script:Poll = $script:PollAt = $script:PollFail = $null
    $script:ClinePending = $script:CopilotPending = $script:CopilotCliPending = 0
    $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = $now
    $script:ClineRows = $script:CopilotRows = $script:CopilotCliRows = @()
    $script:Roster = @(); $script:Departed = @{}; $script:GoneRows = @{}; $script:AgentRows = @{}
    $script:HistoryAt = $script:GoneCheckedAt = $now; $script:ReadOnly = $true
    $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
    Mock Sort-Rows { $rows }; Mock Render-Table { Get-EmptyTable }
    $script:FixedSize = @{ W = 100; H = 30 }
    $script:TestFeedRows = @(); $script:TestFeedAt = $now; $script:TestFeedPending = 0; $script:TestFeedCalls = @()
    $entry = @{
      Agent = 'fourth'; Rows = 'TestFeedRows'; At = 'TestFeedAt'; Pending = 'TestFeedPending'
      Budget = 'TestFeedBuildMs'; PendingFiles = 'fourth feed file(s)'
      Poll = {
        $script:TestFeedCalls += $script:TestFeedPending
        $script:TestFeedAt = Get-Date
        $script:TestFeedPending = 0
        $script:TestFeedRows = @(@{ Id = 'a'; M = 'not a Cline manifest' }, @{ Id = 'b' })
      }
      Row = { param($entry, $sample) [pscustomobject]@{ _Agent = 'fourth'; _SessionId = $entry.Id; NAME = "built $($entry.Id)"; STATE = 'idle' } }
      Peek = { param($r) return ,@('fourth feed peek', "id $($r._SessionId)") }
      Resume = { param($r) "fourth reconnect $($r._SessionId)" }
    }
    $feeds.Add($entry)
    try {
      $view = New-View
      $null = Invoke-Frame $view
      $script:TestFeedCalls.Count | Should -Be 0

      $script:TestFeedPending = 2
      $null = Invoke-Frame $view
      $script:TestFeedCalls | Should -Be @(2)
      $script:TestFeedPending | Should -Be 0

      $script:TestFeedAt = $now.AddSeconds(-31)
      $null = Invoke-Frame $view
      $script:TestFeedCalls | Should -Be @(2, 0)

      $view.Actions = @('poll')
      $null = Invoke-Frame $view
      $script:TestFeedCalls | Should -Be @(2, 0, 0)

      $rows = @(Build-Rows)
      $rows.NAME | Should -Be @('built a', 'built b')
      $rows._Agent | Should -Be @('fourth', 'fourth')
      (Build-Peek $rows[0]) | Should -Be @('fourth feed peek', 'id a')
      Get-ResumeCommand $rows[0] | Should -Be 'fourth reconnect a'
    } finally {
      [void]$feeds.Remove($entry)
      $script:FixedSize = $null
    }
  }
}

# A background job's row: Build-Rows with a session that is live (pid = this process) and a job list
# put in $script:JobMap, as Update-JobMap leaves it. A job shows as a child row only where ctop already
# says its owner is waiting on its jobs (awaiting job / awaiting N jobs / polling after the turn).
Describe 'Build-Rows: a background job''s row' {
  BeforeAll {
    Mock Get-GitInfo { @{} }
    # Import-Ctop defines functions only: take the wait-loop pattern from ctop.ps1 as it stands
    $line = Get-Content (Join-Path (Split-Path $PSScriptRoot) 'ctop.ps1') | Where-Object { $_ -like '$script:PollRx = *' } | Select-Object -First 1
    . ([scriptblock]::Create($line))
    $sid = 'j1'
    $t0 = [DateTimeOffset]::UtcNow.AddMinutes(-20)
    function At([int]$sec) { $t0.AddSeconds($sec).ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
    function Rec($o) { $o | ConvertTo-Json -Compress -Depth 8 }
    function Say([string]$text, [int]$sec, [string]$who = $sid) {
      Rec @{ type = 'assistant'; sessionId = $who; timestamp = (At $sec); message = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'text'; text = $text }) } }
    }
    function Bash([string]$cmd, [int]$sec, [string]$id, [string]$who = $sid) {
      Rec @{ type = 'assistant'; sessionId = $who; timestamp = (At $sec); message = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'tool_use'; id = $id; name = 'Bash'; input = @{ command = $cmd } }) } }
    }
    function Result([string]$id, [int]$sec, [string]$who = $sid) {
      Rec @{ type = 'user'; sessionId = $who; timestamp = (At $sec); message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = $id; content = 'started' }) } }
    }
    function Job([double]$sec, [int]$jobPid, [string]$label) {
      @{ Label = $label; Since = $t0.AddSeconds($sec).LocalDateTime; Pid = $jobPid; Now = 'python.exe'; Cpu = 1.6; Via = ''; Kind = 'bash' }
    }
    function Reset-Live([string]$root, [string[]]$lines, [object[]]$jobs, $status = $null) {
      $script:ProjectsDir = Join-Path $root 'projects'
      $t = Join-Path $script:ProjectsDir "-w/$sid.jsonl"
      New-Item -ItemType Directory -Force -Path (Split-Path $t) | Out-Null
      [IO.File]::WriteAllText($t, ($lines -join "`n") + "`n")
      $script:TranscriptIndex = @{ $sid = Get-Item -LiteralPath $t }
      $entry = [pscustomobject]@{ sessionId = $sid; pid = $PID; cwd = '/w'; kind = 'interactive'; name = 'j-one'; startedAt = $t0.AddMinutes(-60).ToUnixTimeMilliseconds() }
      if ($status) { $entry | Add-Member -NotePropertyName status -NotePropertyValue $status }
      $script:Roster = @($entry)
      $script:Departed = @{}; $script:KeptGone = @(); $script:ShowGone = $true; $script:ShowSubagents = $true; $script:ShowJobs = $true; $script:KeepMin = 15
      $script:GoneRows = @{}; $script:History = @{}; $script:HistoryAt = Get-Date
      $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
      $script:GoneCheckedAt = Get-Date; $script:GoneBuildMs = 60000
      $script:AgentFiles = @{}; $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}; $script:SidecarCache = @{}; $script:RosterAt = Get-Date; $script:SpawnerCache = @{}
      $script:MetaCache = @{}; $script:MetaWrite = @{}; $script:MetaMiss = @{}
      $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; $script:PriceVer = 2; $script:ScanVer = 2
      $script:Pricing = @(@{ Match = '^m$'; In = 1; W5 = 0; W1h = 0; Read = 0; Out = 0 })
      $script:LaunchedBy = @{}
      $script:JobMap = @{ ([int]$PID) = @{ Jobs = @($jobs); Helpers = 0; Hooks = @() } }
      return $t
    }
    function JobRows($rows) { @($rows | Where-Object { $_._Job }) }   # call it as @(JobRows …): one row comes back unrolled, and 5.1 gives it no .Count
    $wait = 'python -c "import time; time.sleep(300)"'
  }

  It 'lists an idle session''s background job under it, with its label, age and pid' {
    $null = Reset-Live (Join-Path $TestDrive 'one') @((Bash $wait 0 't1'), (Result 't1' 1), (Say 'started it' 2)) @(Job 1 4242 $wait)
    $rows = @(Build-Rows)
    $own = $rows | Where-Object { $_._SessionId -eq $sid } | Select-Object -First 1
    $own.STATE | Should -Be 'awaiting job'
    $jr = @(JobRows $rows)
    $jr.Count | Should -Be 1
    $jr[0].NAME | Should -Match '^\s*└ bash$'
    $jr[0].TITLE | Should -Be $wait
    $jr[0].STATE | Should -Be "running $(Get-Since $t0.AddSeconds(1).LocalDateTime)"   # its age in STATE too: AGE is dropped below about 160 columns and under compact
    $jr[0].PID | Should -Be 4242
    $jr[0].AGE | Should -Be (Get-Since $t0.AddSeconds(1).LocalDateTime)
    $jr[0].TURN | Should -Be ''
    $jr[0]._Parent | Should -Be $sid
    $jr[0]._Owner | Should -Be $sid
    $jr[0].'LAST ACTION' | Should -Be 'python.exe · cpu 2%'
    @($rows | ForEach-Object { $_._SessionId } | Select-Object -Unique).Count | Should -Be $rows.Count -Because 'selection and peek find a row by its id'
  }

  It 'lists a job a stopped subagent launched under that subagent' {
    $t = Reset-Live (Join-Path $TestDrive 'sub') @((Say 'handed off' 0)) @(Job 601 4243 $wait)
    $agent = Join-Path (Split-Path $t) "$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($agent, (@((Bash $wait 600 's1'), (Result 's1' 601), (Say 'job is running' 602)) -join "`n") + "`n")
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:SortMode = 0
    $rows = @(Sort-Rows @(Build-Rows))
    $kid = $rows | Where-Object { $_._Parent -eq $sid -and -not $_._Job } | Select-Object -First 1
    $kid.STATE | Should -Be 'awaiting job'
    $jr = @(JobRows $rows)
    $jr.Count | Should -Be 1
    $jr[0]._Owner | Should -Be $kid._SessionId
    $jr[0]._Spawner | Should -Be $kid._SessionId
    $jr[0]._Depth | Should -Be ([int]$kid._Depth + 1)
    [array]::IndexOf($rows, $jr[0]) | Should -Be ([array]::IndexOf($rows, $kid) + 1) -Because 'a job row sits right under its owner'
  }

  It 'gives a stopped subagent the age it had at its last write, and one that works or awaits its job its age so far' {
    $t = Reset-Live (Join-Path $TestDrive 'kidage') @((Say 'handed off' 0)) @(Job 601 4243 $wait)
    $dir = Join-Path (Split-Path $t) "$sid/subagents"; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    # started 50.5 minutes ago by its first prompt, whatever the file system says of the file: on Linux, .NET gives a
    # file's last write as its creation time (CI, 23 Dec 2026)
    $ask = { param($sec) Rec @{ type = 'user'; sessionId = $sid; timestamp = (At $sec); message = @{ role = 'user'; content = 'do this' } } }
    $kids = @{ stopped = @((& $ask -1830), (Say 'done' -1800), (& $ask 200), (Say 'all done' 300))
               awaits = @((& $ask -1830), (Bash $wait 600 's1'), (Result 's1' 601), (Say 'job is running' 602)); works = @((& $ask -1830), (Bash 'make' 620 's2')) }
    foreach ($k in $kids.Keys) {
      $p = Join-Path $dir "agent-$k.jsonl"; [IO.File]::WriteAllText($p, ($kids[$k] -join "`n") + "`n")
      Set-ItemProperty -LiteralPath $p -Name LastWriteTime -Value (Get-Date).AddMinutes(-10)
    }
    $rows = @(Build-Rows)
    $age = @{}; foreach ($r in $rows) { if ($r._Parent -and -not $r._Job) { $age[($r._SessionId -replace '^.*agent-|\.jsonl$', '')] = "$($r.STATE) $($r.AGE)" } }
    $age.stopped | Should -Be 'stopped 40m'
    $age.awaits | Should -Be 'awaiting job 50m'
    $age.works | Should -Be 'working 50m'
    foreach ($r in $rows) { if ($r._Parent -and -not $r._Job) { [math]::Abs(($r._StartedAt - $t0.AddSeconds(-1830).LocalDateTime).TotalSeconds) | Should -BeLessThan 1 -Because "peek's STARTED and the order of rows use it ($($r._SessionId))" } }
  }

  # seen live (22 Dec 2026): a session's running command went to a subagent that made a call nearer to its start
  It 'gives a running command to the <Who> whose open call it is, though another made a call nearer to its start' -ForEach @(
    @{ Who = 'session';  Own = 'npm test'; OwnAt = 600; Other = 'ls'; OtherAt = 603; Here = 1; There = 0 }
    @{ Who = 'subagent'; Own = 'ls'; OwnAt = 603; Other = 'npm test'; OtherAt = 600; Here = 0; There = 1 }
  ) {
    # npm test runs, made 4 s before its process started; ls, made 1 s before it, has its result
    $lines = { param($cmd, $at, $id) if ($cmd -eq 'ls') { (Bash $cmd $at $id), (Result $id ($at + 1)) } else { Bash $cmd $at $id } }
    $jb = Job 604 4242 'npm test'; $jb.Full = 'npm test'
    $t = Reset-Live (Join-Path $TestDrive "open-$Who") @(& $lines $Own $OwnAt 't1') @($jb)
    $agent = Join-Path (Split-Path $t) "$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($agent, (@(& $lines $Other $OtherAt 's1') -join "`n") + "`n")
    $rows = @(Build-Rows)
    @(($rows | Where-Object { $_._SessionId -eq $sid })._Jobs | Where-Object { $_ }).Count | Should -Be $Here
    @(($rows | Where-Object { $_._Parent -eq $sid -and -not $_._Job })._Jobs | Where-Object { $_ }).Count | Should -Be $There
  }

  # Sol's round 4 on 6182c28: the first row with the same command open took the process
  Context 'the same command in a session and its subagent' {
    BeforeAll {
      function Owned([string]$name, [string[]]$session, [string[]]$agentLines, [object[]]$jobs, [switch]$Finished) {
        foreach ($j in $jobs) { $j.Full = $j.Label }
        $t = Reset-Live (Join-Path $TestDrive $name) $session $jobs
        $file = Join-Path (Split-Path $t) "$sid/subagents/agent-a1.jsonl"
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        [IO.File]::WriteAllText($file, ($agentLines -join "`n") + "`n")
        if ($Finished) { [IO.File]::WriteAllText(($file -replace '\.jsonl$', '.meta.json'), '{"finished":true}') }
        $rows = @(Build-Rows)
        $pids = { param($r) @($r._Jobs | Where-Object { $_ } | ForEach-Object { $_.Pid }) -join ',' }
        "session $(& $pids ($rows | Where-Object { $_._SessionId -eq $sid })) / subagent $(& $pids ($rows | Where-Object { $_._Parent -eq $sid -and -not $_._Job }))"
      }
    }
    It 'leaves each its own, by time, when both have it open' {
      Owned 'both' (Bash 'npm test' 0 't1') (Bash 'npm test' 60 's1') @((Job 1 11 'npm test'), (Job 61 13 'npm test')) | Should -BeExactly 'session 11 / subagent 13'
    }
    It 'gives none to a finished subagent whose transcript ends in the call' {
      Owned 'finished' @((Bash 'npm test' 600 't1'), (Result 't1' 602), (Say 'started' 603)) (Bash 'npm test' 0 's1') @(Job 601 11 'npm test') -Finished | Should -BeExactly 'session 11 / subagent '
    }
    It 'leaves a background one with its session when it started just before the subagent''s call' {
      Owned 'before' @((Bash 'npm test' 0 't1'), (Result 't1' 1), (Say 'started' 1)) (Bash 'npm test' 1 's1') @(Job 0.32 11 'npm test') | Should -BeExactly 'session 11 / subagent '
    }
    # Sol's round 5 on f8f6c06: two calls were counted as two owners
    It 'counts a session that has it open twice, in one reply, as one' {
      $twice = @((Bash 'npm test' 600 't1'), (Bash 'npm test' 601 't2')) | ForEach-Object { $_.Replace('"role":"assistant"', '"id":"msg_1","role":"assistant"') }
      Owned 'twice' $twice @((Bash 'ls' 603 's1'), (Result 's1' 604)) @((Job 604 13 'npm test'), (Job 605 14 'npm test')) | Should -BeExactly 'session 13,14 / subagent '
    }
  }

  # a background call has its result as it starts, so it is not open: the call nearest in time was taken for a job's, another row's
  # for 156 of 3,004 background jobs (an estimate from 14 days of one machine's transcripts, 24 Dec 2026)
  Context 'whose a background job is, for as long as it runs' {
    BeforeAll {
      # a session with subagents a1, a2 ... ($lines: by name, the session's under s), and the jobs given
      function Begin-Case([string]$name, [hashtable]$lines, [object[]]$jobs) {
        foreach ($j in $jobs) { $j.Full = $j.Label }
        $script:CaseAt = Reset-Live (Join-Path $TestDrive "own-$name") $lines.s $jobs 'idle'
        foreach ($n in $lines.Keys) { if ($n -ne 's') { Write-Agent $n $lines[$n] } }
      }
      function Get-AgentPath([string]$n) { Join-Path (Split-Path $script:CaseAt) "$sid/subagents/agent-$n.jsonl" }
      function Write-Agent([string]$n, [string[]]$lines) {
        $f = Get-AgentPath $n; New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null; [IO.File]::AppendAllText($f, ($lines -join "`n") + "`n")
      }
      function Set-Jobs([object[]]$jobs) { $script:JobMap[[int]$PID].Jobs = @($jobs) }   # as the next poll leaves it: the same records, those that ended gone
      # who has which job, and says what: 's idle | a1 awaiting job 11', the job rows left out
      function Get-Owners {
        @(Build-Rows | Where-Object { -not $_._Job } | ForEach-Object {
          "$(if ($_._Parent) { $_._SessionId -replace '^.*agent-|\.jsonl$', '' } else { 's' }) $($_.STATE) $(@($_._Jobs | Where-Object { $_ } | ForEach-Object { $_.Pid }) -join ',')".Trim()
        } | Sort-Object -Descending) -join ' | '
      }
      $bg = { param($cmd, $sec, $id) Bash $cmd $sec $id; Result $id $sec }
    }
    It 'is that of the row that called its command, though another made a call nearer to its start' {
      Begin-Case 'near' @{ s = @(& $bg 'npm test' 600 't1'; Say 'started' 601); a1 = @(& $bg 'ls' 602 'a1'; Say 'done' 602) } @(Job 602 11 'npm test')
      Get-Owners | Should -BeExactly 's awaiting job 11 | a1 stopped'
      Begin-Case 'near2' @{ s = @(& $bg 'ls' 602 't1'; Say 'started' 603); a1 = @(& $bg 'npm test' 600 'a1'; Say 'done' 601) } @(Job 602 11 'npm test')
      Get-Owners | Should -BeExactly 's idle | a1 awaiting job 11'
    }
    It 'stays so when that row makes more calls than a scan remembers' {
      Begin-Case 'forty' @{ s = @(Say 'handed off' 0); a1 = @(& $bg 'npm test' 600 'a1'; Say 'started' 601) } @(Job 601 11 'npm test')
      Get-Owners | Should -BeExactly 's idle | a1 awaiting job 11'
      Write-Agent 'a1' @(1..45 | ForEach-Object { & $bg 'ls' (640 + $_) "l$_" }; Say 'done' 700)
      Get-Owners | Should -BeExactly 's idle | a1 awaiting job 11'
    }
    It 'stays so when another row''s later run of the same command ends first' {
      $one = Job 601 11 'npm test'; $two = Job 603 12 'npm test'
      Begin-Case 'swap' @{ s = @(Say 'handed off' 0); a1 = @(& $bg 'npm test' 600 'a1'; Say 'started' 601); a2 = @(& $bg 'npm test' 602 'b1'; Say 'started' 603) } @($one, $two)
      Get-Owners | Should -BeExactly 's idle | a2 awaiting job 12 | a1 awaiting job 11'
      Set-Jobs @($one)
      Get-Owners | Should -BeExactly 's idle | a2 stopped | a1 awaiting job 11'
    }
    It 'is that of the call before its start, not of one made just after it and still open' {
      Begin-Case 'late' @{ s = @(& $bg 'npm test' 600 't1'; Say 'started' 601); a1 = @(Bash 'npm test' 602 'a1') } @(Job 601 11 'npm test')
      Get-Owners | Should -BeExactly 's awaiting job 11 | a1 working'
    }
    It 'is that of the call still open, where another row''s of the same command is over' {
      Begin-Case 'open' @{ s = @(Say 'handed off' 0); a1 = @(Bash 'npm test' 600 'a1'); a2 = @((Bash 'npm test' 605 'b1'), (Result 'b1' 610), (Say 'passed' 611)) } @(Job 660 11 'npm test')
      Get-Owners | Should -BeExactly 's idle | a2 stopped | a1 working 11'
    }
    It 'is one of each call, where two rows called the same command before either ran' {
      Begin-Case 'each' @{ s = @(Say 'handed off' 0); a1 = @(& $bg 'npm test' 600 'a1'; Say 'started' 601); a2 = @(& $bg 'npm test' 600.5 'b1'; Say 'started' 601) } @((Job 602 11 'npm test'), (Job 603 12 'npm test'))
      Get-Owners | Should -Match '^s idle \| a2 awaiting job 1[12] \| a1 awaiting job 1[12]$'
    }
    It 'keeps its agent listed past the keep window, and lets it go with the job' {
      Begin-Case 'keep' @{ s = @(Say 'handed off' 0); a1 = @(& $bg 'npm test' 600 'a1'; Say 'started' 601) } @(Job 601 11 'npm test')
      Get-Owners | Should -BeExactly 's idle | a1 awaiting job 11'
      [IO.File]::WriteAllText(((Get-AgentPath 'a1') -replace '\.jsonl$', '.meta.json'), '{"finished":true}')
      [IO.File]::SetLastWriteTimeUtc((Get-AgentPath 'a1'), [datetime]::UtcNow.AddMinutes(-40))
      1..2 | ForEach-Object { Get-Owners | Should -BeExactly 's idle | a1 awaiting job 11' }   # its cost is settled in the first
      Set-Jobs @()
      Get-Owners | Should -BeExactly 's idle'
    }
    It 'is listed under an agent that stopped after the one that launched it, too' {
      Begin-Case 'orphan' @{ s = @(Say 'handed off' 0); a1 = @(Say 'done' 500); a2 = @(& $bg 'npm test' 600 'b1'; Say 'started' 601) } @(Job 601 11 'npm test')
      [IO.File]::SetLastWriteTimeUtc((Get-AgentPath 'a1'), [datetime]::UtcNow.AddMinutes(-5))
      [IO.File]::WriteAllText(((Get-AgentPath 'a2') -replace '\.jsonl$', '.meta.json'), '{"parentAgentId":"a1","spawnDepth":2}')
      Get-Owners | Should -BeExactly 's idle | a2 awaiting job 11 | a1 stopped'
      @(JobRows @(Build-Rows)).Count | Should -Be 1
    }
    It 'is found again from the saved scans, as ctop starts' {
      $path = $script:ScanCachePath; $days = $script:CacheDays; $script:ScanCachePath = Join-Path $TestDrive 'own-scans.json'; $script:CacheDays = 2
      try {
        Begin-Case 'saved' @{ s = @(& $bg 'ls' 602 't1'; Say 'started' 603); a1 = @(& $bg 'npm test' 600 'a1'; Say 'done' 601) } @(Job 602 11 'npm test')
        $null = Build-Rows; Save-ScanCache; $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}; Load-ScanCache
        $script:ScanCache.Count | Should -Be 2
        $jb = Job 602 11 'npm test'; $jb.Full = $jb.Label; Set-Jobs @($jb)
        Get-Owners | Should -BeExactly 's idle | a1 awaiting job 11'
      } finally { $script:ScanCachePath = $path; $script:CacheDays = $days }
    }
  }

  # Sol's round 1 on c048c2a: it came back as (untitled) at the second save after a weekend, for its transcript had not changed
  It 'keeps the title of a session that writes nothing for days, with ctop open and the computer asleep' {
    $path = $script:ScanCachePath; $days = $script:CacheDays; $script:ScanCachePath = Join-Path $TestDrive 'weekend.json'; $script:CacheDays = 2
    try {
      $null = Reset-Live (Join-Path $TestDrive 'weekend') @('{"type":"ai-title","aiTitle":"Release validation"}', (Say 'done' 0)) @()
      @(Build-Rows)[0].TITLE | Should -Be 'Release validation'
      $script:LastSave = (Get-Date).AddDays(-3); $script:ScanCache[$sid].Used = $script:LastSave.ToUniversalTime().Ticks   # as it fell asleep
      Mock New-ScanState { throw 'read again from the start' }   # nor that: a weekend's idle sessions would all be read whole at once
      foreach ($save in 'first', 'second') {   # as a frame does it: a save, then the rows
        Save-ScanCache; $script:LastSave = Get-Date
        @(Build-Rows)[0].TITLE | Should -Be 'Release validation' -Because "the $save save since it woke"
      }
    } finally { $script:ScanCachePath = $path; $script:CacheDays = $days; $script:LastSave = Get-Date }
  }

  It 'hides job rows with j, and keeps subagent rows' {
    $t = Reset-Live (Join-Path $TestDrive 'j-off') @((Say 'handed off' 0)) @(Job 601 4243 $wait)
    $agent = Join-Path (Split-Path $t) "$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($agent, (@((Bash $wait 600 's1'), (Result 's1' 601), (Say 'job is running' 602)) -join "`n") + "`n")
    $script:ShowJobs = $false
    try { $rows = @(Build-Rows) } finally { $script:ShowJobs = $true }
    @(JobRows $rows).Count | Should -Be 0
    @($rows | Where-Object { $_._Parent -eq $sid }).Count | Should -Be 1
  }

  It 'keeps job rows when subagents are hidden, a subagent''s under the session' {
    $t = Reset-Live (Join-Path $TestDrive 's-off') @((Bash $wait 0 't1'), (Result 't1' 1), (Say 'started it' 2)) @((Job 1 4242 $wait), (Job 601 4243 $wait))
    $agent = Join-Path (Split-Path $t) "$sid/subagents/agent-a1.jsonl"
    New-Item -ItemType Directory -Force -Path (Split-Path $agent) | Out-Null
    [IO.File]::WriteAllText($agent, (@((Bash $wait 600 's1'), (Result 's1' 601), (Say 'job is running' 602)) -join "`n") + "`n")
    $script:ShowSubagents = $false
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:SortMode = 0
    $rows = @(Sort-Rows @(Build-Rows))
    @($rows | Where-Object { $_._Parent -and -not $_._Job }).Count | Should -Be 0 -Because 's hides the subagent row'
    $jr = @(JobRows $rows)
    $jr.Count | Should -Be 2
    foreach ($r in $jr) {
      $r._Depth | Should -Be 1 -Because 'its nearest visible row is the session'
      $r._Spawner | Should -BeNullOrEmpty
      $r.NAME | Should -Match '^  └ bash$'
      [array]::IndexOf($rows, $r) | Should -BeGreaterThan 0 -Because 'it sits under its session'
    }
  }

  It 'drops the row on the next build once the job has left the job list' {
    $null = Reset-Live (Join-Path $TestDrive 'gone') @((Bash $wait 0 't1'), (Result 't1' 1), (Say 'started it' 2)) @(Job 1 4242 $wait)
    @(JobRows @(Build-Rows)).Count | Should -Be 1
    $script:JobMap = @{ ([int]$PID) = @{ Jobs = @(); Helpers = 0; Hooks = @() } }
    $rows = @(Build-Rows)
    @(JobRows $rows).Count | Should -Be 0
    ($rows | Where-Object { $_._SessionId -eq $sid }).STATE | Should -Be 'idle'
  }

  It 'shows no row for a foreground call the session is working on, and keeps it in the session''s job list' {
    $null = Reset-Live (Join-Path $TestDrive 'fg') @((Bash 'npm test' 0 't1')) @(Job 1 4242 'npm test')
    $rows = @(Build-Rows)
    $own = $rows | Where-Object { $_._SessionId -eq $sid }
    $own.STATE | Should -Be 'working'
    @(JobRows $rows).Count | Should -Be 0
    @($own._Jobs).Count | Should -Be 1
  }

  It 'shows no row when a stale supervisor says idle while the transcript still has a call open' {
    $null = Reset-Live (Join-Path $TestDrive 'stale') @((Bash 'npm test' 0 't1')) @(Job 1 4242 'npm test') 'idle'
    $rows = @(Build-Rows)
    ($rows | Where-Object { $_._SessionId -eq $sid }).STATE | Should -Be 'awaiting job'
    @(JobRows $rows).Count | Should -Be 0
  }

  # seen live (14 Dec 2026): a task notification lands as a user record in an idle session that does not
  # take it up, so the transcript reads thinking while the supervisor says idle; no call is open
  It 'lists the job when a task notification left the transcript ending in a user record the idle session did not take up' {
    $note = Rec @{ type = 'user'; sessionId = $sid; timestamp = (At 30); message = @{ role = 'user'; content = '<task-notification><task-id>b1</task-id></task-notification>' } }
    $null = Reset-Live (Join-Path $TestDrive 'note') @((Bash $wait 0 't1'), (Result 't1' 1), (Say 'started it' 2), $note) @(Job 1 4242 $wait) 'idle'
    $rows = @(Build-Rows)
    ($rows | Where-Object { $_._SessionId -eq $sid }).STATE | Should -Be 'awaiting job'
    @(JobRows $rows).Count | Should -Be 1
  }

  # Sol's round 1 on 7b91e58 (HOLD 1): with the supervisor's idle not yet cleared, a session in a later turn
  # or with a foreground call open reads awaiting; its transcript then reads thinking, and no job row may show
  It 'shows no row when a supervisor''s idle has not cleared after a new prompt' {
    $prompt = Rec @{ type = 'user'; sessionId = $sid; timestamp = (At 30); message = @{ role = 'user'; content = 'and now the next thing' } }
    $null = Reset-Live (Join-Path $TestDrive 'later') @((Bash $wait 0 't1'), (Result 't1' 1), (Say 'started it' 2), $prompt) @(Job 1 4242 $wait) 'idle'
    @(JobRows @(Build-Rows)).Count | Should -Be 0
  }

  It 'shows no row when a supervisor''s idle has not cleared and the model is thinking in a new turn' {
    $think = Rec @{ type = 'assistant'; sessionId = $sid; timestamp = (At 31); message = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'thinking'; thinking = 'hm' }) } }
    $null = Reset-Live (Join-Path $TestDrive 'think') @((Bash $wait 0 't1'), (Result 't1' 1), (Say 'started it' 2), $think) @(Job 1 4242 $wait) 'idle'
    @(JobRows @(Build-Rows)).Count | Should -Be 0
  }

  It 'shows no row for a foreground call still open when a sibling call''s result is the newest line' {
    $null = Reset-Live (Join-Path $TestDrive 'sibling') @((Bash 'npm test' 0 't1'), (Bash 'ls' 0 't2'), (Result 't2' 1)) @(Job 0 4242 'npm test') 'idle'
    @(JobRows @(Build-Rows)).Count | Should -Be 0
  }

  It 'shows no row for a foreground call still open when a task notification is the newest line' {
    $note = Rec @{ type = 'user'; sessionId = $sid; timestamp = (At 5); message = @{ role = 'user'; content = '<task-notification><task-id>b1</task-id></task-notification>' } }
    $null = Reset-Live (Join-Path $TestDrive 'opennote') @((Bash 'npm test' 0 't1'), $note) @(Job 0 4242 'npm test') 'idle'
    @(JobRows @(Build-Rows)).Count | Should -Be 0
  }

  It 'lists every job of a session awaiting several, and a wait loop after the turn as polling' {
    $null = Reset-Live (Join-Path $TestDrive 'many') @((Bash $wait 0 't1'), (Result 't1' 1), (Bash 'sleep 300' 3 't2'), (Result 't2' 4), (Say 'both running' 5)) @((Job 1 4242 $wait), (Job 4 4244 'sleep 300'))
    $rows = @(Build-Rows)
    ($rows | Where-Object { $_._SessionId -eq $sid }).STATE | Should -Be 'awaiting 2 jobs'
    @(JobRows $rows).Count | Should -Be 2
    $null = Reset-Live (Join-Path $TestDrive 'poll') @((Bash 'sleep 300' 0 't1'), (Result 't1' 1), (Say 'waiting' 2)) @(Job 1 4244 'sleep 300')
    $rows = @(Build-Rows)
    ($rows | Where-Object { $_._SessionId -eq $sid }).STATE | Should -Be 'polling'
    @(JobRows $rows).Count | Should -Be 1
  }
}

Describe 'the other agents'' ages' {
  It 'gives a gone <Agent> session the age it had when it ended, and a live one its age so far' -ForEach @(
    @{ Agent = 'Cline'; Make = { param($gone) New-ClineRow @{ M = @{ session_id = 'c1' }; Status = 'idle'; Began = $began; GoneAt = $gone; LastWrite = $ended; Act = @{ Cost = 6.0 } } $false }; Rate = '$12.00' }
    @{ Agent = 'Copilot chat'; Make = { param($gone) New-CopilotRow @{ Product = 'Code'; Written = $ended; GoneAt = $gone; Act = @{ SessionId = 'c2'; Created = $began; Cost = 6.0 } } $false }; Rate = '$12.00' }
    @{ Agent = 'Copilot CLI'; Make = { param($gone) New-CopilotCliRow @{ Id = 'c3'; LastWrite = $ended; GoneAt = $gone; Y = @{}; Act = @{ Started = $began; Cost = 6.0 } } $false }; Rate = '$12.00' }
  ) {
    Mock Get-GitInfo { @{} }
    $script:History = @{}; $script:FreshIds = [Collections.Generic.HashSet[string]]::new()
    $ended = (Get-Date).AddMinutes(-60); $began = $ended.AddMinutes(-30)
    $r = & $Make $ended
    $r.AGE | Should -Match '^(30m00s|29m59s)$'   # a start is kept to the millisecond
    $r.RATE | Should -Be $Rate
    Update-GoneRow $r
    $r.AGE | Should -Match '^(30m00s|29m59s)$'
    (& $Make $null).AGE | Should -Be '1h30m'
  }
  It 'gives no session an age below zero, when its end is before its start' {
    $now = [DateTimeOffset]::UtcNow
    Get-Age $now.ToUnixTimeMilliseconds() $now.LocalDateTime.AddMinutes(-2) | Should -Be '0m00s'
  }
}

Describe 'peek''s lines on time' {
  BeforeAll {
    Mock Get-WindowWidth { 100 }
    function Peek([hashtable]$with) {
      $row = @{ NAME = 'a'; STATE = 'thinking'; IDLE = '4s'; TURN = '37m'; TURNS = 6; _Act = @{ Calls = 12 }; _Src = @{}; _Cline = @{ M = @{} }; _Copilot = @{}; _CopilotCli = @{ Y = @{} } }
      foreach ($k in $with.Keys) { $row[$k] = $with[$k] }
      Get-PeekText ([pscustomobject]$row)
    }
  }
  It 'has one for each figure, in a <Name> session''s peek' -ForEach @(
    @{ Name = 'Claude Code'; Agent = ''; More = ''; To = 'transcript' }, @{ Name = 'Cline'; Agent = 'cline'; More = ''; To = 'files' }   # Cline's time is of its messages or its manifest
    @{ Name = 'Copilot chat'; Agent = 'copilot'; More = ''; To = 'transcript' }, @{ Name = 'Copilot CLI'; Agent = 'copilot-cli'; More = '      MODEL CALLS 12'; To = 'transcript' }
  ) {
    $lines = Peek @{ _Agent = $Agent }
    $at = [array]::IndexOf($lines, "  LAST WRITE   4s ago, to its $To")
    $at | Should -BeGreaterThan 0
    $lines[$at + 1] | Should -BeExactly '  TURN         37m so far'
    $lines[$at + 2] | Should -BeExactly "  TURNS        6       prompts and slash commands you sent$More"
    ($lines -join "`n") | Should -Not -Match '(?m)^  IDLE '
    $idle = Peek @{ _Agent = $Agent; STATE = 'idle'; TURN = '' }
    $idle | Should -Contain '  TURN         -'
  }
  It 'leaves TURNS out of a subagent''s peek, where you sent nothing' {
    $lines = Peek @{ _Parent = 's'; TURNS = '-' }
    $lines | Should -Contain '  TURN         37m so far'
    ($lines -join "`n") | Should -Not -Match 'TURNS'
  }
  It 'says - for a session with no transcript' { Peek @{ IDLE = '-' } | Should -Contain '  LAST WRITE   -' }
  It 'counts the jobs of a session''s subagents on a line that lines up' {
    Peek @{ _KidJobs = 2 } | Should -Contain '  AGENT JOBS   2 running under its subagents (peek them to see)'
  }
  It 'is what help speaks of: no IDLE that peek does not show, each line whole at 80 columns' {
    $src = Get-Content -Raw (Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1')
    $src | Should -Not -Match 'IDLE climbing|IDLE dim'
    foreach ($l in @([regex]::Matches($src, "(?m)^    '(  [^\r\n]*(?:LAST WRITE climbing|a subagent KIND ·)[^\r\n]*)',") | ForEach-Object { $_.Groups[1].Value })) { Get-CellWidth $l | Should -BeLessOrEqual 79 -Because $l }
    $script:PriceFrom = 'test'
    $cost = @(Get-ColumnDescriptions | Where-Object { $_.Name -eq 'COST' })[0].Meaning
    $cost -join ' ' | Should -Match '- = nothing it can price\. A claude -p .*--no-session-persistence'
    foreach ($l in $cost[1..3]) { Get-CellWidth $l | Should -BeLessOrEqual 62 -Because $l }
  }
}

Describe 'the jobs and hooks of a session, in its peek' {
  It 'shows every one of <N> (a line that is a list of lines draws blank)' -ForEach @(@{ N = 1 }, @{ N = 2 }, @{ N = 3 }) {
    function Some([string]$what) { @(for ($i = 1; $i -le $N; $i++) { @{ Pid = $i; Since = (Get-Date).AddMinutes(-$i); Label = "$what number $i, with a command long enough to wrap" } }) }
    $r = [pscustomobject]@{ NAME = 'a'; STATE = 'awaiting job'; _Jobs = (Some 'job'); _Hooks = (Some 'hook'); _Act = @{} }
    @((Build-Peek $r) | Where-Object { $_ -is [array] }).Count | Should -Be 0
    $lines = Get-PeekText $r -width 60
    foreach ($what in 'job', 'hook') { for ($i = 1; $i -le $N; $i++) { ($lines -join ' ') -replace '[│\s]+', ' ' | Should -Match "$what number $i, with a command long enough to wrap" } }
  }
}

Describe 'a job row in the title bar and under the keys' {
  BeforeAll {
    function Frame-With([object[]]$rows, $view, [object[]]$PeekLines = $null) {
      $script:PeekLines = $PeekLines
      Mock Start-RosterPoll { }; Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Write-SwallowedErrors { }; Mock Build-Footer { @{ Line = ''; Items = @() } }
      Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }
      Mock Get-GitInfo { @{} }
      $script:BuiltRows = $rows
      Mock Build-Rows { $script:BuiltRows }; Mock Sort-Rows { $rows }; Mock Render-Table { Get-EmptyTable }
      Mock Build-Peek { if ($script:PeekLines) { return ,$script:PeekLines }; ,@("peek of $($r._SessionId) owned by $($owner._SessionId)") }
      $now = Get-Date
      $script:RosterAt = $now; $script:Poll = $script:PollAt = $script:PollFail = $null
      $script:ClinePending = $script:CopilotPending = $script:CopilotCliPending = 0
      $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = $now
      $script:Roster = @(); $script:Departed = @{}; $script:GoneRows = @{}; $script:KeptGone = @()
      $script:HistoryAt = $script:GoneCheckedAt = $now; $script:ReadOnly = $true
      $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
      $script:FixedSize = @{ W = 160; H = 30 }
      try { Invoke-Frame $view } finally { $script:FixedSize = $null }
    }
    function SessionRow([string]$id) {
      [pscustomobject]@{ NAME = $id; STATE = 'awaiting job'; _SessionId = $id; _Parent = $null; _Gone = $null; _Done = $false; _Jobs = @(); _Act = @{}
                         _Transcript = "C:/t/$id.jsonl"; _Agent = ''; _Orphaned = $false }
    }
    $job = { param([string]$owner, [string]$sess) New-JobRow @{ Label = 'sleep 300'; Since = (Get-Date).AddMinutes(-5); Pid = 77; Kind = 'bash' } $sess $owner $null 1 }
  }

  It 'counts a job row as neither a session nor a subagent' {
    $p = Frame-With @((SessionRow 's1'), (& $job 's1' 's1')) (New-View)
    $first = @($p.Lines)[0]; $title = if ($first -is [hashtable]) { [string]$first.Text } else { [string]$first }
    $title | Should -Match '\b1 session\b'
    $title | Should -Match '\b1 awaiting\b'
    $title | Should -Not -Match 'subagents'
  }

  It 'peeks the job itself when a job row is selected, and copies its PID with d and its owner''s with t, y and n' {
    $jr = & $job 's1' 's1'
    $view = New-View; $view.SelectedId = $jr._SessionId; $view.PeekId = $jr._SessionId
    $p = Frame-With @((SessionRow 's1'), $jr) $view
    @($p.Lines) | Should -Contain "peek of $($jr._SessionId) owned by s1"
    $p.PeekId | Should -Be $jr._SessionId
    $p.Copy.Id | Should -Be $jr._SessionId -Because 'a copy waits for data under the id it asked for'
    $p.Copy.IdText | Should -Be '77'
    $p.Copy.IdWhat | Should -Be 'job PID'
    $p.Copy.Transcript | Should -Be 'C:/t/s1.jsonl'
    $p.Footer | Should -Match 'd PID'
    (Get-CellWidth $p.Footer) | Should -BeLessOrEqual 80 -Because 'every key must still show in an 80-column window'
  }

  It 'says other row in a session''s peek footer, since the arrows can land on a job' {
    $view = New-View; $view.SelectedId = 's1'; $view.PeekId = 's1'
    (Frame-With @((SessionRow 's1')) $view).Footer | Should -Match 'other row'
  }

  It 'reads more of the closed-sessions log in the frame that widens the keep window' {
    $script:ClosedLogPath = Join-Path $TestDrive 'closed.jsonl'; $script:HistoryFrom = [datetime]::UtcNow.AddMinutes(-15); $All = $false
    [IO.File]::WriteAllText($script:ClosedLogPath, '{"closedAt":"' + (Get-Date).AddHours(-1).ToString('o') + '","sessionId":"old"}')
    try {
      $view = New-View; $view.KeepMin = 15
      $null = Frame-With @((SessionRow 's1')) $view
      $script:KeptGone.Count | Should -Be 0
      $view.KeepMin = 120
      $null = Frame-With @((SessionRow 's1')) $view
      $script:KeptGone.Session.sessionId | Should -Be 'old'
    } finally { $script:ClosedLogPath = $null; $script:HistoryFrom = [datetime]::MaxValue }
  }

  # a peek longer than the window: 41 lines (a title, then 1 to 40) in 30 rows, one of them the footer
  It 'shows a long peek from the line it is scrolled to, under its title (<Case>)' -ForEach @(
    @{ Case = 'at the top';       Top = 0;   Want = 0;  First = 'line 1';  Last = 'line 28'; Foot = 'lines 1–29 of 41' }
    @{ Case = 'a page down';      Top = 5;   Want = 5;  First = 'line 6';  Last = 'line 33'; Foot = 'lines 7–34 of 41' }
    @{ Case = 'past the end';     Top = 500; Want = 12; First = 'line 13'; Last = 'line 40'; Foot = 'lines 14–41 of 41' }
  ) {
    $view = New-View; $view.SelectedId = 's1'; $view.PeekId = 's1'; $view.PeekSteps = @($Top)
    $p = Frame-With @((SessionRow 's1')) $view -PeekLines @(@('title') + @(1..40 | ForEach-Object { "line $_" }))
    $p.PeekPlace.Top | Should -Be $Want
    @($p.Lines).Count | Should -Be 29
    @($p.Lines)[0, 1, 28] | Should -Be @('title', $First, $Last)
    $p.Footer | Should -Match ([regex]::Escape($Foot))
    $p.Footer | Should -Match 'PgUp/PgDn'
    (Limit-Cells $p.Footer 79) | Should -Match 'close' -Because 'the way out must show in an 80-column window'
  }
  It 'says what the wheel does in a peek, where there is a mouse (<Case>)' -ForEach @(
    @{ Case = 'it fits'; Lines = 20; Scrolled = 0; Mouse = $true; Want = '↑↓/wheel other row' }
    @{ Case = 'it fits, no mouse'; Lines = 20; Scrolled = 0; Mouse = $false; Want = '↑↓ other row' }
    @{ Case = 'longer than the window'; Lines = 140; Scrolled = 0; Mouse = $true; Want = 'PgUp/PgDn/wheel scroll   ↑↓/wheel other row' }
    @{ Case = 'longer, at its end'; Lines = 40; Scrolled = 12; Mouse = $true; Want = 'lines 14–41 of 41   PgUp/PgDn/wheel scroll   ↑↓/wheel other row' }
    @{ Case = 'longer, no mouse'; Lines = 140; Scrolled = 0; Mouse = $false; Want = 'PgUp/PgDn scroll   ↑↓ other row' }
    @{ Case = 'it fits by now, and was scrolled'; Lines = 20; Scrolled = 5; Mouse = $true; Want = 'peek   ↑↓/wheel other row' }
  ) {
    $view = New-View; $view.SelectedId = 's1'; $view.PeekId = 's1'; $view.PeekPlace = @{ Top = $Scrolled; W = 160; H = 30 }; $view.Mouse = $Mouse
    $p = Frame-With @((SessionRow 's1')) $view -PeekLines @(@('title') + @(1..$Lines | ForEach-Object { "line $_" }))
    $p.Footer | Should -Match ([regex]::Escape($Want))
    $p.PeekMax | Should -Be ([math]::Max(0, $Lines + 1 - 29))
    (Limit-Cells $p.Footer 79) | Should -Match 'close' -Because 'the way out must show in an 80-column window'
  }
  It 'leaves a peek that fits as it is, with no word of scrolling' {
    $view = New-View; $view.SelectedId = 's1'; $view.PeekId = 's1'; $view.PeekPlace = @{ Top = 5; W = 160; H = 30 }
    $lines = @(@('title') + @(1..28 | ForEach-Object { "line $_" }))
    $p = Frame-With @((SessionRow 's1')) $view -PeekLines $lines
    @($p.Lines) | Should -Be $lines
    $p.PeekPlace.Top | Should -Be 0
    $p.Footer | Should -Not -Match 'PgDn'
  }

  It 'keeps the peek open and moves the cursor to the owner when the job row goes' {
    $jr = & $job 's1' 's1'
    $view = New-View; $view.SelectedId = $jr._SessionId; $view.PeekId = $jr._SessionId
    $p = Frame-With @((SessionRow 's0'), (SessionRow 's1')) $view
    $p.SelectedId | Should -Be 's1'
    $p.PeekId | Should -Be 's1'
    @($p.Lines) | Should -Contain 'peek of s1 owned by '
  }

  It 'closes the peek and puts the cursor on the top row when the job row and its owner are both gone' {
    $jr = & $job 's1' 's1'
    $view = New-View; $view.SelectedId = $jr._SessionId; $view.PeekId = $jr._SessionId
    $p = Frame-With @((SessionRow 's0')) $view
    $p.SelectedId | Should -Be 's0'
    $p.PeekId | Should -BeNullOrEmpty
  }

  It 'sends no PID for a d asked for on a job row that has gone, and still its owner''s path' {
    $jr = & $job 's1' 's1'
    $view = New-View; $view.SelectedId = 's1'; $view.CopyFor = $jr._SessionId
    $p = Frame-With @((SessionRow 's1')) $view
    $p.Copy.Id | Should -Be $jr._SessionId
    $p.Copy.IdText | Should -BeNullOrEmpty
    $p.Copy.Transcript | Should -Be 'C:/t/s1.jsonl'
  }
}

Describe 'a job''s peek page' {
  BeforeAll {
    $script:FixedSize = @{ W = 80; H = 24 }
    $owner = [pscustomobject]@{ NAME = 'j-one'; STATE = 'awaiting job'; _SessionId = 's1'; _Parent = $null; _Act = @{} }
    $kid = [pscustomobject]@{ NAME = '  └ Explore'; STATE = 'awaiting job'; _SessionId = 'a1'; _Parent = 's1'; _Act = @{} }
    function JobRow([string]$full, [string]$label = 'python worker.py', [string]$via = '', [string]$kind = 'bash') {
      New-JobRow @{ Label = $label; Full = $full; Since = (Get-Date).AddMinutes(-46); Pid = 4242; Now = 'python.exe'; Cpu = 2.4; Via = $via; Kind = $kind } 's1' 's1' $null 1
    }
    function Text($lines) { @($lines | ForEach-Object { if ($_ -is [hashtable]) { [string]$_.Text } else { [string]$_ } }) }
  }
  AfterAll { $script:FixedSize = $null }

  It 'shows the job''s whole command, its state, PID, program, CPU, start and its owner with the owner''s state' {
    $t = Text (Build-Peek (JobRow 'cd /work && python worker.py > run.log 2>&1') $owner)
    ($t -join "`n") | Should -Match 'COMMAND\s+cd /work && python worker.py > run.log 2>&1'
    ($t -join "`n") | Should -Match 'STATE\s+running 46m'
    ($t -join "`n") | Should -Match 'PID\s+4242'
    ($t -join "`n") | Should -Match 'python\.exe'
    ($t -join "`n") | Should -Match 'cpu 2%'
    ($t -join "`n") | Should -Match 'STARTED\s+\d{4}-\d\d-\d\d \d\d:\d\d:\d\d'
    ($t -join "`n") | Should -Match 'OWNER\s+j-one\s+\(session, awaiting job\)'
  }

  It 'names a subagent owner as a subagent' {
    ($(Text (Build-Peek (JobRow 'sleep 300') $kid)) -join "`n") | Should -Match 'OWNER\s+Explore\s+\(subagent, awaiting job\)'
  }
  It 'keeps a glyph that is the owner''s own name''s' {
    $own = [pscustomobject]@{ NAME = '└ notes'; STATE = 'awaiting job'; _SessionId = 's1'; _Parent = $null; _Act = @{} }
    ($(Text (Build-Peek (JobRow 'sleep 300') $own)) -join "`n") | Should -Match 'OWNER\s+└ notes\s+\(session, awaiting job\)'
  }

  It 'gives a long command whole, after the job''s facts: peek scrolls' {
    $t = Text (Build-Peek (JobRow ((1..200 | ForEach-Object { "step$_" }) -join "`n")) $owner)
    @($t | Where-Object { $_ -match '^  (COMMAND)?\s+step\d+$' }).Count | Should -Be 200
    $at = @{}; for ($i = 0; $i -lt $t.Count; $i++) { if ($t[$i] -match '^\s+(STATE|PID|STARTED|OWNER|KEYS|COMMAND)\s') { $at[$Matches[1]] = $i } }
    $at.Values | Sort-Object | Select-Object -Last 1 | Should -Be $at.COMMAND
  }

  It 'says when the PowerShell tool''s script cannot be read, and shows the program it runs' {
    ($(Text (Build-Peek (JobRow '' 'pwsh.exe -File x.ps1' 'PowerShell tool' 'ps') $owner)) -join "`n") | Should -Match 'pwsh\.exe -File x\.ps1[\s\S]*PowerShell tool'
  }

  # Sol's fresh round on 867c7b7 (HOLD 1): the page showed the command changed, not as written
  It 'keeps a command''s runs of spaces and its lines as written' {
    $t = Text (Build-Peek (JobRow "python - <<'EOF'`n    print(`"nightly  run`")`nEOF") $owner)
    $t | Should -Contain "  COMMAND      python - <<'EOF'"
    $t | Should -Contain '                   print("nightly  run")'
    $t | Should -Contain '               EOF'
  }

  It 'keeps a command line''s trailing spaces' {
    Text (Build-Peek (JobRow "echo done  `nsleep 1") $owner) | Should -Contain '  COMMAND      echo done  '
  }

  It 'says the owner is not listed when it is not' {
    ($(Text (Build-Peek (JobRow 'sleep 300') $null)) -join "`n") | Should -Match 'OWNER\s+not listed'
  }
}

Describe 'Get-JobCommand: the command a job runs, as written' {
  # The third argument says where the line came from: $true for Windows' own command line (Win32_Process,
  # quoted by Windows' argument rules), $false for a POSIX ps line (the arguments as they are).
  It 'takes the user''s command out of Claude Code''s Bash wrapper without trimming it' {
    $w = 'bash.exe -c "source /c/u/.claude/shell-snapshots/snapshot-bash-1.sh 2>/dev/null || true && eval ''cd /work && python worker.py > run.log 2>&1'' \< /dev/null && pwd -P >| /tmp/cwd"'
    Get-JobCommand $w 'bash.exe' $true | Should -BeExactly 'cd /work && python worker.py > run.log 2>&1'
  }
  It 'decodes the wrapper''s Windows argument quoting: a backslash before a quote is halved' {
    $w = 'bash.exe -c "source /c/u/.claude/shell-snapshots/snapshot-bash-1.sh && eval ''printf \"a\\\"b\"'' \\< /dev/null"'
    Get-JobCommand $w 'bash.exe' $true | Should -BeExactly 'printf "a\"b"'
  }
  It 'decodes Windows quoting when the snapshot path has a space and is quoted' {
    $w = 'bash.exe -c "source ''/c/Users/Ada Lovelace/.claude/shell-snapshots/snapshot-bash-1.sh'' && eval ''printf \"a\\\"b\"'' < /dev/null"'
    Get-JobCommand $w 'bash.exe' $true | Should -BeExactly 'printf "a\"b"'
  }
  It 'decodes Windows quoting when a guard comes before source' {
    $w = 'bash.exe -c "shopt -u extglob 2>/dev/null || true && source /c/u/.claude/shell-snapshots/snapshot-bash-1.sh && eval ''printf \"a\\\"b\"'' < /dev/null"'
    Get-JobCommand $w 'bash.exe' $true | Should -BeExactly 'printf "a\"b"'
  }
  It 'leaves backslashes alone where the -c string was not quoted for Windows (a POSIX ps line)' {
    $w = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1.sh && eval ''printf "a\"b"'' < /dev/null'
    Get-JobCommand $w 'bash' $false | Should -BeExactly 'printf "a\"b"'
  }
  It 'reads the Windows quoting from the wrapper, not from a quoted -c in the job''s own command (POSIX)' {
    $raw = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1.sh && eval ''bash -c "printf %s \"a b\"; sleep 300"'' < /dev/null'
    Get-JobCommand $raw 'bash' $false | Should -BeExactly 'bash -c "printf %s \"a b\"; sleep 300"'
  }
  It 'leaves a POSIX job alone even when its own command repeats the wrapper''s source line' {
    $raw = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1.sh && eval ''bash -c "source /tmp/shell-snapshots/snapshot-bash-2.sh; printf \"a b\""'' < /dev/null'
    Get-JobCommand $raw 'bash' $false | Should -BeExactly 'bash -c "source /tmp/shell-snapshots/snapshot-bash-2.sh; printf \"a b\""'
  }
  It 'decodes by the platform the process list came from when not told' {
    $w = 'bash -c "source /x/shell-snapshots/snapshot-bash-1.sh && eval ''printf \\\"a\\\"''"'
    $want = if ($IsWindows -or $env:OS -eq 'Windows_NT') { 'printf \"a\"' } else { 'printf \\\"a\\\"' }
    Get-JobCommand $w 'bash' | Should -BeExactly $want
  }
  # Claude Code writes a single quote inside the eval as '"'"' (Windows: '\"'\"'); the Windows line is copied
  # from a real job's Win32_Process command line (Claude Code 2.1.329).
  It 'keeps a single-quoted argument whole (Windows, as Claude Code wrote it)' {
    $w = '"C:\Program Files\Git\bin\bash.exe" -c "source /c/u/.claude/shell-snapshots/snapshot-bash-1.sh 2>/dev/null || true && { eval ''python -c ''\"''\"''import time; time.sleep(90)''\"''\"'''' < /dev/null; } && pwd -P >| /tmp/cwd"'
    Get-JobCommand $w 'bash.exe' $true | Should -BeExactly 'python -c ''import time; time.sleep(90)'''
    Get-JobLabel $w 'bash.exe' | Should -BeExactly 'python -c ''import time; time.sleep(90)'''
  }
  It 'keeps a single-quoted argument whole (POSIX)' {
    $raw = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1.sh && eval ''python -c ''"''"''import time; time.sleep(300)''"''"'''' < /dev/null'
    Get-JobCommand $raw 'bash' $false | Should -BeExactly 'python -c ''import time; time.sleep(300)'''
    Get-JobLabel $raw 'bash' | Should -BeExactly 'python -c ''import time; time.sleep(300)'''
  }
  # Between two backslashes Claude Code closes the quotes, puts an empty $'' and opens them again; copied from a
  # real job's Win32_Process command line (22 Dec 2026).
  It 'keeps a command whole past a doubled backslash (<form>)' -ForEach @(
    @{ form = 'Windows'; win = $true;  w = 'bash.exe -c "source /c/u/.claude/shell-snapshots/snapshot-bash-1.sh && { eval ''grep -E \"a\''$''''''\b\" x.txt; echo done'' < /dev/null; } && pwd -P >| /tmp/cwd"' }
    @{ form = 'POSIX';   win = $false; w = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1.sh && { eval ''grep -E "a\''$''''''\b" x.txt; echo done'' < /dev/null; } && pwd -P >| /tmp/cwd' }
  ) {
    Get-JobCommand $w 'bash' $win | Should -BeExactly 'grep -E "a\\b" x.txt; echo done'
    Get-JobLabel $w 'bash' | Should -Match 'x\.txt; echo done$'
  }
  # Claude Code quotes the command only when it needs to: a command of [A-Za-z0-9_./:=@+,-] alone is left bare.
  It 'takes a bare one-word command out of the wrapper (<form>)' -ForEach @(
    @{ form = 'Windows'; win = $true;  w = '"C:\Program Files\Git\bin\bash.exe" -c "source /c/u/.claude/shell-snapshots/snapshot-bash-1.sh 2>/dev/null || true && { eval ./worker.sh < /dev/null; } && pwd -P >| /tmp/cwd"' }
    @{ form = 'POSIX';   win = $false; w = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1.sh && { eval ./worker.sh < /dev/null; } && pwd -P >| /tmp/cwd' }
  ) {
    Get-JobCommand $w 'bash' $win | Should -BeExactly './worker.sh'
    Get-JobLabel $w 'bash' | Should -BeExactly (Get-JobLabel ($w -replace 'eval \./worker\.sh', "eval './worker.sh'") 'bash')   # as quoted
    Get-JobLabel $w 'bash' | Should -BeExactly 'worker.sh'
  }
  # eval is the wrapper's command (after { ; & or |), never the letters inside a word of the snapshot path
  It 'takes the job''s eval, not eval inside a path (<form>, <job>)' -ForEach @(
    @{ form = 'Windows'; win = $true;  job = './worker.sh';   label = 'worker.sh'; w = 'bash.exe -c "source ''/c/Users/u/retrieval experiments/.claude/shell-snapshots/snapshot-bash-1.sh'' && { eval ./worker.sh < /dev/null; } && pwd -P >| /tmp/cwd"' }
    @{ form = 'Windows'; win = $true;  job = 'sleep 300';     label = 'sleep 300'; w = 'bash.exe -c "source ''/c/Users/u/retrieval experiments/.claude/shell-snapshots/snapshot-bash-1.sh'' && { eval ''sleep 300'' < /dev/null; } && pwd -P >| /tmp/cwd"' }
    @{ form = 'POSIX';   win = $false; job = './worker.sh';   label = 'worker.sh'; w = 'bash -c source ''/home/u/retrieval experiments/claude/shell-snapshots/snapshot-bash-1.sh'' && { eval ./worker.sh < /dev/null; } && pwd -P >| /tmp/cwd' }
    @{ form = 'POSIX';   win = $false; job = 'sleep 300';     label = 'sleep 300'; w = 'bash -c source ''/home/u/retrieval experiments/claude/shell-snapshots/snapshot-bash-1.sh'' && { eval ''sleep 300'' < /dev/null; } && pwd -P >| /tmp/cwd' }
  ) {
    Get-JobCommand $w 'bash' $win | Should -BeExactly $job
    Get-JobLabel $w 'bash' | Should -BeExactly $label
  }
  It 'gives any other command line as it is' { Get-JobCommand 'python.exe -u  x.py' 'python.exe' | Should -BeExactly 'python.exe -u  x.py' }
  It 'gives the program''s name when there is no command line' { Get-JobCommand '' 'node.exe' | Should -BeExactly 'node.exe' }
}

Describe 'd with no PID to copy' {
  It 'flashes that the job has ended and copies nothing' {
    Mock Copy-Text { }
    $script:Flash = ''
    Copy-From 'd' @{ IdText = ''; IdWhat = 'job PID' }
    Should -Invoke Copy-Text -Times 0
    $script:Flash | Should -Match 'ended'
  }
}

Describe 'a job row''s cells' {
  BeforeAll { $jr = New-JobRow @{ Label = 'sleep 300'; Since = (Get-Date).AddMinutes(-5); Pid = 77; Kind = 'bash' } 's1' 's1' $null 1 }
  It 'colors its STATE as what its owner is awaiting (cyan)' { Cell-Color 'STATE' $jr | Should -Be 'cyan' }
  It 'has no context ceiling for CTX''s second line or hover' { Get-RowCeiling $jr | Should -BeNullOrEmpty }
  It 'reads plain running when the job''s start is not known' { (New-JobRow @{ Label = 'x'; Pid = 78; Kind = 'bash' } 's1' 's1' $null 1).STATE | Should -Be 'running' }
}

# Job rows start hidden (the owner's choice, 17 Dec 2026): -Jobs shows them at start, j toggles them.
Describe 'job rows at start' {
  BeforeAll {
    $ast = [scriptblock]::Create((Get-Content -Raw -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'))).Ast
    $script:JobsAt = $ast.Find({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' -and $n.Left.Extent.Text -eq '$script:ShowJobs' -and $n.Parent -eq $ast.EndBlock }, $true).Right.Extent.Text
  }
  It 'shows job rows at start only with -Jobs (Jobs <Jobs>, NoJobs <NoJobs>: <Want>)' -ForEach @(
    @{ Jobs = $false; NoJobs = $false; Want = $false }, @{ Jobs = $true; NoJobs = $false; Want = $true }, @{ Jobs = $false; NoJobs = $true; Want = $false }
    @{ Jobs = $true; NoJobs = $true; Want = $false }
  ) {
    $script:JobsAt | Should -Not -BeNullOrEmpty
    $at = [scriptblock]::Create("param(`$Jobs, `$NoJobs) $script:JobsAt")
    [bool](& $at $Jobs $NoJobs) | Should -Be $Want
  }
}
