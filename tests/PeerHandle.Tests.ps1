# A live session's [pid] after its NAME (the handle another session is given), and TITLE's "= NAME".
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  function Session([hashtable]$over) {
    $r = @{ NAME = 'footest'; TITLE = 'footest'; STATE = 'idle'; _Parent = $null; _Job = $null; _Agent = ''; _Gone = $null
            _Src = [pscustomobject]@{ name = 'footest'; pid = 27556 } }
    foreach ($k in $over.Keys) { $r[$k] = $over[$k] }
    [pscustomobject]$r
  }
  function NameCol([int]$w) { ,@([pscustomobject]@{ Name = 'NAME'; Width = $w; Align = 'L'; Fixed = 0 }) }
  function Lines($r, [int]$w, [int]$max) { ,@(@(Format-Row (NameCol $w) $r '  ' $max) | ForEach-Object { $_.TrimEnd() }) }
}

Describe 'Get-NameTail' {
  It 'gives a live, named Claude Code session its PID' {
    Get-NameTail (Session @{}) | Should -Be '  [27556]'
  }
  It 'gives an unnamed live session its PID too (it is still that session)' {
    Get-NameTail (Session @{ NAME = '-'; _Src = [pscustomobject]@{ pid = 27556 } }) | Should -Be '  [27556]'
  }
  It 'gives none to <Label>' -ForEach @(
    @{ Label = 'a subagent';            Over = @{ _Parent = '11111111-1111-4111-8111-111111111111' } }
    @{ Label = 'a job';                 Over = @{ _Job = $true } }
    @{ Label = 'a Copilot chat';        Over = @{ _Agent = 'copilot' } }
    @{ Label = 'a Copilot CLI session'; Over = @{ _Agent = 'copilot-cli' } }
    @{ Label = 'a Cline task';          Over = @{ _Agent = 'cline' } }
    @{ Label = 'a gone session';        Over = @{ _Gone = (Get-Date) } }
    @{ Label = 'a session with no PID'; Over = @{ _Src = [pscustomobject]@{ name = 'footest' } } }
  ) {
    Get-NameTail (Session $Over) | Should -Be ''
  }
}

Describe 'NAME with its [pid]' {
  BeforeEach { $script:Color = $false }
  It 'follows a short name two spaces after it' {
    (Lines (Session @{}) 20 2)[0] | Should -Be 'footest  [27556]'
  }
  It 'follows the last line of a wrapped name, with nothing cut that fits' {
    $r = Session @{ NAME = 'Queue item 423 gate replacement'; _Src = [pscustomobject]@{ name = 'x'; pid = 22512 } }
    (Lines $r 22 2) -join '|' | Should -Be 'Queue item 423 gate|replacement  [22512]'
  }
  It 'cuts the name, never the PID, in <Max> line(s) of <Width>' -ForEach @(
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
  It 'takes a line of its own when the name fills the last line and the row has another' {
    $r = Session @{ NAME = 'abcdefghijklmnopqrst' }   # exactly 20
    (Lines $r 20 2) -join '|' | Should -Be 'abcdefghijklmnopqrst|[27556]'
  }
  It 'keeps a child row''s tree rail, and its [pid] on a line of its own when needed' {
    $r = Session @{ NAME = '  └ launched-by-it'; _TreeLast = $false; _Src = [pscustomobject]@{ name = 'launched-by-it'; pid = 111 } }
    (Lines $r 25 2) -join '|' | Should -Be '  ├ launched-by-it  [111]'
    (Lines $r 20 2) -join '|' | Should -Be '  ├ launched-by-it|  │ [111]'
  }
  It 'is drawn dimmed, and the name in its own color' {
    $script:Color = $true; $script:Palette = @{ dim = '<d>'; off = '</d>' }
    (Lines (Session @{}) 20 1)[0] | Should -Be 'footest<d>  [27556]</d>'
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
  It 'redraws when the PID changes (the row cache keys on it)' {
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
    Get-ShownText 'TITLE' (Session @{ NAME = '  └ footest'; TITLE = 'footest' }) | Should -Be '= NAME'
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
}
