# The "keep" window: how long gone sessions and stopped subagents stay listed. One setting for both,
# adjusted at runtime with + / -, seeded at startup from the closed-sessions log.
#   0  = keep nothing (rows go the moment they stop / leave)
#   -1 = keep forever (shown as ∞)
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:RealRead = ${function:Read-ClosedHistory}
  # a closed-sessions log: session id -> minutes since it ended, oldest first, as ctop appends them
  function Set-ClosedLog([string]$Path, $Ages) {
    [IO.File]::WriteAllLines($Path, [string[]]@(foreach ($id in $Ages.Keys) { '{"closedAt":"' + (Get-Date).AddMinutes(-$Ages[$id]).ToString('o') + '","why":"closed","sessionId":"' + $id + '"}' }))
  }
}

Describe 'ConvertTo-KeepMinutes' {
  It 'reads <Text> as <Minutes> minutes' -ForEach @(
    @{ Text = '0';       Minutes = 0 }
    @{ Text = '15';      Minutes = 15 }
    @{ Text = '15m';     Minutes = 15 }
    @{ Text = '90m';     Minutes = 90 }
    @{ Text = '2h';      Minutes = 120 }
    @{ Text = '1.5h';    Minutes = 90 }
    @{ Text = '1d';      Minutes = 1440 }
    @{ Text = '1w';      Minutes = 10080 }
    @{ Text = ' 2H ';    Minutes = 120 }
    @{ Text = '2 h';     Minutes = 120 }
    @{ Text = 'inf';     Minutes = -1 }
    @{ Text = 'INF';     Minutes = -1 }
    @{ Text = 'forever'; Minutes = -1 }
    @{ Text = 'all';     Minutes = -1 }
    @{ Text = '∞';       Minutes = -1 }
    @{ Text = '1h30m';   Minutes = 90 }
    @{ Text = '1d1h';    Minutes = 1500 }
    @{ Text = '1d 12h';  Minutes = 2160 }
  ) {
    ConvertTo-KeepMinutes $Text | Should -Be $Minutes
  }
  It 'holds <Text> to a window that starts after year 1' -ForEach @(@{ Text = '1500000000' }, @{ Text = '5000000000' }, @{ Text = '999999w' }) {
    $m = ConvertTo-KeepMinutes $Text
    { (Get-Date).AddMinutes(-$m) } | Should -Not -Throw
    Test-KeepWindow -At (Get-Date).AddDays(-5000) -Now (Get-Date) -KeepMinutes $m | Should -BeTrue
  }

  It 'rejects <Text>' -ForEach @(
    @{ Text = '' }, @{ Text = '   ' }, @{ Text = 'abc' }, @{ Text = '-5' }, @{ Text = '5x' }, @{ Text = 'h' }, @{ Text = '1h30' }
    @{ Text = 'h1' }, @{ Text = '1h x' }, @{ Text = '30 inf' }
  ) {
    # the message, not just "it threw": a missing function throws too
    { ConvertTo-KeepMinutes $Text } | Should -Throw -ExpectedMessage "*not a keep duration*"
  }
}

Describe 'Format-Keep' {
  It 'shows <Minutes> as <Text>' -ForEach @(
    @{ Minutes = 0;     Text = '0' }
    @{ Minutes = 15;    Text = '15m' }
    @{ Minutes = 45;    Text = '45m' }
    @{ Minutes = 60;    Text = '1h' }
    @{ Minutes = 90;    Text = '1h30m' }
    @{ Minutes = 720;   Text = '12h' }
    @{ Minutes = 1440;  Text = '1d' }
    @{ Minutes = 1500;  Text = '1d1h' }
    @{ Minutes = 10080; Text = '7d' }
    @{ Minutes = 43200; Text = '30d' }
    @{ Minutes = -1;    Text = '∞' }
  ) {
    Format-Keep $Minutes | Should -Be $Text
  }

  It 'round-trips <Minutes> through ConvertTo-KeepMinutes' -ForEach @(
    @{ Minutes = 90 }, @{ Minutes = 1500 }, @{ Minutes = 61 }, @{ Minutes = 10081 }
  ) {
    ConvertTo-KeepMinutes (Format-Keep $Minutes) | Should -Be $Minutes
  }

  It 'round-trips every ladder step through ConvertTo-KeepMinutes' {
    $m = 0
    while ($true) {
      ConvertTo-KeepMinutes (Format-Keep $m) | Should -Be $m
      if ($m -eq -1) { break }
      $m = Step-Keep $m 1
    }
  }
}

Describe 'Step-Keep' {
  It 'walks the whole ladder up from 0 to ∞' {
    $seen = @(0)
    $m = 0
    while ($m -ne -1) { $m = Step-Keep $m 1; $seen += $m }
    $seen | Should -Be @(0, 15, 30, 45, 60, 120, 240, 480, 720, 1440, 2880, 4320, 10080, 20160, 43200, -1)
  }

  It 'walks back down from ∞ to 0' {
    $seen = @(-1)
    $m = -1
    while ($m -ne 0) { $m = Step-Keep $m -1; $seen += $m }
    $seen | Should -Be @(-1, 43200, 20160, 10080, 4320, 2880, 1440, 720, 480, 240, 120, 60, 45, 30, 15, 0)
  }

  It 'stops at the ends: down from 0 stays 0, up from ∞ stays ∞' {
    Step-Keep 0 -1  | Should -Be 0
    Step-Keep -1 1  | Should -Be -1
  }

  It 'moves an off-ladder value <Start> to <Up> (up) and <Down> (down)' -ForEach @(
    @{ Start = 20;    Up = 30;  Down = 15 }
    @{ Start = 100;   Up = 120; Down = 60 }
    @{ Start = 50000; Up = -1;  Down = 43200 }
    @{ Start = 1;     Up = 15;  Down = 0 }
  ) {
    Step-Keep $Start 1  | Should -Be $Up
    Step-Keep $Start -1 | Should -Be $Down
  }
}

