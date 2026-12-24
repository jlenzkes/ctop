# A live session's [peer ID] after its NAME, TITLE's "= NAME", and NAME and TITLE merged where TITLE repeats a name
# too long for NAME. How an ID is computed is PeerId.Tests.ps1's: here it is stood in for by the fixture's pid, whose
# width a test can choose.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  function Session([hashtable]$over) {
    $r = @{ NAME = 'footest'; TITLE = 'footest'; STATE = 'idle'; _Parent = $null; _Job = $null; _Agent = ''; _Gone = $null
            _Src = [pscustomobject]@{ name = 'footest'; pid = 27556 } }
    foreach ($k in $over.Keys) { $r[$k] = $over[$k] }
    [pscustomobject]$r
  }
  Mock Get-PeerId { [string]$src.pid }
  function NameCol([int]$w) { ,@([pscustomobject]@{ Name = 'NAME'; Width = $w; Align = 'L'; Fixed = 0 }) }
  function Lines($r, [int]$w, [int]$max) { ,@(@(Format-Row (NameCol $w) $r '  ' $max) | ForEach-Object { $_.TrimEnd() }) }
}

Describe 'Get-NameTail' {
  It 'gives a live, named Claude Code session its peer ID' {
    Get-NameTail (Session @{}) | Should -Be '  [27556]'
  }
  It 'gives an unnamed live session its peer ID too (it is still that session)' {
    Get-NameTail (Session @{ NAME = '-'; _Src = [pscustomobject]@{ pid = 27556 } }) | Should -Be '  [27556]'
  }
  It 'gives none to <Label>' -ForEach @(
    @{ Label = 'a subagent';            Over = @{ _Parent = '11111111-1111-4111-8111-111111111111' } }
    @{ Label = 'a job';                 Over = @{ _Job = $true } }
    @{ Label = 'a Copilot chat';        Over = @{ _Agent = 'copilot' } }
    @{ Label = 'a Copilot CLI session'; Over = @{ _Agent = 'copilot-cli' } }
    @{ Label = 'a Cline task';          Over = @{ _Agent = 'cline' } }
    @{ Label = 'a gone session';        Over = @{ _Gone = (Get-Date) } }
    @{ Label = 'a session with no peer ID'; Over = @{ _Src = [pscustomobject]@{ name = 'footest' } } }
  ) {
    Get-NameTail (Session $Over) | Should -Be ''
  }
}

