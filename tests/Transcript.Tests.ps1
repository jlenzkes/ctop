# Reading transcripts: JSON string values pulled out by regex must be unescaped, and cached scan state
# from an older scan format is redone.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

# CLAUDE_CONFIG_DIR can be any folder, and [ ] in its name is a pattern to Get-ChildItem -Path
Describe 'a config folder with brackets in its path' {
  It 'gives the sessions their transcripts, and their subagents'' files' {
    $keep = $script:ProjectsDir
    $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive 'work [lab]/projects'
    $dir = Join-Path $ProjectsDir '-w [x]'; $sub = Join-Path $dir 's1/subagents'; [void][IO.Directory]::CreateDirectory($sub)
    [IO.File]::WriteAllText((Join-Path $dir 's1.jsonl'), "{}`n"); [IO.File]::WriteAllText((Join-Path $sub 'agent-a1.jsonl'), "{}`n")
    $script:SidecarCache = @{}; $script:AgentFiles = @{}; $script:RosterAt = Get-Date
    try {
      Update-TranscriptIndex
      (Find-Transcript 's1').Name | Should -Be 's1.jsonl'
      @((Get-AgentFiles $null 's1') | ForEach-Object { $_.Name }) | Should -Be @('agent-a1.jsonl')
    } finally { $script:ProjectsDir = $keep; $script:TranscriptIndex = @{} }
  }
}

# A workflow's subagents have a folder of their own below the session's
Describe 'Get-AgentFiles: a session''s subagents, in all folders below its own' {
  BeforeEach {
    $keep = $script:ProjectsDir; $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive ([guid]::NewGuid()); $script:SidecarCache = @{}; $script:AgentFiles = @{}; $script:RosterAt = Get-Date
    $sub = Join-Path $ProjectsDir '-w/s1/subagents'
    foreach ($n in 'agent-a1', 'workflows/wf_1/agent-b1', 'workflows/wf_2/agent-c1') { $f = Join-Path $sub $n; [void][IO.Directory]::CreateDirectory((Split-Path $f)); [IO.File]::WriteAllText("$f.jsonl", "{}`n"); [IO.File]::WriteAllText("$f.meta.json", '{}') }
    [IO.File]::WriteAllText((Join-Path $sub 'agent-a1.json'), '{}'); [IO.File]::WriteAllText((Join-Path $sub 'journal.jsonl'), "{}`n")
    function Found { @(Get-AgentFiles $null 's1' | ForEach-Object { $_ } | ForEach-Object { $_.Name } | Sort-Object) -join ' ' }
  }
  AfterEach { $script:ProjectsDir = $keep }
  It 'are the transcripts, and no other file there' { Found | Should -Be 'agent-a1.jsonl agent-b1.jsonl agent-c1.jsonl' }
  It 'leave out what is in a folder that cannot be read, and that alone' {
    $shut = Join-Path $sub 'workflows/wf_1'; $win = $IsWindows -or $env:OS -eq 'Windows_NT'
    if ($win) { $null = icacls $shut /deny "$([Security.Principal.WindowsIdentity]::GetCurrent().Name):(RD)" } else { chmod 000 $shut }
    try {
      $open = try { [void][IO.Directory]::GetFiles($shut); $true } catch { $false }
      if ($open) { Set-ItResult -Skipped -Because 'this user can read any folder'; return }
      Found | Should -Be 'agent-a1.jsonl agent-c1.jsonl'
    } finally { if ($win) { $null = icacls $shut /reset } else { chmod 755 $shut } }
  }
}

Describe 'Get-AgentFiles: which folders hold a session''s subagents is looked for again at each roster' {
  It 'finds the first subagent of a session after the clock was set back, too' {
    $keep = $script:ProjectsDir; $script:ProjectsDir = $ProjectsDir = Join-Path $TestDrive 'first/projects'
    $script:SidecarCache = @{}; $script:AgentFiles = @{}; $script:RosterAt = Get-Date
    $sub = Join-Path $ProjectsDir '-w/s1/subagents'; New-Item -ItemType Directory -Force -Path (Join-Path $ProjectsDir '-w') | Out-Null
    try {
      @(Get-AgentFiles $null 's1' | ForEach-Object { $_ }).Count | Should -Be 0
      New-Item -ItemType Directory -Force -Path $sub | Out-Null; [IO.File]::WriteAllText((Join-Path $sub 'agent-a1.jsonl'), "{}`n")
      @(Get-AgentFiles $null 's1' | ForEach-Object { $_ }).Count | Should -Be 0 -Because 'no roster has landed since'
      $script:RosterAt = (Get-Date).AddHours(-1)
      @(Get-AgentFiles $null 's1' | ForEach-Object { $_.Name }) | Should -Be @('agent-a1.jsonl')
    } finally { $script:ProjectsDir = $keep }
  }
}

Describe 'Unescape-Json' {
  It 'turns <Raw> into <Text>' -ForEach @(
    @{ Raw = 'plain text';            Text = 'plain text' }
    @{ Raw = 'a full \"repo\" please'; Text = 'a full "repo" please' }
    @{ Raw = 'line one\nline two';    Text = "line one`nline two" }
    @{ Raw = 'C:\\dev\\src';          Text = 'C:\dev\src' }
    @{ Raw = 'caf\u00e9';             Text = 'café' }
    @{ Raw = 'tab\there';             Text = "tab`there" }
    @{ Raw = '';                      Text = '' }
  ) {
    Unescape-Json $Raw | Should -BeExactly $Text
  }
  It 'returns text that is not a valid JSON string body unchanged' {
    Unescape-Json 'bad \x escape' | Should -BeExactly 'bad \x escape'
  }
}

