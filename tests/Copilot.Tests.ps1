# GitHub Copilot chats, read from VS Code's chat files: User/workspaceStorage/<id>/chatSessions/<id>.jsonl
# (and globalStorage/emptyWindowChatSessions), a mutation log replayed in order. The format follows VS Code's
# source (microsoft/vscode 1306698: objectMutationLog.ts, chatSessionOperationLog.ts, chatService.ts) and
# the chat files seen on Windows on 2026-11-01.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  function J($o) { ConvertTo-Json -InputObject $o -Depth 20 -Compress }
  function Now-Ms([int]$minutesAgo = 0) { [DateTimeOffset]::UtcNow.AddMinutes(-$minutesAgo).ToUnixTimeMilliseconds() }
  function New-Request([string]$id, [string]$text, [int]$state = 0, [hashtable]$more = @{}) {
    $r = [ordered]@{ requestId = $id; timestamp = (Now-Ms); message = @{ text = $text; parts = @() }; modelId = 'anthropic/Anthropic/claude-haiku-4-5-20251001'
                     response = @(); modelState = @{ value = $state } }
    foreach ($k in $more.Keys) { $r[$k] = $more[$k] }
    $r
  }
  function New-Session([string]$id, $requests = @(), [hashtable]$more = @{}) {
    $s = [ordered]@{ version = 3; sessionId = $id; creationDate = (Now-Ms 30); requests = @($requests); responderUsername = 'GitHub Copilot'; initialLocation = 'panel' }
    foreach ($k in $more.Keys) { $s[$k] = $more[$k] }
    $s
  }
  # a chat file: lines of the log, each a hashtable entry
  function Write-Chat([string]$path, [object[]]$entries, [switch]$Append) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
    $text = (@($entries | ForEach-Object { J $_ }) -join "`n") + "`n"
    if ($Append) { [IO.File]::AppendAllText($path, $text) } else { [IO.File]::WriteAllText($path, $text) }
  }
  function Reset-Copilot { $script:CopilotFiles = @{}; $script:CopilotFolders = @{}; $script:History = @{}; $script:BranchCache = @{}; $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:KeepMin = 15
    $script:CopilotBuildMs = 60000 }   # the first read in a process takes most of the 120 ms a real frame gives it: a test that wants little time says so
  function Read-Chat([string]$path) { Read-CopilotChat ([IO.FileInfo]::new($path)) }
  # Build-Rows with no Claude Code sessions: only the Cline and Copilot rows
  function Reset-BuildRows {
    $script:Departed = @{}; $script:KeptGone = @(); $script:Roster = @(); $script:ClineRows = @()
    $script:ShowGone = $true; $script:ShowSubagents = $false
    $script:GoneRows = @{}; $script:AgentRows = @{}; $script:HistoryAt = Get-Date; $script:GoneCheckedAt = Get-Date; $script:GoneBuildMs = 60000
    $script:FreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RefreshIds = [Collections.Generic.HashSet[string]]::new()
  }
}

Describe 'Get-VSCodeUserDirs (where VS Code keeps its user data)' {
  BeforeEach { $saved = @{}; foreach ($n in 'VSCODE_PORTABLE', 'VSCODE_APPDATA', 'XDG_CONFIG_HOME') { $saved[$n] = [Environment]::GetEnvironmentVariable($n); [Environment]::SetEnvironmentVariable($n, $null) } }
  AfterEach { foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) } }
  It 'follows VSCODE_PORTABLE first: <portable>/user-data/User' {
    $env:VSCODE_PORTABLE = 'P'; $env:VSCODE_APPDATA = 'A'
    $d = @(Get-VSCodeUserDirs); $d.Count | Should -Be 1
    $d[0].Dir | Should -Be ([IO.Path]::Combine('P', 'user-data', 'User'))
  }
  It 'follows VSCODE_APPDATA: <appdata>/Code/User and <appdata>/Code - Insiders/User' {
    $env:VSCODE_APPDATA = 'A'
    @(Get-VSCodeUserDirs | ForEach-Object { $_.Dir }) | Should -Be @(([IO.Path]::Combine('A', 'Code', 'User')), ([IO.Path]::Combine('A', 'Code - Insiders', 'User')))
  }
  It 'uses XDG_CONFIG_HOME, else ~/.config, on Linux' -Skip:($IsWindows -or $env:OS -eq 'Windows_NT' -or $IsMacOS) {
    $env:XDG_CONFIG_HOME = '/x'
    (@(Get-VSCodeUserDirs))[0].Dir | Should -Be '/x/Code/User'
    $env:XDG_CONFIG_HOME = $null
    (@(Get-VSCodeUserDirs))[0].Dir | Should -Be (Join-Path $HOME '.config/Code/User')
  }
}

Describe 'ConvertFrom-FileUri (workspace.json''s folder)' {
  It 'reads a Windows drive path' { ConvertFrom-FileUri 'file:///c%3A/dev/src/ctop' | Should -Be 'c:\dev\src\ctop' }
  It 'reads a Unix path with escapes' { ConvertFrom-FileUri 'file:///home/u/my%20work' | Should -Be '/home/u/my work' }
  It 'gives nothing for a remote URI' { ConvertFrom-FileUri 'vscode-remote://ssh-remote+box/home/u' | Should -Be '' }
}

