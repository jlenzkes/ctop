# The hover box: with the mouse on (Windows), the console reports pointer moves; a framed box under the cell
# the pointer rests on shows the cell in full and what its column means (the help screen's own words).
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:Pricing = @(@{ Match = '^priced$'; In = 5; Out = 25; Read = 0.5; W5 = 6.25; W1h = 10 })
  $script:Color = $false
  function Row([string]$name) {
    [pscustomobject]@{ NAME = $name; STATE = 'working'; CACHE = '43m'; BRANCH = 'claude/a-rather-long-branch-name'; 'LAST ACTION' = 'Bash git log --oneli…'
                       _Act = @{ Model = 'priced'; LastFull = 'Bash git log --oneline -5 --graph'; Cost = 1.0 }; _Cache = @{ Kind = 'warm'; Ttl = '1h'; MinutesLeft = 43; RecacheTokens = 220000; Anchor = [datetime]::UtcNow.AddMinutes(-17) }
                       _Parent = $null; _TreeCost = $null; COST = '$1.00' }
  }
}

Describe 'Get-ColumnAt' {
  It 'is <Want> at x = <X>' -ForEach @(
    @{ X = 0; Want = 'NAME' }, @{ X = 9; Want = 'NAME' }, @{ X = 10; Want = $null }, @{ X = 12; Want = 'STATE' }
    @{ X = 19; Want = 'STATE' }, @{ X = 20; Want = $null }, @{ X = -1; Want = $null }
  ) {
    (Get-ColumnAt $X $null @(@{ Name = 'NAME'; Width = 10; X = 0 }, @{ Name = 'STATE'; Width = 8; X = 12 })).Name | Should -Be $Want
  }
}

Describe 'Get-ColumnMeaning' {
  It 'takes a column''s words from the help screen, continuation lines joined' {
    Get-ColumnMeaning 'CACHE' | Should -Match '^prompt cache: minutes left while warm'
    Get-ColumnMeaning 'TURN' | Should -Match 'Yellow >= 10 min, red >= 30 min$'
    Get-ColumnMeaning 'LAST ACTION' | Should -Match '^newest tool call'
  }
  It 'ends COST''s words with where prices come from' {
    $script:PriceFrom = 'the built-in table, read today'
    Get-ColumnMeaning 'COST' | Should -Match 'Yellow >= \$100 Prices: the built-in table, read today$'
  }
  It 'is empty for a name that is no column' {
    Get-ColumnMeaning 'NOPE' | Should -BeNullOrEmpty
  }
  It 'has words for every column of the table' {
    # the real column table, from ctop.ps1 itself (Import-Ctop defines only the functions)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'ctop.ps1'), [ref]$null, [ref]$null)
    $text = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:Columns' }, $true).Right.Extent.Text
    $names = @((& ([scriptblock]::Create($text))) | ForEach-Object { $_.Name })
    $names.Count | Should -BeGreaterThan 20
    @($names | Where-Object { -not (Get-ColumnMeaning $_) }) | Should -BeNullOrEmpty
    Get-ColumnMeaning 'MEM(MB)' | Should -Match 'memory'
    Get-ColumnMeaning 'CPU(s)' | Should -Match 'CPU'
  }
}

Describe 'Column help and hover' {
  BeforeEach {
    $savedPriceFrom = $script:PriceFrom
    Mock Write-Frame {
      $script:HelpLines = $lines
      throw 'help frame captured'
    }
    Mock Get-WindowHeight { 900 }; Mock Get-WindowWidth { 80 }
  }
  AfterEach { $script:PriceFrom = $savedPriceFrom }

  It 'shows a changed column record in help and hover' {
    $columns = @(Get-ColumnDescriptions)
    $turn = $columns | Where-Object Name -eq 'TURN'
    $turn.Meaning = @('new first line', 'new continuation'); ($columns | Where-Object Name -eq 'PID').Meaning = 'one line, not in a list'
    Mock Get-ColumnDescriptions { $columns }

    { Show-Help } | Should -Throw 'help frame captured'
    $script:HelpLines | Should -Contain '  TURN        T  new first line'
    $script:HelpLines | Should -Contain '                 new continuation'
    Get-ColumnMeaning 'TURN' | Should -BeExactly 'new first line new continuation'
    $script:HelpLines | Should -Contain '  PID         O  one line, not in a list'; Get-ColumnMeaning 'PID' | Should -BeExactly 'one line, not in a list'
  }
  It 'has the mouse''s part of help whole at 80 columns' {
    { Show-Help } | Should -Throw 'help frame captured'
    $l = @($script:HelpLines | ForEach-Object { if ($_ -is [string]) { Strip-Ansi $_ } else { [string]$_.Text } })
    $from = [array]::IndexOf($l, 'MOUSE'); $from | Should -BeGreaterThan 0
    $part = @($l[$from..([array]::IndexOf($l, '', $from))])
    foreach ($x in $part) { Get-CellWidth $x | Should -BeLessOrEqual 79 -Because $x }
    $part -join ' ' -replace '\s+', ' ' | Should -Match 'a key press, or when the pointer moves off'
  }
  It 'uses the current price source in help and hover after the source changes' {
    $script:PriceFrom = 'first price source'
    Get-ColumnMeaning 'COST' | Should -Match 'Prices: first price source$'
    $script:PriceFrom = 'second price source'

    { Show-Help } | Should -Throw 'help frame captured'
    $script:HelpLines | Should -Contain '                 Prices: second price source'
    Get-ColumnMeaning 'COST' | Should -Match 'Prices: second price source$'
  }
}