Describe 'Update-Scan: titles' {
  BeforeAll {
    $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:PriceVer = 2; $script:ScanVer = 2
  }
  It 'reads a first prompt containing quotes as plain text' {
    $f = Join-Path $TestDrive 's1.jsonl'
    $line = @{ type = 'user'; sessionId = 's1'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'user'; content = 'Please turn this one file into a full "repo" by adding a README' } } | ConvertTo-Json -Compress -Depth 5
    Set-Content -LiteralPath $f -Value $line
    $st = Update-Scan (Get-Item -LiteralPath $f) 's1'
    $st.First | Should -BeExactly 'Please turn this one file into a full "repo" by adding a README'
  }
  It 'takes a first prompt in a non-Latin script as the title: <Name>' -ForEach @(
    @{ Name = 'Hebrew';   Text = (-join @(0x05EA, 0x05E7, 0x05DF, 0x0020, 0x05D0, 0x05EA, 0x0020, 0x05D4, 0x05D1, 0x05D3, 0x05D9, 0x05E7, 0x05D5, 0x05EA | ForEach-Object { [char]$_ })) }
    @{ Name = 'Chinese';  Text = (-join @(0x4FEE, 0x590D, 0x6D4B, 0x8BD5, 0x7528, 0x4F8B | ForEach-Object { [char]$_ })) }
    @{ Name = 'Russian';  Text = (-join @(0x0438, 0x0441, 0x043F, 0x0440, 0x0430, 0x0432, 0x044C, 0x0020, 0x0442, 0x0435, 0x0441, 0x0442, 0x044B | ForEach-Object { [char]$_ })) }
  ) {
    $f = Join-Path $TestDrive "nl-$Name.jsonl"
    Set-Content -LiteralPath $f -Encoding utf8 -Value (@{ type = 'user'; sessionId = 'n'; message = @{ role = 'user'; content = $Text } } | ConvertTo-Json -Compress -Depth 5)
    (Update-Scan (Get-Item -LiteralPath $f) "nl-$Name").First | Should -BeExactly $Text
  }
  It 'stamps new scan state with the current scan version' {
    $f = Join-Path $TestDrive 's2.jsonl'
    Set-Content -LiteralPath $f -Value (@{ type = 'user'; sessionId = 's2'; message = @{ role = 'user'; content = 'hello there' } } | ConvertTo-Json -Compress -Depth 5)
    (Update-Scan (Get-Item -LiteralPath $f) 's2').ScanVer | Should -Be $script:ScanVer
  }
}

Describe 'Load-ScanCache: scan format version' {
  BeforeEach {
    $script:ScanCache = @{}; $script:PriceVer = 2; $script:ScanVer = 2; $script:CacheDays = 2
    $script:ScanCachePath = Join-Path $TestDrive "cache-$([guid]::NewGuid()).json"
    $used = (Get-Date).ToUniversalTime().Ticks
    $entry = { param($ver) $e = @{ Path = '/x.jsonl'; Head = 'AAAA'; Used = $used; PriceVer = 2; ToolCounts = @{}; First = 'x' }; if ($null -ne $ver) { $e.ScanVer = $ver }; $e }
    @{ current = (& $entry 2); old = (& $entry 1); none = (& $entry $null) } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:ScanCachePath
  }
  It 'keeps entries of the current scan version and drops older ones (they are rescanned once)' {
    Load-ScanCache
    @($script:ScanCache.Keys | Sort-Object) | Should -Be @('current')
  }
  # State saved at ScanVer 8 was read by different rules (counts rounded on 5.1, a sidechain's compaction, prompt
  # sums held at the largest long), so it is not reused: the transcript is read again once
  It 'reads a transcript again once over state saved at ScanVer 8, then reuses its own' {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    $script:ScanVer = [int]$ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:ScanVer' }, $true).Right.Extent.Text
    $script:ScanVerified = @{}
    $f = Join-Path $TestDrive "r6a-$([guid]::NewGuid().ToString('N')).jsonl"
    # a call, then a sidechain's compaction: the ScanVer 8 state below marks the main session's cache cold from it
    [IO.File]::WriteAllText($f, '{"type":"assistant","timestamp":"2026-11-13T12:00:00.000Z","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{"input_tokens":3,"cache_creation_input_tokens":200,"cache_read_input_tokens":1000,"cache_creation":{"ephemeral_1h_input_tokens":200,"ephemeral_5m_input_tokens":0},"output_tokens":5}}}' + "`n" +
                                '{"isSidechain":true,"type":"system","subtype":"compact_boundary","compactMetadata":{"trigger":"auto","preTokens":150000},"timestamp":"2026-11-13T12:05:00.000Z"}' + "`n")
    $fi = Get-Item -LiteralPath $f
    $old = @{ Path = $fi.FullName; Head = (Get-HeadPrint $fi.FullName); Used = (Get-Date).ToUniversalTime().Ticks; PriceVer = 2; ScanVer = 8; Reader = (Get-EntryReader)
              Offset = $fi.Length; Write = $fi.LastWriteTimeUtc.Ticks; ToolCounts = @{}; Turns = 0; Compacts = 1; Cost = 0.0; CacheAnchor = '2026-11-13T12:00:00.000Z'
              CacheAnchorId = 'msg_1'; CacheTtl = '1h'; RecacheTok = 1203; CacheCompactAt = '2026-11-13T12:05:00.000Z'; CacheReqAt = '' }
    @{ k = $old } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:ScanCachePath
    Load-ScanCache
    $st = Update-Scan $fi 'k'
    $st.CacheCompactAt | Should -Be '' -Because 'the saved state is dropped and the file read again'
    $st.ScanVer | Should -Be $script:ScanVer
    $script:ScanCache | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath $script:ScanCachePath   # as Save-ScanCache writes it
    $script:ScanCache = @{}; $script:ScanVerified = @{}
    Load-ScanCache
    $script:ScanCache.ContainsKey('k') | Should -BeTrue -Because 'what this build saved is reused'
    $script:ScanCache.k.CacheCompactAt | Should -Be ''
  }
}

