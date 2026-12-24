# The command a session (or subagent) is running, told apart from its background jobs: Claude Code runs both as
# child processes of one claude process. Its newest reply's calls with no result yet are the open ones
# (Get-LastAction's OpenCalls); a process is a call's when it runs that call's command and started after it.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  Mock Get-GitInfo { @{} }
  # Import-Ctop defines functions only: take the wait-loop pattern from ctop.ps1 as it stands
  $line = Get-Content (Join-Path (Split-Path $PSScriptRoot) 'ctop.ps1') | Where-Object { $_ -like '$script:PollRx = *' } | Select-Object -First 1
  . ([scriptblock]::Create($line))
  $script:PriceVer = 2; $script:ScanVer = 2
  $t0 = [DateTimeOffset]::UtcNow.AddMinutes(-20)
  function At([int]$sec) { $t0.AddSeconds($sec).ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
  function Rec($o) { $o | ConvertTo-Json -Compress -Depth 8 }
  function Call([string]$cmd, [int]$sec, [string]$id, [string]$msg = "m-$id", [string]$tool = 'Bash') {
    Rec @{ type = 'assistant'; sessionId = 's'; timestamp = (At $sec); message = @{ id = $msg; role = 'assistant'; model = 'm'; content = @(@{ type = 'tool_use'; id = $id; name = $tool; input = @{ command = $cmd } }) } }
  }
  function Result([string]$id, [int]$sec) {
    Rec @{ type = 'user'; sessionId = 's'; timestamp = (At $sec); message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = $id; content = 'ok' }) } }
  }
  function Prompt([string]$text, [int]$sec) { Rec @{ type = 'user'; sessionId = 's'; timestamp = (At $sec); message = @{ role = 'user'; content = $text } } }
  # what a session with no subagents is given of its jobs
  function Given($act, [object[]]$jobs) { (Split-Jobs $jobs @(@{ Id = ''; Act = $act }))[''] }
  function Act([string[]]$lines) {
    $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}
    $f = Join-Path $TestDrive "$([guid]::NewGuid()).jsonl"
    [IO.File]::WriteAllText($f, ($lines -join "`n") + "`n")
    Get-LastAction (Get-Item -LiteralPath $f) ([guid]::NewGuid().ToString())
  }
  function Job([string]$cmd, [int]$sec, [int]$jobPid, [string]$kind = 'bash') {
    @{ Call = $null; Label = $cmd; Full = $(if ($kind -eq 'ps') { '' } else { $cmd }); Since = $t0.AddSeconds($sec).LocalDateTime; Pid = $jobPid; Now = ''; Cpu = 0.0; Via = $(if ($kind -eq 'ps') { 'PowerShell tool' } else { '' }); Kind = $kind }
  }
}

Describe 'Get-LastAction: the newest reply''s open calls' {
  It 'has the call with no result yet, and when it was made' {
    $open = @((Act @(Call 'npm test' 5 't1')).OpenCalls)
    $open.Count | Should -Be 1
    $open[0].Tool | Should -BeExactly 'Bash'
    $open[0].Cmd | Should -BeExactly 'npm test'
    ($open[0].At - $t0.AddSeconds(5).UtcDateTime).TotalSeconds | Should -BeLessThan 1
  }
  It 'has none once the result is there' {
    @((Act @((Call 'npm test' 0 't1'), (Result 't1' 9))).OpenCalls).Count | Should -Be 0
  }
  It 'leaves out a call of the same reply that has its result, as a background one has at once' {
    @((Act @((Call 'sleep 900' 0 't1' 'one'), (Call 'npm test' 1 't2' 'one'), (Result 't1' 2))).OpenCalls | ForEach-Object { $_.Cmd }) | Should -Be @('npm test')
  }
  It 'has every open call of the reply, the newest first' {
    @((Act @((Call 'git log' 0 't1' 'one'), (Call 'tail x' 1 't2' 'one'))).OpenCalls | ForEach-Object { $_.Cmd }) | Should -Be @('tail x', 'git log')
  }
  It 'has them newest first when one line holds two' {
    $two = Rec @{ type = 'assistant'; sessionId = 's'; timestamp = (At 0); message = @{ id = 'one'; role = 'assistant'; model = 'm'; content = @(
      @{ type = 'tool_use'; id = 't1'; name = 'Bash'; input = @{ command = 'first' } }, @{ type = 'tool_use'; id = 't2'; name = 'Bash'; input = @{ command = 'second' } }) } }
    @((Act @($two, (Call 'third' 1 't3' 'one'))).OpenCalls | ForEach-Object { $_.Cmd }) | Should -Be @('third', 'second', 'first')
  }
  It 'takes only a result for one, not another record that names the call' {
    $other = Rec @{ type = 'attachment'; sessionId = 's'; timestamp = (At 2); attachment = @{ tool_use_id = 't1' } }
    @((Act @((Call 'npm test' 0 't1'), $other)).OpenCalls).Count | Should -Be 1
  }
  It 'keeps a call open when a task notification lands while it runs' {
    @((Act @((Call 'npm test' 0 't1'), (Prompt '<task-notification><task-id>b1</task-id></task-notification>' 5))).OpenCalls).Count | Should -Be 1
  }
  It 'has none after an interruption' {
    @((Act @((Call 'npm test' 0 't1'), (Prompt '[Request interrupted by user for tool use]' 5))).OpenCalls).Count | Should -Be 0
  }
}

