# The thinking level (effort) a session ran at, in peek and the MODEL hover box: Claude Code writes it on each
# assistant line ("effort", Claude Code 2.1.332, seen 2026-11-30); VS Code records the model picker's
# setting on each Copilot chat request (modelConfiguration.reasoningEffort); Copilot CLI's was read already.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:Pricing = @(@{ Match = 'opus'; In = 4; Out = 20; Read = 0.2; W5 = 5; W1h = 8 })
  $script:Color = $false
  function Reply([string]$model, [string]$effort, [string]$id = 'msg_1') {
    $e = if ($null -ne $effort) { ',"effort":"' + $effort + '"' } else { '' }
    '{"type":"assistant","timestamp":"2026-11-30T12:00:00.000Z"' + $e + ',"message":{"id":"' + $id + '","model":"' + $model + '","content":[{"type":"text","text":"done"}],"usage":{"input_tokens":3,"output_tokens":5,"cache_read_input_tokens":1000,"cache_creation_input_tokens":0}}}'
  }
  function Prompt { '{"type":"user","timestamp":"2026-11-30T12:00:00.000Z","message":{"role":"user","content":"go on"}}' }
  function Act([string[]]$lines) {
    $script:TailCache = @{}; $script:ScanCache = @{}; $script:ScanVerified = @{}
    $f = Join-Path $TestDrive "t-$([guid]::NewGuid().ToString('N')).jsonl"
    [IO.File]::WriteAllText($f, (($lines -join "`n") + "`n"))
    Get-LastAction (Get-Item -LiteralPath $f) ([guid]::NewGuid().ToString())
  }
}

Describe 'Get-LastAction: the thinking level of a Claude Code session' {
  It 'is the newest reply''s effort' {
    (Act @((Prompt), (Reply 'claude-opus-5-5' 'medium' 'a'), (Prompt), (Reply 'claude-opus-5-5' 'xhigh' 'b'))).Effort | Should -Be 'xhigh'
  }
  It 'is empty for a transcript that records none (older Claude Code)' {
    $line = (Reply 'claude-opus-5-5' $null)
    (Act @((Prompt), $line)).Effort | Should -Be ''
  }
  It 'is the newest real reply''s, of the model shown, when the newest entry is synthetic' {
    $syn = '{"type":"assistant","timestamp":"2026-11-30T12:01:00.000Z","message":{"id":"syn","model":"<synthetic>","content":[{"type":"text","text":"API Error: overloaded"}],"usage":{"input_tokens":0,"output_tokens":0}}}'
    $a = Act @((Prompt), (Reply 'claude-opus-5-5' 'high'), (Prompt), $syn)
    $a.Model | Should -Be 'opus-5-5'
    $a.Effort | Should -Be 'high'
  }
  It 'is the newest real reply''s even when more than the 256 KB tail lies between it and a synthetic entry' {
    $big = '{"type":"user","timestamp":"2026-11-30T12:00:30.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"' + ('x' * 300000) + '"}]}}'
    $syn = '{"type":"assistant","timestamp":"2026-11-30T12:01:00.000Z","message":{"id":"syn","model":"<synthetic>","content":[{"type":"text","text":"API Error: overloaded"}],"usage":{"input_tokens":0,"output_tokens":0}}}'
    $a = Act @((Prompt), (Reply 'claude-opus-5-5' 'xhigh'), $big, $syn)
    $a.Model | Should -Be 'opus-5-5'
    $a.Effort | Should -Be 'xhigh'
  }
  It 'is the scanned reply''s when the newest entry is a prompt after more than the 256 KB tail of other lines' {
    $big = '{"type":"user","timestamp":"2026-11-30T12:00:30.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"' + ('x' * 300000) + '"}]}}'
    $a = Act @((Prompt), (Reply 'claude-opus-5-5' 'medium'), $big, (Prompt))
    $a.Model | Should -Be 'opus-5-5'
    $a.Effort | Should -Be 'medium'
  }
  It 'reads the level the same with the regex reader (no C# compiler)' {
    $line = Reply 'claude-opus-5-5' 'xhigh'
    $e = Read-EntryRx $line
    $e.Effort | Should -Be 'xhigh'
    $e.Model | Should -Be 'claude-opus-5-5'
  }
  It 'ignores an effort that is not a string' {
    $line = (Reply 'claude-opus-5-5' 'x') -replace '"effort":"x"', '"effort":{"level":"high"}'
    (Act @((Prompt), $line)).Effort | Should -Be ''
  }
}