Describe 'ConvertTo-Hashtable (Windows PowerShell 5.1 has no ConvertFrom-Json -AsHashtable)' {
  It 'turns parsed JSON objects into hashtables, nested ones too, and keeps arrays and values' {
    $j = '{"a":{"Path":"/x","Used":5,"ToolCounts":{"Bash":2}},"b":{"List":[1,2],"Empty":{}}}' | ConvertFrom-Json
    $h = ConvertTo-Hashtable $j
    $h | Should -BeOfType [hashtable]
    $h.a | Should -BeOfType [hashtable]
    $h.a.Path | Should -Be '/x'
    $h.a.Used | Should -Be 5
    $h.a.ToolCounts | Should -BeOfType [hashtable]
    $h.a.ToolCounts.Bash | Should -Be 2
    @($h.b.List) | Should -Be @(1, 2)
    $h.b.Empty | Should -BeOfType [hashtable]
  }
  It 'gives a list for a list, and a value for a value' { , (ConvertTo-Hashtable @(1, 'x')) | Should -BeOfType [array]; ConvertTo-Hashtable 'x' | Should -BeExactly 'x'; ConvertTo-Hashtable $null | Should -BeNullOrEmpty }
  It 'keeps lists of each kind as they are: <Json>' -ForEach @(@{ Json = '{"l":[]}' }, @{ Json = '{"l":["one"]}' }, @{ Json = '{"l":[[1,2],[3]]}' }, @{ Json = '{"l":[null,1,"x",{"a":[{"b":null}]},[],[[]]]}' }) {
    $h = ConvertTo-Hashtable ($Json | ConvertFrom-Json); , $h.l | Should -BeOfType [array]; $h | ConvertTo-Json -Compress -Depth 9 | Should -BeExactly $Json
  }
  # The saved scans hold tens of thousands of strings and numbers: a call for each was 13 s of a start on Windows PowerShell 5.1
  It 'costs less than a call for each plain value would' {
    $o = [pscustomobject]@{ l = [object[]](1..20000 | ForEach-Object { "$_" }) }; function One($x) { if ($x -is [hashtable]) { 1 }; if ($x -is [array]) { 2 }; return $x }
    $its = (1..3 | ForEach-Object { (Measure-Command { ConvertTo-Hashtable $o }).TotalMilliseconds } | Measure-Object -Minimum).Minimum
    $calls = (1..3 | ForEach-Object { (Measure-Command { foreach ($x in $o.l) { One $x } }).TotalMilliseconds } | Measure-Object -Minimum).Minimum
    $its | Should -BeLessThan ($calls / 2)
  }
}