# A reply's calls run together, and the model goes on once all have their results: in 12,789 of 28,337 replies with two
# calls or more (23 Dec 2026), the results came 2 s or more apart
Describe 'Get-LastAction: a call that still runs beside one that is done' {
  BeforeAll { function Shown($a) { "$($a.State) | $($a.Last) | $($a.LastFull)" } }
  It 'is the action, and STATE is working (<Case>)' -ForEach @(
    @{ Case = 'the later one done'; Done = 't2'; Want = 'working | Bash npm test | Bash npm test' }
    @{ Case = 'the earlier one done'; Done = 't1'; Want = 'working | Bash ls | Bash ls' }
  ) { Shown (Act @((Call 'npm test' 0 't1' 'one'), (Call 'ls' 0 't2' 'one'), (Result $Done 1))) | Should -BeExactly $Want }
  It 'is so though a task notification is the newest record' {
    $note = Prompt '<task-notification><task-id>b1</task-id></task-notification>' 5
    Shown (Act @((Call 'npm test' 0 't1'), $note)) | Should -BeExactly 'working | Bash npm test | Bash npm test'
  }
  It 'is thinking once all have their results, or a prompt came since' {
    Shown (Act @((Call 'npm test' 0 't1' 'one'), (Call 'ls' 0 't2' 'one'), (Result 't2' 1), (Result 't1' 9))) | Should -BeExactly 'thinking | Bash ls | Bash ls'
    $a = Act @((Call 'npm test' 0 't1' 'one'), (Call 'ls' 0 't2' 'one'), (Result 't2' 1), (Prompt 'never mind' 9))
    Shown $a | Should -BeExactly 'thinking | Bash ls | Bash ls'
    @($a.OpenCalls).Count | Should -Be 0 -Because 'a session that ended during a call, and was resumed, runs it no more'
  }
  It 'leaves an interrupted one so' {
    Shown (Act @((Call 'npm test' 0 't1' 'one'), (Call 'ls' 0 't2' 'one'), (Result 't2' 1), (Prompt '[Request interrupted by user for tool use]' 9))) | Should -Match '^idle \| interrupted'
  }
  It 'keeps a question for you first' {
    $ask = Rec @{ type = 'assistant'; sessionId = 's'; timestamp = (At 0); message = @{ id = 'one'; role = 'assistant'; model = 'm'; content = @(@{ type = 'tool_use'; id = 't0'; name = 'AskUserQuestion'; input = @{ questions = @(@{ question = 'Which?'; options = @() }) } }) } }
    Shown (Act @($ask, (Call 'npm test' 0 't1' 'one'), (Call 'ls' 0 't2' 'one'), (Result 't2' 1))) | Should -Match '^working \| asks: Which\?'
  }
}

