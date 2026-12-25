# GitHub Copilot CLI sessions, read from $COPILOT_HOME/session-state/<id>/: workspace.yaml and events.jsonl,
# with inuse.<pid>.lock naming the process that has the session open. The shapes follow `copilot help config`
# (CLI 1.0.114) and 130 real sessions seen on Windows on 2026-11-22.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  function J($o) { ConvertTo-Json -InputObject $o -Depth 20 -Compress }
  function Iso([datetime]$t) { $t.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
  # an event line as the CLI writes it: type first
  function Ev([string]$type, [hashtable]$data, [datetime]$at = (Get-Date)) {
    '{"type":' + (J $type) + ',"data":' + (J $data) + ',"id":"' + [guid]::NewGuid() + '","timestamp":"' + (Iso $at) + '","parentId":null}'
  }
  function Usage([string]$model, [long]$in, [long]$out, [long]$cr = 0, [long]$cw = 0, [hashtable]$more = @{}) {
    $u = @{ model = $model; inputTokens = $in; outputTokens = $out; cacheReadTokens = $cr; cacheWriteTokens = $cw; cost = 0.0; isByok = $true; maxPromptTokens = 128000; cachePolicyTtlSeconds = 300 }
    foreach ($k in $more.Keys) { $u[$k] = $more[$k] }
    Ev 'session.usage_record' @{ usage = $u }
  }
  function Start-Ev([string]$model = 'claude-opus-5-5') { Ev 'session.start' @{ sessionId = 'x'; startTime = (Iso (Get-Date).AddMinutes(-10)); selectedModel = $model; reasoningEffort = 'medium'; context = @{ cwd = 'C:\work'; branch = 'main' } } (Get-Date).AddMinutes(-10) }
  # one session folder; $lines: the event lines (each ends with a newline); $lock: a pid to hold it
  function New-CliSession([string]$root, [string]$id, [string[]]$lines, $lock = $null, [string]$yaml = $null) {
    $dir = Join-Path $root $id; New-Item -ItemType Directory -Force -Path $dir | Out-Null
    if (-not $yaml) { $yaml = "id: $id`ncwd: C:\work`nbranch: main`nclient_name: github/cli`nname: Review the change`ncreated_at: $(Iso (Get-Date).AddMinutes(-10))`n" }
    [IO.File]::WriteAllText((Join-Path $dir 'workspace.yaml'), $yaml)
    if ($lines) { [IO.File]::WriteAllText((Join-Path $dir 'events.jsonl'), (($lines -join "`n") + "`n")) }
    if ($null -ne $lock) { [IO.File]::WriteAllText((Join-Path $dir "inuse.$lock.lock"), "$lock") }
    return $dir
  }
  function Reset-CopilotCli {
    $script:CopilotCliScans = @{}; $script:CopilotCliActs = @{}; $script:CopilotCliYamls = @{}; $script:CopilotCliDirs = @{}; $script:CopilotCliDeadLocks = @{}
    $script:History = @{}; $script:BranchCache = @{}; $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:KeepMin = 60
    $script:PriceVer = 'test'; $script:PriceFrom = 'test table'; $script:LaunchedBy = @{}; $script:Launched = $null; $script:LoggedLaunches = @{}
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })   # the built-in table's row
    $script:OpenAIPricing = @()
  }
  function Scan([string]$path) { Get-CopilotCliSummary (Update-CopilotCliScan ([IO.FileInfo]::new($path))) }
  $alive = { param($id) (Get-Date).AddHours(-5) }   # every pid names a process started long ago
  $none = { param($id) $null }                       # no process has any pid
}

Describe 'Get-CopilotCliHome (where the CLI keeps its sessions)' {
  BeforeEach { $saved = [Environment]::GetEnvironmentVariable('COPILOT_HOME'); [Environment]::SetEnvironmentVariable('COPILOT_HOME', $null) }
  AfterEach { [Environment]::SetEnvironmentVariable('COPILOT_HOME', $saved) }
  It 'is ~/.copilot by default' { Get-CopilotCliHome | Should -Be (Join-Path $HOME '.copilot') }
  It 'follows COPILOT_HOME' { $env:COPILOT_HOME = 'X'; Get-CopilotCliHome | Should -Be 'X' }
}