Describe 'NAME with its peer ID' {
  BeforeEach { $script:Color = $false }
  It 'follows a short name two spaces after it' {
    (Lines (Session @{}) 20 2)[0] | Should -Be 'footest  [27556]'
  }
  It 'follows the last line of a wrapped name, with nothing cut that fits' {
    $r = Session @{ NAME = 'Queue item 423 gate replacement'; _Src = [pscustomobject]@{ name = 'x'; pid = 22512 } }
    (Lines $r 22 2) -join '|' | Should -Be 'Queue item 423 gate|replacement  [22512]'
  }
  It 'cuts the name, never the ID, in <Max> line(s) of <Width>' -ForEach @(
    @{ Width = 22; Max = 2 }
    @{ Width = 22; Max = 1 }
    @{ Width = 18; Max = 2 }
  ) {
    $r = Session @{ NAME = '_peer-review SKILL.md trial revision of the whole thing'; _Src = [pscustomobject]@{ name = 'x'; pid = 25728 } }
    $got = Lines $r $Width $Max
    $got.Count | Should -BeLessOrEqual $Max
    $got[-1] | Should -Match ([regex]::Escape('…  [25728]') + '$')
    foreach ($l in $got) { Get-CellWidth $l | Should -BeLessOrEqual $Width -Because "[$l]" }
  }
  It 'moves the name''s last word down with it when the row has another line and they fit there' {
    $r = Session @{ NAME = '_peer-review SKILL.md trial revision' }   # 36, so no room for the peer ID at 36
    (Lines $r 36 2) -join '|' | Should -Be '_peer-review SKILL.md trial|revision  [27556]'
  }
  It 'cuts the name rather than give its peer ID a line of its own when <Label>' -ForEach @(
    @{ Label = 'the name is one word';             Name = 'abcdefghijklmnopqrst'; Width = 20; Max = 2; Want = 'abcdefghij…  [27556]' }
    @{ Label = 'the name is Chinese, with no space'; Name = '中文名字测试会话名称'; Width = 20; Max = 2; Want = '中文名字测…  [27556]' }
    @{ Label = 'the last word and the peer ID do not fit together'; Name = 'ab supercalifragilistic'; Width = 24; Max = 2; Want = 'ab supercalifr…  [27556]' }
    @{ Label = 'a long ID leaves no room for the ellipsis (a letter, not none)'; Name = 'footest-long'; Width = 12; Max = 1; Handle = 1234567; Want = 'f  [1234567]' }
    @{ Label = 'a long ID leaves one cell, too narrow for a Chinese letter and its ellipsis'; Name = '中文名字测试'; Width = 12; Max = 1; Handle = 123456; Want = '中  [123456]' }
    @{ Label = 'there is no room for any letter'; Name = 'footest'; Width = 10; Max = 1; Handle = 1234567; Want = '[1234567]' }
  ) {
    $pidNo = if ($Handle) { $Handle } else { 27556 }
    $got = Lines (Session @{ NAME = $Name; _Src = [pscustomobject]@{ name = 'x'; pid = $pidNo } }) $Width $Max
    $got -join '|' | Should -Be $Want
    Get-CellWidth $got[0] | Should -BeLessOrEqual $Width
  }
  It 'keeps a child row''s tree rail, moving a word down or cutting the name' {
    $one = Session @{ NAME = '  └ launched-by-it'; _Depth = 1; _TreeLast = $false; _Src = [pscustomobject]@{ name = 'launched-by-it'; pid = 111 } }
    (Lines $one 25 2) -join '|' | Should -Be '  ├ launched-by-it  [111]'
    (Lines $one 20 2) -join '|' | Should -Be '  ├ launched…  [111]'
    $words = Session @{ NAME = '  └ launched by it'; _Depth = 1; _TreeLast = $false; _Src = [pscustomobject]@{ name = 'launched by it'; pid = 111 } }
    (Lines $words 20 2) -join '|' | Should -Be '  ├ launched by|  │ it  [111]'
  }
  It 'draws a session''s own name as it is where it starts with a tree glyph' {
    (Lines (Session @{ NAME = '└ footest' }) 20 2) -join '|' | Should -Be '└ footest  [27556]'
  }
  It 'keeps the rail beside the peer ID in the narrowest NAME cell, 12 wide, where no letter of the name fits (<Case>)' -ForEach @(
    @{ Case = 'one of several'; Name = '  └ f'; Last = $false; Max = 2; Want = '  ├ [9ace4c]' }
    @{ Case = 'the last one'; Name = '  └ f'; Last = $true; Max = 2; Want = '  └ [9ace4c]' }
    @{ Case = 'one line a row'; Name = '  └ launched-by-it'; Last = $false; Max = 1; Want = '  ├ [9ace4c]' }
    @{ Case = 'a name of two lines'; Name = '  └ launched-by-it'; Last = $false; Max = 2; Want = '  ├ launched|  │ [9ace4c]' }
    @{ Case = 'launched by a launched one'; Name = '    └ f'; Last = $true; Max = 2; Want = '  └ [9ace4c]' }
  ) {
    Mock Get-PeerId { '9ace4c' }
    (Lines (Session @{ NAME = $Name; _Depth = 1; _TreeLast = $Last }) 12 $Max) -join '|' | Should -Be $Want
  }
  It 'is drawn in bright white, and the name in its own color' {
    $script:Color = $true; $script:Palette = @{ white = '<w>'; off = '</w>' }
    (Lines (Session @{}) 20 1)[0] | Should -Be 'footest<w>  [27556]</w>'
  }
  It 'pads the cell to its column, so the next column lines up' {
    $cols = @([pscustomobject]@{ Name = 'NAME'; Width = 20; Align = 'L'; Fixed = 0 }, [pscustomobject]@{ Name = 'STATE'; Width = 6; Align = 'L'; Fixed = 6 })
    $line = @(Format-Row $cols (Session @{}) '  ' 1)[0]
    $line | Should -Be ('footest  [27556]'.PadRight(20) + '  idle  ')
  }
  It 'counts toward NAME''s width when the columns are laid out' {
    $script:HighWater = @{}; $script:HiddenCols = @(); $script:Layouts = @('wrap'); $script:LayoutMode = 0; $script:Compact = $false
    $r = Session @{}; $r | Add-Member _Widths $null; $r | Add-Member _Dirty $true
    $c = [pscustomobject]@{ Name = 'NAME'; Fixed = 0; Min = 4; Flex = 1; Align = 'L'; Priority = 100; Natural = 0; Width = 0 }
    $null = Layout-Columns @($c) @($r) 200 '  '
    $c.Natural | Should -Be ('footest  [27556]'.Length)
  }
  # Layout-Columns and Auto-Width decide themselves whether a text needs Clean: this keeps them in step with it
  It 'measures a text as it is drawn: <Case>' -ForEach @(
    @{ Case = 'plain'; Text = 'fix the bug' }, @{ Case = 'blanks beside each other'; Text = 'fix  the   bug' }
    @{ Case = 'a tab, a line feed'; Text = "fix`tthe`nbug" }, @{ Case = 'a tab beside a blank'; Text = "fix `tthe bug" }
    @{ Case = 'no-break blanks'; Text = "fix$([char]0xA0)$([char]0xA0)the bug" }, @{ Case = 'a color'; Text = "fix $([char]27)[31mthe bug" }
    @{ Case = 'a color in one character'; Text = "fix $([char]0x9B)31mthe bug" }, @{ Case = 'a title for the terminal'; Text = "fix $([char]27)]0;x$([char]7)the bug" }
    @{ Case = 'a delete character'; Text = "fix$([char]127)the bug" }
  ) {
    $script:HighWater = @{}; $script:AutoWidth = @{}; $script:HiddenCols = @(); $script:Layouts = @('wrap'); $script:LayoutMode = 0; $script:Compact = $false
    $r = [pscustomobject]@{ TITLE = $Text; BRANCH = $Text; _Widths = $null; _Dirty = $true }
    $t = [pscustomobject]@{ Name = 'TITLE'; Fixed = 0; Min = 4; Flex = 1; Align = 'L'; Priority = 100; Natural = 0; Width = 0 }
    $b = [pscustomobject]@{ Name = 'BRANCH'; Fixed = 4; Floor = 4; Auto = $true; Max = 0; Align = 'L'; Priority = 100; Natural = 0; Width = 0 }
    $null = Layout-Columns @($t, $b) @($r) 200 '  '
    Clean $Text | Should -BeExactly 'fix the bug'; $t.Natural | Should -Be 11; $b.Natural | Should -Be 11
  }
  It 'redraws when the peer ID changes (the row cache keys on it)' {
    $cols = @(@{ Name = 'NAME' })
    $r = Session @{}; $r | Add-Member _Jobs @(); $r | Add-Member _Act @{}
    $k1 = Row-Key $cols $r 'sig'
    $r._Src = [pscustomobject]@{ name = 'footest'; pid = 1 }
    Row-Key $cols $r 'sig' | Should -Not -Be $k1
  }
}