Describe 'Read-CopilotChat (replaying the mutation log)' {
  BeforeEach { Reset-Copilot; $dir = Join-Path $TestDrive ([guid]::NewGuid()) }
  It 'keeps the place of a null pushed to a list, so a later edit reaches the item after it' {
    $p = Join-Path $dir 'null.jsonl'
    Write-Chat $p @(
      @{ kind = 0; v = (New-Session 'null') },
      @{ kind = 2; k = @('requests'); v = @($null, (New-Request 'r1' 'first question' 0)) },
      @{ kind = 1; k = @('requests', 1, 'modelState'); v = @{ value = 1; completedAt = (Now-Ms) } },
      @{ kind = 2; k = @('requests'); v = @($null) },
      @{ kind = 2; k = @('requests'); v = @((New-Request 'r2' 'second question' 0)) },
      @{ kind = 1; k = @('requests', 3, 'response'); v = @(@{ value = 'the second answer' }) },
      @{ kind = 1; k = @('requests', 3, 'modelState'); v = @{ value = 1; completedAt = (Now-Ms) } }
    )
    $a = Read-Chat $p
    $a.Turns | Should -Be 2
    $a.Last | Should -Be 'the second answer'
  }
  It 'takes a push with no value as one that adds nothing' {
    $p = Join-Path $dir 'none.jsonl'
    Write-Chat $p @(
      @{ kind = 0; v = (New-Session 'none' @((New-Request 'r1' 'one'), (New-Request 'r2' 'two'))) },
      @{ kind = 2; k = @('requests'); i = 1 },
      @{ kind = 1; k = @('requests', 1, 'response'); v = @(@{ value = 'to nothing' }) }
    )
    (Read-Chat $p).Turns | Should -Be 1
  }
  It 'rebuilds the session: initial, pushes, sets, deletes' {
    $p = Join-Path $dir 'c1.jsonl'
    Write-Chat $p @(
      @{ kind = 0; v = (New-Session 'c1' @() @{ customTitle = 'old title' }) },
      @{ kind = 2; k = @('requests'); v = @((New-Request 'r1' 'first question' 0)) },
      @{ kind = 1; k = @('requests', 0, 'modelState'); v = @{ value = 1; completedAt = (Now-Ms) } },
      @{ kind = 1; k = @('requests', 0, 'promptTokens'); v = 1000 },
      @{ kind = 1; k = @('requests', 0, 'completionTokens'); v = 50 },
      @{ kind = 1; k = @('requests', 0, 'response'); v = @(@{ value = 'the first answer' }) },
      @{ kind = 3; k = @('customTitle') },
      @{ kind = 1; k = @('customTitle'); v = 'New title' }
    )
    $a = Read-Chat $p
    $a.Title | Should -Be 'New title'
    $a.Turns | Should -Be 1
    $a.ChatState | Should -Be 1
    $a.InTok | Should -Be 1000; $a.OutTok | Should -Be 50
    $a.Last | Should -Be 'the first answer'
    $a.Model | Should -Be 'haiku-4-5-20251001'
    $a.SessionId | Should -Be 'c1'
  }
  It 'cuts the array at i before a push' {
    $p = Join-Path $dir 'c2.jsonl'
    Write-Chat $p @(
      @{ kind = 0; v = (New-Session 'c2' @((New-Request 'a' 'one' 1), (New-Request 'b' 'two' 1), (New-Request 'c' 'three' 1))) },
      @{ kind = 2; k = @('requests'); v = @((New-Request 'd' 'retry of two' 0)); i = 1 }
    )
    $a = Read-Chat $p
    $a.Turns | Should -Be 2
    $a.ChatState | Should -Be 0
    $a.Last | Should -Be 'prompt: retry of two'
  }
  It 'reads only what was appended, and waits for a line still being written' {
    $p = Join-Path $dir 'c3.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c3' @((New-Request 'a' 'q' 1))) })
    $null = Read-Chat $p
    $off = $script:CopilotFiles[(Get-Item $p).FullName].Offset
    Write-Chat $p @(@{ kind = 2; k = @('requests'); v = @((New-Request 'b' 'second' 0)) }) -Append
    [IO.File]::AppendAllText($p, (J @{ kind = 1; k = @('requests', 1, 'modelState'); v = @{ value = 1 } }).Substring(0, 20))   # half a line
    $a = Read-Chat $p
    $a.Turns | Should -Be 2
    $a.ChatState | Should -Be 0 -Because 'the half-written line is not applied yet'
    $script:CopilotFiles[(Get-Item $p).FullName].Offset | Should -BeGreaterThan $off
    [IO.File]::AppendAllText($p, (J @{ kind = 1; k = @('requests', 1, 'modelState'); v = @{ value = 1 } }).Substring(20) + "`n")
    (Read-Chat $p).ChatState | Should -Be 1
  }
  It 'reads a compacted file (VS Code rewrote it as one new initial entry) from the start' {
    $p = Join-Path $dir 'c4.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c4' @((New-Request 'a' 'q' 0))) }, @{ kind = 1; k = @('customTitle'); v = ('x' * 500) })
    $null = Read-Chat $p
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c4' @((New-Request 'a' 'q' 1), (New-Request 'b' 'q2' 1)) @{ customTitle = 'compacted' }) })
    $a = Read-Chat $p
    $a.Turns | Should -Be 2; $a.Title | Should -Be 'compacted'
  }
  It 'reads a larger compacted file whose start did not change from the start, not as an append' {
    # VS Code rewrites the log as one bigger initial entry: the first 256 bytes are the same, and the old
    # offset points into the middle of that entry
    $p = Join-Path $dir 'c4b.jsonl'
    $t = Now-Ms 30
    $sess = { param($state, $reply) [ordered]@{ version = 3; sessionId = 'c4b'; creationDate = $t; customTitle = ('t' * 300)
                                                requests = @((New-Request 'a' 'question' $state @{ response = @($reply) })) } }
    Write-Chat $p @([ordered]@{ kind = 0; v = (& $sess 0 @()) })
    (Read-Chat $p).ChatState | Should -Be 0
    $old = $script:CopilotFiles[(Get-Item $p).FullName].Offset
    Write-Chat $p @([ordered]@{ kind = 0; v = (& $sess 1 @{ value = ('final answer ' * 200) }) })
    (Get-Item $p).Length | Should -BeGreaterThan $old
    $a = Read-Chat $p
    $a.ChatState | Should -Be 1
    $a.Last | Should -Match '^final answer'
    $script:CopilotFiles[(Get-Item $p).FullName].Failed | Should -BeNullOrEmpty
  }
  It 'reads such a file from the start when its one line has no newline at the end' {
    $p = Join-Path $dir 'c4c.jsonl'
    $t = Now-Ms 30
    $sess = { param($state, $reply) [ordered]@{ version = 3; sessionId = 'c4c'; creationDate = $t; customTitle = ('t' * 300)
                                                requests = @((New-Request 'a' 'question' $state @{ response = @($reply) })) } }
    Write-Chat $p @([ordered]@{ kind = 0; v = (& $sess 0 @()) })
    $null = Read-Chat $p
    [IO.File]::WriteAllText($p, (J ([ordered]@{ kind = 0; v = (& $sess 1 @{ value = 'done now' }) })))
    $a = Read-Chat $p
    $a.ChatState | Should -Be 1
    $a.Last | Should -Be 'done now'
  }
  It 'reads such a file from the start when the old offset lands on a { inside it' {
    # the boundary case: the replacement has no final newline, and the old offset falls exactly on the
    # opening brace of a nested object, so the tail looks like a line still being written
    $p = Join-Path $dir 'c4d.jsonl'
    $t = Now-Ms 30
    $sess = { param($state, $resp) [ordered]@{ version = 3; sessionId = 'c4d'; creationDate = $t; customTitle = ('t' * 300)
                                               requests = @((New-Request 'a' 'question' $state @{ response = @($resp) })) } }
    Write-Chat $p @([ordered]@{ kind = 0; v = (& $sess 0 @(@{ value = 'partial' })) })
    $null = Read-Chat $p
    $off = [int]$script:CopilotFiles[(Get-Item $p).FullName].Offset
    $text = $null
    for ($k = 0; $k -lt 400 -and -not $text; $k++) {   # pad the first reply until the second one's { is at the old offset
      $cand = J ([ordered]@{ kind = 0; v = (& $sess 1 @(@{ value = ('x' * $k) }, @{ value = 'final answer' })) })
      if ($cand.Length -gt $off -and $cand[$off] -eq '{' -and $cand[$off - 1] -ne "`n") { $text = $cand }
    }
    $text | Should -Not -BeNullOrEmpty -Because 'the test needs a layout with { at the old offset'
    [IO.File]::WriteAllText($p, $text)   # no final newline
    $a = Read-Chat $p
    $a.ChatState | Should -Be 1
    $a.Last | Should -Match 'final answer$'   # the reply's two pieces, joined
    (Read-Chat $p).ChatState | Should -Be 1
  }
  It 'reads a file rewritten to exactly the length read before from the start' {
    $p = Join-Path $dir 'c4e.jsonl'
    $t = Now-Ms 30
    $sess = { param($state, $word) [ordered]@{ version = 3; sessionId = 'c4e'; creationDate = $t; customTitle = ('t' * 300)
                                               requests = @((New-Request 'a' 'question' $state @{ response = @(@{ value = $word }) })) } }
    Write-Chat $p @([ordered]@{ kind = 0; v = (& $sess 0 'aaaa') })
    $null = Read-Chat $p
    $len = (Get-Item $p).Length
    Write-Chat $p @([ordered]@{ kind = 0; v = (& $sess 1 'bbbb') })
    (Get-Item $p).Length | Should -Be $len
    [IO.File]::SetLastWriteTimeUtc($p, [datetime]::UtcNow.AddSeconds(5))
    $a = Read-Chat $p
    $a.ChatState | Should -Be 1
    $a.Last | Should -Be 'bbbb'
  }
  It 'reads a rewrite exactly as long as what was read, followed by an append, from the start' {
    # the old log is an initial entry plus mutations; VS Code compacts it into one initial entry
    # with its newline, exactly as long as the offset read up to, then appends a line before ctop reads
    # again. The start, the newline before the offset and the appended line all look like an append.
    $p = Join-Path $dir 'c4f.jsonl'
    $t = Now-Ms 30
    $sess = { param($state, $resp, $pad) [ordered]@{ version = 3; sessionId = 'c4f'; creationDate = $t; customTitle = ('t' * 300)
                                                     requests = @((New-Request 'a' 'question' $state @{ response = @($resp); pad = $pad })) } }
    $entries = @([ordered]@{ kind = 0; v = (& $sess 0 @{ value = 'partial' } '') })
    for ($i = 1; $i -le 60; $i++) { $entries += [ordered]@{ kind = 1; k = @('requests', 0, 'completionTokens'); v = $i } }
    Write-Chat $p $entries
    (Read-Chat $p).ChatState | Should -Be 0
    $off = [int]$script:CopilotFiles[(Get-Item $p).FullName].Offset
    $base = (J ([ordered]@{ kind = 0; v = (& $sess 1 @{ value = 'final answer' } '') })).Length
    $line = J ([ordered]@{ kind = 0; v = (& $sess 1 @{ value = 'final answer' } ('p' * ($off - 1 - $base))) })
    ($line.Length + 1) | Should -Be $off -Because 'the rewrite must end exactly at the old offset'
    [IO.File]::WriteAllText($p, $line + "`n" + (J ([ordered]@{ kind = 1; k = @('customTitle'); v = 'renamed' })) + "`n")
    $a = Read-Chat $p
    $a.ChatState | Should -Be 1
    $a.Last | Should -Be 'final answer'
    $a.Title | Should -Be 'renamed'
  }
  It 'keeps the last good read of a broken file, and does not parse that version again' {
    $p = Join-Path $dir 'c5.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c5' @((New-Request 'a' 'good' 1))) })
    $null = Read-Chat $p
    [IO.File]::AppendAllText($p, '{"kind":1,"k":["requests",0,"mo' + "`n")
    $a = Read-Chat $p
    $a.Turns | Should -Be 1
    Test-ClineFresh $script:CopilotFiles[(Get-Item $p).FullName] (Get-Item $p) | Should -BeTrue
  }
  It 'reads an older whole-session .json file' {
    $p = Join-Path $dir 'c6.json'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    [IO.File]::WriteAllText($p, (J (New-Session 'c6' @((New-Request 'a' 'from json' 1)))))
    (Read-Chat $p).Title | Should -Be 'from json'
  }
  It 'prefers the session''s credits total to the sum of its requests'' credits' {
    $p = Join-Path $dir 'c7.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7' @((New-Request 'a' 'q' 1 @{ copilotCredits = 1 }), (New-Request 'b' 'q' 1 @{ copilotCredits = 1; sessionCopilotCredits = 2.5 }))) })
    (Read-Chat $p).Credits | Should -Be 2.5
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7' @((New-Request 'a' 'q' 1 @{ copilotCredits = 1 }), (New-Request 'b' 'q' 1 @{ copilotCredits = 0.5 }))) })
    (Read-Chat $p).Credits | Should -Be 1.5
  }
  It 'prices a chat on an API key from its tokens, in dollars, when it used no Copilot credits' {
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })   # the built-in table's row
    # Claude in Copilot on an Anthropic API key: billed per token, not in credits
    $p = Join-Path $dir 'c7b.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7b' @((New-Request 'a' 'q' 1 @{ modelId = 'anthropic/claude-opus-5-5'; promptTokens = 1000000; completionTokens = 100000 }))) })
    $a = Read-Chat $p
    $a.Cost | Should -Be 6.0 -Because 'opus-5-5: 1M input at $4 plus 100K output at $20 a million'
    $a.CostFrom | Should -Be 'tokens'
    Format-CopilotCost $a | Should -Match ('^' + [regex]::Escape(('${0:N2}' -f 6)) + " \(tokens at the model's API price, partial: 1 turn\(s\) record only their last model call's input")
  }
  It 'prices a chat that used Copilot credits from the credits, and shows its token price beside them' {
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })   # the built-in table's row
    $p = Join-Path $dir 'c7c.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7c' @((New-Request 'a' 'q' 1 @{ modelId = 'copilot/claude-opus-5-5'; promptTokens = 1000000; completionTokens = 0; sessionCopilotCredits = 300 }))) })
    $a = Read-Chat $p
    $a.Cost | Should -Be 3.0 -Because '300 credits at $0.01'
    $a.CostFrom | Should -Be 'credits'
    $t = Format-CopilotCost $a
    $t | Should -Match '\(300 Copilot credits at \$0\.01 each\)'
    $t | Should -Match ('its tokens at the API price: ' + [regex]::Escape(('${0:N2}' -f 4)))
  }
  It 'prices a turn from its whole-turn usage per model when the file has it' {
    # promptTokens is only the turn's last model call (VS Code chatService.ts, IChatUsage); modelTotals sums
    # every call, subagents included
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })
    $p = Join-Path $dir 'c7e.jsonl'
    $mt = @(@{ model = 'claude-opus-5-5'; inputTokens = 100000; cachedTokens = 100000; outputTokens = 1000 })
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7e' @((New-Request 'a' 'q' 1 @{ modelId = 'anthropic/Anthropic/claude-opus-5-5'; promptTokens = 1000; completionTokens = 1000; lastCallCompletionTokens = 100; modelTotals = $mt }))) })
    $a = Read-Chat $p
    [math]::Round($a.Cost, 4) | Should -Be 0.44 -Because '100K input at $4, 100K cached at $0.20, 1K output at $20 a million'
    Format-CopilotCost $a | Should -Match 'each turn''s recorded usage'
    Format-CopilotCost $a | Should -Not -Match 'upper estimate|partial'
  }
  It 'calls a price from turns without whole-turn usage partial, not an upper estimate' {
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })
    $p = Join-Path $dir 'c7f.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7f' @((New-Request 'a' 'q' 1 @{ modelId = 'anthropic/Anthropic/claude-opus-5-5'; promptTokens = 1000000; completionTokens = 100000 }))) })
    $t = Format-CopilotCost (Read-Chat $p)
    $t | Should -Match 'partial'
    $t | Should -Match 'last model call'
    $t | Should -Not -Match 'upper estimate'
  }
  It 'says how many turns ran on a model with no price' {
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })
    $p = Join-Path $dir 'c7g.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7g' @(
      (New-Request 'a' 'q' 1 @{ modelId = 'anthropic/Anthropic/claude-opus-5-5'; modelTotals = @(@{ model = 'claude-opus-5-5'; inputTokens = 1000000; cachedTokens = 0; outputTokens = 0 }) }),
      (New-Request 'b' 'q' 1 @{ modelId = 'copilot/gpt-5.6-sol-gov'; promptTokens = 5000; completionTokens = 500 }))) })
    $a = Read-Chat $p
    $a.Cost | Should -Be 4.0
    Format-CopilotCost $a | Should -Match '1 of 2 turns had usage on a model with no price'
  }
  It 'counts a turn that used a priced and an unpriced model once' {
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })
    $mixed = { @(@{ model = 'claude-opus-5-5'; inputTokens = 1000; cachedTokens = 0; outputTokens = 0 }, @{ model = 'gpt-5.6-sol-gov'; inputTokens = 1000; cachedTokens = 0; outputTokens = 0 }) }
    $p = Join-Path $dir 'c7h.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7h' @((New-Request 'a' 'q' 1 @{ modelTotals = (& $mixed) }))) })
    Format-CopilotCost (Read-Chat $p) | Should -Match 'partial: 1 of 1 turns'
    $p2 = Join-Path $dir 'c7i.jsonl'
    Write-Chat $p2 @(@{ kind = 0; v = (New-Session 'c7i' @((New-Request 'a' 'q' 1 @{ modelTotals = (& $mixed) }), (New-Request 'b' 'q' 1 @{ modelTotals = (& $mixed) }))) })
    Format-CopilotCost (Read-Chat $p2) | Should -Match 'partial: 2 of 2 turns'
  }
  It 'leaves COST empty for a model ctop has no price for and no credits' {
    $p = Join-Path $dir 'c7d.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c7d' @((New-Request 'a' 'q' 1 @{ modelId = 'copilot/gpt-5.6-sol-gov'; promptTokens = 1000 }))) })
    $a = Read-Chat $p
    $a.Cost | Should -Be 0
    Format-CopilotCost $a | Should -Be 'none recorded'
  }
  It 'takes CTX from contextUsage when the request has it' {
    $p = Join-Path $dir 'c8.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c8' @((New-Request 'a' 'q' 1 @{ promptTokens = 9000; contextUsage = @{ currentTokens = 42000; tokenLimit = 200000 } }))) })
    $a = Read-Chat $p
    $a.Ctx | Should -Be 42; $a.CtxLimit | Should -Be 200000
  }
  It 'shows the reply''s text whole, not its last piece (an inline file reference splits it)' {
    # a reply split by inline file references: its last piece alone reads "** is a PowerShell" or "'s `allow_reuse_ad"
    $p = Join-Path $dir 'c9b.jsonl'
    $resp = @(@{ kind = 'toolInvocationSerialized'; toolId = 'copilot_readFile' }, @{ value = 'Here: **' },
              @{ kind = 'inlineReference'; inlineReference = @{ scheme = 'file'; path = '/c:/src/ctop/ctop.ps1' } },
              @{ value = '** is a PowerShell script.' })
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c9b' @((New-Request 'a' 'q' 1 @{ response = $resp }))) })
    (Read-Chat $p).Last | Should -Be 'Here: **ctop.ps1** is a PowerShell script.'
  }
  It 'leaves the model''s thinking out of the reply it shows' {
    $p = Join-Path $dir 'c9c.jsonl'
    $resp = @(@{ kind = 'thinking'; value = 'Reasoning.' }, @{ kind = 'markdownContent'; content = @{ value = 'Final answer.' } }, @{ kind = 'thinking'; value = @('More', 'reasoning') })
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c9c' @((New-Request 'a' 'q' 1 @{ response = $resp }))) })
    (Read-Chat $p).Last | Should -Be 'Final answer.'
  }
  It 'cuts LAST ACTION to 120 characters, between characters, and keeps the whole reply for peek and hover' {
    # a smiley straddles the cut: the cell stops before it, not inside it
    $long = ('a' * 119) + [char]::ConvertFromUtf32(0x1F600) + ' ' + ((1..800 | ForEach-Object { "word$_" }) -join ' ')
    $p = Join-Path $dir 'c9d.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c9d' @((New-Request 'a' 'q' 1 @{ response = @(@{ value = $long }) }))) })
    $a = Read-Chat $p
    $a.Last | Should -BeExactly ('a' * 119)
    $a.LastFull | Should -BeExactly $long
    $r = [pscustomobject]@{ NAME = 'copilot-long'; 'LAST ACTION' = $a.Last; _Jobs = @(); _Gone = $null; _Act = $a }
    (Row-Key @(@{ Name = 'NAME' }, @{ Name = 'LAST ACTION' }) $r 'sig').Length | Should -BeLessThan 400   # the reply is 6,000+
    (Get-HoverParts $r 'LAST ACTION').Value | Should -BeExactly $long
  }
  It 'shows a tool call as the last action, and counts tools' {
    $p = Join-Path $dir 'c9.jsonl'
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'c9' @((New-Request 'a' 'q' 1 @{ response = @(@{ value = 'let me look' }, @{ kind = 'toolInvocationSerialized'; toolId = 'copilot_readFile' }) }))) })
    $a = Read-Chat $p
    $a.Last | Should -Be 'tool: copilot_readFile'; $a.Tools | Should -Be 1
  }
  It 'reads a 3 MB session entry (Windows PowerShell 5.1''s JSON reader has limits)' {
    $p = Join-Path $dir 'big.jsonl'
    $big = 'y' * 3MB
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'big' @((New-Request 'a' 'big one' 1 @{ response = @(@{ value = $big }) }))) })
    $a = Read-Chat $p
    $a.Turns | Should -Be 1
    $a.Title | Should -Be 'big one'
  }
}