Describe 'Read-CopilotCliYaml' {
  It 'reads plain, quoted and block values, and leaves nested lines alone' {
    $p = Join-Path $TestDrive 'w.yaml'
    [IO.File]::WriteAllText($p, "id: abc`r`ncwd: C:\dev\src\ctop`nname: ""a \""quoted\"" title""`nbranch: 'it''s'`nsummary: |-`n  first line`n  second line`nnested:`n  key: x`nclient_name: github/cli`n")
    $y = Read-CopilotCliYaml $p
    $y.id | Should -Be 'abc'; $y.cwd | Should -Be 'C:\dev\src\ctop'
    $y.name | Should -Be 'a "quoted" title'; $y.branch | Should -Be "it's"
    $y.summary | Should -Be "first line`nsecond line"
    $y.client_name | Should -Be 'github/cli'
    $y.ContainsKey('key') | Should -BeFalse
  }
  It 'reads a block value on past a line of only spaces' {
    $p = Join-Path $TestDrive 'b.yaml'
    [IO.File]::WriteAllText($p, "summary: |-`n  first line`n  `n  second line`nbranch: main`n")
    $y = Read-CopilotCliYaml $p
    $y.summary | Should -Be "first line`n`nsecond line"; $y.branch | Should -Be 'main'
  }
  It 'gives $null for a file that is not there' { Read-CopilotCliYaml (Join-Path $TestDrive 'nope.yaml') | Should -BeNullOrEmpty }
}

Describe 'Get-CopilotCliModel' {
  It 'drops the provider and claude-' {
    Get-CopilotCliModel 'claude-opus-5-5' | Should -Be 'opus-5-5'
    Get-CopilotCliModel 'Anthropic/claude-sonnet-5-5' | Should -Be 'sonnet-5-5'
    Get-CopilotCliModel 'customendpoint/example (local proxy)/gemini-4-argon' | Should -Be 'gemini-4-argon'
  }
}

Describe 'Update-CopilotCliScan: what a session log says' {
  BeforeEach { Reset-CopilotCli; $dir = Join-Path $TestDrive ([guid]::NewGuid()); New-Item -ItemType Directory -Path $dir | Out-Null; $p = Join-Path $dir 'events.jsonl' }
  It 'is working while a tool runs, thinking while a model call is out, idle after the turn' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'review the change' }), (Ev 'assistant.turn_start' @{ turnId = '0' }),
      (Ev 'assistant.message' @{ content = ''; toolRequests = @(@{ toolCallId = 't1'; name = 'view' }) }),
      (Ev 'tool.execution_start' @{ toolCallId = 't1'; toolName = 'view'; arguments = @{ path = 'C:\work\a.ps1' } }) -join "`n") + "`n")
    $a = Scan $p
    $a.State | Should -Be 'working'; $a.Last | Should -Be 'view: C:\work\a.ps1'; $a.Turns | Should -Be 1; $a.Tools | Should -Be 1
    [IO.File]::AppendAllText($p, ((Ev 'tool.execution_complete' @{ toolCallId = 't1'; success = $true; result = @{ content = ('x' * 5000) } }), (Ev 'assistant.turn_end' @{ turnId = '0' }), (Ev 'assistant.turn_start' @{ turnId = '1' }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'thinking'
    [IO.File]::AppendAllText($p, ((Ev 'assistant.message' @{ content = 'VERDICT: APPROVE' }), (Ev 'assistant.turn_end' @{ turnId = '1' }) -join "`n") + "`n")
    $a = Scan $p
    $a.State | Should -Be 'idle'; $a.Last | Should -Be 'VERDICT: APPROVE'
    $a.Model | Should -Be 'opus-5-5'; $a.Effort | Should -Be 'medium'; $a.Cwd | Should -Be 'C:\work'
  }
  It 'gives the thinking level only for the model it was recorded with' {
    # session.start records medium for opus-5-5; a model change that records none leaves no level
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'session.model_change' @{ newModel = 'claude-sonnet-5-5' }) -join "`n") + "`n")
    $a = Scan $p
    $a.Model | Should -Be 'sonnet-5-5'; $a.Effort | Should -Be ''
    # a model call records its own level, with its model
    [IO.File]::AppendAllText($p, (Usage 'claude-sonnet-5-5' 100 10 0 0 @{ reasoningEffort = 'high' }) + "`n")
    (Scan $p).Effort | Should -Be 'high'
    # a level that is not text, or none (null), shows no level
    [IO.File]::AppendAllText($p, (Usage 'claude-sonnet-5-5' 100 10 0 0 @{ reasoningEffort = 7 }) + "`n")
    (Scan $p).Effort | Should -Be ''
  }
  It 'shows no level from the last run after a resume that names neither a model nor a level' {
    [IO.File]::WriteAllText($p, (((Ev 'session.start' @{ sessionId = 'x'; startTime = (Iso (Get-Date).AddMinutes(-10)); selectedModel = 'claude-opus-5-5'; reasoningEffort = 'high'; context = @{ cwd = 'C:\work' } } (Get-Date).AddMinutes(-10)), (Ev 'session.resume' @{ resumeTime = (Iso (Get-Date)) })) -join "`n") + "`n")
    $a = Scan $p
    $a.Model | Should -Be 'opus-5-5'; $a.Effort | Should -Be ''
    [IO.File]::WriteAllText($p, (((Start-Ev), (Ev 'session.resume' @{ resumeTime = (Iso (Get-Date)); reasoningEffort = 'low' })) -join "`n") + "`n")
    (Scan $p).Effort | Should -Be 'low'
  }
  It 'does not bring back a model''s old level when the session changes back to it without one' {
    [IO.File]::WriteAllText($p, (((Start-Ev), (Ev 'session.model_change' @{ newModel = 'claude-sonnet-5-5' }), (Ev 'session.model_change' @{ newModel = 'claude-opus-5-5' })) -join "`n") + "`n")
    $a = Scan $p
    $a.Model | Should -Be 'opus-5-5'; $a.Effort | Should -Be ''
  }
  It 'does not bring back a model''s old level when its own calls move to another model and back without one' {
    [IO.File]::WriteAllText($p, (((Start-Ev), (Usage 'claude-sonnet-5-5' 100 10), (Usage 'claude-opus-5-5' 100 10)) -join "`n") + "`n")
    $a = Scan $p
    $a.Model | Should -Be 'opus-5-5'; $a.Effort | Should -Be ''
  }
  It 'cuts LAST ACTION to 120 characters, between characters, and keeps the whole reply for peek and hover' {
    # a smiley straddles the cut: the cell stops before it, not inside it
    $long = ('a' * 119) + [char]::ConvertFromUtf32(0x1F600) + ' ' + ((1..800 | ForEach-Object { "word$_" }) -join ' ')
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'assistant.turn_start' @{ turnId = '0' }),
      (Ev 'assistant.message' @{ content = $long }), (Ev 'assistant.turn_end' @{ turnId = '0' }) -join "`n") + "`n")
    $a = Scan $p
    $a.Last | Should -BeExactly ('a' * 119)
    $a.LastFull | Should -BeExactly $long
    $r = [pscustomobject]@{ NAME = 'cpcli-long'; 'LAST ACTION' = $a.Last; _Jobs = @(); _Gone = $null; _Act = $a }
    (Row-Key @(@{ Name = 'NAME' }, @{ Name = 'LAST ACTION' }) $r 'sig').Length | Should -BeLessThan 400   # the reply is 6,000+
    (Get-HoverParts $r 'LAST ACTION').Value | Should -BeExactly $long
  }
  It 'is waiting while a permission is asked, thinking right after a prompt' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'thinking'
    [IO.File]::AppendAllText($p, ((Ev 'assistant.turn_start' @{ turnId = '0' }), (Ev 'tool.execution_start' @{ toolCallId = 't9'; toolName = 'powershell'; arguments = @{ command = 'rm x' } }), (Ev 'permission.requested' @{ requestId = 'r1' }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'waiting'
    [IO.File]::AppendAllText($p, (Ev 'permission.completed' @{ requestId = 'r1'; result = @{ kind = 'denied' } }) + "`n")
    (Scan $p).State | Should -Be 'working'
  }
  # The CLI asks you a question with its ask_user tool: the tool runs until you answer, and no permission is
  # asked (seen once in 146 real sessions, 2026-11-23: a 136 s wait).
  It 'is waiting while its ask_user tool waits on your answer' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'plan it' }), (Ev 'assistant.turn_start' @{ turnId = '0' }),
      (Ev 'tool.execution_start' @{ toolCallId = 'q1'; toolName = 'ask_user'; arguments = @{ question = 'Which branch?' } }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'waiting'
    [IO.File]::AppendAllText($p, ((Ev 'human_response.recorded' @{ requestId = 'h1'; toolCallId = 'q1' }), (Ev 'tool.execution_complete' @{ toolCallId = 'q1'; success = $true }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'thinking'
  }
  It 'counts your prompts, not autopilot''s continuations or messages from another agent' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'one'; parentAgentTaskId = 'p1' }), (Ev 'user.message' @{ content = 'go on'; source = 'autopilot'; isAutopilotContinuation = $true }),
      (Ev 'user.message' @{ content = 'done'; source = 'agent-1234' }), (Ev 'user.message' @{ content = 'two' }) -join "`n") + "`n")
    $a = Scan $p
    $a.Turns | Should -Be 2; $a.First | Should -Be 'one'
  }
  It 'applies neither the counts nor the metadata of a usage event with bad <Field>' -ForEach @(
    @{ Field = 'cachePolicyTtlSeconds' }
    @{ Field = 'maxPromptTokens' }
  ) {
    $bad = @{ maxPromptTokens = 640000 }; $bad[$Field] = 'abc'
    $good1 = Usage 'claude-opus-5-5' 10000 1000 2000 3000
    $good2 = Usage 'claude-opus-5-5' 20000 2000 4000 6000 @{ parentToolCallId = 'sub' }
    $lines = @($good1, (Usage 'claude-opus-5-5-other' 90000 9000 9000 9000 $bad), $good2,
               (Ev 'assistant.message' @{ content = 'still reading' }))
    [IO.File]::WriteAllText($p, ($lines -join "`n") + "`n")
    $saved = $env:CTOP_TRACE
    try {
      $env:CTOP_TRACE = Join-Path $dir 'usage.trace'
      $script:ErrSeen = @{}; $script:ErrMark = if ($Error.Count) { $Error[0] }
      $a = Scan $p
      $a.Calls | Should -Be 2; $a.InTok | Should -Be 30000; $a.OutTok | Should -Be 3000
      $a.CacheR | Should -Be 6000; $a.CacheW | Should -Be 9000; [math]::Round($a.Cost, 6) | Should -Be 0.1662
      $a.Ctx | Should -Be 10; $a.CtxLimit | Should -Be 128000; $a.Model | Should -Be 'opus-5-5'
      $a.Last | Should -Be 'still reading'
      $a.Offset | Should -Be ([IO.FileInfo]::new($p).Length)
      [IO.File]::AppendAllText($p, $good1 + "`n")
      $a = Scan $p
      $a.Calls | Should -Be 3; $a.InTok | Should -Be 40000; [math]::Round($a.Cost, 6) | Should -Be 0.2216
      (Scan $p).Calls | Should -Be 3
      Write-SwallowedErrors
      $trace = @(Get-Content -LiteralPath $env:CTOP_TRACE)
      $trace.Count | Should -Be 1
      $trace[0] | Should -Match 'swallowed error, line \d+: .*abc.*Int64'
    } finally { $env:CTOP_TRACE = $saved }
  }
  It 'leaves the last good compaction in place when the next preCompactionTokens cannot convert' {
    $lines = @((Ev 'session.compaction_complete' @{ preCompactionTokens = 12345 } ([datetime]'2026-11-29T12:00:00')),
               (Ev 'session.compaction_complete' @{ preCompactionTokens = 'abc' } ([datetime]'2026-11-29T13:00:00')),
               (Ev 'assistant.message' @{ content = 'after compact' }))
    [IO.File]::WriteAllText($p, ($lines -join "`n") + "`n")
    $a = Scan $p
    $a.Compacts | Should -Be 1; $a.LastCompactPreTokens | Should -Be 12345
    $a.LastCompactAt | Should -Be ([datetime]'2026-11-29T12:00:00')
    $a.Last | Should -Be 'after compact'
  }
  It 'prices each call from its tokens: inputTokens holds the cache reads and writes; the cache write at its TTL' {
    [IO.File]::WriteAllText($p, ((Start-Ev),
      (Usage 'claude-opus-5-5' 100000 1000 90000 9000),                                            # fresh 1,000
      (Usage 'claude-opus-5-5' 10000 0 0 10000 @{ cachePolicyTtlSeconds = 3600 }) -join "`n") + "`n")   # a 1-hour write
    $a = Scan $p
    # (1,000 x 4 + 9,000 x 5 + 90,000 x 0.2 + 1,000 x 20) / 1e6 = 0.087; 10,000 x 8 / 1e6 = 0.08
    $a.Cost | Should -BeGreaterThan 0.16699; $a.Cost | Should -BeLessThan 0.16701
    $a.InTok | Should -Be 110000; $a.CacheR | Should -Be 90000; $a.CacheW | Should -Be 19000; $a.Calls | Should -Be 2
    $a.Ctx | Should -Be 10; $a.CtxLimit | Should -Be 128000
  }
  It 'counts calls on a model with no price, and calls Copilot bills, without pricing them' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Usage 'customendpoint/proxy/gemini-4-argon' 5000 10), (Usage 'claude-opus-5-5' 5000 10 0 0 @{ isByok = $false; cost = 1.0 }) -join "`n") + "`n")
    $a = Scan $p
    $a.Cost | Should -Be 0; $a.Unpriced | Should -Be 1; $a.UnpricedModels | Should -Be 'gemini-4-argon'; $a.Billed | Should -Be 1
    Format-CopilotCliCost $a | Should -Match '^none priced; partial: 1 of 2 model calls on a model with no price \(gemini-4-argon\); 1 of 2 billed by Copilot'
  }
  # 200,000 in, 150,000 of it read from the cache and 40,000 written: 10,000 x 2 + 40,000 x 2.5 + 150,000 x 0.1 + 1,000 x 10 = 0.145
  # 300,000 in, 150,000 read, 40,000 written, past 272,000: 110,000 x 4 + 40,000 x 5 + 150,000 x 0.2 + 1,000 x 15 = 0.685
  It 'prices a call on an OpenAI model by its own table, all of it at the higher rates once the prompt is long' {
    $script:OpenAIPricing = @(@{ Match = '^gpt-6\.2-sol$'; MaxPrompt = 272000; In = 2; W5 = 2.5; W1h = 5; Read = 0.1; Out = 10 }, @{ Match = '^gpt-6\.2-sol$'; In = 4; W5 = 5; W1h = 10; Read = 0.2; Out = 15 })
    foreach ($x in @{ Id = 'gpt-6.2-sol'; In = 200000; Cost = 0.145 }, @{ Id = 'OpenAI/gpt-6.2-sol'; In = 300000; Cost = 0.685 }) {
      $script:CopilotCliScans = @{}
      # as CLI 1.0.129 writes them: no isByok, no lifetime of the cache
      [IO.File]::WriteAllText($p, ((Start-Ev), (Usage $x.Id $x.In 1000 150000 40000 @{ isByok = $null; cachePolicyTtlSeconds = $null; aiCreditsStatus = 'unavailable' }) -join "`n") + "`n")
      $a = Scan $p; [math]::Round($a.Cost, 6) | Should -Be $x.Cost -Because $x.Id; $a.Unpriced | Should -Be 0; $a.Billed | Should -Be 0
    }
  }
  # From 1.0.116 on a record has no isByok; aiCreditsStatus says whether Copilot reported credits for the call
  It 'takes a call for one that Copilot bills when it says so (isByok <Byok>, credits <Credits>: <Want>)' -ForEach @(
    @{ Byok = $null; Credits = 'complete'; Want = 1 }, @{ Byok = $null; Credits = 'partial'; Want = 1 }, @{ Byok = $false; Credits = $null; Want = 1 }, @{ Byok = $false; Credits = 'unavailable'; Want = 1 }
    @{ Byok = $null; Credits = 'unavailable'; Want = 0 }, @{ Byok = $true; Credits = 'unavailable'; Want = 0 }, @{ Byok = $true; Credits = $null; Want = 0 }, @{ Byok = $null; Credits = $null; Want = 0 }
  ) {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Usage 'claude-opus-5-5' 100000 0 0 0 @{ isByok = $Byok; aiCreditsStatus = $Credits }) -join "`n") + "`n")
    $a = Scan $p; $a.Billed | Should -Be $Want; $a.Cost | Should -Be $(if ($Want) { 0 } else { 0.4 })
  }
  It 'takes CTX from the session''s own calls, not a subagent''s' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Usage 'claude-opus-5-5' 50000 10), (Usage 'claude-haiku-5-5' 9000 10 0 0 @{ parentToolCallId = 'task1' }) -join "`n") + "`n")
    $a = Scan $p
    $a.Ctx | Should -Be 50; $a.Model | Should -Be 'opus-5-5'
  }
  It 'reads only whole lines, and the rest once it is written' {
    $line = Ev 'user.message' @{ content = 'half' }
    [IO.File]::WriteAllText($p, (Start-Ev) + "`n" + $line.Substring(0, 20))
    (Scan $p).Turns | Should -Be 0
    [IO.File]::AppendAllText($p, $line.Substring(20) + "`n")
    (Scan $p).Turns | Should -Be 1
  }
  It 'reads a log again from the start when it was replaced' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'one' }), (Ev 'user.message' @{ content = 'two' }) -join "`n") + "`n")
    (Scan $p).Turns | Should -Be 2
    [IO.File]::WriteAllText($p, ((Start-Ev 'claude-sonnet-5-5'), (Ev 'user.message' @{ content = 'only one, and a longer log than before' }), (Ev 'assistant.message' @{ content = 'and a reply' }) -join "`n") + "`n")
    $a = Scan $p
    $a.Turns | Should -Be 1; $a.Model | Should -Be 'sonnet-5-5'
  }
  It 'reads a log again from the start when it was written anew, longer, with the same first event' {
    $start = Start-Ev; $start.Length | Should -BeGreaterThan 256 -Because 'the check of the first 256 bytes sees no change'
    [IO.File]::WriteAllText($p, ($start, (Ev 'user.message' @{ content = 'one' }), (Ev 'user.message' @{ content = 'two' }) -join "`n") + "`n")
    (Scan $p).Turns | Should -Be 2
    [IO.File]::WriteAllText($p, ($start, (Ev 'user.message' @{ content = 'only one, and a longer log than before' }), (Ev 'assistant.message' @{ content = 'and a reply' }) -join "`n") + "`n")
    $a = Scan $p
    $a.Turns | Should -Be 1; $a.First | Should -Be 'only one, and a longer log than before'; $a.Last | Should -Be 'and a reply'
  }
  It 'records the shutdown, and a resume opens the session again' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'session.shutdown' @{ shutdownType = 'routine' }) -join "`n") + "`n")
    $a = Scan $p
    $a.ShutdownAt | Should -Not -BeNullOrEmpty; $a.ShutdownType | Should -Be 'routine'; $a.State | Should -Be 'idle'
    [IO.File]::AppendAllText($p, (Ev 'session.resume' @{ selectedModel = 'claude-opus-5-5' }) + "`n")
    (Scan $p).ShutdownAt | Should -BeNullOrEmpty
  }
  It 'counts the age and the rate of a session opened again from then, not from its first start, with the cost of every run' {
    $at = (Get-Date).AddMinutes(-100)
    $call = { param($min) (Usage 'claude-opus-5-5' 500000 0) -replace '"timestamp":"[^"]*"', "`"timestamp`":`"$(Iso $at.AddMinutes($min))`"" }   # $2 at the test table's price
    $lines = @((Ev 'session.start' @{ startTime = (Iso $at); selectedModel = 'claude-opus-5-5' } $at), (Ev 'user.message' @{ content = 'go' } $at), (& $call 1), (Ev 'session.shutdown' @{ shutdownType = 'routine' } $at.AddMinutes(10)))
    $row = { $r = New-CopilotCliRow @{ Id = 'again'; Act = (Scan $p); Events = $p; LastWrite = Get-Date; GoneAt = $at.AddMinutes($args[0]); Y = @{} } $false; "$($r.AGE) $($r.COST) $($r.RATE)" }
    [IO.File]::WriteAllText($p, ($lines -join "`n") + "`n")
    & $row 10 | Should -Be '10m00s $2.00 $12.00'
    [IO.File]::AppendAllText($p, (Ev 'session.resume' @{ resumeTime = (Iso $at.AddMinutes(40)) } $at.AddMinutes(40)) + "`n")
    & $row 60 | Should -Be '20m00s $2.00 -' -Because 'nothing asked since'
    [IO.File]::AppendAllText($p, (& $call 41) + "`n" + (& $call 42) + "`n")
    & $row 60 | Should -Be '20m00s $6.00 $12.00'
    [IO.File]::AppendAllText($p, (Ev 'session.resume' @{ resumeTime = (Iso $at.AddMinutes(80)) } $at.AddMinutes(80)) + "`n" + (& $call 81) + "`n")
    & $row 90 | Should -Be '10m00s $8.00 $12.00' -Because 'opened a third time'
    $script:CopilotCliScans = @{}
    & $row 90 | Should -Be '10m00s $8.00 $12.00' -Because 'read at once'
  }
  # A resume after an abrupt stop: a prompt, the process killed (no shutdown), then `copilot --resume` with no
  # model call yet must not stay thinking. The resume event as the CLI writes it (CLI 1.0.103, seen 2026-11-22):
  # {"type":"session.resume","data":{"resumeTime":…,
  # "context":{"cwd":…},"eventsFileSizeBytes":…,"eventCount":…,"selectedModel":…,"alreadyInUse":false,"sessionWasActive":false}}
  It 'takes its state from the resumed run: what was pending before a resume is dropped' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'permission.requested' @{ requestId = 'r1' }),
      (Ev 'tool.execution_start' @{ toolCallId = 't1'; toolName = 'shell' }), (Ev 'user.message' @{ content = 'and then' }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'waiting'
    [IO.File]::AppendAllText($p, (Ev 'session.resume' @{ resumeTime = (Iso (Get-Date)); context = @{ cwd = 'C:\work' }; selectedModel = 'claude-opus-5-5'; alreadyInUse = $false; sessionWasActive = $false }) + "`n")
    (Scan $p).State | Should -Be 'idle'
    [IO.File]::AppendAllText($p, (Ev 'user.message' @{ content = 'resumed prompt' }) + "`n")
    (Scan $p).State | Should -Be 'thinking'
  }
  It 'is idle after a prompt, an abrupt stop and a resume with no model call yet' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'one' }), (Ev 'session.resume' @{ selectedModel = 'claude-opus-5-5' }) -join "`n") + "`n")
    $a = Scan $p
    $a.State | Should -Be 'idle'; $a.Turns | Should -Be 1
  }
  It 'is thinking while it compacts with no turn open, and idle once it has' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'assistant.turn_start' @{ turnId = '0' }), (Ev 'assistant.turn_end' @{ turnId = '0' }),
      (Ev 'session.compaction_start' @{ systemTokens = 1 }) -join "`n") + "`n")
    (Scan $p).State | Should -Be 'thinking'
    [IO.File]::AppendAllText($p, (Ev 'session.compaction_complete' @{ success = $false }) + "`n")
    $a = Scan $p
    $a.State | Should -Be 'idle' -Because 'a compaction that failed is over too'; $a.Compacts | Should -Be 0
  }
  It 'is idle after an error that came before the model''s turn, and drops the error at the next prompt' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'session.error' @{ message = 'no credit left' }) -join "`n") + "`n")
    $a = Scan $p
    $a.State | Should -Be 'idle' -Because 'the prompt got an error for an answer'; $a.Error | Should -Be 'no credit left'
    [IO.File]::AppendAllText($p, (Ev 'user.message' @{ content = 'try again' }) + "`n")
    $a = Scan $p
    $a.State | Should -Be 'thinking'; $a.Error | Should -Be ''
  }
  It 'is waiting for a permission whose tool input ConvertFrom-Json refuses (<Name>)' -ForEach @(
    @{ Name = 'two keys that differ in case'; Arguments = '{"path":"a","Path":"b"}' }
    @{ Name = 'an empty key'; Arguments = '{"":"a"}' }
  ) {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'assistant.turn_start' @{ turnId = '0' }),
      ('{"type":"permission.requested","data":{"requestId":"r1","permissionRequest":{"kind":"mcp","args":' + $Arguments + '}},"id":"e1","timestamp":"' + (Iso (Get-Date)) + '"}') -join "`n") + "`n")
    (Scan $p).State | Should -Be 'waiting'
    [IO.File]::AppendAllText($p, (Ev 'permission.completed' @{ requestId = 'r1'; result = @{ kind = 'approved' } }) + "`n")
    (Scan $p).State | Should -Be 'thinking'
  }
  It 'keeps ids that differ only in case apart' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'user.message' @{ content = 'go' }),
      (Ev 'tool.execution_start' @{ toolCallId = 'call_aB'; toolName = 'shell' }), (Ev 'tool.execution_start' @{ toolCallId = 'call_Ab'; toolName = 'shell' }),
      '{"type":"tool.execution_complete","data":{"toolCallId":"call_Ab","success":true}}' -join "`n") + "`n")
    (Scan $p).State | Should -Be 'working' -Because 'call_aB still runs'
    [IO.File]::AppendAllText($p, (Ev 'session.resume' @{ selectedModel = 'claude-opus-5-5' }) + "`n" + (Ev 'tool.execution_start' @{ toolCallId = 'call_cD'; toolName = 'shell' }) + "`n" +
      (Ev 'tool.execution_complete' @{ toolCallId = 'call_Cd' }) + "`n")
    (Scan $p).State | Should -Be 'working' -Because 'after a resume too'
  }
  It 'notes that a copilot -p run is headless' {
    [IO.File]::WriteAllText($p, ((Start-Ev), (Ev 'system.message' @{ role = 'system'; content = 'You are the GitHub Copilot CLI. You are running in non-interactive mode and have no way to communicate with the user.' }) -join "`n") + "`n")
    (Scan $p).Headless | Should -BeTrue
  }
}