# Older versions of Claude Code wrote a subagent's records into its session's transcript, marked isSidechain
Describe 'Get-LastAction: a subagent''s records in the session''s own transcript' {
  BeforeAll {
    function Shown($a) { "$($a.State) | $($a.Last) | CTX $($a.Ctx)" }
    function Side([string]$line) { $line -replace '^\{', '{"isSidechain":true,' }
    function Reply([string]$tool, $in, [string]$id) {
      Rec @{ type = 'assistant'; sessionId = 's'; timestamp = (At 0); message = @{ id = 'one'; role = 'assistant'; model = 'm'; usage = @{ input_tokens = 50000 }; content = @(@{ type = 'tool_use'; id = $id; name = $tool; input = $in }) } }
    }
    function Long([string]$id, [int]$kb) { Rec @{ type = 'user'; sessionId = 's'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = $id; content = 'x' * ($kb * 1KB) }) } } }
    $ask = Reply 'AskUserQuestion' @{ questions = @(@{ question = 'Which?'; options = @() }) } 't0'
    $agent = Reply 'Task' @{ description = 'look' } 't1'; $its = Side (Call 'grep x' 1 's1' 'other')
  }
  # (its reply ended the search for the session's own; its reply or prompt between two calls of one reply hid the first)
  It 'says nothing of what the session does: <Case>' -ForEach @(
    @{ Case = 'its reply is the only one in the last 256 KB'; Lines = { $agent; (Reply 'Bash' @{ command = 'ls' } 't2'); (Long 't2' 160); $its; (Long 't3' 130) }; Want = 'working | Task look | CTX 50' }
    @{ Case = 'its reply is between a question and a call beside it'; Lines = { $ask; $its; $agent }; Want = 'working | asks: Which? | CTX 50' }
    @{ Case = 'its prompt is'; Lines = { $ask; (Side (Prompt 'look' 1)); $agent }; Want = 'working | asks: Which? | CTX 50' }
    @{ Case = 'it ended, and its session goes on'; Lines = { $agent; (Side (Rec @{ type = 'assistant'; sessionId = 's'; message = @{ id = 'other'; role = 'assistant'; model = 'n'; content = @(@{ type = 'text'; text = 'found' }) } })) }; Want = 'working | Task look | CTX 50' }
  ) { Shown (Act @(& $Lines)) | Should -BeExactly $Want }
  It 'takes a call whose input says isSidechain for the session''s own' {
    Shown (Act @(Reply 'Look' @{ path = '/x'; isSidechain = $true } 't1')) | Should -BeExactly 'working | Look /x | CTX 50'
  }
}

