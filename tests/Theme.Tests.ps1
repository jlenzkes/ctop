# The terminal's background color: asked for with OSC 11, answered as typed keys.
BeforeAll {
  . (Join-Path $PSScriptRoot 'Import-Ctop.ps1')
  $script:Esc = [string][char]27; $script:Bel = [string][char]7
  # the palettes and the timings, as ctop.ps1 sets them
  $names = 'Palette', 'DarkPalette', 'LightPalette', 'ThemeWaitMs', 'ThemeListenMs' | ForEach-Object { "`$script:$_" }
  foreach ($s in $ctopAst.EndBlock.Statements) {
    if ($s.GetType().Name -eq 'AssignmentStatementAst' -and $s.Left.Extent.Text -in $names) { . ([scriptblock]::Create($s.Extent.Text)) }
  }
  function Key([char]$c, [bool]$alt = $false) {
    $key = if ($c -eq [char]27) { [ConsoleKey]::Escape } else { [Enum]::ToObject([ConsoleKey], 0) }
    [ConsoleKeyInfo]::new($c, $key, $false, $alt, $false)
  }
  # what the console hands over: one key a character (Windows), or ESC and the next as one Alt key (Linux, macOS)
  function Send-Text([string]$text, [switch]$Unix) {
    for ($i = 0; $i -lt $text.Length; $i++) {
      if ($Unix -and $text[$i] -eq [char]27 -and $i + 1 -lt $text.Length) { $i++; $script:InQ.Enqueue((Key $text[$i] $true)) }
      else { $script:InQ.Enqueue((Key $text[$i])) }
    }
  }
  function Ask { $script:ThemeAsk = @{ Sw = [Diagnostics.Stopwatch]::StartNew(); Color = $false; Da = $false; Held = ''; HeldSw = $null } }
  # an Esc as <Esc>: PowerShell 7 compares strings by culture, where a bare Esc equals an empty string
  function Drain { (-join @(while ($null -ne ($k = Next-Input)) { if ($k -is [ConsoleKeyInfo]) { $k.KeyChar } else { 'M' } })).Replace($Esc, '<Esc>') }
  function Add-WaitingInput { }   # no console here: Send-Text fills the queue
  function Get-Lum([int]$n) {   # the luminance of a color of the 256: of its grays, its black, its cube
    $rgb = if ($n -ge 232) { ,(8 + 10 * ($n - 232)) * 3 } elseif ($n -eq 16) { 0, 0, 0 } else { $m = $n - 16; foreach ($k in [math]::Floor($m / 36), ([math]::Floor($m / 6) % 6), ($m % 6)) { if ($k) { 55 + 40 * $k } else { 0 } } }
    $l = foreach ($v in $rgb) { $c = $v / 255; if ($c -le 0.03928) { $c / 12.92 } else { [math]::Pow(($c + 0.055) / 1.055, 2.4) } }
    0.2126 * $l[0] + 0.7152 * $l[1] + 0.0722 * $l[2]
  }
  function Reset-Theme {
    $script:InQ = [Collections.Generic.Queue[object]]::new(); $script:Mouse = $false; $script:Color = $true
    $script:BoundParams = @{}; $script:SelectBg = '48;5;238'; $script:ThemeNow = 'dark'; $script:Palette = $script:DarkPalette
    Ask
  }
}
Describe 'Get-BackgroundTheme' {
  It '<Spec> is <Want>' -ForEach @(
    @{ Spec = 'rgb:ffff/ffff/ffff'; Want = 'light' }, @{ Spec = 'rgb:fdfd/f6f6/e3e3'; Want = 'light' }   # Solarized Light
    @{ Spec = 'rgb:fa/fa/fa'; Want = 'light' }, @{ Spec = 'rgba:ffff/ffff/ffff/8000'; Want = 'light' }, @{ Spec = 'rgb:f/f/f'; Want = 'light' }
    @{ Spec = 'rgb:0c0c/0c0c/0c0c'; Want = 'dark' }, @{ Spec = 'rgb:0000/2b2b/3636'; Want = 'dark' }     # Campbell, Solarized Dark
    @{ Spec = 'rgb:0000/0000/ffff'; Want = 'dark' }, @{ Spec = 'nonsense'; Want = $null }, @{ Spec = ''; Want = $null }) {
    Get-BackgroundTheme $Spec | Should -Be $Want
  }
}
Describe 'an answer in the key queue' {
  BeforeEach { Reset-Theme }
  It 'sets the light theme and leaves no key behind (<Name>)' -ForEach @(
    @{ Name = 'Windows, ST'; Unix = $false; End = 'ST' }, @{ Name = 'Windows, BEL'; Unix = $false; End = 'BEL' }
    @{ Name = 'Unix, ST'; Unix = $true; End = 'ST' }, @{ Name = 'Unix, BEL'; Unix = $true; End = 'BEL' }) {
    $e = if ($End -eq 'ST') { "$Esc\" } else { $Bel }
    Send-Text "$Esc]11;rgb:fafa/fafa/fafa$e$Esc[?61;4c" -Unix:$Unix
    Drain | Should -BeExactly ''
    $script:ThemeNow | Should -Be 'light'; $script:SelectBg | Should -Be '48;5;254'; $script:Palette.white | Should -Be "$Esc[1;38;5;16m"
    $script:ThemeAsk | Should -BeNullOrEmpty -Because 'both answers are in: keys pass straight through again'
  }
  It 'keeps the keys typed around it, in order, and mouse events' {
    $script:InQ.Enqueue([pscustomobject]@{ Kind = 2 }); Send-Text "j$Esc]11;rgb:ffff/ffff/ffff${Bel}p$Esc[?1;2ck"
    Drain | Should -BeExactly 'Mjpk'
    $script:ThemeNow | Should -Be 'light'
  }
  It 'takes it when the second answer comes first' {
    Send-Text "$Esc[?1;2c"; Drain | Should -BeExactly ''
    $script:ThemeAsk | Should -Not -BeNullOrEmpty
    Send-Text "$Esc]11;rgb:ffff/ffff/ffff$Esc\"; Drain | Should -BeExactly ''
    $script:ThemeNow | Should -Be 'light'
  }
  It 'takes it cut in two at any place, with no letter let through as a key' {
    $whole = "$Esc]11;rgb:fcfc/fdfd/fcfc$Esc\$Esc[?61;4c"
    for ($cut = 1; $cut -lt $whole.Length; $cut++) {
      $script:InQ.Clear(); $script:ThemeNow = 'dark'; Ask
      Send-Text $whole.Substring(0, $cut); $first = Drain
      Send-Text $whole.Substring($cut); $first + (Drain) | Should -BeExactly '' -Because "cut after $cut"
      $script:ThemeNow | Should -Be 'light' -Because "cut after $cut"
    }
  }
  It 'takes it when the ESC of its last two characters is lost (.NET on Linux, with nothing after it)' {
    Send-Text "$Esc[?1;2c"; Drain | Should -BeExactly ''
    Send-Text "$Esc]11;rgb:ffff/ffff/ffff\"; Drain | Should -BeExactly ''
    $script:ThemeNow | Should -Be 'light'
  }
  It 'keeps the start of an answer when a page opens, cut at any place' {
    $whole = "$Esc]11;rgb:fcfc/fdfd/fcfc$Esc\$Esc[?61;4c"
    for ($cut = 1; $cut -lt $whole.Length; $cut++) {
      Reset-Theme
      Send-Text ('jj' + $whole.Substring(0, $cut)); Clear-PendingInput
      Send-Text $whole.Substring($cut); Drain | Should -BeExactly '' -Because "cut after $cut"
      $script:ThemeNow | Should -Be 'light' -Because "cut after $cut"
    }
  }
  It 'lets no letter of an answer through when its rest comes over a second later, or a key is typed inside it' {
    Send-Text "$Esc]11;rgb:fcfc/fd"; Drain | Should -BeExactly ''; Start-Sleep -Milliseconds 1100
    Drain | Should -BeExactly ''; Send-Text "fd/fcfc$Esc\"; Drain | Should -BeExactly ''
    Send-Text "$Esc[?61;"; Drain | Should -BeExactly ''; Send-Text 'p'; Send-Text '4cj'; Drain | Should -BeExactly 'j'
    $script:ThemeNow | Should -Be 'light'
  }
  It 'knows an answer whose Esc was let go as the key' {
    Send-Text $Esc; Start-Sleep -Milliseconds 5; Drain | Should -BeExactly ''; Start-Sleep -Milliseconds 130; Drain | Should -BeExactly '<Esc>'
    Send-Text "]11;rgb:ffff/ffff/ffff${Bel}j"; Drain | Should -BeExactly 'j'; $script:ThemeNow | Should -Be 'light'
  }
  It 'lets [ and ] through at once, which set the refresh interval, while the color is still awaited' {
    Send-Text "$Esc[?1;2c"; Drain | Should -BeExactly ''
    Send-Text '['; Drain | Should -BeExactly '['; Send-Text ']'; Drain | Should -BeExactly ']'; Send-Text '[?j'; Drain | Should -BeExactly '[?j'
  }
  It 'drops an answer that never ended when it stops listening, and then takes keys again' {
    Send-Text "$Esc]11;rgb:fcfc/fd"; Drain | Should -BeExactly ''
    $script:ThemeListenMs = 0; Start-Sleep -Milliseconds 5
    try { Drain | Should -BeExactly ''; Send-Text 'dcj'; Drain | Should -BeExactly 'dcj' } finally { $script:ThemeListenMs = 10000 }
  }
  It 'stays dark when only the second question is answered' {
    Send-Text "$Esc[?1;2c"; Drain | Should -BeExactly ''
    $script:ThemeNow | Should -Be 'dark'; $script:SelectBg | Should -Be '48;5;238'
  }
  It 'gives a real Esc back after 100 ms, and at once when no answer is awaited' {
    Send-Text $Esc; Drain | Should -BeExactly ''
    Start-Sleep -Milliseconds 130; Drain | Should -BeExactly '<Esc>'
    $script:ThemeAsk = $null; Send-Text $Esc; Drain | Should -BeExactly '<Esc>'
  }
  It 'stops listening after ten seconds' {
    $script:ThemeListenMs = 0; Start-Sleep -Milliseconds 5
    try { Send-Text 'j'; Drain | Should -BeExactly 'j'; $script:ThemeAsk | Should -BeNullOrEmpty } finally { $script:ThemeListenMs = 10000 }
  }
}
# The bottom line has a background of its own, so it does not read as one more dim row of the table
Describe 'the bottom line' {
  BeforeAll {
    $script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache'); $script:SortMode = 0
    $script:Layouts = @('wrap', 'truncate'); $script:LayoutMode = 0; $script:KeepMin = 15
    $script:Compact = $false; $script:ShowSubagents = $true; $script:ShowJobs = $false; $script:ShowGone = $true
    Mock Get-WindowWidth { 260 }
    function Get-Codes([string]$color) { $script:Palette[$color].Trim($Esc, '[', 'm') }
  }
  BeforeEach { Reset-Theme }
  It 'has its background from the first cell to the last, the lit toggles aside (<Theme>)' -ForEach @(@{ Theme = 'dark' }, @{ Theme = 'light' }) {
    Set-Theme $Theme
    $cells = @(Read-Cells (Format-Footer (Build-Footer).Line 259))
    $cells.Count | Should -Be 259
    $bar = Get-Codes 'bar'; $bar | Should -Match '48;5;\d+'
    -join @($cells | Where-Object { -not $_.Sgr.StartsWith($bar) } | ForEach-Object { $_.Ch }) | Should -BeExactly ' s subagents  g gone '
    @($cells | Where-Object { -not $_.Sgr.StartsWith($bar) -and $_.Sgr -ne '7' }).Count | Should -Be 0 -Because 'a lit toggle stays inverse'
    $bar | Should -Not -Match "$([regex]::Escape($script:SelectBg))(;|$)" -Because 'the selected row can sit right above it'
  }
  It 'draws <Key> brighter than its label' -ForEach @(
    @{ Key = '↑↓'; Label = 'select' }, @{ Key = 'enter'; Label = 'peek' }, @{ Key = 'PgUp/PgDn'; Label = '' }, @{ Key = 'o'; Label = 'sort:activity' }, @{ Key = 'v'; Label = 'wrap' }
    @{ Key = 'c'; Label = 'compact' }, @{ Key = 'j'; Label = 'jobs' }, @{ Key = 'p'; Label = 'peer ID' }, @{ Key = 'x'; Label = 'closed' }, @{ Key = 't/y/n/d'; Label = 'copy' }
    @{ Key = 'r'; Label = 'poll' }, @{ Key = '+/-'; Label = 'keep 15m' }, @{ Key = 'h'; Label = 'help' }, @{ Key = 'q'; Label = 'quit' }
  ) {
    $cells = @(Read-Cells (Format-Footer (Build-Footer).Line 259)); $white = Get-Codes 'white'
    $at = (-join $cells.Ch).IndexOf(" $Key$(if ($Label) { " $Label" }) ") + 1; $at | Should -BeGreaterThan 0
    foreach ($c in $cells[$at..($at + $Key.Length - 1)]) { $c.Sgr | Should -BeLike "*;$white" }
    if ($Label) { foreach ($c in $cells[($at + $Key.Length)..($at + $Key.Length + $Label.Length)]) { $c.Sgr | Should -Not -BeLike "*$white*" } }
  }
  It 'keeps its background under a message too long for the window, cut at the last cell' {
    $cells = @(Read-Cells (Format-Footer "  ► $('漢' * 40)" 40))
    Get-CellWidth (-join $cells.Ch) | Should -Be 40
    @($cells | Where-Object { $_.Sgr -ne (Get-Codes 'bar') }).Count | Should -Be 0
  }
  It 'has labels of at least 4.5:1 on that background (<Theme>)' -ForEach @(@{ Theme = 'dark' }, @{ Theme = 'light' }) {
    Set-Theme $Theme; $bar = Get-Codes 'bar'
    $back = Get-Lum ([regex]::Match($bar, '48;5;(\d+)').Groups[1].Value); $text = Get-Lum ([regex]::Match($bar, '38;5;(\d+)').Groups[1].Value)
    ([math]::Max($back, $text) + 0.05) / ([math]::Min($back, $text) + 0.05) | Should -BeGreaterOrEqual 4.5
  }
  # the worker builds the line, the display paints it, and learns the terminal's theme first
  It 'draws the keys in the colors of the theme in force when it is painted (built <Built>, painted <Painted>)' -ForEach @(@{ Built = 'dark'; Painted = 'light' }, @{ Built = 'light'; Painted = 'dark' }) {
    Set-Theme $Built; $f = (Build-Footer).Line; $other = Get-Codes 'white'
    Set-Theme $Painted; $cells = @(Read-Cells (Format-Footer $f 259))
    @($cells | Where-Object { $_.Sgr -like "*;$other" }).Count | Should -Be 0
    -join @($cells | Where-Object { $_.Sgr -like "*;$(Get-Codes 'white')" } | ForEach-Object { $_.Ch }) | Should -Match '^↑↓enterPgUp/PgDnovcjpxt/y/n/df?r\+/-hq$'
  }
  It 'is plain text without color' {
    $script:Color = $false
    $f = Format-Footer (Build-Footer).Line 259
    $f.Length | Should -Be 259
    $f | Should -Match '^  ↑↓ select   enter peek   PgUp/PgDn   o sort:activity   v wrap   c compact   s subagents   j jobs   g gone   p peer ID   x closed   t/y/n/d copy   .*h help   q quit +$'
  }
}
Describe 'Set-Theme' {
  BeforeEach { Reset-Theme }
  It 'keeps a -SelectBg that was given' {
    $script:BoundParams = @{ SelectBg = '7' }; $script:SelectBg = '7'
    Set-Theme 'light'; $script:SelectBg | Should -Be '7'; $script:Palette.green | Should -Be "$Esc[38;5;22m"
  }
  It 'has every color of the dark palette in the light one' {
    @($script:LightPalette.Keys | Sort-Object) | Should -Be @($script:DarkPalette.Keys | Sort-Object)
  }
  It 'has light colors of at least 4.5:1 on white and on the selected row' {
    foreach ($name in 'green', 'yellow', 'red', 'magenta', 'white', 'cyan', 'dim') {
      $n = [int][regex]::Match($script:LightPalette[$name], '38;5;(\d+)').Groups[1].Value
      foreach ($bg in 1.0, (Get-Lum 254)) { ($bg + 0.05) / ((Get-Lum $n) + 0.05) | Should -BeGreaterOrEqual 4.45 -Because $name }
    }
  }
}