Describe 'Get-HoverParts' {
  It 'shows a CACHE cell as peek does, and what the column means' {
    $p = Get-HoverParts (Row 'ctop-cc') 'CACHE'
    $p.Title | Should -Be 'CACHE · ctop-cc'
    $p.Value | Should -Match '^warm, 43 min left \(1h, last call [0-9:]{8}\) · next turn ≈ \$0\.11 warm, \$2\.20 cold \(220K tokens\)'
    $p.Meaning | Should -Match '^prompt cache: minutes left'
  }
  It 'shows LAST ACTION and BRANCH whole, where the cells are cut' {
    (Get-HoverParts (Row 'a') 'LAST ACTION').Value | Should -Be 'Bash git log --oneline -5 --graph'
    (Get-HoverParts (Row 'a') 'BRANCH').Value | Should -Be 'claude/a-rather-long-branch-name'
  }
  It 'names a subagent row without its tree rail' {
    $r = Row '  ├ general-purpose'; $r._Parent = 'p'
    (Get-HoverParts $r 'STATE').Title | Should -Be 'STATE · general-purpose'
  }
  It 'says of a background job''s row what each cell is of a job, not of a session (<Column>)' -ForEach @(
    @{ Column = 'NAME'; Says = '^the shell that runs it' }
    @{ Column = 'TITLE'; Says = '^the command' }
    @{ Column = 'PID'; Says = '^the job''s own process' }
    @{ Column = 'LAST ACTION'; Says = '^what the command runs now' }
  ) {
    $p = Get-HoverParts (New-JobRow @{ Label = 'sleep 300'; Pid = 77; Kind = 'bash'; Now = 'sleep.exe'; Cpu = 0 } 's1' 's1' $null 1) $Column
    $p.Meaning | Should -Match $Says
    $p.Meaning | Should -Not -BeLike "*$(Get-ColumnMeaning $Column)*"
  }
  It 'names a session whole whose own name starts with a tree glyph' {
    (Get-HoverParts (Row '└ notes') 'STATE').Title | Should -Be 'STATE · └ notes'
  }
  It 'says what the mark after STATE means, in the cells that have one (<Focus>)' -ForEach @(
    @{ Focus = '◆'; Words = 'open in VS Code: the window you used last' }
    @{ Focus = '◇'; Words = 'open in VS Code: a window, not the one you used last' }
  ) {
    $r = Row 'a'; $r | Add-Member -NotePropertyName _Focus -NotePropertyValue $Focus
    (Get-HoverParts $r 'STATE').Value | Should -BeExactly "working · $Focus $Words"
  }
  It 'shows a STATE without a mark as it is' {
    $r = Row 'a'; $r | Add-Member -NotePropertyName _Focus -NotePropertyValue ''
    (Get-HoverParts $r 'STATE').Value | Should -BeExactly 'working'
    (Get-HoverParts (Row 'a') 'STATE').Value | Should -BeExactly 'working'
  }
  It 'drops control characters from the value and the title, as the table''s cells do' {
    $r = [pscustomobject]@{ NAME = "n$([char]27)[31mred"; 'LAST ACTION' = 'x'; _Act = @{ LastFull = "a$([char]27)[31mred$([char]27)[0m b" } }
    $p = Get-HoverParts $r 'LAST ACTION'
    $p.Value | Should -Not -Match '[\x00-\x1F\x7F]'
    $p.Title | Should -Not -Match '[\x00-\x1F\x7F]'
  }
  # U+009B (CSI) and U+009D (OSC) are removed with their parameters and payload.
  It 'drops C1 control characters (U+0080 to U+009F) from the value and the title' {
    $c1 = "$([char]0x80)$([char]0x9B)31m$([char]0x9D)0;t$([char]0x9C)$([char]0x9F)"
    $r = [pscustomobject]@{ NAME = "n${c1}x"; 'LAST ACTION' = 'x'; _Act = @{ LastFull = "a$([char]27)b$([char]0x7F)c${c1}d" } }
    $p = Get-HoverParts $r 'LAST ACTION'
    $p.Value | Should -Not -Match '[\x00-\x1F\x7F-\x9F]'
    $p.Title | Should -Not -Match '[\x00-\x1F\x7F-\x9F]'
    $p.Value | Should -Be 'ab c d'
    $p.Title | Should -Be 'LAST ACTION · n x'
  }
  It 'keeps the words after a name that starts a title sequence it does not end' {
    $r = Row 'a'; $r | Add-Member -NotePropertyName MODEL -NotePropertyValue "m$([char]0x9D)0;t"; $r._Act.Effort = 'high'
    (Get-HoverParts $r 'MODEL').Value | Should -BeExactly 'm 0;t · thinking high'
  }
  It 'says what RECACHE prices' {
    (Get-HoverParts (Row 'a') 'RECACHE').Value | Should -Match '^\$2\.20 to write 220K tokens back into the cache \(1h\)'
  }
  # COST's meaning uses the same plain-text rule as the value and title before the box wraps it.
  Context 'with a control character in the pricing file''s name' {
    BeforeAll { $script:SavedPriceFrom = $script:PriceFrom }
    AfterAll { $script:PriceFrom = $script:SavedPriceFrom }
    It 'drops it from COST''s meaning, as from the value and the title, before the box wraps it' {
      $c = "$([char]0x9B)$([char]0x85)$([char]27)"
      $script:PriceFrom = "-PricingFile C:\p\audit${c}-pricing.json"
      $p = Get-HoverParts (Row 'a') 'COST'
      $p.Meaning | Should -Not -Match '[\x00-\x1F\x7F-\x9F]'
      $p.Meaning | Should -Match 'audit -pricing\.json$'
    }
    It 'wraps COST''s meaning as the plain form does (width <Width>)' -ForEach @(@{ Width = 19 }, @{ Width = 24 }, @{ Width = 40 }, @{ Width = 61 }) {
      $shown = @{ Cols = @(@{ Name = 'COST'; Width = 10; X = 0 }); BodyY0 = 4; BodyMap = @(0, 0) }
      $view = [pscustomobject]@{ Hover = [pscustomobject]@{ X = 3; Y = 4 }; PeekId = $null }
      $script:PriceFrom = "-PricingFile C:\p\audit$([char]0x9B)-pricing.json"
      $late = @((Get-HoverBox $view @(Row 'a') $Width 30 $shown).Lines)
      $script:PriceFrom = '-PricingFile C:\p\auditricing.json'
      $early = @((Get-HoverBox $view @(Row 'a') $Width 30 $shown).Lines)
      ($late -join "`n") | Should -Not -Match '[\x80-\x9F]'
      ($late -join "`n") | Should -BeExactly ($early -join "`n")
    }
  }
}

