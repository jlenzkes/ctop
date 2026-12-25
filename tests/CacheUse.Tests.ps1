# Peek's CACHE USE line: how much of a Claude Code session's prompt was read from the prompt cache, and what that
# saved at list price, net of what the cache cost to write: reads save (input - read price) a token, writes cost
# (write - input price) a token more than plain input would have.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'what the prompt cache saved' {
  BeforeAll {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    foreach ($a in $ast.EndBlock.Statements) {
      if ($a -is [System.Management.Automation.Language.AssignmentStatementAst] -and $a.Left.Extent.Text -in '$script:Pricing', '$script:PriceVer', '$script:ScanVer') {
        . ([scriptblock]::Create($a.Extent.Text))
      }
    }
    $script:BuiltIn = $script:Pricing
    $script:CacheDays = 2
    $script:KeepReader = Get-EntryReader
    # $tokens: input, 5-minute write, 1-hour write, cache read, output
    function New-Line([string]$id, [string]$model, [long[]]$tokens, [string]$modes = '') {
      $at = [datetime]::UtcNow.AddMinutes(-10).ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture)
      '{"type":"assistant","timestamp":"' + $at + '","message":{"id":"' + $id + '","model":"' + $model + '","content":[{"type":"text","text":"done"}],"usage":{"input_tokens":' + $tokens[0] +
        ',"cache_creation_input_tokens":' + ($tokens[1] + $tokens[2]) + ',"cache_read_input_tokens":' + $tokens[3] + ',"cache_creation":{"ephemeral_1h_input_tokens":' + $tokens[2] +
        ',"ephemeral_5m_input_tokens":' + $tokens[1] + '},"output_tokens":' + $tokens[4] + $(if ($modes) { ',' + $modes }) + '}}}'
    }
    function Write-Lines([string[]]$lines) {
      $f = Join-Path $TestDrive "use-$([guid]::NewGuid().ToString('N')).jsonl"
      [IO.File]::WriteAllText($f, ($lines -join "`n") + "`n")
      Get-Item -LiteralPath $f
    }
  }
  BeforeEach { $script:Pricing = $script:BuiltIn; $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{} }
  AfterEach { $script:EntryReader = $script:KeepReader }
  AfterAll { $script:Pricing = $null }

  # claude-opus-5-5: input $4, 5-minute write $5, 1-hour write $8, read $0.20 per million
  It 'counts <Case> as <Saved> dollars saved (<Reader> reader)' -ForEach @(
    foreach ($r in 'cs', 'rx') {
      @{ Reader = $r; Case = '1M read';                           Tokens = 0, 0, 0, 1000000, 0;             Modes = ''; Saved = 3.8 }     # 4 - 0.20
      @{ Reader = $r; Case = '1M written for 5 minutes';          Tokens = 0, 1000000, 0, 0, 0;             Modes = ''; Saved = -1 }      # 4 - 5
      @{ Reader = $r; Case = '1M written for 1 hour';             Tokens = 0, 0, 1000000, 0, 0;             Modes = ''; Saved = -4 }      # 4 - 8
      @{ Reader = $r; Case = '2M read after 1M written (1 hour)'; Tokens = 0, 0, 1000000, 2000000, 0;       Modes = ''; Saved = 3.6 }     # 7.60 - 4
      @{ Reader = $r; Case = 'input and output alone';            Tokens = 1000000, 0, 0, 0, 1000000;       Modes = ''; Saved = 0 }
      @{ Reader = $r; Case = '1M read, fast and US-only';         Tokens = 0, 0, 0, 1000000, 0;             Modes = '"speed":"fast","inference_geo":"us"'; Saved = 8.36 }   # (8 - 0.40) x 1.1
      @{ Reader = $r; Case = '1M read, batch';                    Tokens = 0, 0, 0, 1000000, 0;             Modes = '"service_tier":"batch"'; Saved = 1.9 }
    }
  ) {
    if ($Reader -eq 'cs' -and $script:KeepReader -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
    $script:EntryReader = $Reader
    $st = Update-Scan (Write-Lines @(New-Line 'msg_1' 'claude-opus-5-5' $Tokens $Modes)) "s-$([guid]::NewGuid())"
    [math]::Round($st.CacheSaved, 6) | Should -Be $Saved
  }
  It 'counts a call once, however many lines it is written as, and each call at its own model''s prices' {
    $a = New-Line 'msg_1' 'claude-opus-5-5' @(0, 0, 0, 1000000, 0)       # 3.80
    $b = New-Line 'msg_2' 'claude-fable-5-2' @(0, 0, 0, 1000000, 0)      # 8 - 0.20 = 7.80
    $st = Update-Scan (Write-Lines @($a, $a, $b, $b, $a)) 'once'
    [math]::Round($st.CacheSaved, 6) | Should -Be 11.6
  }
  # most lines of a reply say what the line before them did: one of those is passed over
  It 'takes a reply''s last line where that says something else (<Case>)' -ForEach @(
    foreach ($r in 'cs', 'rx') {
      @{ Reader = $r; Case = 'more output';    Last = @(0, 0, 0, 1000000, 1000000); Model = 'claude-opus-5-5'; Modes = ''; Cost = 20.2 }
      @{ Reader = $r; Case = 'more read';      Last = @(0, 0, 0, 2000000, 0); Model = 'claude-opus-5-5'; Modes = ''; Cost = 0.4 }
      @{ Reader = $r; Case = 'another model';  Last = @(0, 0, 0, 1000000, 0); Model = 'claude-opus-5-6'; Modes = ''; Cost = 0.2 }
      @{ Reader = $r; Case = 'fast mode';      Last = @(0, 0, 0, 1000000, 0); Model = 'claude-opus-5-5'; Modes = '"speed":"fast"'; Cost = 0.4 }
      @{ Reader = $r; Case = 'US only';        Last = @(0, 0, 0, 1000000, 0); Model = 'claude-opus-5-5'; Modes = '"inference_geo":"us"'; Cost = 0.22 }
      @{ Reader = $r; Case = 'the Batch API';  Last = @(0, 0, 0, 1000000, 0); Model = 'claude-opus-5-5'; Modes = '"service_tier":"batch"'; Cost = 0.1 }
      @{ Reader = $r; Case = 'the same again'; Last = @(0, 0, 0, 1000000, 0); Model = 'claude-opus-5-5'; Modes = ''; Cost = 0.2 }
    }
  ) {
    if ($Reader -eq 'cs' -and $script:KeepReader -ne 'cs') { Set-ItResult -Skipped -Because 'CtopJson does not compile here'; return }
    $script:EntryReader = $Reader; $a = New-Line 'msg_1' 'claude-opus-5-5' @(0, 0, 0, 1000000, 0); $b = New-Line 'msg_1' $Model $Last $Modes; $want = New-Line 'msg_1' $Model $Last $Modes
    $st = Update-Scan (Write-Lines @($a, $a, $b, $b)) "l-$([guid]::NewGuid())"; $one = Update-Scan (Write-Lines @($want)) "w-$([guid]::NewGuid())"
    [math]::Round($st.Cost, 6) | Should -Be $Cost; $st.CacheModel, $st.CacheSpeed, $st.CacheFactor, $st.OutTok | Should -Be @($one.CacheModel, $one.CacheSpeed, $one.CacheFactor, $one.OutTok)
  }
  It 'counts nothing for a model with no price' {
    (Update-Scan (Write-Lines @(New-Line 'msg_1' 'some-other-model' @(0, 0, 0, 1000000, 0))) 'noprice').CacheSaved | Should -Be 0
  }
  It 'does not reuse a scan saved before the saving was counted (ScanVer 15)' {
    $script:ScanVer | Should -BeGreaterThan 15
  }

  Context 'the peek line' {
    It 'gives the share read from the cache and the dollars saved' {
      $act = Get-LastAction (Write-Lines @(New-Line 'msg_1' 'claude-opus-5-5' @(0, 0, 1000000, 2000000, 5))) 'peek1'
      Get-PeekCacheUseLine $act | Should -Be '  CACHE USE    66.6% of the prompt read from the cache · saved ≈ $3.60 at list price, net of cache writes'
    }
    It 'groups thousands, and rounds the share down so that only a prompt read whole shows 100%' {
      Get-PeekCacheUseLine @{ InTok = 1; CacheR = 99999; CacheW = 0; CacheSaved = 1239.7; PricedCalls = 3; UnpricedCalls = 0 } |
        Should -Be '  CACHE USE    99.9% of the prompt read from the cache · saved ≈ $1,239.70 at list price, net of cache writes'
      Get-PeekCacheUseLine @{ InTok = 0; CacheR = 5; CacheW = 0; CacheSaved = 0.5; PricedCalls = 1; UnpricedCalls = 0 } | Should -Match ' 100% of the prompt'
    }
    It 'shows a cache that cost more to write than its reads saved as a negative saving' {
      Get-PeekCacheUseLine @{ InTok = 0; CacheR = 0; CacheW = 1000000; CacheSaved = -4.0; PricedCalls = 1; UnpricedCalls = 0 } |
        Should -Be '  CACHE USE    0% of the prompt read from the cache · saved ≈ -$4.00 at list price, net of cache writes'
    }
    It 'gives the share alone for a session with no priced call' {
      Get-PeekCacheUseLine @{ InTok = 1000; CacheR = 3000; CacheW = 0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 2 } | Should -Be '  CACHE USE    75% of the prompt read from the cache'
    }
    It 'says the dollars cover the priced calls only, when the session has calls with no price' {
      $act = Get-LastAction (Write-Lines @((New-Line 'msg_1' 'some-other-model' @(0, 0, 0, 9000000, 0)), (New-Line 'msg_2' 'claude-opus-5-5' @(0, 0, 1000000, 0, 5)))) 'mixed'
      Get-PeekCacheUseLine $act | Should -Be '  CACHE USE    90% of the prompt read from the cache · the calls with a price saved ≈ -$4.00 at list price, net of cache writes'
    }
    It 'shows the saving of a call whose price row makes it cost nothing (a pricing file with free cache reads)' {
      $script:Pricing = @(@{ Match = 'opus-5-5'; In = 4; W5 = 5; W1h = 8; Read = 0; Out = 20 })
      $act = Get-LastAction (Write-Lines @(New-Line 'msg_1' 'claude-opus-5-5' @(0, 0, 0, 1000000, 0))) 'free'
      $act.Cost | Should -Be 0
      Get-PeekCacheUseLine $act | Should -Be '  CACHE USE    100% of the prompt read from the cache · saved ≈ $4.00 at list price, net of cache writes'
    }
    It 'rounds the exact share down, past where a double can count tokens' {
      Get-PeekCacheUseLine @{ InTok = 9007199254740996; CacheR = 9007199254740995; CacheW = 0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 1 } | Should -Be '  CACHE USE    49.9% of the prompt read from the cache'
      Get-PeekCacheUseLine @{ InTok = 0; CacheR = 160247817903728655; CacheW = 0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 1 } | Should -Be '  CACHE USE    100% of the prompt read from the cache'
      Get-PeekCacheUseLine @{ InTok = [long]::MaxValue; CacheR = [long]::MaxValue; CacheW = [long]::MaxValue; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 1 } | Should -Be '  CACHE USE    33.3% of the prompt read from the cache'
    }
    It 'never shows 100% while a token was not read from the cache, however many were' {
      Get-PeekCacheUseLine @{ InTok = 1; CacheR = 9007199254740992; CacheW = 0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 1 } | Should -Be '  CACHE USE    99.9% of the prompt read from the cache'
      Get-PeekCacheUseLine @{ InTok = 0; CacheR = 9007199254740992; CacheW = 1; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 1 } | Should -Be '  CACHE USE    99.9% of the prompt read from the cache'
    }
    It 'takes a count that is not a number as no count (<Name>)' -ForEach @(
      @{ Name = 'a date'; Value = [datetime]'2026-12-01' }, @{ Name = 'text'; Value = "5$([char]27)[31m" }, @{ Name = 'true'; Value = $true }
    ) {
      Get-PeekCacheUseLine @{ InTok = 0; CacheR = $Value; CacheW = 0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 0 } | Should -BeNullOrEmpty
      Get-PeekCacheUseLine ([pscustomobject]@{ InTok = 10; CacheR = $Value; CacheW = 0; CacheSaved = $Value; PricedCalls = $Value; UnpricedCalls = 0 }) | Should -Be '  CACHE USE    0% of the prompt read from the cache'
    }
    It 'gives no line for a session with no prompt tokens, or no record at all' {
      Get-PeekCacheUseLine @{ InTok = 0; CacheR = 0; CacheW = 0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 0 } | Should -BeNullOrEmpty
      Get-PeekCacheUseLine $null | Should -BeNullOrEmpty
    }
    It 'is in a Claude Code row''s peek, after COST' {
      Mock Get-WindowWidth { 160 }
      $act = Get-LastAction (Write-Lines @(New-Line 'msg_1' 'claude-opus-5-5' @(0, 0, 1000000, 2000000, 5))) 'peek2'
      $r = [pscustomobject]@{ NAME = 'p-one'; TITLE = ''; KIND = 'interactive'; VIA = 'cli'; STATE = 'idle'; PID = 1; 'CPU(s)' = 0; 'MEM(MB)' = 0
        AGE = '1m'; IDLE = '1m'; TURN = ''; TURNS = 1; TOOLS = 0; CTX = '-'; MODEL = 'opus-5-5'; BRANCH = '-'; COST = '$1.00'; RATE = '-'; ACTIVITY = ''
        'LAST ACTION' = '-'; CWD = '/w'; _SessionId = 'peek2'; _Act = $act; _Cache = (Get-CacheState $act (Get-Date)); _Gone = $null
        _Transcript = '/w/s.jsonl'; _StartedAt = (Get-Date) }
      $text = (@(Build-Peek $r) | ForEach-Object { if ($_ -is [hashtable]) { $_.Text } else { $_ } }) -join "`n"
      $text | Should -Match '(?m)^  COST  .*\r?\n  CACHE USE    66.6% of the prompt read from the cache · saved ≈ \$3\.60 '
    }
  }
}