Describe 'Copilot chat price matching' {
  BeforeEach {
    Reset-Copilot
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    Mock Get-WindowWidth { 140 }
  }
  It 'prices <Usage> against <Rule>, with the short MODEL label' -Tag 'Step5Witness' -ForEach @(
    @{ Usage = 'modelTotals'; Rule = '^claude-opus-5-5$'; Dollars = 0.44 }
    @{ Usage = 'promptTokens'; Rule = '^claude-opus-5-5$'; Dollars = 0.42 }
    @{ Usage = 'modelTotals'; Rule = '^opus-5-5'; Dollars = 0 }
    @{ Usage = 'promptTokens'; Rule = '^opus-5-5'; Dollars = 0 }
  ) {
    $script:Pricing = @(@{ Match = $Rule; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 })
    $model = 'copilot/claude-opus-5-5'
    $usageData = @{ modelId = $model; promptTokens = 100000; completionTokens = 1000 }
    if ($Usage -eq 'modelTotals') {
      $usageData.modelTotals = @(@{ model = $model; inputTokens = 100000; cachedTokens = 100000; outputTokens = 1000 })
    }
    $p = Join-Path $TestDrive "pricing-$Usage.jsonl"
    $requests = @((New-Request 'a' 'q' 1 $usageData))
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'pricing' $requests) })
    $entry = @{ File = Get-Item $p; Act = Read-Chat $p; Written = Get-Date }
    $r = New-CopilotRow $entry $false
    $r.MODEL | Should -BeExactly 'opus-5-5'
    $r.COST | Should -Be $(if ($Dollars) { '${0:N2}' -f $Dollars } else { '-' })
    [math]::Round($entry.Act.TokenCost, 2) | Should -Be $Dollars
    if (-not $Dollars) {
      # A priced control turn lets peek say which fraction of the usage had no price.
      $control = New-Request 'b' 'control' 1 @{ modelId = 'opus-5-5'; promptTokens = 5000 }
      Write-Chat $p @(@{ kind = 2; k = @('requests'); v = @($control) }) -Append
      $entry.Act = Read-Chat $p
      $peek = (Build-Peek (New-CopilotRow $entry $false)) -join "`n"
      $peek | Should -Match '(?m)^  COST .*1 of 2 turns had usage on a model with no price'
    }
  }
}