Describe 'Split-Words' {
  It 'keeps every line within <W> cells, breaking a word longer than a line' -ForEach @(@{ W = 10 }, @{ W = 16 }) {
    foreach ($l in (Split-Words 'warm, 43 min left (1h, last call 21:12:03) claude/a-rather-long-branch-name' $W 20)) {
      Get-CellWidth $l | Should -BeLessOrEqual $W
    }
  }
  It 'ends with … when there are more than <Max> lines of it' -ForEach @(@{ Max = 2 }) {
    $l = @(Split-Words ('word ' * 40) 12 $Max)
    $l.Count | Should -Be $Max
    $l[-1] | Should -Match '…$'
  }
}

Describe 'Get-HoverBox' {
  BeforeAll {
    $rows = @((Row 'first'), (Row 'second'))
  }
  BeforeEach {
    $shown = @{ Cols = @(@{ Name = 'NAME'; Width = 10; X = 0 }, @{ Name = 'CACHE'; Width = 5; X = 12 }); BodyY0 = 5; BodyMap = @(0, 0, -1, 1, 1) }   # two rows of two lines, a gap line between
  }
  It 'is a framed box under the hovered row, at its column''s left edge' {
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 13; Y = 6 }; PeekId = $null }) $rows 120 40 $shown
    $b.Y | Should -Be 7          # under the first row's two lines (5, 6)
    $b.X | Should -Be 12         # CACHE starts after NAME (10) and the separator (2)
    $b.Lines[0] | Should -Match '^┌ CACHE · first ─+┐$'
    $b.Lines[-1] | Should -Match '^└─+┘$'
    $w = Get-CellWidth (Strip-Ansi $b.Lines[0])
    foreach ($l in $b.Lines) { Get-CellWidth (Strip-Ansi $l) | Should -Be $w }
  }
  It 'opens above the row when there is no room below' {
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 2; Y = 9 }; PeekId = $null }) $rows 120 12 $shown
    ($b.Y + $b.Lines.Count) | Should -BeLessOrEqual 8   # ends above the second row (lines 8, 9)
  }
  # Write-Frame draws a line's first width - 1 cells, so a box reaching the last column would lose its right edge
  It 'keeps its right edge on screen, in the first width - 1 cells Write-Frame draws (width <Width>, column at <X>)' -ForEach @(
    @{ Width = 30; X = 13 }, @{ Width = 60; X = 13 }, @{ Width = 70; X = 13 }, @{ Width = 120; X = 13 }
  ) {
    $shown.Cols = @(@{ Name = 'NAME'; Width = 10; X = 0 }, @{ Name = 'CACHE'; Width = 5; X = 12 }, @{ Name = 'BRANCH'; Width = 100; X = 19 })
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = $X; Y = 6 }; PeekId = $null }) $rows $Width 40 $shown
    ($b.X + (Get-CellWidth (Strip-Ansi $b.Lines[0]))) | Should -BeLessOrEqual ($Width - 1)
  }
  It 'keeps its right edge on screen when pushed left from a column near the right' {
    $shown.Cols = @(@{ Name = 'NAME'; Width = 10; X = 0 }, @{ Name = 'CACHE'; Width = 5; X = 12 }, @{ Name = 'BRANCH'; Width = 100; X = 19 })
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 20; Y = 6 }; PeekId = $null }) $rows 70 40 $shown
    ($b.X + (Get-CellWidth (Strip-Ansi $b.Lines[0]))) | Should -Be 69
  }
  It 'lines up its right edge with control characters in the value' {
    $r = [pscustomobject]@{ NAME = 'n'; 'LAST ACTION' = 'x'; _Act = @{ LastFull = "a$([char]27)[31mred$([char]27)[0m b" } }
    $shown.Cols = @(@{ Name = 'NAME'; Width = 10; X = 0 }, @{ Name = 'LAST ACTION'; Width = 20; X = 12 })
    $shown.BodyMap = @(0, 0)
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 13; Y = 5 }; PeekId = $null }) @($r) 120 40 $shown
    $w = @($b.Lines | ForEach-Object { Get-CellWidth (Strip-Ansi (Protect-TerminalText $_)) } | Select-Object -Unique)
    $w.Count | Should -Be 1
  }
  It 'shows a long value whole, and the column''s meaning whole, when the window holds them' {
    $long = [pscustomobject]@{ NAME = 'long'; 'LAST ACTION' = 'Bash x…'; _Act = @{ LastFull = ('x' * 350) + 'ENDMARK' } }
    $shown.Cols = @(@{ Name = 'NAME'; Width = 12; X = 0 }, @{ Name = 'LAST ACTION'; Width = 50; X = 14 })
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 15; Y = 5 }; PeekId = $null }) @($long) 120 40 $shown
    $text = (($b.Lines | ForEach-Object { Strip-Ansi $_ }) -join '') -replace '[│ ]', ''
    $text | Should -Match ('x{350}ENDMARK')   # the value, across its lines
    $text | Should -Not -Match '…'
    $text | Should -Match 'answerinthatsession'   # the meaning's last words (spaces and frame removed)
  }
  It 'in a short window, never covers the hovered row nor leaves the window, and is cut with … to fit (height 8, row at 4)' {
    $long = [pscustomobject]@{ NAME = 'long'; 'LAST ACTION' = 'Bash x…'; _Act = @{ LastFull = ('x' * 350) + 'ENDMARK' } }
    $shown.Cols = @(@{ Name = 'NAME'; Width = 12; X = 0 }, @{ Name = 'LAST ACTION'; Width = 50; X = 14 })
    $shown.BodyY0 = 4; $shown.BodyMap = @(0, 0)   # the row's lines are 4 and 5; 6 is free, 7 is the footer
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 15; Y = 4 }; PeekId = $null }) @($long) 120 8 $shown
    $b.Y | Should -BeGreaterOrEqual 0
    ($b.Y + $b.Lines.Count - 1) | Should -BeLessOrEqual 3   # above the row: more room there (4 lines) than below (1)
    $b.Lines[0] | Should -Match '^┌'
    $b.Lines[-1] | Should -Match '^└─+┘$'
    (Strip-Ansi $b.Lines[-2]) | Should -Match '… │$'
  }
  It 'opens above, whole, when only above has room for it' {
    $shown.BodyY0 = 14; $shown.BodyMap = @(0, 0)
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 2; Y = 14 }; PeekId = $null }) $rows 120 18 $shown
    ($b.Y + $b.Lines.Count) | Should -Be 14
    (($b.Lines | ForEach-Object { Strip-Ansi $_ }) -join '') | Should -Not -Match '…'
  }
  # with one row of one line the body map is [0], which PowerShell reads as false
  It 'shows the box for the only row, one line high (body map of a single 0, as <Kind>)' -ForEach @(
    @{ Kind = 'an array' }, @{ Kind = 'a List[int]' }
  ) {
    $shown.BodyY0 = 5
    $shown.BodyMap = if ($Kind -eq 'an array') { @(0) } else { $l = [System.Collections.Generic.List[int]]::new(); $l.Add(0); , $l }
    $b = Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 13; Y = 5 }; PeekId = $null }) @(Row 'only') 120 40 $shown
    $b | Should -Not -BeNullOrEmpty
    $b.Y | Should -Be 6
    $b.Lines[0] | Should -Match '^┌ CACHE · only ─+┐$'
  }
  It 'is none when neither side has room for one line of it' {
    $shown.BodyY0 = 1; $shown.BodyMap = @(0, 0)
    Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 2; Y = 1 }; PeekId = $null }) $rows 120 5 $shown | Should -BeNullOrEmpty
  }
  It 'is none <Name>' -ForEach @(
    @{ Name = 'with no pointer seen';     Hover = $null;                                     Peek = $null }
    @{ Name = 'over the header';          Hover = [pscustomobject]@{ X = 2; Y = 3 };         Peek = $null }
    @{ Name = 'over a line between rows'; Hover = [pscustomobject]@{ X = 2; Y = 7 };         Peek = $null }
    @{ Name = 'over the gap between columns'; Hover = [pscustomobject]@{ X = 11; Y = 5 };    Peek = $null }
    @{ Name = 'below the table';          Hover = [pscustomobject]@{ X = 2; Y = 30 };        Peek = $null }
    @{ Name = 'in peek';                  Hover = [pscustomobject]@{ X = 2; Y = 5 };         Peek = 'x' }
  ) {
    Get-HoverBox ([pscustomobject]@{ Hover = $Hover; PeekId = $Peek }) $rows 120 40 $shown | Should -BeNullOrEmpty
  }
}

