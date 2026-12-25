# Claude Code's live-session registry (<config>/sessions/<pid>.json): what ctop reads when there is no
# claude command (VS Code alone, running its own Claude agent), and what labels a session's VIA.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'Read-SessionRegistry' {
  BeforeAll {
    $dir = Join-Path $TestDrive 'sessions'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    function Put([string]$name, [string]$text) { [IO.File]::WriteAllText((Join-Path $dir $name), $text) }
    Put '4242.json' '{"pid":4242,"sessionId":"s-good","kind":"interactive","entrypoint":"sdk-ts","status":"busy","startedAt":1793570000000,"name":"one"}'
    Put '4343.json' '{"pid":4343,"sessionId":"s-half'                         # being written
    Put '4444.json' '{"kind":"interactive"}'                                  # no pid, no session
    Put '4242.0123abcd.key' 'not-json secret'                                 # a secret beside it: never read
    Put 'notes.json.bak' '{"pid":1,"sessionId":"x"}'
  }
  It 'returns the complete entries and skips the rest' {
    $r = @(Read-SessionRegistry $dir)
    $r.Count | Should -Be 1
    $r[0].sessionId | Should -Be 's-good'
    $r[0].entrypoint | Should -Be 'sdk-ts'
  }
  It 'returns nothing, and does not fail, when the folder does not exist' {
    @(Read-SessionRegistry (Join-Path $TestDrive 'nope')).Count | Should -Be 0
  }
}

Describe 'Test-RegistryLive (a leftover entry, or its pid given to another process)' {
  BeforeAll {
    $began = [DateTimeOffset]::new(2026, 11, 1, 12, 0, 0, [TimeSpan]::Zero)
    $entry = [pscustomobject]@{ pid = 77; sessionId = 's'; startedAt = $began.ToUnixTimeMilliseconds() }
    $at = $began.LocalDateTime
  }
  It 'is not live when no process has the pid' { Test-RegistryLive $entry { param($id) $null } | Should -BeFalse }
  It 'is live when the process started before the session did' { Test-RegistryLive $entry { param($id) $at.AddMinutes(-3) } | Should -BeTrue }
  It 'is live when the process started with it (within 5 s after)' { Test-RegistryLive $entry { param($id) $at.AddSeconds(4) } | Should -BeTrue }
  It 'is not live when the process started after the session (the pid was reused)' { Test-RegistryLive $entry { param($id) $at.AddMinutes(10) } | Should -BeFalse }
  It 'is live when the start time cannot be read (the process is there)' { Test-RegistryLive $entry { param($id) 'unknown' } | Should -BeTrue }
  # procStart as Claude Code writes it on Windows: its process's start as a FILETIME, in text
  It 'tells its own process from one given its pid within 5 s, by procStart (<Sec> s later: <Live>)' -ForEach @(@{ Sec = 0; Live = $true }, @{ Sec = 0.4; Live = $true }, @{ Sec = 4; Live = $false }, @{ Sec = -60; Live = $false }) {
    $e = [pscustomobject]@{ pid = 77; sessionId = 's'; startedAt = $entry.startedAt; procStart = [string]$at.ToFileTimeUtc() }
    Test-RegistryLive $e { param($id) $at.AddSeconds($Sec) } | Should -Be $Live
    Test-RegistryLive $e { param($id) 'unknown' } | Should -BeTrue
    $e.procStart = '8123456'   # not a FILETIME (another system's): by its start time, as with none
    Test-RegistryLive $e { param($id) $at.AddSeconds($Sec) } | Should -BeTrue
  }
  It 'is live when the entry has no start time' {
    Test-RegistryLive ([pscustomobject]@{ pid = 77; sessionId = 's' }) { param($id) $at } | Should -BeTrue
  }
}

