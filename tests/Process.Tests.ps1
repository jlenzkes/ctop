# Stopping a roster poll ends everything it started (Windows only: it needs cmd.exe and Win32_Process).
# Runs in both Windows CI jobs: PowerShell 7 takes Kill($true), Windows PowerShell 5.1 the parent-id walk.
BeforeDiscovery {
  $script:notWindows = [Environment]::OSVersion.Platform -ne 'Win32NT'
  # when clocks go back an hour in autumn, if they do here
  $back = $null; $u = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
  for ($h = 0; $h -lt 8760 -and -not $back; $h++) { if ([TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h + 1)) -lt [TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h))) { $back = $u.AddHours($h + 1) } }
}
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'Stop-RosterPoll' -Skip:$script:notWindows {
  BeforeAll {
    # a poll started the way Start-RosterPoll starts one, with any command line
    function Start-FakePoll([string]$cmdArgs) {
      $psi = [Diagnostics.ProcessStartInfo]::new('cmd.exe', $cmdArgs)
      $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
      $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
      $proc = [Diagnostics.Process]::Start($psi)
      @{ Proc = $proc; Out = $proc.StandardOutput.ReadToEndAsync(); Err = $proc.StandardError.ReadToEndAsync(); Started = [Diagnostics.Stopwatch]::StartNew() }
    }
    # the ping.exe processes started by $rootId: waits until there are $n of them (or 10 s)
    function Get-Kids([int]$rootId) { @(Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId = $rootId AND Name = 'PING.EXE'" | ForEach-Object { [int]$_.ProcessId }) }
    function Wait-Kids([int]$rootId, [int]$n) {
      $sw = [Diagnostics.Stopwatch]::StartNew()
      do { $k = Get-Kids $rootId; if ($k.Count -ge $n) { return $k }; Start-Sleep -Milliseconds 100 } while ($sw.Elapsed.TotalSeconds -lt 10)
      return $k
    }
    # whatever happened, leave nothing of this test running
    function Remove-Test([int]$rootId, [int[]]$kids) {
      @($rootId) + @($kids) + @(Get-Kids $rootId) | Select-Object -Unique | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue }
    }
    function Get-Alive([int[]]$ids) { @($ids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue }) }
  }

  It 'ends a child that still holds the output open after its parent exited (the poll never completes)' {
    $p = Start-FakePoll '/d /c start /b ping -n 60 127.0.0.1'     # cmd starts ping (sharing its stdout) and exits
    $root = $p.Proc.Id; $kids = @()
    try {
      $kids = Wait-Kids $root 1
      $kids.Count | Should -Be 1
      $p.Proc.WaitForExit(5000) | Should -BeTrue
      $p.Out.IsCompleted | Should -BeFalse -Because 'ping still holds the pipe: the poll hangs'
      Stop-RosterPoll $p
      Start-Sleep -Milliseconds 500
      Get-Alive $kids | Should -BeNullOrEmpty
    } finally { Remove-Test $root $kids }
  }
  It 'ends a hung parent and its child together' {
    $p = Start-FakePoll '/d /c "start /b ping -n 60 127.0.0.1 & ping -n 60 127.0.0.1 >nul"'   # cmd waits on the second
    $root = $p.Proc.Id; $kids = @()
    try {
      $kids = Wait-Kids $root 2
      $kids.Count | Should -Be 2 -Because 'both pings must be running before the stop, or a clean result proves less'
      Stop-RosterPoll $p                 # it disposes the Process object: ask by pid from here on
      Start-Sleep -Milliseconds 500
      Get-Alive @($root) | Should -BeNullOrEmpty
      Get-Alive $kids | Should -BeNullOrEmpty
    } finally { Remove-Test $root $kids }
  }
}

# Runs everywhere: Win32_Process is mocked, so this is the walk's logic only.
Describe 'Get-ProcessDescendants (which processes a stopped poll takes with it)' {
  BeforeAll {
    $t0 = [datetime]'2026-10-31T12:00:00'
    function Proc([int]$id, [int]$parent, [double]$sec) { [pscustomobject]@{ ProcessId = $id; ParentProcessId = $parent; CreationDate = $t0.AddSeconds($sec) } }
    # Pester mocks only commands that exist; off Windows there is no Get-CimInstance
    if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) { function Get-CimInstance { param($ClassName, $Property, $Filter) } }
    function Ids($found) { @($found | ForEach-Object { if ($_ -is [int]) { $_ } else { $_.Id } }) }
  }
  It 'follows children and grandchildren started by the poll' {
    Mock Get-CimInstance { @((Proc 100 1 0), (Proc 200 100 5), (Proc 201 100 6), (Proc 300 200 7), (Proc 999 1 1)) }
    $d = Ids (Get-ProcessDescendants 100 $t0)
    ($d | Sort-Object) -join ',' | Should -Be '200,201,300'
  }
  It 'does not follow a process whose parent id names a different, later process (a reused pid)' {
    # 300 was started at T+2 by an earlier process 200, which exited; the poll's own child got pid 200 at T+5.
    # 300 is older than the current 200, so 200 cannot be its parent.
    Mock Get-CimInstance { @((Proc 100 1 0), (Proc 200 100 5), (Proc 300 200 2)) }
    $d = Ids (Get-ProcessDescendants 100 $t0)
    $d -join ',' | Should -Be '200'
  }
  It 'ignores a process older than the poll even when its parent id matches' {
    Mock Get-CimInstance { @((Proc 100 1 0), (Proc 200 100 -10)) }
    @(Get-ProcessDescendants 100 $t0).Count | Should -Be 0
  }
}