# The keys on the bottom line get the same box, above the line
Describe 'Get-HoverBox over the bottom line' {
  BeforeAll {
    function Tip([string]$text, [int]$width = 260, [int]$at = 0) {   # the box with the pointer $at cells into the item that reads $text
      Mock Get-WindowWidth { $width }.GetNewClosure()
      $foot = Build-Footer; $plain = Strip-Ansi $foot.Line; $x = $plain.IndexOf($text)
      if ($x -lt 0) { throw "no '$text' in: $plain" }
      Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = $x + $at; Y = 39 }; PeekId = $null }) @() $width 40 @{ Keys = $foot.Items }
    }
    function Words($box) { ((@($box.Lines | Select-Object -Skip 1 -First ($box.Lines.Count - 2)) | ForEach-Object { (Strip-Ansi $_).Trim('│', ' ') }) -join ' ') }
  }
  BeforeEach {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:SortMode = 0
    $script:Layouts = @('wrap', 'truncate'); $script:LayoutMode = 0; $script:KeepMin = 15
    $script:Compact = $false; $script:ShowSubagents = $true; $script:ShowJobs = $false; $script:ShowGone = $true
  }
  It 'explains every key, from its first cell to its last, and is titled as the key reads' {
    Mock Get-WindowWidth { 260 }
    $items = @((Strip-Ansi (Build-Footer).Line).Trim() -split '\s{2,}')
    $items.Count | Should -BeGreaterOrEqual 16
    foreach ($i in $items) {
      foreach ($at in 0, ($i.Length - 1)) {
        $b = Tip $i 260 $at
        Strip-Ansi $b.Lines[0] | Should -Match "^┌ $([regex]::Escape($i)) ─+┐$"
        (Words $b).Length | Should -BeGreaterThan 20 -Because "'$i' has words"
      }
      foreach ($at in -1, $i.Length) { Tip $i 260 $at | Should -BeNullOrEmpty -Because "the blanks beside '$i' are not its text" }
    }
  }
  It 'sits on the line above the keys, at the key''s left edge, inside the window' {
    $b = Tip 'x closed'
    ($b.Y + $b.Lines.Count) | Should -Be 39
    $b.X | Should -Be (Strip-Ansi (Build-Footer).Line).IndexOf('x closed')
    $b = Tip 'q quit' 200
    ($b.X + (Get-CellWidth (Strip-Ansi $b.Lines[0]))) | Should -BeLessOrEqual 199
  }
  It 'says whether a toggle is on, and what a press does (<Key>)' -ForEach @(
    @{ Key = 'c compact'; Var = 'Compact' }, @{ Key = 's subagents'; Var = 'ShowSubagents' }, @{ Key = 'j jobs'; Var = 'ShowJobs' }, @{ Key = 'g gone'; Var = 'ShowGone' }
  ) {
    Set-Variable -Scope Script -Name $Var -Value $true;  $on = Words (Tip $Key)
    Set-Variable -Scope Script -Name $Var -Value $false; $off = Words (Tip $Key)
    $on | Should -Match '^On: .* Press '
    $off | Should -Match '^Off: .* Press '
  }
  It 'names what + and - make of a keep window of <Now>' -ForEach @(
    @{ Now = '15m'; Min = 15; Says = 'stay listed for 15m. Press + for 30m, - to hide them.' }, @{ Now = '20m'; Min = 20; Says = 'stay listed for 20m. Press + for 30m, - for 15m; - until keep 0 hides them.' }
    @{ Now = '0'; Min = 0; Says = 'leave the list at once. Press + to keep them for 15m.' }, @{ Now = '∞'; Min = -1; Says = 'stay listed for good. Press - for 30d; - until keep 0 hides them.' }
  ) {
    $script:KeepMin = $Min
    Words (Tip "+/- keep $Now") | Should -BeLike "Ended sessions and stopped subagents $Says*"
  }
  It 'says, over the toggle for all subagents, how to hide only the stopped ones' {
    $script:ShowSubagents = $true; Words (Tip 's subagents') | Should -BeLike '*To hide only the stopped ones, press - until it reads keep 0; ended sessions go too.'
    $script:KeepMin = 0; Words (Tip 's subagents') | Should -Not -BeLike '*stopped*' -Because 'they are hidden'
    $script:KeepMin = 15; $script:ShowSubagents = $false; Words (Tip 's subagents') | Should -Not -BeLike '*stopped*'
  }
  It 'names the sort order, the layout and the keep window in force, and what a press changes them to' {
    Words (Tip 'o sort:activity') | Should -Match '^Sorted by activity: .* Press for roster\.'
    $script:SortMode = 5
    Words (Tip 'o sort:cache') | Should -Match '^Sorted by cache: .* Press for activity\.'
    Words (Tip 'v wrap') | Should -Match 'Press to cut them'
    $script:LayoutMode = 1
    Words (Tip 'v truncate') | Should -Match 'Press to wrap them'
  }
  It 'explains the key drawn there when a narrow window has dropped others' {
    foreach ($w in 80, 120, 160) { Strip-Ansi (Tip 'q quit' $w).Lines[0] | Should -Match '^┌ q quit ' }
  }
  It 'is none past the last key, or in peek' {
    Mock Get-WindowWidth { 260 }
    $foot = Build-Footer; $end = (Strip-Ansi $foot.Line).Length
    Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = $end + 3; Y = 39 }; PeekId = $null }) @() 260 40 @{ Keys = $foot.Items } | Should -BeNullOrEmpty
    Get-HoverBox ([pscustomobject]@{ Hover = [pscustomobject]@{ X = 5; Y = 39 }; PeekId = 'x' }) @() 260 40 @{ Keys = $foot.Items } | Should -BeNullOrEmpty
  }
}