Describe 'Copilot CLI price matching' {
  BeforeEach {
    Reset-CopilotCli
    Mock Get-GitInfo { @{ Branch = ''; Worktree = $false; Main = '' } }
    Mock Get-WindowWidth { 140 }
  }
  It 'prices isByok=<Byok> against <Rule>, with the short MODEL label' -Tag 'Step5Witness' -ForEach @(
    @{ Byok = $true; Rule = '^claude-opus-5-5$'; Dollars = 0.60 }
    @{ Byok = $false; Rule = '^claude-opus-5-5$'; Dollars = 0 }
    @{ Byok = $true; Rule = '^opus-5-5'; Dollars = 0 }
  ) {
    $script:Pricing = @(@{ Match = $Rule; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })
    $model = 'Anthropic/claude-opus-5-5'
    $events = @((Start-Ev $model), (Usage $model 220000 1000 100000 20000 @{ isByok = $Byok; cachePolicyTtlSeconds = 3600 }))
    $dir = New-CliSession $TestDrive 'pricing' $events
    $p = Join-Path $dir 'events.jsonl'
    $a = Scan $p
    $r = New-CopilotCliRow @{ Id = 'pricing'; Act = $a; Events = $p; LastWrite = Get-Date } $false
    $r.MODEL | Should -BeExactly 'opus-5-5'
    $r.COST | Should -Be $(if ($Dollars) { '${0:N2}' -f $Dollars } else { '-' })
    [math]::Round($a.Cost, 2) | Should -Be $Dollars
    $peek = (Build-Peek $r) -join "`n"
    if (-not $Byok) {
      $peek | Should -Match '(?m)^  COST .*1 of 1 billed by Copilot, not to a key'
    } elseif (-not $Dollars) {
      $peek | Should -Match '(?m)^  COST .*1 of 1 model calls on a model with no price \(claude-opus-5-5\)'
    }
  }
}

Describe 'Update-CopilotCliRoster' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = ''; Worktree = $false; Main = '' } }
    Reset-CopilotCli
    $root = Join-Path $TestDrive 'home'
    $env:COPILOT_HOME = $root
    $st = Join-Path $root 'session-state'
    $now = Get-Date
    $run = @((Start-Ev), (Ev 'system.message' @{ content = 'You are running in non-interactive mode' }), (Ev 'user.message' @{ content = 'Read the file C:/jobs/q3/prompt.md' }),
             (Ev 'assistant.turn_start' @{ turnId = '0' }), (Ev 'tool.execution_start' @{ toolCallId = 't1'; toolName = 'view'; arguments = @{ path = 'C:/jobs/q3/prompt.md' } }),
             (Usage 'claude-opus-5-5' 20000 100 0 20000))
    New-CliSession $st 'aaaaaaaa-live' $run 4242 | Out-Null
    New-CliSession $st 'bbbbbbbb-done' @((Start-Ev), (Ev 'user.message' @{ content = 'p' }), (Ev 'session.shutdown' @{ shutdownType = 'routine' } $now.AddMinutes(-5))) | Out-Null
    $stale = New-CliSession $st 'cccccccc-dead' @((Start-Ev), (Ev 'user.message' @{ content = 'p' })) 999   # killed: its lock stayed
    [IO.File]::SetLastWriteTime((Join-Path $stale 'inuse.999.lock'), $now.AddHours(-1))
    New-CliSession $st 'dddddddd-old' @((Start-Ev), (Ev 'user.message' @{ content = 'p' }), (Ev 'session.shutdown' @{ shutdownType = 'routine' })) | Out-Null
    [IO.File]::SetLastWriteTime((Join-Path $st 'dddddddd-old/events.jsonl'), $now.AddDays(-3))
    New-CliSession $st 'eeeeeeee-empty' @() 4242 | Out-Null                                              # opened, nothing asked
    New-CliSession $st 'ffffffff-noprompt' @((Start-Ev)) 4242 | Out-Null
    # pid 999 is a process started after its lock was written (an hour ago): not the process that wrote it
    $getStart = { param($id) if ($id -eq 999) { Get-Date } else { (Get-Date).AddHours(-5) } }
    Update-CopilotCliRoster $getStart 60000
    $byId = @{}; foreach ($e in @($script:CopilotCliRows)) { $byId[$e.Id] = $e }
  }
  AfterAll { $env:COPILOT_HOME = $null }
  It 'lists a session held by a live process as live, whatever its KIND' {
    $byId['aaaaaaaa-live'].GoneAt | Should -BeNullOrEmpty
    $byId['aaaaaaaa-live'].Pid | Should -Be 4242
    $byId['aaaaaaaa-live'].Act.Headless | Should -BeTrue
  }
  It 'lists an ended session as gone at its shutdown' {
    $byId['bbbbbbbb-done'].GoneAt.ToString('yyyy-MM-ddTHH:mm') | Should -Be $now.AddMinutes(-5).ToString('yyyy-MM-ddTHH:mm')
  }
  It 'does not take a stale lock''s reused pid for the session''s process' {
    $byId['cccccccc-dead'].GoneAt | Should -Not -BeNullOrEmpty
    $byId['cccccccc-dead'].Pid | Should -BeNullOrEmpty
  }
  It 'leaves out a session that ended before the keep window, and one nothing was asked in' {
    $byId.ContainsKey('dddddddd-old') | Should -BeFalse
    $byId.ContainsKey('eeeeeeee-empty') | Should -BeFalse
    $byId.ContainsKey('ffffffff-noprompt') | Should -BeFalse
  }
  It 'makes rows: VIA copilot-cli, KIND headless, the title from workspace.yaml, the cost from its tokens' {
    $r = New-CopilotCliRow $byId['aaaaaaaa-live'] $false
    $r.NAME | Should -Be 'cpcli-aaaaaaaa'; $r.VIA | Should -Be 'copilot-cli'; $r.KIND | Should -Be 'headless'
    $r.STATE | Should -Be 'working'; $r.PID | Should -Be 4242; $r.TITLE | Should -Be 'Review the change'
    $r.'LAST ACTION' | Should -Be 'view: C:/jobs/q3/prompt.md'
    $r.COST | Should -Be '$0.10'   # 20,000 written x $5 + 100 out x $20, per million
    $r.CTX | Should -Be '20K'; $r.MODEL | Should -Be 'opus-5-5'; $r._Agent | Should -Be 'copilot-cli'
    (New-CopilotCliRow $byId['bbbbbbbb-done'] $false).STATE | Should -Match '^gone '
  }
  It 'peeks, and gives a contact block with the CLI''s resume command, not Claude Code''s' {
    Mock Get-WindowWidth { 120 }
    $r = New-CopilotCliRow $byId['bbbbbbbb-done'] $false
    $text = (@(Build-Peek $r) | ForEach-Object { if ($_ -is [hashtable]) { $_.Text } else { $_ } }) -join "`n"
    $text | Should -Match 'a GitHub Copilot CLI session run by the copilot command'
    $text | Should -Match 'ENDED .*\(routine\)'
    $text | Should -Not -Match 'claude --resume'
    $text | Should -Match 'resume: copilot --resume bbbbbbbb-done' -Because 'an ended interactive session is resumed as a headless one is'
    Get-ResumeCommand $r | Should -Be 'copilot --resume bbbbbbbb-done' -Because 'what y copies'
    $c = Format-Contact $r 'box'
    $c | Should -Match '^GitHub Copilot CLI session \(the copilot command\)'
    $c | Should -Match 'copilot --resume bbbbbbbb-done'
    $c | Should -Not -Match 'claude --resume'
  }
  It 'with keep 0, lists only the live session' {
    $script:KeepMin = 0
    try { Update-CopilotCliRoster $getStart 60000; @($script:CopilotCliRows | ForEach-Object { $_.Id }) | Should -Be @('aaaaaaaa-live') }
    finally { $script:KeepMin = 60 }
  }
  It 'sees a session end: its lock let go, its log ending in a shutdown' {
    $d = Join-Path $st 'aaaaaaaa-live'
    Remove-Item (Join-Path $d 'inuse.4242.lock')
    [IO.File]::AppendAllText((Join-Path $d 'events.jsonl'), (Ev 'session.shutdown' @{ shutdownType = 'routine' }) + "`n")
    Update-CopilotCliRoster $getStart 60000
    $e = @($script:CopilotCliRows | Where-Object { $_.Id -eq 'aaaaaaaa-live' })[0]
    $e.GoneAt | Should -Not -BeNullOrEmpty
    $e.Act.State | Should -Be 'idle'
  }
}