Describe 'Resolve-Keep (command-line parameters)' {
  It 'defaults to 15 minutes' {
    Resolve-Keep -Keep '' -SubagentWindowSeconds $null | Should -Be 15
  }
  It 'takes -Keep (or its alias -Linger) when given' {
    Resolve-Keep -Keep '2d' -SubagentWindowSeconds $null | Should -Be 2880
    Resolve-Keep -Keep '30' -SubagentWindowSeconds $null | Should -Be 30
  }
  It 'prefers -Keep over the old -SubagentWindow' {
    Resolve-Keep -Keep '1h' -SubagentWindowSeconds 900 | Should -Be 60
  }
  It 'converts the old -SubagentWindow seconds <Seconds> to <Minutes>' -ForEach @(
    @{ Seconds = 900;  Minutes = 15 }
    @{ Seconds = 3600; Minutes = 60 }
    @{ Seconds = 30;   Minutes = 1 }    # rounds up: never turns a non-zero window into "keep nothing"
    @{ Seconds = 0;    Minutes = -1 }   # its old meaning: until the parent goes away = forever
  ) {
    Resolve-Keep -Keep '' -SubagentWindowSeconds $Seconds | Should -Be $Minutes
  }
}

Describe 'Test-KeepWindow' {
  BeforeAll { $now = [datetime]'2026-10-31T12:00:00' }

  It 'keeps nothing at 0, even something that left this instant' {
    Test-KeepWindow -At $now -Now $now -KeepMinutes 0 | Should -BeFalse
  }
  It 'keeps everything at ∞, however old' {
    Test-KeepWindow -At $now.AddDays(-400) -Now $now -KeepMinutes -1 | Should -BeTrue
  }
  It 'keeps an entry exactly at the window edge, drops it just past' {
    Test-KeepWindow -At $now.AddMinutes(-15) -Now $now -KeepMinutes 15 | Should -BeTrue
    Test-KeepWindow -At $now.AddMinutes(-15).AddSeconds(-1) -Now $now -KeepMinutes 15 | Should -BeFalse
  }
  It 'keeps an entry stamped in the future (clock skew)' {
    Test-KeepWindow -At $now.AddMinutes(5) -Now $now -KeepMinutes 15 | Should -BeTrue
  }
}

# Local clocks skip an hour in spring, so 45 minutes across the change read as 1h45m.
Describe 'the keep window across the spring change to daylight time' {
  BeforeDiscovery {
    $jump = $null; $u = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
    for ($h = 0; $h -lt 8760 -and -not $jump; $h++) { if ([TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h + 1)) -gt [TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h))) { $jump = $u.AddHours($h + 1) } }
  }
  It 'keeps what ended 45 minutes ago in an hour''s window, and not what ended 75 minutes ago' -Skip:(-not $jump) -ForEach @(@{ Jump = $jump }) {
    $now = $Jump.AddMinutes(30).ToLocalTime(); $in = $now.ToUniversalTime().AddMinutes(-45).ToLocalTime(); $out = $now.ToUniversalTime().AddMinutes(-75).ToLocalTime()
    Test-KeepWindow -At $in -Now $now -KeepMinutes 60 | Should -BeTrue
    Test-KeepWindow -At $out -Now $now -KeepMinutes 60 | Should -BeFalse
    $d = @{ in = @{ Session = [pscustomobject]@{ sessionId = 'in' }; GoneAt = $in }; out = @{ Session = [pscustomobject]@{ sessionId = 'out' }; GoneAt = $out } }
    @(Get-KeptDeparted -Departed $d -Now $now -KeepMinutes 60 | ForEach-Object { $_.Session.sessionId }) | Should -Be @('in')
    Get-KeepCut $now 60 | Should -Be $now.ToUniversalTime().AddMinutes(-60) -Because 'what the Copilot readers go by'
  }
  # The start was worked out apart from the window's, an hour later: what ended before it was never read (Sol's round 1 on bc4973e)
  It 'reads the closed-sessions log again when a wider window reaches back over the change' -Skip:(-not $jump) -ForEach @(@{ Jump = $jump }) {
    $script:ClosedLogPath = Join-Path $TestDrive 'spring.jsonl'
    [IO.File]::WriteAllText($script:ClosedLogPath, '{"closedAt":"' + $Jump.AddMinutes(-40).ToLocalTime().ToString('o') + '","why":"closed","sessionId":"early"}' + "`n")
    $script:Departed = @{}; $script:Roster = @(); $script:HistoryFrom = [datetime]::MaxValue; $All = $false
    Mock Get-Date { $script:Clock }
    $script:Clock = $Jump.AddMinutes(-5).ToLocalTime(); Import-ClosedHistory 15; $script:Departed.Count | Should -Be 0
    $script:Clock = $Jump.AddMinutes(5).ToLocalTime(); Import-ClosedHistory 60; @($script:Departed.Keys) | Should -Be @('early')
  }
  It 'lists a thinking agent that wrote 2 minutes ago, at keep 0' -Skip:(-not $jump) -ForEach @(@{ Jump = $jump }) {
    Test-SubagentListed -LastWrite $Jump.AddMinutes(-1).ToLocalTime() -Now $Jump.AddMinutes(1).ToLocalTime() -KeepMinutes 0 -State 'thinking' -Finished $false | Should -BeTrue
  }
  It 'starts the window the plain way when no clock change falls in it' {
    $now = [datetime]'2026-07-01T12:00:00'
    Get-KeepCut $now 60 | Should -Be $now.AddMinutes(-60).ToUniversalTime()
  }
}