Describe 'Add-HoverBox' {
  It 'draws the box over the lines, keeping what is left and right of it' {
    $lines = @('0123456789abcdefghij', @{ Text = 'ABCDEFGHIJKLMNOPQRST'; Fg = 'DarkGray' }, 'short')
    $box = @{ X = 4; Y = 0; Lines = @('┌──┐', '│xy│', '└──┘') }
    $out = Add-HoverBox $lines $box 20
    Strip-Ansi $out[0] | Should -Be '0123┌──┐89abcdefghij'
    Strip-Ansi $out[1] | Should -Be 'ABCD│xy│IJKLMNOPQRST'
    Strip-Ansi $out[2] | Should -Be ('shor└──┘' + ' ' * 12)
  }
  It 'pads a short line out to the box' {
    $out = Add-HoverBox @('ab') @{ X = 4; Y = 0; Lines = @('┌┐') } 6
    Strip-Ansi $out[0] | Should -Be 'ab  ┌┐'
  }
  It 'adds lines when the box runs past the frame' {
    $out = Add-HoverBox @('a') @{ X = 0; Y = 0; Lines = @('┌┐', '└┘') } 2
    $out.Count | Should -Be 2
  }
  It 'keeps the text right of the box in its cells when a wide character straddles the box''s right edge' {
    $base = 'abcd' + [string][char]0x4E2D + 'XYZ'   # 中 in cells 4 and 5; the box covers 2 to 4
    $out = Add-HoverBox @($base) @{ X = 2; Y = 0; Lines = @('┌─┐') } 9
    Strip-Ansi $out[0] | Should -Be 'ab┌─┐ XYZ'
  }
  It 'has its edges under one another over a line with a code that is not drawn, without color' {
    $script:Color = $false
    $line = "failed: aaaaaa$([char]27)[Kbbbbbbbb"   # drawn: failed: aaaaaa[Kbbbbbbbb
    $out = Add-HoverBox @($line, 'x') @{ X = 15; Y = 0; Lines = @('┌──┐', '└──┘') } 30
    @(foreach ($l in $out) { (Strip-Ansi (Format-Line $l 30)).TrimEnd() }) | Should -Be 'failed: aaaaaa[┌──┐bbbbb', 'x              └──┘'
  }
  It 'leaves the lines alone with no box' {
    (Add-HoverBox @('a', 'b') $null 9).Count | Should -Be 2
  }
  # a dim row turned bright, and the colors right of the box went, as long as the box was over the row
  It 'leaves every cell beside it as it looks without the box (<Name>)' -ForEach @(
    @{ Name = 'a stopped session''s dim row'; Item = @{ Text = 'ABCDEFGHIJKLMNOPQRST'; Fg = 'DarkGray' } }
    @{ Name = 'a row with colored cells'; Item = "abc<g>working<0> 12 <m>fable-5-2<0> x" }
    @{ Name = 'a color that starts under the box'; Item = 'abcdefg<m>fable-5-2<0> x' }
    @{ Name = 'the selected row, shorter than the window'; Item = @{ Text = 'ab<g>working<0> 12 <m>fable<0>'; Select = $true } }
    @{ Name = 'the title bar'; Item = @{ Text = '  ctop  12:00  6 sessions'; Inverse = $true } }
    @{ Name = 'the strip'; Item = @{ Text = '  tick 250ms | frame 9ms'; Fg = 'DarkCyan' } }
    @{ Name = 'a wide character cut by each edge of the box'; Item = @{ Text = 'abc中defg中hij'; Fg = 'DarkGray' } }
  ) {
    $e = [char]27; $script:Color = $true; $script:SelectBg = '48;5;238'
    $script:Palette = @{ dim = "$e[90m"; cyan = "$e[36m"; green = "$e[32m"; magenta = "$e[38;5;177m"; off = "$e[0m" }
    $paint = { param($t) $t.Replace('<g>', "$e[32m").Replace('<m>', "$e[38;5;177m").Replace('<0>', "$e[0m") }
    $line = if ($Item -is [string]) { & $paint $Item } else { $i = $Item.Clone(); $i.Text = & $paint $Item.Text; $i }
    $look = { param($l) foreach ($c in (Read-Cells $l)) { "$($c.Ch)|$($c.Sgr)"; if ((Get-CellWidth $c.Ch) -eq 2) { 'half' } } }
    $was = @(& $look (Format-Line $line 40))
    $now = @(& $look (Format-Line (Add-HoverBox @($line) @{ X = 4; Y = 0; Lines = @('│ xy │') } 40)[0] 40))
    $was.Count | Should -Be 40; $now.Count | Should -Be 40
    foreach ($x in @(0..3) + @(10..39)) {
      $want = if ($was[$x] -match '中' -or $was[$x] -eq 'half') { ' |' + ($was[0] -split '\|')[1] } else { $was[$x] }   # half of it is under the box
      $now[$x] | Should -BeExactly $want -Because "cell $x"
    }
    -join @($now[4..9] | ForEach-Object { $_[0] }) | Should -BeExactly '│ xy │'
  }
}