Describe 'TITLE: = NAME where it would repeat NAME' {
  BeforeEach { $script:Color = $false }
  It 'says = NAME, dimmed, when TITLE is NAME' {
    $r = Session @{}
    Get-ShownText 'TITLE' $r | Should -Be '= NAME'
    Cell-Color 'TITLE' $r | Should -Be 'dim'
  }
  It 'shows TITLE itself when <Label>' -ForEach @(
    @{ Label = 'it differs';                  Over = @{ TITLE = 'Fix the login bug' };                 Shown = 'Fix the login bug' }
    @{ Label = 'it differs in letter case';   Over = @{ TITLE = 'Footest' };                           Shown = 'Footest' }
    @{ Label = 'there is none';               Over = @{ TITLE = '' };                                  Shown = '' }
    @{ Label = 'the row is a subagent';       Over = @{ _Parent = 'p'; NAME = 'Explore'; TITLE = 'Explore' }; Shown = 'Explore' }
  ) {
    Get-ShownText 'TITLE' (Session $Over) | Should -Be $Shown
  }
  It 'says = NAME for a launched session shown under its launcher (the tree prefix is not part of the name)' {
    Get-ShownText 'TITLE' (Session @{ NAME = '  └ footest'; TITLE = 'footest'; _Depth = 1 }) | Should -Be '= NAME'
  }
  It 'takes a tree glyph at the start of a session''s own name for part of it (TITLE <Title>)' -ForEach @(
    @{ Title = '└ footest'; Shown = '= NAME' }, @{ Title = 'footest'; Shown = 'footest' }
  ) {
    Get-ShownText 'TITLE' (Session @{ NAME = '└ footest'; TITLE = $Title }) | Should -Be $Shown
  }
  It 'leaves the session''s TITLE itself untouched for peek, sorting and copying' {
    $r = Session @{}
    $null = Format-Row @([pscustomobject]@{ Name = 'TITLE'; Width = 12; Align = 'L'; Fixed = 0 }) $r '  ' 1
    $r.TITLE | Should -Be 'footest'
  }
}