# In autumn they repeat an hour: at the second 1:35, what ended at the first 1:30, 65 minutes ago, read as 5 minutes ago
# (Sol's round 2 on 7e0cca5).
Describe 'the keep window across the autumn change from daylight time' {
  BeforeDiscovery {
    $back = $null; $u = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
    for ($h = 0; $h -lt 8760 -and -not $back; $h++) { if ([TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h + 1)) -lt [TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h))) { $back = $u.AddHours($h + 1) } }
  }
  BeforeEach {
    $now = $Back.AddMinutes(35).ToLocalTime(); $new = $now.ToUniversalTime().AddMinutes(-5).ToLocalTime(); $old = $now.ToUniversalTime().AddMinutes(-65).ToLocalTime()
  }
  It 'keeps what ended 5 minutes ago at 15 minutes, and not what ended an hour before that' -Skip:(-not $back) -ForEach @(@{ Back = $back }) {
    Test-KeepWindow -At $new -Now $now -KeepMinutes 15 | Should -BeTrue
    Test-KeepWindow -At $old -Now $now -KeepMinutes 15 | Should -BeFalse
    $d = @{ new = @{ Session = [pscustomobject]@{ sessionId = 'new' }; GoneAt = $new }; old = @{ Session = [pscustomobject]@{ sessionId = 'old' }; GoneAt = $old } }
    @(Get-KeptDeparted -Departed $d -Now $now -KeepMinutes 15 | ForEach-Object { $_.Session.sessionId }) | Should -Be @('new')
    @(Get-KeptDeparted -Departed $d -Now $now -KeepMinutes 90 | ForEach-Object { $_.Session.sessionId }) | Should -Be @('new', 'old') -Because 'the most recently ended comes first'
    Test-SubagentListed -LastWrite $old -Now $now -KeepMinutes 15 -State 'idle' -Finished $true | Should -BeFalse
  }
  # the hour the clocks repeat: 01:05 the second time is later than 01:50 the first
  It 'takes the later of two in the hour that repeats, for the list''s order and for one session''s two records' -Skip:(-not $back) -ForEach @(@{ Back = $back }) {
    $early = $Back.AddMinutes(-10).ToLocalTime(); $late = $Back.AddMinutes(5).ToLocalTime(); $late | Should -BeLessThan $early
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx'); $script:SortMode = 0; $script:Launched = $null
    $rows = foreach ($x in @('early', $early), @('late', $late)) {
      [pscustomobject]@{ _SessionId = $x[0]; _Gone = $x[1]; _StartedAt = $early; STATE = 'gone 1m'; NAME = $x[0]; PID = 1; _Parent = $null; _LaunchedBy = $null; _Spawner = ''; _Order = 0; _Depth = 0; _Act = @{ Cost = 0.0; Ctx = '-' }; _AgentCost = 0.0 } }
    @(Sort-Rows $rows)._SessionId | Should -Be @('late', 'early')
    $log = Join-Path $TestDrive 'twice.jsonl'
    [IO.File]::WriteAllLines($log, [string[]]@(foreach ($x in @('late', $late), @('early', $early)) { '{"closedAt":"' + ([DateTimeOffset]$x[1]).ToString('o') + '","sessionId":"s1","name":"' + $x[0] + '"}' }))
    Mock Get-Date { $Back.AddMinutes(6).ToLocalTime() }
    (Read-ClosedHistory -Path $log)['s1'].Session.name | Should -Be 'late'
  }
  It 'reads just the new one from the closed-sessions log' -Skip:(-not $back) -ForEach @(@{ Back = $back }) {
    $script:ClosedLogPath = Join-Path $TestDrive 'autumn.jsonl'
    [IO.File]::WriteAllText($script:ClosedLogPath, (@(foreach ($x in @('old', $old), @('new', $new)) { '{"closedAt":"' + $x[1].ToString('o') + '","why":"closed","sessionId":"' + $x[0] + '"}' }) -join "`n") + "`n")
    $script:Departed = @{}; $script:Roster = @(); $script:HistoryFrom = [datetime]::MaxValue; $All = $false; $script:Clock = $now
    Mock Get-Date { $script:Clock }
    Import-ClosedHistory 15; @($script:Departed.Keys) | Should -Be @('new')
  }
}

Describe 'Test-SubagentListed' {
  BeforeAll { $now = [datetime]'2026-10-31T12:00:00' }

  It 'always lists a working agent, whatever the window or its age' {
    Test-SubagentListed -LastWrite $now.AddHours(-5) -Now $now -KeepMinutes 0 -State 'working' -Finished $false | Should -BeTrue
  }
  It 'treats a working agent that Claude Code marked finished as stopped' {
    Test-SubagentListed -LastWrite $now.AddHours(-5) -Now $now -KeepMinutes 15 -State 'working' -Finished $true | Should -BeFalse
  }
  It 'lists a stopped agent within the window, drops it after' {
    Test-SubagentListed -LastWrite $now.AddMinutes(-10) -Now $now -KeepMinutes 15 -State 'idle' -Finished $true | Should -BeTrue
    Test-SubagentListed -LastWrite $now.AddMinutes(-20) -Now $now -KeepMinutes 15 -State 'idle' -Finished $true | Should -BeFalse
  }
  It 'drops a stopped agent at once when the window is 0' {
    Test-SubagentListed -LastWrite $now -Now $now -KeepMinutes 0 -State 'idle' -Finished $false | Should -BeFalse
  }
  It 'keeps a stopped agent forever at ∞' {
    Test-SubagentListed -LastWrite $now.AddDays(-20) -Now $now -KeepMinutes -1 -State 'idle' -Finished $true | Should -BeTrue
  }
  It 'keeps a thinking agent listed for at least 15 minutes even when the window is 0' {
    Test-SubagentListed -LastWrite $now.AddMinutes(-10) -Now $now -KeepMinutes 0 -State 'thinking' -Finished $false | Should -BeTrue
    Test-SubagentListed -LastWrite $now.AddMinutes(-16) -Now $now -KeepMinutes 0 -State 'thinking' -Finished $false | Should -BeFalse
  }
  It 'keeps a thinking agent for the whole window when it is longer than 15 minutes' {
    Test-SubagentListed -LastWrite $now.AddMinutes(-50) -Now $now -KeepMinutes 60 -State 'thinking' -Finished $false | Should -BeTrue
  }
}