Describe 'Read-Keys and Show-Packet with a hover' {
  BeforeEach {
    $script:InQ = [System.Collections.Generic.Queue[object]]::new()
    $script:FlashUntil = [datetime]::MinValue
  }
  It 'records a pointer move as the view''s hover, selecting nothing' {
    $view = New-View; $view.SelectedId = 'a'
    $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = 14; Y = 9; Buttons = [uint32]0; Flags = [uint32]1 })
    Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
    Read-Keys $view @{ Ids = @('a', 'b'); PageRows = 2 } | Out-Null
    $view.Hover.X | Should -Be 14
    $view.SelectedId | Should -Be 'a'
  }
  It 'clears the hover on a key press, so the box goes away' {
    $view = New-View; $view.Hover = [pscustomobject]@{ X = 1; Y = 1 }
    $script:InQ.Enqueue([ConsoleKeyInfo]::new([char]']', [ConsoleKey]::Oem6, $false, $false, $false))
    Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
    Read-Keys $view @{ Ids = @('a'); PageRows = 1 } | Out-Null
    $view.Hover | Should -BeNullOrEmpty
  }
  # the owner's finding of 23 Dec 2026: the wheel went to the next row's peek where there was more of this one to read
  Context 'the wheel in a peek' {
    BeforeAll {
      function Turn($view, [int]$notches, $packet) {
        foreach ($n in 1..[math]::Abs($notches)) { $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = 5; Y = 5; Buttons = [uint32]([long]((120 * [math]::Sign($notches)) -band 0xFFFF) -shl 16); Flags = [uint32]4 }) }
        Read-Keys $view $packet | Out-Null
      }
      function Drawn([int]$max) { Get-PeekFrame $view @('a', 'b', 'c', 'd') $max }
    }
    BeforeEach {
      Mock Get-WindowWidth { 80 }; Mock Get-WindowHeight { 24 }; $script:WheelLines = 3; $script:ShownClicks = @(); $script:Clock = [datetime]'2026-10-31T12:00:00'; Mock Get-Date { $script:Clock }
      Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
      $view = New-View; $view.SelectedId = 'b'; $view.PeekId = 'b'
    }
    It 'scrolls one longer than the window, three lines a notch, to both its ends' {
      Turn $view -2 (Drawn 10); $view.PeekId, (Drawn 10).PeekPlace.Top | Should -Be @('b', 6)
      Turn $view -3 (Drawn 10); $view.PeekId, (Drawn 10).PeekPlace.Top | Should -Be @('b', 10)
      $rev = $view.Rev; Turn $view -1 (Drawn 10); $view.PeekId, $view.Rev | Should -Be @('b', $rev) -Because 'at the end: nothing to draw, and no other row'
      Turn $view 9 (Drawn 10); $view.PeekId, (Drawn 10).PeekPlace.Top | Should -Be @('b', 0)
    }
    It 'goes to the next row''s from one that fits' {
      Turn $view -1 (Drawn 0); $view.PeekId, $view.SelectedId | Should -Be @('c', 'c')
      Turn $view 1 (Drawn 0); $view.PeekId | Should -Be 'b'
    }
    It 'passes one that is not drawn yet' { Turn $view -2 (Drawn 0); $view.PeekId | Should -Be 'd' }
    # it opened the next session's peek instead (Sol's round 1 on PR #24)
    It 'scrolls one just opened from the table, before its first frame (<Case>)' -ForEach @(@{ Case = 'Enter'; Keys = @('Enter'); Row = 'b' }, @{ Case = 'Enter and an arrow'; Keys = @('Enter', 'DownArrow'); Row = 'c' }) {
      $view.PeekId = $null; $table = Get-PeekFrame $view @('a', 'b', 'c', 'd') 0
      foreach ($k in $Keys) { Apply-Key $view ([ConsoleKeyInfo]::new([char]0, $k, $false, $false, $false)) $table | Out-Null }
      Turn $view -2 $table; $view.PeekId, (Drawn 10).PeekPlace.Top | Should -Be @($Row, 6)
    }
    # the owner's second finding of that day: the first long peek it came to kept the wheel for good
    It 'goes on to the next row''s past the end of one, once it has stopped there a moment (<Case>)' -ForEach @(
      @{ Case = 'down'; First = -9; Next = -1; Row = 'c' }, @{ Case = 'up'; First = -1; Next = 1; Row = 'a' }
    ) {
      Turn $view $First (Drawn 10); Turn $view (3 * $Next) (Drawn 10)
      $view.PeekId | Should -Be 'b' -Because 'the rest of a turn must not run on into another session''s'
      $script:Clock = $script:Clock.AddSeconds(1); Turn $view $Next (Drawn 10)
      $view.PeekId, $view.SelectedId, (Drawn 10).PeekPlace.Top | Should -Be @($Row, $Row, 0)
    }
    It 'goes up at once from the top of one it has not scrolled' { Turn $view 1 (Drawn 10); $view.PeekId | Should -Be 'a' }
    # the stop belonged to the peek before it (Sol's round 2 on PR #18)
    It 'goes on at once from one that fits, opened after another was scrolled (<Case>)' -ForEach @(
      @{ Case = 'by an arrow'; Row = 'd'; Open = { Apply-Key $view ([ConsoleKeyInfo]::new([char]0, 'DownArrow', $false, $false, $false)) (Drawn 10) } }
      @{ Case = 'closed and opened again'; Row = 'c'; Open = { foreach ($k in 'Escape', 'Enter') { Apply-Key $view ([ConsoleKeyInfo]::new([char]0, $k, $false, $false, $false)) (Drawn 10) } } }
      @{ Case = 'a job''s, which became its owner''s as the job ended'; Row = 'd'; Open = { Sync-View $view @{ SelectedId = 'c'; PeekId = 'c' } } }
    ) {
      Turn $view -1 (Drawn 10); & $Open | Out-Null; Turn $view -1 (Drawn 0); $view.PeekId | Should -Be $Row
    }
    It 'keeps the stop through a frame of the same peek' {
      Turn $view -9 (Drawn 10); Turn $view -1 (Drawn 10); $view.PeekId | Should -Be 'b'
    }
    It 'stays a moment with one that gets shorter as it scrolls' {   # a live peek does, by itself
      Turn $view -1 (Drawn 4)
      Turn $view -1 (Drawn 0); $view.PeekId | Should -Be 'b'
      $script:Clock = $script:Clock.AddSeconds(1); Turn $view -1 (Drawn 0); $view.PeekId | Should -Be 'c'
    }
  }
  # leaving the window by its lower edge crosses the bottom line, and nothing reports that the pointer left (D17)
  It 'closes the box over the bottom line after 10 s with no pointer move, and never one over a cell (line <Y>, <After> s)' -ForEach @(
    @{ Y = 39; After = 9; Stays = $true }, @{ Y = 39; After = 11; Stays = $false }, @{ Y = 20; After = 60; Stays = $true }
  ) {
    Mock Get-WindowHeight { 40 }
    $top = try { [Console]::WindowTop } catch { 0 }
    $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = 4; Y = $Y + $top; Buttons = [uint32]0; Flags = [uint32]1 })
    Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
    $view = New-View; $packet = @{ Ids = @('a'); PageRows = 1 }; $script:ShownClicks = @(@{ X = 2; W = 6; Press = 'h' })
    Read-Keys $view $packet | Out-Null
    $script:HoverAt = $script:HoverAt.AddSeconds(-$After)
    Read-Keys $view $packet | Out-Null
    [bool]$view.Hover | Should -Be $Stays
  }
  # the console reports no pointer that left the window, so Windows is asked what it is over (D17)
  It 'closes a box once the pointer is over another window, over a cell and over a key (line <Y>)' -ForEach @(@{ Y = 20 }, @{ Y = 39 }) {
    Mock Get-WindowHeight { 40 }; Mock Next-Input { $null }; Mock Get-PointerOver { $script:Over }
    $script:Mouse = $true; $script:HoverAt = [datetime]::UtcNow; $script:ShownClicks = @(@{ X = 2; W = 6; Press = 'h' })
    $view = New-View; $view.Hover = [pscustomobject]@{ X = 4; Y = $Y }; $packet = @{ Ids = @('a'); PageRows = 1 }
    try {
      foreach ($script:Over in -1, 1, -1) {   # cannot tell, over it, cannot tell
        Read-Keys $view $packet | Out-Null
        $view.Hover | Should -Not -BeNullOrEmpty -Because "the answer was $script:Over"
      }
      $script:Over = 0; Read-Keys $view $packet | Out-Null
      $view.Hover | Should -BeNullOrEmpty
      # gone before the first look at it: the move is still waiting when the pointer is already elsewhere
      $top = try { [Console]::WindowTop } catch { 0 }
      $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = 4; Y = $Y + $top; Buttons = [uint32]0; Flags = [uint32]1 })
      Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
      Read-Keys $view $packet | Out-Null
      $view.Hover | Should -BeNullOrEmpty
    } finally { $script:Mouse = $false }
  }
  # Sol's round 1 on acf5b10: the box stayed over the table after a click, and over a line that showed no keys
  It 'closes the box over the bottom line at a click on a key (<Key>)' -ForEach @(@{ Key = 'c compact' }, @{ Key = 'h help' }) {
    $script:ShownClicks = @(@{ X = 2; W = $Key.Length; Press = $Key.Substring(0, 1) }); $script:HoverAt = [datetime]::UtcNow
    Mock Show-Help { }; Mock Get-WindowHeight { 40 }
    $view = New-View; $view.Hover = [pscustomobject]@{ X = 2; Y = 39 }; $was = $view.Compact
    $top = try { [Console]::WindowTop } catch { 0 }
    $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = 2; Y = 39 + $top; Buttons = [uint32]1; Flags = [uint32]0 })
    Mock Add-WaitingInput { }
    Read-Keys $view @{ Ids = @('a'); PageRows = 1 } | Out-Null
    if ($Key -eq 'h help') { Should -Invoke Show-Help -Times 1 -Exactly } else { $view.Compact | Should -Be (-not $was) }
    $view.Hover | Should -BeNullOrEmpty
  }
  # a color code in one took the line's background away from there on
  It 'shows a message on the bottom line without the color codes in it' {
    Mock Write-Frame { }
    $e = [char]27; $text = "two windows show a${e}[49mb${e}[mc${e}[1md"
    $p = [pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Ids = @(); BodyMap = @(); BodyY0 = 0 }
    Set-Flash $text; Show-Packet $p
    $script:ShownFooter | Should -BeExactly '  ► two windows show abcd'
  }
  It 'takes a message off the bottom line on time after the clock was set back an hour, as it is each autumn' {
    Mock Write-Frame { }; $p = [pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Ids = @(); BodyMap = @(); BodyY0 = 0 }
    Set-Flash 'copied' 0.05; Show-Packet $p; $script:ShownFooter | Should -Be '  ► copied'
    Start-Sleep -Milliseconds 80; $real = Get-Date; Mock Get-Date { $real.AddHours(-1) }
    Show-Packet $p; $script:ShownFooter | Should -Be '  q quit'
  }
  It 'closes the box over the bottom line while that line shows a message in place of the keys' {
    Mock Write-Frame { }; Mock Get-WindowHeight { 40 }; Mock Next-Input { $null }
    $packet = [pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Clicks = @(@{ X = 2; W = 6; Press = 'q' }); Ids = @(); BodyMap = @(); BodyY0 = 0; PageRows = 1 }
    $view = New-View; $view.Hover = [pscustomobject]@{ X = 3; Y = 39 }; $script:HoverAt = [datetime]::UtcNow
    Show-Packet $packet; Read-Keys $view $packet | Out-Null
    $view.Hover | Should -Not -BeNullOrEmpty
    Show-Packet $packet '  updating…'; Read-Keys $view $packet | Out-Null
    $view.Hover | Should -BeNullOrEmpty
  }
  It 'keeps the footer''s key hints on the bottom line' {
    Mock Write-Frame { $script:Drawn = $footer }
    Show-Packet ([pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Ids = @(); BodyMap = @(); BodyY0 = 0 })
    $script:Drawn | Should -Be '  q quit'
    $script:ShownFooter | Should -Be '  q quit'
  }
}