Describe 'Split-Jobs: which process is an open call''s' {
  It 'finds it by its command among background jobs, one of them started nearer to the call' {
    $act = Act @((Call 'sleep 900' 0 't1' 'one'), (Call 'npm test' 0 't2' 'one'), (Result 't1' 1))
    $run = @((Given $act @((Job 'sleep 900' 1 11), (Job 'npm test' 4 12))).Running)
    $run.Count | Should -Be 1
    $run[0].Job.Pid | Should -Be 12
    $run[0].Text | Should -BeExactly 'Bash npm test'
  }
  It 'does not take a background job of the same command that started before the call' {
    $act = Act @((Call 'sleep 300' 0 't1'), (Result 't1' 1), (Call 'sleep 300' 60 't2'))
    @((Given $act @(Job 'sleep 300' 1 11)).Running).Count | Should -Be 0
    @((Given $act @((Job 'sleep 300' 1 11), (Job 'sleep 300' 61 12))).Running)[0].Job.Pid | Should -Be 12
  }
  # Sol's round 1 on 28f0f97 (H1): the job's time, CPU and PID were shown on a call that had not started
  It 'does not take a job whose command differs by punctuation alone' {
    $act = Act @((Call 'py worker.py --dir a/b' 0 't1'), (Result 't1' 1), (Call 'py worker.py --dir ab' 1 't2'))
    @((Given $act @(Job 'py worker.py --dir a/b' 1 11)).Running).Count | Should -Be 0
  }
  It 'finds a command of several lines as ps prints it, its newline and tab replaced' {
    $act = Act @(Call "echo a`n`tsleep 5" 0 't1')
    @((Given $act @(Job 'echo a ?sleep 5' 1 11)).Running).Count | Should -Be 1
  }
  It 'finds a call that waited long for approval before it started' {
    @((Given (Act @(Call 'npm test' 0 't1')) @(Job 'npm test' 600 11)).Running).Count | Should -Be 1
  }
  It 'takes the PowerShell tool''s newest process since the call: its script can''t be read' {
    $act = Act @((Call 'Get-Job' 0 't1' 'one' 'PowerShell'), (Result 't1' 1), (Call 'dotnet test' 60 't2' 'two' 'PowerShell'))
    @((Given $act @((Job 'pwsh.exe' 1 11 'ps'), (Job 'dotnet.exe test' 62 12 'ps'))).Running) | ForEach-Object { $_.Job.Pid } | Should -Be 12
    @((Given $act @((Job 'dotnet.exe a' 61 12 'ps'), (Job 'dotnet.exe b' 65 13 'ps'))).Running) | ForEach-Object { $_.Job.Pid } | Should -Be 13
    @((Given $act @(Job 'pwsh.exe' 1 11 'ps')).Running).Count | Should -Be 0
  }
  It 'has none for a session whose calls all have their results, or with no calls' {
    @((Given (Act @((Call 'sleep 900' 0 't1'), (Result 't1' 1))) @(Job 'sleep 900' 1 11)).Running).Count | Should -Be 0
    @((Given @{} @(Job 'sleep 900' 1 11)).Running).Count | Should -Be 0
  }
}

