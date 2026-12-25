# Display helpers: how ages read, and where gone rows sort.
BeforeAll { . (Join-Path $PSScriptRoot 'Import-Ctop.ps1') }

Describe 'Format-Since' {
  It 'shows <Span> as <Text>' -ForEach @(
    @{ Span = [timespan]::FromSeconds(0);    Text = '0s' }
    @{ Span = [timespan]::FromSeconds(42);   Text = '42s' }
    @{ Span = [timespan]::FromMinutes(5.5);  Text = '5m' }
    @{ Span = [timespan]::FromMinutes(90);   Text = '1h' }
    @{ Span = [timespan]::FromHours(23.9);   Text = '23h' }
    @{ Span = [timespan]::FromHours(24);     Text = '1d' }
    @{ Span = [timespan]::FromHours(25);     Text = '1d1h' }
    @{ Span = [timespan]::FromHours(49);     Text = '2d1h' }
    @{ Span = [timespan]::FromDays(9.99);    Text = '9d23h' }
    @{ Span = [timespan]::FromDays(10.5);    Text = '10d' }
    @{ Span = [timespan]::FromDays(400);     Text = '400d' }
    @{ Span = [timespan]::FromMinutes(-3);   Text = '0s' }   # clock skew: never negative
  ) {
    Format-Since $Span | Should -Be $Text
  }
}

Describe 'Sort-Rows: gone rows' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx')
    $t0 = [datetime]'2026-10-31T12:00:00'
    function Row([string]$id, $gone, [datetime]$started, [string]$state = 'idle') {
      [pscustomobject]@{ _SessionId = $id; _Gone = $gone; _StartedAt = $started; STATE = $(if ($gone) { 'gone' } else { $state })
                         NAME = $id; PID = '-'; _Parent = $null; _LaunchedBy = $null; _Spawner = ''; _Order = 0; _Depth = 0
                         _Act = @{ Cost = 0.0; Ctx = '-' }; _AgentCost = 0.0 }
    }
    # started order (old → new) deliberately differs from gone order (newest gone = g-new)
    $rows = @(
      (Row 'g-old' $t0.AddDays(-3)     $t0.AddDays(-10))
      (Row 'live'  $null               $t0.AddHours(-1))
      (Row 'g-new' $t0.AddMinutes(-5)  $t0.AddDays(-20))
      (Row 'g-mid' $t0.AddHours(-2)    $t0.AddDays(-1))
    )
  }
  It 'puts live sessions first, then gone ones, most recently gone first (<Mode>)' -ForEach @(
    @{ Mode = 'activity' }, @{ Mode = 'start' }, @{ Mode = 'roster' }
  ) {
    $script:SortMode = [array]::IndexOf($script:SortModes, $Mode)
    @(Sort-Rows $rows | ForEach-Object { $_._SessionId }) | Should -Be @('live', 'g-new', 'g-mid', 'g-old')
  }
  It 'sorts gone rows by cost, after the live ones, in cost mode' {
    $script:SortMode = [array]::IndexOf($script:SortModes, 'cost')
    $byCost = @(
      (Row 'live'  $null              $t0.AddHours(-1))
      (Row 'cheap' $t0.AddMinutes(-5) $t0.AddDays(-2))
      (Row 'dear'  $t0.AddDays(-3)    $t0.AddDays(-4))
    )
    $byCost[1]._Act = @{ Cost = 1.0; Ctx = '-' }; $byCost[2]._Act = @{ Cost = 50.0; Ctx = '-' }
    @(Sort-Rows $byCost | ForEach-Object { $_._SessionId }) | Should -Be @('live', 'dear', 'cheap')
  }
  It 'orders gone rows that left in the same poll (same time) by session id, so they never swap' {
    $script:SortMode = 0
    $same = $t0.AddMinutes(-3)
    $tied = @((Row 'g-b' $same $t0.AddDays(-1)), (Row 'g-c' $same $t0.AddDays(-3)), (Row 'g-a' $same $t0.AddDays(-2)))
    @(Sort-Rows $tied | ForEach-Object { $_._SessionId }) | Should -Be @('g-a', 'g-b', 'g-c')
  }
}

Describe 'Sort-Rows: subagent placement (characterization: must not change when sorting gets faster)' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx')
    $t0 = [datetime]'2026-10-31T12:00:00'
    function Sess([string]$id, [datetime]$started) {
      [pscustomobject]@{ _SessionId = $id; _Gone = $null; _StartedAt = $started; STATE = 'idle'; NAME = $id; PID = '-'
                         _Parent = $null; _LaunchedBy = $null; _Spawner = ''; _Order = 0; _Depth = 0; _Act = @{ Cost = 0.0; Ctx = '-' }; _AgentCost = 0.0 }
    }
    function Sub([string]$id, [string]$parent, [string]$spawner, [datetime]$started, [int]$depth = 1) {
      [pscustomobject]@{ _SessionId = $id; _Gone = $null; _StartedAt = $started; STATE = 'stopped'; NAME = "  └ $id"; PID = '-'
                         _Parent = $parent; _LaunchedBy = $null; _Spawner = $spawner; _Order = 0; _Depth = $depth; _Act = @{ Cost = 0.0; Ctx = '-' }; _AgentCost = 0.0 }
    }
    $rows = @(
      (Sub 'sub:a2'  'A' ''       $t0.AddMinutes(2))
      (Sess 'B' $t0.AddHours(-1))
      (Sub 'sub:a1x' 'A' 'sub:a1' $t0.AddMinutes(3) 2)
      (Sess 'A' $t0.AddHours(-2))
      (Sub 'sub:b1'  'B' ''       $t0.AddMinutes(1))
      (Sub 'sub:a1'  'A' ''       $t0.AddMinutes(1))
    )
  }
  It 'emits each session followed by its agents depth-first, sessions oldest first' {
    $script:SortMode = 0
    @(Sort-Rows $rows | ForEach-Object { $_._SessionId }) | Should -Be @('A', 'sub:a1', 'sub:a1x', 'sub:a2', 'B', 'sub:b1')
  }
}