# A copilot process has a readable start time on Windows, Linux and macOS, so a pid whose start time can't be
# read is not shown to be the lock's owner.
Describe 'Get-CopilotCliOwner: a process whose start time cannot be read' {
  BeforeEach { Reset-CopilotCli; $lf = Join-Path $TestDrive 'inuse.4242.lock'; [IO.File]::WriteAllText($lf, '4242') }
  It 'is not the owner' {
    Get-CopilotCliOwner @([IO.FileInfo]::new($lf)) { param($id) 'unknown' } | Should -BeNullOrEmpty
  }
  It 'is the owner when its start time is read and is before the lock' {
    Get-CopilotCliOwner @([IO.FileInfo]::new($lf)) { param($id) (Get-Date).AddHours(-1) } | Should -Be 4242
  }
  It 'sees a lock written again in place by a later process with the same pid, its folder unchanged' {
    # as Update-CopilotCliRoster keeps it: the FileInfo from when the folder last changed
    $kept = @([IO.FileInfo]::new($lf)); $null = $kept[0].LastWriteTimeUtc
    $start = { param($id) (Get-Date).AddMinutes(10) }   # a process started after the lock was written: not its writer
    Get-CopilotCliOwner $kept $start | Should -BeNullOrEmpty
    [IO.File]::SetLastWriteTime($lf, (Get-Date).AddMinutes(11))   # that process has now opened the session
    Get-CopilotCliOwner $kept $start | Should -Be 4242
  }
  It 'leaves Test-ProcessSince taking an unreadable start time as live for its other callers (a Claude Code registry entry, a Cline session)' {
    Test-ProcessSince 4242 (Get-Date) { param($id) 'unknown' } | Should -BeTrue
    Test-ProcessSince 4242 (Get-Date) { param($id) 'unknown' } -Verified | Should -BeFalse
  }
}

# A process's start time is local time, and so is a file's LastWriteTime; compared as local clock readings they
# disagree by an hour across the autumn change back from daylight time, and by the zone offset when one side is
# UTC. They are compared as instants.
Describe 'Test-ProcessSince and Get-CopilotCliOwner compare instants, not local clock readings' {
  BeforeEach { Reset-CopilotCli }
  It 'compares a local start time with a UTC one as the same instant' {
    $began = [datetime]::SpecifyKind([datetime]'2026-06-01T12:00:00', 'Utc')
    Test-ProcessSince 4242 $began { param($id) $began.AddHours(1).ToLocalTime() } | Should -BeFalse -Because 'it started an hour after'
    Test-ProcessSince 4242 $began { param($id) $began.AddMinutes(-1).ToLocalTime() } | Should -BeTrue
  }
  It 'takes a process that started half an hour before its lock, across the autumn clock change' {
    # 08:40Z and 09:10Z on 1 Nov 2026: 01:40 daylight time and 01:10 standard time in the US zones
    $lf = Join-Path $TestDrive 'inuse.4242.lock'; [IO.File]::WriteAllText($lf, '4242')
    [IO.File]::SetLastWriteTimeUtc($lf, [datetime]::SpecifyKind([datetime]'2026-11-01T09:10:00', 'Utc'))
    $start = [datetime]::FromFileTime([datetime]::SpecifyKind([datetime]'2026-11-01T08:40:00', 'Utc').ToFileTimeUtc())
    Get-CopilotCliOwner @([IO.FileInfo]::new($lf)) { param($id) $start } | Should -Be 4242
  }
}

# While events.jsonl is held exclusively, its row must come back once the file is let go: the roster must not
# record the new length as read.
Describe 'Update-CopilotCliRoster: a log that cannot be read for a moment' {
  BeforeEach {
    Reset-CopilotCli
    $root = Join-Path $TestDrive ([guid]::NewGuid()); $env:COPILOT_HOME = $root
    $dir = New-CliSession (Join-Path $root 'session-state') 'locked01' @((Start-Ev), (Ev 'user.message' @{ content = 'one' }))
    $p = Join-Path $dir 'events.jsonl'
    # whether this platform keeps a shared reader out of a file held with FileShare.None
    $probe = [IO.File]::Open($p, 'Open', 'ReadWrite', 'None')
    $enforced = $false; try { (Open-Shared $p).Dispose() } catch { $enforced = $true } finally { $probe.Dispose() }
  }
  AfterAll { $env:COPILOT_HOME = $null }
  It 'keeps the last read while the log is held, does not count it as read, and reads it once it is let go' {
    if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
    Update-CopilotCliRoster $none 60000
    @($script:CopilotCliRows)[0].Act.Turns | Should -Be 1
    $before = $script:CopilotCliActs[$p].Length
    [IO.File]::AppendAllText($p, (Ev 'user.message' @{ content = 'two' }) + "`n")
    $fs = [IO.File]::Open($p, 'Open', 'ReadWrite', 'None')
    try {
      Update-CopilotCliRoster $none 60000
      @($script:CopilotCliRows).Count | Should -Be 1
      @($script:CopilotCliRows)[0].Act.Turns | Should -Be 1
      $script:CopilotCliActs[$p].Length | Should -Be $before
      Update-CopilotCliRoster $none 60000   # still held: still the last read
      @($script:CopilotCliRows)[0].Act.Turns | Should -Be 1
    } finally { $fs.Dispose() }
    Update-CopilotCliRoster $none 60000
    @($script:CopilotCliRows)[0].Act.Turns | Should -Be 2
  }
  It 'lists a log first seen while it is held once it is let go' {
    if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
    $fs = [IO.File]::Open($p, 'Open', 'ReadWrite', 'None')
    try { Update-CopilotCliRoster $none 60000; @($script:CopilotCliRows).Count | Should -Be 0 } finally { $fs.Dispose() }
    Update-CopilotCliRoster $none 60000
    @($script:CopilotCliRows)[0].Act.Turns | Should -Be 1
    [IO.File]::WriteAllText($p, ((Start-Ev 'claude-sonnet-5-5'), (Ev 'user.message' @{ content = 'a different log, and longer than the first' }), (Ev 'user.message' @{ content = 'two' }) -join "`n") + "`n")
    Update-CopilotCliRoster $none 60000   # and its head was taken: a replaced log is still seen as one
    @($script:CopilotCliRows)[0].Act.Model | Should -Be 'sonnet-5-5'
  }
  It 'keeps the last workspace.yaml while it is held, and reads it once it is let go' {
    if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
    $yp = Join-Path $dir 'workspace.yaml'
    Update-CopilotCliRoster $none 60000
    @($script:CopilotCliRows)[0].Y.name | Should -Be 'Review the change'
    [IO.File]::WriteAllText($yp, "name: A new title`nclient_name: vscode`n")
    $fs = [IO.File]::Open($yp, 'Open', 'ReadWrite', 'None')
    try { Update-CopilotCliRoster $none 60000; @($script:CopilotCliRows)[0].Y.name | Should -Be 'Review the change' } finally { $fs.Dispose() }
    Update-CopilotCliRoster $none 60000
    @($script:CopilotCliRows)[0].Y.name | Should -Be 'A new title'
  }
}

Describe 'Update-CopilotCliRoster: a long history is read a little at a time' {
  BeforeAll {
    Reset-CopilotCli; $script:KeepMin = -1
    $root = Join-Path $TestDrive 'long'; $env:COPILOT_HOME = $root
    for ($i = 0; $i -lt 5; $i++) {
      New-CliSession (Join-Path $root 'session-state') "old$i" @((Start-Ev), (Ev 'user.message' @{ content = "p$i" }), (Usage 'claude-opus-5-5' 1000 0), (Ev 'session.shutdown' @{})) | Out-Null
    }
  }
  AfterAll { $env:COPILOT_HOME = $null }
  It 'with no time to spare, reads one ended session a call and counts the rest' {
    Update-CopilotCliRoster $none 0
    @($script:CopilotCliRows).Count | Should -Be 1
    $script:CopilotCliPending | Should -Be 4
  }
  It 'has read everything once the calls catch up' {
    for ($n = 0; $n -lt 10 -and $script:CopilotCliPending; $n++) { Update-CopilotCliRoster $none 0 }
    $script:CopilotCliPending | Should -Be 0
    @($script:CopilotCliRows).Count | Should -Be 5
  }
}