Describe 'ConvertFrom-RosterPoll (a failed poll is not an empty roster)' {
  It 'leaves out an entry with no session ID and keeps the rest (<Case>)' -ForEach @(
    @{ Case = 'absent'; Bad = '{"pid":7,"kind":"interactive"}' }, @{ Case = 'null'; Bad = '{"pid":7,"sessionId":null}' }, @{ Case = 'empty'; Bad = '{"pid":7,"sessionId":""}' }
  ) {
    # (such an entry stopped ctop: "Index operation failed; the array index evaluated to null")
    $r = ConvertFrom-RosterPoll -ExitCode 0 -Stdout ('[' + $Bad + ',{"sessionId":"a","pid":8}]') -Stderr ''
    $r.Ok | Should -BeTrue
    @($r.Sessions | ForEach-Object { $_.sessionId }) | Should -Be @('a')
  }
  It 'accepts a clean exit with a JSON array of sessions' {
    $r = ConvertFrom-RosterPoll -ExitCode 0 -Stdout '[{"sessionId":"a","kind":"interactive"},{"sessionId":"b","kind":"background"}]' -Stderr ''
    $r.Ok | Should -BeTrue
    $r.Why | Should -BeNullOrEmpty
    @($r.Sessions).Count | Should -Be 2
    $r.Sessions[0].sessionId | Should -Be 'a'
  }
  It 'accepts a single-session array as one session' {
    $r = ConvertFrom-RosterPoll -ExitCode 0 -Stdout '[{"sessionId":"a"}]' -Stderr ''
    $r.Ok | Should -BeTrue
    @($r.Sessions).Count | Should -Be 1
  }
  It 'accepts [] as a real, empty roster' {
    $r = ConvertFrom-RosterPoll -ExitCode 0 -Stdout "  [ ]`n" -Stderr ''
    $r.Ok | Should -BeTrue
    @($r.Sessions).Count | Should -Be 0
  }
  It 'fails on a non-zero exit, with the first stderr line as the reason' {
    $r = ConvertFrom-RosterPoll -ExitCode 1 -Stdout '' -Stderr "`n  supervisor unavailable  `nmore detail`n"
    $r.Ok | Should -BeFalse
    $r.Why | Should -Be 'exit 1: supervisor unavailable'
  }
  It 'fails on a non-zero exit even when stdout holds a valid array' {
    (ConvertFrom-RosterPoll -ExitCode 2 -Stdout '[]' -Stderr '').Ok | Should -BeFalse
    (ConvertFrom-RosterPoll -ExitCode 2 -Stdout '[]' -Stderr '').Why | Should -Be 'exit 2'
  }
  It 'cuts a long stderr reason to 120 characters' {
    $r = ConvertFrom-RosterPoll -ExitCode 1 -Stdout '' -Stderr ('x' * 500)
    $r.Why.Length | Should -BeLessOrEqual 120
    $r.Why | Should -BeLike 'exit 1: xxx*…'
  }
  It 'fails with "<Why>" on stdout <Name>' -ForEach @(
    @{ Name = 'empty';        Stdout = '';                 Why = 'no output' }
    @{ Name = 'whitespace';   Stdout = "  `n ";            Why = 'no output' }
    @{ Name = 'html';         Stdout = '<html>oops</html>'; Why = 'output is not a JSON array' }
    @{ Name = 'an object';    Stdout = '{"error":"x"}';    Why = 'output is not a JSON array' }
    @{ Name = 'truncated';    Stdout = '[{"sessionId":';   Why = 'invalid JSON' }
  ) {
    $r = ConvertFrom-RosterPoll -ExitCode 0 -Stdout $Stdout -Stderr ''
    $r.Ok | Should -BeFalse
    $r.Why | Should -Be $Why
  }
}