# A session's Σ holds what the sessions its jobs launched cost, after they end too (it dropped by $1.00 when a
# launched session worth $1.00 ended).
Describe 'Sort-Rows: a session''s tree cost keeps what the sessions it launched cost' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx'); $script:SortMode = 0
    $t0 = [datetime]'2026-10-31T12:00:00'
    # $by: the PID of the session whose job launched it
    function Live([string]$id, [int]$procId, [double]$cost, $by = $null, [double]$agents = 0) {
      [pscustomobject]@{ _SessionId = $id; _Gone = $null; _StartedAt = $t0; STATE = 'idle'; NAME = $id; PID = $procId; _Parent = $null
                         _LaunchedBy = $(if ($by) { @{ SessPid = $by; JobPid = 9; Label = 'claude -p' } }); _Spawner = ''; _Order = 0; _Depth = 0
                         _Act = @{ Cost = $cost; Ctx = '-' }; _AgentCost = $agents; _Dirty = $false }
    }
    function Gone([string]$id, [int]$procId, [double]$cost) { $r = Live $id $procId $cost; $r._Gone = $t0; $r.STATE = 'gone 1m'; $r }
    function Tree([object[]]$rows, [string]$id = 'P') { $r = @(Sort-Rows $rows) | Where-Object { $_._SessionId -eq $id }; $r._TreeCost, $r._LaunchCost, $r._LaunchN }
  }
  BeforeEach { $script:Launched = $null }
  It 'sums a running launched session, with its agents' {
    Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1 0.5)) | Should -Be @(2.5, 1.5, 1)
  }
  It 'keeps the cost of one that ended, at the final cost its gone row shows' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1))
    Tree @((Live 'P' 1 1.0), (Gone 'C' 2 1.25)) | Should -Be @(2.25, 1.25, 1)
  }
  It 'keeps it once the ended session is no longer listed (past the keep window, or g off)' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1))
    Tree @(Live 'P' 1 3.0) | Should -Be @(4.0, 1.0, 1)
  }
  It 'adds up several, ended and running' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1))
    Tree @((Live 'P' 1 1.0), (Live 'D' 3 2.0 1)) | Should -Be @(4.0, 3.0, 2)
  }
  It 'keeps it when the launching session is resumed under another PID, and when it ends itself' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1))
    Tree @(Live 'P' 7 1.0) | Should -Be @(2.0, 1.0, 1)
    Tree @(Gone 'P' 7 1.0) | Should -Be @(2.0, 1.0, 1)
  }
  It 'does not add what a launched session costs once you resume it yourself (another process)' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1))
    $rows = @((Live 'P' 1 1.0), (Live 'C' 8 5.0))
    Tree $rows | Should -Be @(2.0, 1.0, 1)
    Tree $rows 'C' | Should -Be @(5.0, 0.0, 0)
  }
  It 'keeps what a launched session launched in its turn' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1), (Live 'G' 3 4.0 2))
    Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1)) | Should -Be @(6.0, 5.0, 2)
    Tree @(Live 'P' 1 1.0) | Should -Be @(6.0, 5.0, 2)
  }
  It 'counts each once when two sessions launched each other' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 2.0 1))
    $rows = @((Live 'C' 5 2.0), (Live 'P' 6 1.0 5))
    Tree $rows | Should -Be @(3.0, 2.0, 1)
    Tree $rows 'C' | Should -Be @(3.0, 1.0, 1)
  }
  # a claude -p run that saves no transcript: what it costs is not known while it runs, and can stay so
  It 'counts the launched sessions whose cost is not known, and keeps what is known of one whose transcript is gone' {
    function NoFile($r) { $r | Add-Member -NotePropertyName _Transcript -NotePropertyValue '-' -PassThru }
    function Unknown([object[]]$rows) { (@(Sort-Rows $rows) | Where-Object { $_._SessionId -eq 'P' })._LaunchUnk }
    Unknown @((Live 'P' 1 1.0), (NoFile (Live 'C' 2 0 1)), (Live 'D' 3 2.0 1)) | Should -Be 1
    $script:Launched['C'].Cost = 1.5   # its own output said so, as it ended
    Unknown @((Live 'P' 1 1.0), (NoFile (Gone 'D' 3 0))) | Should -Be 0
    Tree @((Live 'P' 1 1.0), (NoFile (Gone 'D' 3 0))) | Should -Be @(4.5, 3.5, 2)
  }
  It 'takes the cost of one that is launched again, and cannot be read yet, for not known' {
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1))
    $c = Live 'C' 3 0 1; $c | Add-Member -NotePropertyName _Transcript -NotePropertyValue '-'
    $p = @(Sort-Rows @((Live 'P' 1 1.0), $c)) | Where-Object { $_._SessionId -eq 'P' }; $p._LaunchN, $p._LaunchCost, $p._LaunchUnk | Should -Be @(1, 0.0, 1)
  }
  It 'says that the total is a least amount where a launched session''s calls have no price (<Cost>)' -ForEach @(@{ Cost = 0.0; Unknown = 1 }, @{ Cost = 2.0; Unknown = 0 }) {
    $c = Live 'C' 2 $Cost 1; $c._Act.UnpricedCalls = 3
    $p = @(Sort-Rows @((Live 'P' 1 1.0), $c)) | Where-Object { $_._SessionId -eq 'P' }
    $p._LaunchCost, $p._LaunchUnk, $p._LaunchMore | Should -Be @($Cost, $Unknown, '+')
  }
  It 'counts those that a launched session launched in its turn, whose cost is not known' {
    function NoFile($r) { $r | Add-Member -NotePropertyName _Transcript -NotePropertyValue '-' -PassThru }
    $p = @(Sort-Rows @((Live 'P' 1 1.0), (Live 'C' 2 2.0 1), (NoFile (Live 'G' 3 0 2)), (Live 'H' 4 4.0 2))) | Where-Object { $_._SessionId -eq 'P' }
    $p._LaunchN, $p._LaunchCost, $p._LaunchUnk, $p._LaunchMore | Should -Be @(3, 6.0, 1, '+')
  }
  It 'keeps the cost last seen of one whose transcript was <Case>' -ForEach @(
    @{ Case = 'deleted while it runs'; Now = { NoFile (Live 'C' 2 0 1) } }
    @{ Case = 'emptied while it runs'; Now = { Live 'C' 2 0 1 } }
    @{ Case = 'emptied, after it ended'; Now = { Gone 'C' 2 0 } }
  ) {
    function NoFile($r) { $r | Add-Member -NotePropertyName _Transcript -NotePropertyValue '-' -PassThru }
    $null = Tree @((Live 'P' 1 1.0), (Live 'C' 2 1.0 1 0.5))
    foreach ($frame in 1, 2) { Tree @((Live 'P' 1 1.0), (& $Now)) | Should -Be @(2.5, 1.5, 1) -Because "frame $frame" }
  }
  It 'says so in peek, and gives no $0.00 for them (<Cost>, <Unknown> not known)' -ForEach @(
    @{ N = 2; Unknown = 0; Cost = 3.0; Want = '2 launched sessions $3.00 (with their agents; ended ones count too)' }
    @{ N = 2; Unknown = 1; Cost = 3.0; Want = '2 launched sessions $3.00 (with their agents; ended ones count too; the cost of 1 is not known)' }
    @{ N = 1; Unknown = 1; Cost = 0.0; Want = '1 launched session, cost not known' }
    @{ N = 2; Unknown = 1; Cost = 0.0; Want = '2 launched sessions $0.00 (with their agents; ended ones count too; the cost of 1 is not known)' }
    @{ N = 1; Unknown = 0; Cost = 0.0; Want = '1 launched session $0.00 (with their agents; ended ones count too)' }
  ) {
    Mock Get-WindowWidth { 200 }
    $r = Live 'P' 1 1.0; $r._Act = [pscustomobject]@{ Cost = 1.0 }
    foreach ($p in @{ _TreeCost = 1.0 + $Cost; _LaunchCost = $Cost; _LaunchN = $N; _LaunchUnk = $Unknown; _AgentN = 0 }.GetEnumerator()) { $r | Add-Member -NotePropertyName $p.Key -NotePropertyValue $p.Value }
    $line = @(Get-PeekText $r | Where-Object { $_ -match 'TREE COST' })
    $line.Count | Should -Be 1
    $line[0].EndsWith(" · $Want") | Should -BeTrue -Because $line[0]
  }
  # what is known of a running one's cost is a least amount, and of one killed it stays so
  It 'marks a total that is only a least amount with a +, in the cell, peek and hover' {
    Mock Get-WindowWidth { 200 }
    function Shown($p) {
      $lines = Format-Row @([pscustomobject]@{ Name = 'COST'; Fixed = 7; Width = 7; Align = 'R' }) $p '  ' 2; $cell = Strip-Ansi $lines[1]
      $peek = @(Get-PeekText $p | Where-Object { $_ -match 'TREE COST' })[0] -replace '\s+', ' '
      "$($cell.Trim()) | $($peek -replace '^ TREE COST (\S+) .* 1 launched session (\S+) .*$', '$1 $2') | $((Get-HoverParts $p 'COST').Value -replace '^.*Σ', '')"
    }
    function Tree-Row([double]$own, [double]$run, $least) {
      $script:Launched = $null; $p = Live 'P' 1 $own; $c = Live 'C' 2 $run 1; $c | Add-Member -NotePropertyName _NoSave -NotePropertyValue $least
      $p._Act = [pscustomobject]@{ Cost = $own }; $p | Add-Member -NotePropertyName COST -NotePropertyValue ('${0:N2}' -f $own); $p | Add-Member -NotePropertyName _AgentN -NotePropertyValue 0
      @(Sort-Rows @($p, $c)) | Where-Object { $_._SessionId -eq 'P' }
    }
    Shown (Tree-Row 1.0 1.5 $true) | Should -BeExactly 'Σ$2.50+ | $2.50+ $1.50+ | $2.50+'
    Shown (Tree-Row 1.0 1.5 $false) | Should -BeExactly 'Σ$2.50 | $2.50 $1.50 | $2.50'
    Shown (Tree-Row 11.1 1.5 $true) | Should -BeExactly 'Σ$13+ | $12.60+ $1.50+ | $12.60+' -Because 'the cell has seven places'
    $script:Launched['C'].Least | Should -BeTrue
    Shown (Tree-Row 1.0 1.5 $true) | Should -Match '\+'; $p = @(Sort-Rows @(Live 'P' 1 1.0))[0]; $p._LaunchMore | Should -Be '+' -Because 'one that was killed gave no result'
    $script:Launched['C'].Cost = $null; $script:Launched['C'].Least = $false; (@(Sort-Rows @(Live 'P' 1 1.0))[0])._LaunchMore | Should -Be '+' -Because 'a cost not known is in no total'
    $script:Launched['C'].Cost = 2.0; (@(Sort-Rows @(Live 'P' 1 1.0))[0])._LaunchMore | Should -Be ''
  }
  # peek said $1.00+, and the table a plain $1.00, as if that were all
  It 'shows a total beside a launched session whose cost is not known, or is $0.00, in the cell, peek and hover (<Want>)' -ForEach @(
    @{ File = '-'; Want = '$1.00+' }, @{ File = 'c.jsonl'; Want = '$1.00' }
  ) {
    Mock Get-WindowWidth { 200 }; $col = @([pscustomobject]@{ Name = 'COST'; Fixed = 7; Width = 7; Align = 'R' })
    $script:Launched = $null; $p = Live 'P' 1 1.0; $p._Act = [pscustomobject]@{ Cost = 1.0 }; $c = Live 'C' 2 0 1; $c | Add-Member -NotePropertyName _Transcript -NotePropertyValue $File
    $p | Add-Member -NotePropertyName COST -NotePropertyValue '$1.00'; $p | Add-Member -NotePropertyName _AgentN -NotePropertyValue 0
    $null = Sort-Rows @($p); $alone = Row-Key $col $p ''; (Strip-Ansi (Format-Row $col $p '  ' 2)[1]).Trim() | Should -Be ''
    $null = Sort-Rows @($p, $c); Row-Key $col $p '' | Should -Not -Be $alone -Because 'else the row keeps the lines it had'
    (Strip-Ansi (Format-Row $col $p '  ' 2)[1]).Trim() | Should -BeExactly "Σ$Want"
    (Get-HoverParts $p 'COST').Value | Should -BeExactly "`$1.00 · whole tree Σ$Want"
    @(Get-PeekText $p | Where-Object { $_ -match 'TREE COST' }) | Should -Match "TREE COST\s+$([regex]::Escape($Want)) at list price"
  }
  It 'says that what the subagents cost is not read yet while a start is at it, in the cell, peek and hover, and to the launcher' {
    Mock Get-WindowWidth { 200 }; $col = @([pscustomobject]@{ Name = 'COST'; Fixed = 7; Width = 7; Align = 'R' }); $script:RowCache = New-RowCache
    function Child($left, $agents) {
      $c = Live 'C' 2 1.0 1 $agents; $c._Act = [pscustomobject]@{ Cost = 1.0 }
      foreach ($p in @{ COST = '$1.00'; _AgentN = 12; _AgentsLeft = $left }.GetEnumerator()) { $c | Add-Member -NotePropertyName $p.Key -NotePropertyValue $p.Value }; $c
    }
    $c = Child 9 0.5; $p = @(Sort-Rows @((Live 'P' 1 1.0), $c)) | Where-Object { $_._SessionId -eq 'P' }
    (Strip-Ansi (Get-RowLines $col $c '  ' 2 '')[1]).Trim() | Should -BeExactly 'Σ…'
    (Get-HoverParts $c 'COST').Value | Should -BeExactly '$1.00 · what its subagents cost is not read yet'
    @(Get-PeekText $c | Where-Object { $_ -match 'TREE COST' }) | Should -BeExactly '  TREE COST    not read yet: 9 of its 12 subagents are still to come'
    $p._LaunchCost, (Get-TreeMore $p) | Should -Be @(1.5, '+') -Because 'more is still to come'
    $c = Child 12 0.0; $null = Sort-Rows @((Live 'P' 1 1.0), $c); (Strip-Ansi (Get-RowLines $col $c '  ' 2 '')[1]).Trim() | Should -BeExactly 'Σ…' -Because 'nothing of it is known'
    $c = Child 0 0.0; $p = @(Sort-Rows @((Live 'P' 1 1.0), $c)) | Where-Object { $_._SessionId -eq 'P' }
    (Strip-Ansi (Get-RowLines $col $c '  ' 2 '')[1]).Trim() | Should -BeExactly '' -Because 'they cost nothing'; Get-TreeMore $p | Should -Be ''
  }
  It 'draws a total that grew past the next whole dollar anew, though both round to one cent' {   # Sol's round 3 on PR #18
    $col = @([pscustomobject]@{ Name = 'COST'; Fixed = 7; Width = 7; Align = 'R' }); $script:RowCache = New-RowCache
    foreach ($step in @(0.001, 'Σ$10+'), @(0.003, 'Σ$11+')) {
      $script:Launched = $null; $p = Live 'P' 1 10.498; $p._Act = [pscustomobject]@{ Cost = 10.498 }; $p | Add-Member -NotePropertyName COST -NotePropertyValue '$10.50'
      $c = Live 'C' 2 $step[0] 1; $u = Live 'U' 3 0 1; $u | Add-Member -NotePropertyName _Transcript -NotePropertyValue '-'
      $null = Sort-Rows @($p, $c, $u); (Strip-Ansi (Get-RowLines $col $p '  ' 2 '')[1]).Trim() | Should -BeExactly $step[1]
    }
  }
  It 'has room for all of TREE COST in an 80-column window' {
    $script:Launched = $null; $p = Live 'P' 1 1.0; $p._Act = [pscustomobject]@{ Cost = 1.0 }; $p | Add-Member -NotePropertyName _AgentN -NotePropertyValue 0
    $c = Live 'C' 2 0 1; $d = Live 'D' 3 0 1; $c | Add-Member -NotePropertyName _Transcript -NotePropertyValue '-'; $d | Add-Member -NotePropertyName _Transcript -NotePropertyValue 'd.jsonl'
    $null = Sort-Rows @($p, $c, $d); $in = $false
    $tree = @(foreach ($l in (Get-PeekText $p -width 80)) { if ($l -match '^  \S') { $in = $l -match '^  TREE COST' }; if ($in) { $l } })
    foreach ($l in $tree) { Get-CellWidth $l | Should -BeLessThan 80 }
    ($tree -join ' ') -replace '\s+', ' ' | Should -Match '2 launched sessions \$0\.00\+ \(with their agents; ended ones count too; the cost of 1 is not known\)'
  }
  # its amount stayed, its + did not: a least amount was shown as the whole (Sol's round 1 on bc4973e)
  It 'keeps the + when the output of a running one is deleted' {
    function Run([double]$cost, $file) { $r = Live 'C' 2 $cost 1; $r | Add-Member -NotePropertyName _NoSave -NotePropertyValue $true; $r | Add-Member -NotePropertyName _Transcript -NotePropertyValue $file; $r }
    foreach ($c in (Run 6.0 'out.jsonl'), (Run 0 '-'), (Run 0 '-')) {
      $p = @(Sort-Rows @((Live 'P' 1 2.0), $c)) | Where-Object { $_._SessionId -eq 'P' }
      "$($p._TreeCost)$($p._LaunchMore)" | Should -BeExactly '8+'
    }
  }
  It 'leaves a session that launched nothing at its own cost and its agents''' {
    Tree @((Live 'P' 1 1.0 $null 0.5), (Gone 'X' 2 9.0)) | Should -Be @(1.5, 0.0, 0)
  }
}