Describe 'Get-ChatSummary: the thinking level of a Copilot chat' {
  It 'is the last request''s model picker setting' {
    $s = [pscustomobject]@{ sessionId = 's'; requests = @(
      [pscustomobject]@{ modelId = 'anthropic/Anthropic/claude-opus-5-5'; modelConfiguration = [pscustomobject]@{ reasoningEffort = 'medium' } }
      [pscustomobject]@{ modelId = 'anthropic/Anthropic/claude-opus-5-5'; modelConfiguration = [pscustomobject]@{ reasoningEffort = 'high' } }) }
    (Get-ChatSummary $s).Effort | Should -Be 'high'
  }
  It 'is empty when the request records none' {
    $s = [pscustomobject]@{ sessionId = 's'; requests = @([pscustomobject]@{ modelId = 'copilot/gpt-5' }) }
    (Get-ChatSummary $s).Effort | Should -Be ''
  }
}

Describe 'the thinking level in peek and the MODEL hover box' {
  It 'is a THINKING line of its own in peek, and no line when there is no level' {
    Get-PeekThinkingLine @{ Effort = 'xhigh' } | Should -Be '  THINKING     xhigh'
    Get-PeekThinkingLine @{ Effort = '' } | Should -BeNullOrEmpty
    Get-PeekThinkingLine $null | Should -BeNullOrEmpty
  }
  It 'cleans a level of terminal codes and cuts a long one short' {
    Get-ThinkingLevel @{ Effort = "hi$([char]27)[31mgh" } | Should -Be 'high'
    (Get-ThinkingLevel @{ Effort = ('x' * 40) }).Length | Should -Be 24
  }
  It 'moves THINKING onto the MODEL line in a short window, or leaves its line, for peek to scroll to, where it does not fit' {
    $lines = @('  title', '  CTX          5K tokens in context      MODEL opus-5-5      BRANCH main', '  THINKING     high', '  EVENTS       x')
    $same = (Fit-Peek $lines 80 5).Lines   # the bottom line aside, 4
    $same | Should -Be $lines
    # as Copilot CLI's peek on main showed it: "(high effort)" after the model, before BRANCH (86 cells)
    $fit = (Fit-Peek $lines 90 4).Lines
    $fit | Should -Be @('  title', '  CTX          5K tokens in context      MODEL opus-5-5 (high effort)      BRANCH main', '  EVENTS       x')
    $narrow = (Fit-Peek $lines 80 4).Lines
    $narrow | Should -Be $lines -Because 'the CTX line would go on in a second one: no line is won'
    # a CTX line that goes on in a second line has room for the level there
    $two = (Fit-Peek $lines 60 5).Lines
    $two.Count | Should -Be 4
    ($two -join ' ') -replace '\s+', ' ' | Should -Match 'MODEL opus-5-5 \(high effort\) BRANCH main EVENTS'
  }
  It 'shows the level in the MODEL box' {
    $r = [pscustomobject]@{ NAME = 'a'; MODEL = 'opus-5-5'; _Act = @{ Effort = 'high' } }
    (Get-HoverParts $r 'MODEL').Value | Should -Be 'opus-5-5 · thinking high'
    $r._Act = @{ Effort = '' }
    (Get-HoverParts $r 'MODEL').Value | Should -Be 'opus-5-5'
  }
}