Describe 'Read-ClosedHistory (seeding gone rows from the closed-sessions log)' {
  BeforeEach { $log = Join-Path $TestDrive "closed-$([guid]::NewGuid()).jsonl" }

  It 'returns nothing for a missing file' {
    (Read-ClosedHistory -Path (Join-Path $TestDrive 'nope.jsonl')).Count | Should -Be 0
  }
  It 'returns nothing for an empty file' {
    Set-Content -LiteralPath $log -Value '' -NoNewline
    (Read-ClosedHistory -Path $log).Count | Should -Be 0
  }
  It 'builds one entry per session, with the fields a gone row needs' {
    Set-Content -LiteralPath $log -Value @(
      '{"closedAt":"2026-10-30T10:00:00.0000000+00:00","why":"closed","name":"alpha","title":"T","sessionId":"s1","cwd":"/w/a","pid":11,"startedAt":1793400000000,"kind":"interactive"}'
    )
    $h = Read-ClosedHistory -Path $log
    $h.Count | Should -Be 1
    $e = $h['s1']
    $e.GoneAt | Should -Be ([DateTimeOffset]'2026-10-30T10:00:00+00:00').LocalDateTime
    $e.Cleared | Should -BeFalse
    $e.Successor | Should -Be ''
    $e.Session.sessionId | Should -Be 's1'
    $e.Session.name | Should -Be 'alpha'
    $e.Session.cwd | Should -Be '/w/a'
    $e.Session.pid | Should -Be 11
    $e.Session.startedAt | Should -Be 1793400000000
    $e.Session.kind | Should -Be 'interactive'
    $e.Session.title | Should -Be 'T'   # shown when the transcript (and its title) is gone
  }
  It 'keeps the newest entry when a session id appears more than once, whatever the line order' {
    Set-Content -LiteralPath $log -Value @(
      '{"closedAt":"2026-10-30T12:00:00+00:00","why":"closed","name":"new","sessionId":"s1"}'
      '{"closedAt":"2026-10-30T09:00:00+00:00","why":"closed","name":"old","sessionId":"s1"}'
    )
    (Read-ClosedHistory -Path $log)['s1'].Session.name | Should -Be 'new'
  }
  It 'keeps the first of two entries for one session at the same time' {
    Set-Content -LiteralPath $log -Value @(
      '{"closedAt":"2026-10-30T12:00:00+00:00","why":"closed","name":"first","sessionId":"s1"}'
      '{"closedAt":"2026-10-30T12:00:00+00:00","why":"closed","name":"second","sessionId":"s1"}'
    )
    (Read-ClosedHistory -Path $log)['s1'].Session.name | Should -Be 'first'
  }
  It 'marks a /clear as cleared and keeps its successor' {
    Set-Content -LiteralPath $log -Value '{"closedAt":"2026-10-30T10:00:00+00:00","why":"cleared","sessionId":"s1","successor":"s2"}'
    $e = (Read-ClosedHistory -Path $log)['s1']
    $e.Cleared | Should -BeTrue
    $e.Successor | Should -Be 's2'
  }
  It 'defaults kind to interactive for entries written before it was logged' {
    Set-Content -LiteralPath $log -Value '{"closedAt":"2026-10-30T10:00:00+00:00","why":"closed","sessionId":"s1"}'
    (Read-ClosedHistory -Path $log)['s1'].Session.kind | Should -Be 'interactive'
  }
  It 'skips malformed lines and entries without a session id or time' {
    Set-Content -LiteralPath $log -Value @(
      'not json'
      '{"closedAt":"2026-10-30T10:00:00+00:00","why":"closed"}'
      '{"why":"closed","sessionId":"s2"}'
      '{"closedAt":"not a date","sessionId":"s3"}'
      '{"closedAt":"2026-10-30T10:00:00+00:00","why":"closed","sessionId":"s4"}'
      ''
    )
    $h = Read-ClosedHistory -Path $log
    @($h.Keys) | Should -Be @('s4')
  }
  It 'agrees with the closed-sessions list about <Shape>' -ForEach @(
    @{ Shape = 'an unreadable date'; LineJson = '{"sessionId":"middle","closedAt":"abc"}'; Expected = @('new', 'old') }
    @{ Shape = 'a date in a singleton array'; LineJson = '{"sessionId":"middle","closedAt":["2026-11-29 12:00:00"]}'; Expected = @('new', 'middle', 'old') }
    @{ Shape = 'a nested array line'; LineJson = '[[{"sessionId":"x","closedAt":"2026-11-29T12:00:00"}]]'; Expected = @('new', 'old') }
  ) {
    [IO.File]::WriteAllLines($log, [string[]]@(
      '{"sessionId":"old","closedAt":"2026-11-29T08:00:00"}'
      $LineJson
      '{"sessionId":"new","closedAt":"2026-11-29T16:00:00"}'
    ))
    $script:ClosedLogPath = $log; Mock Find-Transcript { 'on disk' }
    $recs = @(Read-ClosedLog)
    @($recs | ForEach-Object { $_.sessionId }) | Should -Be $Expected
    $lines = @(Get-ClosedLines $recs)
    $lines[0].Text | Should -Match "\($($Expected.Count), newest first"
    $ids = @(foreach ($line in $lines) { if ($line -is [string] -and $line -match 'claude --resume (\w+)') { $Matches[1] } })
    $ids | Should -Be $Expected
    @((Read-ClosedHistory $log).Keys | Sort-Object) | Should -Be @($Expected | Sort-Object)
  }
  It 'reads a file that starts with a UTF-8 byte-order mark (as Windows PowerShell 5.1 writes it)' {
    $bom = [byte[]](0xEF, 0xBB, 0xBF)
    $body = [Text.Encoding]::UTF8.GetBytes('{"closedAt":"2026-10-30T10:00:00+00:00","why":"closed","sessionId":"s1"}' + "`n")
    [IO.File]::WriteAllBytes($log, $bom + $body)
    (Read-ClosedHistory -Path $log).ContainsKey('s1') | Should -BeTrue
  }
  It 'lists the sessions logged before a line whose time is long past (the clock was far behind)' {
    Set-ClosedLog $log ([ordered]@{ m50 = 50; m40 = 40; y1 = 525600; h5 = 300; m5 = 5 })
    @((Read-ClosedHistory $log 60).Keys | Sort-Object) | Should -Be @('m40', 'm5', 'm50')
  }
  It 'parses no line from over a day before the keep window (<Keep> min)' -ForEach @(
    @{ Keep = 15; Ids = @('m5'); Read = 3 }, @{ Keep = 60; Ids = @('m5', 'm50'); Read = 3 }
    @{ Keep = 0; Ids = @(); Read = 3 }, @{ Keep = -1; Ids = @('m5', 'm50', 'h5', 'd2', 'd9'); Read = 5 }
  ) {
    # parsing every line of a long log takes seconds (8,586 lines: 1 s on PowerShell 7, 4 s on 5.1), so of the older
    # ones only the time is looked at, as text (the file itself is loaded whole)
    Set-ClosedLog $log ([ordered]@{ d9 = 12960; d2 = 2880; h5 = 300; m50 = 50; m5 = 5 })
    Mock ConvertFrom-ClosedAt { [DateTimeOffset]::Parse([string]$value, [Globalization.CultureInfo]::InvariantCulture).LocalDateTime }
    @((Read-ClosedHistory $log $Keep).Keys | Sort-Object) | Should -Be @($Ids | Sort-Object)
    Should -Invoke ConvertFrom-ClosedAt -Times $Read -Exactly
  }
}