# A launched session moved to the ended ones, away from its launcher, as it ended.
Describe 'Sort-Rows: a launched session that has ended stays under its launcher' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx'); $script:SortMode = 0
    $t0 = [datetime]'2026-10-31T12:00:00'; $col = @([pscustomobject]@{ Name = 'NAME'; Fixed = 20; Width = 20; Align = 'L' })
    # $start: minutes after $t0; $by: the PID of the session whose job launched it
    function Live([string]$id, [int]$procId, [int]$start, $by = $null) {
      [pscustomobject]@{ _SessionId = $id; _Gone = $null; _StartedAt = $t0.AddMinutes($start); STATE = 'idle'; NAME = $id; PID = $procId; _Parent = $null
                         _LaunchedBy = $(if ($by) { @{ SessPid = $by; JobPid = 9; Label = 'claude -p' } }); _Spawner = ''; _Order = 0; _Depth = 0
                         _Act = [pscustomobject]@{ Cost = 1.0; Ctx = '-' }; _AgentCost = 0.0; _Dirty = $false }
    }
    function Gone([string]$id, [int]$start, [int]$ago = 1) { $r = Live $id 0 $start; $r.PID = '-'; $r._Gone = $t0.AddHours(9).AddMinutes(-$ago); $r.STATE = "gone ${ago}m"; $r }
    function Names([object[]]$rows) { @(Sort-Rows $rows | ForEach-Object { $_.NAME }) }
    function Launched-By($r) { $l = Get-PeekLauncher $r; if ($l) { Strip-Ansi $l.Text } }
  }
  BeforeEach { $script:Launched = $null; $script:LoggedLaunches = @{}; $script:RowCache = New-RowCache }
  AfterAll { $script:Launched = $null; $script:LoggedLaunches = @{} }
  It 'keeps its place there, by start, and one that nobody launched goes to the ended ones' {
    $null = Names @((Live 'P' 1 0), (Live 'A' 2 1 1), (Live 'B' 3 2 1), (Live 'C' 4 3 1), (Live 'Z' 5 4))
    $rows = @(Sort-Rows @((Live 'P' 1 0), (Live 'A' 2 1 1), (Live 'C' 4 3 1), (Live 'Z' 5 4), (Gone 'X' 0), (Gone 'B' 2)))
    @($rows | ForEach-Object { $_.NAME }) | Should -Be @('P', '  └ A', '  └ B', '  └ C', 'Z', 'X')
    @($rows | ForEach-Object { $_._Group }) | Should -Be @('P', 'P', 'P', 'P', 'Z', 'X')
    $rows[0]._LaunchedNames, $rows[0]._LaunchN, $rows[0]._LaunchCost | Should -Be @('A, B, C', 3, 3.0)
    Launched-By $rows[2] | Should -Be '  LAUNCHED BY  P, from its job (pid 9): claude -p'
  }
  It 'stays there when the launcher ends too, and one that still runs does not' {
    $null = Names @((Live 'P' 1 0), (Live 'A' 2 1 1), (Live 'B' 3 2 1))
    Names @((Live 'B' 3 2), (Gone 'A' 1 5), (Gone 'P' 0 1)) | Should -Be @('B', 'P', '  └ A')
    Names @((Live 'B' 3 2), (Gone 'A' 1 1), (Gone 'P' 0 5)) | Should -Be @('B', 'P', '  └ A') -Because 'its place is its launcher''s, whichever ended last'
  }
  It 'hangs what a launched one launched in its turn from that one' {
    $null = Names @((Live 'P' 1 0), (Live 'A' 2 1 1), (Live 'G' 3 2 2))
    Names @((Live 'P' 1 0), (Gone 'G' 2), (Gone 'A' 1)) | Should -Be @('P', '  └ A', '    └ G')
  }
  # an ended session's row is built once and drawn again and again
  It 'draws the same row the same way each time, and as its own once its launcher is no longer listed' {
    $null = Names @((Live 'P' 1 0), (Live 'A' 2 1 1), (Live 'G' 3 2 2)); $a = Gone 'A' 1; $g = Gone 'G' 2
    foreach ($n in 1, 2, 3) { Names @((Live 'P' 1 0), $a, $g) | Should -Be @('P', '  └ A', '    └ G') -Because "frame $n" }
    "$($a._Depth) $($g._Depth) $($a._LaunchedNames)" | Should -Be '1 2 G'
    $null = Get-RowLines $col $a '  ' 1 ''; $a._Dirty = $g._Dirty = $false
    Names @($a, $g) | Should -Be @('A', '  └ G'); "$($a._Depth) $($a._Launcher) $($a._Dirty)" | Should -Be '0  True' -Because 'its lines were drawn with the indent'
    Names @($g) | Should -Be @('G'); Launched-By $g | Should -BeNullOrEmpty
    Names @($a) | Should -Be @('A'); $a._LaunchedNames | Should -BeNullOrEmpty
  }
  It 'takes a later run of the same session, which you started, for no launch' {
    $null = Names @((Live 'P' 1 0), (Live 'A' 2 1 1))
    $rows = @(Sort-Rows @((Live 'P' 1 0), (Gone 'A' 30))); @($rows | ForEach-Object { $_.NAME }) | Should -Be @('P', 'A')
    $rows[0]._LaunchCost, $rows[0]._LaunchN | Should -Be @(1.0, 1)
  }
  It 'lists two that launched each other, each once' {
    $null = Names @((Live 'P' 1 0), (Live 'A' 2 1 1)); $null = Names @((Live 'A' 5 2), (Live 'P' 6 3 5))
    $script:Launched['A'] = @{ By = 'P'; Pid = '2'; Start = Get-StartKey (Live 'A' 5 2); Cost = 1.0; Least = $false }
    @(Names @((Gone 'A' 2), (Gone 'P' 3)) | ForEach-Object { $_.Trim(' └') } | Sort-Object) | Should -Be @('A', 'P')
  }
  It 'knows a launch that an earlier ctop saw, by the run''s start' {
    $script:LoggedLaunches = @{ A = @{ By = 'P'; Start = Get-StartKey (Live 'A' 0 1) }; B = @{ By = 'P'; Start = Get-StartKey (Live 'B' 0 99) }; D = @{ By = 'P'; Start = 5 } }
    $rows = @(Sort-Rows @((Live 'P' 1 0), (Gone 'A' 1), (Gone 'B' 2))); @($rows | ForEach-Object { $_.NAME }) | Should -Be @('P', '  └ A', 'B')
    $rows[0]._LaunchN, $rows[0]._LaunchCost, $rows[0]._LaunchMore | Should -Be @(1, 1.0, '') -Because 'D is not listed: nothing is known of what it cost'
    Launched-By $rows[1] | Should -Be '  LAUNCHED BY  P'
    $p = @(Sort-Rows @(Live 'P' 1 0))[0]; $p._LaunchN, $p._LaunchCost | Should -Be @(1, 1.0) -Because 'its row can go as any other''s'
    (@(Get-ColumnDescriptions | Where-Object Name -eq 'COST Σ')[0].Meaning -join ' ') | Should -Match 'of those that ended before this ctop started, the ones listed under it' -Because 'help said that none of them counts'
  }
  It 'is drawn anew when its launcher comes into the list after it' {
    $script:LoggedLaunches = @{ A = @{ By = 'P'; Start = Get-StartKey (Live 'A' 0 1) } }; $a = Gone 'A' 1
    Names @($a) | Should -Be @('A'); $null = Get-RowLines $col $a '  ' 1 ''; $a._Dirty = $false
    Names @((Gone 'P' 0), $a) | Should -Be @('P', '  └ A'); $a._Dirty | Should -BeTrue -Because 'its lines were drawn without the indent'
  }
}

Describe 'Test-SampleActivity (which rows get a sparkline sample)' {
  It 'samples a live row' { Test-SampleActivity -Gone $false -History '' | Should -BeTrue }
  It 'samples a gone row while its last activity is still scrolling off' { Test-SampleActivity -Gone $true -History '██·  ' | Should -BeTrue }
  It 'leaves a gone row with no activity alone (history rows: their sparkline must not change, or every row re-renders)' {
    Test-SampleActivity -Gone $true -History '' | Should -BeFalse
    Test-SampleActivity -Gone $true -History $null | Should -BeFalse
    Test-SampleActivity -Gone $true -History (' ' * 20) | Should -BeFalse
  }
}

Describe 'dollars in seven cells: COST and RATE' {
  BeforeAll { $costCol = @([pscustomobject]@{ Name = 'COST'; Fixed = 7; Width = 7; Align = 'R' }) }
  It 'a cost of <Cost> and a tree of <Tree> are drawn whole: <Want>' -ForEach @(
    @{ Cost = 12.34;    Tree = 99.994;  Want = @(' $12.34', 'Σ$99.99') }
    @{ Cost = 12.34;    Tree = 99.996;  Want = @(' $12.34', '  Σ$100') }
    @{ Cost = 999.99;   Tree = 999.99;  Want = @('$999.99') }
    @{ Cost = 999.996;  Tree = 999.996; Want = @(' $1,000') }
    @{ Cost = 1234.56;  Tree = 2100;    Want = @(' $1,235', 'Σ$2,100') }
    @{ Cost = 1234.56;  Tree = 98765.4; Want = @(' $1,235', '  Σ$99k') }
    @{ Cost = 98765.43; Tree = 98765.43; Want = @('$98,765') }
  ) {
    $r = [pscustomobject]@{ COST = '${0:N2}' -f $Cost; _Parent = $null; _TreeCost = $Tree; _Act = @{ Cost = $Cost } }
    $lines = Format-Row $costCol $r '  ' 2
    @($lines | ForEach-Object { Strip-Ansi $_ }) | Should -BeExactly $Want
  }
  It 'a total that is a least amount keeps its +: <Tree> is <Want>' -ForEach @(
    @{ Tree = 9.994; Want = 'Σ$9.99+' }, @{ Tree = 9.996; Want = 'Σ$10+' }, @{ Tree = 999.4; Want = 'Σ$999+' }, @{ Tree = 999.6; Want = 'Σ$1k+' }, @{ Tree = 2100; Want = 'Σ$2k+' }
  ) {
    $r = [pscustomobject]@{ COST = '$1.00+'; _Parent = $null; _TreeCost = $Tree; _Act = @{ Cost = 1.0 }; _NoSave = $true }
    $lines = Format-Row $costCol $r '  ' 2; (Strip-Ansi $lines[1]).Trim() | Should -BeExactly $Want
  }
  It 'a rate of $1,000 an hour and more has no cents' {
    $now = Get-Date
    Format-Rate -Cost 0.99999 -Started $now.AddSeconds(-3.6) -Now $now | Should -BeExactly '$999.99'
    Format-Rate -Cost 5 -Started $now.AddSeconds(-9) -Now $now | Should -BeExactly '$2,000'
  }
  It 'a + after the figure is drawn too: no cents from $100 (cost <Cost>)' -ForEach @(
    @{ Cost = 99.99;   Want = '$99.99+' }
    @{ Cost = 138.63;  Want = '  $139+' }
    @{ Cost = 1234.56; Want = '$1,235+' }
  ) {
    $r = [pscustomobject]@{ COST = ('${0:N2}' -f $Cost) + '+'; _Parent = $null; _TreeCost = $Cost; _Act = @{ Cost = $Cost } }
    Strip-Ansi @(Format-Row $costCol $r '  ' 1)[0] | Should -BeExactly $Want
    $now = Get-Date
    Format-Rate -Cost $Cost -Started $now.AddHours(-1) -Now $now -More '+' | Should -BeExactly $Want.Trim()
  }
}