# A job's CPU is what its processes used between two polls, each process known by its pid and when it was born.
# On Linux ps gives a start only in whole seconds before now, so it moved from poll to poll: the process then read
# as a new one, and all the CPU it had ever used went into one window (195% to 1883% for a one-core job, 6 of 54
# readings on Ubuntu 24.04), or its job as a new job, with no rate.
Describe 'Update-JobMap: a job''s CPU between two polls' {
  BeforeAll {
    # (the main script's own values, which Import-Ctop does not run)
    foreach ($a in $ctopAst.FindAll({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' }, $false)) {
      if ($a.Left.Extent.Text -in '$script:HelperRx', '$script:ShellRx', '$script:ProcScript') { . ([scriptblock]::Create($a.Extent.Text)) }
    }
    $t0 = [datetime]'2026-10-31T12:00:00'
    # $shift: seconds a start moved since the poll before; $born: what names the process
    function Poll($at, [double]$cpu, [double]$shift, [string]$born = '900', [string]$job = '800') {
      $script:ProcAt = if ($at -is [datetime]) { $at } else { $t0.AddSeconds($at) }
      $script:ProcTable = @(
        [pscustomobject]@{ Pid = 10; Ppid = 1; Name = 'claude'; Cmd = 'claude'; Start = $t0.AddHours(-1); Born = '100'; Cpu = 5.0 }
        [pscustomobject]@{ Pid = 20; Ppid = 10; Name = 'bash'; Cmd = "bash -c source /x/shell-snapshots/snapshot-bash-1.sh && eval './work'"; Start = $t0.AddSeconds($shift); Born = $job; Cpu = 0.0 }
        [pscustomobject]@{ Pid = 30; Ppid = 20; Name = 'work'; Cmd = './work'; Start = $t0.AddSeconds($shift); Born = $born; Cpu = $cpu }
      )
      Update-JobMap
      $script:JobMap[10].Jobs[0].Cpu
    }
  }
  BeforeEach { $script:Roster = @([pscustomobject]@{ pid = 10 }); $script:JobCpuPrev = @{}; $script:ProcCpuPrev = @{}; $script:JobMap = @{}; $script:Unsaved = @{}; $script:LaunchedBy = @{}; $script:ShellOwner = @{} }
  It 'reads the same rate when a start reads a second apart from poll to poll' {
    Poll 0 60 0 | Should -BeNullOrEmpty -Because 'one poll gives no rate'
    Poll 2 62 1 | Should -Be 100
    Poll 4 64 0 | Should -Be 100
  }
  It 'gives the rate as the clock is set back an hour in autumn' -Skip:(-not $back) -ForEach @(@{ Back = $back }) {
    $null = Poll $Back.AddSeconds(-1).ToLocalTime() 60 0
    Poll $Back.AddSeconds(1).ToLocalTime() 62 0 | Should -Be 100
  }
  It 'counts all the CPU of a process born since the last poll, though it took the pid of another' {
    $null = Poll 0 60 0
    Poll 2 1 0 '950' | Should -Be 50
  }
  # /proc/<pid>/stat could not be read for one poll: the process read as a new one, then again as it came back
  It 'gives no rate, not a wrong one, while a start tick is missing or just back (<Case>)' -ForEach @(
    @{ Case = 'the work''s'; Born = ''; Job = '800' }, @{ Case = 'the job''s own'; Born = '900'; Job = '' }, @{ Case = 'both'; Born = ''; Job = '' }
  ) {
    $null = Poll 0 60 0; Poll 2 62 0 | Should -Be 100
    Poll 4 64 0 $Born $Job | Should -BeNullOrEmpty
    Poll 6 66 0 | Should -BeNullOrEmpty
    Poll 8 68 0 | Should -Be 100
  }
  It 'keeps the call a job was found to be of, from poll to poll and through one that fails, till the process ends' {
    $null = Poll 0 60 0; $script:JobMap[10].Jobs[0].Call = @{ Row = 'sub:x'; Id = 't1' }
    $null = Poll 2 62 1; $script:JobMap[10].Jobs[0].Call.Id | Should -Be 't1'
    Set-ProcTable @(); $script:JobMap[10].Jobs[0].Call.Id | Should -Be 't1' -Because 'no process at all is no answer'
    $null = Poll 4 1 0 '950' '940'; $script:JobMap[10].Jobs[0].Call | Should -BeNullOrEmpty -Because 'another process has that pid'
  }
  It 'gives a rate where no process has a start tick (macOS)' {
    $null = Poll 0 60 0 '' ''; Poll 2 62 1 '' '' | Should -Be 100
  }
  # ps gave 4123168608 for one that had just started (debian:12, 22 Dec 2026): more than an Int32 holds
  It 'lists a process whose age ps gives as an impossible number, as one that just started' {
    # the script's own text, with ps's words in the test's hands; no process can have these PIDs
    $text = $script:ProcScript.ToString() -replace '\$IsWindows -or \$env:OS -eq ''Windows_NT''', '$false' -replace '\(& \$ps ''ps'' ''[^'']+''\)', '$script:PsSays'
    $script:PsSays = " 99999001       1         60 S           3 bash     bash -c one`n 99999002 99999001 4123168608 R           0 work     ./work`n 99999003 99999001          5 S           1 last     ./last`n"
    $t = @(& ([scriptblock]::Create($text)) $null)
    @($t | ForEach-Object { "$($_.Pid) $($_.Name)" }) | Should -Be @('99999001 bash', '99999002 work', '99999003 last')
    ((Get-Date) - $t[1].Start).TotalSeconds | Should -BeLessThan 5
    [math]::Round(($t[1].Start - $t[0].Start).TotalSeconds) | Should -Be 60
  }
  # Windows PowerShell 5.1 has no Start-ThreadJob: the process table is read inside Read-Roster
  It 'finds the jobs of a session its first poll lists, where the process table is read at once' {
    Mock Get-Command { } -ParameterFilter { $Name -eq 'Start-ThreadJob' }
    Mock Update-TranscriptIndex { }; Mock Write-ClosedLog { }
    $keep = $script:ProcScript
    try {
      $script:ProcScript = { $script:ProcTable }
      $null = Poll 0 60 0
      $script:Roster = @(); $script:JobMap = @{}; $script:ProcJob = $null; $script:Departed = @{}; $script:TranscriptIndex = @{}; $All = $false
      $script:Poll = @{ Started = [Diagnostics.Stopwatch]::StartNew(); Registry = @([pscustomobject]@{ sessionId = 's1'; pid = 10; kind = 'interactive' }) }
      Read-Roster | Should -BeTrue
      @($script:JobMap[10].Jobs | ForEach-Object { $_.Pid }) | Should -Be @(20)
    } finally { $script:ProcScript = $keep; $script:ProcTable = @() }
  }
  # claude -p with --no-session-persistence writes no transcript: its command line is all that names its model
  It 'takes the model of a run that saves no transcript from its command line (<Cmd>)' -ForEach @(
    @{ Cmd = 'claude.exe -p --model claude-opus-5-6 --no-session-persistence --tools Read'; Model = 'opus-5-6' }
    @{ Cmd = '"C:\x y\claude.exe" --no-session-persistence --model=opus -p "use --model haiku"'; Model = 'opus' }
    @{ Cmd = 'node /x/cli.js -p --model "claude-haiku-5-5" --no-session-persistence'; Model = 'haiku-5-5' }
    @{ Cmd = 'claude -p --no-session-persistence'; Model = '-' }
    @{ Cmd = 'claude -p --model claude-opus-5-6'; Model = $null }
    @{ Cmd = 'claude.exe -p "compare --model haiku options" --model opus --no-session-persistence'; Model = 'opus' }
    @{ Cmd = 'claude.exe -p "say \"hi\" --model haiku" --no-session-persistence'; Model = '-' }
    # the rest: which model Claude Code 2.1.329 then asks for
    @{ Cmd = 'claude -p --no-session-persistence --model opus -- --model=haiku'; Model = 'opus' }
    @{ Cmd = 'claude -p --no-session-persistence -- --model=haiku'; Model = '-' }
    @{ Cmd = 'claude -p --no-session-persistence --system-prompt --model=haiku --model opus'; Model = 'opus' }
    @{ Cmd = 'claude -p --no-session-persistence --append-system-prompt --model=haiku'; Model = '-' }
    @{ Cmd = 'claude -p --no-session-persistence --model opus --append-subagent-system-prompt --model=haiku'; Model = 'opus' }
    @{ Cmd = 'claude -p --no-session-persistence --model opus --system-prompt-file --model=haiku'; Model = 'opus' }
    @{ Cmd = 'claude -p --model opus --append-subagent-system-prompt --no-session-persistence'; Model = $null }
    @{ Cmd = 'claude -p --no-session-persistence --model opus --add-dir --model=haiku'; Model = 'opus' }
    @{ Cmd = 'claude -p --no-session-persistence --model opus --add-dir ./x --model=haiku'; Model = 'haiku' }
    @{ Cmd = 'claude -p --model opus --allowedTools --no-session-persistence'; Model = $null }
    @{ Cmd = 'claude -p --no-session-persistence --model sonnet --model opus'; Model = 'opus' }
    @{ Cmd = 'claude -p --no-session-persistence --model opus --name --model=haiku'; Model = 'opus' }
    @{ Cmd = 'claude.exe -p "what does --no-session-persistence do"'; Model = $null }
  ) {
    if (-not ($IsWindows -or $env:OS -eq 'Windows_NT') -and $Cmd -match '"') { Set-ItResult -Skipped -Because 'only a Windows command line keeps its quotes'; return }
    $script:ProcTable = @([pscustomobject]@{ Pid = 10; Ppid = 1; Name = 'claude'; Cmd = $Cmd; Start = $t0; Born = '100'; Cpu = 5.0 })
    Update-JobMap
    $script:Unsaved[10].Model | Should -Be $Model
  }
  # a command line as Windows keeps it, by Windows' argument rules
  It 'splits a Windows command line into its arguments (<Cmd>)' -ForEach @(
    @{ Cmd = '"C:\x y\claude.exe"  -p "a b"'; Want = @('C:\x y\claude.exe', '-p', 'a b') }
    @{ Cmd = 'c -p "say \"hi\" --model x" --n="q r"'; Want = @('c', '-p', 'say "hi" --model x', '--n=q r') }
    @{ Cmd = 'c C:\dir\ "D:\my dir\\" "" z'; Want = @('c', 'C:\dir\', 'D:\my dir\', '', 'z') }
    @{ Cmd = "c -p `"line one`nline two`""; Want = @('c', '-p', "line one`nline two") }
    @{ Cmd = "c -p one`n--model=x`t--y \`n z"; Want = @('c', '-p', "one`n--model=x", '--y', "\`n", 'z') }   # only spaces and tabs divide them
  ) {
    $got = @(Get-RunArgs ([pscustomobject]@{ Cmd = $Cmd }) $true)
    ($got -join '|') | Should -BeExactly ($Want -join '|')
  }
  # ps gives the words alone: what was quoted is not known, so a line with any free text says nothing of its options
  It 'takes a ps line only where no word of it can be the prompt''s (<Cmd>)' -ForEach @(
    @{ Cmd = 'claude -p --model opus --output-format json --no-session-persistence'; Want = 7 }
    @{ Cmd = 'node /x/cli.js --print --model=opus --no-session-persistence'; Want = 5 }
    @{ Cmd = 'claude -p compare --model haiku --no-session-persistence'; Want = 0 }
    @{ Cmd = 'claude --no-session-persistence --model opus -p compare --model haiku options'; Want = 0 }
  ) {
    @(Get-RunArgs ([pscustomobject]@{ Cmd = $Cmd }) $false).Count | Should -Be $Want
    @(Get-RunArgs ([pscustomobject]@{ Cmd = $Cmd; Args = @('claude', '-p', 'a b') }) $false) | Should -Be @('claude', '-p', 'a b') -Because 'Linux keeps the arguments apart, in /proc'
  }
  It 'takes a run''s title from its --name, or from the first line of a prompt on its command line' -ForEach @(
    @{ Argv = @('claude', '-p', "Read the  three files.`nThen say which."); Want = 'Read the three files.' }
    @{ Argv = @('claude', 'Say hi', '-p', '--model', 'opus'); Want = 'Say hi' }
    @{ Argv = @('node.exe', 'C:\x\cli.js', '-p', '--no-session-persistence', "`n  Say hi`nnow"); Want = 'Say hi' }
    @{ Argv = @('claude', '-p', '--output-format', 'json', 'Say hi'); Want = 'Say hi' }
    @{ Argv = @('claude', '-p', '--init', 'Say hi'); Want = 'Say hi' }
    @{ Argv = @('claude', '-p', 'Say hi', '--name', 'round one'); Want = 'round one' }
    @{ Argv = @('claude', '-p', '-n', 'two', '--model=opus', 'Say hi'); Want = 'two' }
    @{ Argv = @('claude', '-p', '--name', 'one', '-n', 'two'); Want = 'two' }
    @{ Argv = @('claude', '-p', '--name', '--effort=high', 'Say hi'); Want = '--effort=high' }
    @{ Argv = @('claude', '-p', '--', '--bold or not?', 'more'); Want = '--bold or not?' }
    @{ Argv = @('claude', '-p', '--model', 'opus', '--allowedTools', 'Bash(git *)', 'Read'); Want = '' }
    @{ Argv = @('claude', '-p', '--append-system-prompt', 'Be brief', '--tools', 'Read'); Want = '' }
    @{ Argv = @('claude', '-p', '--an-option-of-later', 'its value'); Want = '' }
    @{ Argv = @(); Want = '' }
  ) { "$((Read-RunArgs $Argv).Title)" | Should -BeExactly $Want }
  It 'finds the file a stream-json run writes, while it grows, and no other (<Case>)' -ForEach @(
    @{ Case = 'in its folder'; Where = 'run/out.jsonl'; Text = '{"type":"system","subtype":"init","cwd":"/w","session_id":"ID","tools":[]}'; Found = $true }
    @{ Case = 'in the one above, after a hook''s record'; Where = 'out'; Text = '{"type":"system","subtype":"hook_started","session_id":"ID"}' + "`n" + '{"type":"system"}'; Found = $true }
    @{ Case = 'another run''s'; Where = 'run/out.jsonl'; Text = '{"type":"system","subtype":"init","session_id":"other"}' + "`n" + '{"session_id":"ID"}'; Found = $false }
    @{ Case = 'a json result'; Where = 'run/out.json'; Text = '{"duration_ms":1,"session_id":"ID","total_cost_usd":1}'; Found = $false }
    @{ Case = 'one last written before the run began'; Where = 'run/old.jsonl'; Text = '{"type":"system","session_id":"ID"}'; Found = $false }
  ) {
    $top = Join-Path $TestDrive ([guid]::NewGuid()); $cwd = Join-Path $top 'run'; New-Item -ItemType Directory -Force -Path $cwd | Out-Null
    $f = Join-Path $top $Where; [IO.File]::WriteAllText($f, $Text.Replace('ID', 's-1')); if ($Where -like '*old*') { [IO.File]::SetLastWriteTimeUtc($f, [datetime]::UtcNow.AddMinutes(-9)) }
    $got = Find-OutputStream 's-1' $cwd (Get-Date).AddMinutes(-2)
    $(if ($got) { $got.FullName }) | Should -Be $(if ($Found) { (Get-Item -LiteralPath $f).FullName })
  }
  It 'finds one after a record that names no session, or another, whose own is as long as real ones are' {
    $cwd = Join-Path $TestDrive ([guid]::NewGuid()); New-Item -ItemType Directory -Force -Path $cwd | Out-Null
    [IO.File]::WriteAllText("$cwd/out", '{"type":"system","subtype":"x"}' + "`n" + '{"type":"system","subtype":"init","session_id":"s-0","tools":["' + ('x' * 5900) + '"]}' + "`n" + '{"type":"system","subtype":"init","session_id":"s-1"}')
    (Find-OutputStream 's-1' $cwd (Get-Date).AddMinutes(-2)).Name | Should -Be 'out'
  }
  It 'finds one in the launcher''s tasks folder, after a line of errors' {
    $top = Join-Path $TestDrive ([guid]::NewGuid()); $tasks = Join-Path $top 'tasks'; New-Item -ItemType Directory -Force -Path $tasks | Out-Null
    [IO.File]::WriteAllText("$tasks/b1.output", "[a warning]`n" + '{"type":"system","subtype":"init","session_id":"s-1"}'); Mock Get-TaskDirs { if ($launcher -eq 'l-1') { $tasks } }
    (Find-OutputStream 's-1' '/no/such' (Get-Date).AddMinutes(-2) 'l-1').Name | Should -Be 'b1.output'
    Find-OutputStream 's-1' '/no/such' (Get-Date).AddMinutes(-2) '' | Should -BeNullOrEmpty
  }
  It 'looks for a stream only of a run that has one, once' {
    $cmd = 'claude -p "Say hi" --effort high --no-session-persistence --verbose --output-format '
    if (-not ($IsWindows -or $env:OS -eq 'Windows_NT')) { $argv = @('claude', '-p', 'Say hi', '--effort', 'high', '--no-session-persistence') }
    Mock Find-OutputStream { [IO.FileInfo]::new((Join-Path $TestDrive 'found')) }
    $script:Unsaved = @{}; $script:Roster = @([pscustomobject]@{ pid = 10; sessionId = 's-1'; cwd = '/w' })
    foreach ($form in 'json', 'stream-json', 'stream-json') {
      $script:ProcTable = @([pscustomobject]@{ Pid = 10; Ppid = 1; Name = 'claude'; Cmd = $cmd + $form; Args = $argv; Start = $t0; Born = '100'; Cpu = 5.0 })
      Update-JobMap
    }
    Should -Invoke Find-OutputStream -Times 1 -Exactly
    "$($script:Unsaved[10].Title) $($script:Unsaved[10].Effort) $($script:Unsaved[10].Stream.Name)" | Should -Be 'Say hi high found'
    $script:Roster[0].sessionId = 's-2'; Update-JobMap   # another session on the same process
    Should -Invoke Find-OutputStream -Times 2 -Exactly
  }
  It 'keeps what it knows of such a run while the roster still lists it after its end' {
    $script:Unsaved = @{ 10 = @{ Id = 's-1'; Title = 'Say hi' }; 11 = @{ Id = 's-0'; Title = 'Old' } }; $script:LaunchedBy = @{ 10 = @{ SessPid = 5; JobPid = 6; Label = 'x' } }
    $script:ProcTable = @([pscustomobject]@{ Pid = 5; Ppid = 1; Name = 'claude'; Cmd = 'claude'; Start = $t0; Born = '100'; Cpu = 5.0 })
    $script:Roster = @([pscustomobject]@{ pid = 10; sessionId = 's-1'; cwd = '/w' }, [pscustomobject]@{ pid = 11; sessionId = 's-2'; cwd = '/w' })
    Update-JobMap
    "$($script:Unsaved[10].Title) $($script:LaunchedBy[10].SessPid) $($script:Unsaved.Count)" | Should -Be 'Say hi 5 1'
  }
  # two changes that met here gave two things one name: ctop stopped at its first look at such a run (a live snapshot, 23 Dec 2026)
  It 'keeps it too when a session listed before the run has a job' {
    $script:Unsaved = @{ 10 = @{ Id = 's-1'; Title = 'Say hi' } }; $script:LaunchedBy = @{}
    $script:ProcTable = @(
      [pscustomobject]@{ Pid = 5; Ppid = 1; Name = 'claude'; Cmd = 'claude'; Start = $t0; Born = '100'; Cpu = 5.0 }
      [pscustomobject]@{ Pid = 6; Ppid = 5; Name = 'bash'; Cmd = "bash -c source /x/shell-snapshots/snapshot-bash-1.sh && eval './work'"; Start = $t0; Born = '101'; Cpu = 1.0 })
    $script:Roster = @([pscustomobject]@{ pid = 5; sessionId = 's-5'; cwd = '/w' }, [pscustomobject]@{ pid = 10; sessionId = 's-1'; cwd = '/w' })
    { Update-JobMap } | Should -Not -Throw
    "$(@($script:JobMap[5].Jobs).Count) $($script:Unsaved[10].Title)" | Should -Be '1 Say hi'
  }
  It 'gives a run to the nearest listed session whose job started it, in any order of the list (<Order>)' -ForEach @(
    @{ Order = @(10, 30, 50) }, @{ Order = @(50, 30, 10) }, @{ Order = @(30, 10, 50) }
  ) {
    $sh = "bash -c source /x/shell-snapshots/snapshot-bash-1.sh && eval './batch'"
    $script:Unsaved = @{}; $script:LaunchedBy = @{}
    $script:ProcTable = @(foreach ($p in @(10, 1, 'claude', 'claude'), @(20, 10, 'bash', $sh), @(30, 20, 'claude', 'claude -p one'), @(40, 30, 'bash', $sh), @(50, 40, 'claude', 'claude -p two')) {
      [pscustomobject]@{ Pid = $p[0]; Ppid = $p[1]; Name = $p[2]; Cmd = $p[3]; Start = $t0; Born = "$($p[0])"; Cpu = 1.0 } })
    $script:Roster = @(foreach ($n in $Order) { [pscustomobject]@{ pid = $n; sessionId = "s-$n"; cwd = '/w' } })
    Update-JobMap
    @(foreach ($n in 30, 50) { "$($script:LaunchedBy[$n].SessPid)/$($script:LaunchedBy[$n].JobPid)" }) | Should -Be @('10/20', '30/40')
  }
  Context 'a run whose starting shell has ended (... &)' {
    BeforeAll {
      # each process: pid, parent, name, command, and what names it (its pid, if not given)
      function Look([object[]]$procs, [int[]]$sessions = @(10, 11)) {
        $script:ProcTable = @(foreach ($p in $procs) { [pscustomobject]@{ Pid = $p[0]; Ppid = $p[1]; Name = $p[2]; Cmd = $p[3]; Start = $t0; Born = $(if ($p.Count -gt 4) { $p[4] } else { "$($p[0])" }); Cpu = 1.0 } })
        $script:Roster = @(foreach ($n in $sessions) { [pscustomobject]@{ pid = $n; sessionId = "s-$n"; cwd = '/w' } }); $script:ProcAt = $t0; Update-JobMap
      }
      function By([int]$id) { $x = $script:LaunchedBy[$id]; if ($x) { "$($x.SessPid)/$($x.JobPid) $($x.Label)" } }
      # as Windows gives it (Claude Code 2.1.358)
      function Shell([string]$file, [string]$cmd) { "`"C:\Program Files\Git\bin\bash.exe`" -c `"source /c/u/.claude/shell-snapshots/snapshot-bash-$file.sh 2>/dev/null || true && { eval '$cmd' < /dev/null; } && pwd -P >| /tmp/cwd`"" }
      $one = @(10, 1, 'claude', 'claude'); $two = @(11, 1, 'claude', 'claude')
    }
    It 'keeps the launcher it had, as does what it starts after that' {
      Look @($one, $two, @(20, 10, 'bash', (Shell 'a' './batch')), @(30, 20, 'python', 'python batch.py'), @(40, 30, 'claude', 'claude -p one'))
      By 40 | Should -Be '10/20 batch'
      foreach ($n in 1, 2) {
        Look @($one, $two, @(30, 20, 'python', 'python batch.py'), @(40, 30, 'claude', 'claude -p one'), @(50, 30, 'claude', 'claude -p two'))
        By 40 | Should -Be '10/20 batch'; By 50 | Should -Be '10/20 batch' -Because "look $n"
      }
      $script:JobMap[10].Jobs | Should -BeNullOrEmpty -Because 'the session does not wait for it'
    }
    It 'is known by the file that the shells of one session begin with, though never seen under it' {
      Look @($one, $two, @(20, 10, 'bash', (Shell 'a' 'ls')), @(21, 11, 'bash', (Shell 'b' 'ls')))
      Look @($one, $two, @(22, 99, 'bash', (Shell 'b' './batch')), @(30, 22, 'python', 'python batch.py'), @(40, 30, 'claude', 'claude -p one'), @(23, 98, 'bash', (Shell 'c' './batch')), @(41, 23, 'claude', 'claude -p two'),
             @(24, 97, 'grep', 'grep x /x/shell-snapshots/snapshot-bash-b.sh'))
      By 40 | Should -Be '11/22 batch'; By 41 | Should -BeNullOrEmpty -Because 'no session is known by that file'; By 24 | Should -BeNullOrEmpty -Because 'it is no shell'
      foreach ($n in 1, 2) { Look @($one, $two, @(40, 30, 'claude', 'claude -p one')); By 40 | Should -Be '11/22 batch' -Because "look $n without its shell" }
    }
    It 'has none where <Case>' -ForEach @(
      @{ Case = 'its pid is another process''s now'; Procs = @(@(10, 1, 'claude', 'claude'), @(40, 30, 'claude', 'claude -p new', 'later')) }
      @{ Case = 'the launcher has ended'; Procs = @(, @(40, 30, 'claude', 'claude -p one')) }
      @{ Case = 'the launcher''s pid is another session''s now'; Procs = @(@(10, 1, 'claude', 'claude', 'later'), @(40, 30, 'claude', 'claude -p one'), @(22, 99, 'bash', "bash -c source /x/shell-snapshots/snapshot-bash-a.sh && eval 'x'")) }
    ) {
      Look @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(40, 20, 'claude', 'claude -p one')); By 40 | Should -Be '10/20 batch'
      Look $Procs; By 40 | Should -BeNullOrEmpty; By 22 | Should -BeNullOrEmpty
    }
    It 'goes to the session whose shell started it, though what holds that shell was another''s' {
      Look @($one, $two, @(20, 10, 'bash', (Shell 'a' './serve')), @(30, 20, 'node', 'node serve.js'), @(21, 11, 'bash', (Shell 'b' 'ls')))
      Look @($one, $two, @(30, 20, 'node', 'node serve.js'), @(22, 30, 'bash', (Shell 'b' './batch')), @(40, 22, 'claude', 'claude -p one'))
      By 30 | Should -Be '10/20 serve'; By 40 | Should -Be '11/22 batch'
    }
    It 'counts a shell of Claude Code''s Bash tool as a job, whatever way it reads its file' {
      Look @($one, @(20, 10, 'bash', 'bash -c ". /x/shell-snapshots/snapshot-bash-a.sh; ./batch"')); @($script:JobMap[10].Jobs).Count | Should -Be 1
    }
    It 'has none that it had before where no start tells whether it is the same process (macOS)' {
      Look @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(40, 20, 'claude', 'claude -p one', '')); By 40 | Should -Be '10/20 batch'
      Look @($one, @(40, 30, 'claude', 'claude -p one', '')); By 40 | Should -BeNullOrEmpty
    }
    It 'goes to the nearest session, also to one that is listed later than the run' {
      $procs = @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(11, 20, 'claude', 'claude -p one'), @(21, 11, 'bash', (Shell 'b' './more')), @(40, 21, 'claude', 'claude -p two'))
      Look $procs @(10); By 40 | Should -Be '10/20 batch'
      Look $procs; By 40 | Should -Be '11/21 more'
      Look @($procs | Where-Object { $_[0] -ne 20 }); By 11 | Should -Be '10/20 batch'; By 40 | Should -Be '11/21 more'
    }
    It 'goes to the nearest session: one that a session launched has shells of its own' {
      Look @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(11, 20, 'claude', 'claude -p one'), @(21, 11, 'bash', (Shell 'b' './more')), @(40, 21, 'claude', 'claude -p two'))
      Look @($one, @(11, 20, 'claude', 'claude -p one'), @(40, 21, 'claude', 'claude -p two'), @(22, 97, 'bash', (Shell 'b' './last')), @(41, 22, 'claude', 'claude -p three'))
      By 11 | Should -Be '10/20 batch'; By 40 | Should -Be '11/21 more'; By 41 | Should -Be '11/22 last'
    }
    It 'knows the file that a shell of a session begins with (<Case>)' -ForEach @(
      @{ Case = 'Windows'; Cmd = 'bash.exe -c "source /c/u/.claude/shell-snapshots/snapshot-bash-1a-2.sh 2>/dev/null || true && { eval ''./x'' < /dev/null; }"' }
      @{ Case = 'an option set first'; Cmd = 'bash.exe -c "shopt -u extglob 2>/dev/null || true && source /c/u/.claude/shell-snapshots/snapshot-bash-1a-2.sh && eval ''./x''"' }
      @{ Case = 'a folder with a blank'; Cmd = 'bash.exe -c "source ''/c/Users/Ada Lovelace/.claude/shell-snapshots/snapshot-bash-1a-2.sh'' && eval ''./x''"' }
      @{ Case = 'a ps line'; Cmd = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1a-2.sh && eval ''./x''' }
      @{ Case = 'its command begins another'; Cmd = 'bash -c source /home/u/.claude/shell-snapshots/snapshot-bash-1a-2.sh && eval ''bash -c "source /x/shell-snapshots/snapshot-bash-9.sh; ./x"''' }
      @{ Case = 'only its command names one'; Cmd = 'bash -c "shopt -s extglob && eval ''source /x/shell-snapshots/snapshot-bash-9.sh''"'; Want = '' }
      @{ Case = 'none'; Cmd = 'bash -c ./x'; Want = '' }
    ) { Get-ShellFile $Cmd | Should -BeExactly $(if ($null -ne $Want) { $Want } else { 'snapshot-bash-1a-2.sh' }) }
    # the cases of the audit of PR #33
    It 'goes by the file a shell begins with, not by one that its command names (<Case>)' -ForEach @(
      @{ Case = 'a shell of no session'; Procs = { , @(22, 99, 'bash', "bash -c 'grep x /x/shell-snapshots/snapshot-bash-a.sh; ./batch'") } }
      @{ Case = 'a shell of another session'; Procs = { @(21, 11, 'bash', (Shell 'b' 'ls')), @(22, 99, 'bash', (Shell 'b' 'cat /x/shell-snapshots/snapshot-bash-a.sh; ./batch')) }; Want = '11/22 *' }
      @{ Case = 'a search by another session'; Procs = { @(25, 11, 'rg', 'rg x /x/shell-snapshots/snapshot-bash-a.sh'), @(22, 99, 'bash', (Shell 'a' './batch')) }; Want = '10/22 batch' }
    ) {
      Look @($one, $two, @(20, 10, 'bash', (Shell 'a' 'ls'))); Look (@($one, $two) + @(& $Procs) + , @(40, 22, 'claude', 'claude -p one'))
      if ($Want) { By 40 | Should -BeLike $Want } else { By 40 | Should -BeNullOrEmpty }
    }
    It 'is no launch by the session above, where a launched session''s hook or server started it (its shell <Shell>)' -ForEach @(@{ Shell = 'runs' }, @{ Shell = 'has ended' }) {
      $all = @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(11, 20, 'claude', 'claude -p one'), @(25, 11, 'node', 'node mcp-server.js'), @(40, 25, 'claude', 'claude -p two'))
      Look $all; if ($Shell -eq 'has ended') { Look @($all | Where-Object { $_[0] -ne 20 }) }
      By 11 | Should -Be '10/20 batch'; By 40 | Should -BeNullOrEmpty
    }
    # the audit of PR #35: such a server runs before Claude Code lists its session, and was the outer session's for good
    It 'is no launch by the session above either where ctop saw the server before the launched session was listed (its shell <Shell>)' -ForEach @(@{ Shell = 'runs' }, @{ Shell = 'has ended' }) {
      $all = @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(11, 20, 'claude', 'claude -p one'), @(25, 11, 'node', 'node mcp-server.js'))
      Look $all @(10); By 25 | Should -Be '10/20 batch'
      if ($Shell -eq 'has ended') { $all = @($all | Where-Object { $_[0] -ne 20 }) }
      Look $all; Look ($all + , @(40, 25, 'claude', 'claude -p two'))
      By 11 | Should -Be '10/20 batch'; By 25 | Should -BeNullOrEmpty; By 40 | Should -BeNullOrEmpty
    }
    It 'goes to the session whose shell started it, once that is listed, though the shell was the outer session''s till then' {
      $all = @($one, @(20, 10, 'bash', (Shell 'a' './batch')), @(11, 20, 'claude', 'claude -p one'), @(21, 11, 'bash', (Shell 'b' './more')), @(40, 21, 'claude', 'claude -p two'))
      Look $all @(10); By 40 | Should -Be '10/20 batch'
      Look (@($one, @(11, 20, 'claude', 'claude -p one'), @(26, 11, 'bash', (Shell 'b' 'ls')), @(21, 99, 'bash', (Shell 'b' './more')), @(40, 21, 'claude', 'claude -p two')))
      By 40 | Should -Be '11/21 more'
    }
    It 'has none where no start tells a session from the next one with its pid (macOS)' {
      Look @(@(10, 1, 'claude', 'claude', ''), @(20, 10, 'bash', (Shell 'a' './batch')), @(40, 20, 'claude', 'claude -p one')); By 40 | Should -Be '10/20 batch'
      Look @(@(10, 1, 'claude', 'claude', ''), @(22, 99, 'bash', (Shell 'a' './batch')), @(40, 20, 'claude', 'claude -p one'), @(41, 22, 'claude', 'claude -p two')); By 40 | Should -BeNullOrEmpty; By 41 | Should -BeNullOrEmpty
    }
    # an editor or a terminal that a command of a session opened: what you start there later is yours
    It 'is a run: a session that you talk to is under another only while its shell goes on' {
      $all = @($one, @(20, 10, 'bash', (Shell 'a' 'code .')), @(30, 20, 'Code', 'Code .'), @(40, 30, 'claude', 'claude -p one'), @(50, 30, 'claude', 'claude'))
      Look $all; foreach ($run in $true, $false) { (Get-Launch 50 $run).SessPid | Should -Be 10 }
      Look @($all | Where-Object { $_[0] -ne 20 }); (Get-Launch 40 $true).SessPid | Should -Be 10; Get-Launch 50 $false | Should -BeNullOrEmpty; Get-Launch $null $true | Should -BeNullOrEmpty
    }
  }
  It 'reads the arguments of such a run whole on Linux' -Skip:(-not $IsLinux) {
    $p = Start-Process -FilePath 'sleep' -ArgumentList '31' -PassThru
    $q = Start-Process -FilePath 'bash' -ArgumentList '-c', '"sleep 31; true"', '--no-session-persistence', '"a b"' -PassThru
    try {
      Start-Sleep -Milliseconds 300; $t = @(& $script:ProcScript $null)
      (($t | Where-Object { $_.Pid -eq $q.Id }).Args | Select-Object -Skip 1) | Should -Be @('-c', 'sleep 31; true', '--no-session-persistence', 'a b')
      ($t | Where-Object { $_.Pid -eq $p.Id }).Args | Should -BeNullOrEmpty
    } finally { $p, $q | ForEach-Object { try { $_.Kill($true) } catch {} } }
  }
  It 'names a process the same way in two polls (this one, by the real poll)' -Skip:([bool]$IsMacOS) {   # macOS: no start tick, the pid alone
    $a = @(& $script:ProcScript $null) | Where-Object { $_.Pid -eq $PID }
    Start-Sleep -Milliseconds 700
    $b = @(& $script:ProcScript $null) | Where-Object { $_.Pid -eq $PID }
    $a.Born | Should -Not -BeNullOrEmpty
    $b.Born | Should -Be $a.Born
  }
}