Describe 'Get-RegistryRoster (the real process table)' {
  It 'lists the session of a running process and drops a dead or reused pid' {
    $script:ConfigDir = Join-Path $TestDrive 'cfg'
    $dir = Join-Path $script:ConfigDir 'sessions'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    [IO.File]::WriteAllText((Join-Path $dir "$PID.json"), ('{"pid":' + $PID + ',"sessionId":"s-live","kind":"interactive","startedAt":' + $now + '}'))
    # pid 2147483000: nothing runs there
    [IO.File]::WriteAllText((Join-Path $dir '2147483000.json'), ('{"pid":2147483000,"sessionId":"s-dead","kind":"interactive","startedAt":' + $now + '}'))
    # this process, but the entry says the session began years before it: a leftover whose pid was reused
    [IO.File]::WriteAllText((Join-Path $dir 'old.json'), ('{"pid":' + $PID + ',"sessionId":"s-reused","kind":"interactive","startedAt":1577836800000}'))
    @(Get-RegistryRoster | ForEach-Object { $_.sessionId }) | Should -Be @('s-live')
  }
  It 'treats an unconvertible registry pid as dead and keeps the surrounding live entries' {
    $script:ConfigDir = Join-Path $TestDrive 'cfg-bad-pid'
    $dir = Join-Path $script:ConfigDir 'sessions'; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    [IO.File]::WriteAllText((Join-Path $dir '11.json'), '{"pid":11,"sessionId":"good-one"}')
    [IO.File]::WriteAllText((Join-Path $dir '22.json'), '{"pid":"abc","sessionId":"bad"}')
    [IO.File]::WriteAllText((Join-Path $dir '33.json'), '{"pid":33,"sessionId":"good-two"}')
    Mock Find-Process { if ($id -in 11, 33) { [pscustomobject]@{ Id = $id; StartTime = $null } } }
    Test-RegistryLive ([pscustomobject]@{ pid = 'abc' }) { throw 'An invalid pid must not be looked up' } | Should -BeFalse
    @(Get-RegistryRoster | ForEach-Object { $_.sessionId } | Sort-Object) | Should -Be @('good-one', 'good-two')
  }
}

Describe 'Get-EntrypointLabel (VIA)' {
  It 'reads <In> as <Out>' -ForEach @(
    @{ In = 'claude-vscode'; Out = 'vscode' }
    @{ In = 'sdk-ts';        Out = 'sdk' }
    @{ In = 'sdk-py';        Out = 'sdk' }
    @{ In = 'cli';           Out = 'cli' }
    @{ In = 'sdk-cli';       Out = 'claude -p' }
    @{ In = 'remote';        Out = 'remote' }
    @{ In = '';              Out = '-' }
    @{ In = "evil$([char]27)[31mred"; Out = 'evilred' }
    @{ In = 'a-very-long-entrypoint-name'; Out = 'a-very-long-' }
  ) {
    Get-EntrypointLabel $In | Should -BeExactly $Out
  }
}

Describe 'Read-ClosedHistory keeps what a gone session ran in (VIA after a restart)' {
  It 'restores entrypoint from the closed log' {
    $log = Join-Path $TestDrive 'closed-via.jsonl'
    [IO.File]::WriteAllText($log, (@{ closedAt = '2026-11-01T22:00:00Z'; why = 'closed'; name = 'n1'; sessionId = 's-via'; pid = 77; startedAt = 1793500000000
                                     kind = 'interactive'; entrypoint = 'sdk-ts' } | ConvertTo-Json -Compress) + "`n")
    $h = Read-ClosedHistory $log
    $h['s-via'].Session.entrypoint | Should -Be 'sdk-ts'
    Get-EntrypointLabel ([string]$h['s-via'].Session.entrypoint) | Should -Be 'sdk'
  }
}

