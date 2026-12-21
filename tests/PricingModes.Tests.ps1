# Three billing modes the API records on each call, in its usage (pricing page and fast mode page, read 2026-11-30):
#   "speed":"fast"          the model's fast rates (2x: $8/$40 Opus 5.5, $16/$80 Fable / Mythos 5.2, $10/$50 Opus 5,
#                           and Opus 4.8 until its fast mode ended on 2026-11-30), the cache multipliers on top
#   "inference_geo":"us"    1.1x every kind of token, fast mode included
#   "service_tier":"batch"  half price, the cache multipliers stacking with it
# A call at fast speed on a standard id is priced as <id>-fast, the id Microsoft Foundry gives its fast deployments.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'fast mode on a standard id, US-only inference and the Batch API' {
  BeforeAll {
    # the table, its version and the scan version as ctop.ps1 assigns them
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    foreach ($a in $ast.EndBlock.Statements) {
      if ($a -is [System.Management.Automation.Language.AssignmentStatementAst] -and $a.Left.Extent.Text -in '$script:Pricing', '$script:PriceVer', '$script:ScanVer') {
        . ([scriptblock]::Create($a.Extent.Text))
      }
    }
    $script:BuiltIn = $script:Pricing
    $script:CacheDays = 2
    $script:KeepReader = Get-EntryReader
    # one call. $tokens: input, 5-minute write, 1-hour write, cache read, output. $modes: members of the usage, as JSON text
    function Write-Call([string]$model, [string]$modes, [long[]]$tokens = @(1000000, 1000000, 1000000, 1000000, 1000000)) {
      $at = [datetime]::UtcNow.AddMinutes(-10).ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture)
      $f = Join-Path $TestDrive "mode-$([guid]::NewGuid().ToString('N')).jsonl"
      $usage = '"input_tokens":' + $tokens[0] + ',"cache_creation_input_tokens":' + ($tokens[1] + $tokens[2]) + ',"cache_read_input_tokens":' + $tokens[3] +
        ',"cache_creation":{"ephemeral_1h_input_tokens":' + $tokens[2] + ',"ephemeral_5m_input_tokens":' + $tokens[1] + '},"output_tokens":' + $tokens[4] + $(if ($modes) { ',' + $modes })
      [IO.File]::WriteAllText($f, '{"type":"assistant","timestamp":"' + $at + '","message":{"id":"msg_1","model":"' + $model + '","content":[{"type":"text","text":"done"}],"usage":{' + $usage + '}}}' + "`n")
      Get-Item -LiteralPath $f
    }
    function Use-Reader([string]$reader) {
      if ($reader -eq 'cs' -and $script:KeepReader -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return $false }
      $script:EntryReader = $reader; $true
    }
  }
  BeforeEach { $script:Pricing = $script:BuiltIn; $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{} }
  AfterEach { $script:EntryReader = $script:KeepReader }
  AfterAll { $script:Pricing = $null }
  BeforeDiscovery {
    $fast = '"speed":"fast"'; $us = '"inference_geo":"us"'; $batch = '"service_tier":"batch"'
    # dollars for 1M tokens of each kind: input + 5-minute write + 1-hour write + cache read + output
    $totals = @(
      @{ Model = 'claude-opus-5-5';   Case = 'fast';                      Modes = $fast;        Total = 74.4 }     # 8 + 10 + 16 + 0.40 + 40
      @{ Model = 'claude-opus-5-6';   Case = 'fast';                      Modes = $fast;        Total = 74.4 }     # as Opus 5.5
      @{ Model = 'claude-opus-5-6';   Case = 'standard speed';            Modes = '"speed":"standard"'; Total = 37.2 }    # 4 + 5 + 8 + 0.20 + 20
      @{ Model = 'claude-fable-5-2';  Case = 'fast';                      Modes = $fast;        Total = 148.4 }    # 16 + 20 + 32 + 0.40 + 80
      @{ Model = 'claude-mythos-5-2'; Case = 'fast';                      Modes = $fast;        Total = 148.4 }
      @{ Model = 'claude-opus-5';     Case = 'fast';                      Modes = $fast;        Total = 93.5 }     # 10 + 12.50 + 20 + 1 + 50
      @{ Model = 'claude-opus-4-8';   Case = 'fast (before 30 Nov 2026)'; Modes = $fast;        Total = 93.5 }
      @{ Model = 'claude-opus-5';     Case = 'standard speed';            Modes = '"speed":"standard"'; Total = 46.75 }   # 5 + 6.25 + 10 + 0.50 + 25
      @{ Model = 'claude-sonnet-5-5'; Case = 'fast, a model with no fast rate (its standard rates)'; Modes = $fast; Total = 18.6 }   # 2 + 2.50 + 4 + 0.10 + 10
      @{ Model = 'claude-opus-5-5';   Case = 'US-only';                   Modes = $us;          Total = 40.92 }    # 37.20 x 1.1
      @{ Model = 'claude-sonnet-5-5'; Case = 'US-only';                   Modes = $us;          Total = 20.46 }    # 18.60 x 1.1
      @{ Model = 'claude-haiku-5-5';  Case = 'US-only, over 100K';        Modes = $us;          Total = 5.1425 }   # (0.50 + 0.625 + 1 + 0.05 + 2.50) x 1.1
      @{ Model = 'claude-opus-5-5';   Case = 'batch';                     Modes = $batch;       Total = 18.6 }     # 37.20 / 2
      @{ Model = 'claude-fable-5-2';  Case = 'batch';                     Modes = $batch;       Total = 37.1 }     # 74.20 / 2
      @{ Model = 'claude-opus-5-5';   Case = 'US-only and fast';          Modes = "$fast,$us";  Total = 81.84 }    # 74.40 x 1.1
      @{ Model = 'claude-fable-5-2';  Case = 'US-only and fast';          Modes = "$fast,$us";  Total = 163.24 }   # 148.40 x 1.1
      @{ Model = 'claude-opus-5-5';   Case = 'US-only and batch';         Modes = "$us,$batch"; Total = 20.46 }    # 37.20 x 1.1 / 2
      @{ Model = 'claude-opus-5-5';   Case = 'none of the fields';        Modes = '';           Total = 37.2 }     # 4 + 5 + 8 + 0.20 + 20: as before
      @{ Model = 'claude-opus-5-5';   Case = 'the fields at their defaults'; Modes = '"speed":"standard","inference_geo":"global","service_tier":"standard"'; Total = 37.2 }
      @{ Model = 'claude-opus-5-5';   Case = 'the fields null';           Modes = '"speed":null,"inference_geo":null,"service_tier":null'; Total = 37.2 }
      @{ Model = 'claude-opus-5-5';   Case = 'the fields not strings, or in another case'; Modes = '"speed":true,"inference_geo":"US","service_tier":["batch"]'; Total = 37.2 }
      @{ Model = 'claude-opus-5-5-fast'; Case = 'fast on a fast id (doubled once)'; Modes = $fast; Total = 74.4 }
      # a dated id: the date stays before -fast
      @{ Model = 'claude-opus-5-5-20260901';  Case = 'fast, a dated id'; Modes = $fast; Total = 74.4 }
      @{ Model = 'claude-fable-5-2-20261101'; Case = 'fast, a dated id'; Modes = $fast; Total = 148.4 }
      @{ Model = 'claude-opus-5-20260601';    Case = 'fast, a dated id'; Modes = $fast; Total = 93.5 }
      # no fast rate: the id's own row, not the one <id>-fast happens to fall to (opus-4$ is $15/$75; opus- is $5/$25)
      @{ Model = 'claude-opus-4';     Case = 'fast, a model with no fast rate and a row of its own'; Modes = $fast; Total = 140.25 }   # 15 + 18.75 + 30 + 1.50 + 75
      @{ Model = 'claude-opus-4-1';   Case = 'fast, a model with no fast rate and a row of its own'; Modes = $fast; Total = 140.25 }
    )
    $script:modeCases = foreach ($r in 'cs', 'rx') { foreach ($c in $totals) { $c + @{ Reader = $r } } }
    # each kind of token alone, on claude-opus-5-5 ($4 / $5 / $8 / $0.20 / $20 per million)
    $kinds = 'input', '5-minute write', '1-hour write', 'cache read', 'output'
    $each = @(
      @{ Case = 'fast';             Modes = $fast;        Rates = 8, 10, 16, 0.4, 40 }
      @{ Case = 'US-only';          Modes = $us;          Rates = 4.4, 5.5, 8.8, 0.22, 22 }
      @{ Case = 'batch';            Modes = $batch;       Rates = 2, 2.5, 4, 0.1, 10 }
      @{ Case = 'US-only and fast'; Modes = "$fast,$us";  Rates = 8.8, 11, 17.6, 0.44, 44 }
    )
    $script:kindCases = foreach ($r in 'cs', 'rx') { foreach ($c in $each) { for ($i = 0; $i -lt 5; $i++) {
      $t = @(0, 0, 0, 0, 0); $t[$i] = 1000000
      @{ Reader = $r; Case = $c.Case; Modes = $c.Modes; Kind = $kinds[$i]; Tokens = $t; Dollars = $c.Rates[$i] }
    } } }
  }
  It 'prices <Model>, <Case>, at <Total> dollars for 1M tokens of each kind (<Reader> reader)' -ForEach $script:modeCases {
    if (-not (Use-Reader $Reader)) { return }
    [math]::Round((Update-Scan (Write-Call $Model $Modes) "m-$([guid]::NewGuid())").Cost, 6) | Should -Be $Total
  }
  It 'prices 1M <Kind> tokens of claude-opus-5-5, <Case>, at <Dollars> dollars (<Reader> reader)' -ForEach $script:kindCases {
    if (-not (Use-Reader $Reader)) { return }
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' $Modes $Tokens) "k-$([guid]::NewGuid())").Cost, 6) | Should -Be $Dollars
  }
  It 'takes a usage written twice from the last one, its modes with it (CtopJson)' {
    if (-not (Use-Reader 'cs')) { return }
    $f = Join-Path $TestDrive "twice-$([guid]::NewGuid().ToString('N')).jsonl"
    $u = '"input_tokens":1000000,"output_tokens":0'
    [IO.File]::WriteAllText($f, '{"type":"assistant","message":{"id":"msg_1","model":"claude-opus-5-5","usage":{' + $u + ',"speed":"fast","inference_geo":"us","service_tier":"batch"},"usage":{' + $u + '}}}' + "`n")
    [math]::Round((Update-Scan (Get-Item -LiteralPath $f) 'twice').Cost, 6) | Should -Be 4
  }
  It 'prices each call by its own modes, in one transcript (<Reader> reader)' -ForEach @(@{ Reader = 'cs' }, @{ Reader = 'rx' }) {
    if (-not (Use-Reader $Reader)) { return }
    $f = Join-Path $TestDrive "mix-$([guid]::NewGuid().ToString('N')).jsonl"
    $line = { param($id, $modes) '{"type":"assistant","message":{"id":"' + $id + '","model":"claude-opus-5-5","usage":{"input_tokens":1000000,"output_tokens":0' + $modes + '}}}' }
    [IO.File]::WriteAllText($f, (@((& $line 'a' ',"speed":"fast"'), (& $line 'b' ''), (& $line 'c' ',"service_tier":"batch"'), (& $line 'd' ',"inference_geo":"us"')) -join "`n") + "`n")
    [math]::Round((Update-Scan (Get-Item -LiteralPath $f) "mix-$Reader").Cost, 6) | Should -Be 18.4   # 8 + 4 + 2 + 4.40
  }
  # RECACHE and peek's next turn: the next call is priced as the one that set the cache was
  It 'prices RECACHE and peek''s next turn by the speed and geography of the call that set the cache (<Case>)' -ForEach @(
    @{ Case = 'fast';             Modes = '"speed":"fast"';                      Cold = '$3.52'; Peek = 'next turn ≈ $0.09 warm, $3.52 cold (220K tokens)' }   # 220K x $16, x $0.40
    @{ Case = 'US-only';          Modes = '"inference_geo":"us"';                Cold = '$1.94'; Peek = 'next turn ≈ $0.05 warm, $1.94 cold (220K tokens)' }   # 220K x $8.80, x $0.22
    @{ Case = 'US-only and fast'; Modes = '"speed":"fast","inference_geo":"us"'; Cold = '$3.87'; Peek = 'next turn ≈ $0.10 warm, $3.87 cold (220K tokens)' }   # 220K x $17.60, x $0.44
    @{ Case = 'none';             Modes = '';                                    Cold = '$1.76'; Peek = 'next turn ≈ $0.04 warm, $1.76 cold (220K tokens)' }
  ) {
    $act = Get-LastAction (Write-Call 'claude-opus-5-5' $Modes @(20000, 0, 200000, 0, 5)) "rc-$([guid]::NewGuid())"
    $cache = Get-CacheState $act (Get-Date)
    Format-CacheCost $cache (Get-PriceModel $act) | Should -Be $Cold
    Format-CachePeek $cache (Get-PriceModel $act) | Should -Match ([regex]::Escape($Peek))
  }
  It 'prices a fast call by a pricing file''s rule for <id>-fast, and by the id''s own rule where the file has none' {
    $std = '{"Match":"^claude-opus-5-5$","In":4,"W5":5,"W1h":8,"Read":0.2,"Out":20}'
    $f = Join-Path $TestDrive 'withfast.json'; [IO.File]::WriteAllText($f, '[{"Match":"^claude-opus-5-5-fast$","In":9,"W5":9,"W1h":9,"Read":9,"Out":9},' + $std + ']')
    $script:Pricing = (Import-PricingFile $f).Table
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' '"speed":"fast"') 'pf1').Cost, 6) | Should -Be 45
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' '"speed":"fast","inference_geo":"us"') 'pf2').Cost, 6) | Should -Be 49.5 -Because 'US-only is 1.1x the file''s rates too'
    $f = Join-Path $TestDrive 'nofast.json'; [IO.File]::WriteAllText($f, "[$std]")
    $script:Pricing = (Import-PricingFile $f).Table
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' '"speed":"fast"') 'pf3').Cost, 6) | Should -Be 37.2 -Because 'a file with no fast rule still prices the call, at the id''s rates'
  }
  # a fast rule limited to short prompts, and the id's own rule for any length: a long fast call falls to the id's rule
  It 'prices a fast call too long for the pricing file''s fast rule by the id''s own rule, in COST and RECACHE' {
    $f = Join-Path $TestDrive 'tiered.json'
    [IO.File]::WriteAllText($f, '[{"Match":"^claude-opus-5-5-fast$","MaxPrompt":100000,"In":9,"W5":9,"W1h":9,"Read":9,"Out":9},{"Match":"^claude-opus-5-5$","In":4,"W5":5,"W1h":8,"Read":0.2,"Out":20}]')
    $script:Pricing = (Import-PricingFile $f).Table
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' '"speed":"fast"') 'tier1').Cost, 6) | Should -Be 37.2 -Because 'a 4M-token prompt is past the fast rule''s 100K'
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' '"speed":"fast"' @(10000, 0, 0, 0, 0)) 'tier2').Cost, 6) | Should -Be 0.09 -Because 'a 10K prompt is within it'
    $act = Get-LastAction (Write-Call 'claude-opus-5-5' '"speed":"fast"' @(20000, 0, 200000, 0, 5)) 'tier3'
    Format-CacheCost (Get-CacheState $act (Get-Date)) (Get-PriceModel $act) | Should -Be '$1.76' -Because '220K is past the fast rule: the id''s 1-hour write price'
  }
  # first match wins, as everywhere in the table: a broader rule above the fast rule fits <id>-fast first, and it is
  # no fast rule (it fits the plain id too), so the id's own row prices the call
  It 'prices a fast call by <Row> when the pricing file has <Order>' -ForEach @(
    @{ Order = 'a broader rule above the fast rule'; Row = 'the id''s own row'; Dollars = 4
       Json = '[{"Match":"^claude-opus-5-5$","In":4,"W5":4,"W1h":4,"Read":4,"Out":4},{"Match":"^claude-opus-5-5","In":7,"W5":7,"W1h":7,"Read":7,"Out":7},{"Match":"^claude-opus-5-5-fast$","In":9,"W5":9,"W1h":9,"Read":9,"Out":9}]' }
    @{ Order = 'the fast rule above a broader rule'; Row = 'the fast rule'; Dollars = 9
       Json = '[{"Match":"^claude-opus-5-5$","In":4,"W5":4,"W1h":4,"Read":4,"Out":4},{"Match":"^claude-opus-5-5-fast$","In":9,"W5":9,"W1h":9,"Read":9,"Out":9},{"Match":"^claude-opus-5-5","In":7,"W5":7,"W1h":7,"Read":7,"Out":7}]' }
  ) {
    $f = Join-Path $TestDrive "order-$([guid]::NewGuid().ToString('N')).json"; [IO.File]::WriteAllText($f, $Json)
    $script:Pricing = (Import-PricingFile $f).Table
    [math]::Round((Update-Scan (Write-Call 'claude-opus-5-5' '"speed":"fast"' @(1000000, 0, 0, 0, 0)) "o-$([guid]::NewGuid())").Cost, 6) | Should -Be $Dollars
  }
  It 'leaves a fast id unpriced by a pricing file with no rule for it, as before' {
    $f = Join-Path $TestDrive 'plainonly.json'; [IO.File]::WriteAllText($f, '[{"Match":"^claude-opus-5-5$","In":4,"W5":5,"W1h":8,"Read":0.2,"Out":20}]')
    $script:Pricing = (Import-PricingFile $f).Table
    (Update-Scan (Write-Call 'claude-opus-5-5-fast' '') 'foundry').Cost | Should -Be 0
  }
  # the cache's speed is the speed of the call that set it, whether or not that call's line names a model
  It 'prices RECACHE by the last call''s own speed when its line has no model (<Case>)' -ForEach @(
    @{ Case = 'standard, then fast'; First = '';                Second = ',"speed":"fast"'; Cold = '$3.52' }
    @{ Case = 'fast, then standard'; First = ',"speed":"fast"'; Second = '';                Cold = '$1.76' }
  ) {
    $usage = '"usage":{"input_tokens":20000,"cache_creation_input_tokens":200000,"cache_read_input_tokens":0,"cache_creation":{"ephemeral_1h_input_tokens":200000,"ephemeral_5m_input_tokens":0},"output_tokens":5'
    $at = { param($m) [datetime]::UtcNow.AddMinutes(-$m).ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture) }
    $f = Join-Path $TestDrive "nomodel-$([guid]::NewGuid().ToString('N')).jsonl"
    [IO.File]::WriteAllText($f, ('{"type":"assistant","timestamp":"' + (& $at 10) + '","message":{"id":"msg_1","model":"claude-opus-5-5","content":[],' + $usage + $First + '}}}') + "`n" +
      ('{"type":"assistant","timestamp":"' + (& $at 8) + '","message":{"id":"msg_2","content":[],' + $usage + $Second + '}}}') + "`n")
    $act = Get-LastAction (Get-Item -LiteralPath $f) "nm-$([guid]::NewGuid())"
    $act.CacheModel | Should -Be 'claude-opus-5-5'
    Format-CacheCost (Get-CacheState $act (Get-Date)) (Get-PriceModel $act) | Should -Be $Cold
  }
  It 'does not reuse a scan saved before the modes were read (ScanVer 14)' {
    $script:ScanVer | Should -BeGreaterThan 14
    $script:ScanCachePath = Join-Path $TestDrive "cache-$([guid]::NewGuid()).json"
    $e = @{ Path = '/x.jsonl'; Head = 'AAAA'; Used = (Get-Date).ToUniversalTime().Ticks; PriceVer = $script:PriceVer; ScanVer = 14; ToolCounts = @{}; Cost = 1.5 }
    [IO.File]::WriteAllText($script:ScanCachePath, (@{ k1 = $e } | ConvertTo-Json -Depth 5))
    Load-ScanCache
    $script:ScanCache.Count | Should -Be 0
  }
}