Describe 'a chat on one of OpenAI''s models' {
  # what its counts take in is not known, so ctop's prices for Copilot CLI's calls are not used on them; a table of your own is
  It 'has a price only from a table of your own (<Usage>)' -ForEach @{ Usage = 'modelTotals' }, @{ Usage = 'promptTokens' } {
    $row = @{ Match = '^gpt-6\.2-sol$'; In = 2; W5 = 2.5; W1h = 5; Read = 0.1; Out = 10 }; $script:OpenAIPricing = @($row)
    $p = Join-Path $TestDrive "openai-$Usage.jsonl"; $more = @{ modelId = 'openai/gpt-6.2-sol'; promptTokens = 100000; completionTokens = 0 }
    if ($Usage -eq 'modelTotals') { $more.modelTotals = @(@{ model = 'gpt-6.2-sol'; inputTokens = 100000; cachedTokens = 0; outputTokens = 0 }) }
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'openai' @((New-Request 'a' 'q' 1 $more))) })
    $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 }); $a = Read-Chat $p; $a.TurnsUnpriced, $a.TokenCost | Should -Be @(1, 0)
    $script:Pricing = @($row); Copy-Item $p "$p.own"; [math]::Round((Read-Chat "$p.own").TokenCost, 4) | Should -Be 0.2
  }
}

# A turn's modelTotals are the sums of its calls: past the size where a model's price goes up, each call can have been below it
Describe 'peek''s COST where a chat''s price depends on how long its prompts were' {
  BeforeEach { Reset-Copilot; Mock Get-WindowWidth { 140 } }
  It '<Name>' -ForEach @(
    @{ Name = 'says it could be less for a sum past the size'; Model = 'claude-haiku-5-5'; In = 90000; Cached = 30000; Said = $true }
    @{ Name = 'says so beside a price in credits too'; Model = 'claude-haiku-5-5'; In = 120000; Cached = 0; Said = $true; Credits = 300 }
    @{ Name = 'does not for a sum within it'; Model = 'claude-haiku-5-5'; In = 90000; Cached = 10000; Said = $false }
    @{ Name = 'does not for a model with one price'; Model = 'claude-opus-5-5'; In = 120000; Cached = 0; Said = $false }
    @{ Name = 'does not where a short prompt costs no less, in a table of your own'; Model = 'claude-sonnet-5-5'; In = 120000; Cached = 0; Said = $false }
  ) {
    $script:Pricing = @(   # the built-in table's rows
      @{ Match = 'haiku-5-5'; MaxPrompt = 100000; In = 0.1; W5 = 0.125; W1h = 0.2; Read = 0.01; Out = 0.5 }
      @{ Match = 'haiku-5-5'; In = 0.5; W5 = 0.625; W1h = 1; Read = 0.05; Out = 2.5 }
      @{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0.2; Out = 20 }
      @{ Match = 'sonnet-5-5'; MaxPrompt = 100000; In = 3; W5 = 3.75; W1h = 6; Read = 0.3; Out = 15 }
      @{ Match = 'sonnet-5-5'; In = 3; W5 = 3.75; W1h = 6; Read = 0.3; Out = 15 }
    )
    $p = Join-Path $TestDrive "tier-$([guid]::NewGuid()).jsonl"; $more = @{ modelId = "anthropic/$Model"; modelTotals = @(@{ model = $Model; inputTokens = $In; cachedTokens = $Cached; outputTokens = 0 }) }
    if ($Credits) { $more.sessionCopilotCredits = $Credits }
    Write-Chat $p @(@{ kind = 0; v = (New-Session 'tier' @((New-Request 'a' 'q' 1 $more))) })
    $act = Read-Chat $p
    $line = @((Build-Peek (New-CopilotRow @{ File = Get-Item $p; Act = $act; Written = Get-Date } $false)) | ForEach-Object { if ($_ -is [hashtable]) { $_.Text } else { $_ } } | Where-Object { $_ -match '^  COST ' })[0]
    $line | Should -Match ([regex]::Escape('${0:N2}' -f $act.TokenCost)) -Because 'the figure stays'
    if ($Said) { $line | Should -Match 'or less if its prompts were short' } else { $line | Should -Not -Match 'or less' }
  }
}

