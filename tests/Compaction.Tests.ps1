# Which kind the last compaction was (full, while you were away, after a break, by /compact), from the times and
# sizes Claude Code writes, and how peek and CMP's hover box say it.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  function Call([string]$ts, [string]$id) {
    '{"type":"assistant","timestamp":"' + $ts + '","message":{"id":"' + $id + '","model":"claude-opus-5-5","usage":{"input_tokens":3,"cache_creation_input_tokens":200,"cache_read_input_tokens":1000,"cache_creation":{"ephemeral_1h_input_tokens":200,"ephemeral_5m_input_tokens":0},"output_tokens":5}}}'
  }
  function Prompt([string]$ts) { '{"isSidechain":false,"type":"user","message":{"role":"user","content":"hello there"},"timestamp":"' + $ts + '"}' }
  function Result([string]$ts) { '{"isSidechain":false,"type":"user","message":{"role":"user","content":[{"tool_use_id":"t","type":"tool_result","content":"x"}]},"timestamp":"' + $ts + '"}' }
  function Boundary([string]$ts, [string]$trigger = 'auto', [string]$sizes = ',"preTokens":243522,"postTokens":23524') {
    '{"isSidechain":false,"type":"system","subtype":"compact_boundary","compactMetadata":{"trigger":"' + $trigger + '"' + $sizes + '},"timestamp":"' + $ts + '"}'
  }
  function Summary([string]$ts) { '{"isSidechain":false,"type":"user","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued"},"timestamp":"' + $ts + '"}' }
  function Scan([string[]]$lines) {
    $f = Join-Path $TestDrive "t-$([guid]::NewGuid().ToString('N')).jsonl"
    [IO.File]::WriteAllText($f, (($lines -join "`n") + "`n"))
    Update-Scan (Get-Item -LiteralPath $f) ([IO.Path]::GetFileNameWithoutExtension($f))
  }
  $script:Start = @((Prompt '2026-12-21T12:00:00.000Z'), (Call '2026-12-21T12:00:20.000Z' 'm1'))
}
Describe 'the kind of the last compaction' {
  BeforeEach { $script:ScanCache = @{}; $script:ScanVerified = @{} }
  It 'is <Want>: <Name>' -ForEach @(
    @{ Want = 'away'; Name = 'summary written after 54 min idle, used when a prompt came later (VS Code)'
       Lines = { (Prompt '2026-12-21T13:45:59.000Z'), (Boundary '2026-12-21T13:46:00.000Z'), (Summary '2026-12-21T12:54:50.000Z') } }
    @{ Want = 'away'; Name = 'written and used while idle, no prompt since (a terminal)'
       Lines = { (Boundary '2026-12-21T12:55:00.000Z'), (Summary '2026-12-21T12:55:00.100Z') } }
    @{ Want = 'full'; Name = 'mid-turn, seconds after a tool result'
       Lines = { (Result '2026-12-21T12:01:00.000Z'), (Boundary '2026-12-21T12:01:50.000Z'), (Summary '2026-12-21T12:01:50.200Z') } }
    @{ Want = 'full'; Name = 'mid-turn, after a tool that ran 40 min'
       Lines = { (Result '2026-12-21T12:40:30.000Z'), (Boundary '2026-12-21T12:41:20.000Z'), (Summary '2026-12-21T12:41:20.200Z') } }
    @{ Want = 'full'; Name = 'summary written ahead, before the last request'
       Lines = { (Result '2026-12-21T12:01:00.000Z'), (Call '2026-12-21T12:01:10.000Z' 'm2'), (Boundary '2026-12-21T12:02:00.000Z'), (Summary '2026-12-21T12:00:40.000Z') } }
    @{ Want = 'break'; Name = 'a prompt after 94 min, then the summary'
       Lines = { (Prompt '2026-12-21T13:34:00.000Z'), (Boundary '2026-12-21T13:34:01.000Z'), (Summary '2026-12-21T13:34:01.100Z') } }
    @{ Want = 'manual'; Name = '/compact after an hour idle'
       Lines = { (Prompt '2026-12-21T13:04:00.000Z'), (Boundary '2026-12-21T13:04:50.000Z' 'manual'), (Summary '2026-12-21T13:04:50.100Z') } }
    @{ Want = ''; Name = 'a trigger ctop does not know'
       Lines = { (Boundary '2026-12-21T13:04:50.000Z' 'other'), (Summary '2026-12-21T13:04:50.100Z') } }
    @{ Want = 'full'; Name = 'no summary entry yet'
       Lines = { , (Boundary '2026-12-21T12:55:00.000Z') } }
  ) {
    (Scan ($script:Start + @(& $Lines))).LastCompactKind | Should -BeExactly $Want
  }
  It 'reads the same with the regex reader' {
    Mock Get-EntryReader { 'rx' }
    $st = Scan ($script:Start + @((Prompt '2026-12-21T13:45:59.000Z'), (Boundary '2026-12-21T13:46:00.000Z'), (Summary '2026-12-21T12:54:50.000Z')))
    $st.LastCompactKind | Should -BeExactly 'away'; $st.LastCompactLeft | Should -Be 23524
  }
  It 'tells of the last one only: away, then full' {
    $st = Scan ($script:Start + @((Prompt '2026-12-21T13:45:59.000Z'), (Boundary '2026-12-21T13:46:00.000Z'), (Summary '2026-12-21T12:54:50.000Z'),
        (Call '2026-12-21T13:46:20.000Z' 'm2'), (Result '2026-12-21T13:47:00.000Z'), (Boundary '2026-12-21T13:47:50.000Z' 'auto' ',"preTokens":367000'), (Summary '2026-12-21T13:47:50.100Z')))
    $st.LastCompactKind | Should -BeExactly 'full'; $st.LastCompactIdle | Should -Be 0; $st.LastCompactLeft | Should -Be 0; $st.Compacts | Should -Be 2
  }
  It 'tells of the last one only, when that one gives no size and no time' {
    $st = Scan ($script:Start + @((Boundary '2026-12-21T13:46:00.000Z'), (Call '2026-12-21T13:46:20.000Z' 'm2'), (Boundary '' 'auto' '')))
    $st.LastCompactPreTokens | Should -Be 0; $st.LastCompactAt | Should -BeNullOrEmpty; $st.LastCompactTrigger | Should -Be 'auto'
    Format-Compactions $st | Should -BeExactly '2, the last at an unknown time, full'
  }
}
Describe 'Format-Compactions' {
  It 'takes no odd value of a saved scan for a recent one' { Test-CompactedLately @{ LastCompactAt = @{ odd = 1 } } | Should -BeFalse }
  It 'says <Want>' -ForEach @(
    @{ Act = @{ Compacts = 2; LastCompactKind = 'full'; LastCompactPreTokens = 366452; LastCompactLeft = 18187 }; Want = '2, the last 5m ago, full: 366K → 18K tokens' }
    @{ Act = @{ Compacts = 1; LastCompactKind = 'away'; LastCompactIdle = 54.5; LastCompactPreTokens = 243522; LastCompactLeft = 23524 }
       Want = '1, 5m ago, while you were away: 244K → 24K tokens. Claude Code wrote the summary 54m after the last request, before the prompt cache expired, so that coming back costs less' }
    @{ Act = @{ Compacts = 1; LastCompactKind = 'away'; LastCompactIdle = 130; LastCompactPreTokens = 243522; LastCompactLeft = 23524 }
       Want = '1, 5m ago, while you were away: 244K → 24K tokens. Claude Code wrote the summary 2h after the last request, so that coming back costs less' }
    @{ Act = @{ Compacts = 3; LastCompactKind = 'break'; LastCompactIdle = 94; LastCompactPreTokens = 475728; LastCompactLeft = 73798 }; Want = '3, the last 5m ago, after a break of 1h: 476K → 74K tokens' }
    @{ Act = @{ Compacts = 1; LastCompactKind = 'manual'; LastCompactPreTokens = 592301 }; Want = '1, 5m ago, by /compact: 592K tokens' }
    @{ Act = @{ Compacts = 1; LastCompactPreTokens = 100000 }; Want = '1, 5m ago at 100K tokens' }
    @{ Act = @{ Compacts = 1; LastCompactKind = 'full' }; Want = '1, 5m ago, full' }
  ) {
    $Act.LastCompactAt = (Get-Date).AddMinutes(-5.2)
    Format-Compactions $Act | Should -BeExactly $Want
    (Get-HoverParts ([pscustomobject]@{ NAME = 'a'; CMP = "$($Act.Compacts)"; _Act = $Act }) 'CMP').Value | Should -BeExactly $Want
  }
  It 'is explained in help within 80 columns (<_>)' -ForEach 'CTX', 'CMP', 'COST Σ', 'TURNS', 'TURN', 'LAST WRITE', 'AGE' {
    $name = $_   # help indents a meaning by 17 cells
    @(Get-ColumnDescriptions | Where-Object { $_.Name -eq $name })[0].Meaning | ForEach-Object { Get-CellWidth $_ | Should -BeLessOrEqual 62 -Because $_ }
  }
  It 'has no value on the hover box of a session never compacted' {
    (Get-HoverParts ([pscustomobject]@{ NAME = 'a'; CMP = ''; _Act = @{ Compacts = 0 } }) 'CMP').Value | Should -BeExactly '-'
  }
}