# A table of one row, one line high, has the body map [0], which PowerShell reads as false: the frame must
# still draw a hover box over it, and a click on it must still select it
Describe 'a lone row of one line' {
  It 'is selected by a click on it' {
    $script:BodyY0 = 5; $script:BodyMap = @(0)
    Mock Get-WindowHeight { 40 }
    $top = try { [Console]::WindowTop } catch { 0 }
    $act = Resolve-Mouse ([pscustomobject]@{ X = 3; Y = 5 + $top; Buttons = [uint32]1; Flags = [uint32]0 }) @() $false -1
    $act | Should -Not -BeNullOrEmpty
    $act.Select | Should -Be 0
  }
  It 'gets the hover box in the frame drawn for it' {
    Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }; Mock Write-SwallowedErrors { }
    Mock Build-Rows { $script:FixtureRows }
    $script:FixedSize = @{ W = 100; H = 30 }; $script:ReadOnly = $true
    $script:ClineAt = Get-Date; $script:CopilotAt = Get-Date; $script:CopilotCliAt = Get-Date
    $script:Departed = @{}; $script:RefreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RowCache = New-RowCache; $script:AutoWidth = @{}
    $script:Columns = @(@{ Name = 'COST'; Fixed = 10; Align = 'R'; Priority = 100 })
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:Layouts = @('wrap', 'truncate')
    $script:FixtureRows = @([pscustomobject]@{ NAME = 'demo'; COST = '$0.42'; _SessionId = 'demo'; _Dirty = $true; _LinesSig = ''; _Lines = $null })
    try {
      $frame = Invoke-Frame @{ Hover = @{ X = 3; Y = 5 }; LayoutMode = 1; SortMode = 0; KeepMin = 0; Actions = @() }
    } finally { $script:FixedSize = $null }
    @($frame.BodyMap) | Should -Be @(0)
    $frame.BodyY0 | Should -Be 5
    ($frame.Lines | ForEach-Object { if ($_ -is [string]) { $_ } else { [string]$_.Text } }) -join "`n" | Should -Match '┌ COST · demo'
  }
}