Describe 'Update-CopilotRoster and New-CopilotRow' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $root = Join-Path $TestDrive 'appdata'
    $user = Join-Path $root 'Code/User'
    $ws = Join-Path $user 'workspaceStorage/ws1'
    New-Item -ItemType Directory -Force -Path $ws | Out-Null
    [IO.File]::WriteAllText((Join-Path $ws 'workspace.json'), '{"folder":"file:///home/u/proj%20a"}')
    function Put([string]$rel, [object[]]$entries, [int]$minutesAgo = 0) {
      $p = Join-Path $user $rel; Write-Chat $p $entries
      [IO.File]::SetLastWriteTime($p, (Get-Date).AddMinutes(-$minutesAgo))
    }
    Put 'workspaceStorage/ws1/chatSessions/aaaaaaaa-working.jsonl' @(@{ kind = 0; v = (New-Session 'aaaaaaaa-working' @((New-Request 'a' 'fix the build' 0))) })
    Put 'workspaceStorage/ws1/chatSessions/bbbbbbbb-asks.jsonl' @(@{ kind = 0; v = (New-Session 'bbbbbbbb-asks' @((New-Request 'a' 'may I?' 4))) })
    Put 'globalStorage/emptyWindowChatSessions/cccccccc-done.jsonl' @(@{ kind = 0; v = (New-Session 'cccccccc-done' @((New-Request 'a' 'hello' 1 @{ sessionCopilotCredits = 150; response = @(@{ value = 'hi there' }) }))) }) 5
    Put 'globalStorage/emptyWindowChatSessions/dddddddd-old.jsonl' @(@{ kind = 0; v = (New-Session 'dddddddd-old' @((New-Request 'a' 'long ago' 1))) }) 180
    Put 'globalStorage/emptyWindowChatSessions/eeeeeeee-stuck.jsonl' @(@{ kind = 0; v = (New-Session 'eeeeeeee-stuck' @((New-Request 'a' 'stuck' 0))) }) 20
    Put 'globalStorage/emptyWindowChatSessions/ffffffff-empty.jsonl' @(@{ kind = 0; v = (New-Session 'ffffffff-empty' @()) })
    $up = { param($p) $p -eq 'Code' }
    $down = { param($p) $false }
  }
  BeforeEach { Reset-Copilot; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'lists the chats VS Code has open lately as live, with their state' {
    Update-CopilotRoster $up
    $rows = @($script:CopilotRows | ForEach-Object { New-CopilotRow $_ $false })
    $by = @{}; foreach ($r in $rows) { $by[$r._SessionId] = $r }
    $by['aaaaaaaa-working'].STATE | Should -Be 'working'
    $by['aaaaaaaa-working'].VIA | Should -Be 'copilot'
    $by['aaaaaaaa-working'].CWD | Should -Be (Normalize-Path '/home/u/proj a')   # (\home\u\proj a on Windows)
    $by['aaaaaaaa-working'].NAME | Should -Be 'copilot-aaaaaaaa'
    $by['bbbbbbbb-asks'].STATE | Should -Be 'waiting'
    $by['cccccccc-done'].STATE | Should -Be 'idle'
    $by['cccccccc-done'].COST | Should -Be ('${0:N2}' -f 1.5) -Because '150 Copilot credits at $0.01 each'
    $by['cccccccc-done'].'LAST ACTION' | Should -Be 'hi there'
    $by['eeeeeeee-stuck'].STATE | Should -Be 'stalled' -Because 'Pending, and not written for 20 min'
    $by.ContainsKey('dddddddd-old') | Should -BeFalse -Because 'finished, three hours ago, outside the keep window'
    $by.ContainsKey('ffffffff-empty') | Should -BeFalse -Because 'nothing asked yet'
  }
  It 'lists them as gone, from when they were last written, once VS Code is not running' {
    Update-CopilotRoster $down
    $rows = @($script:CopilotRows | ForEach-Object { New-CopilotRow $_ $false })
    $done = $rows | Where-Object { $_._SessionId -eq 'cccccccc-done' }
    $done.STATE | Should -Match '^gone 5m'
    @($rows | Where-Object { -not $_._Gone }).Count | Should -Be 0
    @($rows | Where-Object { $_._SessionId -eq 'eeeeeeee-stuck' }).Count | Should -Be 0 -Because 'written 20 min ago: outside the 15 min keep window'
  }
  It 'reads a little at a time when there is no time to spare, and catches up' {
    Update-CopilotRoster $up 0
    $script:CopilotPending | Should -BeGreaterThan 0
    # a chat not read yet was listed as idle, with no cost, whatever it was doing
    for ($n = 0; $n -lt 10 -and $script:CopilotPending; $n++) {
      @($script:CopilotRows | Where-Object { $null -eq $_.Act.ChatState }).Count | Should -Be 0
      Update-CopilotRoster $up 0
    }
    $script:CopilotPending | Should -Be 0
    @($script:CopilotRows).Count | Should -Be 4
  }
  It 'peeks and gives a contact block, with dollars and the credits behind them, and no resume command' {
    Mock Get-WindowWidth { 140 }
    Update-CopilotRoster $up
    $r = New-CopilotRow (@($script:CopilotRows | Where-Object { $_.Act.SessionId -eq 'cccccccc-done' })[0]) $false
    $text = (@(Build-Peek $r) | ForEach-Object { if ($_ -is [hashtable]) { $_.Text } else { $_ } }) -join "`n"
    $text | Should -Match ([regex]::Escape(('${0:N2}' -f 1.5)) + ' \(150 Copilot credits at \$0\.01 each\)')
    $text | Should -Match 'the chat file says: Complete'
    $text | Should -Not -Match 'claude --resume'
    $c = Format-Contact $r 'box'
    $c | Should -Match '^GitHub Copilot chat \(VS Code\)'
    $c | Should -Not -Match 'claude --resume'
  }
}

Describe 'Update-CopilotRoster: an unanswered chat older than an hour, on a fresh start' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $root = Join-Path $TestDrive 'cold'
    $user = Join-Path $root 'Code/User'
    function Put([string]$name, [object[]]$entries, [int]$minutesAgo) {
      $p = Join-Path $user "globalStorage/emptyWindowChatSessions/$name.jsonl"; Write-Chat $p $entries
      [IO.File]::SetLastWriteTime($p, (Get-Date).AddMinutes(-$minutesAgo))
    }
    Put 'aaaaaaaa-asks' @(@{ kind = 0; v = (New-Session 'aaaaaaaa-asks' @((New-Request 'a' 'may I run it?' 4))) }) 90
    Put 'bbbbbbbb-done' @(@{ kind = 0; v = (New-Session 'bbbbbbbb-done' @((New-Request 'a' 'long ago' 1))) }) 90
    Put 'cccccccc-done' @(@{ kind = 0; v = (New-Session 'cccccccc-done' @((New-Request 'a' 'longer ago' 1))) }) 300
    $up = { param($p) $p -eq 'Code' }
    $down = { param($p) $false }
  }
  BeforeEach { Reset-Copilot; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'lists it as waiting from the first roster update, and leaves the finished ones out' {
    Update-CopilotRoster $up
    $script:CopilotPending | Should -Be 0
    $rows = @($script:CopilotRows | ForEach-Object { New-CopilotRow $_ $false })
    @($rows | ForEach-Object { $_._SessionId }) | Should -Be @('aaaaaaaa-asks')
    $rows[0].STATE | Should -Be 'waiting'
  }
  It 'finds it within a few calls when there is no time to spare, counting what is left as pending' {
    Update-CopilotRoster $up 0
    $script:CopilotPending | Should -BeGreaterThan 0
    for ($n = 0; $n -lt 5 -and $script:CopilotPending; $n++) { Update-CopilotRoster $up 0 }
    $script:CopilotPending | Should -Be 0
    @($script:CopilotRows | ForEach-Object { $_.Act.SessionId }) | Should -Be @('aaaaaaaa-asks')
  }
  It 'does not read the finished ones again, and keeps only their summary' {
    Update-CopilotRoster $up
    $f = Get-Item (Join-Path $user 'globalStorage/emptyWindowChatSessions/bbbbbbbb-done.jsonl')
    $c = $script:CopilotFiles[$f.FullName]
    $c.Result.ChatState | Should -Be 1
    $c.Session | Should -BeNullOrEmpty -Because 'an old finished chat is not listed: its replayed session is not kept'
    Mock Read-CopilotChat -ParameterFilter { $f.Name -notlike 'aaaaaaaa*' } { throw 'read again' }
    Update-CopilotRoster $up
    Should -Invoke Read-CopilotChat -Times 0 -ParameterFilter { $f.Name -notlike 'aaaaaaaa*' }
    @($script:CopilotRows).Count | Should -Be 1
  }
  It 'does not read old chats while VS Code is not running' {
    Update-CopilotRoster $down
    @($script:CopilotRows).Count | Should -Be 0
    $script:CopilotFiles.Count | Should -Be 0
  }
}