Describe 'Update-Scan: what counts as a human prompt' {
  BeforeAll { $script:ScanVerified = @{}; $script:PriceVer = 2; $script:ScanVer = 2 }
  BeforeEach { $script:ScanCache = @{} }
  It 'counts a prompt that mentions tool_result as a turn, with its start and title' {
    $f = Join-Path $TestDrive 'p1.jsonl'
    Set-Content -LiteralPath $f -Value (@{ type = 'user'; sessionId = 'p1'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'user'; content = 'explain the tool_result field' } } | ConvertTo-Json -Compress -Depth 5)
    $st = Update-Scan (Get-Item -LiteralPath $f) 'p1'
    $st.Turns | Should -Be 1
    $st.TurnStart | Should -Not -BeNullOrEmpty
    $st.First | Should -Be 'explain the tool_result field'
  }
  It 'does not take a prompt that starts with a tag (a slash command, a notification) as the title' {
    $f = Join-Path $TestDrive 'p3.jsonl'
    Set-Content -LiteralPath $f -Value @(
      (@{ type = 'user'; sessionId = 'p3'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'user'; content = '<command-name>/model</command-name> <command-args>opus</command-args>' } } | ConvertTo-Json -Compress -Depth 5)
      (@{ type = 'user'; sessionId = 'p3'; timestamp = '2026-10-31T05:20:00Z'; message = @{ role = 'user'; content = 'list the files please' } } | ConvertTo-Json -Compress -Depth 5)
    )
    $st = Update-Scan (Get-Item -LiteralPath $f) 'p3'
    $st.First | Should -Be 'list the files please'
    $st.Turns | Should -Be 2
  }
  # Claude Code also writes user entries the user did not type. On one machine three quarters of what TURNS counted
  # was such entries (27,000 of 37,186), most of them notifications.
  It 'counts <Name> as <Want> turn(s), and restarts the turn clock on it (<Reader> reader)' -ForEach @(
    foreach ($reader in 'rx', 'cs') {
      @{ Reader = $reader; Want = 1; Name = 'a typed prompt'; Content = '"list the files"' }
      @{ Reader = $reader; Want = 1; Name = 'a typed prompt in a content block'; Content = '[{"type":"text","text":"list the files"}]' }
      @{ Reader = $reader; Want = 1; Name = 'an image alone'; Content = '[{"type":"image","source":{"type":"base64","data":"AA=="}}]' }
      @{ Reader = $reader; Want = 1; Name = 'a slash command'; Content = '"<command-name>/model</command-name>\n<command-args>opus</command-args>"' }
      @{ Reader = $reader; Want = 1; Name = 'a prompt that quotes a notification'; Content = '"what does <task-notification> mean?"' }
      @{ Reader = $reader; Want = 1; Name = 'an interruption with a prompt after it'; Content = '[{"type":"text","text":"[Request interrupted by user]\n"},{"type":"text","text":"what are you doing?"}]' }
      @{ Reader = $reader; Want = 1; Name = 'an entry whose isMeta is false'; Content = '"list the files"'; Extra = ',"isMeta":false' }
      @{ Reader = $reader; Want = 0; Name = 'a meta entry'; Content = '"Another Claude session sent a message"'; Extra = ',"isMeta":true' }
      @{ Reader = $reader; Want = 1; Name = 'a pasted notification with a question after it'; Content = '"<task-notification>\n<task-id>b1</task-id>\n</task-notification>\nwhat is this?"' }
      @{ Reader = $reader; Want = 1; Name = 'pasted command output with a question after it'; Content = '"<local-command-stdout>Set model to opus</local-command-stdout> why?"' }
      @{ Reader = $reader; Want = 1; Name = 'a pasted notification with a question that ends in another tag'; Content = '"<task-notification>\n<task-id>b1</task-id>\n</task-notification>\nwhat is <b>this</b>"' }
      @{ Reader = $reader; Want = 1; Name = 'a pasted notification with a question that ends in the same tag'; Content = '"<task-notification>\n<task-id>b1</task-id>\n</task-notification>\nwhat is </task-notification>"' }
      @{ Reader = $reader; Want = 0; Name = 'a task notification'; Content = '"<task-notification>\n<task-id>b1</task-id>\n</task-notification>"' }
      @{ Reader = $reader; Want = 0; Name = 'a slash command''s output'; Content = '"<local-command-stdout>Set model to opus</local-command-stdout>"' }
      @{ Reader = $reader; Want = 0; Name = 'a ! command''s output'; Content = '"<bash-stdout>a b c</bash-stdout><bash-stderr></bash-stderr>"' }
      @{ Reader = $reader; Want = 0; Name = 'an interruption'; Content = '[{"type":"text","text":"[Request interrupted by user]"}]' }
      @{ Reader = $reader; Want = 0; Name = 'an interrupted tool'; Content = '[{"type":"text","text":"[Request interrupted by user for tool use]"}]' }
    }
  ) {
    $keep = Get-EntryReader
    try {
      $script:EntryReader = $Reader
      if ($Reader -eq 'cs' -and $keep -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
      $f = Join-Path $TestDrive "c-$([guid]::NewGuid().ToString('N')).jsonl"
      [IO.File]::WriteAllText($f, '{"type":"user","message":{"role":"user","content":' + $Content + '},"timestamp":"2026-10-31T05:19:00Z"' + $Extra + "}`n")
      $st = Update-Scan (Get-Item -LiteralPath $f) 'c'
      $st.Turns | Should -Be $Want
      # a session woken by a notification works from then on: its TURN is not measured from the last typed prompt
      $st.TurnStart | Should -Be ([datetime]'2026-10-31T05:19:00Z')
    } finally { $script:EntryReader = $keep }
  }
  It 'does not count a tool result as a turn' {
    $f = Join-Path $TestDrive 'p2.jsonl'
    $lines = @(
      (@{ type = 'user'; sessionId = 'p2'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'user'; content = 'list the files' } } | ConvertTo-Json -Compress -Depth 5)
      (@{ type = 'user'; sessionId = 'p2'; timestamp = '2026-10-31T05:19:05Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 't1'; content = 'a b c' }) } } | ConvertTo-Json -Compress -Depth 6)
    )
    Set-Content -LiteralPath $f -Value $lines
    (Update-Scan (Get-Item -LiteralPath $f) 'p2').Turns | Should -Be 1
  }
  # What Claude Code writes in the middle of a turn (seen in real transcripts, 23 Dec 2026): TURN goes on from its start
  It 'counts <Name> as <Want> turn(s), and leaves the turn clock where it was (<Reader> reader)' -ForEach @(
    foreach ($reader in 'rx', 'cs') {
      @{ Reader = $reader; Want = 0; Name = 'the text of a skill Claude loads'
         Line = '{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Base directory for this skill: C:\\x"}]},"isMeta":true,"sourceToolUseID":"toolu_1","timestamp":"2026-10-31T05:30:00Z"}' }
      @{ Reader = $reader; Want = 0; Name = 'a stop hook''s feedback'
         Line = '{"type":"user","message":{"role":"user","content":"Stop hook feedback:\n[x.py]: go on"},"isMeta":true,"timestamp":"2026-10-31T05:30:00Z"}' }
      @{ Reader = $reader; Want = 0; Name = 'a goal''s check-in'
         Line = '{"type":"user","message":{"role":"user","content":"Goal check-in: the tests pass. Not met yet: go on"},"isMeta":true,"timestamp":"2026-10-31T05:30:00Z"}' }
      @{ Reader = $reader; Want = 1; Name = 'a prompt typed while Claude works'
         Line = '{"attachment":{"type":"queued_command","prompt":[{"type":"text","text":"and the \"tests\" too"}],"commandMode":"prompt","origin":{"kind":"human"},"humanTurn":true},"type":"attachment","timestamp":"2026-10-31T05:30:00Z"}' }
      @{ Reader = $reader; Want = 0; Name = 'another session''s message that comes while Claude works'
         Line = '{"attachment":{"type":"queued_command","prompt":"hello","commandMode":"prompt","origin":{"kind":"peer"},"isMeta":true},"type":"attachment","timestamp":"2026-10-31T05:30:00Z"}' }
      @{ Reader = $reader; Want = 0; Name = 'a notification that comes while Claude works'
         Line = '{"attachment":{"type":"queued_command","prompt":"<task-notification>\"origin\":{\"kind\":\"human\"}</task-notification>","commandMode":"task-notification","origin":{"kind":"task-notification"}},"type":"attachment","timestamp":"2026-10-31T05:30:00Z"}' }
      @{ Reader = $reader; Want = 0; Name = 'a tool call whose input looks like a queued prompt'
         Line = '{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"t","name":"X","input":{"attachment":{"type":"queued_command","origin":{"kind":"human"}}}}]},"timestamp":"2026-10-31T05:30:00Z"}' }
    }
  ) {
    $keep = Get-EntryReader
    try {
      $script:EntryReader = $Reader
      if ($Reader -eq 'cs' -and $keep -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
      $f = Join-Path $TestDrive "m-$([guid]::NewGuid().ToString('N')).jsonl"
      [IO.File]::WriteAllText($f, '{"type":"user","message":{"role":"user","content":"list the files"},"timestamp":"2026-10-31T05:19:00Z"}' + "`n" + $Line + "`n")
      $st = Update-Scan (Get-Item -LiteralPath $f) 'm'
      $st.Turns | Should -Be (1 + $Want)
      $st.TurnStart | Should -Be ([datetime]'2026-10-31T05:19:00Z')
    } finally { $script:EntryReader = $keep }
  }
}

Describe 'Update-Scan: a forked subagent' {
  # its prompt comes in one entry with the result of the call that forked it (seen in a real transcript, 23 Dec 2026)
  It 'starts its turn at its first entry, and not again at a later tool result (<Reader> reader)' -ForEach @(@{ Reader = 'rx' }, @{ Reader = 'cs' }) {
    $keep = Get-EntryReader
    try {
      $script:EntryReader = $Reader
      if ($Reader -eq 'cs' -and $keep -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
      $script:ScanVerified = @{}; $script:PriceVer = 2; $script:ScanVer = 2; $script:ScanCache = @{}
      $dir = Join-Path $TestDrive "$([guid]::NewGuid().ToString('N'))/subagents"; New-Item -ItemType Directory -Force -Path $dir | Out-Null
      $f = Join-Path $dir 'agent-k.jsonl'; $main = Join-Path (Split-Path $dir) 'k.jsonl'
      $entry = { param($id, $more, $at) '{"isSidechain":true,"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"' + $id + '","content":"ok"}' + $more + ']},"timestamp":"2026-10-31T' + $at + 'Z"}' }
      [IO.File]::WriteAllText($f, (& $entry 't1' ',{"type":"text","text":"build it"}' '05:19:00') + "`n" + (& $entry 't2' '' '05:30:00') + "`n")
      (Update-Scan (Get-Item -LiteralPath $f) 'sub:k').TurnStart | Should -Be ([datetime]'2026-10-31T05:19:00Z')
      Copy-Item -LiteralPath $f -Destination $main   # a session's own transcript: a result starts no turn
      (Update-Scan (Get-Item -LiteralPath $main) 'k').TurnStart | Should -BeNullOrEmpty
    } finally { $script:EntryReader = $keep }
  }
}

Describe 'Update-Scan: a transcript that is replaced, cut, or moves' {
  BeforeAll {
    $script:PriceVer = 2; $script:ScanVer = 2
    function Prompt([string]$text, [string]$ts = '2026-10-31T05:19:00Z') {
      @{ type = 'user'; sessionId = 's'; timestamp = $ts; message = @{ role = 'user'; content = $text } } | ConvertTo-Json -Compress -Depth 5
    }
    function Write-Lines([string]$path, [string[]]$lines, [datetime]$when) {
      [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"))
      [IO.File]::SetLastWriteTimeUtc($path, $when)
    }
  }
  BeforeEach { $script:ScanCache = @{}; $script:ScanVerified = @{} }

  It 'rescans a file replaced by one of the same length' {
    $f = Join-Path $TestDrive 'eq.jsonl'
    Write-Lines $f @(Prompt 'first prompt alpha') ([datetime]::UtcNow.AddMinutes(-2))
    (Update-Scan (Get-Item -LiteralPath $f) 'eq').First | Should -Be 'first prompt alpha'
    Write-Lines $f @(Prompt 'secnd prompt betaa') ([datetime]::UtcNow)   # same length, rewritten
    (Get-Item -LiteralPath $f).Length | Should -Be ([Text.Encoding]::UTF8.GetByteCount((Prompt 'first prompt alpha')) + 1)
    (Update-Scan (Get-Item -LiteralPath $f) 'eq').First | Should -Be 'secnd prompt betaa'
  }
  It 'rescans a file replaced by a longer one with a different start' {
    $f = Join-Path $TestDrive 'gt.jsonl'
    Write-Lines $f @(Prompt 'first prompt alpha') ([datetime]::UtcNow.AddMinutes(-2))
    Update-Scan (Get-Item -LiteralPath $f) 'gt' | Out-Null
    Write-Lines $f @((Prompt 'another opening' '2026-10-31T06:00:00Z'), (Prompt 'and more text here' '2026-10-31T06:01:00Z')) ([datetime]::UtcNow)
    $st = Update-Scan (Get-Item -LiteralPath $f) 'gt'
    $st.First | Should -Be 'another opening'
    $st.Turns | Should -Be 2
  }
  It 'rescans a longer file that replaced one first seen empty' {
    $f = Join-Path $TestDrive 'empty.jsonl'
    [IO.File]::WriteAllText($f, '')
    (Update-Scan (Get-Item -LiteralPath $f) 'empty').Turns | Should -Be 0
    Write-Lines $f @(Prompt 'first prompt alpha') ([datetime]::UtcNow.AddMinutes(-2))
    (Update-Scan (Get-Item -LiteralPath $f) 'empty').First | Should -Be 'first prompt alpha'
    Write-Lines $f @((Prompt 'another opening' '2026-10-31T06:00:00Z'), (Prompt 'and more text here' '2026-10-31T06:01:00Z')) ([datetime]::UtcNow)
    $st = Update-Scan (Get-Item -LiteralPath $f) 'empty'
    $st.First | Should -Be 'another opening'; $st.Turns | Should -Be 2
  }
  It 'keeps counting an appended file without rescanning it' {
    $f = Join-Path $TestDrive 'ap.jsonl'
    Write-Lines $f @(Prompt 'first message') ([datetime]::UtcNow.AddMinutes(-2))   # under 256 bytes: a short head
    $st1 = Update-Scan (Get-Item -LiteralPath $f) 'ap'
    [IO.File]::AppendAllText($f, (Prompt 'second message' '2026-10-31T05:20:00Z') + "`n")
    $st = Update-Scan (Get-Item -LiteralPath $f) 'ap'
    [object]::ReferenceEquals($st1, $st) | Should -BeTrue -Because 'an append continues the scan, it does not start over'
    $st.Turns | Should -Be 2
    $st.First | Should -Be 'first message'
  }
  It 'tells heads apart that differ only in letter case once encoded (Base64 is case-sensitive)' {
    $a = Join-Path $TestDrive 'ha.bin'; $z = Join-Path $TestDrive 'hz.bin'
    [IO.File]::WriteAllBytes($a, [Text.Encoding]::ASCII.GetBytes('ab@'))   # YWJA
    [IO.File]::WriteAllBytes($z, [Text.Encoding]::ASCII.GetBytes('abZ'))   # YWJa
    Get-HeadPrint $a | Should -BeExactly 'YWJA'
    Test-SameHead $z 'YWJA' | Should -BeFalse
    Test-SameHead $a 'YWJA' | Should -BeTrue
  }
  It 'rescans a grown file whose start changed only where the head print differs in case' {
    $f = Join-Path $TestDrive 'case.jsonl'
    # put an @ where its Base64 group differs from Z's only in the letter case of one character
    $pad = ''; while ((Prompt "$pad@ mark").IndexOf('@') % 3 -ne 2) { $pad += 'x' }
    Write-Lines $f @(Prompt "$pad@ mark") ([datetime]::UtcNow.AddMinutes(-2))
    (Update-Scan (Get-Item -LiteralPath $f) 'case').First | Should -Be "$pad@ mark"
    Write-Lines $f @((Prompt "${pad}Z mark"), (Prompt 'a second turn' '2026-10-31T05:20:00Z')) ([datetime]::UtcNow)
    $st = Update-Scan (Get-Item -LiteralPath $f) 'case'
    $st.First | Should -Be "${pad}Z mark"
    $st.Turns | Should -Be 2
  }
  It 'rescans a truncated file' {
    $f = Join-Path $TestDrive 'tr.jsonl'
    Write-Lines $f @((Prompt 'one'), (Prompt 'two')) ([datetime]::UtcNow.AddMinutes(-2))
    (Update-Scan (Get-Item -LiteralPath $f) 'tr').Turns | Should -Be 2
    Write-Lines $f @(Prompt 'one') ([datetime]::UtcNow)
    (Update-Scan (Get-Item -LiteralPath $f) 'tr').Turns | Should -Be 1
  }
  It 'starts over when the session''s transcript is now a different file' {
    $a = Join-Path $TestDrive 'mv-a.jsonl'; $b = Join-Path $TestDrive 'mv-b.jsonl'
    Write-Lines $a @(Prompt 'in the first directory') ([datetime]::UtcNow.AddMinutes(-2))
    Write-Lines $b @((Prompt 'in the second directory'), (Prompt 'still here')) ([datetime]::UtcNow)
    Update-Scan (Get-Item -LiteralPath $a) 'mv' | Out-Null
    $st = Update-Scan (Get-Item -LiteralPath $b) 'mv'
    $st.Path | Should -Be (Get-Item -LiteralPath $b).FullName
    $st.First | Should -Be 'in the second directory'
    $st.Turns | Should -Be 2
  }
  It 'does not read an unchanged file again' {
    $f = Join-Path $TestDrive 'un.jsonl'
    Write-Lines $f @(Prompt 'still the same') ([datetime]::UtcNow.AddMinutes(-2))
    $st1 = Update-Scan (Get-Item -LiteralPath $f) 'un'
    $off = $st1.Offset
    $st2 = Update-Scan (Get-Item -LiteralPath $f) 'un'
    [object]::ReferenceEquals($st1, $st2) | Should -BeTrue
    $st2.Offset | Should -Be $off
  }
}

Describe 'Get-LastAction: its tail cache' {
  BeforeAll {
    $script:PriceVer = 2; $script:ScanVer = 2
    function Reply([string]$text) {
      @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'
         message = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'text'; text = $text }) } } | ConvertTo-Json -Compress -Depth 6
    }
  }
  BeforeEach { $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{} }
  It 'does not cut a character in half when it shortens LAST ACTION: <Name>' -ForEach @(
    @{ Name = 'a reply cut at 120';            Block = @{ type = 'text'; text = ('a' * 119) + [char]::ConvertFromUtf32(0x1F600) + 'tail' } }
    @{ Name = 'a command cut at 119';          Block = @{ type = 'tool_use'; id = 't1'; name = 'Bash'; input = @{ command = ('x' * 118) + [char]::ConvertFromUtf32(0x1F600) + ('y' * 20) } } }
    @{ Name = 'a path keeping its last 119';   Block = @{ type = 'tool_use'; id = 't2'; name = 'Read'; input = @{ file_path = '/' + ('x' * 10) + [char]::ConvertFromUtf32(0x1F600) + ('y' * 118) } } }
    @{ Name = 'a handback cut at 129';         Block = @{ type = 'tool_use'; id = 't3'; name = 'SubagentHandback'; input = @{ message = ('h' * 118) + [char]::ConvertFromUtf32(0x1F600) + ('z' * 20) } } }
  ) {
    $f = Join-Path $TestDrive "cut-$([guid]::NewGuid()).jsonl"
    $line = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'
               message = @{ role = 'assistant'; model = 'm'; content = @($Block) } } | ConvertTo-Json -Compress -Depth 8
    [IO.File]::WriteAllText($f, $line + "`n")
    $last = (Get-LastAction (Get-Item -LiteralPath $f) ([guid]::NewGuid().ToString())).Last
    $last | Should -Not -Be '-'
    $lone = $false
    for ($i = 0; $i -lt $last.Length; $i++) {
      if ([char]::IsHighSurrogate($last[$i])) { if ($i + 1 -ge $last.Length -or -not [char]::IsLowSurrogate($last[$i + 1])) { $lone = $true }; $i++ }
      elseif ([char]::IsLowSurrogate($last[$i])) { $lone = $true }
    }
    $lone | Should -BeFalse -Because "[$last]"
  }
  It 'reads the new transcript when a session''s transcript is another file of the same size and time' {
    $when = [datetime]::UtcNow.AddMinutes(-1)
    $a = Join-Path $TestDrive 'a.jsonl'; $b = Join-Path $TestDrive 'b.jsonl'
    [IO.File]::WriteAllText($a, (Reply 'alpha final') + "`n"); [IO.File]::SetLastWriteTimeUtc($a, $when)
    [IO.File]::WriteAllText($b, (Reply 'bravo final') + "`n"); [IO.File]::SetLastWriteTimeUtc($b, $when)
    (Get-LastAction (Get-Item -LiteralPath $a) 's').Last | Should -Be 'text: alpha final'
    (Get-LastAction (Get-Item -LiteralPath $b) 's').Last | Should -Be 'text: bravo final'
  }
}