# In autumn local clocks repeat an hour: from 01:05 to 01:35 can be 90 minutes. In spring they skip one.
Describe 'how long a run took and what it cost, across a clock change' {
  BeforeDiscovery {
    $jump = $fall = $null; $u = [datetime]::new(2026, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
    for ($h = 0; $h -lt 8760; $h++) {
      $was, $is = 0, 1 | ForEach-Object { [TimeZoneInfo]::Local.GetUtcOffset($u.AddHours($h + $_)) }
      if ($is -gt $was -and -not $jump) { $jump = $u.AddHours($h + 1) } elseif ($is -lt $was -and -not $fall) { $fall = $u.AddHours($h + 1) }
    }
  }
  It 'is 90 minutes in AGE and RATE, for one that ended and one that runs' -Skip:(-not $fall) -ForEach @(@{ Fall = $fall }) {
    $start = $Fall.AddMinutes(-55).ToLocalTime(); $end = $Fall.AddMinutes(35).ToLocalTime(); $ms = ([DateTimeOffset]$start).ToUnixTimeMilliseconds()
    "$(Get-Age $ms $end) $(Get-Since $start $end) $(Format-Rate -Cost 3 -Started $start -Now $end)" | Should -BeExactly '1h30m 1h $2.00'
    $script:Clock = $end; Mock Get-Date { $script:Clock }
    "$(Get-Age $ms) $(Get-Since $start) $(Format-Rate -Cost 3 -Started $start)" | Should -BeExactly '1h30m 1h $2.00'
  }
  It 'counts what a run cost that ended at an earlier time by the clock than it began' -Skip:(-not $fall) -ForEach @(@{ Fall = $fall }) {
    $start = $Fall.AddMinutes(-55).ToLocalTime(); $act = @{ Began = $start; Cost = 3.0; Prompts = @(@{ At = ([DateTimeOffset]$start).ToUnixTimeMilliseconds(); Cost = 0.0 }) }
    Get-RunCost $act $start $Fall.AddMinutes(2).ToLocalTime() | Should -Be 3.0
  }
  # the second allowed before the start was taken off the local time: an hour off there (Sol's round 2 on 7e0cca5)
  It 'counts what a run cost that was resumed as the clocks changed (<Case>)' -Skip:(-not $jump) -ForEach @(@{ Case = 'spring'; Change = $jump }, @{ Case = 'autumn'; Change = $fall }) {
    $ms = ([DateTimeOffset]$Change).ToUnixTimeMilliseconds()
    $act = @{ Began = $Change.AddMinutes(-30).ToLocalTime(); Cost = 7.0; Prompts = @(@{ At = $ms - 1800000; Cost = 0.0 }, @{ At = $ms - 50; Cost = 4.0 }) }
    Get-RunCost $act $Change.ToLocalTime() $null | Should -Be 3.0
    Get-RunCost $act $Change.ToLocalTime() $Change.AddMinutes(30).ToLocalTime() | Should -Be 3.0
  }
}

Describe 'Format-Rate (COST per hour since start)' {
  BeforeAll { $now = [datetime]'2026-10-31T12:00:00' }
  It 'divides cost by hours since start' {
    Format-Rate -Cost 10 -Started $now.AddHours(-2) -Now $now | Should -Be '$5.00'
  }
  It 'shows - with no cost, no start, or in a live session''s first 3 minutes' {
    Format-Rate -Cost 0 -Started $now.AddHours(-2) -Now $now | Should -Be '-'
    Format-Rate -Cost 5 -Started $null -Now $now | Should -Be '-'
    Format-Rate -Cost 5 -Started (Get-Date).AddMinutes(-2) -Now $null | Should -Be '-'
    Format-Rate -Cost 5 -Started (Get-Date).AddMinutes(-4) -Now $null | Should -Not -Be '-'
  }
  It 'shows an ended session''s however short it was' {
    Format-Rate -Cost 5 -Started $now.AddMinutes(-2) -Now $now | Should -Be '$150.00'
    Format-Rate -Cost 5 -Started $now -Now $now | Should -Be '-'
  }
}

Describe 'Update-GoneRow (refresh the clock-dependent cells of a gone row)' {
  BeforeAll {
    $script:TranscriptIndex = @{}; $script:History = @{ g1 = '▒█·   ' }
    function GoneRow([bool]$cleared) {
      $started = [DateTimeOffset]::UtcNow.AddHours(-3)
      [pscustomobject]@{ _SessionId = 'g1'; _Gone = (Get-Date).AddMinutes(-7); _Cleared = $cleared; _Act = @{ Cost = 6.0 }
                         _StartedAt = $started.LocalDateTime; _Src = [pscustomobject]@{ sessionId = 'g1'; startedAt = $started.ToUnixTimeMilliseconds() }
                         STATE = 'stale'; AGE = 'stale'; IDLE = 'stale'; RATE = 'stale'; ACTIVITY = 'stale'; CACHE = 'stale'; _Cache = $null; _Dirty = $false }
    }
  }
  It 'sets STATE, IDLE and ACTIVITY from the clock, leaves AGE and RATE as they were built, and marks the row changed' {
    $r = GoneRow $false
    Update-GoneRow $r
    $r.STATE | Should -Be 'gone 7m'
    $r.IDLE | Should -Be '-'          # no transcript on disk
    $r.AGE | Should -Be 'stale'       # its life is over: Build-Rows wrote how long it was, and what it cost an hour
    $r.RATE | Should -Be 'stale'
    $r.ACTIVITY | Should -Be '▒█·   '
    $r._Dirty | Should -BeTrue
  }
  It 'reads cleared for a /clear' {
    $r = GoneRow $true
    Update-GoneRow $r
    $r.STATE | Should -Be 'cleared 7m'
  }
}

Describe 'Cell-Color on ages from Format-Since (the color must survive the day formats)' {
  BeforeAll {
    $script:HighlightModel = 'fable|mythos'
    function Working([timespan]$span) {
      $t = Format-Since $span
      [pscustomobject]@{ STATE = 'working'; IDLE = $t; TURN = $t; _Jobs = @(); _Gone = $null }
    }
    function IdleRow([timespan]$span) { [pscustomobject]@{ STATE = 'idle'; IDLE = (Format-Since $span); TURN = ''; _Jobs = @(); _Gone = $null } }
  }
  It 'turns TURN and a stalled working STATE red at <Span> (shown as <Text>)' -ForEach @(
    @{ Span = [timespan]::FromMinutes(30) },
    @{ Span = [timespan]::FromMinutes(23 * 60 + 59) },
    @{ Span = [timespan]::FromHours(24) },
    @{ Span = [timespan]::FromHours(24.5) },
    @{ Span = [timespan]::FromHours(25) },
    @{ Span = [timespan]::FromDays(10) },
    @{ Span = [timespan]::FromDays(400) }
  ) {
    $r = Working $Span
    Cell-Color 'TURN' $r | Should -Be 'red'
    Cell-Color 'STATE' $r | Should -Be 'red'
    Cell-Color 'IDLE' (IdleRow $Span) | Should -Be 'dim'
  }
  It 'keeps the thresholds below an hour: <Span> -> TURN <Turn>, working STATE <State>' -ForEach @(
    @{ Span = [timespan]::FromSeconds(50); Turn = '';       State = 'green' }
    @{ Span = [timespan]::FromMinutes(2);  Turn = '';       State = 'red' }
    @{ Span = [timespan]::FromMinutes(10); Turn = 'yellow'; State = 'red' }
    @{ Span = [timespan]::FromMinutes(29); Turn = 'yellow'; State = 'red' }
  ) {
    $r = Working $Span
    Cell-Color 'TURN' $r | Should -Be $Turn
    Cell-Color 'STATE' $r | Should -Be $State
  }
}

Describe 'ConvertFrom-UnixMs (roster startedAt, which ctop does not control)' {
  It 'converts milliseconds since 1970 to local time' {
    ConvertFrom-UnixMs 1793400000000 | Should -Be ([DateTimeOffset]::FromUnixTimeMilliseconds(1793400000000).LocalDateTime)
  }
  It 'gives $null for <Name> instead of failing' -ForEach @(
    @{ Name = 'nothing';      Ms = $null }
    @{ Name = 'zero';         Ms = 0 }
    @{ Name = 'out of range'; Ms = 99999999999999999 }
    @{ Name = 'negative';     Ms = -5 }
    @{ Name = 'text';         Ms = 'soon' }
  ) {
    ConvertFrom-UnixMs $Ms | Should -BeNullOrEmpty
  }
}

Describe 'Protect-TerminalText (everything drawn goes through it)' {
  BeforeAll { $E = [char]27; $BEL = [char]7 }
  It 'keeps the color codes ctop paints with' {
    Protect-TerminalText "$E[31mred$E[0m plain" | Should -BeExactly "$E[31mred$E[0m plain"
  }
  It 'neutralizes <Name>' -ForEach @(
    @{ Name = 'OSC 52 (set the clipboard)'; Text = "a$([char]27)]52;c;QUJD$([char]7)b" }
    @{ Name = 'OSC 0 (set the title)';     Text = "a$([char]27)]0;owned$([char]27)\b" }
    @{ Name = 'a cursor move';             Text = "a$([char]27)[2;5Hb" }
    @{ Name = 'clear screen';              Text = "a$([char]27)[2Jb" }
    @{ Name = 'an 8-bit CSI (C1)';         Text = "a$([char]0x9B)2Jb" }
    @{ Name = 'BEL';                       Text = "a$([char]7)b" }
  ) {
    $out = Protect-TerminalText $Text
    $out | Should -Not -Match "[\x00-\x1A\x1C-\x1F\x7F-\x9F]"
    # any ESC left must start a color code
    ([regex]::Matches($out, "\x1b(?!\[[0-9;]*m)")).Count | Should -Be 0
  }
  It 'turns line breaks and tabs into spaces (a break would split the row)' {
    Protect-TerminalText "one`ntwo`r`nthree`tfour" | Should -BeExactly 'one two  three four'
  }
}

Describe 'terminal cell widths' {
  BeforeAll {
    $cjk = [string]::new([char[]]@([char]0x754C, [char]0x754C))                 # 界界
    $acute = "e$([char]0x0301)"                                                   # e + combining acute
    $grin = [char]::ConvertFromUtf32(0x1F600)                                     # 😀 (a surrogate pair)
    function NoLoneSurrogate([string]$s) {
      for ($i = 0; $i -lt $s.Length; $i++) {
        if ([char]::IsHighSurrogate($s[$i])) { if ($i + 1 -ge $s.Length -or -not [char]::IsLowSurrogate($s[$i + 1])) { return $false }; $i++ }
        elseif ([char]::IsLowSurrogate($s[$i])) { return $false }
      }
      $true
    }
  }
  It 'measures <Name> as <Cells> cells' -ForEach @(
    @{ Name = 'ASCII';                       Text = 'abc';                                   Cells = 3 }
    @{ Name = 'nothing';                     Text = '';                                      Cells = 0 }
    @{ Name = 'two CJK characters';          Text = [string]::new([char[]]@([char]0x754C, [char]0x754C)); Cells = 4 }
    @{ Name = 'a combining accent';          Text = "e$([char]0x0301)";                      Cells = 1 }
    @{ Name = 'an emoji (surrogate pair)';   Text = [char]::ConvertFromUtf32(0x1F600);        Cells = 2 }
    @{ Name = 'a zero-width joiner';         Text = "a$([char]0x200D)b";                     Cells = 2 }
    @{ Name = 'ctop''s own symbols';         Text = '█▒·▁░▼∞→│…Σ';                           Cells = 11 }
    @{ Name = 'Hangul';                      Text = [string]::new([char[]]@([char]0xD55C, [char]0xAE00)); Cells = 4 }
    @{ Name = 'fullwidth letters';           Text = [string]::new([char[]]@([char]0xFF21, [char]0xFF22)); Cells = 4 }
  ) {
    Get-CellWidth $Text | Should -Be $Cells
  }
  It 'Fit makes exactly <Width> cells of <Name>, without splitting a character' -ForEach @(
    @{ Name = 'two CJK in 4';  Text = [string]::new([char[]]@([char]0x754C, [char]0x754C)); Width = 4 }
    @{ Name = 'three CJK in 4'; Text = [string]::new([char[]]@([char]0x754C, [char]0x754C, [char]0x754C)); Width = 4 }
    @{ Name = 'three CJK in 5'; Text = [string]::new([char[]]@([char]0x754C, [char]0x754C, [char]0x754C)); Width = 5 }
    @{ Name = 'emoji in 2';    Text = ([char]::ConvertFromUtf32(0x1F600) * 3); Width = 2 }
    @{ Name = 'emoji in 3';    Text = ([char]::ConvertFromUtf32(0x1F600) * 3); Width = 3 }
    @{ Name = 'accents in 3';  Text = ("e$([char]0x0301)" * 5); Width = 3 }
    @{ Name = 'ASCII in 4';    Text = 'abcdefgh'; Width = 4 }
  ) {
    foreach ($align in 'L', 'R') {
      $out = Fit $Text $Width $align
      Get-CellWidth $out | Should -Be $Width
      NoLoneSurrogate $out | Should -BeTrue
    }
  }
  It 'Fit keeps short text as is, padded: <Name>' -ForEach @(
    @{ Name = 'CJK'; Text = [string]::new([char[]]@([char]0x754C, [char]0x754C)); Width = 6; Want = ([string]::new([char[]]@([char]0x754C, [char]0x754C)) + '  ') }
  ) {
    Fit $Text $Width 'L' | Should -BeExactly $Want
  }
  It 'Limit-Cells cuts on whole characters: <Name>' -ForEach @(
    @{ Name = 'CJK in 3';       Text = [string]::new([char[]]@([char]0x754C, [char]0x754C)); Cells = 3; Want = [string][char]0x754C }
    @{ Name = 'accent kept';    Text = "e$([char]0x0301)x"; Cells = 1; Want = "e$([char]0x0301)" }
    @{ Name = 'emoji not half'; Text = ([char]::ConvertFromUtf32(0x1F600) + 'x'); Cells = 1; Want = '' }
    @{ Name = 'ASCII';          Text = 'abcdef'; Cells = 2; Want = 'ab' }
  ) {
    Limit-Cells $Text $Cells | Should -BeExactly $Want
  }
  It 'Wrap-Cell keeps every piece within the width: <Name>' -ForEach @(
    @{ Name = 'a CJK title'; Text = ([string]::new([char[]]@([char]0x6F22, [char]0x5B57, [char]0x306E, [char]0x30BF, [char]0x30A4, [char]0x30C8, [char]0x30EB)) * 4); Width = 9; Lines = 3; Path = $false }
    @{ Name = 'a CJK path';  Text = ('/home/u/' + ([string]::new([char[]]@([char]0x6F22, [char]0x5B57)) * 10)); Width = 9; Lines = 2; Path = $true }
    @{ Name = 'emoji words'; Text = (([char]::ConvertFromUtf32(0x1F600) * 3 + ' ') * 6); Width = 7; Lines = 3; Path = $false }
  ) {
    foreach ($piece in (Wrap-Cell $Text $Width $Lines $Path)) {
      Get-CellWidth $piece | Should -BeLessOrEqual $Width
      NoLoneSurrogate $piece | Should -BeTrue
    }
  }
  It 'Format-Row pads every cell to its column in cells, so the next column lines up (<Align>)' -ForEach @(@{ Align = 'L' }, @{ Align = 'R' }) {
    $cols = @([pscustomobject]@{ Name = 'NAME'; Width = 12; Align = $Align; Fixed = 0 },
              [pscustomobject]@{ Name = 'KIND'; Width = 5; Align = 'L'; Fixed = 5 })
    $wide = [pscustomobject]@{ NAME = ([string]::new([char[]]@([char]0x65E5, [char]0x672C, [char]0x8A9E)) + '-x'); KIND = 'k' }
    $plain = [pscustomobject]@{ NAME = 'plain-x'; KIND = 'k' }
    foreach ($r in $wide, $plain) {
      $line = @(Format-Row $cols $r '  ' 1)[0]
      Get-CellWidth (Strip-Ansi $line) | Should -Be (12 + 2 + 5) -Because "[$line]"
    }
  }
  It 'Format-Row keeps a child <Depth> deep to a NAME of 12 cells, with some of its name' -ForEach @(@{ Depth = 1 }, @{ Depth = 3 }, @{ Depth = 4 }, @{ Depth = 7 }) {
    $cols = @([pscustomobject]@{ Name = 'NAME'; Fixed = 0; Width = 12; Align = 'L' }, [pscustomobject]@{ Name = 'KIND'; Fixed = 8; Width = 8; Align = 'L' })
    $r = [pscustomobject]@{ NAME = ('  ' * $Depth) + '└ Explore (a1b2c3d4)'; KIND = 'subagent'; _TreeLast = $true; _Parent = 's1'; _Act = @{} }
    $lines = @(Format-Row $cols $r '  ' 2 | ForEach-Object { $_ } | ForEach-Object { Strip-Ansi $_ })
    foreach ($l in $lines) { Get-CellWidth $l | Should -Be 22 }
    $lines[0] | Should -Match '^ +└ Exp.* subagent$'
  }
  It 'Format-Row keeps a STATE with a +N subagent badge to its column in cells (width <Width>)' -ForEach @(
    @{ Width = 13 }   # the badge fits: own text, badge, padding
    @{ Width = 9 }    # it does not: the cell is cut to the column
  ) {
    $cols = @([pscustomobject]@{ Name = 'STATE'; Width = $Width; Align = 'L'; Fixed = $Width },
              [pscustomobject]@{ Name = 'KIND'; Width = 4; Align = 'L'; Fixed = 4 })
    $r = [pscustomobject]@{ STATE = "waiting: $([char]0x754C)"; KIND = 'test'; _LiveKids = 1 }
    $line = @(Format-Row $cols $r '  ' 1)[0]
    Get-CellWidth (Strip-Ansi $line) | Should -Be ($Width + 2 + 4) -Because "[$line]"
  }
  It 'Wrap-Cell keeps a path to <Lines> lines of <Width> cells and keeps its tail: <Name>' -ForEach @(
    @{ Name = 'wide tail, odd width';   Text = ('/x/ab/' + ([string][char]0x754C * 6));  Width = 9;  Lines = 2 }
    @{ Name = 'all wide, odd width';    Text = ([string][char]0x754C * 20);              Width = 7;  Lines = 3 }
    @{ Name = 'mixed, odd width';       Text = ('/a' + ([string][char]0x754C) + 'b') * 9; Width = 5;  Lines = 2 }
    @{ Name = 'mixed, even width';      Text = ('/a' + ([string][char]0x754C) + 'b') * 9; Width = 6;  Lines = 3 }
    @{ Name = 'emoji';                  Text = ('/p/' + ([char]::ConvertFromUtf32(0x1F600) * 8)); Width = 5; Lines = 2 }
    @{ Name = 'narrow only';            Text = '/home/u/' + ('abcdefgh' * 4);            Width = 9;  Lines = 2 }
  ) {
    $pieces = Wrap-Cell $Text $Width $Lines $true   # already an array (,$parts); @() would nest it
    $pieces.Count | Should -BeLessOrEqual $Lines -Because ($pieces -join ' | ')
    foreach ($p in $pieces) { Get-CellWidth $p | Should -BeLessOrEqual $Width }
    $joined = (-join $pieces).TrimStart([char]0x2026)
    $Text.EndsWith($joined) | Should -BeTrue -Because "the tail identifies the path: [$(-join $pieces)]"
  }
  It 'measures every BMP character, alone and after a letter, as its text elements do (the fast path agrees)' {
    # the oracle: text elements one by one, never the fast path
    function Slow([string]$t) { $w = 0; $en = [Globalization.StringInfo]::GetTextElementEnumerator($t); while ($en.MoveNext()) { $w += Get-ElementCells ([string]$en.Current) }; $w }
    $bad = [Collections.Generic.List[string]]::new()
    for ($cp = 0x20; $cp -le 0xFFFF; $cp++) {
      if ($cp -ge 0xD800 -and $cp -le 0xDFFF) { continue }
      if ($cp -ge 0x7F -and $cp -le 0x9F) { continue }   # controls: Clean / Protect-TerminalText replace them first
      $ch = [string][char]$cp
      foreach ($t in $ch, "a$ch") { if ((Get-CellWidth $t) -ne (Slow $t)) { $bad.Add(('U+{0:X4} in "{1}"' -f $cp, $(if ($t.Length -gt 1) { 'a+' } else { '' }))) } }
      if ($bad.Count -ge 10) { break }
    }
    $bad | Should -BeNullOrEmpty
  }
  It 'measures a flag (two regional indicators) as two cells' -Skip:($PSVersionTable.PSEdition -eq 'Desktop') {
    # .NET Framework (Windows PowerShell 5.1) splits the pair into two text elements: there it measures 4
    Get-CellWidth ([char]::ConvertFromUtf32(0x1F1FA) + [char]::ConvertFromUtf32(0x1F1F8)) | Should -Be 2
  }
  It 'Limit-Chars and Last-Chars cut only where the cells see a character end: <Name>' -ForEach @(
    # $Split: where in $Seq the cut falls. On PowerShell 7 each $Seq is one text element (one character to the
    # cells); Windows PowerShell 5.1's older rules split some, and its cells split them the same way.
    @{ Name = 'an emoji sequence (woman, joiner, laptop)'; Split = 3; Seq = [char]::ConvertFromUtf32(0x1F469) + [char]0x200D + [char]::ConvertFromUtf32(0x1F4BB) }
    @{ Name = 'a flag (two regional indicators)'; Split = 2; Seq = [char]::ConvertFromUtf32(0x1F1FA) + [char]::ConvertFromUtf32(0x1F1F8) }
    @{ Name = 'a joiner before a pictograph below U+0300 (woman, joiner, copyright sign)'; Split = 3; Seq = [char]::ConvertFromUtf32(0x1F469) + [char]0x200D + [char]0xA9 }
    @{ Name = 'a prepended sign before a digit (U+0600, 1)'; Split = 1; Seq = [string][char]0x600 + '1' }
    @{ Name = 'CR LF'; Split = 1; Seq = "`r`n" }
    @{ Name = 'a supplementary mark after its letter'; Split = 1; Seq = 'e' + [char]::ConvertFromUtf32(0x1D167) }
  ) {
    $head = 120 - $Split; $s = ('a' * $head) + $Seq + ' tail'   # the cut at 120 falls $Split into $Seq
    $cut = Limit-Chars $s 120
    $s.StartsWith($cut) | Should -BeTrue
    @([Globalization.StringInfo]::ParseCombiningCharacters($s)) + $s.Length | Should -Contain $cut.Length
    if ($PSVersionTable.PSEdition -eq 'Core') { $cut | Should -BeExactly ('a' * $head) }
    # and Last-Chars from the end: the tail starts where an element does
    $rest = 120 - ($Seq.Length - $Split); $t = 'head ' + $Seq + ('a' * $rest)
    $tail = Last-Chars $t 120
    $t.EndsWith($tail) | Should -BeTrue
    @([Globalization.StringInfo]::ParseCombiningCharacters($t)) | Should -Contain ($t.Length - $tail.Length)
    if ($PSVersionTable.PSEdition -eq 'Core') { $tail | Should -BeExactly ('a' * $rest) }
  }
  It 'Limit-Chars / Last-Chars keep a supplementary combining mark with its letter' {
    $mark = [char]::ConvertFromUtf32(0x1D167)          # MUSICAL SYMBOL COMBINING TREMOLO-1: a surrogate pair, category Mn
    $s = "a$($mark)x"                                   # 'a' and its mark are one text element
    Limit-Chars $s 1 | Should -BeExactly ''             # the letter cannot leave without its mark
    Limit-Chars $s 3 | Should -BeExactly "a$mark"
    Last-Chars $s 3 | Should -BeExactly 'x'             # nor the mark start a tail on its own
    Last-Chars $s 4 | Should -BeExactly $s
  }
  It 'Truncate-Ansi stops at <N> cells, with color codes around' {
    $E = [char]27; $t = "$E[31m" + ([string][char]0x754C * 5) + "$E[0m"
    $out = Truncate-Ansi $t 5
    Get-CellWidth (Strip-Ansi $out) | Should -BeLessOrEqual 5
  }
}

Describe 'Get-QuestionLines (peek: a question waiting on you)' {
  It 'gives one plain line per question, choice and note' {
    $qs = @(@{ Text = 'Which DB?'; Header = 'DB'; Multi = $false; Options = @('SQLite: fast', 'Postgres: real') },
            @{ Text = 'Which suites?'; Header = ''; Multi = $true; Options = @('unit') })
    $lines = @(foreach ($l in (Get-QuestionLines $qs)) { $l | Should -BeOfType [hashtable]; $l.Text })   # a nested array draws as a blank line
    ($lines -join "`n") | Should -Match 'QUESTION +\[DB\] Which DB\?'
    ($lines -join "`n") | Should -Match '1\. SQLite: fast'
    ($lines -join "`n") | Should -Match '2\. Postgres: real'
    ($lines -join "`n") | Should -Match 'Which suites\?'
    ($lines -join "`n") | Should -Match '\(choose any\)'
    $lines.Count | Should -Be 7
  }
  It 'gives nothing when no question is waiting' {
    @(Get-QuestionLines @()).Count | Should -Be 0
  }
}

Describe 'moving the cursor after the window shrank (a resize while a frame is drawn)' {
  It 'keeps the row inside the console buffer' {
    Mock Get-ConsoleBufferHeight { 40 }
    $t = Get-CursorTarget 0 50
    $t[1] | Should -Be 39
    (Get-CursorTarget 0 12)[1] | Should -Be 12
  }
  It 'does not stop ctop when the console refuses the move' {
    Mock Get-ConsoleBufferHeight { 0 }   # no console here (output redirected): the move itself throws
    { Set-ConsoleCursor 0 50 } | Should -Not -Throw
  }
}

Describe 'BRANCH: at most 14 wide, a longer name on the row''s second line; LAST ACTION gets the room' {
  BeforeAll {
    # the real column table, from ctop.ps1 itself (Import-Ctop defines only the functions)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    $script:ColumnsText = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:Columns' }, $true).Right.Extent.Text
    function Columns { $cs = & ([scriptblock]::Create($script:ColumnsText)); foreach ($c in $cs) { if ($c.Auto) { $c.Floor = $c.Fixed } }; $cs }
    function Lay([object[]]$rows, [int]$avail, [string[]]$only) {
      foreach ($r in $rows) { foreach ($f in '_Widths', '_Dirty') { if (-not $r.PSObject.Properties[$f]) { $r | Add-Member $f $null } } }   # ctop's rows carry these
      $cands = @(Columns); if ($only) { $cands = @($cands | Where-Object { $_.Name -in $only }) }
      $out = @{}; foreach ($c in (Layout-Columns $cands $rows $avail '  ')) { $out[$c.Name] = [int]$c.Width }; $out
    }
    $script:Color = $false
    $one = @([pscustomobject]@{ Name = 'BRANCH'; Width = 14; Align = 'L'; Fixed = 14 })
  }
  BeforeEach {
    $script:HighWater = @{}; $script:AutoWidth = @{}
    $script:Layouts = @('wrap', 'truncate'); $script:LayoutMode = 0; $script:Compact = $false
  }
  It 'is <Want> wide for <Names>' -ForEach @(
    @{ Names = @('claude/display-polish', 'main'); Want = 14 }
    @{ Names = @('feature/x1', 'main');            Want = 10 }
    @{ Names = @('main', 'master');                Want = 6 }    # the header's own width
  ) {
    $rows = @($Names | ForEach-Object { [pscustomobject]@{ NAME = 'n'; BRANCH = $_ } })
    (Lay $rows 400)['BRANCH'] | Should -Be $Want
  }
  It 'sizes a column to the cells its text takes, not to its characters (a STATE in Chinese was cut)' {
    $script:AutoWidth = @{}
    Auto-Width 'STATE' 1 @([pscustomobject]@{ STATE = 'waiting: 需要你的批准'; _LiveKids = 0; _Focus = '' }) | Should -Be 21
  }
  # it narrowed after ~5 s, so the columns moved back and forth as the longest STATE came and went
  It 'widens a column at once, and narrows it 5 minutes after its content last needed the width' {
    $wide = { param($s) Auto-Width 'STATE' 1 @([pscustomobject]@{ STATE = $s; _LiveKids = 0; _Focus = '' }) }
    $later = { param($m) $script:AutoWidth['STATE'].At -= 60 * $m }
    & $wide 'thinking' | Should -Be 8
    & $wide 'awaiting 2 jobs' | Should -Be 15
    & $later 4.9; & $wide 'thinking' | Should -Be 15
    & $wide 'awaiting 2 jobs' | Should -Be 15      # needed again: the 5 minutes start over
    & $later 4.9; & $wide 'thinking' | Should -Be 15
    & $later 0.2; & $wide 'thinking' | Should -Be 8
  }
  # the function's own text, with the computer's clock in the test's hands (Sol's round 1 on PR #13)
  It 'does not narrow a column early, nor late, for a change of the computer''s clock' {
    $script:Clock = [datetime]'2026-12-23T12:00:00'
    $text = ${function:Auto-Width}.ToString() -replace '\[datetime\]::(Utc)?Now\b|\(?Get-Date\b\)?', '$script:Clock'
    ${function:Auto-Width} = [scriptblock]::Create($text)
    $wide = { param($s) Auto-Width 'STATE' 1 @([pscustomobject]@{ STATE = $s; _LiveKids = 0; _Focus = '' }) }
    & $wide 'awaiting 2 jobs' | Should -Be 15
    $script:Clock = $script:Clock.AddHours(1); & $wide 'thinking' | Should -Be 15 -Because 'the clock went on an hour, not the time'
  }
  It 'keeps BRANCH at its most cells for 5 minutes after a branch last filled them, however long an earlier one was' {
    $lay = { param($b) (Lay @([pscustomobject]@{ NAME = 'n'; BRANCH = $b }) 400)['BRANCH'] }
    $later = { param($m) $script:AutoWidth['BRANCH'].At -= 60 * $m }
    & $lay 'claude/display-polish' | Should -Be 14   # 21, cut to 14
    & $later 4.9; & $lay 'feature/fourte' | Should -Be 14
    & $later 0.2; & $lay 'main' | Should -Be 14
  }
  It 'takes -Sort and -Layout whatever their case (<Sort>, <Layout>)' -ForEach @(@{ Sort = 'Cost'; Layout = 'Truncate' }, @{ Sort = 'cost'; Layout = 'truncate' }) {
    $modes = $script:SortModes, $script:SortMode, $script:Layouts, $script:LayoutMode
    try {   # the main script's own lines, which Import-Ctop does not run
      foreach ($name in 'SortModes', 'SortMode', 'Layouts', 'LayoutMode') {
        $a = $ctopAst.Find({ param($n) $n.GetType().Name -eq 'AssignmentStatementAst' -and $n.Left.Extent.Text -eq "`$script:$name" }, $false)
        . ([scriptblock]::Create($a.Extent.Text))
      }
      $script:SortModes[$script:SortMode] | Should -Be 'cost'      # -1 is the last mode: cache
      $script:SortMode, $script:LayoutMode | Should -Be @(3, 1)
    } finally { $script:SortModes, $script:SortMode, $script:Layouts, $script:LayoutMode = $modes }
  }
  It 'keeps plain auto and flex widths until the row is dirty' {
    $csi = "$([char]27)[35m"
    Auto-Width 'MODEL' 1 @([pscustomobject]@{ MODEL = "feature/${csi}demo" }) | Should -Be 12
    $r = [pscustomobject]@{ BRANCH = "feat/${csi}demo"; TITLE = "title${csi}  text"; _Dirty = $true; _Widths = $null }
    $names = @('BRANCH', 'TITLE')
    (Lay @($r) 400 $names)['BRANCH'] | Should -Be 9
    $r._Widths['BRANCH'] | Should -Be 9
    $r._Widths['TITLE'] | Should -Be 10

    $r._Dirty = $false; $widths = $r._Widths
    $null = Lay @($r) 400 $names
    [object]::ReferenceEquals($r._Widths, $widths) | Should -BeTrue

    $r.BRANCH += '/x'; $r.TITLE += ' again'; $r._Dirty = $true
    (Lay @($r) 400 $names)['BRANCH'] | Should -Be 11
    $r._Widths['TITLE'] | Should -Be 16
  }
  It 'continues a longer name on the second line' {
    $lines = Format-Row $one ([pscustomobject]@{ BRANCH = 'claude/display-columns' }) '  ' 2
    @($lines | ForEach-Object { (Strip-Ansi $_).TrimEnd() }) | Should -Be @('claude/display', '-columns')
  }
  It 'keeps the end of a name over 28 characters, in two lines' {
    $v = 'wt:claude/a-really-long-branch-name-x'
    $lines = Format-Row $one ([pscustomobject]@{ BRANCH = $v }) '  ' 2
    $lines = @($lines | ForEach-Object { (Strip-Ansi $_).TrimEnd() })
    $lines.Count | Should -Be 2
    -join $lines | Should -BeExactly ([string][char]0x2026 + $v.Substring($v.Length - 27))
  }
  It 'keeps the end in one line (truncate layout)' {
    $v = 'claude/display-columns'
    $lines = @(Format-Row $one ([pscustomobject]@{ BRANCH = $v }) '  ' 1)
    $lines.Count | Should -Be 1
    (Strip-Ansi $lines[0]).TrimEnd() | Should -BeExactly ([string][char]0x2026 + $v.Substring($v.Length - 13))
  }
  It 'gives LAST ACTION the widest share in a 199-wide window' {
    $long = 'Bash cd c:/src/billing-api-repairs && python -m pytest tests/test_reader.py -k fallback -q 2>&1 | tail -20'
    $rows = @(
      [pscustomobject]@{ NAME = '  ├ general-purpose (a1b2c3d4)'; TITLE = 'Build step 7 row 3.6 repair the trusted text path'; STATE = 'awaiting 3 jobs'
                         CACHE = '60m'; RECACHE = '$3.37'; TURN = '40m'; CTX = '421K'; CMP = '3'; 'LAST ACTION' = $long; ACTIVITY = ('▒' * 20)
                         BRANCH = 'claude/display-polish'; AGE = '11h57m'; CWD = 'c:\dev\src\billing-api'; MODEL = 'fable-5-2'; VIA = 'vscode'; COST = '$185.79'
                         PID = '12345'; TURNS = '12'; TOOLS = '345'; KIND = 'interactive'; 'CPU(s)' = '12.3'; 'MEM(MB)' = '512'; RATE = '$15.10' }
    )
    $w = Lay $rows 197
    $w['BRANCH'] | Should -Be 14
    $w['RECACHE'] | Should -Be 7
    $w['LAST ACTION'] | Should -BeGreaterOrEqual 25
    foreach ($n in 'NAME', 'TITLE', 'CWD') { $w['LAST ACTION'] | Should -BeGreaterThan $w[$n] -Because "$n is $($w[$n])" }
  }
  It 'gives width another flexible column can''t use to LAST ACTION before TITLE' {
    $rows = @([pscustomobject]@{ NAME = 'short-name12'; TITLE = ('T' * 80); 'LAST ACTION' = ('L' * 120); CWD = 'c:\x\abcdefghi' })
    $w = Lay $rows 106 @('NAME', 'TITLE', 'LAST ACTION', 'CWD')   # 100 cells for the four, after 3 gaps
    $w['NAME'] | Should -Be 12
    $w['CWD'] | Should -Be 14
    $w['TITLE'] | Should -Be 20          # its share: 100 x 3/15
    $w['LAST ACTION'] | Should -Be 54    # its share (40) and the 14 cells NAME and CWD left
  }
}

# A sparkline shorter than the column (a row that appeared after ctop started) keeps its newest sample at the
# right edge, as a full one does: drawn from the left, it grew rightward while every full one moved left.
Describe 'ACTIVITY: the newest sample at the right edge, however short the history' {
  BeforeAll {
    $script:Color = $false; $script:SparkLen = 20
    $spark = @([pscustomobject]@{ Name = 'ACTIVITY'; Width = 20; Align = 'L'; Fixed = 20 })
  }
  It 'draws <Hist> flush right' -ForEach @(
    @{ Hist = '▒█·' }, @{ Hist = '█' }, @{ Hist = ('█' * 20) }
  ) {
    $line = Strip-Ansi (@(Format-Row $spark ([pscustomobject]@{ ACTIVITY = $Hist }) '  ' 1)[0])
    $line | Should -BeExactly ($Hist.PadLeft(20))
  }
  It 'keeps the newest samples'' place when they are unknown (blank)' {
    $line = Strip-Ansi (@(Format-Row $spark ([pscustomobject]@{ ACTIVITY = '█  ' }) '  ' 1)[0])
    $line.IndexOf('█') | Should -Be 17
    $line.Length | Should -Be 20
  }
  It 'keeps every blank sample in place: <Hist>' -ForEach @(
    @{ Hist = '█  ·' }, @{ Hist = ('█' * 17 + '  ·') }, @{ Hist = '▒   █ ·' }
  ) {
    $line = Strip-Ansi (@(Format-Row $spark ([pscustomobject]@{ ACTIVITY = $Hist }) '  ' 1)[0])
    $line | Should -BeExactly ($Hist.PadLeft(20))
  }
  It 'takes only samples for samples: a value with a line feed at its end is text' {
    Strip-Ansi (@(Format-Row $spark ([pscustomobject]@{ ACTIVITY = "▒█`n" }) '  ' 1)[0]) | Should -BeExactly '▒█'.PadRight(20)
  }
  It 'leaves an empty history blank' {
    (Strip-Ansi (@(Format-Row $spark ([pscustomobject]@{ ACTIVITY = '' }) '  ' 1)[0])).Trim() | Should -BeExactly ''
  }
}

# Text from sessions reaches peek and the closed-sessions list as it was written; an escape sequence in it
# (here ESC[5;8m, blink and hide, which ctop never paints with) must not reach the terminal.
Describe 'session text cannot paint the terminal' {
  BeforeAll {
    Mock Get-WindowWidth { 200 }; Mock Find-Transcript { 'on disk' }
    $script:PriceFrom = 'test'
    $script:X = "$([char]27)[5;8m"
    function Taint($o) { foreach ($p in @($o.PSObject.Properties)) { if ($p.Value -is [string]) { $p.Value = $p.Value + $script:X + 'z' } } }
    function Text($lines) { (@($lines) | ForEach-Object { if ($_ -is [hashtable]) { $_.Text } else { $_ } }) -join "`n" }
  }
  It 'in a session''s peek' {
    $row = [pscustomobject]@{ NAME = 'p-one'; TITLE = 't'; KIND = 'interactive'; VIA = 'cli'; STATE = 'idle'; PID = 1; 'CPU(s)' = 0; 'MEM(MB)' = 0
      AGE = '1m'; IDLE = '1m'; TURN = ''; TURNS = 1; TOOLS = 0; CTX = '-'; MODEL = 'opus-5-5'; BRANCH = 'main'; COST = '$1.00'; RATE = '-'; ACTIVITY = ''
      'LAST ACTION' = '-'; CWD = '/w'; _SessionId = 's'; _Desc = 'the task'; _LaunchCwd = '/v'
      _Act = [pscustomobject]@{ Cost = 1.0; InTok = 0; OutTok = 0; CacheR = 0; CacheW = 0; Compacts = 1; LastCompactTrigger = 'auto'; ToolMix = 'Bash 1'; LastFull = 'said' }
      _Transcript = '/w/s.jsonl'; _StartedAt = (Get-Date) }
    Taint $row; Taint $row._Act
    Text (Build-Peek $row) | Should -Not -Match '\x1b\[5;8m'
  }
  It 'in the closed-sessions list' {
    $rec = [pscustomobject]@{ closedAt = (Get-Date).ToString('o'); why = 'closed'; name = 'n'; title = 't'; sessionId = 's'; cwd = '/w' }
    Taint $rec; $rec.closedAt = (Get-Date).ToString('o')
    $text = Text (Get-ClosedLines @($rec))
    $text | Should -Not -Match '\x1b'
    $text | Should -Match 'nz' -Because 'the text itself is kept'
    @(Get-ClosedLines @($rec, $rec)) | ForEach-Object { $_ -is [string] -or $_ -is [hashtable] | Should -BeTrue -Because 'one line each, for paging' }
    @(Get-ClosedLines @($rec, $rec)).Count | Should -Be 6
  }
  It 'offers no resume command in the closed-sessions list for one with no transcript, and gives the cost its output told' {
    Mock Find-Transcript { }
    $rec = [pscustomobject]@{ closedAt = (Get-Date).ToString('o'); why = 'closed'; name = 'n'; title = ''; sessionId = 's'; cwd = '/w'; entrypoint = 'sdk-cli' }
    Text (Get-ClosedLines @($rec)) | Should -Match '(?m)^ +no transcript on disk: nothing to resume +/w$'
    $rec | Add-Member -NotePropertyName cost -NotePropertyValue 1.254
    $text = Text (Get-ClosedLines @($rec))
    $text | Should -Match '(?m)^ +no transcript on disk: nothing to resume; it cost \$1\.25 +/w$'
    $text | Should -Not -Match '--resume'
  }
  It 'uses the shared resume text in the <View> peek' -Tag 'Step5Witness' -ForEach @(
    @{ View = 'Claude Code'; Agent = ''; Parent = ''; Expected = 'resume in a terminal: +resume marker$' }
    @{ View = 'subagent'; Agent = ''; Parent = 'parent'; Expected = 'resume the parent: +resume marker\)$' }
    @{ View = 'headless Copilot CLI'; Agent = 'copilot-cli'; Parent = ''; Expected = 'resume: +resume marker$' }
  ) {
    Mock Get-ResumeCommand { "resume$([char]27)[31m marker" }
    $row = [pscustomobject]@{ NAME = 'session'; _Agent = $Agent; _SessionId = 's'; _Parent = $Parent
                            _Transcript = '/w/s.jsonl'; _Act = @{ Headless = $true } }
    $text = Text (Build-Peek $row)
    $text | Should -Match "(?m)$Expected"
    $text | Should -Not -Match '(claude|copilot) --resume'
  }
  It 'keeps resume text out of a <Agent> peek' -Tag 'Step5Witness' -ForEach @(
    @{ Agent = 'cline' }
    @{ Agent = 'copilot' }
  ) {
    Mock Get-ResumeCommand { 'resume marker' }
    $row = [pscustomobject]@{ NAME = 'session'; _Agent = $Agent; _SessionId = 's'; _Act = @{} }
    Text (Build-Peek $row) | Should -Not -Match 'resume marker|(claude|copilot) --resume'
  }
  It 'uses the shared resume text in the closed-sessions list' -Tag 'Step5Witness' {
    Mock Get-ResumeCommand { "resume$([char]27)[31m marker" }
    $rec = [pscustomobject]@{ closedAt = (Get-Date).ToString('o'); why = 'closed'; name = 'n'; title = 't'; sessionId = 's'; cwd = '/w' }
    $text = Text (Get-ClosedLines @($rec))
    $text | Should -Match '(?m)^ +resume marker +/w$'
    $text | Should -Not -Match '(claude|copilot) --resume'
  }
  It 'cleans a long text full of starts of title sequences that have no end, without a wait' {
    $text = ([string][char]0x9D + ('a' * 20)) * 5000
    $sw = [Diagnostics.Stopwatch]::StartNew(); $got = Get-PlainSessionText $text; $sw.Stop()
    $got | Should -BeExactly $text.Replace([string][char]0x9D, ' ')
    $sw.ElapsedMilliseconds | Should -BeLessThan 2000 -Because 'looking for each one''s end to the end of the text took 12 s'
  }
  Context 'one rule for session text' -Tag 'SessionTextWitness' {
    BeforeAll {
      $hostile = 'a{0}[31mred{0}[0m{0}]52;c;AAAA/QUJD{1}{2}31mc{3}0;t{4}d{5}e{6}{0}tail' -f
        [char]27, [char]7, [char]0x9B, [char]0x9D, [char]0x9C, [char]0x85, [char]9
      $csi = foreach ($start in "$([char]27)[", [char]0x9B) {
        foreach ($ending in '38:2:255:0:0m', '4:3m', '>4;2m', '<35;1;2M', '=1m') { "$start$ending" }
      }
      $hostile += -join $csi
      $newCsiPayload = '38:2:255:0:0m|4:3m|>4;2m|<35;1;2M|=1m'
      $plain = 'aredcd e tail'
      $literal = [regex]::Escape($plain)
      $script:PriceVer = 2; $script:ScanVer = 2; $script:ScanCache = @{}; $script:ScanVerified = @{}; $script:TailCache = @{}
      $script:Color = $true
      $script:Palette = @{ dim = "$([char]27)[90m"; off = "$([char]27)[0m" }
      $ask = @{ type = 'tool_use'; id = 'toolu_q1'; name = 'AskUserQuestion'; input = @{ questions = @(
        @{ question = $hostile; header = 'Choose'; options = @(@{ label = $hostile }) }
      ) } }
      $entry = @{ type = 'assistant'; sessionId = 's'; timestamp = '2026-10-31T05:19:00Z'; message = @{ role = 'assistant'; model = 'm'; content = @($ask) } }
      $path = Join-Path $TestDrive 'session-text.jsonl'
      [IO.File]::WriteAllLines($path, [string[]]@(($entry | ConvertTo-Json -Compress -Depth 12)))
      $action = Get-LastAction (Get-Item -LiteralPath $path) 'session-text'
      $action.LastFull = $hostile
      $now = Get-Date
      $row = [pscustomobject]@{
        NAME = 'session'; STATE = 'idle'; TITLE = $hostile; CWD = $hostile; _Act = $action; _SessionId = $hostile; _Transcript = $hostile
        _Git = @{ Worktree = $true; Branch = $hostile; Main = $hostile }; _Gone = $now; _Cleared = $true; _Successor = $hostile
        _Jobs = @(@{ Since = $now; Pid = '123'; Label = $hostile; Via = $hostile; Now = $hostile })
        _Hooks = @(@{ Since = $now; Pid = '124'; Label = $hostile }); _LaunchCwd = 'other'; _LaunchedNames = $hostile
        _Launcher = $hostile; _LaunchedBy = @{ JobPid = '234'; Label = $hostile }; _SupStatus = $hostile; _Shape = $hostile; _Desc = $hostile
        AGE = '1m'; IDLE = '30s'; TURN = '1m'; TURNS = '2'; TOOLS = '1'; COST = '$1.00'; RATE = '$2.00'; PID = '12'; 'CPU(s)' = '3'; 'MEM(MB)' = '10'
        _KidJobs = '2'; _Helpers = '1'; _TreeCost = 2.0; _AgentN = '2'; _LaunchN = '1'; _Agent = ''
      }
      $rec = [pscustomobject]@{ closedAt = $now.ToString('o'); name = $hostile; title = $hostile; cwd = $hostile; sessionId = $hostile }
      Mock Get-GitInfo { @{ Branch = '-'; Worktree = $false; Main = '' } }
      $script:History = @{}
      $builders = @{
        cline = New-ClineRow @{ M = @{ session_id = 'cline-test'; source = $hostile; provider = $hostile; exit_code = $hostile }
          Status = $hostile; Kind = $hostile; Began = $now; LastWrite = $now; Act = @{ Cost = 0 } } $false
        copilot = New-CopilotRow @{ Product = $hostile; Written = $now; Act = @{ SessionId = 'chat-test'; Created = $now; ModelId = $hostile; Cost = 0 } } $false
        'copilot-cli' = New-CopilotCliRow @{ Id = 'cli-test'; LastWrite = $now; Y = @{ client_name = $hostile }
          Act = @{ Cost = 0; ShutdownAt = $now; ShutdownType = $hostile; Error = $hostile; Effort = $hostile
            Headless = $true; Unpriced = '1'; Calls = '1'; UnpricedModels = $hostile; Billed = '1'; Compacts = '1' } } $false
      }
      foreach ($r in $builders.Values) {
        foreach ($field in 'NAME','TITLE','STATE','CWD','BRANCH','KIND','MODEL','ACTIVITY','LAST ACTION','_SessionId','_Transcript') { $r.$field = $hostile }
        $r._Act['LastFull'] = $hostile; $r._Act['ToolMix'] = $hostile
        $r.TURNS = '2'; $r.TOOLS = '1'; $r.RATE = '$2.00'
      }
      foreach ($r in @($row) + @($builders.Values)) {
        foreach ($key in 'InTok', 'OutTok', 'CacheR', 'CacheW') { $r._Act[$key] = '100' }
      }
    }
    It 'removes the whole CSI <Intro> with suffix <Ending>' -ForEach @(
      foreach ($intro in 'ESC [', 'U+009B') {
        foreach ($ending in '38:2:255:0:0m', '4:3m', '>4;2m', '<35;1;2M', '=1m') { @{ Intro = $intro; Ending = $ending } }
      }
    ) {
      $csi = if ($Intro -eq 'ESC [') { "$([char]27)[" } else { [string][char]0x9B }
      Clean "a$csi${Ending}z" | Should -BeExactly 'az'
    }
    It 'fits and wraps the plain title within the column' {
      $fit = Fit $row.TITLE 15 L
      $fit | Should -BeExactly 'aredcd e tail  '
      $fit | Should -BeExactly (Fit $plain 15 L)
      Get-CellWidth $fit | Should -Be 15
      Fit $row.TITLE 9 L | Should -BeExactly 'aredcd e…'
      (Wrap-Cell $row.TITLE 7 2 $false) -join '|' | Should -BeExactly 'aredcd|e tail'
    }
    It 'uses the plain last action in hover' {
      (Get-HoverParts $row 'LAST ACTION').Value | Should -BeExactly $plain
    }
    It 'reads the plain question and choice from the transcript' {
      $action.Questions[0].Text | Should -BeExactly $plain
      $action.Questions[0].Options[0] | Should -BeExactly $plain
    }
    It 'peeks at the same plain fields without disturbing trusted color' {
      $peek = Text (Build-Peek $row)
      foreach ($label in 'TITLE','CWD','LAST ACTION') { $peek | Should -Match "(?m)^  $label +$literal$" }
      $peek | Should -Match "(?m)^  QUESTION +\[Choose\] $literal$"
      $peek | Should -Match "(?m)^ +1\. $literal$"
      $painted = Paint $row.STATE (Cell-Color 'STATE' $row)
      $painted | Should -Match '^\x1b\['
      $peek | Should -Match ('(?m)^  STATE +' + [regex]::Escape($painted))
      $peek | Should -Not -Match ('31m|0;t|QUJD|[\x80-\x9F]|\x1b(?!\[(?:0|90)m)' + '|' + $newCsiPayload)
    }
    It 'shows the plain title and directory in the closed-sessions list' {
      $closed = Get-ClosedLines @($rec)
      $closed[2].EndsWith($plain) | Should -BeTrue
      $closed[3].EndsWith($plain) | Should -BeTrue
      (Text $closed) | Should -Not -Match ('31m|0;t|QUJD|[\x1b\x80-\x9F]' + '|' + $newCsiPayload)
    }
    It 'copies the plain directory and the plain title where contact lists it' {
      Format-Contact $row 'box' | Should -Match "(?m)^Directory: +$literal$"
      $chat = Format-Contact $builders.copilot 'box'
      $chat | Should -Match "(?m)^Title: +$literal$"
      $chat | Should -Match "(?m)^Directory: +$literal$"
    }
    It 'keeps the plain command when deriving a job label' {
      Get-JobLabel $hostile 'program' | Should -BeExactly $plain
    }
    It 'cleans every string field in <Agent> peek' -ForEach @(
      @{ Agent = 'Claude Code'; Build = 'Build-Peek'; Expected = 'session aredcd e…|WORKTREE +yes — branch {0}; main repo {0}$|JOBS +└ running .*via {0}, now in {0}, pid 123\) {0}$' }
      @{ Agent = 'cline'; Build = 'Build-ClinePeek'; Expected = 'Cline session from {0}|Cline says: {0}|exit code {0}|\({0}\) +BRANCH' }
      @{ Agent = 'copilot'; Build = 'Build-CopilotPeek'; Expected = 'VS Code \({0}\)|\({0}\) +BRANCH' }
      @{ Agent = 'copilot-cli'; Build = 'Build-CopilotCliPeek'; Expected = 'session run by {0}|ENDED +.+\({0}\)|\({0} effort\)|ERROR +{0}|no price \({0}\)|resume: copilot --resume {0}' }
    ) {
      $source = if ($Agent -eq 'Claude Code') { $row } else { $builders[$Agent] }
      # Keep the fixture for the other views and raw copy tests. Call each builder directly because _Agent is tainted too.
      $r = [System.Management.Automation.PSSerializer]::Deserialize([System.Management.Automation.PSSerializer]::Serialize($source, 12))
      $r.STATE = 'idle'; $r._Gone = $now
      $nodes = @($r, $r._Act, $r._Cline, $r._Cline.M, $r._Copilot, $r._CopilotCli, $r._CopilotCli.Y, $r._Git, $r._LaunchedBy)
      foreach ($node in ($nodes + @($r._Jobs) + @($r._Hooks))) {
        if ($node -is [Collections.IDictionary]) {
          foreach ($key in @($node.Keys)) { if ($node[$key] -is [string]) { $node[$key] += $hostile } }
        } elseif ($null -ne $node) {
          foreach ($p in @($node.PSObject.Properties)) { if ($p.Value -is [string]) { $p.Value += $hostile } }
        }
      }
      $before = $r | ConvertTo-Json -Depth 12 -Compress
      $peek = Text (& $Build $r)
      $peek | Should -Not -Match ('31m|0;t|52;c|QUJD|[\x80-\x9F]|\x1b(?!\[(?:0|90)m)' + '|' + $newCsiPayload)
      $painted = Paint "idle$plain" 'dim'
      $painted | Should -Match '^\x1b\[90m'
      $peek | Should -Match ('(?m)^  STATE +' + [regex]::Escape($painted))
      ($r | ConvertTo-Json -Depth 12 -Compress) | Should -BeExactly $before

      $peek = Text (Build-Peek $source)
      foreach ($part in ($Expected -split '\|')) { $peek | Should -Match ('(?m)' + ($part -f $literal)) }
    }
    It 'leaves the input rows, closed log fields and copy values raw after rendering' {
      foreach ($r in @($row) + @($builders.Values)) {
        $before = $r | ConvertTo-Json -Depth 12 -Compress
        $null = Fit $r.TITLE 15 L
        $null = Wrap-Cell $r.TITLE 7 2 $false
        $null = Get-HoverParts $r 'LAST ACTION'
        $null = Build-Peek $r
        $null = Format-Contact $r 'box'
        ($r | ConvertTo-Json -Depth 12 -Compress) | Should -BeExactly $before
        $r.TITLE | Should -BeExactly $hostile
        $r._Act.LastFull | Should -BeExactly $hostile
        (Get-CopyId $r).Text | Should -BeExactly $hostile
      }
      Get-ResumeCommand $row | Should -BeExactly "claude --resume $hostile"
      Get-ResumeCommand $builders['copilot-cli'] | Should -BeExactly "copilot --resume $hostile"
      $null = Get-ClosedLines @($rec)
      $rec.title | Should -BeExactly $hostile
      $rec.cwd | Should -BeExactly $hostile
      (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json).message.content[0].input.questions[0].question | Should -BeExactly $hostile
    }
  }

}

# Help's first page: who needs you, what the bar means, the keys, in one 80x24 screen. Its STATE words are
# painted by the table's own Cell-Color, and named in words, so -NoColor still tells red working from green.
Describe 'help: the first page' {
  BeforeAll {
    $script:Palette = @{ green = "$([char]27)[32m"; yellow = "$([char]27)[33m"; red = "$([char]27)[31m"; magenta = "$([char]27)[35m"
                         cyan = "$([char]27)[36m"; dim = "$([char]27)[90m"; bold = "$([char]27)[1m"; off = "$([char]27)[0m" }
    $script:PriceFrom = 'test'
    function First-Page([int]$w, [int]$h) {
      Mock Get-WindowWidth { $w }.GetNewClosure()
      Mock Get-WindowHeight { $h }.GetNewClosure()
      Mock Write-Frame { $script:Page = @($lines); throw 'first page captured' }
      { Show-Help } | Should -Throw 'first page captured'
      $script:Page
    }
  }
  AfterEach { $script:Color = $false; $script:Mouse = $false }
  It 'fits 80x24 whole, with the keys on it (color <Color>, mouse <Mouse>)' -ForEach @(
    @{ Color = $true; Mouse = $true }, @{ Color = $false; Mouse = $true }, @{ Color = $true; Mouse = $false }
  ) {
    $script:Color = $Color; $script:Mouse = $Mouse
    $sheet = @(Get-HelpCheatSheet)
    $sheet.Count | Should -BeLessOrEqual 19 -Because 'the title, the sheet and the reference''s heading in 21 lines'
    foreach ($l in $sheet) { Get-CellWidth (Strip-Ansi $l) | Should -BeLessOrEqual 79 -Because (Strip-Ansi $l) }
    $page = @(First-Page 80 24 | ForEach-Object { Strip-Ansi $(if ($_ -is [string]) { $_ } else { $_.Text }) })
    $page.Count | Should -BeLessOrEqual 21
    $page[1] | Should -BeExactly 'NEEDS YOU' -Because 'one line each, right under the title (not one nested element)'
    foreach ($want in 'NEEDS YOU', 'BUSY', 'ACTIVITY', 'MOVE ', 'COPY ', 'VIEW ', 'MORE ', 'the full reference') {
      @($page | Where-Object { $_ -match [regex]::Escape($want) }).Count | Should -BeGreaterThan 0 -Because "$want on the first page"
    }
  }
  It 'paints each state as the table does, and names the color in words' {
    $script:Color = $true
    $sheet = @(Get-HelpCheatSheet)
    $red = $script:Palette.red; $green = $script:Palette.green
    @($sheet | Where-Object { $_ -match [regex]::Escape("${red}waiting") }).Count | Should -Be 1
    @($sheet | Where-Object { $_ -match [regex]::Escape("${red}working") }).Count | Should -Be 1 -Because 'silent 2 min with nothing behind it'
    @($sheet | Where-Object { $_ -match [regex]::Escape("${green}working") }).Count | Should -Be 1
    $plain = @($sheet | ForEach-Object { Strip-Ansi $_ })
    @($plain | Where-Object { $_ -match '^  working\s+red\s' }).Count | Should -Be 1
    @($plain | Where-Object { $_ -match '^  working\s+green\s' }).Count | Should -Be 1
    @($plain | Where-Object { $_ -match '^  asks: in LAST ACTION' }).Count | Should -Be 1 -Because 'a question pending under a green working row (Sol, PR #4 round 2)'
    @($plain | Where-Object { $_ -match 'likely a prompt|nothing running|LAST ACTION says|every closed session|call or reply runs' }).Count | Should -Be 0 -Because 'the first page says what ctop sees, on every agent''s rows (Sol, PR #4 round 1)'
  }
  It 'takes its colors from Cell-Color, so it cannot drift from the table' {
    $script:Color = $true
    Mock Cell-Color { 'magenta' }
    $sheet = @(Get-HelpCheatSheet)
    $m = [regex]::Escape($script:Palette.magenta)
    foreach ($state in 'waiting', 'error', 'idle', 'thinking', 'awaiting', 'polling') {
      @($sheet | Where-Object { $_ -match "$m$state" }).Count | Should -BeGreaterThan 0 -Because $state
    }
  }
  It 'offers the mouse line only where the mouse is on' {
    $script:Mouse = $false
    @(Get-HelpCheatSheet | Where-Object { (Strip-Ansi $_) -match '^MOUSE' }).Count | Should -Be 0
    $script:Mouse = $true
    @(Get-HelpCheatSheet | Where-Object { (Strip-Ansi $_) -match '^MOUSE' }).Count | Should -Be 1
  }
}