Describe 'Build-Rows: a gone chat''s row follows its chat file once it is read' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $root = Join-Path $TestDrive 'f1'
    $user = Join-Path $root 'Code/User'
    function Put([string]$name, [double]$credits, [string]$reply) {
      $p = Join-Path $user "globalStorage/emptyWindowChatSessions/$name.jsonl"
      Write-Chat $p @(@{ kind = 0; v = (New-Session $name @((New-Request 'a' 'q' 1 @{ sessionCopilotCredits = $credits; response = @(@{ value = $reply }) }))) })
    }
    $down = { param($p) $false }
  }
  BeforeEach { Reset-Copilot; Reset-BuildRows; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'shows the final reply and credits after a read that had to wait for the budget' {
    foreach ($n in 'aaaaaaaa-one', 'bbbbbbbb-two') { Put $n 2500 'old reply' }
    Update-CopilotRoster $down
    $rows = @(Build-Rows); $rows.Count | Should -Be 2
    @($rows | Where-Object { $_.COST -eq ('${0:N2}' -f 25) }).Count | Should -Be 2
    Start-Sleep -Milliseconds 20
    foreach ($n in 'aaaaaaaa-one', 'bbbbbbbb-two') { Put $n 12500 'final reply' }
    Update-CopilotRoster $down 0        # one chat is read; the other shows its last read, and is pending
    $script:CopilotPending | Should -Be 1
    $null = @(Build-Rows)
    for ($n = 0; $n -lt 5 -and $script:CopilotPending; $n++) { Update-CopilotRoster $down 0 }
    $script:CopilotPending | Should -Be 0
    $rows = @(Build-Rows)
    @($rows | ForEach-Object { $_.'LAST ACTION' }) | Should -Be @('final reply', 'final reply')
    @($rows | ForEach-Object { $_.COST }) | Should -Be @(('${0:N2}' -f 125), ('${0:N2}' -f 125))
  }
  It 'builds an unchanged gone row once, and reuses it' {
    Put 'cccccccc-same' 0.5 'same reply'
    Update-CopilotRoster $down
    $a = @(Build-Rows) | Where-Object { $_._SessionId -eq 'cccccccc-same' }
    Update-CopilotRoster $down
    $b = @(Build-Rows) | Where-Object { $_._SessionId -eq 'cccccccc-same' }
    [object]::ReferenceEquals($a, $b) | Should -BeTrue
  }
}

Describe 'Update-CopilotRoster: unanswered chats are looked for back 7 days, and the catch-up shows its progress' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $root = Join-Path $TestDrive 'horizon'
    $user = Join-Path $root 'Code/User'
    function Put([string]$name, [int]$state, [double]$daysAgo, [int]$pad = 0) {
      $p = Join-Path $user "globalStorage/emptyWindowChatSessions/$name.jsonl"
      Write-Chat $p @(@{ kind = 0; v = (New-Session $name @((New-Request 'a' ('q' + ('x' * $pad)) $state))) })
      [IO.File]::SetLastWriteTime($p, (Get-Date).AddDays(-$daysAgo))
    }
    Put 'aaaaaaaa-6days' 4 6
    Put 'bbbbbbbb-8days' 4 8
    for ($i = 0; $i -lt 5; $i++) { Put "cccccccc-done$i" 1 (1 + $i / 10) 20000 }
    $up = { param($p) $p -eq 'Code' }
  }
  BeforeEach { Reset-Copilot; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'lists an unanswered chat from 6 days ago, and does not read one from 8 days ago' {
    Update-CopilotRoster $up ([int]::MaxValue)   # no time limit: on a cold start the budget can run out before the 6-day chat
    @($script:CopilotRows | ForEach-Object { $_.Act.SessionId }) | Should -Be @('aaaaaaaa-6days')
    $f8 = Get-Item (Join-Path $user 'globalStorage/emptyWindowChatSessions/bbbbbbbb-8days.jsonl')
    $script:CopilotFiles.ContainsKey($f8.FullName) | Should -BeFalse -Because 'older than 7 days and outside the keep window: not read'
  }
  It 'lists the 8-day-old one as gone, not live, once the keep window reaches back that far' {
    # -Keep inf reaches unanswered chats weeks old; they are gone, not live (waiting, stalled): live means
    # written in the last 7 days
    $script:KeepMin = 14 * 1440
    Update-CopilotRoster $up ([int]::MaxValue)
    @($script:CopilotRows | Where-Object { -not $_.GoneAt } | ForEach-Object { $_.Act.SessionId }) | Should -Be @('aaaaaaaa-6days')
    $old = @($script:CopilotRows | Where-Object { $_.Act.SessionId -eq 'bbbbbbbb-8days' })
    $old.Count | Should -Be 1
    (New-CopilotRow $old[0] $false).STATE | Should -Match '^gone 8d'
  }
  It 'counts the megabytes still to read while it catches up, and clears the count when done' {
    Update-CopilotRoster $up 0
    $script:CopilotPending | Should -BeGreaterThan 0
    $s = $script:CopilotScan
    $s.Total | Should -BeGreaterThan 0
    $s.Done | Should -BeLessThan $s.Total
    Format-CopilotScan | Should -Match '^\d+(\.\d)?/\d+(\.\d)?MB'
    for ($n = 0; $n -lt 20 -and $script:CopilotPending; $n++) { Update-CopilotRoster $up 0 }
    $script:CopilotPending | Should -Be 0
    $script:CopilotScan | Should -BeNullOrEmpty
    Format-CopilotScan | Should -Be ''
  }
  Context 'four chats of 1 MB, one read a call, the newest first' {
    BeforeAll { function Cell { (Format-CopilotScan) -replace ' .*' } }   # without the time left
    BeforeEach {
      $root4 = Join-Path $TestDrive ([guid]::NewGuid()); $user = Join-Path $root4 'Code/User'; $env:VSCODE_APPDATA = $root4; $script:CopilotScan = $null
      foreach ($i in 0..3) { Put "dddddddd-mb$i" 1 (1 + $i / 10) 1MB }
      $chat = @(foreach ($i in 0..3) { Join-Path $user "globalStorage/emptyWindowChatSessions/dddddddd-mb$i.jsonl" })
    }
    It 'counts a chat written again once (<Count> of the 2 read so far)' -ForEach @(@{ Count = 1; Want = '2/4MB' }, @{ Count = 2; Want = '1/4MB' }) {
      Update-CopilotRoster $up 0; Cell | Should -Be '1/4MB'
      Update-CopilotRoster $up 0; Cell | Should -Be '2/4MB'
      foreach ($i in 1..$Count) { Put "dddddddd-mb$($i - 1)" 1 (0.5 + $i / 10) 1MB }
      Update-CopilotRoster $up 0; Cell | Should -Be $Want
      for ($n = 0; $n -lt 9 -and $script:CopilotPending; $n++) { Update-CopilotRoster $up 0 }
      Cell | Should -Be ''
    }
    It 'does not count a chat it could not open as read' {
      # whether this platform keeps a shared reader out of a file held with FileShare.None
      $held = [IO.File]::Open($chat[0], 'Open', 'ReadWrite', 'None')
      try {
        $enforced = $false; try { (Open-Shared $chat[0]).Dispose() } catch { $enforced = $true }
        if (-not $enforced) { Set-ItResult -Skipped -Because 'this platform does not keep a reader out of a file held with FileShare.None'; return }
        Update-CopilotRoster $up 0; Cell | Should -Be '0/4MB'
      } finally { $held.Dispose() }
      Update-CopilotRoster $up 0; Cell | Should -Be '1/4MB'
    }
    It 'counts a file no longer once reading it showed that it is no chat' {
      $at = [IO.File]::GetLastWriteTime($chat[0]); [IO.File]::WriteAllText($chat[0], 'x' * 1MB); [IO.File]::SetLastWriteTime($chat[0], $at)
      Update-CopilotRoster $up 0; Cell | Should -Be '0/3MB'
    }
    It 'counts a chat that <Case> meanwhile at its size now' -ForEach @(
      @{ Case = 'went before it was read'; Change = { Remove-Item -LiteralPath $chat[3] }; Want = '2/3MB' }
      @{ Case = 'went after it was read'; Change = { Remove-Item -LiteralPath $chat[0] }; Want = '1/3MB' }
      @{ Case = 'shrank to nearly nothing'; Change = { Put 'dddddddd-mb3' 1 1.3 }; Want = '2/3MB' }
    ) {
      Update-CopilotRoster $up 0; Cell | Should -Be '1/4MB'
      . $Change
      Update-CopilotRoster $up 0; Cell | Should -Be $Want
      for ($n = 0; $n -lt 9 -and $script:CopilotPending; $n++) { Update-CopilotRoster $up 0 }
      Cell | Should -Be ''
    }
  }
}