Describe 'transcript identity is case-sensitive where the filesystem is' {
  BeforeDiscovery {
    # a case-sensitive filesystem holds a.x and A.x as two files (Linux); Windows and macOS by default do not
    $probe = Join-Path ([IO.Path]::GetTempPath()) "ctop-case-$PID"
    New-Item -ItemType Directory -Force -Path $probe | Out-Null
    [IO.File]::WriteAllText((Join-Path $probe 'a.x'), '1')
    $script:caseInsensitive = Test-Path -LiteralPath (Join-Path $probe 'A.x')
    Remove-Item -LiteralPath $probe -Recurse -Force
  }
  BeforeAll {
    $script:PriceVer = 2; $script:ScanVer = 2
    function Reply([string]$text) {
      @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'
         message = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'text'; text = $text }) } } | ConvertTo-Json -Compress -Depth 6
    }
    function Prompt([string]$text) { @{ type = 'user'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'user'; content = $text } } | ConvertTo-Json -Compress -Depth 5 }
  }
  BeforeEach { $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{} }
  It 'reads A.jsonl after a.jsonl of the same size and time as another file' -Skip:$script:caseInsensitive {
    $when = [datetime]::UtcNow.AddMinutes(-1)
    $lo = Join-Path $TestDrive 'c.jsonl'; $up = Join-Path $TestDrive 'C.jsonl'
    [IO.File]::WriteAllText($lo, (Reply 'alpha final') + "`n"); [IO.File]::SetLastWriteTimeUtc($lo, $when)
    [IO.File]::WriteAllText($up, (Reply 'bravo final') + "`n"); [IO.File]::SetLastWriteTimeUtc($up, $when)
    (Get-LastAction (Get-Item -LiteralPath $lo) 'k').Last | Should -Be 'text: alpha final'
    (Get-LastAction (Get-Item -LiteralPath $up) 'k').Last | Should -Be 'text: bravo final'
  }
  It 'starts the scan over when the transcript becomes a file whose name differs only in case' -Skip:$script:caseInsensitive {
    $lo = Join-Path $TestDrive 'd.jsonl'; $up = Join-Path $TestDrive 'D.jsonl'
    [IO.File]::WriteAllText($lo, (Prompt 'first prompt alpha') + "`n")
    [IO.File]::WriteAllText($up, (Prompt 'first prompt bravo') + "`n")
    (Update-Scan (Get-Item -LiteralPath $lo) 'k').First | Should -Be 'first prompt alpha'
    $st = Update-Scan (Get-Item -LiteralPath $up) 'k'
    $st.First | Should -Be 'first prompt bravo'
    $st.Path | Should -BeExactly $up
  }
}