# Which session launched one is known only while both run; the log has it for the next ctop.
Describe 'the launches in the closed-sessions log' {
  BeforeEach {
    $script:ClosedLogPath = Join-Path $TestDrive "launches-$([guid]::NewGuid()).jsonl"; $script:ReadOnly = $script:RosterUnasked = $false; $All = $false
    $script:Departed = @{}; $script:Roster = @(); $script:HistoryFrom = [datetime]::MaxValue; $script:LoggedLaunches = @{}
    $script:Launched = @{ A = @{ By = 'P'; Pid = '2'; Start = 639000000000000001; JobPid = 9; Label = 'secret words'; Cost = 1.0; Least = $false } }
    function Log-Lines { if (Test-Path -LiteralPath $script:ClosedLogPath) { @([IO.File]::ReadAllLines($script:ClosedLogPath) | Where-Object { $_ }) } }
    function Launch-Line([string]$id, [int]$ago, [string]$by = 'P') { '{"launchedAt":"' + (Get-Date).AddMinutes(-$ago).ToString('o') + '","id":"' + $id + '","by":"' + $by + '","start":5}' }
  }
  AfterAll { $script:Launched = $null; $script:LoggedLaunches = @{}; $script:ReadOnly = $true; $script:ClosedLogPath = $null; $script:HistoryFrom = [datetime]::MaxValue; $script:Departed = @{} }
  It 'writes each once, and again when the session is run once more or its launcher goes on under another ID' {
    Write-Launches; Write-Launches; @(Log-Lines).Count | Should -Be 1
    $script:Launched.A = @{ By = 'P'; Pid = '3'; Start = 639000000000000002 }; Write-Launches; Write-Launches; @(Log-Lines).Count | Should -Be 2
    $script:Launched.A = @{ By = 'P2'; Pid = '3'; Start = 639000000000000002 }; Write-Launches; Write-Launches; @(Log-Lines).Count | Should -Be 3
    Log-Lines | Should -Not -Match 'secret' -Because 'a command can hold a key'
    Import-ClosedHistory 15; $script:LoggedLaunches.A.By, $script:LoggedLaunches.A.Start | Should -Be @('P2', 639000000000000002) -Because 'the last one stands'
    Write-Launches; @(Log-Lines).Count | Should -Be 3 -Because 'the next ctop finds it there'
  }
  It 'writes none <Case>' -ForEach @(
    @{ Case = 'for a snapshot'; Var = 'ReadOnly'; On = $true }
    @{ Case = 'before claude''s first answer'; Var = 'RosterUnasked'; On = $true }
    @{ Case = 'before a start has read which ones the log holds'; Var = 'Start'; On = 'live' }
  ) {
    Set-Variable -Scope Script -Name $Var -Value $On; Write-Launches; Log-Lines | Should -BeNullOrEmpty
    Set-Variable -Scope Script -Name $Var -Value $null; Write-Launches; @(Log-Lines).Count | Should -Be 1
  }
  It 'writes it at a later frame where another program holds the log' {
    [IO.File]::WriteAllText($script:ClosedLogPath, ''); $held = [IO.File]::Open($script:ClosedLogPath, 'Open', 'ReadWrite', 'None')
    try { Write-Launches } finally { $held.Dispose() }
    Write-Launches; @(Log-Lines).Count | Should -Be 1
  }
  It 'has them take no closed session''s place, in the list (x) or among the ended ones' {
    $closed = 1..3 | ForEach-Object { '{"closedAt":"' + (Get-Date).AddMinutes(-9 + $_).ToString('o') + '","why":"closed","sessionId":"s' + $_ + '"}' }
    [IO.File]::WriteAllLines($script:ClosedLogPath, [string[]]@($closed[0], (Launch-Line 'A' 8), $closed[1], (Launch-Line 'B' 7), (Launch-Line 'C' 6), $closed[2], (Launch-Line 'D' 5)))
    @(Read-ClosedLog 2 | ForEach-Object { $_.sessionId }) | Should -Be @('s3', 's2')
    @(Read-ClosedLog | ForEach-Object { $_.sessionId }) | Should -Be @('s3', 's2', 's1')
    Import-ClosedHistory 15; @($script:Departed.Keys | Sort-Object) | Should -Be @('s1', 's2', 's3'); $script:LoggedLaunches.Count | Should -Be 4
  }
  It 'reads those of a day before the keep window (<Keep>) and passes over what is none' -ForEach @(@{ Keep = 15; Want = @('day', 'new') }, @{ Keep = -1; Want = @('day', 'new', 'old') }) {
    [IO.File]::WriteAllLines($script:ClosedLogPath, [string[]]@((Launch-Line 'old' 3000), (Launch-Line 'day' 1400), '{"launchedAt":"2099-01-01T00:00:00","id":"new","by":', '{"launchedAt":"2099-01-01T00:00:00","id":"bad","by":"P","start":"soon"}', (Launch-Line 'new' 1)))
    Import-ClosedHistory $Keep; @($script:LoggedLaunches.Keys | Where-Object { $script:LoggedLaunches[$_].Start } | Sort-Object) | Should -Be $Want
  }
  It 'lists no closed session, and does not fail, while another program holds the log' {
    [IO.File]::WriteAllText($script:ClosedLogPath, "{}`n"); $held = [IO.File]::Open($script:ClosedLogPath, 'Open', 'ReadWrite', 'None')
    try { @(Read-ClosedLog).Count | Should -Be 0 } finally { $held.Dispose() }
  }
}