Describe 'Format-CopilotScan (the strip''s copilot cell)' {
  It 'shows MB read of the total, and a time left once there is a rate' {
    $script:CopilotScan = @{ Done = 35MB; Total = 120MB; Started = (Get-Date).AddSeconds(-10) }
    Format-CopilotScan | Should -Be '35/120MB ~24s'
  }
  It 'shows a tenth of a MB below 10 MB, and no time left before any is read' {
    $script:CopilotScan = @{ Done = 0; Total = 3.5MB; Started = (Get-Date) }
    Format-CopilotScan | Should -Be '0/3.5MB'
  }
  It 'shows nothing when nothing is being read' {
    $script:CopilotScan = $null
    Format-CopilotScan | Should -Be ''
  }
}

Describe 'a chat VS Code moved: one row, from the copy it writes to now' {
  # VS Code 1306698, chatSessionStore.ts: opening a folder copies every chat file to the new folder's
  # storage under the same name (the chat's id), "originals preserved at old location"; a transfer to
  # another window also keeps the id. ctop keeps one row per id, from the newest copy.
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $root = Join-Path $TestDrive 'moved'
    $user = Join-Path $root 'Code/User'
    $ws = Join-Path $user 'workspaceStorage/wsnew'
    New-Item -ItemType Directory -Force -Path $ws | Out-Null
    [IO.File]::WriteAllText((Join-Path $ws 'workspace.json'), '{"folder":"file:///home/u/opened%20later"}')
    $up = { param($p) $p -eq 'Code' }
  }
  BeforeEach { Reset-Copilot; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'lists a chat copied from the empty window into a folder once, with the folder as CWD' {
    $old = Join-Path $user 'globalStorage/emptyWindowChatSessions/dddd1111-moved.jsonl'
    $new = Join-Path $ws 'chatSessions/dddd1111-moved.jsonl'
    Write-Chat $old @(@{ kind = 0; v = (New-Session 'dddd1111-moved' @((New-Request 'a' 'started without a folder' 1))) })
    [IO.File]::SetLastWriteTime($old, (Get-Date).AddMinutes(-5))
    New-Item -ItemType Directory -Force -Path (Split-Path $new) | Out-Null
    Copy-Item $old $new
    Write-Chat $new @(@{ kind = 1; k = @('customTitle'); v = 'renamed after the move' }) -Append   # written in its new place
    Update-CopilotRoster $up
    $rows = @($script:CopilotRows | Where-Object { $_.Act.SessionId -eq 'dddd1111-moved' })
    $rows.Count | Should -Be 1
    $r = New-CopilotRow $rows[0] $false
    $r.CWD | Should -Be (Normalize-Path '/home/u/opened later')
    $r.TITLE | Should -Be 'renamed after the move'
  }
}