Describe 'Get-RegistryRoster: an entry caught half-written is not a session that ended' {
  BeforeDiscovery {
    $back = $null; $u = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
    for ($h = 0; $h -lt 8760 -and -not $back; $h++) { if ([TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h + 1)) -lt [TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h))) { $back = $u.AddHours($h + 1) } }
  }
  BeforeAll {
    $script:ConfigDir = Join-Path $TestDrive 'cfg-half'; $ConfigDir = $script:ConfigDir
    $reg = Join-Path $ConfigDir 'sessions'; New-Item -ItemType Directory -Force -Path $reg | Out-Null
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $good = '{"pid":' + $PID + ',"sessionId":"s-live","kind":"interactive","entrypoint":"sdk-ts","status":"idle","startedAt":' + $now + '}'
    $file = Join-Path $reg "$PID.json"
  }
  It 'keeps the session while its entry cannot be read and its process still runs' {
    [IO.File]::WriteAllText($file, $good)
    $script:Roster = @(Get-RegistryRoster)
    @($script:Roster).Count | Should -Be 1
    [IO.File]::WriteAllText($file, $good.Substring(0, 30))   # being rewritten
    $r = @(Get-RegistryRoster)
    $r.Count | Should -Be 1
    $r[0].sessionId | Should -Be 's-live'
  }
  # it kept the status last read for as long as the entry could not be read
  It 'takes STATE from the transcript once the entry has been unreadable for 30 s, not from the status last read' {
    [IO.File]::WriteAllText($file, $good)
    $script:Roster = @(Get-RegistryRoster)
    [IO.File]::WriteAllText($file, $good.Substring(0, 30))
    foreach ($poll in @{ After = 0; Want = 'idle' }, @{ After = 20; Want = 'idle' }, @{ After = 31; Want = 'working' }, @{ After = 60; Want = 'working' }) {
      $script:Ahead = $poll.After; Mock Get-Date { [datetime]::Now.AddSeconds($script:Ahead) }
      $script:Roster = @(Get-RegistryRoster)
      Resolve-State $script:Roster[0] @{ State = 'working' } $null | Should -Be $poll.Want -Because "$($poll.After) s after the first miss"
    }
    [IO.File]::WriteAllText($file, $good)
    Resolve-State @(Get-RegistryRoster)[0] @{ State = 'working' } $null | Should -Be 'idle' -Because 'it can be read again'
  }
  It 'takes it as soon in autumn, when the clock is set back an hour meanwhile' -Skip:(-not $back) -ForEach @(@{ Back = $back }) {
    [IO.File]::WriteAllText($file, $good)
    $script:Roster = @(Get-RegistryRoster)
    [IO.File]::WriteAllText($file, $good.Substring(0, 30))
    Mock Test-RegistryLive { $true }; Mock Get-Date { $script:Clock }
    foreach ($poll in @{ After = -5; Want = 'idle' }, @{ After = 10; Want = 'idle' }, @{ After = 40; Want = 'working' }) {
      $script:Clock = $Back.AddSeconds($poll.After).ToLocalTime()
      $script:Roster = @(Get-RegistryRoster)
      Resolve-State $script:Roster[0] @{ State = 'working' } $null | Should -Be $poll.Want -Because "$($poll.After + 5) s after the first miss"
    }
  }
  It 'drops it once its process is gone, readable or not' {
    $dead = 2147483000
    $script:Roster = @([pscustomobject]@{ pid = $dead; sessionId = 's-dead'; kind = 'interactive'; startedAt = $now })
    [IO.File]::WriteAllText((Join-Path $reg "$dead.json"), '{"pid":2147483000,"sessionId":"s-de')
    @(Get-RegistryRoster | Where-Object { $_.sessionId -eq 's-dead' }).Count | Should -Be 0
  }
  It 'does not invent a session from an unreadable entry it never knew' {
    $script:Roster = @()
    [IO.File]::WriteAllText($file, $good.Substring(0, 30))
    @(Get-RegistryRoster).Count | Should -Be 0
  }
}

# The claude command found at start can go away while ctop runs (uninstalled, or caught mid-update): the poll
# then reads Claude Code's registry, as with no claude command at all, instead of stopping ctop.
Describe 'Start-RosterPoll: a claude command that will not start' {
  It 'reads the registry instead' {
    $script:ConfigDir = Join-Path $TestDrive 'cfg-nostart'; $ConfigDir = $script:ConfigDir
    New-Item -ItemType Directory -Force -Path (Join-Path $ConfigDir 'sessions') | Out-Null
    $script:ClaudeCmd = Join-Path $TestDrive 'gone/claude.exe'
    $script:Roster = @(); $script:RegistryUnreadable = @(); $script:Poll = $null
    try { { Start-RosterPoll } | Should -Not -Throw }
    finally { $script:ClaudeCmd = $null }
    $script:Poll.ContainsKey('Registry') | Should -BeTrue
  }
  It 'reads the registry when the claude.cmd it found is gone (cmd.exe itself would still start)' {
    $script:ConfigDir = Join-Path $TestDrive 'cfg-nocmd'; $ConfigDir = $script:ConfigDir
    New-Item -ItemType Directory -Force -Path (Join-Path $ConfigDir 'sessions') | Out-Null
    $script:ClaudeCmd = Join-Path $TestDrive 'gone/claude.cmd'
    $script:Roster = @(); $script:RegistryUnreadable = @(); $script:Poll = $null
    try { Start-RosterPoll } finally { $script:ClaudeCmd = $null }
    $script:Poll.ContainsKey('Registry') | Should -BeTrue
  }
}