Describe 'Build-Rows: Copilot CLI sessions are listed with the rest' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = ''; Worktree = $false; Main = '' } }
    Reset-CopilotCli; $script:KeepMin = 60
    $root = Join-Path $TestDrive 'rows'; $env:COPILOT_HOME = $root
    $st = Join-Path $root 'session-state'
    New-CliSession $st 'live0001' @((Start-Ev), (Ev 'user.message' @{ content = 'go' })) 77 | Out-Null
    New-CliSession $st 'gone0001' @((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'session.shutdown' @{})) | Out-Null
    $script:Departed = @{}; $script:KeptGone = @(); $script:Roster = @(); $script:ClineRows = @(); $script:CopilotRows = @()
    $script:ShowGone = $true; $script:ShowSubagents = $false
    $script:GoneRows = @{}; $script:AgentRows = @{}; $script:HistoryAt = Get-Date; $script:GoneCheckedAt = Get-Date; $script:GoneBuildMs = 60000
    $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
    Update-CopilotCliRoster $alive 60000
  }
  AfterAll { $env:COPILOT_HOME = $null; $script:CopilotCliRows = @() }
  It 'builds a row for each, live and gone, and reuses the gone one while its log is unchanged' {
    $rows = @(Build-Rows)
    @($rows | ForEach-Object { $_.NAME }) | Sort-Object | Should -Be @('cpcli-gone0001', 'cpcli-live0001')
    $gone = @($rows | Where-Object { $_.NAME -eq 'cpcli-gone0001' })[0]
    $again = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-gone0001' })[0]
    [object]::ReferenceEquals($gone, $again) | Should -BeTrue
  }
  # a cached gone row follows workspace.yaml: its client when it changes, its title when it is deleted
  It 'rebuilds a gone row when workspace.yaml changes, its title kept' {
    $yp = Join-Path $st 'gone0001/workspace.yaml'
    $null = @(Build-Rows)
    [IO.File]::WriteAllText($yp, "id: gone0001`ncwd: C:\work`nbranch: another-branch`nclient_name: vscode`nname: Review the change`n")
    Update-CopilotCliRoster $alive 60000
    $r = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-gone0001' })[0]
    $r._CopilotCli.Y.client_name | Should -Be 'vscode'
    $r.BRANCH | Should -Be 'another-branch'
  }
  It 'drops what workspace.yaml said once it is deleted: the title falls back to the first prompt' {
    $null = @(Build-Rows)
    Remove-Item (Join-Path $st 'gone0001/workspace.yaml')
    Update-CopilotCliRoster $alive 60000
    $r = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-gone0001' })[0]
    $r.TITLE | Should -Be 'go'
    $r._CopilotCli.Y.Count | Should -Be 0
    $live = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-live0001' })[0]
    $live.TITLE | Should -Be 'Review the change'
  }
  It 'shows the branch workspace.yaml recorded when the folder is not a git repository (git lookup gives -)' {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $e = @($script:CopilotCliRows | Where-Object { $_.Id -eq 'live0001' })[0]
    (New-CopilotCliRow $e $false).BRANCH | Should -Be 'main'
  }
  # a linked worktree whose HEAD can't be read shows the recorded branch, not wt:-
  It 'shows the branch workspace.yaml recorded, marked wt:, in a linked worktree whose HEAD git lookup can''t read' {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $true; Main = 'C:\main' } }
    $e = @($script:CopilotCliRows | Where-Object { $_.Id -eq 'live0001' })[0]
    (New-CopilotCliRow $e $false).BRANCH | Should -Be 'wt:main'
    Mock Get-GitInfo { @{ Branch = 'live-branch'; Worktree = $true; Main = 'C:\main' } }
    (New-CopilotCliRow $e $false).BRANCH | Should -Be 'wt:live-branch'   # git's branch, when it gives one
  }
}

# A newest log that can't be read must not take the call's one guaranteed read of an ended log (and its time),
# or an older readable log stays pending for as long as the newest is held.
Describe 'Update-CopilotCliRoster: a log that cannot be read does not hold up the others' {
  BeforeEach {
    Reset-CopilotCli; $script:KeepMin = -1
    $root = Join-Path $TestDrive ([guid]::NewGuid()); $env:COPILOT_HOME = $root
    $st = Join-Path $root 'session-state'
    $olders = @(foreach ($n in 'older001', 'older002') {
      $d = New-CliSession $st $n @((Start-Ev), (Ev 'user.message' @{ content = $n }), (Ev 'session.shutdown' @{}))
      [IO.File]::SetLastWriteTimeUtc((Join-Path $d 'events.jsonl'), [datetime]::UtcNow.AddMinutes(-2)); $d })
    $newDir = New-CliSession $st 'newest01' @((Start-Ev), (Ev 'user.message' @{ content = 'newest' }), (Ev 'session.shutdown' @{}))
    $newLog = Join-Path $newDir 'events.jsonl'
    $probe = [IO.File]::Open($newLog, 'Open', 'ReadWrite', 'None')
    $enforced = $false; try { (Open-Shared $newLog).Dispose() } catch { $enforced = $true } finally { $probe.Dispose() }
  }
  AfterAll { $env:COPILOT_HOME = $null }
  It 'with no time to spare, still reads a readable log while the newest is held, and retries the held one' {
    if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
    $fs = [IO.File]::Open($newLog, 'Open', 'ReadWrite', 'None')
    try {
      Update-CopilotCliRoster $none 0
      # the two older logs are equally old: which one the call reads first is the folder's order (on Linux, not by name)
      $first = @($script:CopilotCliRows | ForEach-Object { $_.Id })
      $first.Count | Should -Be 1
      $first[0] | Should -BeIn @('older001', 'older002')
      Update-CopilotCliRoster $none 0
      @($script:CopilotCliRows | ForEach-Object { $_.Id }) | Sort-Object | Should -Be @('older001', 'older002')
      $script:CopilotCliPending | Should -Be 0
    } finally { $fs.Dispose() }
    Update-CopilotCliRoster $none 0   # let go: read on the very next call
    @($script:CopilotCliRows | ForEach-Object { $_.Id }) | Sort-Object | Should -Be @('newest01', 'older001', 'older002')
    $script:CopilotCliPending | Should -Be 0
  }
  It 'does not count the time a failed read took against the readable logs' {
    # the newest log's head can't be read, and finding that out takes longer than the whole budget
    Mock Get-HeadPrint -ParameterFilter { $path -eq $newLog } { Start-Sleep -Milliseconds 400; '' }
    Update-CopilotCliRoster $none 300
    @($script:CopilotCliRows | ForEach-Object { $_.Id }) | Sort-Object | Should -Be @('older001', 'older002')
    $script:CopilotCliPending | Should -Be 0
  }
}