Describe 'Get-RegistryFile: where the contact says the current name is' {
  BeforeAll { $saved = $ConfigDir }
  AfterAll { $script:ConfigDir = $saved }
  It 'writes the default folder from home as ~, slashes forward' {
    $script:ConfigDir = Join-Path $HOME '.claude'
    Get-RegistryFile '27556' | Should -Be '~/.claude/sessions/27556.json'
  }
  It 'follows CLAUDE_CONFIG_DIR to another folder, as ctop reads it' {
    $script:ConfigDir = Join-Path ([IO.Path]::GetTempPath()) 'other-profile'
    $want = ((Join-Path (Join-Path ([IO.Path]::GetTempPath()) 'other-profile') 'sessions') -replace '\\', '/') + '/27556.json'
    $h = ([string]$HOME).TrimEnd('/', '\')
    if ($want.StartsWith(($h -replace '\\', '/') + '/', [StringComparison]::OrdinalIgnoreCase)) { $want = '~' + $want.Substring($h.Length) }
    Get-RegistryFile '27556' | Should -Be $want
    $c = Format-Contact (Session @{ KIND = 'interactive'; CWD = '-'; _SessionId = 's'; _Transcript = '-'; _Src = [pscustomobject]@{ name = 'footest'; pid = 27556 } }) 'box'
    $c | Should -Match ([regex]::Escape("$want holds the session's current name"))
    $c | Should -Not -Match '~/\.claude/sessions'
  }
  It 'does not take a sibling of home for home' {
    $script:ConfigDir = ([string]$HOME).TrimEnd('/', '\') + 'x'
    Get-RegistryFile '1' | Should -Not -Match '^~'
  }
  # Windows PowerShell has no $IsWindows, and goes by the OS variable alone: without it, it stands in for another system
  It 'does not take a folder that differs from home by letter case for home, off Windows' -Skip:([bool]$IsWindows) {
    $script:ConfigDir = ([string]$HOME).ToUpperInvariant() + '/x'
    $os = $env:OS; $env:OS = $null
    try { Get-RegistryFile '1' | Should -BeExactly ((($script:ConfigDir -replace '\\', '/') + '/sessions/1.json')) } finally { $env:OS = $os }
  }
  It 'takes it for home on Windows, where it is' -Skip:(-not ($IsWindows -or $env:OS -eq 'Windows_NT')) {
    $script:ConfigDir = ([string]$HOME).ToUpperInvariant() + '\x'
    Get-RegistryFile '1' | Should -BeExactly '~/x/sessions/1.json'
  }
}

Describe 'CWD with home written ~' {
  It 'is <Want> for home<Rest>' -ForEach @(
    @{ Rest = ''; Want = '~' }, @{ Rest = '/dev/ctop'; Want = '~/dev/ctop' }, @{ Rest = '2/dev'; Want = 'home2/dev' }
  ) {
    $cwd = $HOME + $Rest; if ($Rest -eq '2/dev') { $Want = $cwd }
    (Format-Row @([pscustomobject]@{ Name = 'CWD'; Width = 90; Align = 'L'; Fixed = 0 }) (Session @{ CWD = $cwd }) '  ' 1)[0].TrimEnd() | Should -Be $Want
  }
}

Describe 'CWD off Windows' -Skip:([bool]$IsWindows) {   # (Windows PowerShell without the OS variable stands in for it)
  It 'is not ~ for a neighbour of home with a backslash in its name' {   # Sol's round 1 on PR #19
    $cwd = ([string]$HOME).TrimEnd('/', '\') + '\dev'; $os = $env:OS; $env:OS = $null
    try { (Format-Row @([pscustomobject]@{ Name = 'CWD'; Width = 90; Align = 'L'; Fixed = 0 }) (Session @{ CWD = $cwd }) '  ' 1)[0].TrimEnd() | Should -BeExactly $cwd } finally { $env:OS = $os }
  }
}

Describe 'NAME and TITLE merged where TITLE repeats NAME and the name needs the room' {
  BeforeAll {
    function Cols([int]$name, [int]$title, [switch]$NoTitle) {
      $c = @([pscustomobject]@{ Name = 'NAME'; Width = $name; Align = 'L'; Fixed = 0 })
      if (-not $NoTitle) { $c += [pscustomobject]@{ Name = 'TITLE'; Width = $title; Align = 'L'; Fixed = 0 } }
      ,@($c + [pscustomobject]@{ Name = 'STATE'; Width = 8; Align = 'L'; Fixed = 0 })
    }
    function Row($cols, $r) { ,@(@(Format-Row $cols $r '  ' 2) | ForEach-Object { $_ }) }
  }
  BeforeEach { $script:Color = $false }
  It 'keeps the cells apart, with = NAME, when the name and its peer ID fit NAME' {
    (Row (Cols 20 12) (Session @{}))[0] | Should -Be ('footest  [27556]'.PadRight(20) + '  ' + '= NAME'.PadRight(12) + '  ' + 'idle'.PadRight(8))
  }
  It 'runs the name and its peer ID across both cells when they do not fit NAME' {
    $r = Session @{ NAME = 'Queue item 423 gate replacement'; TITLE = 'Queue item 423 gate replacement' }
    $got = Row (Cols 12 12) $r
    $got[0] | Should -Be ('Queue item 423 gate'.PadRight(26) + '  ' + 'idle'.PadRight(8))
    $got[1].TrimEnd() | Should -Be 'replacement  [27556]'
    foreach ($l in $got) { Get-CellWidth $l | Should -Be (12 + 2 + 12 + 2 + 8) -Because "[$l]" }
  }
  It 'merges a gone session''s long name too, with no peer ID' {
    $r = Session @{ NAME = 'Queue item 423 gate replacement'; TITLE = 'Queue item 423 gate replacement'; _Gone = (Get-Date) }
    (Row (Cols 12 12) $r | ForEach-Object { $_.TrimEnd() }) -join '|' | Should -Be ('Queue item 423 gate'.PadRight(26) + '  idle|replacement')
  }
  It 'does not merge when <Label>' -ForEach @(
    @{ Label = 'TITLE differs';     Over = @{ NAME = 'Queue item 423 gate replacement'; TITLE = 'Something else' }; NoTitle = $false }
    @{ Label = 'TITLE is hidden';   Over = @{ NAME = 'Queue item 423 gate replacement'; TITLE = 'Queue item 423 gate replacement' }; NoTitle = $true }
    @{ Label = 'the row is a subagent'; Over = @{ NAME = 'general-purpose agent'; TITLE = 'general-purpose agent'; _Parent = 'p' }; NoTitle = $false }
  ) {
    $got = Row (Cols 12 12 -NoTitle:$NoTitle) (Session $Over)
    (Get-CellWidth ($got[0].Substring(0, 12))) | Should -Be 12
    $got[0].Substring(12, 2) | Should -Be '  '
  }
}