# claude took 0.4 s of a processor for each answer, every 2 s, and a file of its registry changed in 4 of 120 such spans (25 Dec 2026)
Describe 'Start-RosterPoll: when claude is asked again' {
  BeforeAll {
    # a stand-in for claude: it prints a file, and fails where there is one named fail
    $bin = Join-Path $TestDrive 'bin'; $null = New-Item -ItemType Directory -Force -Path $bin
    if ($IsWindows -or $env:OS -eq 'Windows_NT') { $claude = Join-Path $bin 'claude.cmd'; [IO.File]::WriteAllText($claude, "@type `"%~dp0answer.json`"`r`n@if exist `"%~dp0fail`" exit /b 1`r`n") }
    else { $claude = Join-Path $bin 'claude'; [IO.File]::WriteAllText($claude, "#!/bin/sh`ncd `"`$(dirname `"`$0`")`"; cat answer.json; [ ! -e fail ]`n"); chmod +x $claude }
    function Set-Answer([string]$json, [bool]$fails = $false) { [IO.File]::WriteAllText((Join-Path $bin 'answer.json'), $json); if ($fails) { [IO.File]::WriteAllText((Join-Path $bin 'fail'), '') } else { [IO.File]::Delete((Join-Path $bin 'fail')) } }
    function Write-Entry([string]$name, [string]$text, [int]$second = 0) { $f = Join-Path $ConfigDir "sessions/$name"; [IO.File]::WriteAllText($f, $text); [IO.File]::SetLastWriteTimeUtc($f, $t0.AddSeconds($second)) }
    function Ask([switch]$Now) { Start-RosterPoll -Now:$Now; [bool]$script:Poll.Proc }
    function Take { $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not ($ok = Read-Roster) -and $script:Poll -and $sw.Elapsed.TotalSeconds -lt 20) { Start-Sleep -Milliseconds 10 }; $ok }
  }
  BeforeEach {
    $t0 = [datetime]'2026-12-25T08:00:00Z'; $script:ConfigDir = $ConfigDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $null = New-Item -ItemType Directory -Force -Path (Join-Path $ConfigDir 'sessions')
    Mock Update-TranscriptIndex { }; Mock Start-ProcPoll { }; Mock Write-ClosedLog { }; Mock Find-Transcript { }
    $script:ClaudeCmd = $claude; $script:PollTimeoutS = 20; $All = $false; $script:Roster = @(); $script:Departed = @{}; $script:Launched = $null; $script:Poll = $script:Asked = $null; $script:RosterUnasked = $false
    Write-Entry "$PID.json" ('{"pid":' + $PID + ',"sessionId":"s1","entrypoint":"cli","status":"idle"}')
    Set-Answer ('[{"sessionId":"s1","pid":' + $PID + ',"kind":"interactive","status":"idle"},{"sessionId":"b1","id":"7","kind":"interactive","state":"blocked"}]')
    Ask | Should -BeTrue; Take | Should -BeTrue
  }
  AfterEach { $script:ClaudeCmd = $script:Poll = $script:Asked = $null; $script:Roster = @(); $script:Departed = @{} }
  It 'not while its last answer stands, and all that follows an answer is done again' {
    $script:PollMs = 812
    foreach ($n in 1, 2) { Ask | Should -BeFalse; Take | Should -BeTrue }
    "$(@($script:Roster | ForEach-Object { "$($_.sessionId) $($_.entrypoint)" }) -join ', '); $($script:PollMs)" | Should -Be 's1 cli, b1 ; 812' -Because 'the time shown is the one that claude took'
    Should -Invoke Start-ProcPoll -Times 3 -Exactly; Should -Invoke Update-TranscriptIndex -Times 3 -Exactly
  }
  It '<Asked>: <Case>' -ForEach @(
    @{ Asked = $true; Case = 'a status changed to one of the same length'; Change = { Write-Entry "$PID.json" ('{"pid":' + $PID + ',"sessionId":"s1","entrypoint":"cli","status":"busy"}') 1 } }
    @{ Asked = $true; Case = 'an entry was written again in the same moment, longer'; Change = { Write-Entry "$PID.json" ('{"pid":' + $PID + ',"sessionId":"s1","entrypoint":"cli","status":"waiting"}') } }
    @{ Asked = $true; Case = 'a session has come'; Change = { Write-Entry '4.json' '{}' } }
    @{ Asked = $true; Case = 'a session''s entry has gone'; Change = { Remove-Item (Join-Path $ConfigDir "sessions/$PID.json") } }
    @{ Asked = $true; Case = 'a session''s entry has gone and another''s, as long and of the same moment, has come'; Change = { Rename-Item (Join-Path $ConfigDir "sessions/$PID.json") '4.json' } }
    @{ Asked = $false; Case = 'a file that is no entry changed'; Change = { Write-Entry '4.key' 'x' } }
    @{ Asked = $true; Case = 'a session''s process has ended, whose entry a crash left behind'; Change = { Mock Find-Process { } } }
    @{ Asked = $true; Case = 'the registry cannot be looked at'; Change = { Remove-Item (Join-Path $ConfigDir 'sessions') -Recurse } }
    @{ Asked = $true; Case = 'the registry could not be looked at the last time either'; Change = { Remove-Item (Join-Path $ConfigDir 'sessions') -Recurse; $null = Ask; $null = Take } }
    @{ Asked = $true; Case = '11 s have passed: the registry has nothing of a background session with no process'; Change = { $script:Asked.At = (Get-Date).AddSeconds(-11) } }
    @{ Asked = $false; Case = '8 s have passed'; Change = { $script:Asked.At = (Get-Date).AddSeconds(-8) } }
  ) { . $Change; Ask | Should -Be $Asked }
  It 'when r is pressed, whatever has changed' { Ask -Now | Should -BeTrue }
  It 'and a frame takes an answer that is here at once: none waits for the next one, with a * for a poll that runs (<Case>)' -ForEach @(
    @{ Case = 'the last one stands'; Change = { } }
    @{ Case = 'there is no claude command'; Change = { $script:ClaudeCmd = $null } }
  ) {
    Mock Read-ProcPoll { }; Mock Get-Feeds { }; Mock Write-SwallowedErrors { }; Mock Import-ClosedHistory { }; Mock Build-Rows { }; Mock Format-Frame { @{} }
    . $Change; $RosterInterval = 2; $script:PollAt = $was = (Get-Date).AddSeconds(-3); $script:Start = $null
    $null = Invoke-Frame (New-View); $script:Poll | Should -BeNullOrEmpty; $script:PollAt | Should -BeGreaterThan $was
  }
  It 'and with no claude running there is nothing to stop as ctop ends' { { Stop-RosterPoll @{ Registry = @() } } | Should -Not -Throw }
  It 'and a session with no row can have a pid that is no number' {
    Set-Answer '[{"sessionId":"b2","pid":"none","kind":"background"}]'; Ask -Now | Should -BeTrue; Take | Should -BeTrue
    $script:Roster.Count | Should -Be 0; Ask | Should -BeFalse
  }
  It 'after it failed, and where an entry changed while it was answering' {
    Set-Answer '' $true; Ask -Now | Should -BeTrue; Take | Should -BeFalse
    Set-Answer '[]'; Ask | Should -BeTrue; Write-Entry '4.json' '{}'; Take | Should -BeTrue
    Ask | Should -BeTrue; Take | Should -BeTrue; Ask | Should -BeFalse
  }
}

# A process ctop may not open has no StartTime, and reading it raises no error on either runtime (seen for pid 4
# from an unelevated shell, 2026-11-23): a start time that can't be read, which Test-ProcessSince takes as live
# for a registry entry or a Cline session and not for a Copilot CLI lock.
Describe 'Get-ProcessStart: a process whose start time cannot be read' {
  It 'says unknown, not that no process has the pid' {
    Mock Find-Process { [pscustomobject]@{ Id = 4242; StartTime = $null } }
    Get-ProcessStart 4242 | Should -Be 'unknown'
  }
  It 'says $null when no process has the pid' {
    Get-ProcessStart 2147483646 | Should -BeNullOrEmpty
  }
  It 'says when a process started' { Get-ProcessStart $PID | Should -Be (Get-Process -Id $PID).StartTime }
}