# On Windows, a program that one Git Bash program starts from another has a parent id that names no process, so a
# claude -p run started by a script (bash run.sh) hung from nothing. Git's own ps knows the parent.
Describe 'the process table finds the parent of what a Git Bash script starts' -Skip:$script:notWindows {
  BeforeAll {
    function Find-GitBash {
      $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; $at = if ($git) { $git.Source }
      while ($at) { $at = Split-Path $at; if ($at -and (Test-Path -LiteralPath "$at\usr\bin\bash.exe")) { return "$at\usr\bin\bash.exe" } }
    }
  }
  It 'leads from a program two scripts deep to the shell that started them (<Case>)' -ForEach @(
    @{ Case = 'started by a script'; Via = '' }
    @{ Case = 'started through env, which itself hangs from nothing'; Via = '/usr/bin/env X=1 ' }
  ) {
    $bash = Find-GitBash
    if (-not $bash) { Set-ItResult -Skipped -Because 'Git Bash is not installed'; return }
    foreach ($a in $ctopAst.FindAll({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' }, $false)) { if ($a.Left.Extent.Text -eq '$script:ProcScript') { . ([scriptblock]::Create($a.Extent.Text)) } }
    $psi = [Diagnostics.ProcessStartInfo]::new($bash, ('-c "/usr/bin/bash -c ''' + $Via + '/c/Windows/System32/PING.EXE -n 41 -w ' + $PID + ' 127.0.0.1 >/dev/null; true''; true"'))   # -w: this run's, where another one runs beside it
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $root = [Diagnostics.Process]::Start($psi); $ping = $null
    try {
      $sw = [Diagnostics.Stopwatch]::StartNew()
      do {
        Start-Sleep -Milliseconds 300
        $table = @(& $script:ProcScript $null)
        $ping = $table | Where-Object { $_.Name -eq 'PING.EXE' -and $_.Cmd -match "-n 41 -w $PID " } | Select-Object -First 1
      } while (-not $ping -and $sw.Elapsed.TotalSeconds -lt 15)
      $ping | Should -Not -BeNullOrEmpty
      $by = @{}; foreach ($p in $table) { $by[$p.Pid] = $p }
      $up = @(); $p = $ping; while ($p -and $up.Count -lt 10) { $up += $p.Pid; $p = $by[$p.Ppid] }
      $up | Should -Contain $root.Id
    } finally { foreach ($id in @($ping.Pid) + @($root.Id)) { if ($id) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue } } }
  }
  Context 'where that ps misleads' {
    BeforeAll {
      foreach ($a in $ctopAst.FindAll({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' }, $false)) { if ($a.Left.Extent.Text -eq '$script:ProcScript') { . ([scriptblock]::Create($a.Extent.Text)) } }
      $ps = $script:ProcScript.Ast.Find({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' -and $n.Left.Extent.Text -eq '$ps' }, $true)
      $run = [scriptblock]::Create("param(`$box, `$exe, `$argv, `$ms)`n$($ps.Extent.Text)`n& `$ps `$exe `$argv `$ms")
    }
    It 'keeps the parent Windows gives, unless ps names one that Windows lists too' {
      $bin = Join-Path $TestDrive 'usr\bin'; New-Item -ItemType Directory -Force -Path $bin | Out-Null; [IO.File]::WriteAllText("$bin\ps.exe", '')
      Mock Get-CimInstance { foreach ($p in @(10, 1), @(20, 10), @(30, 20), @(40, 999)) { [pscustomobject]@{ ProcessId = $p[0]; ParentProcessId = $p[1]; Name = 'bash.exe'; ExecutablePath = "$bin\bash.exe" } } }
      $text = $script:ProcScript.ToString() -replace '\(& \$ps \$gitPs ''-e''[^)]*\)', '$script:PsSays'; $text | Should -Match 'PsSays'
      # its ids are its own (1xx); 300's parent, 77, has ended; 400's is one Windows lists
      $script:PsSays = "      PID    PPID    PGID     WINPID   TTY`n      200     100     100         20  ?`n      300     177     100         30  ?`n      177       1     177         77  ?`n      400     200     100         40  ?`n      100       1     100         10  ?`n"
      $by = @{}; foreach ($p in @(& ([scriptblock]::Create($text)) $null)) { $by[$p.Pid] = $p.Ppid }
      "$($by[20]) $($by[30]) $($by[40])" | Should -Be '10 20 20'
    }
    It 'takes no process for the parent of an older one: it has the PID of a parent that ended' {
      $at = [datetime]'2026-12-25T10:00:00'
      Mock Get-CimInstance { foreach ($p in @(10, 1, 0), @(20, 10, 5), @(30, 20, 2), @(40, 30, 3), @(50, 20, $null), @(60, 50, 9)) { [pscustomobject]@{ ProcessId = $p[0]; ParentProcessId = $p[1]; Name = 'x.exe'; CreationDate = $(if ($null -ne $p[2]) { $at.AddSeconds($p[2]) }) } } }
      $by = @{}; foreach ($p in @(& $script:ProcScript $null)) { $by[$p.Pid] = $p.Ppid }
      "$($by[20]) $($by[30]) $($by[40]) $($by[50]) $($by[60])" | Should -Be '10 0 30 20 50' -Because '30 began before 20 did; the start of 50 cannot be read'
    }
    It 'keeps the parent of one that began in the second of the two hours that clocks repeat in autumn' -Skip:(-not $back) -ForEach @(@{ Back = $back }) {
      Mock Get-CimInstance { foreach ($p in @(10, 1, -10), @(20, 10, 10), @(30, 20, 5)) { [pscustomobject]@{ ProcessId = $p[0]; ParentProcessId = $p[1]; Name = 'x.exe'; CreationDate = $Back.AddMinutes($p[2]).ToLocalTime() } } }
      $by = @{}; foreach ($p in @(& $script:ProcScript $null)) { $by[$p.Pid] = $p.Ppid }
      "$($by[20]) $($by[30])" | Should -Be '10 0' -Because 'the second began 20 minutes after the first, whose clock said 40 minutes more'
    }
    It 'gives up in time on one that closes its output and does not end' {
      $bash = Find-GitBash
      if (-not $bash) { Set-ItResult -Skipped -Because 'Git Bash is not installed'; return }
      $box = @{}; $sw = [Diagnostics.Stopwatch]::StartNew()
      "$(& $run $box $bash '-c "echo part; exec /usr/bin/sleep 20 >&-"' 2000)" | Should -BeNullOrEmpty
      $sw.Elapsed.TotalSeconds | Should -BeLessThan 12
    }
    It 'counts the time until ctop waits for it too' {   # Sol's round 3 on PR #18: only the wait for the output did
      $bash = Find-GitBash
      if (-not $bash) { Set-ItResult -Skipped -Because 'Git Bash is not installed'; return }
      $box = [pscustomobject]@{ Cancel = $false } | Add-Member -PassThru -MemberType ScriptProperty -Name Proc -Value { $script:Kept } -SecondValue { $script:Kept = $args[0]; Start-Sleep -Seconds 2 }
      "$(& $run $box $bash '-c "echo part; exec /usr/bin/sleep 4 >&-"' 3300)" | Should -BeNullOrEmpty -Because 'it ends after some 4 s'
    }
    It 'says nothing for a program that <Case>' -ForEach @(
      @{ Case = 'does not end in time'; Exe = "$env:SystemRoot\System32\PING.EXE"; Argv = '-n 20 127.0.0.1'; Ms = 700; Want = '' }
      @{ Case = 'ends in time, its output later'; Exe = "$env:SystemRoot\System32\cmd.exe"; Argv = '/c start /b ping -n 5 127.0.0.1 & ping -n 3 127.0.0.1 >nul'; Ms = 3000; Want = '' }   # at 2 s and at 4 s
      @{ Case = 'fails after a part of it'; Exe = "$env:SystemRoot\System32\cmd.exe"; Argv = '/c echo part& exit 3'; Ms = 9000; Want = '' }
      @{ Case = 'ends well'; Exe = "$env:SystemRoot\System32\cmd.exe"; Argv = '/c echo whole'; Ms = 9000; Want = 'whole' }
    ) {
      $box = @{}; $sw = [Diagnostics.Stopwatch]::StartNew()
      "$(& $run $box $Exe $Argv $Ms)".Trim() | Should -Be $Want
      $sw.Elapsed.TotalSeconds | Should -BeLessThan 8
      $box.Proc.HasExited | Should -BeTrue
    }
  }
}

# What a claude -p run that saved no transcript cost is in its own output, where that went to a file.
Describe 'Get-OutputCost (what a run that saved no transcript cost, by its own output)' {
  BeforeAll {
    $id = 'b1946ac9-0000-4000-8000-000000000001'; $other = 'b1946ac9-0000-4000-8000-000000000002'
    function Result([string]$sid, [string]$cost) { '{"duration_api_ms":9,"session_id":"' + $sid + '","total_cost_usd":' + $cost + ',"usage":{"input_tokens":2},"type":"result","result":"done {ok}"}' }
    function Put([string]$path, [string]$text, [int]$ago = 2) {
      New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
      [IO.File]::WriteAllText($path, $text); [IO.File]::SetLastWriteTimeUtc($path, [datetime]::UtcNow.AddSeconds(-$ago))
    }
  }
  BeforeEach { $top = Join-Path $TestDrive ([guid]::NewGuid()); $dir = Join-Path $top 'run'; New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  It 'reads it from the run''s folder, or the one above' {
    Put "$dir/out.json" (Result $id '1.375'); Get-OutputCost $id $dir | Should -Be 1.375
    Remove-Item "$dir/out.json"; Put "$top/out.json" (Result $id '0.5'); Get-OutputCost $id $dir | Should -Be 0.5
  }
  It 'takes its last result from a stream, or from a file many runs write to' {
    Put "$dir/all.jsonl" (((Result $id '0.25'), (Result $other '7'), (Result $id '0.75'), (Result $other '9')) -join "`n"); Get-OutputCost $id $dir | Should -Be 0.75
  }
  It 'reads one laid out over several lines, and one after a long answer' {
    Put "$dir/a.json" ('{ "result": "' + ('x' * 2MB) + '",' + "`n  `"session_id`": `"$id`",`n  `"total_cost_usd`": 2.5e-1,`n  `"usage`": {}`n}"); Get-OutputCost $id $dir | Should -Be 0.25
  }
  It 'reads one in a file with no extension' { Put "$dir/out" (Result $id '1.5'); Get-OutputCost $id $dir | Should -Be 1.5 }
  It 'reads one whose answer alone is over a megabyte, on one line' {
    Put "$dir/a.json" ((Result $id '1.75') -replace 'done', ('x' * 2MB)); Get-OutputCost $id $dir | Should -Be 1.75
  }
  It 'does not join the start of a long file to its end' {
    Put "$dir/a.json" ('{"session_id":"' + $id + '","text":"' + ('x' * 2MB) + '","total_cost_usd":3}'); Get-OutputCost $id $dir | Should -BeNullOrEmpty
  }
  It 'reads a file once for all the runs that end in one poll' {
    Put "$dir/all.jsonl" ((Result $id '0.25') + "`n" + (Result $other '7')); Mock Open-Shared { [IO.File]::OpenRead($path) }
    $read = @{}; Get-OutputCost $id $dir $read | Should -Be 0.25; Get-OutputCost $other $dir $read | Should -Be 7
    Should -Invoke Open-Shared -Times 1 -Exactly
  }
  It 'finds none in <Case>' -ForEach @(
    @{ Case = 'another run''s output'; File = 'a.json'; Text = { Result $other '3' }; Ago = 2 }
    @{ Case = 'a file written long before the run ended'; File = 'a.json'; Text = { Result $id '3' }; Ago = 600 }
    @{ Case = 'a file that quotes a result'; File = 'a.json'; Text = { (@{ text = (Result $id '3') } | ConvertTo-Json -Compress) }; Ago = 2 }
    @{ Case = 'a file of another kind'; File = '.env'; Text = { Result $id '3' }; Ago = 2 }
  ) {
    Put "$dir/$File" (& $Text) $Ago; Get-OutputCost $id $dir | Should -BeNullOrEmpty
  }
  # not redirected, it goes to the launcher: into a file of its tasks folder while the call runs, and then its transcript
  It 'reads it from the launcher''s tasks folder' {
    Put "$top/tmp/claude/0a1b/l-1/tasks/b1.output" ("[a warning]`n" + (Result $id '0.5')); Mock Get-TempRoot { "$top/tmp" }
    Get-OutputCost $id $dir @{} 'l-1' | Should -Be 0.5; Get-OutputCost $id $dir @{} 'l-2' | Should -BeNullOrEmpty; Get-OutputCost $id $dir @{} '' | Should -BeNullOrEmpty
  }
  It 'reads it from the call''s result in the launcher''s transcript' {
    $rec = @{ type = 'user'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 't1'; content = "[a warning]`n" + (Result $id '0.75') }) } } | ConvertTo-Json -Compress -Depth 9
    Put "$top/l-1.jsonl" $rec; Mock Get-TaskDirs { }; Mock Find-Transcript { if ($sessionId -eq 'l-1') { Get-Item "$top/l-1.jsonl" } }
    Get-OutputCost $id $dir @{} 'l-1' | Should -Be 0.75; Get-OutputCost $other $dir @{} 'l-1' | Should -BeNullOrEmpty; Get-OutputCost $id $dir @{} '' | Should -BeNullOrEmpty
  }
  It 'finds none where the folder is gone' { Get-OutputCost $id (Join-Path $top 'no/such') | Should -BeNullOrEmpty; Get-OutputCost $id '' | Should -BeNullOrEmpty }
}