Describe 'Get-LastAction: a question for you (AskUserQuestion)' {
  # The question's shape is the tool's own input schema: questions[] of question, header, options[] of
  # label/description, multiSelect. It is answered by a newer tool result for its call id (the API requires
  # that link), or by a newer prompt; a result for another call in the same reply does not answer it.
  BeforeAll {
    $script:PriceVer = 2; $script:ScanVer = 2
    $ask = @{ type = 'tool_use'; id = 'toolu_q1'; name = 'AskUserQuestion'; input = @{ questions = @(
      @{ question = 'Which database should the tests use?'; header = 'Test DB'; multiSelect = $false
         options = @(@{ label = 'SQLite (Recommended)'; description = 'In memory, no setup' }, @{ label = 'Postgres'; description = 'Matches production' }) }
      @{ question = 'Which suites should run?'; header = 'Suites'; multiSelect = $true
         options = @(@{ label = 'unit'; description = 'fast' }, @{ label = 'integration'; description = 'needs tmux' }) }
    ) } }
    function Line($o) { $o | ConvertTo-Json -Compress -Depth 12 }
    function Write-T([string]$name, [object[]]$objs) {
      $f = Join-Path $TestDrive "$name.jsonl"
      [IO.File]::WriteAllLines($f, [string[]]@($objs | ForEach-Object { Line $_ }))
      Get-Item -LiteralPath $f
    }
    $asked = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'assistant'; model = 'm'; content = @($ask) } }
  }
  BeforeEach { $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{} }
  It 'shows the waiting question in LAST ACTION and keeps every question with its choices' {
    $a = Get-LastAction (Write-T 'pending' @($asked)) 'q1'
    $a.Last | Should -Be 'asks: Which database should the tests use? (+1 more)'
    @($a.Questions).Count | Should -Be 2
    $a.Questions[0].Text | Should -Be 'Which database should the tests use?'
    $a.Questions[0].Header | Should -Be 'Test DB'
    @($a.Questions[0].Options) | Should -Be @('SQLite (Recommended): In memory, no setup', 'Postgres: Matches production')
    $a.Questions[1].Multi | Should -BeTrue
  }
  It 'no longer shows it as waiting once a newer entry answers it' {
    $answer = @{ type = 'user'; sessionId = 's'; timestamp = '2026-10-31T05:20:00Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 'toolu_q1'; content = 'answered' }) } }
    $a = Get-LastAction (Write-T 'answered' @($asked, $answer)) 'q2'
    $a.Last | Should -Match '^asked: Which database'
    @($a.Questions).Count | Should -Be 0
  }
  It 'keeps waiting when another call made alongside the question gets its result first' {
    # one reply, two tool calls: the question and a Read. The Read's result comes in; the question is unanswered.
    $two = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'assistant'; model = 'm'
              content = @($ask, @{ type = 'tool_use'; id = 'toolu_read1'; name = 'Read'; input = @{ file_path = '/x' } }) } }
    $readDone = @{ type = 'user'; sessionId = 's'; timestamp = '2026-10-31T05:19:01Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 'toolu_read1'; content = 'file text' }) } }
    $a = Get-LastAction (Write-T 'parallel' @($two, $readDone)) 'q4'
    $a.Last | Should -Match '^asks: Which database'
    @($a.Questions).Count | Should -Be 2
    $a.State | Should -Be 'working' -Because 'the same as when the question is the newest entry'
  }
  It 'keeps waiting when the question and another call are separate lines of one reply, and only the other is answered' {
    # Claude Code writes each block of a reply as its own line, all with the reply's message id
    $askLine = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ id = 'msg_split'; role = 'assistant'; model = 'm'; content = @($ask) } }
    $readLine = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ id = 'msg_split'; role = 'assistant'; model = 'm'
                   content = @(@{ type = 'tool_use'; id = 'toolu_read2'; name = 'Read'; input = @{ file_path = '/x' } }) } }
    $readDone = @{ type = 'user'; sessionId = 's'; timestamp = '2026-10-31T05:19:01Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 'toolu_read2'; content = 'file text' }) } }
    $a = Get-LastAction (Write-T 'split' @($askLine, $readLine, $readDone)) 'q6'
    $a.Last | Should -Match '^asks: Which database'
    @($a.Questions).Count | Should -Be 2
    $a.State | Should -Be 'working'
  }
  It 'shows the other call once the question in the same reply is answered (separate lines)' {
    $askLine = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ id = 'msg_split'; role = 'assistant'; model = 'm'; content = @($ask) } }
    $readLine = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ id = 'msg_split'; role = 'assistant'; model = 'm'
                   content = @(@{ type = 'tool_use'; id = 'toolu_read3'; name = 'Read'; input = @{ file_path = '/x' } }) } }
    $answer = @{ type = 'user'; sessionId = 's'; timestamp = '2026-10-31T05:20:00Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 'toolu_q1'; content = 'answered' }) } }
    $a = Get-LastAction (Write-T 'split-answered' @($askLine, $readLine, $answer)) 'q7'
    $a.Last | Should -Match 'Read /x' -Because 'an answered question no longer outranks the newest call'
    @($a.Questions).Count | Should -Be 0
  }
  It 'no longer shows it as waiting once a newer prompt comes in' {
    $prompt = @{ type = 'user'; sessionId = 's'; timestamp = '2026-10-31T05:21:00Z'; message = @{ role = 'user'; content = 'never mind, use SQLite' } }
    $a = Get-LastAction (Write-T 'moved-on' @($asked, $prompt)) 'q5'
    $a.Last | Should -Match '^asked: Which database'
    @($a.Questions).Count | Should -Be 0
  }
  # what must not take a question for answered: a later call of the same reply with "type":"user" in its input, an entry
  # Claude Code writes in your place, and more results than the 256 KB read from the end first
  It 'keeps waiting when <Case>' -ForEach @(
    @{ Case = 'a later call''s input holds "type":"user"'; After = @('typed') }
    @{ Case = 'one more call follows that one'; After = @('typed', 'plain') }
    @{ Case = 'a task notification comes in'; After = @('plain', 'note') }
    @{ Case = 'another session''s message comes in'; After = @('meta') }
    @{ Case = 'a notification came between it and a later call'; After = @('note', 'plain') }
    @{ Case = 'the calls beside it brought 300 KB of results'; After = @('plain', 'result', 'result', 'result') }
  ) {
    $say = { param($id, $in) @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ id = 'msg_late'; role = 'assistant'; model = 'm'; usage = @{ input_tokens = 50000 }
             content = @(@{ type = 'tool_use'; id = $id; name = 'Look'; input = $in }) } } }
    $askLine = & $say 'x' @{}; $askLine.message.content = @($ask)
    $rest = foreach ($a in $After) {
      switch ($a) {
        'typed'  { & $say 'toolu_typed' @{ filter = @{ type = 'user' } } }
        'plain'  { & $say 'toolu_plain' @{ path = '/x' } }
        'result' { @{ type = 'user'; sessionId = 's'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; tool_use_id = 'toolu_plain'; content = 'x' * 100KB }) } } }
        'note'   { @{ type = 'user'; sessionId = 's'; message = @{ role = 'user'; content = '<task-notification><task-id>b1</task-id></task-notification>' } } }
        'meta'   { @{ type = 'user'; sessionId = 's'; isMeta = $true; message = @{ role = 'user'; content = 'Another Claude session sent a message: done' } } }
      }
    }
    $a = Get-LastAction (Write-T 'late' (@($askLine) + @($rest))) 'q8'
    "$($a.Last)  STATE $($a.State)  CTX $($a.Ctx)" | Should -Be 'asks: Which database should the tests use? (+1 more)  STATE working  CTX 50'
  }
  It 'cleans control characters out of question text' {
    $evil = @{ type = 'assistant'; sessionId = 's'; message = @{ role = 'assistant'; model = 'm'; content = @(@{ type = 'tool_use'; id = 'toolu_q3'; name = 'AskUserQuestion'
               input = @{ questions = @(@{ question = "pick$([char]27)]52;c;eA==$([char]7) one"; header = 'h'; options = @(@{ label = "a$([char]10)b"; description = '' }) }) } }) } }
    $a = Get-LastAction (Write-T 'evil' @($evil)) 'q3'
    $a.Last | Should -Not -Match "[\x00-\x1F]"
    $a.Questions[0].Text | Should -Not -Match "[\x00-\x1F]"
    $a.Questions[0].Options[0] | Should -Not -Match "[\x00-\x1F]"
  }
}