# In a linked worktree whose HEAD is held or empty, Get-GitInfo keeps Worktree (what .git already said), so a
# new row shows wt: and the recorded branch; and a cached gone row takes git's branch once HEAD can be read
# again, because its cache key includes what git said. Real files here, no mock of Get-GitInfo.
Describe 'a Copilot CLI session in a linked git worktree whose HEAD cannot be read' {
  BeforeEach {
    Reset-CopilotCli
    $work = Join-Path $TestDrive ([guid]::NewGuid())
    $linked = Join-Path $work 'linked'; $gitdir = Join-Path $work 'main/.git/worktrees/linked'
    foreach ($d in $linked, $gitdir) { [void][IO.Directory]::CreateDirectory($d) }
    [IO.File]::WriteAllText((Join-Path $linked '.git'), "gitdir: $gitdir`n")
    [IO.File]::WriteAllText((Join-Path $gitdir 'commondir'), "../..`n")   # as git worktree add writes it
    $head = Join-Path $gitdir 'HEAD'
    [IO.File]::WriteAllText($head, "ref: refs/heads/live-branch`n")
    $root = Join-Path $work 'copilot'; $env:COPILOT_HOME = $root
    New-CliSession (Join-Path $root 'session-state') 'wt000001' @((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Ev 'session.shutdown' @{})) $null `
      "id: wt000001`ncwd: $linked`nbranch: recorded-branch`nclient_name: github/cli`nname: In a worktree`n" | Out-Null
    $script:Departed = @{}; $script:KeptGone = @(); $script:Roster = @(); $script:ClineRows = @(); $script:CopilotRows = @()
    $script:ShowGone = $true; $script:ShowSubagents = $false
    $script:GoneRows = @{}; $script:AgentRows = @{}; $script:HistoryAt = Get-Date; $script:GoneCheckedAt = Get-Date; $script:GoneBuildMs = 60000
    $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
    $probe = [IO.File]::Open($head, 'Open', 'ReadWrite', 'None')
    $enforced = $false; try { (Open-Shared $head).Dispose() } catch { $enforced = $true } finally { $probe.Dispose() }
  }
  AfterAll { $env:COPILOT_HOME = $null; $script:CopilotCliRows = @() }
  It 'keeps the worktree marker when HEAD is empty: branch -, the main repository still named, and the row shows wt: and the recorded branch' {
    [IO.File]::WriteAllText($head, '')
    $g = Get-GitInfo $linked
    $g.Worktree | Should -BeTrue
    $g.Branch | Should -Be '-'
    $g.Main | Should -Be (Join-Path $work 'main')
    Update-CopilotCliRoster $none 60000
    (New-CopilotCliRow @($script:CopilotCliRows)[0] $false).BRANCH | Should -Be 'wt:recorded-branch'
  }
  # what `git worktree list` (2.56.1) puts first, for a worktree of each: peek said "main repo" and no more
  It 'names the main repository of a worktree of <Kind> as git does' -ForEach @(
    @{ Kind = 'a bare repository'; Git = 'repo.git'; Main = 'repo.git' }
    @{ Kind = 'a submodule'; Git = 'super/.git/modules/sub'; Main = 'super/.git/modules/sub' }
    @{ Kind = 'an ordinary repository'; Git = 'one/.git'; Main = 'one' }
  ) {
    $dir = Join-Path $work "$Git/worktrees/w"; $w = Join-Path $work 'w'; foreach ($d in $dir, $w) { [void][IO.Directory]::CreateDirectory($d) }
    [IO.File]::WriteAllText((Join-Path $w '.git'), "gitdir: $($dir.Replace('\', '/'))`n"); [IO.File]::WriteAllText((Join-Path $dir 'commondir'), "../..`n")
    [IO.File]::WriteAllText((Join-Path $dir 'HEAD'), "ref: refs/heads/b`n")
    $g = Get-GitInfo $w; "$($g.Branch) $($g.Worktree)" | Should -Be 'b True'; $g.Main | Should -Be ([IO.Path]::GetFullPath((Join-Path $work $Main)))
    [IO.File]::WriteAllText((Join-Path $dir 'commondir'), ''); $script:BranchCache = @{}
    (Get-PeekText ([pscustomobject]@{ NAME = 'a'; STATE = 'idle'; _Act = @{}; _Git = (Get-GitInfo $w) })) -match 'WORKTREE' | Should -BeExactly '  WORKTREE     yes — branch b' -Because 'one that cannot be read is not named'
  }
  It 'keeps the worktree marker while another program holds HEAD' {
    if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
    $fs = [IO.File]::Open($head, 'Open', 'ReadWrite', 'None')
    try {
      $g = Get-GitInfo $linked
      Update-CopilotCliRoster $none 60000
      $row = New-CopilotCliRow @($script:CopilotCliRows)[0] $false
    } finally { $fs.Dispose() }
    $g.Worktree | Should -BeTrue
    $g.Branch | Should -Be '-'
    $row.BRANCH | Should -Be 'wt:recorded-branch'
  }
  It 'gives a detached HEAD''s first 7 characters, and - for a HEAD too short to be a commit, marked as a worktree either way' {
    [IO.File]::WriteAllText($head, "d24fceb6a51392390f0e80071af43004405016a1`n")
    $g = Get-GitInfo $linked; $g.Branch | Should -Be 'd24fceb'; $g.Worktree | Should -BeTrue
    $script:BranchCache = @{}
    [IO.File]::WriteAllText($head, "d24`n")
    $g = Get-GitInfo $linked; $g.Branch | Should -Be '-'; $g.Worktree | Should -BeTrue
  }
  It 'in a main checkout (not a worktree), an empty HEAD gives - and no worktree' {
    $plain = Join-Path $work 'plain'; [void][IO.Directory]::CreateDirectory((Join-Path $plain '.git'))
    [IO.File]::WriteAllText((Join-Path $plain '.git/HEAD'), '')
    $g = Get-GitInfo $plain
    $g.Branch | Should -Be '-'; $g.Worktree | Should -BeFalse; $g.Main | Should -Be ''
  }
  It 'a cached gone row takes git''s branch once HEAD can be read again, with its log and workspace.yaml unchanged; then it is reused again' {
    [IO.File]::Delete($head)   # missing: Get-GitInfo keeps Worktree here, so this tests the cache alone
    Update-CopilotCliRoster $none 60000
    $first = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    $first.BRANCH | Should -Be 'wt:recorded-branch'
    [IO.File]::WriteAllText($head, "ref: refs/heads/live-branch`n")
    $script:BranchCache = @{}   # what a roster poll does
    Update-CopilotCliRoster $none 60000
    $next = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    $next.BRANCH | Should -Be 'wt:live-branch'
    $again = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    [object]::ReferenceEquals($next, $again) | Should -BeTrue   # git unchanged: the row is not rebuilt
    $script:BranchCache = @{}
    $null = @(Build-Rows)
    $script:BranchCache.Count | Should -Be 0   # and git is not asked again for a row that has its branch
  }
  It 'does not ask git again for a cached gone row outside any repository' {
    $out = Join-Path $work 'elsewhere'; [void][IO.Directory]::CreateDirectory($out)
    [IO.File]::WriteAllText((Join-Path $root 'session-state/wt000001/workspace.yaml'), "id: wt000001`ncwd: $out`nbranch: recorded-branch`n")
    Update-CopilotCliRoster $none 60000
    $first = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    $script:BranchCache = @{}
    $again = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    [object]::ReferenceEquals($first, $again) | Should -BeTrue
    $script:BranchCache.Count | Should -Be 0
  }
  # Not every first line of 7 or more characters is a detached commit ("ref: refs/heads/" is not "ref: re", nor
  # "not-a-commit" "not-a-c"): only what git itself takes as HEAD gives a branch: "ref:", optional
  # spaces, then refs/<something>, or a whole 40- or 64-character hexadecimal commit id (git's validate_headref
  # and parse_loose_ref_contents). Anything else gives '-' and keeps the worktree.
  It 'reads HEAD <Name> as <Want>, marked as a worktree with its main repository' -TestCases @(
    @{ Name = 'ref: refs/heads/ (no name)';       Body = "ref: refs/heads/`n";            Want = '-' }
    @{ Name = 'ref: refs/heads/ and spaces';      Body = "ref: refs/heads/   `n";         Want = '-' }
    @{ Name = 'not-a-commit';                     Body = 'not-a-commit';                  Want = '-' }
    @{ Name = 'six characters';                   Body = 'abc123';                        Want = '-' }
    @{ Name = 'ref: refs/ alone';                 Body = "ref: refs/`n";                  Want = '-' }
    @{ Name = 'ref: outside refs/';               Body = "ref: heads/live-branch`n";      Want = '-' }
    @{ Name = '39 hex characters';                Body = ('d' * 39) + "`n";               Want = '-' }
    @{ Name = '41 hex characters';                Body = ('d' * 41) + "`n";               Want = '-' }
    @{ Name = '40 characters, one not hex';       Body = ('d' * 39) + "g`n";              Want = '-' }
    @{ Name = 'a branch';                         Body = "ref: refs/heads/live-branch`n"; Want = 'live-branch' }
    @{ Name = 'a branch, no space after ref:';    Body = "ref:refs/heads/live-branch`n";  Want = 'live-branch' }
    @{ Name = 'a branch with trailing spaces';    Body = "ref: refs/heads/live-branch  `n"; Want = 'live-branch' }
    @{ Name = 'a ref outside refs/heads/';        Body = "ref: refs/remotes/origin/x`n";  Want = 'refs/remotes/origin/x' }
    @{ Name = 'a SHA-1 commit';                   Body = "d24fceb6a51392390f0e80071af43004405016a1`n"; Want = 'd24fceb' }
    @{ Name = 'a SHA-1 commit in capitals';       Body = "D24FCEB6A51392390F0E80071AF43004405016A1`n"; Want = 'D24FCEB' }
    # checked against git 2.56.1: git's whitespace is ASCII
    # space, tab, newline and carriage return only (its own isspace: not \v, not \f, not U+00A0); the whole file
    # is HEAD, its trailing whitespace dropped and a NUL ending it; the target must pass check_refname_format;
    # a detached id is exactly the repository's hash width (no config here: SHA-1, 40).
    @{ Name = 'a branch ending in U+00A0';        Body = "ref: refs/heads/topic$([char]0xA0)`n"; Want = "topic$([char]0xA0)" }
    @{ Name = 'a branch starting with U+00A0';    Body = "ref: refs/heads/$([char]0xA0)topic`n"; Want = "$([char]0xA0)topic" }
    @{ Name = 'U+00A0 after ref:';                Body = "ref:$([char]0xA0)refs/heads/main`n"; Want = '-' }
    @{ Name = 'a vertical tab after ref:';        Body = "ref:`vrefs/heads/main`n";       Want = '-' }
    @{ Name = 'a form feed after the target';     Body = "ref: refs/heads/main`f";        Want = '-' }
    @{ Name = 'a tab and spaces around the target'; Body = "ref:`t refs/heads/main`t `n";  Want = 'main' }
    @{ Name = 'a CRLF line end';                  Body = "ref: refs/heads/main`r`n";      Want = 'main' }
    @{ Name = 'ref: then a newline, then the target'; Body = "ref:`n refs/heads/main`n";  Want = 'main' }
    @{ Name = 'a second line after the target';   Body = "ref: refs/heads/old`njunk`n";   Want = '-' }
    @{ Name = 'a NUL after the target';           Body = "ref: refs/heads/main$([char]0)junk`n"; Want = 'main' }
    @{ Name = 'a space, then a NUL';              Body = "ref: refs/heads/main $([char]0)junk`n"; Want = '-' }
    @{ Name = 'a control character in the name';  Body = "ref: refs/heads/ma$([char]1)in`n"; Want = '-' }
    @{ Name = 'a byte order mark first';          Body = "$([char]0xFEFF)ref: refs/heads/main`n"; Want = '-' }
    @{ Name = 'refs/heads/foo..bar';              Body = "ref: refs/heads/foo..bar`n";    Want = '-' }
    @{ Name = 'refs/heads/old branch';            Body = "ref: refs/heads/old branch`n";  Want = '-' }
    @{ Name = 'a name ending in .lock';           Body = "ref: refs/heads/x.lock`n";      Want = '-' }
    @{ Name = 'a part starting with .';           Body = "ref: refs/heads/.x`n";          Want = '-' }
    @{ Name = 'a name ending in .';               Body = "ref: refs/heads/x.`n";          Want = '-' }
    @{ Name = 'a doubled /';                      Body = "ref: refs/heads//x`n";          Want = '-' }
    @{ Name = 'a name with @{';                   Body = "ref: refs/heads/a@{b`n";        Want = '-' }
    @{ Name = 'a name with *';                    Body = "ref: refs/heads/a*b`n";         Want = '-' }
    @{ Name = 'a name with ~';                    Body = "ref: refs/heads/a~b`n";         Want = '-' }
    @{ Name = 'a name with ^';                    Body = "ref: refs/heads/a^b`n";         Want = '-' }
    @{ Name = 'a name with :';                    Body = "ref: refs/heads/a:b`n";         Want = '-' }
    @{ Name = 'a name with ?';                    Body = "ref: refs/heads/a?b`n";         Want = '-' }
    @{ Name = 'a name with [';                    Body = "ref: refs/heads/a[b`n";         Want = '-' }
    @{ Name = 'a name with \';                    Body = "ref: refs/heads/a\b`n";         Want = '-' }
    @{ Name = 'a name with DEL';                  Body = "ref: refs/heads/a$([char]0x7F)b`n"; Want = '-' }
    @{ Name = 'a valid name with dots and @';     Body = "ref: refs/heads/v1.2/a.b@c`n";  Want = 'v1.2/a.b@c' }
    @{ Name = 'a one-part ref under refs/';       Body = "ref: refs/x`n";                 Want = 'refs/x' }
    @{ Name = '64 hex characters in a SHA-1 repository'; Body = ('0123abcd' * 8) + "`n"; Want = '-' }
    @{ Name = 'a SHA-1 commit, then a note';      Body = ('d' * 40) + " note`n";          Want = 'ddddddd' }
    @{ Name = 'a SHA-1 commit, then a NUL';       Body = ('d' * 40) + "$([char]0)junk";   Want = 'ddddddd' }
    @{ Name = 'a SHA-1 commit, then a vertical tab'; Body = ('d' * 40) + "`vx`n";         Want = '-' }
  ) {
    [IO.File]::WriteAllText($head, $Body)
    $g = Get-GitInfo $linked
    $g.Branch | Should -BeExactly $Want
    $g.Worktree | Should -BeTrue
    $g.Main | Should -Be (Join-Path $work 'main')
  }
  It 'in a main checkout, a HEAD that is not a ref or a commit id gives -' {
    $plain = Join-Path $work 'plain'; [void][IO.Directory]::CreateDirectory((Join-Path $plain '.git'))
    [IO.File]::WriteAllText((Join-Path $plain '.git/HEAD'), "not-a-commit`n")
    $g = Get-GitInfo $plain
    $g.Branch | Should -Be '-'; $g.Worktree | Should -BeFalse
  }
  # The hash width is the repository's: extensions.objectformat = sha256 (git init --object-format=sha256
  # writes it) in the config of the common directory, which a linked worktree's gitdir names in its commondir
  # file ("../..", as git worktree add writes it). git takes the value only as "sha256", quoted or not.
  It 'in a SHA-256 repository, takes a 64-character id and not a 40-character one, in a linked worktree and a main checkout' {
    [IO.File]::WriteAllText((Join-Path $work 'main/.git/config'), "[core]`n`trepositoryformatversion = 1`n[extensions]`n`tobjectformat = sha256`n")
    [IO.File]::WriteAllText((Join-Path $gitdir 'commondir'), "../..`n")
    [IO.File]::WriteAllText($head, ('0123abcd' * 8) + "`n")
    (Get-GitInfo $linked).Branch | Should -BeExactly '0123abc'
    $script:BranchCache = @{}
    [IO.File]::WriteAllText($head, ('d' * 40) + "`n")
    $g = Get-GitInfo $linked; $g.Branch | Should -Be '-'; $g.Worktree | Should -BeTrue; $g.Main | Should -Be (Join-Path $work 'main')
    $script:BranchCache = @{}
    [IO.File]::WriteAllText($head, "ref: refs/heads/live-branch`n")
    (Get-GitInfo $linked).Branch | Should -Be 'live-branch'
    $plain = Join-Path $work 'plain'; [void][IO.Directory]::CreateDirectory((Join-Path $plain '.git'))
    [IO.File]::WriteAllText((Join-Path $plain '.git/config'), "[Extensions]`n`tObjectFormat = `"sha256`" ; a comment`n")
    [IO.File]::WriteAllText((Join-Path $plain '.git/HEAD'), ('0123abcd' * 8) + "`n")
    (Get-GitInfo $plain).Branch | Should -BeExactly '0123abc'
    $script:BranchCache = @{}
    [IO.File]::WriteAllText((Join-Path $plain '.git/HEAD'), ('d' * 40) + "`n")
    (Get-GitInfo $plain).Branch | Should -Be '-'
  }
  It 'reads a repository as SHA-1 when objectformat is in another section, is not sha256, or the config cannot be read' {
    $plain = Join-Path $work 'plain'; [void][IO.Directory]::CreateDirectory((Join-Path $plain '.git'))
    $cfg = Join-Path $plain '.git/config'; $ph = Join-Path $plain '.git/HEAD'
    [IO.File]::WriteAllText($ph, ('d' * 40) + "`n")
    foreach ($text in "[extensions `"x`"]`n`tobjectformat = sha256`n", "[core]`n`tobjectformat = sha256`n", "[extensions]`n`tobjectformat = sha1`n") {
      [IO.File]::WriteAllText($cfg, $text); $script:BranchCache = @{}
      (Get-GitInfo $plain).Branch | Should -Be 'ddddddd' -Because $text
    }
    if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
    [IO.File]::WriteAllText($cfg, "[extensions]`n`tobjectformat = sha256`n")
    $fs = [IO.File]::Open($cfg, 'Open', 'ReadWrite', 'None')
    try { $script:BranchCache = @{}; $g = Get-GitInfo $plain } finally { $fs.Dispose() }
    $g.Branch | Should -Be 'ddddddd'
  }
  It 'a cached gone row whose HEAD was <Name> takes git''s branch once HEAD is valid, with its log and workspace.yaml unchanged' -TestCases @(
    @{ Name = 'ref: refs/heads/ (no name)'; Body = 'ref: refs/heads/' }
    @{ Name = 'not-a-commit';               Body = 'not-a-commit' }
    # these three must not stay wt:foo..bar, wt:old, wt:bbbbbbb
    @{ Name = 'refs/heads/foo..bar';        Body = 'ref: refs/heads/foo..bar' }
    @{ Name = 'refs/heads/old branch';      Body = 'ref: refs/heads/old branch' }
    @{ Name = 'a target with a second line'; Body = "ref: refs/heads/old`njunk`n" }
    @{ Name = '64 hex in a SHA-1 repository'; Body = 'b' * 64 }
    @{ Name = '40 hex in a SHA-256 repository'; Body = 'b' * 40; Sha256 = $true }
  ) {
    if ($Sha256) {
      [IO.File]::WriteAllText((Join-Path $work 'main/.git/config'), "[extensions]`n`tobjectformat = sha256`n")
      [IO.File]::WriteAllText((Join-Path $gitdir 'commondir'), "../..`n")
    }
    [IO.File]::WriteAllText($head, $Body)
    Update-CopilotCliRoster $none 60000
    $first = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    $first.BRANCH | Should -Be 'wt:recorded-branch'   # git's '-': the branch workspace.yaml recorded
    [IO.File]::WriteAllText($head, "ref: refs/heads/live-branch`n")
    $script:BranchCache = @{}   # what a roster poll does
    Update-CopilotCliRoster $none 60000
    $next = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    $next.BRANCH | Should -Be 'wt:live-branch'
    $script:BranchCache = @{}
    $again = @(Build-Rows | Where-Object { $_.NAME -eq 'cpcli-wt000001' })[0]
    [object]::ReferenceEquals($next, $again) | Should -BeTrue
    $script:BranchCache.Count | Should -Be 0   # settled: git is not asked again
  }
}

# A submodule's .git is a pointer file too ("gitdir: ../.git/modules/<name>", as git submodule add writes it),
# but its gitdir is not under a worktrees folder: it is the submodule's own repository, not a linked worktree.
# git init --ref-format=reftable: .git/HEAD is a stub, and HEAD is a record in one of the tables tables.list names, oldest first.
# The tables' first blocks, as git 2.56.1 wrote them.
Describe 'Get-GitInfo: a reftable repository' {
  BeforeAll {
    $table = @{
      Main     = '52454654010010000000000000000001000000000000000272000061002348454144000f726566732f68656164732f6d61696e0079726566732f68656164732f6d61696e0136d15264690ec699649e677af947c1fe5d78b5a200001c0000330002'
      Topic    = '5245465401001000000000000000000300000000000000037200004f008031726566732f68656164732f746f7069632fc3bc6ec3af0036d15264690ec699649e677af947c1fe5d78b5a200001c0001'
      ToTopic  = '5245465401001000000000000000000400000000000000047200003f0023484541440016726566732f68656164732f746f7069632fc3bc6ec3af00001c0001'
      Later    = '52454654010010000000000000000005000000000000000572000049008001726566732f68656164732f6c617465720036d15264690ec699649e677af947c1fe5d78b5a200001c0001'
      Detached = '5245465401001000000000000000000600000000000000067200003c0021484541440036d15264690ec699649e677af947c1fe5d78b5a200001c0001'
      Sha256   = '524546540200100000000000000000030000000000000003733235367200004c00214845414400c5499f6960dbc88f73dd40d7aacc7e6423132e11934aeee28e637502aea078740000200001'
    }
    # a git folder whose tables are the ones named, oldest first
    function New-Reftable([string]$gitDir, [string[]]$tables) {
      [void][IO.Directory]::CreateDirectory((Join-Path $gitDir 'reftable'))
      [IO.File]::WriteAllText((Join-Path $gitDir 'HEAD'), "ref: refs/heads/.invalid`n")
      foreach ($t in $tables) { [IO.File]::WriteAllBytes((Join-Path $gitDir "reftable/$t.ref"), [byte[]]@(for ($i = 0; $i -lt $table[$t].Length; $i += 2) { [Convert]::ToByte($table[$t].Substring($i, 2), 16) })) }
      [IO.File]::WriteAllText((Join-Path $gitDir 'reftable/tables.list'), (($tables | ForEach-Object { "$_.ref`n" }) -join ''))
    }
  }
  BeforeEach { $script:BranchCache = @{}; $repo = Join-Path $TestDrive ([guid]::NewGuid()); $git = Join-Path $repo '.git' }
  It 'shows the branch of the newest table that says what HEAD is' {
    New-Reftable $git 'Main'
    (Get-GitInfo $repo).Branch | Should -BeExactly 'main'
    $script:BranchCache = @{}
    New-Reftable $git 'Main', 'Topic', 'ToTopic', 'Later'
    (Get-GitInfo $repo).Branch | Should -BeExactly "topic/$([char]0xFC)n$([char]0xEF)"
  }
  It 'shows a detached HEAD''s first 7 characters, in a SHA-1 and a SHA-256 repository' {
    New-Reftable $git 'Main', 'Detached'
    (Get-GitInfo $repo).Branch | Should -BeExactly '36d1526'
    $script:BranchCache = @{}
    New-Reftable $git 'Sha256'
    [IO.File]::WriteAllText((Join-Path $git 'config'), "[extensions]`n`tobjectformat = sha256`n`trefstorage = reftable`n")
    (Get-GitInfo $repo).Branch | Should -BeExactly 'c5499f6'
  }
  It 'reads a linked worktree''s own tables' {
    New-Reftable $git 'Main'
    $linked = Join-Path $repo 'linked'; $gitdir = Join-Path $git 'worktrees/linked'
    New-Reftable $gitdir 'ToTopic'
    [IO.File]::WriteAllText((Join-Path $gitdir 'commondir'), "../..`n")
    [void][IO.Directory]::CreateDirectory($linked); [IO.File]::WriteAllText((Join-Path $linked '.git'), "gitdir: $gitdir`n")
    $g = Get-GitInfo $linked
    $g.Branch | Should -BeExactly "topic/$([char]0xFC)n$([char]0xEF)"; $g.Worktree | Should -BeTrue; $g.Main | Should -Be $repo
  }
  It 'gives - when no table can be read' {
    New-Reftable $git 'Main'; Remove-Item -LiteralPath (Join-Path $git 'reftable/Main.ref')
    (Get-GitInfo $repo).Branch | Should -Be '-'
  }
}

# on a case-sensitive file system /w/App and /w/app are two folders: each its own branch, settings and titles
Describe 'the caches kept by path' {
  It '<Name> tells two folders apart whose names differ only in case, wherever ctop.ps1 starts it' -ForEach @(
    @{ Name = 'BranchCache'; Starts = 2 }, @{ Name = 'CeilingCache'; Starts = 1 }, @{ Name = 'IndexCache'; Starts = 1 }
  ) {
    $set = @($ctopAst.FindAll({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' -and $n.Left.Extent.Text -eq "`$script:$Name" }, $true))
    $set.Count | Should -Be $Starts
    foreach ($a in $set) {
      $cache = & ([scriptblock]::Create($a.Right.Extent.Text))
      $cache['/w/App'] = 'one'; $cache['/w/app'] = 'two'
      $cache['/w/App'] | Should -Be 'one'
    }
  }
}

Describe 'Get-GitInfo: a submodule is not a linked worktree' {
  BeforeEach { $script:BranchCache = @{} }
  It 'reads a submodule''s branch and does not mark it a worktree' {
    $super = Join-Path $TestDrive 'super'; $mod = Join-Path $super '.git/modules/lib'
    [void][IO.Directory]::CreateDirectory($mod); [void][IO.Directory]::CreateDirectory((Join-Path $super 'lib'))
    [IO.File]::WriteAllText((Join-Path $super '.git/HEAD'), "ref: refs/heads/main`n")
    [IO.File]::WriteAllText((Join-Path $mod 'HEAD'), "ref: refs/heads/libmain`n")
    [IO.File]::WriteAllText((Join-Path $super 'lib/.git'), "gitdir: ../.git/modules/lib`n")
    $g = Get-GitInfo (Join-Path $super 'lib')
    $g.Branch | Should -Be 'libmain'
    $g.Worktree | Should -BeFalse
  }
  It 'does not mark a submodule a worktree when its path ends in worktrees/<name>: a linked worktree''s gitdir has a commondir file' {
    $super = Join-Path $TestDrive 'super2'; $mod = Join-Path $super '.git/modules/worktrees/lib'
    [void][IO.Directory]::CreateDirectory($mod); [void][IO.Directory]::CreateDirectory((Join-Path $super 'worktrees/lib'))
    [IO.File]::WriteAllText((Join-Path $mod 'HEAD'), "ref: refs/heads/libmain`n")
    [IO.File]::WriteAllText((Join-Path $super 'worktrees/lib/.git'), "gitdir: ../../.git/modules/worktrees/lib`n")
    (Get-GitInfo (Join-Path $super 'worktrees/lib')).Worktree | Should -BeFalse
  }
}

# A Claude Code session's command can run Copilot CLI (a script with copilot -p in it): that session hangs from it as a
# claude -p run does, and its cost counts in the launcher's total.
Describe 'a Copilot CLI session that a Claude Code session''s command started' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = ''; Worktree = $false; Main = '' } }; Mock Get-WindowWidth { 200 }
    # the launcher: a live Claude Code session with PID 10
    function Launcher([double]$cost = 1.0) {
      [pscustomobject]@{ _SessionId = 'P'; _Gone = $null; _StartedAt = [datetime]'2026-10-31T12:00:00'; STATE = 'idle'; NAME = 'the launcher'; PID = 10; _Parent = $null; _LaunchedBy = $null
                         _Spawner = ''; _Order = 0; _Depth = 0; _Act = [pscustomobject]@{ Cost = $cost; Ctx = '-' }; _AgentCost = 0.0; _AgentN = 0; COST = '$1.00' }
    }
    function Listed { @(Sort-Rows (@(Launcher) + @($script:CopilotCliRows | ForEach-Object { New-CopilotCliRow $_ $false }))) }
    function Launched-By { @(Build-CopilotCliPeek (Listed | Where-Object { $_._SessionId -eq 'seat0001' }) | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.Text } }) -match 'LAUNCHED BY' }
    function Parent-Row { @(Listed | Where-Object { $_._SessionId -eq 'P' })[0] }
    function Add-Events([string[]]$lines) { [IO.File]::AppendAllText((Join-Path $dir 'events.jsonl'), (($lines -join "`n") + "`n")) }
    function End-Run([string[]]$last) { Add-Events ($last + (Ev 'session.shutdown' @{ shutdownType = 'routine' })); Remove-Item (Join-Path $dir 'inuse.77.lock')
      [IO.Directory]::SetLastWriteTimeUtc($dir, [datetime]::UtcNow) }   # (Windows can list a folder's new write time a look late)
  }
  BeforeEach {
    Reset-CopilotCli; $script:SortModes = @('activity'); $script:SortMode = 0
    $env:COPILOT_HOME = $root = Join-Path $TestDrive ([guid]::NewGuid())
    $dir = New-CliSession (Join-Path $root 'session-state') 'seat0001' @((Start-Ev), (Ev 'user.message' @{ content = 'go' }), (Usage 'claude-opus-5-5' 100000 10000)) 77   # $0.40 + $0.20
    $script:LaunchedBy = @{ 77 = @{ SessPid = 10; JobPid = 20; Label = 'bash seat.sh' } }
    Update-CopilotCliRoster $alive 60000
  }
  AfterAll { $env:COPILOT_HOME = $null; $script:CopilotCliRows = @(); $script:LaunchedBy = @{}; $script:Launched = $null; $script:LoggedLaunches = @{}; $script:ReadOnly = $true; $script:ClosedLogPath = $null; $script:HistoryFrom = [datetime]::MaxValue }
  It 'is drawn under that session, and counts in its total' {
    $rows = Listed
    @($rows | ForEach-Object { $_.NAME }) | Should -Be @('the launcher', '  └ cpcli-seat0001')
    $rows[0]._LaunchN, [math]::Round($rows[0]._TreeCost, 4), $rows[0]._LaunchMore | Should -Be @(1, 1.6, '')
    $rows[0]._LaunchedNames | Should -Be 'cpcli-seat0001'
  }
  It 'names the launcher in peek' {
    Launched-By | Should -Be '  LAUNCHED BY  the launcher, from its job (pid 20): bash seat.sh'
  }
  It 'stands on its own where no listed session''s command holds its process' {
    $script:LaunchedBy = @{ 78 = @{ SessPid = 10; JobPid = 20; Label = 'x' } }; @(Listed | ForEach-Object { [string]$_.NAME }) | Should -Contain 'cpcli-seat0001'
    Launched-By | Should -BeNullOrEmpty
  }
  It 'is under it once the command''s shell has ended only where it is a copilot -p run (<Run>)' -ForEach @(@{ Run = $true; Want = '  └ cpcli-seat0001' }, @{ Run = $false; Want = 'cpcli-seat0001' }) {
    $script:LaunchedBy[77].Left = $true
    if ($Run) { Add-Events (Ev 'system.message' @{ content = 'You are running in non-interactive mode' }); Update-CopilotCliRoster $alive 60000 }
    @(Listed | ForEach-Object { [string]$_.NAME }) | Should -Contain $Want
  }
  # the last call is logged about 0.1 s before the end, and ctop looks every 2 s
  It 'counts its last call too, ended sessions hidden or not' {
    $null = Listed; End-Run (Usage 'claude-opus-5-5' 100000 10000); Update-CopilotCliRoster $none 60000
    $p = Sort-Rows @(Launcher); [math]::Round($p._TreeCost, 4), $p._LaunchN | Should -Be @(2.2, 1)
    $rows = Listed; [math]::Round($rows[0]._TreeCost, 4) | Should -Be 2.2; $rows[1].NAME | Should -Be '  └ cpcli-seat0001' -Because 'it keeps its place'
    Launched-By | Should -Be '  LAUNCHED BY  the launcher, from its job (pid 20): bash seat.sh'
  }
  # ctop learns who launched a run from the processes, so one that ended before ctop started was on its own
  It 'is under that session, ended, after ctop is started again (<Case>)' -ForEach @(
    @{ Case = 'seen by the ctop before'; Seen = $true; Want = @('the launcher', '  └ cpcli-seat0001'); Tree = 2.2; N = 1; By = '  LAUNCHED BY  the launcher' }
    @{ Case = 'seen by none'; Seen = $false; Want = @('the launcher', 'cpcli-seat0001'); Tree = 1.0; N = 0 }
    @{ Case = 'seen, then resumed by you'; Seen = $true; Resumed = $true; Want = @('the launcher', 'cpcli-seat0001'); Tree = 1.0; N = 0 }
  ) {
    $script:ClosedLogPath = Join-Path $TestDrive "again-$([guid]::NewGuid()).jsonl"; $script:ReadOnly = $script:RosterUnasked = $false; $script:Departed = @{}; $script:Roster = @(); $All = $false
    if ($Seen) { $null = Listed; Write-Launches }
    End-Run (Usage 'claude-opus-5-5' 100000 10000)
    if ($Resumed) { Add-Events (Ev 'session.resume' @{ resumeTime = (Iso (Get-Date)) }), (Ev 'user.message' @{ content = 'and now?' }), (Usage 'claude-opus-5-5' 100000 10000), (Ev 'session.shutdown' @{ shutdownType = 'routine' }) }
    $log = $script:ClosedLogPath; Reset-CopilotCli; $script:HistoryFrom = [datetime]::MaxValue; $script:ClosedLogPath = $log
    Import-ClosedHistory 60; Update-CopilotCliRoster $none 60000
    foreach ($frame in 1, 2) { $rows = Listed; @($rows | ForEach-Object { $_.NAME }) | Should -Be $Want -Because "frame $frame" }
    [math]::Round($rows[0]._TreeCost, 4), $rows[0]._LaunchN, $rows[0]._LaunchMore | Should -Be @($Tree, $N, ''); Launched-By | Should -Be $By
  }
  # the first looks after the end can find the log held by another program, and with keep 0 no ended session is read for its row
  It 'counts its last call with keep <Keep> too, at the look that can read it' -ForEach @(@{ Keep = 60 }, @{ Keep = 0 }) {
    $null = Listed; End-Run (Usage 'claude-opus-5-5' 100000 10000); $script:KeepMin = $Keep
    $held = [IO.File]::Open((Join-Path $dir 'events.jsonl'), 'Open', 'ReadWrite', 'None')
    try { foreach ($n in 1, 2) { Update-CopilotCliRoster $none 60000 } } finally { $held.Dispose() }
    [math]::Round((Sort-Rows @(Launcher))._TreeCost, 4) | Should -Be 1.6
    Update-CopilotCliRoster $none 60000; [math]::Round((Sort-Rows @(Launcher))._TreeCost, 4) | Should -Be 2.2
    @($script:CopilotCliRows).Count | Should -Be ([int][bool]$Keep) -Because 'it is listed by the keep window alone'
    Mock Update-CopilotCliScan { throw 'read again' }; foreach ($n in 1, 2) { Update-CopilotCliRoster $none 60000 }
    if (-not $Keep) { $script:CopilotCliActs.Count | Should -Be 0 -Because 'it is read to its end once' }
  }
  # the folder is listed, then the process looked for: the last call can come between the two
  It 'counts its last call where that comes while ctop looks (keep <_>)' -ForEach 60, 0 {
    $null = Listed; $script:KeepMin = $_
    Update-CopilotCliRoster { param($id) Add-Events (Usage 'claude-opus-5-5' 100000 10000), (Ev 'session.shutdown' @{ shutdownType = 'routine' }); $null } 60000
    Remove-Item (Join-Path $dir 'inuse.77.lock'); foreach ($n in 1, 2, 3) { Update-CopilotCliRoster $none 60000 }
    [math]::Round((Sort-Rows @(Launcher))._TreeCost, 4) | Should -Be 2.2
  }
  It 'passes over a log that goes while ctop looks' {
    $null = Listed
    { Update-CopilotCliRoster { param($id) Remove-Item (Join-Path $dir 'events.jsonl'); $null } 60000 } | Should -Not -Throw
    [math]::Round((Sort-Rows @(Launcher))._TreeCost, 4) | Should -Be 1.6; @($script:CopilotCliRows).Count | Should -Be 0
  }
  It 'is explained in help within 80 columns' {
    Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 900 }; Mock Write-Frame { $script:Page = @($lines); throw 'help captured' }
    { Show-Help } | Should -Throw 'help captured'
    $page = @($script:Page | ForEach-Object { Strip-Ansi $(if ($_ -is [string]) { $_ } else { $_.Text }) }); $at = [array]::FindIndex([string[]]$page, [Predicate[string]] { $args[0] -match 'drawn under another was launched' })
    $page[$at..($at + 2)] | ForEach-Object { Get-CellWidth $_ | Should -BeLessThan 80 -Because $_ }
    ($page[$at..($at + 2)] -join ' ') -replace '\s+', ' ' | Should -Match 'copilot -p\)\. Peek shows LAUNCHED BY, and on the other LAUNCHED\.'
  }
  It 'does not count what you add when you resume it yourself' {
    $null = Listed; End-Run (Ev 'user.message' @{ content = 'bye' }); Update-CopilotCliRoster $none 60000; $null = Listed
    [IO.File]::WriteAllText((Join-Path $dir 'inuse.88.lock'), '88')
    Add-Events (Ev 'session.resume' @{ resumeTime = (Iso (Get-Date)) }), (Usage 'claude-opus-5-5' 100000 10000)   # (Copilot CLI logs each reopening so)
    Update-CopilotCliRoster $alive 60000; [math]::Round((Parent-Row)._TreeCost, 4) | Should -Be 1.6
    Remove-Item (Join-Path $dir 'inuse.88.lock'); Add-Events (Usage 'claude-opus-5-5' 100000 10000)
    Update-CopilotCliRoster $none 60000; [math]::Round((Parent-Row)._TreeCost, 4) | Should -Be 1.6; (Listed)[1].NAME | Should -Be 'cpcli-seat0001' -Because 'the last run is yours'
  }
  # $0.00 for one on a model with no price would read as if it had cost nothing
  It 'says that the total is a least amount where <Case>' -ForEach @(
    @{ Case = 'no call has a price'; First = @(); Unknown = 1; Tree = 1.0 }
    @{ Case = 'some calls have none'; First = @('claude-opus-5-5'); Unknown = 0; Tree = 1.6 }
    @{ Case = 'Copilot bills the calls'; First = @(); Billed = $true; Unknown = 1; Tree = 1.0 }
  ) {
    $model = if ($Billed) { 'claude-opus-5-5' } else { 'gemini-4-argon' }; $more = if ($Billed) { @{ isByok = $false } } else { @{} }
    $script:CopilotCliScans = @{}; $script:CopilotCliActs = @{}
    [IO.File]::WriteAllText((Join-Path $dir 'events.jsonl'), ((@((Start-Ev), (Ev 'user.message' @{ content = 'go' })) + @($First | ForEach-Object { Usage $_ 100000 10000 }) + (Usage $model 5000 100 0 0 $more)) -join "`n") + "`n")
    Update-CopilotCliRoster $alive 60000
    foreach ($when in 'running', 'ended') {
      $p = Parent-Row; $p._LaunchMore, $p._LaunchUnk, [math]::Round($p._TreeCost, 4) | Should -Be @('+', $Unknown, $Tree) -Because $when
      if ($when -eq 'running') { End-Run (Ev 'user.message' @{ content = 'bye' }); Update-CopilotCliRoster $none 60000 }
    }
  }
}