Describe 'peek: jobs, and the command that is running' {
  BeforeAll {
    function Peek([string]$state, $act, [object[]]$jobs, [int]$width) { Get-PeekText ([pscustomobject]@{ NAME = 'a'; STATE = $state; _Jobs = $jobs; _Running = (Given $act $jobs).Running; _Act = $act }) -width $width }
    function Ran([int]$sec) { Get-Since $t0.AddSeconds($sec).LocalDateTime }
  }
  It 'lists background jobs under one JOBS label, a branch each' {
    $lines = @(Peek 'awaiting 2 jobs' @{} @((Job 'sleep 8760' 0 11), (Job 'codex new' 300 12)))
    $at = [array]::IndexOf($lines, "  JOBS         ├ running $(Ran 0) (cpu 0%, pid 11) sleep 8760")
    $at | Should -BeGreaterThan 0
    $lines[$at + 1] | Should -BeExactly "               └ running $(Ran 300) (cpu 0%, pid 12) codex new"
    @($lines | Where-Object { $_ -match '^  JOB ' }).Count | Should -Be 0
  }
  It 'draws one job alone the same way, its text in the same place' {
    @(Peek 'awaiting job' @{} @(Job 'sleep 8760' 0 11)) | Should -Contain "  JOBS         └ running $(Ran 0) (cpu 0%, pid 11) sleep 8760"
  }
  It 'carries a branch down beside a command that wraps' {
    $long = 'python ' + (('word ' * 20).Trim())
    $lines = @(Peek 'awaiting 2 jobs' @{} @((Job $long 0 11), (Job $long 300 12)) 82)
    $at = 0..($lines.Count - 1) | Where-Object { $lines[$_] -like '  JOBS *' } | Select-Object -First 1
    $lines[$at] | Should -Match '^  JOBS         ├ running '
    $lines[$at + 1] | Should -Match '^               │ word'
    $rest = @($lines[($at + 2)..($lines.Count - 1)])
    $last = 0..($rest.Count - 1) | Where-Object { $rest[$_] -match '^               └ running ' } | Select-Object -First 1
    $rest[$last + 1] | Should -Match '^                 word'
    @($lines | Where-Object { $_ -match 'word' -and (Get-CellWidth $_) -gt 80 }).Count | Should -Be 0
  }
  It 'says on LAST ACTION how long the running command has run, and does not list it as a job' {
    $act = Act @((Call 'sleep 900' 0 't1'), (Result 't1' 1), (Call 'npm test' 60 't2'))
    $lines = @(Peek 'working' $act @((Job 'sleep 900' 1 11), (Job 'npm test' 61 12)))
    $lines | Should -Contain "  LAST ACTION  running $(Ran 61) (cpu 0%, pid 12) Bash npm test"
    $lines | Should -Contain "  JOBS         └ running $(Ran 1) (cpu 0%, pid 11) sleep 900"
    ($lines -join "`n") | Should -Not -Match '[├└│] .*npm test'
  }
  It 'has no JOBS line when the running command is all there is' {
    (Peek 'working' (Act @(Call 'npm test' 0 't1')) @(Job 'npm test' 1 11)) -join "`n" | Should -Not -Match '(?m)^  JOBS'
  }
  It 'shows the newest of several commands at once' {
    $act = Act @((Call 'tail x' 0 't1' 'one'), (Call 'git log' 1 't2' 'one'))
    $text = (Peek 'working' $act @((Job 'tail x' 1 11), (Job 'git log' 2 12))) -join "`n"
    $text | Should -Match '(?m)^  LAST ACTION  running \S+ \(cpu 0%, pid 12\) Bash git log$'
    $text | Should -Not -Match 'tail x'
  }
  It 'shows the one that runs when the newest has not started yet' {
    $act = Act @((Call 'npm test' 0 't1' 'one'), (Call 'git status' 1 't2' 'one'))
    (Peek 'working' $act @(Job 'npm test' 1 11)) -join "`n" | Should -Match '(?m)^  LAST ACTION  running \S+ \(cpu 0%, pid 11\) Bash npm test$'
  }
  It 'keeps the command on LAST ACTION beside a question for you, which has its own lines' {
    $ask = Rec @{ type = 'assistant'; sessionId = 's'; timestamp = (At 1); message = @{ id = 'one'; role = 'assistant'; model = 'm'; content = @(
      @{ type = 'tool_use'; id = 'q1'; name = 'AskUserQuestion'; input = @{ questions = @(@{ question = 'Which one?'; options = @(@{ label = 'This' }) }) } }) } }
    $text = (Peek 'working' (Act @((Call 'npm test' 0 't1' 'one'), $ask)) @(Job 'npm test' 1 11)) -join "`n"
    $text | Should -Match '(?m)^  LAST ACTION  running \S+ \(cpu 0%, pid 11\) Bash npm test\n  QUESTION     Which one\?\n +1\. This$'
    $text | Should -Not -Match '(?m)^  JOBS'
  }
}