Describe 'a gone chat VS Code moved: its cached row follows the copy' {
  BeforeAll {
    Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
    $root = Join-Path $TestDrive 'moved-gone'
    $user = Join-Path $root 'Code/User'
    $ws = Join-Path $user 'workspaceStorage/wsnew'
    New-Item -ItemType Directory -Force -Path (Join-Path $ws 'chatSessions') | Out-Null
    [IO.File]::WriteAllText((Join-Path $ws 'workspace.json'), '{"folder":"file:///home/u/new%20folder"}')
    $down = { param($p) $false }
  }
  BeforeEach { Reset-Copilot; Reset-BuildRows; $script:KeepMin = -1; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'shows the new folder and file once the copy stands, though its content and write time are the same' {
    $old = Join-Path $user 'globalStorage/emptyWindowChatSessions/eeee2222-gone.jsonl'
    Write-Chat $old @(@{ kind = 0; v = (New-Session 'eeee2222-gone' @((New-Request 'a' 'long done' 1))) })
    $when = (Get-Date).AddDays(-2); [IO.File]::SetLastWriteTime($old, $when)
    Update-CopilotRoster $down
    $r1 = @(Build-Rows) | Where-Object { $_._SessionId -eq 'eeee2222-gone' }
    $r1.CWD | Should -Be '-'
    $new = Join-Path $ws 'chatSessions/eeee2222-gone.jsonl'
    Copy-Item $old $new; [IO.File]::SetLastWriteTime($new, $when)   # VS Code's copy: same bytes, same write time
    Update-CopilotRoster $down
    $r2 = @(Build-Rows) | Where-Object { $_._SessionId -eq 'eeee2222-gone' }
    @($r2).Count | Should -Be 1
    $r2.CWD | Should -Be (Normalize-Path '/home/u/new folder')
    $r2._Transcript | Should -Be (Get-Item $new).FullName
  }
}

Describe 'Test-NewerChatFile (which copy of a chat stands)' {
  BeforeAll {
    function F([int]$writeMin, [int]$createMin, [string]$ws) {
      $t0 = [datetime]::new(2026, 11, 10, 12, 0, 0, [DateTimeKind]::Utc)
      @{ File = [pscustomobject]@{ LastWriteTimeUtc = $t0.AddMinutes($writeMin); CreationTimeUtc = $t0.AddMinutes($createMin) }; Ws = $ws }
    }
  }
  It 'takes the one written later' { Test-NewerChatFile (F 5 0 '') (F 1 9 'ws') | Should -BeTrue }
  It 'keeps the one written later' { Test-NewerChatFile (F 1 9 'ws') (F 5 0 '') | Should -BeFalse }
  It 'takes the copy made later when both were last written at the same time (a copy can keep the original''s write time)' {
    Test-NewerChatFile (F 5 9 'wsB') (F 5 0 'wsA') | Should -BeTrue
    Test-NewerChatFile (F 5 0 'wsA') (F 5 9 'wsB') | Should -BeFalse
  }
  It 'prefers a folder''s copy to the empty window''s when the times are all the same' {
    Test-NewerChatFile (F 5 5 'ws') (F 5 5 '') | Should -BeTrue
    Test-NewerChatFile (F 5 5 '') (F 5 5 'ws') | Should -BeFalse
  }
}

# Chats are read newest first when the budget allows only one, whatever order discovery hands them over in
# (Get-CopilotChatFiles deduplicates through a hashtable, so its order is not the files' names). Within one VS Code
# product: VS Code and VS Code Insiders are still read one after the other (D32).
Describe 'Update-CopilotRoster: newest first' {
  BeforeAll {
    $root = Join-Path $TestDrive 'order'
    function Put([string]$id, [int]$ago) {
      $p = Join-Path $root "Code/User/globalStorage/emptyWindowChatSessions/$id.jsonl"
      Write-Chat $p @(@{ kind = 0; v = (New-Session $id @((New-Request 'a' $id 1 @{ response = @(@{ value = 'done' }) }))) })
      [IO.File]::SetLastWriteTime($p, (Get-Date).AddMinutes(-$ago)); $p
    }
    $oldest = Put 'aaaaaaaa-oldest' 3; $middle = Put 'mmmmmmmm-middle' 2; $newest = Put 'zzzzzzzz-newest' 1
    $down = { param($p) $false }
    function Ids { @($script:CopilotRows | ForEach-Object { $_.Act.SessionId } | Where-Object { $_ }) }
  }
  BeforeEach { Reset-Copilot; $env:VSCODE_APPDATA = $root; $savedPortable = $env:VSCODE_PORTABLE; $env:VSCODE_PORTABLE = $null }
  AfterEach { $env:VSCODE_APPDATA = $null; $env:VSCODE_PORTABLE = $savedPortable }
  It 'reads the newest chat first, then the next, when each call has time for one, from candidates handed over oldest first' {
    Mock Get-CopilotChatFiles { @($oldest, $middle, $newest | ForEach-Object { @{ File = [IO.FileInfo]::new($_); Ws = '' } }) }
    Update-CopilotRoster $down 0
    Ids | Should -Be @('zzzzzzzz-newest')
    Update-CopilotRoster $down 0
    Ids | Should -Be @('zzzzzzzz-newest', 'mmmmmmmm-middle')
  }
}

Describe 'newest live Copilot copy' {
  BeforeAll { Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } } }
  BeforeEach {
    Reset-Copilot
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache')
    $script:SortMode = 0
    $write = [datetime]::new(2026, 11, 1, 10, 15, 0, [DateTimeKind]::Utc)
    $copies = @(foreach ($product in 'Code', 'Code - Insiders') {
      $title = if ($product -eq 'Code') { 'older copy' } else { 'newer copy' }
      $file = @{ FullName = [IO.Path]::Combine($TestDrive, $product, 'shared-chat.jsonl')
                 LastWriteTime = $write; LastWriteTimeUtc = $write }
      $act = @{ SessionId = 'shared-chat'; ChatState = 1; Created = [datetime]::new(2026, 11, 1, 7, 0, 0, [DateTimeKind]::Utc)
                Ctx = 1; Cost = 1.0; Title = $title; Turns = 1 }
      @{ File = $file; Written = $write; Act = $act; GoneAt = $null; Product = $product; Running = $true }
      $write = $write.AddMinutes(5)
    })
    $older = $copies[0]; $newer = $copies[1]
  }

  It 'shows the newest live Copilot copy in <Mode> mode in both roster orders' -ForEach @(
    foreach ($mode in 'activity', 'roster', 'start', 'cost', 'ctx', 'cache') { @{ Mode = $mode } }
  ) {
    $script:SortMode = [array]::IndexOf($script:SortModes, $Mode)
    $rows = @($copies | ForEach-Object { New-CopilotRow $_ $false })
    $chosen = @(foreach ($order in $rows, $rows[1, 0]) {
      $shown = @(Sort-Rows $order)
      $shown.Count | Should -Be 1
      $shown[0]._Transcript
    })
    $chosen | Should -Be @($newer.File.FullName, $newer.File.FullName)
  }

  It 'shows the newest live Copilot copy when the older copy ranks first by <Reason> in <Mode> mode' -ForEach @(
    @{ Mode = 'activity'; Reason = 'waiting state'; Key = 'ChatState'; Value = 4 }
    @{ Mode = 'cost'; Reason = 'cost'; Key = 'Cost'; Value = 10.0 }
    @{ Mode = 'ctx'; Reason = 'context'; Key = 'Ctx'; Value = 100 }
    foreach ($mode in 'activity', 'roster', 'start', 'cost', 'ctx', 'cache') {
      @{ Mode = $mode; Reason = 'start time'; Key = 'Created'; Value = [datetime]::new(2026, 11, 1, 6, 0, 0, [DateTimeKind]::Utc) }
    }
  ) {
    $script:SortMode = [array]::IndexOf($script:SortModes, $Mode)
    $older.Act[$Key] = $Value
    $rows = @($copies | ForEach-Object { New-CopilotRow $_ $false })
    $chosen = @(foreach ($order in $rows, $rows[1, 0]) {
      $shown = @(Sort-Rows $order)
      $shown.Count | Should -Be 1
      $shown[0]._Transcript
    })
    $chosen | Should -Be @($newer.File.FullName, $newer.File.FullName)
  }

  It 'shows the newest live Copilot copy across the autumn clock change' {
    # 01:50 daylight (UTC-7) precedes 01:10 standard (UTC-8), regardless of the runner's zone.
    $older.Written = $older.File.LastWriteTime = [datetime]::new(2026, 11, 1, 1, 50, 0)
    $newer.Written = $newer.File.LastWriteTime = [datetime]::new(2026, 11, 1, 1, 10, 0)
    $older.File.LastWriteTimeUtc = [datetime]::new(2026, 11, 1, 8, 50, 0, [DateTimeKind]::Utc)
    $newer.File.LastWriteTimeUtc = [datetime]::new(2026, 11, 1, 9, 10, 0, [DateTimeKind]::Utc)
    $rows = @($copies | ForEach-Object { New-CopilotRow $_ $false })
    $chosen = @(foreach ($order in $rows, $rows[1, 0]) {
      $shown = @(Sort-Rows $order)
      $shown.Count | Should -Be 1
      $shown[0]._Transcript
    })
    $chosen | Should -Be @($newer.File.FullName, $newer.File.FullName)
  }

  It 'copies the newest live Copilot copy with t and uses it for the table, hover, peek and the title bar''s counts' {
    Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }; Mock Write-SwallowedErrors { }
    Mock Next-Input { $key = $script:CopyKey; $script:CopyKey = $null; $key }
    Mock Copy-Text { $script:CopiedChat = $text }
    Reset-BuildRows
    $older.Act.ChatState = 4
    $script:CopilotRows = $copies; $script:CopilotCliRows = @()
    $script:ReadOnly = $true; $script:FixedSize = @{ W = 100; H = 30 }
    $script:ClineAt = Get-Date; $script:CopilotAt = Get-Date; $script:CopilotCliAt = Get-Date
    $script:RowCache = New-RowCache; $script:AutoWidth = @{}
    $script:Columns = @(@{ Name = 'TITLE'; Fixed = 24; Align = 'L'; Priority = 100 })
    $script:Layouts = @('wrap', 'truncate'); $script:LayoutMode = 1
    $view = New-View
    $view.SelectedId = 'shared-chat'; $view.Hover = @{ X = 3; Y = 5 }
    try {
      $frame = Invoke-Frame $view
      $script:CopyKey = [ConsoleKeyInfo]::new('t', [ConsoleKey]::T, $false, $false, $false)
      $script:CopiedChat = $null
      Read-Keys $view $frame | Out-Null
      $script:CopiedChat | Should -BeExactly $newer.File.FullName
      $frame.Ids | Should -Be @('shared-chat')
      $frame.Lines[0].Text | Should -Match ' 1 session  ·  0 working  ·  1 idle'
      $frame.Lines[$frame.BodyY0].Text | Should -Match 'newer copy'
      ($frame.Lines -join "`n") | Should -Match '│ newer copy'
      $view.PeekId = $view.SelectedId
      $peek = Invoke-Frame $view
      ($peek.Lines -join '') -replace '\s' | Should -Match ([regex]::Escape(("CHAT FILE$($newer.File.FullName)" -replace '\s')))   # (a long path goes on in the next line)
    } finally { $script:FixedSize = $null }
  }
  # the clock set back by an hour, as it is each autumn: every wait then lasted an hour longer, and no session came or went
  It 'polls and samples on time after the clock was set back' {
    Mock Start-RosterPoll { }; Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }
    Mock Write-SwallowedErrors { }; Mock Save-ScanCache { }; Reset-BuildRows; $script:CopilotRows = @(); $script:CopilotCliRows = @()
    $script:ReadOnly = $false; $script:FixedSize = @{ W = 100; H = 30 }; $script:RowCache = New-RowCache; $script:AutoWidth = @{}
    $script:FeedOwner = $true; $script:Poll = $null; $RosterInterval = 2; $ahead = (Get-Date).AddHours(1)
    $script:PollAt = $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = $script:LastSave = $script:HistoryAt = $script:GoneCheckedAt = $ahead
    try {
      $null = Invoke-Frame (New-View)
      foreach ($f in 'Start-RosterPoll', 'Update-ClineRoster', 'Update-CopilotRoster', 'Update-CopilotCliRoster', 'Save-ScanCache') { Should -Invoke $f -Times 1 -Exactly }
      $script:HistoryAt | Should -BeLessThan $ahead.AddMinutes(-59) -Because 'ACTIVITY takes a sample'
      $script:GoneCheckedAt | Should -BeLessThan $ahead.AddMinutes(-59) -Because 'ended sessions'' transcripts are looked at'
    } finally { $script:FixedSize = $null; $script:PollAt = $null; $script:FeedOwner = $false; $script:ReadOnly = $true }
  }
  It 'asks claude as r is pressed (<Asked>), where <Case>' -ForEach @(
    @{ Asked = 1; Case = 'no answer is on its way'; Poll = $null }
    @{ Asked = 1; Case = 'its last one was to be taken again'; Poll = @{ Registry = @(); Known = $true } }
    @{ Asked = 0; Case = 'it is being asked'; Poll = @{ Proc = 1 } }
  ) {
    Mock Start-RosterPoll { }; Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }
    Mock Write-SwallowedErrors { }; Mock Build-Rows { }; Mock Format-Frame { @{} }; Reset-BuildRows
    $script:Poll = $Poll; $script:PollAt = $script:ClineAt = $script:CopilotAt = $script:CopilotCliAt = $script:HistoryAt = $script:GoneCheckedAt = Get-Date; $view = New-View; $view.Actions = @('poll')
    try { $null = Invoke-Frame $view; Should -Invoke Start-RosterPoll -Times $Asked -Exactly -ParameterFilter { $now } } finally { $script:Poll = $script:PollAt = $null }
  }
}