# Ended sessions are read newest first when the budget allows only one: the folder's own order (alphabetical on
# Windows, the file system's on Linux) must not decide. The newest is named to sort last by name, so on Windows the old sort reads it last every time; on Linux the file system's order varies, and there this test catches that only on some runs.
Describe 'Update-CopilotCliRoster: newest first' {
  BeforeEach {
    Reset-CopilotCli; $script:KeepMin = -1
    $root = Join-Path $TestDrive ([guid]::NewGuid()); $env:COPILOT_HOME = $root
    $st = Join-Path $root 'session-state'
    foreach ($s in @(@{ Id = 'aaaaaaaa-oldest'; Ago = 3 }, @{ Id = 'mmmmmmmm-middle'; Ago = 2 }, @{ Id = 'zzzzzzzz-newest'; Ago = 1 })) {
      $d = New-CliSession $st $s.Id @((Start-Ev), (Ev 'user.message' @{ content = $s.Id }), (Ev 'session.shutdown' @{}))
      [IO.File]::SetLastWriteTimeUtc((Join-Path $d 'events.jsonl'), [datetime]::UtcNow.AddMinutes(-$s.Ago))
    }
  }
  AfterAll { $env:COPILOT_HOME = $null }
  It 'reads the newest ended log first, then the next, when each call has time for one' {
    Update-CopilotCliRoster $none 0
    @($script:CopilotCliRows | ForEach-Object { $_.Id }) | Should -Be @('zzzzzzzz-newest')
    $script:CopilotCliPending | Should -Be 2
    Update-CopilotCliRoster $none 0
    @($script:CopilotCliRows | ForEach-Object { $_.Id }) | Should -Be @('zzzzzzzz-newest', 'mmmmmmmm-middle')
  }
}