Describe 'a call that may be waiting for your approval while a background job runs' {
  BeforeAll {
    $bg = Job 'sleep 900' 1 11
    $asked = Act @((Call 'sleep 900' 0 't1'), (Result 't1' 1), (Call 'rm -r build' 60 't2'))
    function Working($act, [object[]]$jobs) { [pscustomobject]@{ NAME = 'a'; STATE = 'working'; IDLE = '5m'; _Gone = $null; _Jobs = $jobs; _Started = (Given $act $jobs).Started; _Act = $act } }
    function Polls($act, [object[]]$jobs) { Test-Polling 'working' $act (Given $act $jobs) }
  }
  It 'turns STATE red: the job that runs is not that call' { Cell-Color 'STATE' (Working $asked @($bg)) | Should -Be 'red' }
  It 'keeps STATE green while the call itself runs, its command readable or not' {
    Cell-Color 'STATE' (Working $asked @($bg, (Job 'rm -r build' 61 12))) | Should -Be 'green'
    Cell-Color 'STATE' (Working $asked @($bg, (Job 'something else' 61 12))) | Should -Be 'green' -Because 'it started since the call: it may be the call''s'
  }
  It 'turns red for a call that starts no process, as an edit does' {
    $edit = Act @((Call 'sleep 900' 0 't1'), (Result 't1' 1), (Call '' 60 't2' 'two' 'Edit'))
    Cell-Color 'STATE' (Working $edit @($bg)) | Should -Be 'red'
  }
  It 'redraws the row when the call starts' {
    (Row-Key @() (Working $asked @($bg)) 'x') | Should -Not -BeExactly (Row-Key @() (Working $asked @($bg, (Job 'rm -r build' 61 12))) 'x')
  }
  It 'stays red when the same reply started the job, but before the call was written' {
    $late = Act @((Call 'py worker' 0 't1' 'one'), (Result 't1' 1), (Call 'sleep 300' 5 't2' 'one'))
    Polls $late @(Job 'py worker' 1 11) | Should -BeFalse
    Cell-Color 'STATE' (Working $late @(Job 'py worker' 1 11)) | Should -Be 'red'
  }
  # it kept STATE green, and a wait loop read polling, as long as the job ran
  It 'stays red when the same reply starts a background job after the call that waits' {
    $first = Act @((Call 'rm -r build' 0 't1' 'one'), (Call 'sleep 900' 0 't2' 'one'), (Result 't2' 1))
    Cell-Color 'STATE' (Working $first @(Job 'sleep 900' 1 11)) | Should -Be 'red'
    $loop = Act @((Call 'sleep 300' 0 't1' 'one'), (Call 'py worker' 0 't2' 'one'), (Result 't2' 1))
    Polls $loop @(Job 'py worker' 1 11) | Should -BeFalse
  }
  It 'goes by the command that runs, where another waits its turn behind it' {
    $act = Act @((Call 'sleep 300' 0 't1' 'one'), (Call 'npm test' 0 't2' 'one'))
    Polls $act @(Job 'sleep 300' 1 11) | Should -BeTrue
    Cell-Color 'STATE' (Working $act @(Job 'sleep 300' 1 11)) | Should -Be 'green' -Because 'Claude Code runs a reply''s commands one after the other'
    Polls (Act @((Call 'npm test' 0 't1' 'one'), (Call 'sleep 300' 0 't2' 'one'))) @(Job 'npm test' 1 11) | Should -BeFalse
  }
  It 'counts from the oldest call still open, of several' {
    $two = Act @((Call 'npm test' 0 't1' 'one'), (Call 'rm x' 5 't2' 'one'))
    Cell-Color 'STATE' (Working $two @(Job 'npm test' 1 11)) | Should -Be 'green'
  }
  It 'says when STATE turns red the same way everywhere in help, whole at 80 columns' {
    Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 900 }
    Mock Write-Frame { $script:Page = @($lines); throw 'help captured' }
    { Show-Help } | Should -Throw 'help captured'
    $help = @($script:Page | ForEach-Object { Strip-Ansi $(if ($_ -is [string]) { $_ } else { $_.Text }) })
    $help -join "`n" | Should -Not -Match 'no job seen'
    foreach ($part in @(@{ From = '^  working +red '; To = '^  error ' }, @{ From = '^  working    last transcript'; To = '^  thinking ' }, @{ From = '^  STATE: red'; To = '^  TURN yellow' })) {
      $a = @(0..($help.Count - 1) | Where-Object { $help[$_] -match $part.From })[0]; $a | Should -Not -BeNullOrEmpty -Because $part.From
      $b = @(($a + 1)..($help.Count - 1) | Where-Object { $help[$_] -match $part.To })[0]
      $own = @($help[$a..($b - 1)])
      foreach ($l in $own) { Get-CellWidth $l | Should -BeLessOrEqual 79 -Because $l }
      ($own -join ' ') -replace '\s+', ' ' | Should -Match '2 min.*no process|no process.*2 min'
    }
    $poll = @($help | Where-Object { $_ -match 'process since its call|^ +approval\) stays working$' })
    $poll.Count | Should -Be 2 -Because 'the polling entry says it too'
    foreach ($l in $poll) { Get-CellWidth $l | Should -BeLessOrEqual 79 -Because $l }
  }
  It 'does not call it polling: a wait loop not yet approved has not started' {
    $poll = Act @((Call 'sleep 900' 0 't1'), (Result 't1' 1), (Call 'sleep 300' 60 't2'))
    Polls $poll @($bg) | Should -BeFalse
    Polls $poll @($bg, (Job 'sleep 300' 61 12)) | Should -BeTrue
  }
}