Describe 'Import-ClosedHistory (the closed-sessions log, as far back as the keep window)' {
  BeforeEach {
    $script:ClosedLogPath = Join-Path $TestDrive "closed-$([guid]::NewGuid()).jsonl"
    Set-ClosedLog $script:ClosedLogPath ([ordered]@{ d9 = 12960; h5 = 300; m50 = 50; m5 = 5 })
    $script:Departed = @{}; $script:Roster = @(); $script:HistoryFrom = [datetime]::MaxValue; $All = $false
  }
  It 'reads the rest when the window is widened, and nothing again when it is narrowed' {
    Mock Read-ClosedHistory { & $script:RealRead $Path $KeepMin }
    Import-ClosedHistory 15; @($script:Departed.Keys) | Should -Be @('m5')
    Import-ClosedHistory 60; @($script:Departed.Keys | Sort-Object) | Should -Be @('m5', 'm50')
    Import-ClosedHistory 30; Import-ClosedHistory 0; Import-ClosedHistory 60
    Should -Invoke Read-ClosedHistory -Times 2 -Exactly
    Import-ClosedHistory -1; $script:Departed.Count | Should -Be 4
    Import-ClosedHistory 43200; Import-ClosedHistory -1
    Should -Invoke Read-ClosedHistory -Times 3 -Exactly -Because 'after ∞ there is nothing more to read'
  }
  It 'reads a log that another program is <Case>, then or in a later frame, and does not stop ctop' -ForEach @(
    @{ Case = 'writing to'; Share = 'ReadWrite'; First = @('m5') }
    @{ Case = 'keeping to itself'; Share = 'None'; First = @() }
  ) {
    $held = [IO.File]::Open($script:ClosedLogPath, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]$Share)
    try { { Import-ClosedHistory 15 } | Should -Not -Throw } finally { $held.Dispose() }
    @($script:Departed.Keys) | Should -Be $First
    Import-ClosedHistory 15; @($script:Departed.Keys) | Should -Be @('m5')
  }
  It 'reads again when the clock is set back while ctop runs, for the window then starts earlier' {
    Import-ClosedHistory 60; @($script:Departed.Keys | Sort-Object) | Should -Be @('m5', 'm50')
    Mock Get-Date { [datetime]::Now.AddHours(-4.5) }
    Import-ClosedHistory 60; @($script:Departed.Keys | Sort-Object) | Should -Be @('h5', 'm5', 'm50')
  }
  It 'leaves out a session that is live again' {
    $script:Roster = @([pscustomobject]@{ sessionId = 'm50' })
    Import-ClosedHistory -1
    @($script:Departed.Keys | Sort-Object) | Should -Be @('d9', 'h5', 'm5')
  }
  It 'keeps what this run saw of a session: it ended again later than the log line read now' {
    $mine = @{ Session = [pscustomobject]@{ sessionId = 'h5' }; GoneAt = Get-Date; Cleared = $false; Successor = '' }
    $script:Departed['h5'] = $mine
    Import-ClosedHistory -1
    $script:Departed['h5'] | Should -Be $mine
  }
  It 'takes background sessions only with -All' {
    Add-Content -LiteralPath $script:ClosedLogPath -Value ('{"closedAt":"' + (Get-Date).AddMinutes(-1).ToString('o') + '","sessionId":"bg","kind":"background"}')
    Import-ClosedHistory 15
    @($script:Departed.Keys) | Should -Be @('m5')
    $script:HistoryFrom = [datetime]::MaxValue; $All = $true
    Import-ClosedHistory 15
    @($script:Departed.Keys | Sort-Object) | Should -Be @('bg', 'm5')
  }
}

Describe 'Initialize-Feed' {
  It 'starts the roster poll and leaves the history and the saved scans for the frames, which show the sessions first' {
    Mock Get-RegistryRoster { }; Mock Update-TranscriptIndex { }
    Mock Start-RosterPoll { }; Mock Import-ClosedHistory { }; Mock Load-ScanCache { }
    Initialize-Feed; $script:Start = $null
    Should -Invoke Start-RosterPoll -Times 1 -Exactly; Should -Invoke Import-ClosedHistory -Times 0 -Exactly; Should -Invoke Load-ScanCache -Times 0 -Exactly
  }
}