# A name too long for NAME runs on across TITLE's cell where TITLE repeats it. In this window NAME and TITLE get the least
# they can, 12 cells each, with two blanks between columns.
Describe 'the hover box over a name that runs on across TITLE' {
  BeforeEach {
    Mock Read-Roster { }; Mock Read-ProcPoll { }; Mock Update-ClineRoster { }; Mock Update-CopilotRoster { }; Mock Update-CopilotCliRoster { }; Mock Write-SwallowedErrors { }
    Mock Build-Rows { $script:FixtureRows }
    $script:FixedSize = @{ W = 42; H = 40 }; $script:ReadOnly = $true
    $script:ClineAt = Get-Date; $script:CopilotAt = Get-Date; $script:CopilotCliAt = Get-Date
    $script:Departed = @{}; $script:RefreshIds = [Collections.Generic.HashSet[string]]::new(); $script:RowCache = New-RowCache; $script:AutoWidth = @{}
    $script:HighWater = @{}
    $script:Columns = @(@(foreach ($n in 'NAME', 'TITLE') { @{ Name = $n; Fixed = 0; Min = 12; Flex = 3; Align = 'L'; Priority = 100 } }) + @{ Name = 'STATE'; Fixed = 12; Align = 'L'; Priority = 100 })
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:Layouts = @('wrap', 'truncate')
  }
  AfterEach { $script:FixedSize = $null }
  It 'is <Want>''s at cell <X> of the row named "<Name>"' -ForEach @(
    @{ Name = 'Queue item 423 gate replacement'; X = 3;  Want = 'NAME' }
    @{ Name = 'Queue item 423 gate replacement'; X = 13; Want = 'NAME' }
    @{ Name = 'Queue item 423 gate replacement'; X = 25; Want = 'NAME' }
    @{ Name = 'Queue item 423 gate replacement'; X = 28; Want = 'STATE' }
    @{ Name = 'footest';                         X = 3;  Want = 'NAME' }
    @{ Name = 'footest';                         X = 15; Want = 'TITLE' }
  ) {
    $script:FixtureRows = @([pscustomobject]@{ NAME = $Name; TITLE = $Name; STATE = 'idle'; _SessionId = 'demo'; _Dirty = $true; _LinesSig = ''; _Lines = $null; _Widths = $null })
    $view = @{ Hover = $null; LayoutMode = 1; SortMode = 0; KeepMin = 0; Actions = @() }
    $text = { param($l) Strip-Ansi $(if ($l -is [string]) { $l } else { [string]$l.Text }) }
    $first = Invoke-Frame $view; $y = [int]$first.BodyY0
    (& $text $first.Lines[$y]).Substring(0, 28) | Should -Be $(if ($Name -eq 'footest') { 'footest       = NAME        ' } else { 'Queue item 423 gate repla…  ' })
    $view.Hover = @{ X = $X; Y = $y }
    ((Invoke-Frame $view).Lines | ForEach-Object { & $text $_ }) -join "`n" | Should -Match "┌ $Want · $($Name.Substring(0, 7))"
  }
}

# A click on the footer line presses a key only on the footer's own items: a status line or a flash shown there
# instead ("starting: no frame yet ... (q quits)") holds no controls, though its words can look like items.
Describe 'a click on a status line shown in the footer' {
  It 'presses nothing' {
    Mock Write-Frame { }
    Mock Get-WindowHeight { 40 }
    $script:FlashUntil = [datetime]::MinValue
    $script:InQ = [System.Collections.Generic.Queue[object]]::new()
    $note = '  starting: no frame yet after 3 s   (q quits)'
    Show-Packet ([pscustomobject]@{ Lines = @('x'); Footer = '  q quit'; Ids = @(); BodyMap = @(); BodyY0 = 0 }) $note
    $top = try { [Console]::WindowTop } catch { 0 }
    $x = $note.IndexOf('quits') + 2
    $script:InQ.Enqueue([pscustomobject]@{ Kind = 2; X = $x; Y = 39 + $top; Buttons = [uint32]1; Flags = [uint32]0 })
    Mock Next-Input { if ($script:InQ.Count) { $script:InQ.Dequeue() } else { $null } }
    Read-Keys (New-View) @{ Ids = @(); PageRows = 1 } | Should -Not -Be 'quit'
  }
}