Describe 'Update-Departed (who left the roster)' {
  BeforeAll {
    function S([string]$id, $procId = $null) { [pscustomobject]@{ sessionId = $id; pid = $procId; name = "n-$id"; cwd = '/w' } }
    $now = [datetime]'2026-10-31T12:00:00'
  }

  It 'records a session that left, and returns it for the closed log' {
    $d = @{}
    $left = @(Update-Departed -Departed $d -OldRoster @((S 'a' 1), (S 'b' 2)) -Live @((S 'a' 1)) -Now $now)
    $d.Keys | Should -Be @('b')
    $d['b'].GoneAt | Should -Be $now
    $d['b'].Cleared | Should -BeFalse
    $left.Count | Should -Be 1
    $left[0].Session.sessionId | Should -Be 'b'
    $left[0].Why | Should -Be 'closed'
  }
  It 'treats a new session id on the same pid as a /clear, with the successor' {
    $d = @{}
    $left = @(Update-Departed -Departed $d -OldRoster @((S 'a' 7)) -Live @((S 'z' 7)) -Now $now)
    $d['a'].Cleared | Should -BeTrue
    $d['a'].Successor | Should -Be 'z'
    $left[0].Why | Should -Be 'cleared'
    $left[0].Successor | Should -Be 'z'
  }
  It 'does not record or return a session twice' {
    $d = @{}
    Update-Departed -Departed $d -OldRoster @((S 'b' 2)) -Live @() -Now $now | Out-Null
    $again = @(Update-Departed -Departed $d -OldRoster @((S 'b' 2)) -Live @() -Now $now.AddMinutes(1))
    $again.Count | Should -Be 0
    $d['b'].GoneAt | Should -Be $now
  }
  It 'forgets a gone session that is live again (resumed)' {
    $d = @{ b = @{ Session = (S 'b'); GoneAt = $now.AddDays(-1); Cleared = $false; Successor = '' } }
    Update-Departed -Departed $d -OldRoster @() -Live @((S 'b' 3)) -Now $now | Out-Null
    $d.ContainsKey('b') | Should -BeFalse
  }
  It 'never prunes by age: the keep window is applied when drawing, so it can be widened later' {
    $d = @{ old = @{ Session = (S 'old'); GoneAt = $now.AddDays(-40); Cleared = $false; Successor = '' } }
    Update-Departed -Departed $d -OldRoster @() -Live @() -Now $now | Out-Null
    $d.ContainsKey('old') | Should -BeTrue
  }
}

Describe 'Get-KeptDeparted (gone rows inside the window)' {
  BeforeAll {
    $now = [datetime]'2026-10-31T12:00:00'
    $d = @{
      recent = @{ Session = [pscustomobject]@{ sessionId = 'recent' }; GoneAt = $now.AddMinutes(-5) }
      hour   = @{ Session = [pscustomobject]@{ sessionId = 'hour' };   GoneAt = $now.AddMinutes(-70) }
      week   = @{ Session = [pscustomobject]@{ sessionId = 'week' };   GoneAt = $now.AddDays(-6) }
    }
  }
  It 'returns only entries inside a <Keep>-minute window' -ForEach @(
    @{ Keep = 0;     Ids = @() }
    @{ Keep = 15;    Ids = @('recent') }
    @{ Keep = 120;   Ids = @('hour', 'recent') }
    @{ Keep = -1;    Ids = @('hour', 'recent', 'week') }
  ) {
    $ids = @(Get-KeptDeparted -Departed $d -Now $now -KeepMinutes $Keep | ForEach-Object { $_.Session.sessionId } | Sort-Object)
    $ids | Should -Be $Ids
  }
  It 'returns the most recently gone first (history loads, and is listed, newest first)' {
    @(Get-KeptDeparted -Departed $d -Now $now -KeepMinutes -1 | ForEach-Object { $_.Session.sessionId }) | Should -Be @('recent', 'hour', 'week')
  }
}

Describe 'Format-GoneNote (the peek line for a gone row)' {
  # exact text: fragment checks can let a garbled sentence through
  It 'reads right when <Case>' -ForEach @(
    @{ Case = 'closed, transcript on disk'; Cleared = $false; Successor = ''; Disk = $true
       Text = '  GONE         left the roster 5m ago (transcript still on disk; resume below)' }
    @{ Case = 'closed, transcript deleted'; Cleared = $false; Successor = ''; Disk = $false
       Text = '  GONE         left the roster 5m ago; its transcript is not on disk, so it cannot be resumed' }
    @{ Case = 'cleared, transcript on disk'; Cleared = $true; Successor = 'abcdef1234567890'; Disk = $true
       Text = '  CLEARED      /clear 5m ago — the process continues as session abcdef12…; this pre-clear conversation is still resumable (below)' }
    @{ Case = 'cleared, transcript deleted'; Cleared = $true; Successor = 'abcdef1234567890'; Disk = $false
       Text = '  CLEARED      /clear 5m ago — the process continued as session abcdef12…; the pre-clear transcript is not on disk, so it cannot be resumed' }
    @{ Case = 'cleared, successor not logged (older log entries)'; Cleared = $true; Successor = ''; Disk = $true
       Text = '  CLEARED      /clear 5m ago — the process continues as a new session id; this pre-clear conversation is still resumable (below)' }
    @{ Case = 'cleared, short successor id'; Cleared = $true; Successor = 'abc'; Disk = $true
       Text = '  CLEARED      /clear 5m ago — the process continues as session abc…; this pre-clear conversation is still resumable (below)' }
  ) {
    Format-GoneNote -Ago '5m' -Cleared $Cleared -Successor $Successor -HasTranscript $Disk | Should -BeExactly $Text
  }
}

Describe 'Test-KindListed (one rule for live and historical sessions)' {
  It 'lists <Kind> with -All:<All> -> <Listed>' -ForEach @(
    @{ Kind = 'interactive'; All = $false; Listed = $true }
    @{ Kind = 'background';  All = $false; Listed = $false }
    @{ Kind = 'background';  All = $true;  Listed = $true }
    @{ Kind = '';            All = $false; Listed = $false }
    @{ Kind = 'interactive'; All = $true;  Listed = $true }
  ) {
    Test-KindListed $Kind $All | Should -Be $Listed
  }
}
