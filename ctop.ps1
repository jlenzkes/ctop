<#
.SYNOPSIS
  A top(1)-style live view of *interactive* Claude Code sessions.

.DESCRIPTION
  Asks `claude agents --json` for the sessions, again as they change (without the claude command, as with
  VS Code alone, it reads Claude Code's live-session registry, ~/.claude/sessions/*.json, itself), keeps rows where
  kind == "interactive", and enriches each with:
    - CPU seconds and working-set MB from Get-Process (via the pid field)
    - last transcript activity, and what Claude was last doing, read from
      ~/.claude/projects/<project>/<sessionId>.jsonl
  Press q to quit, r to refresh now. Ctrl-C also works.

.PARAMETER Keep
  How long gone sessions (dimmed, STATE "gone") and stopped subagents stay listed. One setting for
  both. Minutes (30), or 45m, 2h, 1d12h, 1w; 0 = drop them at once; inf = keep everything. Default
  15m. Adjust at runtime with + / - (0 · 15m · 30m · 45m · 1h · 2h · 4h · 8h · 12h · 1d · 2d · 3d ·
  7d · 14d · 30d · ∞); the strip shows "keep". Gone sessions from earlier runs are read from the
  closed-sessions log, so a longer window shows yesterday's sessions too. A live subagent (working)
  is always listed; a thinking one for at least 15 min. Alias: -Linger (its old minutes still work).

.PARAMETER SubagentWindow
  Deprecated: use -Keep. Seconds; still accepted, rounded up to minutes, and 0 (its old "until the
  parent goes away") means inf. Ignored when -Keep is given.

.PARAMETER Sort
  Initial sort mode: activity (default), roster, start, cost, ctx, cache. Cycle at runtime with 'o'.

.PARAMETER Layout
  wrap (default): one row per session; a cell longer than its column wraps onto extra lines
  inside that column (up to -WrapLines), so columns stay aligned. truncate: single line, long
  cells cut with …. Toggle at runtime with 'v'.

.PARAMETER WrapLines
  Maximum lines a wrapped cell may use (default 2).

.PARAMETER MaxWidth
  Optional cap on table width in columns (default 0 = use the whole window). Set it if your
  window is wider than the monitor, so columns don't extend past the visible edge.

.PARAMETER HighlightModel
  Regex; MODEL cells matching it are shown in purple so an unintended model stands out.
  Default 'fable|mythos'.

.PARAMETER ClosedLog
  Path of the closed-sessions log (JSONL). Default <config dir>/ctop-closed.jsonl. Every
  session that leaves the roster is appended with its name, title, id and cwd; 'x' shows it.

.PARAMETER Theme
  Colors for a dark or a light background: 'auto' (default) asks the terminal for its background
  color and takes dark when it does not say; 'dark' or 'light' decides it for a terminal that is wrong.

.PARAMETER SelectBg
  ANSI SGR parameters for the selected row's background (default '48;5;238', a dark gray, or
  '48;5;254', a light one, by -Theme). Use '7' for plain inverse video.

.PARAMETER NoColor
  Disable ANSI colors (STATE, TURN, MODEL, sparkline, COST).

.PARAMETER Compact
  Show only the essential columns (NAME, STATE, CACHE, RECACHE, TURN, CTX, LAST ACTION, ACTIVITY,
  COST, BRANCH) regardless of window width. Toggle at runtime with 'c'.

.PARAMETER NoSubagents
  Start with subagent rows hidden (their transcripts are still read, for STATE and the tree's cost).
  Toggle at runtime with 's'.

.PARAMETER Jobs
  Show background job rows at start (a waiting session's jobs, listed under it). They start hidden; the
  session's STATE and peek name its jobs either way. Toggle at runtime with 'j'.

.PARAMETER NoJobs
  Start with background job rows hidden: the default now, kept so command lines that pass it still run.

.PARAMETER Tick
  Display refresh period in milliseconds. Default 250. Longer where a frame takes over half of it:
  ctop then rests as long as the frame took, 2 s at most. Each tick re-reads transcript tails
  and process stats for the sessions in the current roster (all local, cheap).

.PARAMETER RosterInterval
  Seconds between two looks at the sessions and processes. Default 2. `claude agents --json` is
  asked again only once a file of Claude Code's registry has changed or a session's process has
  ended, and every 10 s. It runs asynchronously; the display never blocks on it, and repaints
  the instant its answer lands.

.PARAMETER All
  Include background sessions too (kind == "background").

.PARAMETER NoMouse
  Windows: don't take the mouse. By default ctop turns on console mouse input (and turns QuickEdit
  off while it runs) so you can click rows, double-click to peek, scroll with the wheel and click
  footer items; the terminal's own drag-to-select then needs Shift. The console mode is restored
  on exit.

.PARAMETER Version
  Print ctop's version and exit.

.PARAMETER PricingFile
  A JSON price table to use in place of the built-in one: an array, in match order, of
  { "Match": "<regex on the model id>", "In": n, "W5": n, "W1h": n, "Read": n, "Out": n } in dollars
  per million tokens (W5 / W1h: 5-minute / 1-hour cache writes, Read: cache reads), with an optional
  "MaxPrompt" (the row applies only up to that many prompt tokens). Every rate is required. Editing
  the file recomputes cached costs.
  Claude Code uses the transcript's id (claude-opus-5-5). Copilot chats and Copilot CLI drop the vendor
  prefix and keep claude- (copilot/claude-opus-5-5 -> claude-opus-5-5). Cline uses its recorded cost.

.PARAMETER InProcess
  Run as one process. By default ctop starts a second, hidden PowerShell process (a worker) that reads
  transcripts, the roster and the process table and builds frames, while this one only reads keys and
  draws: a slow frame (a large transcript read the first time, say) never holds up keys. If the worker
  cannot start or stops, ctop carries on in one process by itself and says so.

.PARAMETER Snapshot
  Print one frame as plain text and exit: every session listed (not a screenful), no colors, no keys,
  nothing written (no scan cache, no closed-log entries). For a pipe, a file, or sharing what ctop
  sees. Width: -MaxWidth, else the window's, else 200 columns.

.NOTES
  VERSION 2026.12.25.3 — calendar versioning: YYYY.MM.DD of the build, then that day's build
  number. Shown as "build …" at the end of the instrument strip (line 2), on the help screen and
  on any crash message; -Version prints it.
  Release notes: CHANGELOG.md, beside this script.

  Documented fields of `claude agents --json` (code.claude.com/docs/en/agent-view, read 2026-09-07):
    cwd, kind, startedAt (Unix ms), pid, status, waitingFor, sessionId, name, id, state
  Transcript location is documented on code.claude.com/docs/en/claude-directory.
  The *internal* JSONL line shape (message.content[].type == "tool_use", .name, .input)
  is NOT officially documented; this script reads it defensively and degrades to "-".
#>
# Advanced: an unknown flag or a stray word is an error, not silently ignored (or taken as -Tick).
[CmdletBinding(PositionalBinding = $false)]
param(
  [int]$Tick = 250,
  [double]$RosterInterval = 2,
  [Alias('Linger')][string]$Keep = '',
  [int]$SubagentWindow = 0,
  [switch]$NoSubagents,
  [switch]$Jobs,
  [switch]$NoJobs,
  [switch]$Compact,
  [ValidateSet('activity','roster','start','cost','ctx','cache')][string]$Sort = 'activity',
  [ValidateSet('wrap','truncate')][string]$Layout = 'wrap',
  [int]$WrapLines = 2,
  [int]$MaxWidth = 0,
  [ValidateScript({ try { $null = [regex]::new($_); $true } catch { throw "not a valid regular expression: $($_.Exception.Message)" } })]
  [string]$HighlightModel = 'fable|mythos',
  [ValidateSet('auto','dark','light')][string]$Theme = 'auto',
  [ValidatePattern('^[0-9;]*$')][string]$SelectBg = '48;5;238',
  [string]$ClosedLog = '',
  [switch]$NoColor,
  [switch]$All,
  [switch]$NoMouse,
  [string]$PricingFile = '',
  [switch]$Snapshot,
  [switch]$InProcess,
  [switch]$Version,
  [Parameter(DontShow)][switch]$Worker
)
$script:CtopVersion = '2026.12.25.3'   # YYYY.MM.DD.<build that day>; keep in step with .NOTES and CHANGELOG.md
if ($Version) { "ctop $script:CtopVersion"; return }
# CTOP_TRACE=<file>: each process appends when it reaches a startup phase (Unix ms, ms since its own start,
# role, phase), to see where startup time goes. Off unless set; failures to write are ignored.
function Write-Trace([string]$phase) {
  if (-not $env:CTOP_TRACE) { return }
  try {
    $now = [DateTimeOffset]::Now
    $since = ($now.LocalDateTime - [Diagnostics.Process]::GetCurrentProcess().StartTime).TotalMilliseconds
    [IO.File]::AppendAllText($env:CTOP_TRACE, ('{0} {1,6:N0} {2,-8} {3}' -f $now.ToUnixTimeMilliseconds(), $since, $(if ($Worker) { 'worker' } else { 'display' }), $phase) + "`n")
  } catch {}
}
Write-Trace 'script running (parsed, parameters bound)'
# CTOP_TRACE also gets the errors ctop swallows. $ErrorActionPreference is SilentlyContinue below, and many
# reads sit in an empty catch (a file caught half-written, a process gone by the time it is asked), so a
# real bug would only show as '-'. Each distinct error (its script line, and its message with the numbers
# taken out) is written once per process, 200 at most, when a frame is built (Write-SwallowedErrors).
# $Error is only read, never cleared: run with & ./ctop.ps1, it is your PowerShell's own list, and what
# was in it before ctop started is left out.
$script:ErrMark = if ($Error.Count) { $Error[0] } else { $null }
$script:ErrSeen = @{}
function Write-SwallowedErrors {
  if (-not $env:CTOP_TRACE) { return }
  $new = [Collections.Generic.List[object]]::new()
  foreach ($e in @($Error)) { if ([object]::ReferenceEquals($e, $script:ErrMark)) { break }; $new.Add($e) }
  # PowerShell keeps the newest 256 ($MaximumErrorCount): with that many new ones, there can have been more
  if ($new.Count -ge 256 -and $new.Count -eq $Error.Count) { Write-Trace 'swallowed errors: as many as PowerShell keeps since the last look, so older ones may be missing' }
  if ($Error.Count) { $script:ErrMark = $Error[0] }
  for ($i = $new.Count - 1; $i -ge 0; $i--) {   # oldest first
    $e = $new[$i]
    $line = if ($e.InvocationInfo) { $e.InvocationInfo.ScriptLineNumber } else { 0 }
    $msg = (("$e") -replace '[\x00-\x1F\x7F]+', ' ' -replace '\s{2,}', ' ').Trim()
    if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) + '…' }
    $key = "$line|" + ($msg -replace '\d+', '#')   # a pid or a path's number does not make it a new error
    if ($script:ErrSeen.ContainsKey($key)) { $script:ErrSeen[$key]++; continue }
    if ($script:ErrSeen.Count -ge 200) { continue }
    $script:ErrSeen[$key] = 1
    Write-Trace "swallowed error, line ${line}: $msg"
  }
}
# A worker (see "worker process" near the end) is started with no parameters but -Worker: the display
# process sends the ones it was given as the first line on the worker's input.
if ($Worker) {
  $settings = ConvertFrom-Json -InputObject ([Console]::In.ReadLine()); Write-Trace 'settings received'
  foreach ($p in @($settings.PSObject.Properties)) { Set-Variable -Name $p.Name -Value $p.Value -Scope Script; $PSBoundParameters[$p.Name] = $p.Value }
}
# Worker: builds frames for a display process. InProcess: one process does it all (-InProcess, -Snapshot,
# or a worker that failed). Frontend (the default): keys and drawing here, everything else in a worker.
$script:Mode = if ($Worker) { 'Worker' } elseif ($Snapshot -or $InProcess) { 'InProcess' } else { 'Frontend' }
$script:ScriptPath = $PSCommandPath
$script:BoundParams = @{} + $PSBoundParameters

$ErrorActionPreference = 'SilentlyContinue'

# Respect CLAUDE_CONFIG_DIR (documented) — otherwise ~/.claude
$ConfigDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
# Paths the user gave are relative to PowerShell's location (Set-Location), which is not always the
# process's working directory that .NET file calls (and a worker process) go by: make them absolute here.
function Resolve-UserPath([string]$path) { if (-not $path) { return $path }; $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path) }
$ConfigDir = Resolve-UserPath $ConfigDir
if ($PricingFile) { $PricingFile = Resolve-UserPath $PricingFile; $script:BoundParams['PricingFile'] = $PricingFile }   # (what a worker is sent)
if ($ClosedLog) { $ClosedLog = Resolve-UserPath $ClosedLog; $script:BoundParams['ClosedLog'] = $ClosedLog }

# ---- the worker, started first ------------------------------------------------------------
# In display mode (the default) the worker is started here, before the rest of this script defines its
# functions, so its own startup (a second PowerShell, parsing this file, reading the data feed) overlaps
# this process's. See "worker process" near the end.
function ConvertTo-AsciiJson($value) {
  if ($PSVersionTable.PSVersion.Major -ge 7) { return ConvertTo-Json -InputObject $value -Compress -Depth 8 -EscapeHandling EscapeNonAscii }
  $j = ConvertTo-Json -InputObject $value -Compress -Depth 8
  [regex]::Replace($j, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
}
function Start-Worker {
  $psi = [Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = (Get-Process -Id $PID).Path
  $onWindows = $IsWindows -or $env:OS -eq 'Windows_NT'
  $psi.Arguments = '-NoProfile -NonInteractive ' + $(if ($onWindows) { '-ExecutionPolicy Bypass ' }) + "-File `"$($script:ScriptPath)`" -Worker"
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
  $psi.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath   # where PowerShell is, not where the process started
  $proc = [Diagnostics.Process]::Start($psi)
  Write-Trace 'worker process started (settings next)'
  # settings: the parameters this run was given (the worker starts with none of them)
  $settings = @{}
  foreach ($k in $script:BoundParams.Keys) { if ($k -notin 'Worker', 'Snapshot', 'Version', 'InProcess', 'NoMouse') { $v = $script:BoundParams[$k]; $settings[$k] = if ($v -is [Management.Automation.SwitchParameter]) { [bool]$v } else { $v } } }
  $proc.StandardInput.WriteLine((ConvertTo-AsciiJson $settings)); $proc.StandardInput.Flush()
  return @{ Proc = $proc; Err = $proc.StandardError.ReadToEndAsync(); Reply = $null }
}
$script:EarlyWorker = $null; $script:EarlyFault = $null
if ($script:Mode -eq 'Frontend') {
  Write-Trace 'starting the worker'
  try { $script:EarlyWorker = Start-Worker } catch { $script:EarlyFault = $_.Exception.Message }
  Write-Trace 'worker started'
}
$ProjectsDir = Join-Path $ConfigDir 'projects'

# Caches so a 1s refresh stays cheap with a large projects/ tree:
#   $TranscriptIndex : sessionId -> newest transcript FileInfo (rebuilt every roster poll); $null: not looked for yet
#   $ScanCache  : sessionId -> byte offset + running totals (incremental transcript scan)
$script:TranscriptIndex = $null
$script:TailCache  = @{}   # sessionId -> @{ Path; Length; Write; Result }  (skip re-parse if the same file is unchanged)

# The roster's startedAt (Unix ms) as local time; $null when missing, not a number or out of range. It
# comes from another program: one bad value threw out of the frame and stopped ctop.
function ConvertFrom-UnixMs($ms) {
  $n = 0L
  if (-not [long]::TryParse("$ms", [ref]$n) -or $n -le 0 -or $n -gt 253402300799999) { return $null }
  [DateTimeOffset]::FromUnixTimeMilliseconds($n).LocalDateTime
}
# The time from $from to $to (now, if it has none), by UTC: local clocks skip an hour in spring and repeat one in autumn.
function Get-Elapsed([datetime]$from, $to = $null) { $(if ($to) { [datetime]$to } else { Get-Date }).ToUniversalTime() - $from.ToUniversalTime() }
# How long it has run; with an end ($end, local time), how long it ran. Get-Since takes one too.
function Get-Age($unixMs, $end = $null) {
  $start = ConvertFrom-UnixMs $unixMs
  if (-not $start) { return '-' }
  $span = Get-Elapsed $start $end
  if ($span.Ticks -lt 0) { $span = [timespan]::Zero }   # as Format-Since
  if ($span.TotalHours -ge 1) { '{0}h{1:00}m' -f [int][math]::Floor($span.TotalHours), $span.Minutes }
  else { '{0}m{1:00}s' -f $span.Minutes, $span.Seconds }
}

function Get-Since($t, $end = $null) {
  if ($null -eq $t -or "$t" -eq '') { return '-' }
  try { $t = [datetime]$t } catch { return '-' }
  Format-Since (Get-Elapsed $t $end)
}
# One unit, two past a day while that is still short: 42s, 5m, 23h, 1d1h, 9d23h, 10d, 400d.
function Format-Since([timespan]$span) {
  if ($span.Ticks -lt 0) { $span = [timespan]::Zero }   # clock skew / future-stamped entries
  if ($span.TotalDays -ge 10)   { return '{0}d' -f [int][math]::Floor($span.TotalDays) }
  if ($span.TotalDays -ge 1)    { return '{0}d{1}' -f [int][math]::Floor($span.TotalDays), $(if ($span.Hours) { "$($span.Hours)h" } else { '' }) }
  if ($span.TotalHours -ge 1)   { return '{0}h' -f [int][math]::Floor($span.TotalHours) }
  if ($span.TotalMinutes -ge 1) { return '{0}m' -f [int][math]::Floor($span.TotalMinutes) }
  return '{0}s' -f [int][math]::Floor($span.TotalSeconds)
}

# Clear the screen and its scrollback. PowerShell's Clear-Host on Linux / macOS runs the external clear
# program (& (Get-Command clear).Definition) and fails when there is none, as in minimal Fedora / RHEL
# images; the escape sequences clear writes do the same without it: home, erase screen, erase scrollback.
function Clear-Screen {
  if ($IsWindows -or $env:OS -eq 'Windows_NT') { Clear-Host; return }
  [Console]::Write("$([char]27)[H$([char]27)[2J$([char]27)[3J")
}

# ---- frame writer -----------------------------------------------------------
# Redraw in place (home cursor + overwrite + pad) instead of Clear-Host: no blink.
# Lines may be strings or @{ Text; Fg; Bg; Inverse }. $Footer is pinned to the last row.
# Never writes the last column (w-1) so the terminal cannot auto-wrap.
# Cells may carry ANSI SGR color codes (see Paint); padding and truncation use visible length.
# ---- window size ----------------------------------------------------------------------------
# Everything that sizes the screen asks here. A snapshot has no window (its output may be a pipe, where
# the console reports -1): it is as wide as -MaxWidth (else the window, else 200) and as tall as needed.
# A worker has no window either: it draws at the size the display process sends with each request.
$script:FixedSize = $null
$script:ReadOnly = $false   # -Snapshot: nothing written
function Get-WindowWidth { if ($script:FixedSize) { $script:FixedSize.W } else { [Console]::WindowWidth } }
function Get-WindowHeight { if ($script:FixedSize) { $script:FixedSize.H } else { [Console]::WindowHeight } }

# ---- terminal cell widths ------------------------------------------------------------
# A terminal gives East Asian wide characters and most emoji two cells, and combining marks and
# zero-width characters none, while .Length counts UTF-16 units: CJK titles pushed columns out of line
# and a cut could split a surrogate pair. Widths are measured per text element (a character with its
# combining marks). That is slow in PowerShell (a 200-character line: ~10 ms), so two fast paths come first,
# for text made only of characters that never join the one before them (no marks, joiners, emoji):
#   narrow: one cell each (Latin, Greek, Cyrillic, Armenian, Hebrew and Arabic letters, Georgian,
#           punctuation, arrows, math, box drawing, blocks, ctop's own symbols): width = length
#   wide:   two cells each (CJK, kana, Hangul syllables, fullwidth forms): width = length + count of these
# A unit test sweeps the whole BMP to keep the fast paths in agreement with the element widths.
$script:CellRx = $null
# The regexes, built on first use (so the unit tests, which load only the functions, use these same ones)
function Get-CellRx {
  if (-not $script:CellRx) {
    $narrow = '\u0020-\u007E\u00A0-\u00AC\u00AE-\u02FF\u0370-\u0482\u048A-\u052F\u0531-\u058A\u05D0-\u05EA\u05EF-\u05F4\u0620-\u064A\u0660-\u066F\u0671-\u06D4\u06EE-\u06FF\u10A0-\u10FF\u1E00-\u1FFF\u2010-\u2027\u2030-\u205E\u20A0-\u20C0\u2100-\u27BF\u2800-\u28FF'
    $wide = '\u2E80-\u3029\u3030-\u303E\u3041-\u3098\u309B-\u33FF\u3400-\u4DBF\u4E00-\u9FFF\uA000-\uA4CF\uAC00-\uD7A3\uF900-\uFAFF\uFE30-\uFE4F\uFF01-\uFF60\uFFE0-\uFFE6'
    $script:CellRx = @{ Plain = [regex]('^[' + $narrow + ']*$'); Simple = [regex]('^[' + $narrow + $wide + ']*$'); Wide = [regex]('[' + $wide + ']') }
  }
  $script:CellRx
}
function Test-PlainCells([string]$s) { (Get-CellRx).Plain.IsMatch($s) }
# narrow and wide characters only: one text element per character, its width known from the character
function Test-SimpleCells([string]$s) { (Get-CellRx).Simple.IsMatch($s) }
function Get-CharCells([char]$c) { if ((Get-CellRx).Wide.IsMatch([string]$c)) { 2 } else { 1 } }
# Cells of one text element: 0 for a lone combining mark or format character (ZWJ, bidi marks),
# 2 for wide (CJK, Hangul, fullwidth forms, most emoji, a flag), else 1.
function Get-ElementCells([string]$e) {
  if (-not $e) { return 0 }
  $cat = [Globalization.CharUnicodeInfo]::GetUnicodeCategory($e, 0)
  if ($cat -eq 'NonSpacingMark' -or $cat -eq 'EnclosingMark' -or $cat -eq 'Format') { return 0 }
  $cp = 0; try { $cp = [char]::ConvertToUtf32($e, 0) } catch { return 1 }   # a lone surrogate
  if (($cp -ge 0x1100 -and $cp -le 0x115F) -or ($cp -ge 0x2E80 -and $cp -le 0x303E) -or ($cp -ge 0x3041 -and $cp -le 0x33FF) -or
      ($cp -ge 0x3400 -and $cp -le 0x4DBF) -or ($cp -ge 0x4E00 -and $cp -le 0x9FFF) -or ($cp -ge 0xA000 -and $cp -le 0xA4CF) -or
      ($cp -ge 0xA960 -and $cp -le 0xA97F) -or ($cp -ge 0xAC00 -and $cp -le 0xD7A3) -or ($cp -ge 0xF900 -and $cp -le 0xFAFF) -or
      ($cp -ge 0xFE10 -and $cp -le 0xFE19) -or ($cp -ge 0xFE30 -and $cp -le 0xFE6F) -or ($cp -ge 0xFF00 -and $cp -le 0xFF60) -or
      ($cp -ge 0xFFE0 -and $cp -le 0xFFE6) -or ($cp -ge 0x1F1E6 -and $cp -le 0x1F1FF) -or ($cp -ge 0x1F300 -and $cp -le 0x1F64F) -or ($cp -ge 0x1F680 -and $cp -le 0x1F6FF) -or
      ($cp -ge 0x1F900 -and $cp -le 0x1F9FF) -or ($cp -ge 0x1FA70 -and $cp -le 0x1FAFF) -or ($cp -ge 0x20000 -and $cp -le 0x3FFFD)) { return 2 }
  return 1
}
function Get-CellWidth([string]$s) {
  if (-not $s) { return 0 }
  if (Test-PlainCells $s) { return $s.Length }
  if (Test-SimpleCells $s) { return $s.Length + (Get-CellRx).Wide.Matches($s).Count }
  $w = 0; $en = [Globalization.StringInfo]::GetTextElementEnumerator($s)
  while ($en.MoveNext()) { $w += Get-ElementCells ([string]$en.Current) }
  return $w
}
# The longest start of $s that fits in $n cells, cut between whole characters.
function Limit-Cells([string]$s, [int]$n) {
  if (-not $s -or $n -le 0) { return '' }
  if (Test-PlainCells $s) { return $s.Substring(0, [math]::Min($n, $s.Length)) }
  if (Test-SimpleCells $s) {
    $w = 0; $end = 0
    while ($end -lt $s.Length) { $c = Get-CharCells $s[$end]; if ($w + $c -gt $n) { break }; $w += $c; $end++ }
    return $s.Substring(0, $end)
  }
  $w = 0; $end = 0; $en = [Globalization.StringInfo]::GetTextElementEnumerator($s)
  while ($en.MoveNext()) {
    $c = Get-ElementCells ([string]$en.Current)
    if ($w + $c -gt $n) { break }
    $w += $c; $end = $en.ElementIndex + ([string]$en.Current).Length
  }
  return $s.Substring(0, $end)
}
# The longest end of $s that fits in $n cells (paths keep their tail).
function Last-Cells([string]$s, [int]$n) {
  if (-not $s -or $n -le 0) { return '' }
  if (Test-PlainCells $s) { return $s.Substring([math]::Max(0, $s.Length - $n)) }
  if (Test-SimpleCells $s) {
    $w = 0; $start = $s.Length
    while ($start -gt 0) { $c = Get-CharCells $s[$start - 1]; if ($w + $c -gt $n) { break }; $w += $c; $start-- }
    return $s.Substring($start)
  }
  $els = [Collections.Generic.List[string]]::new(); $en = [Globalization.StringInfo]::GetTextElementEnumerator($s)
  while ($en.MoveNext()) { $els.Add([string]$en.Current) }
  $w = 0; $start = $els.Count
  for ($i = $els.Count - 1; $i -ge 0; $i--) { $c = Get-ElementCells $els[$i]; if ($w + $c -gt $n) { break }; $w += $c; $start = $i }
  return (-join $els.GetRange($start, $els.Count - $start))
}
# Budgets in UTF-16 units (LAST ACTION's 120, say), cut where the table's cells see a character end: a text
# element, as Get-CellWidth counts them, so a surrogate pair, a letter and its marks, an emoji sequence or a
# flag stays whole, by each runtime's rules (Windows PowerShell 5.1's are older: it splits an emoji sequence,
# as its cells do). Two characters below U+0300 other than CR LF always have a boundary between them, so text
# elements are counted only when a cut is next to anything else.
function Test-PlainCut([string]$s, [int]$i) {
  [int]$s[$i - 1] -lt 0x300 -and [int]$s[$i] -lt 0x300 -and -not ($s[$i - 1] -eq "`r" -and $s[$i] -eq "`n")
}
function Limit-Chars([string]$s, [int]$n) {
  if (-not $s -or $s.Length -le $n) { return $s }
  if ($n -le 0) { return '' }
  if (Test-PlainCut $s $n) { return $s.Substring(0, $n) }
  $end = 0; $en = [Globalization.StringInfo]::GetTextElementEnumerator($s)
  while ($en.MoveNext()) { $e = $en.ElementIndex + ([string]$en.Current).Length; if ($e -gt $n) { break }; $end = $e }
  return $s.Substring(0, $end)
}
# The same rule from the end: the tail starts where a text element starts.
function Last-Chars([string]$s, [int]$n) {
  if (-not $s -or $s.Length -le $n) { return $s }
  if ($n -le 0) { return '' }
  $start = $s.Length - $n
  if (Test-PlainCut $s $start) { return $s.Substring($start) }
  $at = $s.Length; $en = [Globalization.StringInfo]::GetTextElementEnumerator($s)
  while ($en.MoveNext()) { if ($en.ElementIndex -ge $start) { $at = $en.ElementIndex; break } }
  return $s.Substring($at)
}
# LAST ACTION's cell from an agent's whole last action (kept apart, as LastFull, for peek and hover): cleaned,
# then cut to 120, so a long reply is not held in every row-cache key. Every agent's reply text takes it.
function Get-LastPreview([string]$text) { Limit-Chars ((Clean $text).Trim()) 120 }

$script:AnsiRx = [regex]'\x1b\[[0-9;]*m'
function Strip-Ansi([string]$t) { [regex]::Replace($t, '\x1b\[[0-9;]*m', '') }
# Cut to $n cells, keeping the color codes (and closing them).
function Truncate-Ansi([string]$t, [int]$n) {
  $rx = if ($script:AnsiRx) { $script:AnsiRx } else { [regex]'\x1b\[[0-9;]*m' }
  $bare = $rx.Replace($t, '')   # the color codes are skipped below; judge the text
  $plain = Test-PlainCells $bare; $simple = (-not $plain) -and (Test-SimpleCells $bare)
  $sb = [Text.StringBuilder]::new(); $vis = 0; $i = 0
  while ($i -lt $t.Length -and $vis -lt $n) {
    if ($t[$i] -eq [char]27) {
      $m = $rx.Match($t, $i)
      if ($m.Success -and $m.Index -eq $i) { [void]$sb.Append($m.Value); $i += $m.Length; continue }
    }
    if ($plain) { [void]$sb.Append($t[$i]); $vis++; $i++; continue }
    if ($simple) { $c = Get-CharCells $t[$i]; if ($vis + $c -gt $n) { break }; [void]$sb.Append($t[$i]); $vis += $c; $i++; continue }
    $e = [Globalization.StringInfo]::GetNextTextElement($t, $i); $c = Get-ElementCells $e
    if ($vis + $c -gt $n) { break }
    [void]$sb.Append($e); $vis += $c; $i += $e.Length
  }
  [void]$sb.Append("$([char]27)[0m")
  return $sb.ToString()
}
# Everything ctop draws passes through here. Text from sessions (names, titles, paths, log entries) can
# hold terminal commands: OSC 52 sets the clipboard, ESC[2J clears the screen, a newline splits a row.
# Keep only the color codes ctop paints with (ESC [ digits ; m); drop any other ESC, and turn every
# other control character, C0 and 8-bit C1, into a space.
# (static [regex]::Replace caches its compiled patterns)
function Protect-TerminalText([string]$text) {
  if (-not $text) { return $text }
  [regex]::Replace([regex]::Replace($text, '\x1b(?!\[[0-9;]*m)', ''), '[\x00-\x1A\x1C-\x1F\x7F-\x9F]', ' ')
}
# Make session values plain before layout or painting. An OSC with no end loses only its start: what follows it can be
# the words around a name. (The next U+009D ends the look for its end: a long text full of them took seconds.) Clean a
# name before it goes into a message: a sequence cut short takes the next letters too.
function Get-PlainSessionText([string]$text) {
  $text = [regex]::Replace($text, '(?:\x1b\[|\x9b)[0-?]*[ -/]*[@-~]|(?:\x1b\]|\x9d)[^\x07\x1b\x9c\x9d]*(?:[\x07\x9c]|\x1b\\)|\x1b', '')
  [regex]::Replace($text, '[\x00-\x1F\x7F-\x9F]', ' ')
}
# A line of a page (help, the closed log, a peek) as the lines a window draws it in, $cells wide each. Every page asks here,
# so no line loses its end at the window's edge. What does not fit goes on below, under the line's own text: after its label,
# which two blanks end (help's one-letter source counts as label), or, where that leaves less than half the line or 20 cells,
# at the line's indent. Colors go on. A peek's long value (Peek-Block) goes on under itself, its rail before it, one cell narrower and
# in at most Max lines, the last of them cut with an ellipsis. Returns each line drawn, and which character of the text, its colors
# aside, it starts with (At). A line that cannot be wrapped comes back whole, to be cut when drawn.
function Wrap-Line($line, [int]$cells) {
  $cont = ''; $max = 0; $text = $line
  if ($line -isnot [string]) {
    $text = [string]$line.Text
    if ($line.Max) { $cont = ' ' * 15 + $line.Rail; $max = $line.Max; $cells--; $line = $text }
  }
  try {
    $plain = (Strip-Ansi $text).TrimEnd(' '); $first = Limit-Cells $plain $cells
    if ($cells -lt 1 -or $first.Length -eq $plain.Length) { return @{ Line = $line; At = 0 } }
    $start = [regex]::Match($first, '^( *)(?:[^ ]+(?: [^ ]+)*  +(?:[A-Z]  )?(?=[^ ]))?')
    if (-not $cont) { $cont = ' ' * (Get-CellWidth $start.Value) }
    $least = [math]::Max(20, [math]::Ceiling($cells / 2))
    if ($cells - (Get-CellWidth $cont) -lt $least) { $cont = ' ' * [math]::Max(0, [math]::Min($start.Groups[1].Length, $cells - $least)) }
    $below = $cells - (Get-CellWidth $cont); $off = "$([char]27)[0m"
    $codes = @(); $len = 0   # each color code, and where in the plain text it stands
    foreach ($m in [regex]::Matches($text, '\x1b\[[0-9;]*m')) { $codes += @{ At = $m.Index - $len; Code = $m.Value }; $len += $m.Length }
    $out = [System.Collections.Generic.List[object]]::new(); $i = 0
    while ($i -lt $plain.Length) {
      $rest = $plain.Substring($i); $room = if ($out.Count) { $below } else { $cells }
      $n = Get-LineBreak $rest $room $below
      $cut = $max -and $out.Count -eq $max - 1 -and $n -lt $rest.Length
      if ($cut) { $n = (Limit-Cells $rest ($room - 1)).Length }
      $to = $i + $rest.Substring(0, $n).TrimEnd(' ').Length
      $on = ''; $before = $within = 0   # the colors in force at its start; the length of the codes up to there, and up to its end
      foreach ($c in $codes) {
        if ($c.At -le $i) { $before += $c.Code.Length; $on = if ($c.Code -eq $off) { '' } else { $on + $c.Code } }
        if ($c.At -lt $to) { $within += $c.Code.Length }
      }
      $piece = $(if ($out.Count) { $cont }) + $on + $text.Substring($i + $before, [math]::Max(0, $to + $within - $i - $before)) + $(if ($cut) { [char]0x2026 }) + $(if ($codes.Count) { $off })
      if ($line -isnot [string]) { $l = $line.Clone(); $l.Text = $piece; $piece = $l }
      $out.Add(@{ Line = $piece; At = $i })
      if ($cut) { break }
      $i += $n; while ($i -lt $plain.Length -and $plain[$i] -eq ' ') { $i++ }
    }
    $out.ToArray()
  } catch { @{ Line = $line; At = 0 } }
}
# A line of a job's command (Build-JobPeek), as Wrap-Line returns one: as it is written, every blank of it, cut where the cells end.
function Split-Written([string]$text, [int]$cells) {
  $cells = [math]::Max([math]::Min(16, $cells), $cells - 1); $under = ' ' * [math]::Max(0, [math]::Min(15, $cells - 1))
  $i = 0; $cont = ''
  do {
    $rest = $text.Substring($i); $n = (Limit-Cells $rest ($cells - $cont.Length)).Length
    if (-not $n) {   # one character, wider than what is left of the line
      $n = [Globalization.StringInfo]::GetNextTextElement($rest, 0).Length; $cont = ' ' * [math]::Max(0, $cells - (Get-CellWidth $rest.Substring(0, $n)))
    }
    @{ Line = $cont + $rest.Substring(0, $n); At = $i }
    $i += $n; $cont = $under
  } while ($i -lt $text.Length)
}
# How much of $rest goes on a line of $room cells, when the lines below it have $below: up to a blank, so that a word is cut only
# where it is longer than a line, or alone on this one. A no-break space is not a blank.
function Get-LineBreak([string]$rest, [int]$room, [int]$below) {
  $n = (Limit-Cells $rest $room).Length; $blank = [char]' '   # (a char: searched for as it is, not by language)
  if (-not $n) { return [Globalization.StringInfo]::GetNextTextElement($rest, 0).Length }   # one character, wider than the line
  if ($n -eq $rest.Length -or $rest[$n] -eq $blank) { return $n }
  $at = $rest.LastIndexOf($blank, $n - 1) + 1; $end = $rest.IndexOf($blank, $n); if ($end -lt 0) { $end = $rest.Length }
  $word = $rest.Substring($at, $end - $at)
  if ($rest.Substring(0, $at).Trim($blank) -and (Limit-Cells $word $below).Length -eq $word.Length) { return $at }
  $n
}
# A page's text as a window draws it, $cells wide: its lines, which line of $text each is of, and which character it starts with.
function Wrap-Page([object[]]$text, [int]$cells) {
  $lines = [System.Collections.Generic.List[object]]::new(); $of = [System.Collections.Generic.List[int]]::new(); $at = [System.Collections.Generic.List[int]]::new()
  for ($k = 0; $k -lt $text.Count; $k++) {
    foreach ($l in $(if ($text[$k].Written) { Split-Written $text[$k].Text $cells } else { Wrap-Line $text[$k] $cells })) { $lines.Add($l.Line); $of.Add($k); $at.Add($l.At) }
  }
  @{ Lines = $lines; Of = $of; At = $at }
}
# The same text at another width (two pages of it, from Wrap-Page): which line of $now has the character that line $line of $was starts
# with, so that a reader stays where they were.
function Find-SameText($was, [int]$line, $now) {
  $k = $was.Of[$line]; $c = $was.At[$line]
  # where one of the two has THINKING within the line above it (Fit-Peek)
  if (($f = $was.Fold) -and -not $now.Fold -and $k -eq $f.Of -and $c -ge $f.At) { $c -= $f.Length; if ($c -lt $f.At) { $k++; $c = 0 } }
  if (($f = $now.Fold) -and -not $was.Fold) { if ($k -eq $f.Of + 1) { $k--; $c = $f.At + 1 } elseif ($k -eq $f.Of -and $c -ge $f.At) { $c += $f.Length } }
  $to = $now.Of.IndexOf($k); while ($to + 1 -lt $now.Of.Count -and $now.Of[$to + 1] -eq $k -and $now.At[$to + 1] -le $c) { $to++ }
  $to
}
# Move the cursor, never past the console buffer's last row. The window can shrink between reading its
# size and moving the cursor (a resize while a frame is drawn): SetCursorPosition would then throw ("must
# be less than the console's buffer size", seen on Windows) and stop ctop. The next frame sees the new size and
# redraws.
function Get-ConsoleBufferHeight { try { [Console]::BufferHeight } catch { 0 } }
function Get-CursorTarget([int]$x, [int]$y) {
  $bh = Get-ConsoleBufferHeight
  if ($bh -gt 0 -and $y -ge $bh) { $y = $bh - 1 }
  return @([math]::Max(0, $x), [math]::Max(0, $y))
}
function Set-ConsoleCursor([int]$x, [int]$y) {
  $t = Get-CursorTarget $x $y
  try { [Console]::SetCursorPosition($t[0], $t[1]) } catch { }
}
# The bottom line, painted, $cells wide: on a background of its own (Palette.bar), which each ESC[0m in its text comes back to.
# Its keys come bold and get their color here: a worker may not have heard yet which theme the terminal has.
function Format-Footer([string]$footer, [int]$cells) {
  $f = Protect-TerminalText $footer
  if (-not $script:Color) { $f = Strip-Ansi $f }
  if ((Get-CellWidth (Strip-Ansi $f)) -gt $cells) { $f = if ($script:Color) { Truncate-Ansi $f $cells } else { Limit-Cells $f $cells } }
  $f += ' ' * ($cells - (Get-CellWidth (Strip-Ansi $f)))
  if (-not $script:Color) { return $f }
  $bar = $script:Palette.bar; $off = $script:Palette.off
  return $bar + $f.Replace($off, $off + $bar).Replace($script:Palette.bold, $script:Palette.white) + $off
}
# One line of a frame, painted, $cells wide: a string, or @{ Text; Fg; Bg; Inverse; Select }. Without color, its plain text.
function Format-Line($item, [int]$cells) {
  $E = [char]27
  $text = Protect-TerminalText $(if ($item -is [string]) { $item } else { [string]$item.Text })
  $styled = ($item -isnot [string]) -and ($item.Inverse -or $item.Select -or $item.Fg -or $item.Bg)
  # the selected row keeps its cell colors (tinted background); inverse/dim styles replace them
  if (-not $script:Color -or ($styled -and -not $item.Select)) { $text = Strip-Ansi $text }
  $vis = Get-CellWidth (Strip-Ansi $text)
  if ($vis -gt $cells) {
    $text = if ($script:Color) { Truncate-Ansi $text $cells } else { Limit-Cells $text $cells }
    $vis = Get-CellWidth (Strip-Ansi $text)   # a wide character that did not fit leaves a cell short
  }
  $text += ' ' * ($cells - $vis)
  if (-not $styled -or -not $script:Color) { return $text }
  # one path for all styling: VT escapes (mixing the Console color API with VT codes
  # leaves stale attributes on Windows)
  $pre = ''
  if ($item.Inverse) { $pre += "$E[7m" }
  if ($item.Select) {
    $pre += "$E[${SelectBg}m"
    # every cell reset (ESC[0m) would drop the background: re-apply it after each one
    $text = $text -replace '\x1b\[0m', "$E[0m$E[${SelectBg}m"
  }
  if ($item.Fg -eq 'DarkGray') { $pre += $script:Palette.dim } elseif ($item.Fg -eq 'DarkCyan') { $pre += $script:Palette.cyan } elseif ($item.Fg) { $pre += "$E[3$([array]::IndexOf(@('Black','DarkRed','DarkGreen','DarkYellow','DarkBlue','DarkMagenta','DarkCyan','Gray'), [string]$item.Fg))m" }
  return $pre + $text + "$E[0m"
}
function Write-Frame([object[]]$lines, [string]$Footer = '') {
  $w = (Get-WindowWidth)
  $h = (Get-WindowHeight)
  $fg0 = [Console]::ForegroundColor; $bg0 = [Console]::BackgroundColor
  [Console]::SetCursorPosition(0, 0)
  $n = 0
  foreach ($item in $lines) {
    if ($n -ge $h - 1) { break }
    $text = Format-Line $item ($w - 1)
    if ($script:Color -or $item -is [string]) { [Console]::Write($text) }
    else {
      if ($item.Inverse -or $item.Select) { [Console]::ForegroundColor = $bg0; [Console]::BackgroundColor = $fg0 }
      if ($item.Fg) { [Console]::ForegroundColor = $item.Fg }
      if ($item.Bg) { [Console]::BackgroundColor = $item.Bg }
      [Console]::Write($text)
      [Console]::ForegroundColor = $fg0; [Console]::BackgroundColor = $bg0
    }
    if ($n -lt $h - 2) { [Console]::Write("`n") }
    $n++
  }
  $blank = ' ' * ($w - 1)
  # cursor is at the start of the line after the last written one: blank it, then move down
  while ($n -lt $h - 1) { [Console]::Write($blank); if ($n -lt $h - 2) { [Console]::Write("`n") }; $n++ }
  # footer on the last row; stop one column short so the terminal doesn't scroll
  Set-ConsoleCursor 0 ($h - 1)
  $f = Format-Footer $Footer ($w - 1)
  if ($script:Color) { [Console]::Write($f) }
  else { [Console]::ForegroundColor = 'DarkGray'; [Console]::Write($f); [Console]::ForegroundColor = $fg0 }
  [Console]::SetCursorPosition(0, 0)
}

# Fixed-width instrument cell: "label value" padded to $width, so values can change
# length without the strip shifting.
function Cell([string]$label, [string]$value, [int]$width) {
  ("$label $value").PadRight($width)
}

# Normalize a path for comparison and lookup. A session launched from Git Bash / MSYS stamps
# its cwd as /c/dev/src/x (Cygwin: /cygdrive/c/dev/src/x); on Windows that is C:\dev\src\x.
function Normalize-Path([string]$p) {
  if (-not $p) { return '' }
  if ($IsWindows -or $env:OS -eq 'Windows_NT') {
    if ($p -match '^/cygdrive/([a-zA-Z])(/.*)?$') { $p = $Matches[1].ToUpper() + ':' + $Matches[2] }
    elseif ($p -match '^/([a-zA-Z])(/.*)?$')     { $p = $Matches[1].ToUpper() + ':' + $Matches[2] }
    $p = $p.Replace('/', [string][char]92)
    if ($p -match '^[a-zA-Z]:$') { $p += [char]92 }
  }
  return $p.TrimEnd([char]92, [char]47)
}

# Transcript index: one scan of projects/*/*.jsonl per roster poll, newest file per session
# id. A session that enters a git worktree is re-recorded under a different project dir
# (docs: "the transcript follows"), so we must NOT pin a path once found — always take the
# most recently written match.
function Update-TranscriptIndex {
  $idx = @{}
  foreach ($d in $(try { [IO.DirectoryInfo]::new($ProjectsDir).GetDirectories() } catch {})) {
    foreach ($f in $(try { $d.GetFiles('*.jsonl') } catch {})) {
      $cur = $idx[$f.BaseName]
      if (-not $cur -or $f.LastWriteTimeUtc -gt $cur.LastWriteTimeUtc) { $idx[$f.BaseName] = $f }
    }
  }
  $script:TranscriptIndex = $idx
}

function Find-Transcript([string]$sessionId) {
  if (-not $sessionId) { return $null }
  $f = if ($script:TranscriptIndex) { $script:TranscriptIndex[$sessionId] }
  if ($f) { $f.Refresh(); if ($f.Exists) { return $f } }
  return $null
}
# How much of a session's transcript is still to be read, in bytes.
function Get-UnreadLength([string]$sessionId) { $f = Find-Transcript $sessionId; if ($f) { $f.Length - [long]$script:ScanCache[$sessionId].Offset } else { 0 } }

# Session titles, in the order the VS Code picker uses (verified against real transcripts):
#   custom-title (rename) > ai-title (generated) > summary record > first SendMessage summary
#   (peer sessions that only ever talked to another session) > first human prompt.
# Both title records live in the session's own transcript; the incremental scanner captures them.
# A sessions-index.json next to the transcripts is honored if present (not seen on Windows).
$script:IndexCache = [hashtable]::new([StringComparer]::Ordinal)    # dir -> @{ Write; Map } (by path: Linux tells App from app)
function Get-SessionTitle([string]$sessionId, [System.IO.FileInfo]$file) {
  if ($file) {
    $ip = Join-Path $file.DirectoryName 'sessions-index.json'
    if (Test-Path -LiteralPath $ip) {
      $fi = Get-Item -LiteralPath $ip
      $c = $script:IndexCache[$ip]
      if (-not $c -or $c.Write -ne $fi.LastWriteTimeUtc) {
        $map = @{}
        try {
          $j = Read-SharedText $ip | ConvertFrom-Json
          $entries = if ($j -is [array]) { $j } elseif ($j.sessions) { $j.sessions } elseif ($j.entries) { $j.entries } else { @($j) }
          foreach ($e in $entries) {
            $id = $e.sessionId; if (-not $id) { $id = $e.id }
            if (-not $id) { continue }
            $t = $null
            foreach ($k in 'title','summary','displayName','customTitle','firstPrompt') { if ($e.$k) { $t = [string]$e.$k; break } }
            if ($t) { $map[[string]$id] = $t }
          }
        } catch {}
        $c = @{ Write = $fi.LastWriteTimeUtc; Map = $map }
        $script:IndexCache[$ip] = $c
      }
      if ($c.Map[$sessionId]) { return $c.Map[$sessionId] }
    }
  }
  $sc = $script:ScanCache[$sessionId]
  if ($sc) {
    if ($sc.Title)   { return $sc.Title }     # custom-title: a rename — the picker prefers it (verified 2026-09-11)
    if ($sc.AiTitle) { return $sc.AiTitle }   # ai-title: generated, rewritten every turn
    if ($sc.Summary)    { return $sc.Summary }
    if ($sc.MsgSummary) { return $sc.MsgSummary }   # subject of its FIRST SendMessage — what the picker shows for peer sessions
    if ($sc.First)      { return $sc.First }
  }
  return ''
}

# Which agent spawned this one? The meta's toolUseId is the id of the Agent tool call that
# launched it; that id occurs in the spawner's transcript. Search the sibling agent files
# (depth >= 2 only); no hit means the session itself is the spawner. Cached per agent file.
$script:SpawnerCache = @{}
$script:SidecarCache = @{}   # @{ At; Dirs }: session id -> its folders in the project dirs, as of a roster (Get-AgentDirs)
function Get-Spawner([System.IO.FileInfo]$sf, $meta, [object[]]$siblings) {
  $k = $sf.FullName
  if ($script:SpawnerCache.ContainsKey($k)) { return $script:SpawnerCache[$k] }
  $result = $null
  # Claude Code stamps parentAgentId on nested agents (verified 2026-09-18): use it directly
  if ($meta -and $meta.parentAgentId) {
    $hit = $siblings | Where-Object { $_.BaseName -eq ('agent-' + $meta.parentAgentId) } | Select-Object -First 1
    if ($hit) { $script:SpawnerCache[$k] = 'sub:' + $hit.FullName; return $script:SpawnerCache[$k] }
  }
  if ($meta -and $meta.toolUseId -and [int]$meta.spawnDepth -ge 2) {   # fallback: find the Agent call by id
    foreach ($o in $siblings) {
      if ($o.FullName -ceq $k) { continue }
      if (Test-SharedContains $o.FullName ('"id":"' + $meta.toolUseId + '"')) { $result = 'sub:' + $o.FullName; break }
    }
  }
  if ($meta) { $script:SpawnerCache[$k] = $result }   # no meta yet = undecided, ask again next time
  return $result
}

# Subagent transcripts live in a sidecar dir beside the parent transcript:
#   <project>/<sessionId>/subagents/agent-<hex>.jsonl
# (third-party parser consensus, not official docs). Returns the files to list (Test-SubagentListed).
$script:AgentFiles = @{}   # sessionId -> @{ All; Marked; Open; Settled; Left }: its agent-*.jsonl, as Get-AgentFiles, Split-AgentFiles and Get-AgentCost leave them
# The folders that hold a session's subagents. They can sit under a different project dir than its transcript when the
# session changed working directory (Claude Code files by cwd), so every project dir is looked at: once for all
# sessions, and again only when a roster has landed (every -RosterInterval s).
function Get-AgentDirs([string]$sessionId) {
  if (-not $script:SidecarCache.Dirs -or $script:SidecarCache.At -ne $script:RosterAt) {
    $of = [hashtable]::new($(if ($IsWindows -or $env:OS -eq 'Windows_NT') { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }))   # session id -> its folders
    foreach ($p in $(try { [IO.Directory]::GetDirectories($ProjectsDir) } catch {})) {
      foreach ($d in $(try { [IO.Directory]::GetDirectories($p) } catch {})) { $id = [IO.Path]::GetFileName($d); $of[$id] = @($of[$id]) + $d }
    }
    $script:SidecarCache = @{ At = $script:RosterAt; Dirs = $of }
  }
  foreach ($d in $script:SidecarCache.Dirs[$sessionId]) { if ($d) { $a = [IO.Path]::Combine($d, 'subagents'); if ([IO.Directory]::Exists($a)) { $a } } }
}
# Every agent transcript of a session, listed or not (recorded in AgentFiles, for the tree's Σ cost). Marked: when the
# marks of each were written (its path -> UTC), which the same listing of the folder tells.
function Get-AgentFiles([System.IO.FileInfo]$parent, [string]$sessionId) {
  if (-not $sessionId -and $parent) { $sessionId = $parent.BaseName }
  if (-not $sessionId) { return ,@() }
  $found = [Collections.Generic.List[IO.FileInfo]]::new(); $names = [Collections.Generic.List[string]]::new(); $marked = @{}
  foreach ($dir in Get-AgentDirs $sessionId) {
    # (Get-ChildItem takes ten times as long. It leaves out a folder that cannot be read, or goes meanwhile, and goes on. And it sorts by name)
    $files = try { ([IO.DirectoryInfo]$dir).GetFiles('agent-*.json*', 'AllDirectories') } catch { Get-ChildItem -LiteralPath $dir -Filter 'agent-*.json*' -File -Recurse -ErrorAction SilentlyContinue }
    foreach ($f in $files) {
      if ($f.Extension -eq '.jsonl') { $found.Add($f); $names.Add($f.FullName) } elseif ($f.Name -like '*.meta.json') { $marked[($f.FullName -replace '\.meta\.json$', '.jsonl')] = $f.LastWriteTimeUtc }
    }
  }
  $found = $found.ToArray(); [array]::Sort($names.ToArray(), $found, [StringComparer]::OrdinalIgnoreCase)
  $script:AgentFiles[$sessionId] = @{ All = $found; Marked = $marked; Open = $null; Settled = 0.0; Left = 0 }
  return ,$found
}
# A session can have run hundreds of agents, and nearly all have ended and are past the keep window: they are no rows,
# and only their cost counts. Such a one is settled: its scan holds what it was when all of it was read and Claude Code
# had marked it finished (Done, a Get-AgentPrint), and it is not looked into again while its transcript and its marks
# are still those. Of the files Get-AgentFiles found last, this leaves what the settled ones cost, and the others
# (Open), to be looked into: once for each finding, by whoever asks first.
function Split-AgentFiles([string]$sessionId, [datetime]$now = (Get-Date)) {
  $a = $script:AgentFiles[$sessionId]
  if (-not $a -or $null -ne $a.Open) { return $a }
  $used = $now.ToUniversalTime().Ticks; $cut = Get-KeepCut $now $script:KeepMin
  $a.Open = @(foreach ($f in $a.All) {
    $st = $script:ScanCache['sub:' + $f.FullName]
    if ($st.Done -and $f.LastWriteTimeUtc -lt $cut -and $st.Path -ceq $f.FullName -and $a.Marked[$f.FullName] -and $st.Done -ceq (Get-AgentPrint $f $a.Marked[$f.FullName])) { $a.Settled += [double]$st.Cost; $st.Used = $used }
    else { $f }
  })
  return $a
}
# What a settled agent rests on: its transcript, its marks file by its write time ($marked), and the reader of its scan.
function Get-AgentPrint([System.IO.FileInfo]$sf, [datetime]$marked) { "$($sf.Length)|$($sf.LastWriteTimeUtc.Ticks)|$($marked.Ticks)|$(Get-EntryReader)" }
# What every agent a session ever ran has cost, listed or aged out, of the files Get-AgentFiles found last (each
# file's scan is cached and incremental, so an unchanged agent costs one length check).
# While ctop starts ($first: the frame's time for files never read before), those wait until every session is read, and
# then until a frame has time for them, one at least. Left: how many still wait, and the sum is without them.
function Get-AgentCost([string]$sessionId, [Diagnostics.Stopwatch]$first = $null) {
  $a = Split-AgentFiles $sessionId; $sum = [double]$a.Settled; $a.Left = 0
  foreach ($af in $a.Open) {
    $key = 'sub:' + $af.FullName; $new = $first -and -not $script:ScanCache.ContainsKey($key)
    if ($new) {
      if ((Test-LiveOnly) -or ($first.ElapsedTicks -and $first.ElapsedMilliseconds -ge $script:LiveBuildMs)) { $a.Left++; continue }
      $first.Start()
    }
    $st = Update-Scan $af $key; $sum += [double]$st.Cost
    if ($new) { $first.Stop() }
    $mp = Get-MetaPath $af   # (of the marks that Find-Subagents has read: none is opened for this)
    if ($st.Offset -eq $af.Length -and (Test-Finished $af $script:MetaCache[$mp])) { $st.Done = Get-AgentPrint $af $script:MetaWrite[$mp] }
  }
  return [math]::Round($sum, 9)   # the settled ones are added first: another order can move half a cent's last digit
}
# Length and write time of each agent file found for a session: part of a gone row's cache key, so its
# tree cost follows a subagent that carries on after the session left. One stat per known file; a new
# agent file of a gone session is found when its own transcript changes, or at the next start.
function Get-AgentSig([string]$sessionId) {
  $sig = [Text.StringBuilder]::new()
  foreach ($f in $script:AgentFiles[$sessionId].All) {
    $f.Refresh()
    if ($f.Exists) { [void]$sig.Append($f.Length).Append('.').Append($f.LastWriteTimeUtc.Ticks).Append(',') } else { [void]$sig.Append('-,') }
  }
  $sig.ToString()
}
# What a gone row was built from: its transcript (which file, compared case-sensitively: on Linux a.jsonl
# and A.jsonl are two files; its size and write time), how it left, and its agent files (Get-AgentSig).
function Get-GoneKey($gf, $e, [string]$sessionId) {
  "$(if ($gf) { "$($gf.FullName)|$($gf.Length)|$($gf.LastWriteTimeUtc.Ticks)" })|$($e.Cleared)|$($e.Successor)|$($e.GoneAt.Ticks)|$(Get-AgentSig $sessionId)"
}
# The agent transcripts of a session that are listed as rows; those in $named (as 'sub:<file>') are, however old.
function Find-Subagents([System.IO.FileInfo]$parent, [string]$sessionId, [string[]]$named = @()) {
  if (-not $sessionId -and $parent) { $sessionId = $parent.BaseName }
  if (-not $sessionId) { return @() }
  $now = Get-Date
  $null = Get-AgentFiles $parent $sessionId
  # Which agents are listed: Test-SubagentListed. No settled one is. Of the others, one inside the keep window needs no
  # transcript read; outside it only a live (working / thinking) agent can still be listed, and one Claude Code marked
  # finished is not live: its state is read only without that mark. (A session can have run hundreds: reading the end
  # of each was over half of a start.)
  $a = Split-AgentFiles $sessionId $now
  $found = @(foreach ($f in $a.All) { if ($named -ccontains "sub:$($f.FullName)") { $f } }) + @($a.Open | Where-Object {
    if ($named -ccontains "sub:$($_.FullName)") { return $false }
    if (Test-KeepWindow $_.LastWriteTime $now $script:KeepMin) { return $true }
    if (Test-Finished $_ (Get-SubagentMeta $_)) { return $false }
    Test-SubagentListed -LastWrite $_.LastWriteTime -Now $now -KeepMinutes $script:KeepMin -State (Get-LastAction $_ ('sub:' + $_.FullName)).State -Finished $false
  })
  return ,$found
}

# The subagents of a claude -p run that saves no transcript: they write none either, but Claude Code writes their
# .meta.json. Each is the FileInfo of the transcript it does not have. A stopped one is listed as others are. The
# folders are those Get-AgentFiles found.
function Get-RunAgents([string]$sessionId) {
  foreach ($dir in Get-AgentDirs $sessionId) {
    foreach ($m in @(Get-ChildItem -Path $dir -Filter 'agent-*.meta.json' -File -Recurse -ErrorAction SilentlyContinue)) {
      $f = [IO.FileInfo]::new(($m.FullName -replace '\.meta\.json$', '.jsonl'))
      if (-not $f.Exists -and (-not (Get-SubagentMeta $f).finished -or (Test-KeepWindow $m.LastWriteTime (Get-Date) $script:KeepMin))) { $f }
    }
  }
}

# ---- pricing (USD per million tokens) --------------------------------------------
# Source: platform.claude.com/docs/en/about-claude/pricing, read 2026-12-24, every row (Haiku 3.5's, since dropped
# from that page, on 2026-10-20). The -fast rows: that page's fast mode prices ($16/$80 Fable / Mythos 5.2, $8/$40
# Opus 5.6 and 5.5, $10/$50 Opus 5), with its cache multipliers on top, as it says they stack (writes 1.25x and 2x;
# reads 0.025x on 5.2, 0.05x on Opus 5.6 and 5.5). Microsoft Foundry has them as deployments of their own
# (claude-opus-5-5-fast). Elsewhere fast mode is speed: "fast" on the standard id: such a call is priced as <id>-fast
# (Get-Price), so the -fast rows price it too (a dated id's date comes before -fast); the opus-5 / opus-4-8 one is there for that alone ($10/$50; Opus 4.8's
# fast mode ended on 2026-11-30, and older transcripts can hold such calls). US-only inference and the Batch API
# multiply a call's price (Get-PriceFactor). List price —
# the same basis Claude Code's own /usage figures use; does not reflect subscription plans
# or contracted rates. For a session billed to an API key, list price is roughly the real charge.
# Order matters: first regex match wins. MaxPrompt: the row applies only to requests whose prompt
# (input + cache reads + cache writes) is at most that many tokens (Haiku 5.5 is tiered at 100k).
# Bump PriceVer whenever this table changes: cached cost totals from an older table are recomputed.
$script:PriceVer = 7   # the price table's version: raise it with any change to the table
$script:PriceFrom = 'the built-in table, read 2026-12-24 (-PricingFile for your own)'   # the date in both tables' Source lines; peek and help show it
# ScanVer: the version of what a scan extracts. Raise it whenever that changes: cached scan state saved under
# another version is redone once. So the first start after that reads every transcript from its beginning (24 Dec 2026, 1.8 GB: 21 s till
# ten sessions had their details, 5 s from saved scans): raise it once for several changes.
$script:ScanVer = 22
$script:Pricing = @(
  @{ Match = '(fable|mythos)-5-2(-\d{8})?-fast'; In = 16; W5 = 20; W1h = 32; Read = 0.4; Out = 80 }   # fast mode: Foundry's id, and speed: "fast" on the standard id
  @{ Match = '(fable|mythos)-5-2\b'; In = 8;   W5 = 10;    W1h = 16;  Read = 0.2;  Out = 40 }
  @{ Match = 'fable-5-1|mythos-5-1'; In = 10;  W5 = 12.5;  W1h = 20;  Read = 0.25; Out = 50 }
  @{ Match = 'fable-5|mythos-5';     In = 10;  W5 = 12.5;  W1h = 20;  Read = 1;    Out = 50 }
  @{ Match = 'opus-5-[56](-\d{8})?-fast'; In = 8;   W5 = 10;    W1h = 16;  Read = 0.4;  Out = 40 }   # fast mode: the same two
  @{ Match = 'opus-5-[56]';          In = 4;   W5 = 5;     W1h = 8;   Read = 0.2;  Out = 20 }
  @{ Match = 'opus-4-1|opus-4-2025|opus-4$'; In = 15; W5 = 18.75; W1h = 30; Read = 1.5; Out = 75 }
  @{ Match = 'opus-(5|4-8)(-\d{8})?-fast'; In = 10;  W5 = 12.5;  W1h = 20;  Read = 1;    Out = 50 }   # fast mode: speed: "fast" on Opus 5, and on Opus 4.8 before 2026-11-30
  @{ Match = 'opus-';                In = 5;   W5 = 6.25;  W1h = 10;  Read = 0.5;  Out = 25 }   # Opus 5, 4.5-4.8
  @{ Match = 'sonnet-5-[56]';        In = 2;   W5 = 2.5;   W1h = 4;   Read = 0.1;  Out = 10 }
  @{ Match = 'sonnet-5';             In = 2;   W5 = 2.5;   W1h = 4;   Read = 0.2;  Out = 10 }
  @{ Match = 'sonnet-';              In = 3;   W5 = 3.75;  W1h = 6;   Read = 0.3;  Out = 15 }
  @{ Match = 'haiku-5-5'; MaxPrompt = 100000; In = 0.1; W5 = 0.125; W1h = 0.2; Read = 0.01; Out = 0.5 }
  @{ Match = 'haiku-5-5';            In = 0.5; W5 = 0.625; W1h = 1;   Read = 0.05; Out = 2.5 }
  @{ Match = 'haiku-3-5';            In = 0.8; W5 = 1;     W1h = 1.6; Read = 0.08; Out = 4 }
  @{ Match = 'haiku-';               In = 1;   W5 = 1.25;  W1h = 2;   Read = 0.1;  Out = 5 }
)
# OpenAI's models, for Copilot CLI's calls alone: which counts of a chat on one of them take in the cached tokens is not established.
# Source: developers.openai.com/api/docs/pricing, read 2026-12-24, standard rates. A prompt of more than 272,000 tokens, cached ones
# included, has the higher rates for the whole call. W5 is the 30-minute cache write, what a request gets that asks for no other, and
# W1h the 12-hour one (the CLI's log gives a lifetime for Claude's calls only). No cost from this table is saved: PriceVer is not its.
$script:OpenAIPricing = @(
  @{ Match = '^gpt-6\.3-astra(-\d{4}-\d\d-\d\d)?$';  MaxPrompt = 272000;  In = 8;    W5 = 10;     W1h = 20;    Read = 0.4;   Out = 40 }
  @{ Match = '^gpt-6\.3-astra(-\d{4}-\d\d-\d\d)?$';                       In = 16;   W5 = 20;     W1h = 40;    Read = 0.8;   Out = 60 }
  @{ Match = '^gpt-6\.2-astra(-\d{4}-\d\d-\d\d)?$';  MaxPrompt = 272000;  In = 8;    W5 = 10;     W1h = 20;    Read = 0.4;   Out = 40 }
  @{ Match = '^gpt-6\.2-astra(-\d{4}-\d\d-\d\d)?$';                       In = 16;   W5 = 20;     W1h = 40;    Read = 0.8;   Out = 60 }
  @{ Match = '^gpt-6-astra(-\d{4}-\d\d-\d\d)?$';     MaxPrompt = 272000;  In = 10;   W5 = 12.5;   W1h = 25;    Read = 1;     Out = 50 }
  @{ Match = '^gpt-6-astra(-\d{4}-\d\d-\d\d)?$';                          In = 20;   W5 = 25;     W1h = 50;    Read = 2;     Out = 75 }
  @{ Match = '^gpt-6\.2-sol(-\d{4}-\d\d-\d\d)?$';    MaxPrompt = 272000;  In = 2;    W5 = 2.5;    W1h = 5;     Read = 0.1;   Out = 10 }
  @{ Match = '^gpt-6\.2-sol(-\d{4}-\d\d-\d\d)?$';                         In = 4;    W5 = 5;      W1h = 10;    Read = 0.2;   Out = 15 }
  @{ Match = '^gpt-6\.1-sol(-\d{4}-\d\d-\d\d)?$';    MaxPrompt = 272000;  In = 2;    W5 = 2.5;    W1h = 5;     Read = 0.1;   Out = 10 }
  @{ Match = '^gpt-6\.1-sol(-\d{4}-\d\d-\d\d)?$';                         In = 4;    W5 = 5;      W1h = 10;    Read = 0.2;   Out = 15 }
  @{ Match = '^gpt-6-sol(-\d{4}-\d\d-\d\d)?$';       MaxPrompt = 272000;  In = 2;    W5 = 2.5;    W1h = 5;     Read = 0.2;   Out = 10 }
  @{ Match = '^gpt-6-sol(-\d{4}-\d\d-\d\d)?$';                            In = 4;    W5 = 5;      W1h = 10;    Read = 0.4;   Out = 15 }
  @{ Match = '^gpt-6\.1-terra(-\d{4}-\d\d-\d\d)?$';  MaxPrompt = 272000;  In = 1;    W5 = 1.25;   W1h = 2.5;   Read = 0.05;  Out = 5 }
  @{ Match = '^gpt-6\.1-terra(-\d{4}-\d\d-\d\d)?$';                       In = 2;    W5 = 2.5;    W1h = 5;     Read = 0.1;   Out = 7.5 }
  @{ Match = '^gpt-6-luna(-\d{4}-\d\d-\d\d)?$';      MaxPrompt = 272000;  In = 0.1;  W5 = 0.125;  W1h = 0.25;  Read = 0.01;  Out = 0.5 }
  @{ Match = '^gpt-6-luna(-\d{4}-\d\d-\d\d)?$';                           In = 0.2;  W5 = 0.25;   W1h = 0.5;   Read = 0.02;  Out = 0.75 }
)
# -PricingFile: your own table in place of both above. A JSON array, in match order, of
#   { "Match": "<regex on the model id>", "In": n, "W5": n, "W1h": n, "Read": n, "Out": n, "MaxPrompt": n? }
# in dollars per million tokens (W5 / W1h: 5-minute / 1-hour cache writes; Read: cache reads). Every rate
# is required (a missing one would price at $0 without a word). Cached costs are versioned by the file's
# content, so editing it recomputes them.
# A Claude Code call at fast speed (its usage's "speed" is "fast") is looked up as <id>-fast (claude-opus-5-5-fast):
# if the first row that fits that is a fast rule, one that does not fit the plain id as well, it prices the call;
# otherwise the id's own row does. So a fast rule goes above any broader rule that fits both ids. US-only inference (1.1x) and the Batch API
# (half) multiply whichever row prices the call.
# Claude Code uses the transcript's id (claude-opus-5-5). Copilot chats and Copilot CLI drop the vendor
# prefix and keep claude- (copilot/claude-opus-5-5 -> claude-opus-5-5). Cline uses its recorded cost.
function Import-PricingFile([string]$path) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "pricing file not found: $path" }
  $raw = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $path).ProviderPath)
  try { $data = ConvertFrom-Json -InputObject $raw -ErrorAction Stop } catch { throw "pricing file is not JSON: $path" }
  if ($raw.TrimStart() -notmatch '^\[') { throw 'pricing file must hold a JSON array of rates' }
  $items = @(foreach ($x in $data) { $x })
  if (-not $items.Count) { throw 'pricing file has no rates' }
  $table = @(for ($i = 0; $i -lt $items.Count; $i++) {
    $x = $items[$i]; $n = $i + 1
    if (-not ($x.Match -is [string]) -or -not $x.Match) { throw "pricing file entry ${n}: Match must be a regex" }
    try { $null = [regex]::new($x.Match) } catch { throw "pricing file entry ${n}: Match is not a valid regex ($($x.Match))" }
    $row = @{ Match = $x.Match }
    foreach ($k in 'In', 'W5', 'W1h', 'Read', 'Out') {
      $v = $x.$k
      if ($null -eq $v -or -not ($v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal]) -or [double]$v -lt 0 -or [double]::IsInfinity([double]$v) -or [double]::IsNaN([double]$v)) {
        throw "pricing file entry ${n}: $k must be a number of dollars per million tokens, 0 or more"
      }
      $row[$k] = [double]$v
    }
    if ($x.PSObject.Properties.Name -contains 'MaxPrompt') {
      if (-not ($x.MaxPrompt -is [int] -or $x.MaxPrompt -is [long]) -or [long]$x.MaxPrompt -le 0) { throw "pricing file entry ${n}: MaxPrompt must be a whole number of tokens above 0" }
      $row.MaxPrompt = [long]$x.MaxPrompt
    }
    $row
  })
  $bytes = [Text.Encoding]::UTF8.GetBytes($raw)   # hashed as Get-BytesHash does it, where a FIPS policy refuses SHA256.Create()
  $hash = -join ([Convert]::FromBase64String((Get-BytesHash $bytes $bytes.Length)) | ForEach-Object { $_.ToString('x2') })
  return @{ Table = $table; Ver = 'file-' + $hash.Substring(0, 16) }
}
function Get-CopilotPricingModel([string]$id) { ($id.Trim() -split '/')[-1] }
# How a call is billed, from three members of its usage (pricing page and fast mode page, read 2026-11-30). Each
# is read exactly: "fast", "us", "batch"; any other value, or none, is the standard price.
# The row a call is priced by: the first whose Match fits the model id and whose MaxPrompt, if any, the prompt
# is within. A call at fast speed ($speed 'fast', its usage's "speed") is looked up as <id>-fast, the id Microsoft
# Foundry gives its fast mode deployments, so one row prices both: the first such row for that prices the call
# when it is a fast rule, one the id itself does not match. Else the id's own row does: a model with no fast
# rate, a -PricingFile with no fast rule, none for a prompt this long, or one below a broader rule that fits
# both ids (first match wins, as everywhere in the table), an id that is a fast one already. The cache multipliers are
# in the row.
function Get-Price([string]$model, [long]$prompt = 0, [string]$speed = '', $table = $script:Pricing) {
  if ($speed -ceq 'fast' -and $model -and $model -notmatch '-fast$') {
    foreach ($p in (Get-PriceRows "$model-fast" $table)) {
      if (-not $p.MaxPrompt -or $prompt -le $p.MaxPrompt) { if ($model -notmatch $p.Match) { return $p }; break }
    }
  }
  foreach ($p in (Get-PriceRows $model $table)) { if (-not $p.MaxPrompt -or $prompt -le $p.MaxPrompt) { return $p } }
  return $null
}
# The table's rows that fit a model id, in order. Looked up once for each id till the other table is asked: a transcript has thousands of calls on
# the same few.
$script:PriceRows = $null
function Get-PriceRows([string]$model, $table) {
  if (-not $script:PriceRows -or -not [object]::ReferenceEquals($script:PriceRows.Of, $table)) { $script:PriceRows = @{ Of = $table; Rows = [hashtable]::new([StringComparer]::Ordinal) } }
  $r = $script:PriceRows.Rows[$model]
  if ($null -eq $r) { $r = $script:PriceRows.Rows[$model] = @(foreach ($p in $table) { if ($model -match $p.Match) { $p } }) }
  return ,$r
}
# What multiplies a call's price: 1.1 for US-only inference ("inference_geo":"us": every kind of token, on fast
# mode too), 0.5 for the Batch API ("service_tier":"batch": the cache multipliers stack with it). Fast mode is not
# offered with the Batch API; a call recording both would get both.
function Get-PriceFactor([string]$geo, [string]$tier) {
  $k = 1.0
  if ($geo -ceq 'us') { $k *= 1.1 }
  if ($tier -ceq 'batch') { $k *= 0.5 }
  $k
}

# ---- incremental transcript scanner ------------------------------------------------
# Reads only bytes appended since the last scan, so a large busy transcript costs one
# small read per tick, never a full-file grep. Each line is one entry, read as JSON.parse reads it:
#   user entry without a tool_result block -> the turn's start (TurnStart), and a turn when the user sent it (TURNS)
#   the first user entry                   -> when it began (Began): a subagent's start, a session's first run
#   a prompt queued while Claude works     -> a turn (TURNS), of the same TurnStart (an attachment entry)
#   tool_use blocks of an assistant entry  -> TOOLS
#   assistant entry with usage             -> tokens + cost, deduped on message id (Claude Code writes
#                                             one line per content block, each repeating the usage)
# A transcript line is one entry, a JSON object. Its own fields are the members of that object, of its message,
# of that message's usage, and so on; a tool's input is a value inside the message, an object that can hold
# anything ("type":"user", "isSidechain":true, a "usage" or a "compact_boundary" of its own).
# So a field is read only where it is, and as JSON.parse reads it: keys and strings
# with their escapes decoded, numbers by value (3.0 and 3e0 are 3), a key written twice from its last occurrence,
# a container written twice (a message, a usage, a content) the last one, whole. A line that is not exactly one
# JSON object, all of it valid JSON (cut short, two objects, a trailing comma, a bad escape...), gives nothing.
# CtopJson does this in C#, in one pass over the line: matching the line with a regex and looking for each
# content block's fields from the start of the line again takes 17.9 s for 10,000 blocks.
function Get-JsonSrc {
@'
using System; using System.Collections.Generic; using System.Globalization; using System.Numerics; using System.Text;
namespace CtopJson {
  // One element of a message's content array that is an object.
  public sealed class Block {
    public string Type;           // its "type", when a string
    public string Name;           // its "name", when a string
    public string Id = "";
    public string InputSummary;   // its "input"'s "summary", when the input is an object and the summary a string
    public string InputCommand;   // and its "command"
  }
  // What Update-Scan reads from a transcript line. A string field is null when absent or not a string; a
  // Has... flag says a member is there at all, its string then "" when it is not a string. A count is the
  // number's exact value when the number is whole and fits in a long, else 0.
  public sealed class Entry {
    public string Type, Subtype, Timestamp;
    public bool IsSidechain, IsCompactSummary, IsMeta;   // the literal true
    public bool HasCwd, HasGitBranch, HasAiTitle, HasSummary, HasCustomTitle;
    public string Cwd, GitBranch, AiTitle, Summary, CustomTitle;
    public bool HasTrigger, HasPreTokens, HasPostTokens; public string Trigger; public long PreTokens, PostTokens;   // compactMetadata's
    public string Model, Id;                              // the message's
    public string Effort;                                 // the entry's "effort" (Claude Code's thinking level), when a string
    public string ContentText;                            // its content, when a string
    public List<Block> Blocks;                            // its content's objects, when an array
    public bool HasUsage;                                 // its usage is an object
    public long InputTokens, OutputTokens, CacheReadInputTokens, CacheCreationInputTokens, Ephemeral1h, Ephemeral5m;
    public string Speed, InferenceGeo, ServiceTier;       // its usage's "speed", "inference_geo" and "service_tier", when strings: how the call is billed
  }
  public static class Reader {
    // The entry a line holds: exactly one JSON object (RFC 8259), after an optional U+FEFF and around JSON
    // whitespace; null for anything else. One pass, left to right; a key written twice is read from its last
    // occurrence, and a container written twice is the last one, whole (as JSON.parse takes them).
    public static Entry Read(string line) {
      if (line == null) return null;
      try { return new Scanner(line).Line(); } catch (IndexOutOfRangeException) { return null; }
    }
    // Many lines in one call: on Windows, PowerShell 7 hands the text of a call's arguments to the virus scanner (AMSI),
    // so a call for each line took ten times as long as reading it.
    public static Entry[] ReadAll(string[] lines) {
      Entry[] all = new Entry[lines.Length];
      for (int k = 0; k < all.Length; k++) all[k] = Read(lines[k]);
      return all;
    }
  }
  sealed class Scanner {
    static readonly string[] EntryKeys = { "type", "subtype", "isSidechain", "isCompactSummary", "timestamp", "cwd", "gitBranch",
                                           "aiTitle", "summary", "customTitle", "compactMetadata", "message", "effort", "isMeta" };
    static readonly string[] CompactKeys = { "trigger", "preTokens", "postTokens" };
    static readonly string[] MessageKeys = { "model", "id", "content", "usage" };
    static readonly string[] UsageKeys = { "input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens", "cache_creation",
                                           "speed", "inference_geo", "service_tier" };
    static readonly string[] WriteKeys = { "ephemeral_1h_input_tokens", "ephemeral_5m_input_tokens" };
    static readonly string[] BlockKeys = { "type", "name", "input", "id" };
    static readonly string[] InputKeys = { "summary", "command" };
    readonly string s; readonly int n; int i;
    bool[] stack = new bool[32]; int sp;   // Skip's open containers: true an object, false an array
    readonly StringBuilder sb = new StringBuilder();
    public Scanner(string line) { s = line; n = line.Length; }

    public Entry Line() {
      if (n > 0 && s[0] == '\uFEFF') i = 1;
      Ws();
      if (i >= n || s[i] != '{') return null;
      Entry e = new Entry();
      if (!EntryObj(e)) return null;
      Ws();
      return i == n ? e : null;
    }

    void Ws() { while (i < n) { char c = s[i]; if (c == ' ' || c == '\t' || c == '\n' || c == '\r') i++; else return; } }
    static int Hex(char c) {
      if (c >= '0' && c <= '9') return c - '0';
      if (c >= 'a' && c <= 'f') return c - 'a' + 10;
      if (c >= 'A' && c <= 'F') return c - 'A' + 10;
      return -1;
    }
    static bool Digit(char c) { return c >= '0' && c <= '9'; }

    // An object's members, one at a time. Open: at '{'; false when the object is empty (and read).
    bool Open() { i++; Ws(); if (i < n && s[i] == '}') { i++; return false; } return true; }
    // A member's key (its index in keys, -1 another key, -2 not JSON), then the colon; leaves i at the value.
    int Member(string[] keys) {
      Ws();
      if (i >= n || s[i] != '"') return -2;
      int k = Key(keys);
      if (k == -2) return -2;
      Ws();
      if (i >= n || s[i] != ':') return -2;
      i++; Ws();
      return i < n ? k : -2;
    }
    // After a member or an element: 1 another follows, 0 the container closed, -1 not JSON.
    int Next(char close) {
      Ws();
      if (i >= n) return -1;
      if (s[i] == ',') { i++; return 1; }
      if (s[i] == close) { i++; return 0; }
      return -1;
    }
    int Key(string[] keys) {
      int start = i + 1, j = start;
      for (;;) {
        if (j >= n) return -2;
        char c = s[j];
        if (c == '"') break;
        if (c == '\\') { string key = Str(); if (key == null) return -2; return Array.IndexOf(keys, key); }
        if (c < ' ') return -2;
        j++;
      }
      int len = j - start; i = j + 1;
      for (int k = 0; k < keys.Length; k++) if (keys[k].Length == len && string.CompareOrdinal(s, start, keys[k], 0, len) == 0) return k;
      return -1;
    }
    // A string at s[i] == '"', decoded; null when it is not a JSON string.
    string Str() {
      int j = i + 1, run = j; sb.Length = 0; bool esc = false;
      for (;;) {
        if (j >= n) return null;
        char c = s[j];
        if (c == '"') {
          string r;
          if (!esc) r = s.Substring(run, j - run); else { sb.Append(s, run, j - run); r = sb.ToString(); }
          i = j + 1; return r;
        }
        if (c == '\\') {
          esc = true; sb.Append(s, run, j - run);
          if (j + 1 >= n) return null;
          switch (s[j + 1]) {
            case '"': sb.Append('"'); break;   case '\\': sb.Append('\\'); break; case '/': sb.Append('/'); break;
            case 'b': sb.Append('\b'); break;  case 'f': sb.Append('\f'); break;   case 'n': sb.Append('\n'); break;
            case 'r': sb.Append('\r'); break;  case 't': sb.Append('\t'); break;
            case 'u':
              if (j + 5 >= n) return null;
              int v = 0;
              for (int k = 2; k <= 5; k++) { int h = Hex(s[j + k]); if (h < 0) return null; v = v * 16 + h; }
              sb.Append((char)v); j += 4; break;
            default: return null;
          }
          j += 2; run = j; continue;
        }
        if (c < ' ') return null;
        j++;
      }
    }
    // A string at s[i] == '"', checked, not decoded.
    bool SkipStr() {
      int j = i + 1;
      for (;;) {
        if (j >= n) return false;
        char c = s[j];
        if (c == '"') { i = j + 1; return true; }
        if (c == '\\') {
          if (j + 1 >= n) return false;
          char e = s[j + 1];
          if (e == 'u') {
            if (j + 5 >= n) return false;
            for (int k = 2; k <= 5; k++) if (Hex(s[j + k]) < 0) return false;
            j += 6;
          } else if (e == '"' || e == '\\' || e == '/' || e == 'b' || e == 'f' || e == 'n' || e == 'r' || e == 't') j += 2;
          else return false;
          continue;
        }
        if (c < ' ') return false;
        j++;
      }
    }
    // A number at s[i] ('-' or a digit), by the JSON grammar. value, worked out only when wanted: a plain
    // integer's exact value; any other number's value as JSON.parse reads it (a double: 3.0 and 3e0 are 3); 0
    // when that is not whole or not within a long.
    bool Num(bool want, out long value) {
      value = 0;
      int start = i, j = i; bool neg = false, plain = true;
      if (s[j] == '-') { neg = true; j++; }
      if (j >= n) return false;
      int a = j;
      if (s[j] == '0') j++;
      else if (s[j] >= '1' && s[j] <= '9') { while (j < n && Digit(s[j])) j++; }
      else return false;
      int b = j;
      if (j < n && s[j] == '.') {
        j++; plain = false;
        if (j >= n || !Digit(s[j])) return false;
        while (j < n && Digit(s[j])) j++;
      }
      if (j < n && (s[j] == 'e' || s[j] == 'E')) {
        j++; plain = false;
        if (j < n && (s[j] == '+' || s[j] == '-')) j++;
        if (j >= n || !Digit(s[j])) return false;
        while (j < n && Digit(s[j])) j++;
      }
      i = j;
      if (want) value = plain ? Exact(neg, a, b) : FromDouble(start, j);
      return true;
    }
    // the integer s[a..b) (no leading zeros), negated when neg; 0 when not within a long
    long Exact(bool neg, int a, int b) {
      if (b - a > 19) return 0;
      ulong v = 0;
      for (int k = a; k < b; k++) v = v * 10 + (ulong)(s[k] - '0');
      if (!neg) return v > (ulong)long.MaxValue ? 0 : (long)v;
      if (v > 9223372036854775808UL) return 0;
      return v == 9223372036854775808UL ? long.MinValue : -(long)v;
    }
    // .NET Core 3.0 and later parse a double correctly rounded (IEEE 754); .NET Framework does not for long
    // mantissas (99999999999999994449e-20 gives 0 on Windows PowerShell 5.1, 1 in JSON.parse).
    static readonly bool CorrectParse = Environment.Version.Major >= 5;
    long FromDouble(int start, int end) {
      if (!CorrectParse) return Rounded(start, end);
      double d;
      if (!double.TryParse(s.Substring(start, end - start), NumberStyles.Float, CultureInfo.InvariantCulture, out d)) return 0;
      if (double.IsInfinity(d) || double.IsNaN(d) || Math.Floor(d) != d || d < -9223372036854775808.0 || d >= 9223372036854775808.0) return 0;
      return (long)d;
    }
    // The number at s[start, end) rounded to the nearest double (ties to even), exactly, with BigInteger: that
    // double's value when it is whole and fits in a long, else 0. At most 800 significant digits are kept, and a
    // nonzero digit after them is kept as one more (it can only break a tie, which 800 digits always settle).
    long Rounded(int start, int end) {
      int k = start; bool neg = false;
      if (s[k] == '-') { neg = true; k++; }
      var digits = new StringBuilder(); int scale = 0; bool point = false, sticky = false;
      for (; k < end && s[k] != 'e' && s[k] != 'E'; k++) {
        char c = s[k];
        if (c == '.') { point = true; continue; }
        if (digits.Length == 0 && c == '0') { if (point) scale--; continue; }
        if (digits.Length < 800) { digits.Append(c); if (point) scale--; }
        else { if (!point) scale++; if (c != '0') sticky = true; }
      }
      if (digits.Length == 0) return 0;
      if (sticky) { digits.Append('1'); scale--; }
      long exp = 0;
      if (k < end) {
        k++; bool eneg = false;
        if (s[k] == '+' || s[k] == '-') { eneg = s[k] == '-'; k++; }
        // saturated far past any scale a line can hold (its length), so a long mantissa and a large exponent
        // still cancel exactly (else 1 and 100,000 zeros, e-1000000, would read as 10^-100000 + ...)
        for (; k < end; k++) if (exp < 1000000000000000L) exp = exp * 10 + (s[k] - '0');
        if (eneg) exp = -exp;
      }
      long e10 = scale + exp, mag = digits.Length + e10;   // the value is below 10^mag and at least 10^(mag-1)
      if (mag > 20) return 0;    // 10^19 and more: past a long
      if (mag < 0) return 0;     // below 0.1: no whole double is nearest
      BigInteger p = BigInteger.Parse(digits.ToString(), CultureInfo.InvariantCulture), q = BigInteger.One;
      if (e10 >= 0) p *= BigInteger.Pow(10, (int)e10); else q = BigInteger.Pow(10, (int)-e10);
      int e = BitLen(p) - BitLen(q);                       // floor(log2(p/q)) is e or e - 1
      if (e >= 0 ? p < (q << e) : (p << -e) < q) e--;
      int shift = e - 52;                                  // the double's last bit is worth 2^shift
      BigInteger num = shift >= 0 ? p : p << -shift, den = shift >= 0 ? q << shift : q, r;
      BigInteger m = BigInteger.DivRem(num, den, out r);
      int half = (r << 1).CompareTo(den);
      if (half > 0 || (half == 0 && !m.IsEven)) m += 1;
      BigInteger d;
      if (shift >= 0) d = m << shift;
      else { if (!(m & ((BigInteger.One << -shift) - 1)).IsZero) return 0; d = m >> -shift; }
      BigInteger lim = BigInteger.One << 63;
      if (neg) { if (d > lim) return 0; return d == lim ? long.MinValue : -(long)d; }
      return d >= lim ? 0 : (long)d;
    }
    static int BitLen(BigInteger v) {
      byte[] b = v.ToByteArray(); int n = b.Length - 1;
      while (n > 0 && b[n] == 0) n--;
      int bits = n * 8, top = b[n];
      while (top > 0) { bits++; top >>= 1; }
      return bits;
    }
    bool Lit(string w) {
      if (i + w.Length <= n && string.CompareOrdinal(s, i, w, 0, w.Length) == 0) { i += w.Length; return true; }
      return false;
    }
    void Push(bool obj) { if (sp == stack.Length) Array.Resize(ref stack, sp * 2); stack[sp++] = obj; }
    // Any value, checked and passed over. No recursion: an explicit stack of the containers open, each
    // closed only by its own bracket. Linear in what it passes.
    bool Skip() {
      int bottom = sp; char c; long none;
    value:
      Ws();
      if (i >= n) return false;
      c = s[i];
      if (c == '{') { i++; Ws(); if (i < n && s[i] == '}') { i++; goto after; } Push(true); goto member; }
      if (c == '[') { i++; Ws(); if (i < n && s[i] == ']') { i++; goto after; } Push(false); goto value; }
      if (c == '"') { if (!SkipStr()) return false; goto after; }
      if (c == '-' || Digit(c)) { if (!Num(false, out none)) return false; goto after; }
      if (Lit("true") || Lit("false") || Lit("null")) goto after;
      return false;
    member:
      Ws();
      if (i >= n || s[i] != '"' || !SkipStr()) return false;
      Ws();
      if (i >= n || s[i] != ':') return false;
      i++; goto value;
    after:
      if (sp == bottom) return true;
      Ws();
      if (i >= n) return false;
      c = s[i];
      if (c == ',') { i++; if (stack[sp - 1]) goto member; goto value; }
      if (c == (stack[sp - 1] ? '}' : ']')) { i++; sp--; goto after; }
      return false;
    }
    // A value read as a string (null when it is another value), as the literal true, or as a count.
    bool StrOrNull(out string v) {
      if (s[i] == '"') { v = Str(); return v != null; }
      v = null; return Skip();
    }
    bool StrOrEmpty(out string v) { if (!StrOrNull(out v)) return false; if (v == null) v = ""; return true; }
    bool True(out bool v) { v = Lit("true"); return v || Skip(); }
    bool Count(out long v) {
      if (s[i] == '-' || Digit(s[i])) return Num(true, out v);
      v = 0; return Skip();
    }

    bool EntryObj(Entry e) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(EntryKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: ok = StrOrNull(out e.Type); break;
          case 1: ok = StrOrNull(out e.Subtype); break;
          case 2: ok = True(out e.IsSidechain); break;
          case 3: ok = True(out e.IsCompactSummary); break;
          case 4: ok = StrOrNull(out e.Timestamp); break;
          case 5: e.HasCwd = true; ok = StrOrEmpty(out e.Cwd); break;
          case 6: e.HasGitBranch = true; ok = StrOrEmpty(out e.GitBranch); break;
          case 7: e.HasAiTitle = true; ok = StrOrEmpty(out e.AiTitle); break;
          case 8: e.HasSummary = true; ok = StrOrEmpty(out e.Summary); break;
          case 9: e.HasCustomTitle = true; ok = StrOrEmpty(out e.CustomTitle); break;
          case 10:
            e.HasTrigger = false; e.Trigger = null; e.HasPreTokens = false; e.PreTokens = 0; e.HasPostTokens = false; e.PostTokens = 0;
            ok = s[i] == '{' ? CompactObj(e) : Skip(); break;
          case 11:
            e.Model = null; e.Id = null; e.ContentText = null; e.Blocks = null; ClearUsage(e);
            ok = s[i] == '{' ? MessageObj(e) : Skip(); break;
          case 12: ok = StrOrNull(out e.Effort); break;
          case 13: ok = True(out e.IsMeta); break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
    bool CompactObj(Entry e) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(CompactKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: e.HasTrigger = true; ok = StrOrEmpty(out e.Trigger); break;
          case 1: e.HasPreTokens = true; ok = Count(out e.PreTokens); break;
          case 2: e.HasPostTokens = true; ok = Count(out e.PostTokens); break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
    static void ClearUsage(Entry e) {
      e.HasUsage = false; e.InputTokens = e.OutputTokens = e.CacheReadInputTokens = e.CacheCreationInputTokens = 0;
      e.Ephemeral1h = e.Ephemeral5m = 0;
      e.Speed = e.InferenceGeo = e.ServiceTier = null;
    }
    bool MessageObj(Entry e) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(MessageKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: ok = StrOrNull(out e.Model); break;
          case 1: ok = StrOrNull(out e.Id); break;
          case 2:
            e.ContentText = null; e.Blocks = null;
            if (s[i] == '"') { e.ContentText = Str(); ok = e.ContentText != null; }
            else if (s[i] == '[') ok = ContentArr(e);
            else ok = Skip();
            break;
          case 3:
            ClearUsage(e);
            if (s[i] == '{') { e.HasUsage = true; ok = UsageObj(e); } else ok = Skip();
            break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
    bool UsageObj(Entry e) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(UsageKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: ok = Count(out e.InputTokens); break;
          case 1: ok = Count(out e.OutputTokens); break;
          case 2: ok = Count(out e.CacheReadInputTokens); break;
          case 3: ok = Count(out e.CacheCreationInputTokens); break;
          case 4: e.Ephemeral1h = e.Ephemeral5m = 0; ok = s[i] == '{' ? WritesObj(e) : Skip(); break;
          case 5: ok = StrOrNull(out e.Speed); break;
          case 6: ok = StrOrNull(out e.InferenceGeo); break;
          case 7: ok = StrOrNull(out e.ServiceTier); break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
    bool WritesObj(Entry e) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(WriteKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: ok = Count(out e.Ephemeral1h); break;
          case 1: ok = Count(out e.Ephemeral5m); break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
    bool ContentArr(Entry e) {
      e.Blocks = new List<Block>();
      i++; Ws();
      if (i < n && s[i] == ']') { i++; return true; }
      for (;;) {
        Ws();
        if (i >= n) return false;
        if (s[i] == '{') { Block b = new Block(); if (!BlockObj(b)) return false; e.Blocks.Add(b); }
        else if (!Skip()) return false;
        int r = Next(']'); if (r <= 0) return r == 0;
      }
    }
    bool BlockObj(Block b) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(BlockKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: ok = StrOrNull(out b.Type); break;
          case 1: ok = StrOrNull(out b.Name); break;
          case 2: b.InputSummary = b.InputCommand = null; ok = s[i] == '{' ? InputObj(b) : Skip(); break;
          case 3: ok = StrOrNull(out b.Id); break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
    bool InputObj(Block b) {
      if (!Open()) return true;
      for (;;) {
        int k = Member(InputKeys); bool ok;
        switch (k) {
          case -2: return false;
          case 0: ok = StrOrNull(out b.InputSummary); break;
          case 1: ok = StrOrNull(out b.InputCommand); break;
          default: ok = Skip(); break;
        }
        if (!ok) return false;
        int r = Next('}'); if (r <= 0) return r == 0;
      }
    }
  }
}
'@
}
# CtopJson's DLL: named by a hash of its source and by the runtime, as the console helper's is (Get-ConDllPath).
function Get-JsonDllPath {
  $h = Get-SourceTag (Get-JsonSrc)
  Join-Path $ConfigDir "ctop-json-$h-$(Get-DllRuntime).dll"
}
# Loads CtopJson, on every platform; $true when it is loaded. From its DLL beside the caches, compiled the first
# time under a name of its own and renamed into place (Import-ConType says why). Compiled in memory instead when
# there is no config dir to keep it in, the DLL can't be written or loaded, or a snapshot (which writes
# nothing) finds none there.
function Import-JsonType {
  if ('CtopJson.Reader' -as [type]) { return $true }
  $src = Get-JsonSrc
  $dll = $null
  try { if ($ConfigDir -and (Test-Path -LiteralPath $ConfigDir -PathType Container)) { $dll = Get-JsonDllPath } } catch { }
  $refs = if ($PSVersionTable.PSEdition -eq 'Core') { @() } else { @('System.Numerics') }
  if ($dll -and (Import-HelperDll $src $dll 'ctop-json' 'CtopJson.Reader' $refs -noWrite:([bool]$script:ReadOnly))) { return $true }
  try { Add-Type -TypeDefinition $src -ReferencedAssemblies $refs -ErrorAction Stop } catch { }
  return [bool]('CtopJson.Reader' -as [type])
}
# The reader Update-Scan uses: 'cs' (CtopJson), or 'rx' where CtopJson can't be compiled (no C# compiler, a
# locked-down machine): the regex reader (Read-EntryRx), which reads the lines Claude Code writes the same, but
# neither escaped keys nor a container written twice as JSON.parse does, and takes some invalid lines.
function Get-EntryReader {
  if (-not $script:EntryReader) {
    $script:EntryReader = if (Import-JsonType) { 'cs' } else { 'rx' }
    Write-Trace $(if ($script:EntryReader -eq 'cs') { 'transcript reader: CtopJson' } else { 'transcript reader: regex (CtopJson did not compile)' })
  }
  $script:EntryReader
}
# Decode a JSON string body captured by regex. Never throws: a malformed escape returns the raw text.
# PowerShell 7's ConvertFrom-Json gives a DateTime for a string that reads as a date, and [string] of that is in
# the culture's format: an escaped timestamp would then be no time at all. So on PowerShell 7 the same
# decoder ConvertFrom-Json uses (Newtonsoft's) reads it with dates left as text; 5.1's reads no ISO date.
function Unescape-Json([string]$t) {
  if (-not $t -or $t.IndexOf([char]92) -lt 0) { return $t }   # no backslash, nothing escaped ('\\' would be two)
  try {
    if ($null -eq $script:JsonTextReader) { $script:JsonTextReader = if ($PSVersionTable.PSVersion.Major -ge 6) { 'Newtonsoft.Json.JsonTextReader' -as [type] } else { $false } }
    if (-not $script:JsonTextReader) { return (ConvertFrom-Json ('"' + $t + '"')) }
    $r = $script:JsonTextReader::new([IO.StringReader]::new('"' + $t + '"'))
    $r.DateParseHandling = 'None'
    if (-not $r.Read() -or [string]$r.TokenType -cne 'String') { return $t }
    $v = [string]$r.Value
    if ($r.Read()) { return $t }   # more after the string
    return $v
  } catch { return $t }
}
# The regex reader (Read-EntryRx). Entry matches the line as ONE object, member by member from its start (\G)
# to its end (\z), skipping every value whole (a string by its quotes and escapes, an object or array by
# balancing its brackets), and captures the wanted members under their own names: the entry's, its message's
# (model, id, content, usage; each block of the content as an "el" capture), its usage's and that usage's
# cache_creation's, its compactMetadata's. A member another level holds under the same name is never
# captured. Atomic groups: a value is matched once, so a malformed line fails in linear time. A content block is
# read only up to the member wanted (First: the first member of that name in the block's own text).
function Get-JsonRx {
  if (-not $script:JsonRx) {
    $str = '"[^"\\]*(?:\\.[^"\\]*)*"'
    $val = '(?>' + $str + '|[{\[](?>[^{}\[\]"]+|' + $str + '|(?<o>[{\[])|(?<-o>[}\]]))*(?(o)(?!))[}\]]|[-+.\w]+)'
    # an object's members; $as: a pattern tried first for a wanted member's value, to capture its own members
    $object = {
      param([string[]]$keys, [hashtable]$as = @{})
      $alts = foreach ($k in $keys) {
        $v = if ($as.ContainsKey($k)) { '(?>' + $as[$k] + '|' + $val + ')' } else { $val }
        '"' + $k + '"\s*:\s*(?<' + $k + '>' + $v + ')'
      }
      # each member once, then a comma or the end: written once, not as m(,m)*, a pattern holding objects inside
      # objects doesn't double at every level (27,541 characters were 1.4 s to compile on Windows PowerShell 5.1)
      $m = '(?>' + ((@($alts) + @($str + '\s*:\s*' + $val)) -join '|') + ')'
      '\{\s*(?>' + $m + '\s*(?:,\s*|(?=\})))*\}'
    }
    $writes  = & $object 'ephemeral_1h_input_tokens', 'ephemeral_5m_input_tokens'
    $usage   = & $object 'input_tokens', 'output_tokens', 'cache_read_input_tokens', 'cache_creation_input_tokens', 'cache_creation', 'speed', 'inference_geo', 'service_tier' @{ cache_creation = $writes }
    $content = '\[\s*(?>(?<el>' + $val + ')\s*(?:,\s*|(?=\])))*\]'
    $message = & $object 'model', 'id', 'content', 'usage' @{ content = $content; usage = $usage }
    $compact = & $object 'trigger', 'preTokens', 'postTokens'
    $entry   = & $object 'type', 'subtype', 'isSidechain', 'isCompactSummary', 'timestamp', 'cwd', 'gitBranch', 'message', 'aiTitle', 'summary', 'customTitle', 'compactMetadata', 'effort', 'isMeta' @{ message = $message; compactMetadata = $compact }
    $first = { param([string]$k) [regex]::new('\G\{\s*(?:(?>' + $str + '\s*:\s*' + $val + ')\s*,\s*)*?"' + $k + '"\s*:\s*(?<v>' + $val + ')', 'Compiled') }
    $script:JsonRx = @{
      # (a file's first line can start with a byte-order mark: Windows PowerShell 5.1's -Encoding utf8 writes one)
      Entry = [regex]::new('\G\uFEFF?\s*' + $entry + '\s*\z', 'Compiled')
      # the line filter: a line naming none of the kinds Update-Scan reads is not matched at all
      Kind = [regex]::new('"type"\s*:\s*"(?:user|assistant|system|ai-title|summary|custom-title|queued_command)"', 'Compiled')
      Type = & $first 'type'; Name = & $first 'name'; Input = & $first 'input'; Summary = & $first 'summary'; Command = & $first 'command'; Id = & $first 'id'
      # the fields Read-EntryRx reads: capture, Entry field, its Has flag
      StrFields = @(@('type', 'Type', $null), @('subtype', 'Subtype', $null), @('timestamp', 'Timestamp', $null),
        @('cwd', 'Cwd', 'HasCwd'), @('gitBranch', 'GitBranch', 'HasGitBranch'), @('aiTitle', 'AiTitle', 'HasAiTitle'),
        @('summary', 'Summary', 'HasSummary'), @('customTitle', 'CustomTitle', 'HasCustomTitle'), @('trigger', 'Trigger', 'HasTrigger'),
        @('model', 'Model', $null), @('id', 'Id', $null), @('effort', 'Effort', $null),
        @('speed', 'Speed', $null), @('inference_geo', 'InferenceGeo', $null), @('service_tier', 'ServiceTier', $null))
      LongFields = @(@('preTokens', 'PreTokens', 'HasPreTokens'), @('postTokens', 'PostTokens', 'HasPostTokens'), @('input_tokens', 'InputTokens', $null),
        @('output_tokens', 'OutputTokens', $null), @('cache_read_input_tokens', 'CacheReadInputTokens', $null),
        @('cache_creation_input_tokens', 'CacheCreationInputTokens', $null), @('ephemeral_1h_input_tokens', 'Ephemeral1h', $null),
        @('ephemeral_5m_input_tokens', 'Ephemeral5m', $null))
    }
  }
  return $script:JsonRx
}
# A captured value: the text of a JSON string (unescaped), '' for any other value or none.
function Get-JsonString($g) {
  if (-not $g.Success -or $g.Length -lt 2 -or $g.Value[0] -ne [char]34) { return '' }
  return (Unescape-Json $g.Value.Substring(1, $g.Length - 2))
}
# A captured string with escapes, unescaped; the same text again (a Windows cwd on every line) is not decoded
# again (Unescape-Json's ConvertFrom-Json, per line, would be most of a long transcript's scan).
function Get-JsonStr([string]$v) {
  # keyed by the exact text: a PowerShell @{} ignores case, and would give C:\Project for C:\project
  if ($null -eq $script:RxUnescaped) { $script:RxUnescaped = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal) }
  $u = $null
  if (-not $script:RxUnescaped.TryGetValue($v, [ref]$u)) {
    if ($script:RxUnescaped.Count -ge 256) { $script:RxUnescaped.Clear() }
    $u = [string](Unescape-Json $v.Substring(1, $v.Length - 2)); $script:RxUnescaped[$v] = $u
  }
  $u
}
# A line read by the regex reader, in CtopJson.Entry's fields; $null for a line that is not one whole object.
# Each content block is matched in its own text, so a line of 10,000 blocks is read in linear time.
# A line shorter than 20 characters, or naming none of the kinds read, is skipped, and a capture that is absent
# or a string without escapes costs no function call (Get-JsonStr says why an escaped one is remembered):
# without them, the fallback takes 2 to 4.5 times as long on a long transcript (D15).
function Read-EntryRx([string]$line) {
  $rx = Get-JsonRx
  if ($line.Length -lt 20 -or -not $rx.Kind.IsMatch($line)) { return $null }
  $m = $rx.Entry.Match($line)
  if (-not $m.Success) { return $null }
  $g = $m.Groups
  $blocks = foreach ($c in $g['el'].Captures) {
    $v = $c.Value
    if ($v[0] -ne '{') { continue }
    $t = $rx.Type.Match($v).Groups['v']; $nm = $rx.Name.Match($v).Groups['v']
    $t = if (-not $t.Success -or $t.Length -lt 2 -or $t.Value[0] -ne [char]34) { '' } elseif ($t.Value.IndexOf([char]92) -lt 0) { $t.Value.Substring(1, $t.Length - 2) } else { Get-JsonStr $t.Value }
    $nm = if (-not $nm.Success -or $nm.Length -lt 2 -or $nm.Value[0] -ne [char]34) { '' } elseif ($nm.Value.IndexOf([char]92) -lt 0) { $nm.Value.Substring(1, $nm.Length - 2) } else { Get-JsonStr $nm.Value }
    $b = @{ Type = $t; Name = $nm; Id = ''; InputSummary = $null; InputCommand = $null }
    if ($nm -cin 'SendMessage', 'Bash', 'PowerShell') {   # the only ones Update-Scan reads more of
      $b.Id = Get-JsonString $rx.Id.Match($v).Groups['v']; $inp = $rx.Input.Match($v).Groups['v']
      if ($inp.Success -and $v[$inp.Index] -eq '{') {
        if ($nm -ceq 'SendMessage') { $b.InputSummary = Get-JsonString $rx.Summary.Match($v, $inp.Index).Groups['v'] }
        else { $b.InputCommand = Get-JsonString $rx.Command.Match($v, $inp.Index).Groups['v'] }
      }
    }
    $b
  }
  $e = @{ IsSidechain = $g['isSidechain'].Value -ceq 'true'; IsCompactSummary = $g['isCompactSummary'].Value -ceq 'true'; IsMeta = $g['isMeta'].Value -ceq 'true'; Blocks = @($blocks) }
  foreach ($f in $rx.StrFields) {
    $x = $g[$f[0]]
    $e[$f[1]] = if (-not $x.Success -or $x.Length -lt 2 -or $x.Value[0] -ne [char]34) { '' } elseif ($x.Value.IndexOf([char]92) -lt 0) { $x.Value.Substring(1, $x.Length - 2) } else { Get-JsonStr $x.Value }
    if ($f[2]) { $e[$f[2]] = $x.Success }
  }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  foreach ($f in $rx.LongFields) {
    $x = $g[$f[0]]; $n = 0L
    $e[$f[1]] = if ($x.Success -and [long]::TryParse($x.Value, [Globalization.NumberStyles]::Integer, $inv, [ref]$n)) { $n } else { 0L }
    if ($f[2]) { $e[$f[2]] = $x.Success }
  }
  $content = $g['content']; $usage = $g['usage']
  $e.ContentText = if ($content.Success -and $line[$content.Index] -eq '"') { $(if ($content.Value.IndexOf([char]92) -lt 0) { $content.Value.Substring(1, $content.Length - 2) } else { Get-JsonStr $content.Value }) } else { $null }
  $e.HasUsage = $usage.Success -and $line[$usage.Index] -eq '{'
  $e
}

$script:ScanCache = @{}
# Scan state is saved between runs, so a relaunch resumes each transcript where it left off
# instead of re-reading it from byte 0 (seconds, for a long session).
# Loading touches NO transcript: opening every cached file to check it cost ~26 ms each on Windows
# (27 s for 1,049 entries). Instead an entry is checked the first time it is
# used in this run (Update-Scan: shrank or first 256 bytes changed -> rescan), and entries not used
# for $script:CacheDays (2) days are forgotten. Used = UTC ticks (a number: JSON round-trips it unchanged).
$script:ScanCachePath = Join-Path $ConfigDir 'ctop-scancache.json'
$script:ScanVerified = @{}   # keys whose file was checked this run (never saved)
$script:CacheDays = 2
# ConvertFrom-Json -AsHashtable for Windows PowerShell 5.1, which lacks it: parsed objects become
# hashtables, nested ones too; arrays and plain values are kept. One loop over what is still to be
# looked into ($todo), and no call for each value: on 5.1 those for the saved scans took 13 s of a start.
function ConvertTo-Hashtable($o) {
  $top = [object[]]::new(1); $top[0] = $o
  $todo = [Collections.Generic.Queue[object]]::new(); $todo.Enqueue($top)
  while ($todo.Count) {
    $in = $todo.Dequeue()
    foreach ($k in $(if ($in -is [hashtable]) { @($in.Keys) } else { [Linq.Enumerable]::Range(0, $in.Length) })) {
      $v = $in[$k]
      if ($null -eq $v -or $v -is [string] -or $v -is [ValueType]) { continue }
      if ($v.GetType().Name -ceq 'PSCustomObject') { $new = @{}; foreach ($p in $v.PSObject.Properties) { $new[$p.Name] = $p.Value } }
      elseif ($v -is [System.Collections.IList]) { $new = [object[]]::new($v.Count); $v.CopyTo($new, 0) }
      else { continue }
      $in[$k] = $new; $todo.Enqueue($new)
    }
  }
  return , $top[0]
}
# What a killed save leaves beside the cache: ctop-scancache.json.<pid>.tmp (a whole new cache never moved into
# place), and ctop-scancache.json~RF*.TMP, which a save through File.Replace leaves. A .tmp whose
# ctop is still running may be mid-save, so only those of a process that is gone, or older than a day, go.
function Remove-StaleCacheTemps {
  try {
    $dir = Split-Path -Parent $script:ScanCachePath; $name = Split-Path -Leaf $script:ScanCachePath
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter "$name*" -File -ErrorAction SilentlyContinue)) {
      if ($f.Name -match ('^' + [regex]::Escape($name) + '\.(\d+)\.tmp$')) {
        $alive = [int]$Matches[1] -ne $PID -and (Get-Process -Id ([int]$Matches[1]) -ErrorAction SilentlyContinue)
        if ($alive -and $f.LastWriteTimeUtc -gt [datetime]::UtcNow.AddDays(-1)) { continue }
      } elseif ($f.Name -notmatch ('^' + [regex]::Escape($name) + '~RF[0-9a-fA-F]+\.TMP$')) { continue }
      Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
    }
  } catch {}
}
function Load-ScanCache {
  try {
    Remove-StaleCacheTemps
    if (-not (Test-Path -LiteralPath $script:ScanCachePath)) { return }
    $raw = Get-Content -LiteralPath $script:ScanCachePath -Raw -Encoding UTF8
    $h = if ($PSVersionTable.PSVersion.Major -ge 6) { $raw | ConvertFrom-Json -AsHashtable } else { ConvertTo-Hashtable ($raw | ConvertFrom-Json) }
    $cut = (Get-Date).ToUniversalTime().AddDays(-$script:CacheDays).Ticks
    foreach ($k in @($h.Keys)) {
      $e = $h[$k]
      # no Used stamp = written by an older ctop: drop it (its sessions rescan once)
      if (-not $e.Path -or -not $e.Head -or -not $e.Used -or [long]$e.Used -lt $cut) { continue }
      if ([string]$e.PriceVer -cne [string]$script:PriceVer) { continue }   # costs from another price table: rescan (a file's version is text)
      if ([int]$e.ScanVer -ne $script:ScanVer) { continue }     # extracted by an older scan: rescan
      if (-not $e.ToolCounts) { $e.ToolCounts = @{} }
      # PowerShell 7's ConvertFrom-Json reads an ISO time as a DateTime, and [string] of that drops the
      # milliseconds: the cache times go back to the text they were saved as. They are saved in UTC with Z
      # (Format-CacheTime), which it reads as a UTC DateTime; a zone-less time, which it would read as UTC where the
      # scan read local time, is not kept at all
      foreach ($tf in 'CacheAnchor', 'CacheReqAt', 'CacheCompactAt') {
        $v = $e[$tf]
        if ($v -is [DateTimeOffset]) { $v = $v.UtcDateTime }
        if ($v -is [datetime]) { $e[$tf] = Format-CacheTime $(if ($v.Kind -eq 'Unspecified') { [datetime]::SpecifyKind($v, 'Utc') } else { $v.ToUniversalTime() }) }
      }
      # The turn start, the first entry's time and the last compaction are local DateTimes in a scan; Windows PowerShell 5.1 saves one as
      # "\/Date(<ms, UTC>)\/", which both runtimes read back as a UTC DateTime, and TURN and CMP subtract it from
      # local time: back to local, as an instant
      foreach ($tf in 'TurnStart', 'Began', 'LastCompactAt') {
        $v = $e[$tf]
        if ($v -is [DateTimeOffset]) { $e[$tf] = $v.LocalDateTime }
        elseif ($v -is [datetime] -and $v.Kind -eq 'Utc') { $e[$tf] = $v.ToLocalTime() }
        elseif ($v -is [string]) { $e[$tf] = $(if ($v) { try { [DateTimeOffset]::Parse($v, [Globalization.CultureInfo]::InvariantCulture).LocalDateTime } catch { $null } }) }   # 5.1 reading PowerShell 7's ISO text
      }
      $script:ScanCache[$k] = $e
    }
  } catch {}   # unreadable cache: just scan from scratch
}
function Save-ScanCache {
  try {
    # not used for days: forgotten, here too, with what was made from it. Days before the last save, not before now: a computer that
    # slept has used none since
    $cut = ([datetime]$script:LastSave).ToUniversalTime().AddDays(-$script:CacheDays).Ticks
    foreach ($k in @($script:ScanCache.Keys)) { $e = $script:ScanCache[$k]; if (-not $e.Path -or [long]$e.Used -lt $cut) { foreach ($c in $script:ScanCache, $script:TailCache, $script:ScanVerified) { $c.Remove($k) } } }
    # written beside the cache and then renamed over it in one step, so a kill or a crash mid-save leaves the
    # old cache or the new one, whole (a truncated one Load-ScanCache would drop, rescanning everything).
    # Not File.Replace: that is several steps, and a kill between them can leave no cache at all (seen in 3
    # of 130 kills).
    $tmp = "$($script:ScanCachePath).$PID.tmp"
    try {
      $script:ScanCache | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath $tmp -Encoding UTF8 -ErrorAction Stop
      Move-Over $tmp $script:ScanCachePath
    } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
  } catch {}
}
# Renames $src over $dst in one step, replacing it: rename(2) on Linux and macOS, MoveFileEx with
# MOVEFILE_REPLACE_EXISTING on Windows. .NET Framework (Windows PowerShell 5.1) has no File.Move overload
# that replaces, so there it calls MoveFileEx itself, from the console helper ctop compiles once (CtopCon).
# Throws when the rename fails (on Windows, for one, while another program has $dst open).
function Move-Over([string]$src, [string]$dst) {
  if ([IO.File].GetMethod('Move', [type[]]@([string], [string], [bool]))) { [IO.File]::Move($src, $dst, $true); return }
  if (-not (Import-ConType)) {   # no compiler here (or not Windows): File.Replace, several steps, beats no save
    if (Test-Path -LiteralPath $dst) { [IO.File]::Replace($src, $dst, [NullString]::Value) } else { [IO.File]::Move($src, $dst) }
    return
  }
  if (-not [CtopCon.Fs]::MoveOver($src, $dst)) { throw [ComponentModel.Win32Exception]::new([Runtime.InteropServices.Marshal]::GetLastWin32Error()) }
}
# Files other programs write, rename and delete (transcripts, session files, chat files, git's HEAD) are
# opened sharing Read, Write AND Delete (Windows). Measured
# 2026-11-13 against a file held so: a delete (Node's unlinkSync too) and git's rename of HEAD.lock over HEAD
# succeed, where without Delete they fail. Node's fs.rename and MoveFileEx with replace-existing over it
# still fail (EPERM / access denied): Windows refuses those over any open file. ctop holds a file only for
# the length of a read.
function Open-Shared([string]$path) {
  [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
}
# Whether a line of the file holds $needle (ordinal), read line by line through Open-Shared. A file that is
# gone or can't be opened holds nothing (as Select-String's suppressed error gave before).
function Test-SharedContains([string]$path, [string]$needle) {
  $fs = $null
  try { $fs = Open-Shared $path } catch { return $false }
  try {
    $sr = [IO.StreamReader]::new($fs)
    while ($null -ne ($line = $sr.ReadLine())) { if ($line.Contains($needle)) { return $true } }
    return $false
  } finally { $fs.Dispose() }
}
function Read-SharedText([string]$path, [switch]$FirstLine) {
  $fs = Open-Shared $path
  try {
    $r = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8, $true)
    if ($FirstLine) { $r.ReadLine() } else { $r.ReadToEnd() }
  } finally { $fs.Dispose() }
}
# Identity of a transcript: its first 256 bytes (the opening entry never changes as the file grows,
# and a replaced file starts differently). Creation time is not portable: on Linux .NET reports the
# inode change time, which moves on every append.
function Get-HeadPrint([string]$path, [int]$max = 256) {
  $fs = $null
  try {
    $fs = Open-Shared $path
    $b = New-Object byte[] ([math]::Min($max, $fs.Length)); $n = $fs.Read($b, 0, $b.Length)
    return [Convert]::ToBase64String($b, 0, $n)
  } catch { return '' } finally { if ($fs) { $fs.Dispose() } }
}
# Does the file still start the way it did? Compares only as many bytes as were recorded: a head taken
# while the file was under 256 bytes still matches once it has grown.
function Test-SameHead([string]$path, [string]$head) {
  $n = 0; try { $n = [Convert]::FromBase64String("$head").Length } catch { return $false }
  return (Get-HeadPrint $path $n) -ceq $head   # Base64 is case-sensitive: YWJA (ab@) is not YWJa (abZ)
}
function New-ScanState([System.IO.FileInfo]$file) {
  @{ Path = $file.FullName; Head = (Get-HeadPrint $file.FullName)
     PriceVer = $script:PriceVer; ScanVer = $script:ScanVer; Reader = (Get-EntryReader); Offset = 0; Turns = 0; Tools = 0; TurnStart = $null; Began = $null; Prompts = @(); Cost = 0.0; CacheSaved = 0.0; PricedCalls = 0; UnpricedCalls = 0; InTok = 0; OutTok = 0; CacheR = 0; CacheW = 0;
     RecentCalls = @(); SeenIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal); Model = '-'; Effort = ''; AiTitle = ''; Summary = ''; Title = ''; First = ''; MsgSummary = ''; Cwd = ''; GitBranch = ''; ToolCounts = @{}
     Compacts = 0; LastCompactAt = $null; LastCompactTrigger = ''; LastCompactPreTokens = 0; LastCompactPostTokens = 0; ToolLog = @()
     LastCompactKind = ''; LastCompactIdle = 0.0; LastCompactLeft = 0L
     CacheAnchor = ''; CacheAnchorId = ''; CacheTtl = ''; RecacheTok = 0; CacheCompactAt = ''; CacheReqAt = ''; CacheModel = ''; CacheSpeed = ''; CacheFactor = 1.0 }
}
# Which kind an automatic compaction was, from when its summary was written ($at, the summary entry's own time).
# Claude Code summarizes a conversation left idle for about an hour, while the prompt cache still holds it, and
# puts that summary in when you come back (code.claude.com/docs/en/settings-reference, "idleCompaction", read
# 2026-12-21). So the summary is up to hours older than its compact_boundary, and nothing was asked between the
# last request and it: 'away'. Seen in VS Code: 9 of 9, each written 54 to 55 min after the last request, against
# 173 others, each written within 11 s of its boundary; a terminal's is read by the same rule, not seen.
#   away   30 min or more after the last request, with no user entry between
#   break  the same, but a new prompt came first (a session resumed from a summary, say)
#   full   any other: the context reached its limit
function Set-CompactKind($st, $at) {
  if ($st.LastCompactKind -cne 'full' -or -not $st.CacheCompactAt -or -not $at) { return }   # CacheCompactAt: no call since the boundary
  $last = ConvertFrom-CacheTime ([string]$st.CacheAnchor)
  if (-not $last -or ($at - $last).TotalMinutes -lt 30) { return }
  $req = ConvertFrom-CacheTime ([string]$st.CacheReqAt)
  if ($req -and $req -le $at) {
    # a user entry came before the summary: a prompt, or the result of a tool that ran this long, mid-turn
    if (-not $st.TurnStart -or ([datetime]$st.TurnStart).ToUniversalTime() -le $last) { return }
    $st.LastCompactKind = 'break'
  } else { $st.LastCompactKind = 'away' }
  $st.LastCompactIdle = ($at - $last).TotalMinutes
}
# Of the lines of a file that several claude -p runs can write to, one run's ($run: Find-OutputStream's Run).
function Select-RunLines([string[]]$lines, [string]$run) { foreach ($l in $lines) { if ($l.Contains($run)) { $l } } }
# Whether a line is a subagent's record. In a run's output ($ofRun) it names the call that started the subagent; in a
# session's transcript, where older versions of Claude Code wrote them (none of 1,058 has one, 23 Dec 2026), it says isSidechain.
function Test-AgentLine([string]$line, [bool]$ofRun) {
  if ($ofRun) { return $line.Contains('"parent_tool_use_id":"') }
  if (-not $line.Contains('"isSidechain":true')) { return $false }   # (a call's input can say it too)
  try { return [bool]($line | ConvertFrom-Json).isSidechain } catch { return $false }
}
function Update-Scan([System.IO.FileInfo]$file, [string]$key) {
  $isSub = $file.DirectoryName -match '[\\/]subagents([\\/]workflows[\\/][^\\/]+)?$'   # a subagent's own transcript: all of it is sidechain
  $st = $script:ScanCache[$key]
  # first use this run of state restored from disk: is it still the same file? (one 256-byte read, or none where its
  # length and write time are those it was saved with)
  if ($st -and -not $script:ScanVerified.ContainsKey($key)) {
    $as = $file.Length -eq $st.Offset -and [long]$st.Write -eq $file.LastWriteTimeUtc.Ticks
    if ($st.Path -cne $file.FullName -or -not ($as -or (Test-SameHead $file.FullName $st.Head))) { $st = $null }
  }
  # Is the state still this file's? Each check costs nothing, or one 256-byte read when there is new data
  # to read anyway:
  #   a different path         -> the session's transcript is now another file (it follows the cwd)
  #   shorter than scanned     -> cut or replaced
  #   same length, newer write -> rewritten in place (an append always grows the file)
  #   longer, different head   -> replaced by a longer file
  # Any of these: start over from byte 0 with fresh totals. Not caught: a longer rewrite that keeps the
  # first 256 bytes reads as an append (Claude Code only appends to a transcript; telling them apart
  # would mean re-reading what was already scanned).
  $write = $file.LastWriteTimeUtc.Ticks
  if ($st) {
    # made by the other reader (CtopJson, or the regex reader where it can't compile): the two read some lines
    # differently, so a resumed scan would mix them
    $stale = $st.Reader -cne (Get-EntryReader) -or
             $st.Path -cne $file.FullName -or $file.Length -lt $st.Offset -or   # paths: case-sensitive (Linux)
             ($file.Length -eq $st.Offset -and $st.Write -and [long]$st.Write -ne $write) -or
             ($file.Length -gt $st.Offset -and $st.Offset -gt 0 -and -not (Test-SameHead $file.FullName $st.Head))
    if ($stale) { $st = $null }
  }
  if (-not $st) {
    $st = New-ScanState $file
    $script:ScanCache[$key] = $st
  }
  $script:ScanVerified[$key] = $true
  $st.Used = (Get-Date).ToUniversalTime().Ticks
  if ($file.Length -eq $st.Offset) { $st.Write = $write; return $st }
  $fs = $null
  try {
    $fs = Open-Shared $file.FullName
    $null = $fs.Seek($st.Offset, 'Begin')
    $buf = New-Object byte[] ($file.Length - $st.Offset)
    $n = $fs.Read($buf, 0, $buf.Length)
    if ($n -le 0) { return $st }
    $lastNl = [Array]::LastIndexOf($buf, [byte]10, $n - 1)
    if ($lastNl -lt 0) { return $st }                                 # no complete line yet
    if (-not $st.Head) { $st.Head = Get-HeadPrint $file.FullName }    # the file was empty when this scan began
    $st.Offset += $lastNl + 1
    $st.Write = $write
    $text = [Text.Encoding]::UTF8.GetString($buf, 0, $lastNl)
    $cs = (Get-EntryReader) -eq 'cs'; $run = $file.Run
    $lines = $text.Split("`n"); $cwdAt = -1; $branchAt = -1; $usage = ''
    if ($run) { $lines = @(Select-RunLines $lines $run) }
    $read = if ($cs) { , [CtopJson.Reader]::ReadAll($lines) }
    $calls = [Collections.Generic.List[hashtable]]::new()
    for ($li = 0; $li -lt $lines.Length; $li++) {
      $line = $lines[$li]
      $e = if ($cs) { $read[$li] } else { Read-EntryRx $line }
      if ($null -eq $e) { continue }   # not exactly one JSON object (cut short, say): nothing is read from it
      # the newest entry's cwd and branch win, whatever its kind (a session that moved into a worktree, by /cd
      # or EnterWorktree, reports its new location)
      if ($e.HasCwd) { $st.Cwd = $e.Cwd; $cwdAt = $li }
      if ($e.HasGitBranch) { $st.GitBranch = $e.GitBranch; $branchAt = $li }
      $type = $e.Type
      $ts = [string]$e.Timestamp
      # Compaction: {"type":"system","subtype":"compact_boundary","compactMetadata":{trigger,preTokens,postTokens}}
      # followed by a user entry with isCompactSummary:true (the summary that replaces the history)
      if ($type -ceq 'system') {
        if ($e.Subtype -cne 'compact_boundary') { continue }
        $st.Compacts++
        $st.LastCompactAt = $null; $st.LastCompactPreTokens = 0   # where this one gives none, not the one before's
        if ($ts) { try { $st.LastCompactAt = [datetime]$ts } catch {} }
        # the cache's mark: from the main thread only, as the cache's other entries are (a subagent's own
        # transcript is all sidechain), and only at a time that reads (the extension marks none at a time it
        # can't parse)
        # postTokens goes with the mark, from the same boundary: RECACHE prices the compaction that set it, and
        # an ignored boundary changes neither. Peek's COMPACTIONS line (count, time, trigger,
        # preTokens) still tells of the transcript's last compaction, whichever it was.
        if ($isSub -or -not $e.IsSidechain) {
          $ct = Get-CacheStamp $ts
          if ($ct) {
            $st.CacheCompactAt = $ct
            $st.LastCompactPostTokens = if ($e.HasPostTokens) { $e.PostTokens } else { 0 }   # older Claude Code: not written
          }
        }
        if ($e.HasTrigger) { $st.LastCompactTrigger = $e.Trigger }
        if ($e.HasPreTokens) { $st.LastCompactPreTokens = $e.PreTokens }
        $st.LastCompactLeft = if ($e.HasPreTokens -and $e.HasPostTokens) { $e.PostTokens } else { 0L }
        $st.LastCompactKind = switch -CaseSensitive ([string]$e.Trigger) { 'manual' { 'manual' } 'auto' { 'full' } default { '' } }   # 'full' until its summary's time says otherwise
        $st.LastCompactIdle = 0.0
        continue
      }
      # the VS Code picker's name: {"type":"ai-title","sessionId":"...","aiTitle":"..."}  (verified 2026-09-09)
      if ($type -ceq 'ai-title') { if ($e.HasAiTitle) { $st.AiTitle = $e.AiTitle }; continue }
      if ($type -ceq 'summary') { if ($e.HasSummary) { $st.Summary = $e.Summary }; continue }
      if ($type -ceq 'custom-title') { if ($e.HasCustomTitle) { $st.Title = $e.CustomTitle }; continue }
      # typed while Claude works: written as this alone, never again as a user entry (233 of 233, 23 Dec 2026)
      if ($type -ceq 'attachment') { if ($line.Contains('"type":"queued_command"') -and $line.Contains('"origin":{"kind":"human"}')) { $st.Turns++ }; continue }
      $isUser = $type -ceq 'user'
      if (-not $isUser -and $type -cne 'assistant') { continue }
      $ofAgent = $run -and (Test-AgentLine $line $true)
      $side = $e.IsSidechain -or $ofAgent
      if ($isUser) {
        if (-not $st.Began -and $ts) { try { $st.Began = [datetime]$ts } catch {} }
        # the prompt cache's request time, as the extension keeps it: the latest main-thread user entry
        # (a prompt, a tool result, a compact summary) since the last recorded call
        if ($isSub -or -not $side) {
          $ut = Get-CacheStamp $ts
          if ($e.IsCompactSummary) { Set-CompactKind $st (ConvertFrom-CacheTime $ut) }
          if ([string]::CompareOrdinal($ut, $st.CacheReqAt) -gt 0) { $st.CacheReqAt = $ut }
        }
        if ($e.IsCompactSummary) { continue }   # machine-written summary, not a human turn
        # a tool_result content block, not the word: a prompt may well mention tool_result
        $isResult = $false
        foreach ($b in $e.Blocks) { if ($b.Type -ceq 'tool_result') { $isResult = $true; break } }
        if ($isResult) {   # a forked subagent's prompt comes in one entry with a result
          if ($isSub -and -not $st.TurnStart -and $ts) { try { $st.TurnStart = [datetime]$ts } catch {} }
          continue
        }
        # TURNS counts what the user sent: a typed prompt, a slash command, an image. Not what Claude Code writes in
        # their place: an entry it marks isMeta (a message from another session, a skill's text), a notification that a
        # task ended or the output of a slash or ! command (the entry is that alone: typed text after it is a prompt
        # that quotes one), and an interruption with nothing typed after it (the raw line: a quote inside a prompt's
        # text is escaped, so this matches the content itself).
        # TurnStart below moves on them too (Claude starts working on a notification as it does on a prompt), but not
        # on what comes in the middle of a turn: the text of a skill Claude loads, and a stop hook or a goal's check-in
        # sending it back to work.
        if (-not $e.IsMeta -and "$($e.ContentText)" -notmatch '(?s)^\s*(?:<(task-notification|(?:local-command|bash)-std(?:out|err))>(?>.*?</\1>)\s*)+$' -and
            $line -notmatch '"content":\[\{"type":"text","text":"\[Request interrupted by user[^"\\]*"\}\]') { $st.Turns++ }
        if (-not $st.First -and $null -ne $e.ContentText) {
          # Tags are kept, so a prompt that starts with one (a slash command, a task notification, a caveat) is not
          # the title: stripping them would retitle most sessions "/model ...".
          $f = ($e.ContentText -replace '\s+', ' ').Trim()
          # only accept something that reads like a human prompt
          if ($f.Length -ge 4 -and $f -notmatch '^[\[<{]' -and $f -notmatch 'toolu_|hook feedback|^Caveat:|^This session is being continued|^Another Claude session|^\[Request interrupted' -and $f -match '\p{L}{3}') { $st.First = $f }   # three letters in a row, any script ([a-zA-Z] left Hebrew, Chinese, Russian... untitled; marks between letters, as in Hindi, still break the run)
        }
        $midTurn = $e.IsMeta -and ($line.Contains('"sourceToolUseID":"') -or "$($e.ContentText)" -cmatch '^(?:Stop hook feedback|Goal check-in):')
        if ($ts -and -not $midTurn) {
          try {
            $st.TurnStart = [datetime]$ts
            # what the session had cost at each prompt: any one run's cost is read from them (Get-CostAt)
            if (-not $isSub) { $st.Prompts = @($st.Prompts) + @(@{ At = ([DateTimeOffset]$st.TurnStart).ToUnixTimeMilliseconds(); Cost = $st.Cost }) }
          } catch {}
        }
        continue
      }
      # an assistant entry: its tool calls are the tool_use blocks of its message
      foreach ($b in $e.Blocks) {
        if ($b.Type -cne 'tool_use' -or $ofAgent) { continue }
        $st.Tools++
        $n = [string]$b.Name
        if (-not $n) { continue }
        $st.ToolCounts[$n] = 1 + [int]$st.ToolCounts[$n]
        if (($n -ceq 'Bash' -or $n -ceq 'PowerShell') -and $ts) { $calls.Add(@{ Tool = $n; At = $ts; Id = [string]$b.Id; Key = $b.InputCommand }) }
        # The VS Code picker titles an otherwise-untitled session by the "summary" of its FIRST
        # outbound SendMessage, and keeps it when later messages are sent (verified 2026-09-14 against
        # sessions that sent a re-verdict: the picker kept the original). First wins.
        if ($n -ceq 'SendMessage' -and -not $st.MsgSummary) { $st.MsgSummary = [string]$b.InputSummary }
      }
      $model = [string]$e.Model
      # the thinking level goes with the model of the same entry: a reply that records none clears it
      # (a sidechain's reply in a main transcript is a subagent's: priced by its own model, not the session's)
      $own = $isSub -or -not $side
      if ($own -and $model -and $model -ne '<synthetic>') { $st.Model = $model; $st.Effort = ([string]$e.Effort).Trim() }
      if (-not $e.HasUsage) { continue }   # no usage object
      $id = [string]$e.Id
      $in = $e.InputTokens; $out = $e.OutputTokens; $cr = $e.CacheReadInputTokens; $cw = $e.CacheCreationInputTokens
      $cw1h = $e.Ephemeral1h; $cw5m = $e.Ephemeral5m
      # a reply's lines mostly say the same but for the block each holds: one that repeats the usage of the line before it changes nothing below
      $was = $usage; $usage = "$id|$model|$($st.Model)|$side|$in|$out|$cr|$cw|$cw1h|$cw5m|$($e.Speed)|$($e.InferenceGeo)|$($e.ServiceTier)"
      if ($id -and $usage -ceq $was -and $st.CacheAnchor) { continue }
      $factor = Get-PriceFactor ([string]$e.InferenceGeo) ([string]$e.ServiceTier)
      # the extension records no cache frame for a synthetic entry (an API error, a session limit, an
      # interrupt) or a sidechain one in the main thread; Update-CacheAnchor drops a call with no tokens
      if ($model -ne '<synthetic>' -and ($isSub -or -not $side)) {
        Update-CacheAnchor $st $ts $id $in $cr $cw $cw1h $cw5m $model ([string]$e.Speed) $factor
      }
      # the 5-minute writes, subtracted in decimal (exact for any two longs), then a double for the dollars: as doubles
      # the two counts round apart past 2^53, which loses or doubles a token; and [math]::Max(0, a long) takes the
      # long as an Int32, which throws past 2^31-1 and would leave the rest of the lines unread
      # (a 1-hour part larger than the write it splits counts only up to the write: real zeroed lines carry one)
      $cw5 = [double][math]::Max([decimal]0, [decimal]$cw - [decimal]$cw1h)
      $w1h = [double][math]::Max([decimal]0, [math]::Min([decimal]$cw1h, [decimal]$cw))
      # priced as the call was billed: at its speed's rates, times its geography's and service tier's factor
      $price = Get-Price $(if ($own -or -not $model) { $st.Model } else { $model }) (Get-PromptTokens $in $cr $cw) ([string]$e.Speed)
      $c = if ($price) { $factor * ([double]$in * $price.In + [double]$out * $price.Out + [double]$cr * $price.Read + $cw5 * $price.W5 + $w1h * $price.W1h) / 1e6 } else { 0.0 }
      # what the prompt cache saved on this call, at the same prices: each token read cost the read price instead
      # of the input price, and each token written cost its write price instead (peek's CACHE USE line)
      $sv = if ($price) { $factor * ([double]$cr * ($price.In - $price.Read) - $cw5 * ($price.W5 - $price.In) - $w1h * ($price.W1h - $price.In)) / 1e6 } else { 0.0 }
      # One reply is one call. Claude Code writes it as one line per content block, each with the usage so far, and
      # another reply's lines can come between them: a later line of a recent reply replaces its cost and output
      # (the last carries the final output_tokens). A reply can also come again much later, copied whole or with
      # every count 0 (1,816 such lines in 221 real transcripts, none with more output than the reply had): an id
      # counted before is not counted again, and a line with no tokens is no call. Ids are compared exactly.
      if ($st.SeenIds -isnot [Collections.Generic.HashSet[string]]) {   # a saved scan holds them as a list
        $st.SeenIds = [Collections.Generic.HashSet[string]]::new([string[]]@(@($st.SeenIds) | Where-Object { $_ }), [StringComparer]::Ordinal)
      }
      $call = $null
      if ($id) { foreach ($x in @($st.RecentCalls)) { if ($x.Id -ceq $id) { $call = $x; break } } }
      if (-not ($in -or $out -or $cr -or $cw)) { }   # no tokens: no call
      elseif ($call -and $out -lt $call.Out) { }   # a copy of an earlier line of the reply
      elseif ($call) {
        $st.Cost += $c - $call.Cost; $st.CacheSaved += $sv - $call.Saved; $st.OutTok += $out - $call.Out
        $call.Cost = $c; $call.Saved = $sv; $call.Out = $out
      } elseif (-not $id -or $st.SeenIds.Add($id)) {
        $st.InTok += $in; $st.CacheR += $cr; $st.CacheW += $cw; $st.Cost += $c; $st.CacheSaved += $sv; $st.OutTok += $out
        if ($price) { $st.PricedCalls++ } else { $st.UnpricedCalls++ }   # which calls CacheSaved covers: a call is priced when a row fits it, whatever it cost
        if ($id) { $rc = @($st.RecentCalls); if ($rc.Count -gt 7) { $rc = $rc[-7..-1] }; $st.RecentCalls = @($rc) + @(@{ Id = $id; Cost = $c; Saved = $sv; Out = $out }) }   # the last 8
      }
    }
    # the last 40 Bash / PowerShell calls, when each was made and of which command: used to tell whose a running job is (Split-Jobs)
    if ($calls.Count) {
      $last = @($calls | Select-Object -Last 40); foreach ($c in $last) { $c.Key = Get-CommandKey $c.Key }
      $st.ToolLog = @(@($st.ToolLog) + $last | Select-Object -Last 40)
    }
    # The regex reader skips the kinds it doesn't read (Read-EntryRx), but a newer entry of such a kind (a
    # progress entry, say) still has the session's cwd and branch: look back over those after the last one
    # read. CtopJson reads every entry above.
    if (-not $cs) {
      $rx = Get-JsonRx
      for ($li = $lines.Length - 1; $li -gt $cwdAt -or $li -gt $branchAt; $li--) {
        $line = $lines[$li]
        if ($line.Length -lt 20 -or $rx.Kind.IsMatch($line)) { continue }   # too short, or read above
        $m = $rx.Entry.Match($line)
        if (-not $m.Success) { continue }
        foreach ($f in @(@('cwd', 'Cwd'), @('gitBranch', 'GitBranch'))) {
          $x = $m.Groups[$f[0]]
          if (-not $x.Success -or ($f[0] -ceq 'cwd' -and $li -le $cwdAt) -or ($f[0] -ceq 'gitBranch' -and $li -le $branchAt)) { continue }
          $st[$f[1]] = if ($x.Length -lt 2 -or $x.Value[0] -ne [char]34) { '' } else { Get-JsonStr $x.Value }
          if ($f[0] -ceq 'cwd') { $cwdAt = $li } else { $branchAt = $li }
        }
      }
    }
  } catch {} finally { if ($fs) { $fs.Dispose() } }
  return $st
}

# The prompt cache, by the rule of the Claude Code extension for VS Code (anthropic.claude-code-2.1.323,
# webview/index.js, read 2026-11-13): anchored on the last model call (lines of one message keep the first
# one's time); 1h or 5m from that call's cache writes, the previous TTL when it only read the cache, unknown
# when it used none; a compaction makes it cold until a later call.
function Update-CacheAnchor($st, [string]$ts, [string]$id, [long]$in, [long]$cr, [long]$cw, [long]$w1h, [long]$w5m, [string]$model = '', [string]$speed = '', [double]$factor = 1.0) {
  $tok = Get-PromptTokens $in $cr $cw
  if ($tok -le 0) { return }   # the extension's recacheTokens is undefined: no frame, nothing changes
  # the frame's prompt is priced by this call's own model id: a later entry's (a sidechain call, an assistant entry
  # with no usage) sets no frame, and is not the model of this prompt. A line without a model keeps the
  # one known: a later line of the same call refines its usage, not its model, and a new call without one is priced
  # as the last call that wrote this thread's cache, not by a sidechain's model or the newest entry's
  if ($model) { $st.CacheModel = $model }
  # how this call was billed, its own: its speed, and its geography's and service tier's factor (Get-PriceFactor).
  # The next turn is priced as the call that set the cache was.
  $st.CacheSpeed = $speed; $st.CacheFactor = $factor
  $same = $id -and $id -ceq $st.CacheAnchorId
  $t = if (-not ($same -and $st.CacheAnchor)) { Get-CacheStamp $ts }
  if ($null -ne $t) {
    # anchored on the request when it came no later than the reply (the extension's eqt), else the reply; with
    # neither time, none: the extension's anchorAt is then undefined, and the cache unknown (not the last call's
    # anchor under this call's TTL)
    $req = [string]$st.CacheReqAt
    $st.CacheAnchor = if ($req -and (-not $t -or [string]::CompareOrdinal($req, $t) -le 0)) { $req } else { $t }
  }
  if (-not $same) { $st.CacheReqAt = '' }   # a new call: later user entries are the next request
  $st.CacheAnchorId = $id
  if ($cr + $cw -gt 0) { if ($w1h -gt 0) { $st.CacheTtl = '1h' } elseif ($w5m -gt 0) { $st.CacheTtl = '5m' } }
  else { $st.CacheTtl = '' }
  $st.RecacheTok = $tok
  if ($st.CacheCompactAt -and -not $same -and [string]::CompareOrdinal($t, $st.CacheCompactAt) -gt 0) { $st.CacheCompactAt = '' }
}
# A call's prompt (input + cache reads + cache writes), held within a long: counts that each fit in one can add
# up past it, and PowerShell then makes the sum a double, which a [long] refuses; in Update-Scan that would throw,
# and the rest of the lines read with it would never be read
function Get-PromptTokens([long]$in, [long]$cr, [long]$cw) {
  $s = [decimal]$in + $cr + $cw
  if ($s -gt [long]::MaxValue) { return [long]::MaxValue }
  if ($s -lt [long]::MinValue) { return [long]::MinValue }
  return [long]$s
}
# A time as the extension reads it (kE in webview/index.js, 2.1.330: Date.parse, NaN as none), in UTC, to the
# millisecond, for the one shape Claude Code writes: a whole date and time with seconds, an optional fraction (cut
# to milliseconds, as V8 cuts it) and an explicit zone, Z or +hh:mm / -hh:mm, nothing before or after it
# (2026-11-13T12:00:00.000Z; every timestamp in 159,656 sampled transcript lines, 2026-11-23). Anything else is
# no time: no anchor, request or compaction. V8 reads more (dates alone, no seconds, no zone in local time,
# 24:00, days past the month's end, lowercase t and z, legacy forms, other years); reading them would mean
# matching V8 exactly on local hours a DST change folds, a final newline ($ matches before it), a fraction past
# 24:00, and zone-less times that move on a reload (D22).
function ConvertFrom-CacheTime([string]$ts) {
  if (-not $ts -or $ts -cnotmatch '\A([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]+))?(Z|[+-][0-9]{2}:[0-9]{2})\z') { return $null }
  $m = $Matches
  $ms = if ($m[7]) { [int]($m[7] + '00').Substring(0, 3) } else { 0 }
  $off = 0
  if ($m[8] -cne 'Z') {
    $oh = [int]$m[8].Substring(1, 2); $om = [int]$m[8].Substring(4, 2)
    if ($oh -gt 23 -or $om -gt 59) { return $null }
    $off = ($oh * 60 + $om) * $(if ($m[8][0] -eq '-') { -1 } else { 1 })
  }
  # the date and time as written must exist (no 24:00, no 31 November), and so must the instant in UTC (.NET's range)
  try { return [datetime]::new([int]$m[1], [int]$m[2], [int]$m[3], [int]$m[4], [int]$m[5], [int]$m[6], $ms, [DateTimeKind]::Utc).AddMinutes(-$off) } catch { return $null }
}
# A cache time as it is kept: the instant ConvertFrom-CacheTime read, in one spelling (2026-11-13T12:00:00.000Z),
# so the saved scan state means the same instant whichever runtime reads it back
function Format-CacheTime([datetime]$t) { $t.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture) }
# An entry's time in that spelling, '' for none: two of them compare, as text (ordinal), as their times do. Nearly every
# entry has it so already, and to see that takes a tenth of the time that reading it does. (24:00 is no time here, as above:
# PowerShell 7.7's .NET takes it.)
function Get-CacheStamp([string]$ts) {
  if ($ts.Length -eq 24 -and $ts[23] -ceq 'Z' -and [string]::CompareOrdinal($ts, 11, '24', 0, 2) -lt 0) { try { $null = [datetime]::ParseExact($ts, "yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture); return $ts } catch {} }
  $t = ConvertFrom-CacheTime $ts
  if ($t) { Format-CacheTime $t } else { '' }
}
# warm / cold / unknown at $now, as the extension decides it. $act: anything with the Cache* fields.
function Get-CacheState($act, [datetime]$now) {
  if (-not $act) { return @{ Kind = 'unknown' } }
  $now = $now.ToUniversalTime()
  $tok = [long]$act.RecacheTok
  $c = ConvertFrom-CacheTime ([string]$act.CacheCompactAt)
  $ttl = [string]$act.CacheTtl
  $k = if ($act.CacheFactor) { [double]$act.CacheFactor } else { 1.0 }   # the price factor of the call that set the cache (Get-PriceFactor)
  $sp = [string]$act.CacheSpeed                                          # and its speed
  if ($c) {
    # the next turn caches the compacted conversation (the boundary's postTokens), at the TTL the last call before it used
    $cold = @{ Kind = 'cold'; Reason = 'compacted'; IdleMs = [math]::Max(0.0, ($now - $c).TotalMilliseconds); RecacheTokens = [long]$act.LastCompactPostTokens; Factor = $k; Speed = $sp }
    if ($ttl -in '1h', '5m') { $cold.Ttl = $ttl }
    return $cold
  }
  $a = ConvertFrom-CacheTime ([string]$act.CacheAnchor)
  if (-not $a -or $ttl -notin '1h', '5m') { return @{ Kind = 'unknown' } }
  $len = if ($ttl -eq '1h') { 3600000.0 } else { 300000.0 }
  $left = [math]::Min($len, $len - ($now - $a).TotalMilliseconds)   # Sort-Rows' cache key is this same calculation
  if ($left -gt 0) { return @{ Kind = 'warm'; Ttl = $ttl; MsLeft = $left; MinutesLeft = [math]::Ceiling($left / 60000); RecacheTokens = $tok; Anchor = $a; Factor = $k; Speed = $sp } }
  return @{ Kind = 'cold'; Reason = 'expired'; Ttl = $ttl; IdleMs = ($now - $a).TotalMilliseconds; RecacheTokens = $tok; Anchor = $a; Factor = $k; Speed = $sp }
}
function Format-CacheCell($state) {
  if (-not $state) { return '-' }
  switch ($state.Kind) { 'warm' { return "$($state.MinutesLeft)m" } 'cold' { return 'cold' } default { return '-' } }
}

# peek's CACHE line. The next turn's cost re-reads (warm) or re-writes (cold) the last call's whole prompt,
# at that model's cache-read or cache-write price for the TTL: an estimate without the new message itself.
# What the next turn pays to write the whole context back into the cache once it is cold: the last call's
# input + cache tokens at the TTL's write price; after a compaction, the compacted conversation (postTokens)
# at the write price of the TTL before it. $null when unknown (no cache, no TTL, no size recorded, unpriced model).
function Get-CacheColdDollars($state, [string]$model) {
  if (-not $state -or $state.Kind -eq 'unknown' -or $state.Ttl -notin '1h', '5m') { return $null }
  $tok = [long]$state.RecacheTokens
  if ($tok -le 0) { return $null }
  $p = Get-Price $model $tok ([string]$state.Speed)
  if (-not $p) { return $null }
  return (Get-CacheFactor $state) * $tok * $(if ($state.Ttl -eq '1h') { [double]$p.W1h } else { [double]$p.W5 }) / 1e6
}
function Get-CacheFactor($state) { if ($state.Factor) { [double]$state.Factor } else { 1.0 } }
# The model a row's CACHE is priced by: the transcript's own id (claude-opus-5-5), as COST is, not MODEL's
# shortened one (opus-5-5), so a -PricingFile rule on the id prices both; and the id of the call that set the
# cache (CacheModel), not the newest entry's: a later sidechain call or an assistant entry with no usage sets no
# cache, and would price it at another model's rate. The newest id, then MODEL, where there is none.
function Get-PriceModel($act) { if ($act.CacheModel) { [string]$act.CacheModel } elseif ($act.ModelId) { [string]$act.ModelId } else { [string]$act.Model } }
# The cold cost, the RECACHE column: $6.03, or whole dollars from $10 ($15, $120).
function Format-CacheCost($state, [string]$model) {
  $d = Get-CacheColdDollars $state $model
  if ($null -eq $d) { return '' }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  if ($d -lt 9.995) { return '$' + $d.ToString('0.00', $inv) }
  return '$' + [math]::Round($d).ToString('0', $inv)
}
function Format-CachePeek($state, [string]$model) {
  if (-not $state -or $state.Kind -eq 'unknown') { return 'unknown (no cache use recorded)' }
  if ($state.Reason -eq 'compacted') { return "doesn't cover the compacted conversation: the next turn re-caches it" }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $tok = [long]$state.RecacheTokens
  $tokText = "$([math]::Round($tok / 1000))K tokens"
  $p = if ($tok -gt 0) { Get-Price $model $tok ([string]$state.Speed) } else { $null }
  $cd = Get-CacheColdDollars $state $model
  $cold = '$' + $(if ($null -ne $cd) { $cd } else { 0.0 }).ToString('0.00', $inv)
  if ($state.Kind -eq 'warm') {
    $at = ([datetime]$state.Anchor).ToLocalTime().ToString('HH:mm:ss', $inv)
    $cost = if ($p) { ' ≈ $' + ((Get-CacheFactor $state) * $tok * [double]$p.Read / 1e6).ToString('0.00', $inv) + " warm, $cold cold" } else { '' }
    return "warm, $($state.MinutesLeft) min left ($($state.Ttl), last call $at) · next turn$cost ($tokText)"
  }
  $t = [math]::Max(0, [math]::Floor([double]$state.IdleMs / 60000))   # the extension's idle format
  $idle = if ($t -lt 60) { "${t}m" } elseif ($t -lt 1440) { "$([math]::Floor($t / 60))h $($t % 60)m" } else { "$([math]::Floor($t / 1440))d $([math]::Floor($t / 60) % 24)h" }
  $what = if ($tok -gt 0) { "about $tokText$(if ($p) { " ≈ $cold" })" } else { 'the conversation' }
  return "likely expired (idle $idle) · next turn re-caches $what"
}

# Read the tail of the transcript and summarize the last assistant action.
# Last complete lines from the end of a file, reading at most $bytes. The first (partial) line of
# the window is dropped unless the window started at byte 0.
function Read-TailLines([string]$path, [int]$bytes) {
  $fs = $null
  try {
    $fs = Open-Shared $path
    $len = $fs.Length
    if ($len -eq 0) { return @() }
    $start = [math]::Max(0, $len - $bytes)
    $null = $fs.Seek($start, 'Begin')
    $buf = New-Object byte[] ($len - $start)
    $n = $fs.Read($buf, 0, $buf.Length)
    $text = [Text.Encoding]::UTF8.GetString($buf, 0, $n)
    $parts = $text.Split("`n")
    if ($start -gt 0 -and $parts.Count -gt 1) { $parts = $parts[1..($parts.Count - 1)] }   # drop the cut line
    return @($parts | ForEach-Object { $_.TrimEnd("`r") } | Where-Object { $_.Length -gt 0 })
  } catch { return @() } finally { if ($fs) { $fs.Dispose() } }
}

# The thinking level (effort) Claude Code recorded on an assistant entry: its top-level "effort" ("high",
# "xhigh", …; Claude Code 2.1.332 writes it on every reply line, seen 2026-11-30; older transcripts have none),
# '' when there is none or it is not a string.
function Get-EntryEffort($obj) {
  $p = if ($obj) { $obj.PSObject.Properties['effort'] }
  if ($p -and $p.Value -is [string]) { return ([string]$p.Value).Trim() }
  return ''
}
# The thinking level a session ran at, cleaned of terminal codes and cut to 24 characters, as peek and the
# MODEL hover box show it; '' when the agent recorded none.
function Get-ThinkingLevel($act) {
  $e = if ($act) { (Get-PlainSessionText ([string]$act.Effort)).Trim() } else { '' }
  if ($e.Length -gt 24) { $e = (Limit-Chars $e 23) + [char]0x2026 }
  return $e
}
# Peek's THINKING line, under the CTX / MODEL line (on a line of its own, so the MODEL line keeps its width), or
# $null when there is no level.
# peek's CACHE USE line, for a Claude Code row: the share of the session's prompt tokens (input, cache reads and
# cache writes) that was read from the prompt cache, rounded down to a tenth (in decimal: exact for any three
# longs, so only a prompt read whole shows 100%); and what the cache saved at list price, net of what it cost to
# write (Update-Scan's CacheSaved: negative when the writes cost more than the reads saved), for a session with a
# priced call (one a price row fits, whatever it cost). When other calls had no price the dollars are not theirs,
# and the line says so before the amount.
# No line for a session with no prompt tokens. A count that is not a number (a row built by hand) is no count.
function Get-PeekCacheUseLine($act) {
  if (-not $act) { return $null }
  $n = @(foreach ($v in $act.CacheR, $act.InTok, $act.CacheW, $act.CacheSaved, $act.PricedCalls, $act.UnpricedCalls) {
    if ($v -is [int] -or $v -is [long] -or $v -is [decimal]) { [decimal]$v }
    elseif ($v -is [double] -and [math]::Abs($v) -lt 1e27) { [decimal]$v }   # (a double: a total read back from a saved scan)
    else { [decimal]0 }
  })
  $cr = [math]::Max([decimal]0, $n[0]); $all = $cr + [math]::Max([decimal]0, $n[1]) + [math]::Max([decimal]0, $n[2])
  if ($all -le 0) { return $null }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $pct = [math]::Floor(1000 * $cr / $all) / 10
  $line = "  CACHE USE    $($pct.ToString('0.#', $inv))% of the prompt read from the cache"
  if ($n[4] -gt 0) {
    $line += " · $(if ($n[5] -gt 0) { 'the calls with a price ' })saved ≈ $(if ($n[3] -lt 0) { '-' })`$$([math]::Abs($n[3]).ToString('N2', $inv)) at list price, net of cache writes"
  }
  $line
}
function Get-PeekThinkingLine($act) { $e = Get-ThinkingLevel $act; if ($e) { "  THINKING     $e" } else { $null } }
# Peek's line on the session whose command started this one.
function Get-PeekLauncher($r) {
  if (-not $r._Launcher) { return $null }
  $by = $r._LaunchedBy   # (of a run that ended before ctop started, its job is not known: Find-EndedLaunch)
  Peek-Block 'LAUNCHED BY' "$($r._Launcher)$(if ($by.JobPid) { ", from its job (pid $($by.JobPid)): $($by.Label)" })"
}
# Peek's lines on time, and TURNS, with $more after it. A subagent has no TURNS: you type to its session.
function Get-PeekTimeLines($r, [string]$more = '') {
  $idle = Get-PlainSessionText $r.IDLE; $turn = Get-PlainSessionText $r.TURN
  $to = if ($r._Agent -eq 'cline') { 'files' } elseif ($r._NoSave) { 'output' } else { 'transcript' }   # Cline's: its messages or its manifest, the later
  "  LAST WRITE   $(if ($idle -and $idle -ne '-') { "$idle ago, to its $to" } else { '-' })"
  "  TURN         $(if ($turn) { "$(Paint $turn (Cell-Color 'TURN' $r)) so far" } else { '-' })"
  if (-not $r._Parent) { "  TURNS        $((Get-PlainSessionText $r.TURNS).PadRight(7)) prompts and slash commands you sent$more" }
}
# Peek's page (Wrap-Page) in a window of $width by $height, the bottom line aside. Max: how many lines it can be scrolled.
function Fit-Peek([object[]]$lines, [int]$width, [int]$height) {
  $page = Wrap-Page $lines ($width - 1)   # what Write-Frame draws of a line
  $rows = [math]::Max(2, $height - 1)
  if ($page.Lines.Count -gt $rows) { Join-Thinking $page $lines ($width - 1) }
  $page.Max = [math]::Max(0, $page.Lines.Count - $rows)
  $page
}
# In a page too long for its window, the THINKING line goes onto the CTX / MODEL line above it, after the model, if the two take fewer
# lines so (Fold: which line, and what of it is THINKING's); else it stays, and peek scrolls.
function Join-Thinking($page, [object[]]$lines, [int]$cells) {
  $t = -1
  for ($k = 0; $k -lt $lines.Count; $k++) { if ($lines[$k] -is [string] -and $lines[$k].StartsWith('  THINKING     ')) { $t = $k; break } }
  if ($t -lt 1 -or $lines[$t - 1] -isnot [string]) { return }
  # (as Copilot CLI's peek shows it: "(high effort)" after the model, before BRANCH)
  $add = ' (' + ($lines[$t].Trim() -replace '^THINKING\s+', '') + ' effort)'
  $m = $lines[$t - 1]; $at = $m.IndexOf('      BRANCH '); if ($at -lt 0) { $at = $m.Length }
  $one = @(Wrap-Line $m.Insert($at, $add) $cells)
  $from = $page.Of.IndexOf($t - 1); $n = $page.Of.LastIndexOf($t) - $from + 1   # the two lines, as drawn
  if ($one.Count -ge $n) { return }
  foreach ($l in 'Lines', 'Of', 'At') { $page[$l].RemoveRange($from, $n) }
  foreach ($l in $one) { $page.Lines.Insert($from, $l.Line); $page.Of.Insert($from, $t - 1); $page.At.Insert($from, $l.At); $from++ }
  $page.Fold = @{ Of = $t - 1; At = (Strip-Ansi $m.Substring(0, $at)).Length; Length = $add.Length }
}
# Peek's ACTIVITY line, with what each of $signs means. No-break spaces keep the samples together (a blank is one too), and each
# sign beside its words, where the line is wrapped.
function Get-PeekActivityLine($r, [string[]]$signs) {
  $keep = { param([string]$s) Paint-Spark ($s.Replace(' ', [string][char]0xA0)) }
  "  ACTIVITY     $(& $keep (Get-PlainSessionText $r.ACTIVITY))   ($(@(foreach ($s in $signs) { & $keep $s }) -join '  '), 1 char = 2 s, newest right)"
}
# Whether a transcript line is a prompt: a user entry that is no tool's result, nor one Claude Code writes in your place
# (a task notification, another session's message). By the entry's own type: a call's input can hold "type":"user" too.
function Test-PromptLine([string]$line) {
  if (-not $line.Contains('"type":"user"') -or $line.Contains('"tool_result"')) { return $false }
  try { $o = $line | ConvertFrom-Json } catch { return $false }
  return ($o.type -eq 'user' -and -not $o.isMeta -and [string]$o.message.content -notmatch '^\s*<task-notification>')
}
function Get-LastAction([System.IO.FileInfo]$file, [string]$sessionId) {
  $out = [ordered]@{ State = '-'; NoteOnly = $false; Last = '-'; LastFull = ''; Questions = @(); OpenCalls = @(); ToolLog = @(); Handback = $false; Synthetic = $null; SysError = $false; Cwd = ''; GitBranch = ''; ToolMix = ''; Compacts = 0; LastCompactAt = $null; LastCompactTrigger = ''; LastCompactPreTokens = 0; Turns = '-'; Model = '-'; Ctx = '-'; Tools = '-'; TurnStart = $null; Cost = 0.0; InTok = 0; OutTok = 0; CacheR = 0; CacheW = 0; CacheAnchor = ''; CacheTtl = ''; RecacheTok = 0; CacheCompactAt = ''; LastCompactPostTokens = 0; Effort = '' }
  if (-not $file) { return $out }
  $stamp = $script:TailCache[$sessionId]
  # the same file, unchanged: a session's transcript can become another file (it follows the cwd)
  if ($stamp -and $stamp.Path -ceq $file.FullName -and $stamp.Length -eq $file.Length -and $stamp.Write -eq $file.LastWriteTimeUtc) {
    if ($script:ScanCache[$sessionId]) { $script:ScanCache[$sessionId].Used = [datetime]::UtcNow.Ticks }   # in use: its title is read there
    return $stamp.Result
  }
  # Read the tail by BYTES, not lines: Get-Content -Tail on a large transcript whose single lines
  # can be hundreds of KB costs seconds. 256 KB covers the newest few entries; if no two complete
  # lines fit (one giant tool result), retry once with a bigger window.
  # STATE heuristic from the newest line (undocumented transcript shape):
  #   user line          -> Claude's turn, nothing emitted yet        = thinking
  #   assistant+tool_use -> tool running or awaiting permission       = working
  #   assistant text     -> turn finished, waiting on you             = idle
  # The newest prompt/reply can sit behind a wall of other entries: a new subagent's transcript is
  # its prompt followed by ~10 setup attachments (environment, skill_listing, prompt_snapshot, …;
  # seen 2026-10-27), which can fill a 256 KB tail. So widen until the window holds a user or
  # assistant line, or covers the whole file; and an assistant line, when the newest is a user line: the results of
  # calls made together can fill the window alone.
  # A subagent's records in its session's transcript, or in a run's output, say nothing of what the session does.
  $lastObj = $null; $lines = @(); $run = $file.Run
  foreach ($win in 262144, 4194304, 16777216) {
    $lines = @(Read-TailLines $file.FullName $win)
    if ($run) { $lines = @(Select-RunLines $lines $run) }
    # (none has one, as a rule, and one look at them all says so: a call for each took 3 to 6 ms, 23 Dec 2026)
    if ($run -or ($sessionId -notlike 'sub:*' -and ($lines -match '"isSidechain":true'))) { $lines = @(foreach ($ln in $lines) { if (-not (Test-AgentLine $ln ([bool]$run))) { $ln } }) }
    for ($j = $lines.Count - 1; $j -ge 0; $j--) {
      $ln = $lines[$j]
      if (-not ($ln.Contains('"type":"user"') -or $ln.Contains('"type":"assistant"'))) { continue }   # cheap: no JSON parse of big attachments
      try { $lastObj = $ln | ConvertFrom-Json } catch { continue }
      if ($lastObj -and ($lastObj.type -in 'user','assistant')) { break }
      $lastObj = $null
    }
    if (($lastObj -and ($lastObj.type -eq 'assistant' -or @($lines -match '"type":"assistant"'))) -or $win -ge $file.Length) { break }
  }
  if (-not $lines) { return $out }
  $interrupted = $false
  if ($lastObj) {
    if ($lastObj.type -eq 'user') {
      # Claude Code records a stop (Esc, or TaskStop on a subagent) as a user line
      # "[Request interrupted by user]" (or "... for tool use"). Nothing answers it: the agent has
      # stopped, so it must not read as about-to-reply. Seen 2026-10-18 on a TaskStop-killed subagent.
      $uc = $lastObj.message.content
      $utext = if ($uc -is [string]) { $uc } else { (@($uc) | Where-Object { $_.type -eq 'text' } | Select-Object -Last 1).text }
      $interrupted = [string]$utext -match '^\s*\[Request interrupted by user'
      $out.State = if ($interrupted) { 'idle' } else { 'thinking' }
      # thinking only because task notifications landed after a finished reply, untaken by an idle session (seen
      # 14 Dec 2026): newer than the newest reply are notifications alone, and that reply called no tool
      if (-not $interrupted) {
        for ($j = $lines.Count - 1; $j -ge 0; $j--) {
          $ln = $lines[$j]
          if (-not ($ln.Contains('"type":"user"') -or $ln.Contains('"type":"assistant"'))) { continue }
          try { $o = $ln | ConvertFrom-Json } catch { break }
          $oc = $o.message.content
          if ($o.type -eq 'user') { if ($oc -is [string] -and $oc -match '^\s*<task-notification>') { continue } else { break } }
          if ($o.type -eq 'assistant') { $out.NoteOnly = ($oc -isnot [string]) -and -not ($oc | Where-Object { $_.type -eq 'tool_use' }) -and [bool]($oc | Where-Object { $_.type -eq 'text' }) }
          break
        }
      }
    }
    else {
      $c = $lastObj.message.content
      $hasTool = ($c -isnot [string]) -and ($c | Where-Object { $_.type -eq 'tool_use' })
      # Claude Code writes each block of a reply as its own line. A turn never ends on a thinking
      # block (a reply ends in text or a tool call), so a thinking-only newest line = mid-reply.
      $onlyThinking = ($c -isnot [string]) -and @($c).Count -gt 0 -and -not ($c | Where-Object { $_.type -notin 'thinking', 'redacted_thinking' })
      $out.State = if ($hasTool) { 'working' } elseif ($onlyThinking) { 'thinking' } else { 'idle' }
    }
  }

  # Walk backwards to the newest assistant entry with content.
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    $obj = $null
    if (-not $lines[$i].Contains('"type":"assistant"')) { continue }   # skip parsing attachments and results
    try { $obj = $lines[$i] | ConvertFrom-Json } catch { continue }
    if (-not $obj) { continue }
    if ($obj.type -ne 'assistant') { continue }
    $msg = $obj.message
    # Claude Code writes some assistant messages itself (usage-limit notices, API errors) with
    # model "<synthetic>" and no API call behind them. Never show that as the model.
    if ($null -eq $out.Synthetic) { $out.Synthetic = ($msg.model -eq '<synthetic>') }
    if ($msg.model -and $msg.model -ne '<synthetic>' -and $out.Model -eq '-') { $out.Model = ($msg.model -replace '^claude-', ''); $out.ModelId = [string]$msg.model; $out.Effort = Get-EntryEffort $obj }
    if ($msg.usage -and $out.Ctx -eq '-') {
      $u = $msg.usage
      $ctx = [long]0
      # a count no long holds is none, as the scan reads it: the cast would throw, and under -ErrorAction Stop
      # take the whole last action with it
      foreach ($k in 'input_tokens','cache_read_input_tokens','cache_creation_input_tokens') { if ($u.$k) { try { $ctx += [long]$u.$k } catch { } } }
      if ($ctx -gt 0) { $out.Ctx = [math]::Round($ctx / 1000) }
    }
    $content = $msg.content
    if (-not $content) { continue }
    # content may be a string or an array of blocks
    if ($content -is [string]) { $t = ((Get-PlainSessionText $content) -replace '\s+', ' ').Trim(); $out.LastFull = 'text: ' + $t; $out.Last = 'text: ' + (Get-LastPreview $t); break }
    $tool = $content | Where-Object { $_.type -eq 'tool_use' } | Select-Object -Last 1
    # A reply can make several calls at once, in one line or (as Claude Code writes them) one line per
    # block, all with the reply's message id.
    $calls = [Collections.Generic.List[object]]::new()   # the reply's calls, newest first
    foreach ($c in @($content)) { if ($c.type -eq 'tool_use') { $calls.Insert(0, @{ Call = $c; At = $i; Time = $obj.timestamp }) } }
    if ($msg.id) {
      $idText = '"id":"' + [string]$msg.id + '"'
      for ($b = $i - 1; $b -ge 0; $b--) {
        $lb = $lines[$b]
        if ($lb.Contains('"type":"user"') -and $lb.Contains('"tool_result"')) { continue }
        if (Test-PromptLine $lb) { break }   # an earlier turn
        if (-not $lb.Contains('"type":"assistant"')) { continue }
        if (-not $lb.Contains($idText)) { break }   # another reply (checked as text: no parse of other lines)
        $ob = $null; try { $ob = $lb | ConvertFrom-Json } catch { continue }
        if ([string]$ob.message.id -ne [string]$msg.id) { break }
        $n = $calls.Count
        foreach ($c in @($ob.message.content)) { if ($c.type -eq 'tool_use') { $calls.Insert($n, @{ Call = $c; At = $b; Time = $ob.timestamp }) } }
      }
    }
    # Those still open: running, queued, or waiting for you. A call is open until a newer entry is its result (the API
    # ties every result to its call's id; a background call gets one as it starts) or a prompt: of 10 calls that had a
    # prompt before a result, 8 never got one (1,058 transcripts, 23 Dec 2026).
    $open = @(if (-not $interrupted) {
      foreach ($a in $calls) {
        $idRx = '"tool_use_id"\s*:\s*"' + [regex]::Escape([string]$a.Call.id) + '"'; $ended = $false
        for ($k = $a.At + 1; $k -lt $lines.Count -and -not $ended; $k++) {
          $ended = $lines[$k].Contains('"type":"user"') -and ((Test-PromptLine $lines[$k]) -or ($a.Call.id -and $lines[$k] -match $idRx))
        }
        if (-not $ended) { $a }
      }
    })
    $out.OpenCalls = @(foreach ($a in $open) { @{ Id = [string]$a.Call.id; Tool = [string]$a.Call.name; Cmd = [string]$a.Call.input.command; At = $(try { ([datetime]$a.Time).ToUniversalTime() } catch { $null }) } })
    # What the session does now: a question that waits is what matters to you, whatever came after it. Else, when a
    # call's result is the newest entry, a call beside it that is still open: the model goes on once all have theirs.
    $asks = $open | Where-Object { $_.Call.name -eq 'AskUserQuestion' } | Select-Object -First 1
    if ($asks) { $tool = $asks.Call }
    elseif ($open -and $out.State -eq 'thinking' -and $lastObj.type -eq 'user') { $tool = $open[0].Call; $out.State = 'working' }
    if ($tool -and $tool.name -eq 'SubagentHandback') {
      # Claude Code >= 2.1.271: a subagent delivers its report through SubagentHandback, then stops.
      # The report is in input.message. It can hand back again later (e.g. when background work it
      # started finishes), so this means stopped-for-now, exactly like a text ending.
      $out.Handback = $true; $hbAt = $i
      $t = (Get-PlainSessionText $tool.input.message) -replace '\s{2,}', ' '
      $out.LastFull = ('handback: ' + $t).Trim()
      $out.Last = if ($out.LastFull.Length -gt 130) { (Limit-Chars $out.LastFull 129) + '…' } else { $out.LastFull }
      break
    }
    if ($tool -and $tool.name -eq 'AskUserQuestion') {
      # A question for you, from the tool's own input (questions[]: question, header, options[] of label /
      # description, multiSelect); asks: while it waits, asked: once answered.
      $qs = @(foreach ($q in @($tool.input.questions)) {
        if (-not $q) { continue }
        @{ Text = (Clean ([string]$q.question)); Header = (Clean ([string]$q.header)); Multi = [bool]$q.multiSelect
           Options = @(foreach ($op in @($q.options)) { if ($op) { (Clean ([string]$op.label)) + $(if ($op.description) { ': ' + (Clean ([string]$op.description)) }) } }) }
      })
      $verb = if ($asks) { 'asks' } else { 'asked' }
      $first = if ($qs) { $qs[0].Text } else { '(question not recorded)' }
      $out.LastFull = "${verb}: " + $(if ($qs) { ($qs | ForEach-Object { $_.Text }) -join ' / ' } else { $first })
      $out.Last = "${verb}: " + (Limit-Chars $first 110) + $(if ($qs.Count -gt 1) { " (+$($qs.Count - 1) more)" })
      if ($asks) { $out.Questions = $qs; $out.State = 'working' }   # as when the question is the newest entry
      break
    }
    if ($tool) {
      $arg = ''; $keepTail = $false
      foreach ($k in 'file_path','path','command','pattern','query','description','prompt') {
        if ($tool.input.$k) { $arg = [string]$tool.input.$k; $keepTail = ($k -in 'file_path','path'); break }
      }
      $arg = (Get-PlainSessionText $arg) -replace '\s{2,}', ' '
      $name = Get-PlainSessionText $tool.name; $out.LastFull = "$name $arg".Trim()
      if ($arg.Length -gt 120) { $arg = if ($keepTail) { '…' + (Last-Chars $arg 119) } else { (Limit-Chars $arg 119) + '…' } }
      $out.Last = "$name $arg".Trim()
      break
    }
    $text = ($content | Where-Object { $_.type -eq 'text' } | Select-Object -Last 1).text
    if ($text) { $t = ((Get-PlainSessionText $text) -replace '\s+', ' ').Trim(); $out.LastFull = 'text: ' + $t; $out.Last = 'text: ' + (Get-LastPreview $t); break }
  }
  # the newest model entry handed back its report: the agent has stopped, whatever was logged after it
  # ...unless its spawner has since sent it a new message (SendMessage to a stopped agent resumes
  # it; seen 2026-10-19). What follows a handback on its own is only the handback's tool_result,
  # so: a later user line with real content (text, not a tool_result) = resumed, keep the live state.
  $resumed = $false
  if ($out.Handback) {
    for ($j = $hbAt + 1; $j -lt $lines.Count; $j++) {
      $o3 = $null; try { $o3 = $lines[$j] | ConvertFrom-Json } catch { continue }
      if (-not $o3 -or $o3.type -ne 'user' -or $o3.isMeta) { continue }
      $c3 = $o3.message.content
      $hasText = if ($c3 -is [string]) { [bool]$c3.Trim() } else { [bool](@($c3) | Where-Object { $_.type -ne 'tool_result' }) }
      if ($hasText) { $resumed = $true; break }
    }
    if (-not $resumed) { $out.State = 'idle' }
    else { $out.Last = 'resumed · after ' + $out.Last; $out.LastFull = 'resumed · after ' + $out.LastFull }
  }
  if ($interrupted) { $out.Last = 'interrupted · was ' + $out.Last; $out.LastFull = 'interrupted · was ' + $out.LastFull }
  $sc = Update-Scan $file $sessionId
  $out.Turns = $sc.Turns; $out.Tools = $sc.Tools; $out.TurnStart = $sc.TurnStart; $out.Began = $sc.Began; $out.Prompts = $sc.Prompts
  $out.Cost = $sc.Cost; $out.CacheSaved = $sc.CacheSaved; $out.PricedCalls = $sc.PricedCalls; $out.UnpricedCalls = $sc.UnpricedCalls; $out.InTok = $sc.InTok; $out.OutTok = $sc.OutTok; $out.CacheR = $sc.CacheR; $out.CacheW = $sc.CacheW
  $out.Cwd = $sc.Cwd
  $out.ToolLog = @($sc.ToolLog)
  $out.GitBranch = $sc.GitBranch
  $out.Compacts = $sc.Compacts; $out.LastCompactAt = $sc.LastCompactAt; $out.LastCompactTrigger = $sc.LastCompactTrigger; $out.LastCompactPreTokens = $sc.LastCompactPreTokens
  $out.LastCompactKind = $sc.LastCompactKind; $out.LastCompactIdle = $sc.LastCompactIdle; $out.LastCompactLeft = $sc.LastCompactLeft
  $out.CacheAnchor = $sc.CacheAnchor; $out.CacheTtl = $sc.CacheTtl; $out.RecacheTok = $sc.RecacheTok; $out.CacheCompactAt = $sc.CacheCompactAt; $out.CacheModel = $sc.CacheModel; $out.CacheSpeed = $sc.CacheSpeed; $out.CacheFactor = $sc.CacheFactor; $out.LastCompactPostTokens = $sc.LastCompactPostTokens
  $out.ToolMix = ($sc.ToolCounts.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ' · '
  # newest message was synthetic: its zero usage must not mask the context size; take CTX from
  # the newest real assistant entry in the tail
  if ($out.Synthetic -and $out.Ctx -eq '-') {
    for ($j = $lines.Count - 1; $j -ge 0; $j--) {
      $o2 = $null; try { $o2 = $lines[$j] | ConvertFrom-Json } catch { continue }
      if (-not $o2 -or $o2.type -ne 'assistant' -or $o2.message.model -eq '<synthetic>' -or -not $o2.message.usage) { continue }
      $u2 = $o2.message.usage; $c2 = [long]0
      foreach ($k in 'input_tokens','cache_read_input_tokens','cache_creation_input_tokens') { if ($u2.$k) { try { $c2 += [long]$u2.$k } catch { } } }
      if ($c2 -gt 0) { $out.Ctx = [math]::Round($c2 / 1000); break }
    }
  }
  # newest message was synthetic: fall back to the last REAL model the scanner saw
  # (with the thinking level the scan read from that same reply)
  if ($out.Model -eq '-' -and $sc.Model -and $sc.Model -ne '-') { $out.Model = ($sc.Model -replace '^claude-', ''); $out.ModelId = [string]$sc.Model; $out.Effort = [string]$sc.Effort }
  $out.Synthetic = [bool]$out.Synthetic
  # a Claude-Code-written notice that the turn could not run: usage limit or API error
  $out.SysError = $out.Synthetic -and ($out.LastFull -match '(?i)limit|error|overloaded|unavailable|too long|credit')
  $script:TailCache[$sessionId] = @{ Path = $file.FullName; Length = $file.Length; Write = $file.LastWriteTimeUtc; Result = $out }
  return $out
}

# Resolve the claude executable once. On Windows an npm install may give a .cmd shim,
# which has to go through cmd.exe; the native installer gives claude.exe. It may be missing: VS Code alone
# runs Claude through its own Claude agent, which leaves no claude command. Then ctop reads Claude Code's
# live-session registry itself (Read-SessionRegistry).
$script:ClaudeCmd = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source

# Git branch of a directory, read from .git/HEAD without spawning git. Follows the
# "gitdir: <path>" pointer file that worktrees use. Cached per cwd per roster poll.
$script:BranchCache = [hashtable]::new([StringComparer]::Ordinal)
# What .git/HEAD would say in a repository that keeps its refs in reftables, where that file is a stub: the HEAD record of
# the newest table that has one (git's reftable.adoc, "Layout" and "ref record"). A record is 0 (HEAD's name shares nothing
# with the one before), the name's length and the value's type in one byte, the name, a varint, then the value: a ref name
# behind its length, or a commit id. HEAD sorts before refs/, so it is in the table's first 4 KB.
function Read-ReftableHead([string]$dir) {
  $latin1 = [Text.Encoding]::GetEncoding(28591)
  $tables = @((Read-SharedText (Join-Path $dir 'tables.list')).Split("`n") | Where-Object { $_ })   # the newest is last
  for ($i = $tables.Count - 1; $i -ge 0; $i--) {
    $b = [byte[]]::new(4096)
    $fs = Open-Shared (Join-Path $dir $tables[$i]); try { $n = $fs.Read($b, 0, $b.Length) } finally { $fs.Dispose() }
    $t = $latin1.GetString($b, 0, $n)
    if ($t -cmatch '\x00\x23HEAD[\x80-\xFF]*[\x00-\x7F][\x80-\xFF]*[\x00-\x7F](refs/[^\x00-\x1F]+)') { return 'ref: ' + $Matches[1] }
    $idBytes = if ($b[4] -eq 2) { 32 } else { 20 }   # version 2: a SHA-256 repository
    if ($t -cmatch "\x00[\x21\x22]HEAD[\x80-\xFF]*[\x00-\x7F]([\s\S]{$idBytes})") { return -join ($latin1.GetBytes($Matches[1]) | ForEach-Object { $_.ToString('x2') }) }
  }
}
# The git directory that a linked worktree's own, $dir, shares with its main repository, from its commondir file (git worktree add
# writes it); '' where that cannot be read.
function Get-CommonGitDir([string]$dir) {
  try {
    $c = (Read-SharedText (Join-Path $dir 'commondir')) -replace '[\r\n]+\z', ''; if (-not $c) { return '' }
    [IO.Path]::GetFullPath($(if ([IO.Path]::IsPathRooted($c)) { $c } else { Join-Path $dir $c }))
  } catch { '' }
}
function Get-GitInfo([string]$dir) {
  $none = @{ Branch = '-'; Worktree = $false; Main = '' }
  if (-not $dir) { return $none }
  if ($script:BranchCache.ContainsKey($dir)) { return $script:BranchCache[$dir] }
  $result = $none
  try {
    $d = $dir
    while ($d -and -not (Test-Path -LiteralPath (Join-Path $d '.git'))) { $d = Split-Path -Parent $d }
    if ($d) {
      $g = Join-Path $d '.git'
      $wt = $false; $main = ''
      $headFile = if (Test-Path -LiteralPath $g -PathType Leaf) {
        # .git is a pointer file "gitdir: <dir>": a linked worktree's dir has a commondir file; a submodule's, under
        # the superproject's .git/modules/, has none: it is the submodule's own repository, not a worktree, whatever its path.
        # The main repository is named as git worktree list names it: by its folder, or by its git directory where that is no .git
        $ptr = ([string]$(try { Read-SharedText $g -FirstLine } catch { '' })) -replace '^gitdir:\s*', ''
        if (-not [IO.Path]::IsPathRooted($ptr)) { $ptr = Join-Path $d $ptr }
        $wt = [bool]$ptr -and (Test-Path -LiteralPath (Join-Path $ptr 'commondir') -PathType Leaf)
        if ($wt) { $common = Get-CommonGitDir $ptr; $main = $common -replace '[\\/]\.git\z', '' }
        Join-Path $ptr 'HEAD'
      } else { Join-Path $g 'HEAD' }
      # a HEAD that is held, empty or too short gives branch '-' and keeps the worktree .git named above.
      # (none reaches a Substring that could throw: the catch below would drop Worktree)
      # Only what git takes as HEAD gives a branch, read as git reads it (setup.c validate_headref, then
      # refs/files-backend.c parse_loose_ref_contents and refs.c check_refname_format; checked against git
      # 2.56.1): the whole file, its trailing whitespace dropped, ended by a NUL if it has one. Whitespace is
      # git's own isspace, the bytes space, tab, LF and CR: not \v, \f or U+00A0. "ref:", whitespace, then a
      # target that is a valid ref name under refs/: refs/heads/<name> shows the name, another ref is shown
      # whole. Or a commit id of exactly the repository's hash width (its first 7), then the end or whitespace.
      # Anything else, such as "ref: refs/heads/" during a git operation, is '-' like an unreadable HEAD, so a
      # cached gone row asks again.
      $branch = '-'
      try {
        if (Test-Path -LiteralPath $headFile) {
          $fs = Open-Shared $headFile
          try { $ms = [IO.MemoryStream]::new(); $fs.CopyTo($ms); $b = $ms.ToArray() } finally { $fs.Dispose() }
          $n = $b.Length
          while ($n -gt 0 -and $b[$n - 1] -in 32, 9, 10, 13) { $n-- }
          $z = [Array]::IndexOf($b, [byte]0); if ($z -ge 0 -and $z -lt $n) { $n = $z }
          $latin1 = [Text.Encoding]::GetEncoding(28591)   # one character per byte: the checks below are git's, on bytes
          $h = $latin1.GetString($b, 0, $n)
          if ($h -ceq 'ref: refs/heads/.invalid') { $h = [string](Read-ReftableHead (Join-Path (Split-Path -Parent $headFile) 'reftable')) }
          if ($h.StartsWith('ref:', [StringComparison]::Ordinal)) {
            $t = $h.Substring(4).TrimStart([char[]](32, 9, 10, 13))
            # check_refname_format: no control character, space, ~ ^ : ? * [ \ or DEL; no "..", "@{" or "//";
            # no part starting with "." or ending in ".lock"; not ending in "/" or "."
            if ($t.StartsWith('refs/', [StringComparison]::Ordinal) -and
                $t -cnotmatch '[\x00-\x20\x7F~^:?*\[\\]|\.\.|@\{|//|/\z|\.\z|/\.|\.lock(?:/|\z)') {
              $t = [Text.Encoding]::UTF8.GetString($latin1.GetBytes($t))
              $branch = if ($t.StartsWith('refs/heads/', [StringComparison]::Ordinal)) { $t.Substring(11) } else { $t }
            }
          } elseif ($h -cmatch '^[0-9a-fA-F]{40}') {   # detached: 40 hex for SHA-1, 64 for SHA-256
            # extensions.objectformat in the config of the common directory (a linked worktree's gitdir names it
            # in its commondir file); read only here. A config that can't be read means SHA-1.
            $w = 40
            try {
              $cd = if ($wt) { $common } else { Split-Path -Parent $headFile }
              $sec = ''
              foreach ($l in ((Read-SharedText (Join-Path $cd 'config')) -split '\r?\n')) {
                if ($l -match '^\s*\[') { $sec = if ($l -match '^\s*\[\s*([A-Za-z0-9.-]+)\s*\]') { $Matches[1].ToLowerInvariant() } else { '' } }
                elseif ($sec -eq 'extensions' -and $l -cmatch '^\s*(?i:objectformat)\s*=\s*("?)([^";#\s]*)\1\s*(?:[;#].*)?$') {
                  $w = if ($Matches[2] -ceq 'sha256') { 64 } else { 40 }
                }
              }
            } catch {}
            if ($h -cmatch "^[0-9a-fA-F]{$w}(?:[ \t\n\r]|\z)") { $branch = $h.Substring(0, 7) }
          }
        }
      } catch {}
      $result = @{ Branch = $branch; Worktree = $wt; Main = $main; Head = $headFile }   # Head: what a cached gone row looks at again (Build-Rows)
    }
  } catch {}
  $script:BranchCache[$dir] = $result
  return $result
}

# ---- activity history (sparkline) -------------------------------------------------
# One sample every 2 s per row: █ working  ▒ thinking  · idle  (space) unknown. 20 samples = 40 s.
$script:History = @{}
$script:HistoryAt = [datetime]::MinValue
$script:SparkLen = 20
$script:CompactSeen = @{}
function Add-Sample([string]$key, [string]$state, [int]$compacts = 0) {
  $ch = switch -Wildcard ($state) { 'working' {'█'} 'thinking' {'▒'} 'idle' {'·'} 'waiting*' {'▁'} 'awaiting*' {'░'} 'polling' {'░'} default {' '} }
  # a compaction since the last sample is drawn as ▼ in that slot
  $prev = $script:CompactSeen[$key]
  if ($null -ne $prev -and $compacts -gt $prev) { $ch = '▼' }
  $script:CompactSeen[$key] = $compacts
  $h = $script:History[$key]; if (-not $h) { $h = '' }
  $h += $ch
  if ($h.Length -gt $script:SparkLen) { $h = $h.Substring($h.Length - $script:SparkLen) }
  $script:History[$key] = $h
}

# Subagent sidecar metadata: <agent>.meta.json next to the transcript
# (observed: agentType, description, toolUseId, spawnDepth). Cached per path — but only once it
# has been read: the sidecar can appear after the transcript, or be mid-write (unreadable / partial
# JSON) on first sight. A miss is retried at most every 2 s instead of being remembered forever.
# Claude Code rewrites the sidecar when the agent ends, adding "finished": true (seen 2026-10-21:
# true on every stopped agent of a 35-agent run, absent on the one still running), so a cached copy
# is re-read whenever the file's write time changes (one stat per agent per tick).
$script:MetaCache = @{}; $script:MetaMiss = @{}; $script:MetaWrite = @{}
$script:AgentBorn = @{}   # a subagent with no transcript -> when its sidecar was first made (Build-Rows)
function Get-MetaPath([System.IO.FileInfo]$sf) { [IO.Path]::ChangeExtension($sf.FullName, '.meta.json') }
function Get-SubagentMeta([System.IO.FileInfo]$sf) {
  $mp = Get-MetaPath $sf
  $w = [IO.File]::GetLastWriteTimeUtc($mp)   # 1601-01-01 when the file doesn't exist
  if ($script:MetaCache.ContainsKey($mp) -and $script:MetaWrite[$mp] -eq $w) { return $script:MetaCache[$mp] }
  if (-not $script:MetaCache.ContainsKey($mp) -and $script:MetaMiss.ContainsKey($mp) -and -not (Test-Waited $script:MetaMiss[$mp] 2)) { return $null }
  $m = $null
  try {
    if ($w.Year -gt 1601) { $m = Read-SharedText $mp | ConvertFrom-Json -ErrorAction Stop }
    # rows are indented by it: one that is no small whole number would stop ctop
    if ($m.spawnDepth) { $m.spawnDepth = if ([string]$m.spawnDepth -match '^\d\d?$') { [int]$Matches[0] } }
  } catch { $m = $null }
  if ($m) { $script:MetaCache[$mp] = $m; $script:MetaWrite[$mp] = $w; $script:MetaMiss.Remove($mp) }
  elseif ($script:MetaCache.ContainsKey($mp)) { return $script:MetaCache[$mp] }   # mid-rewrite: keep the last good copy
  else { $script:MetaMiss[$mp] = Get-Date }
  return $m
}
# Stopped by Claude Code's own record: finished:true, and nothing written to the transcript since
# the sidecar was (a stopped agent that is sent a new message resumes: its transcript then grows
# past the sidecar's time, and the transcript decides again).
function Test-Finished([System.IO.FileInfo]$sf, $meta) {
  if (-not $meta -or $meta.finished -ne $true) { return $false }
  $mw = $script:MetaWrite[(Get-MetaPath $sf)]
  return ($mw -and $sf.LastWriteTimeUtc -le $mw.AddSeconds(2))
}

# ---- clipboard ------------------------------------------------------------------
# A message on the bottom line, in the keys' place, for a few seconds.
$script:Flash = ''; $script:FlashUntil = [datetime]::MinValue   # in UTC
function Set-Flash([string]$text, [double]$seconds = 3) { $script:Flash = $text; $script:FlashUntil = [datetime]::UtcNow.AddSeconds($seconds) }
function Test-Flash { [datetime]::UtcNow -lt $script:FlashUntil }
# Windows: Set-Clipboard. Elsewhere PowerShell's Set-Clipboard needs xclip and a display; without them it
# keeps the text inside this pwsh process and still reports success (PowerShell 7.6.9, Clipboard.cs), so
# the text is also sent to the terminal as OSC 52, which reaches the machine you are looking at, over
# SSH too. Whether the terminal accepts OSC 52 can't be known, so the flash doesn't claim it.
function Get-ClipboardPlan([bool]$OnWindows, [string]$Display, [bool]$HasXclip) {
  if ($OnWindows) { return 'native' }
  if ($Display -and $HasXclip) { return 'xclip', 'osc52' }
  return 'osc52'
}
function Format-Osc52([string]$Text) {
  "$([char]27)]52;c;$([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text)))$([char]7)"
}
function Format-CopyFlash([string]$What, [string[]]$Used) {
  $sys = @($Used | Where-Object { $_ -ne 'osc52' })
  $osc = $Used -contains 'osc52'
  if ($sys -and $osc) { return "copied $What to clipboard ($($sys -join ', ')) and sent it to the terminal (OSC 52)" }
  if ($osc) { return "sent $What to the terminal clipboard (OSC 52; needs terminal support)" }
  return "copied $What to clipboard"
}
function Copy-Text([string]$text, [string]$what) {
  $onWindows = $IsWindows -or $env:OS -eq 'Windows_NT'
  $hasXclip = [bool](Get-Command xclip -CommandType Application -ErrorAction SilentlyContinue)
  $used = @(); $err = ''
  foreach ($m in @(Get-ClipboardPlan $onWindows ([string]$env:DISPLAY) $hasXclip)) {
    try {
      if ($m -eq 'osc52') { [Console]::Write((Format-Osc52 $text)) } else { Set-Clipboard -Value $text -ErrorAction Stop }
      $used += $m
    } catch { $err = $_.Exception.Message }
  }
  Set-Flash $(if ($used) { Format-CopyFlash $what $used } else { "clipboard unavailable: $err" })
}

# n: a session's contact, as text to paste into another Claude session, which can then reach it with
# Claude Code's own messaging (SendMessage, by name; same machine). ctop itself sends nothing.
# Session text (names, paths) is cleaned of control characters and escape sequences first, its spaces left as they are:
# a session is found by its exact name.
function Get-ContactText($v) { return (Get-PlainSessionText ([string]$v)) }
function Format-Contact($r, [string]$machine = [Environment]::MachineName) {
  $c = ${function:Get-ContactText}
  $lines = [Collections.Generic.List[string]]::new()
  $row = { param($label, $value) $lines.Add(('{0,-16}{1}' -f ($label + ':'), $value)) }
  if ($r._Parent) {
    $agentId = (Get-CopyId $r).Text
    $lines.Add('Claude Code subagent')
    & $row 'Agent' (& $c (Get-OwnName $r))
    & $row 'Agent ID' (& $c $agentId)
    & $row 'Parent session' (& $c $r._Parent)
    & $row 'State' (& $c $r.STATE)
    & $row 'Machine' (& $c $machine)
    if ($r._Transcript -and $r._Transcript -ne '-') { & $row 'Transcript' (& $c $r._Transcript) }
    $lines.Add('A subagent is reached through its parent session: message that session about it.')
    return ($lines -join "`n")
  }
  if ($r._Agent -eq 'copilot') {
    $lines.Add('GitHub Copilot chat (VS Code)')
    & $row 'Session ID' (& $c $r._SessionId)
    if ($r.TITLE) { & $row 'Title' (& $c $r.TITLE) }
    & $row 'State' (& $c $r.STATE)
    if ($r.CWD -and $r.CWD -ne '-') { & $row 'Directory' (& $c $r.CWD) }
    & $row 'Machine' (& $c $machine)
    & $row 'Chat file' (& $c $r._Transcript)
    $lines.Add('ctop knows no way to message a Copilot chat from outside VS Code.')
    return ($lines -join "`n")
  }
  if ($r._Agent -eq 'cline') {
    $m = $r._Cline.M
    $lines.Add('Cline session' + $(if ([string]$m.source -eq 'vscode') { ' (VS Code)' } elseif ($m.source) { " ($(& $c $m.source))" } else { '' }))
    & $row 'Session ID' (& $c $r._SessionId)
    if ($r.TITLE) { & $row 'Title' (& $c $r.TITLE) }
    & $row 'State' (& $c $r.STATE)
    if ($r.CWD -and $r.CWD -ne '-') { & $row 'Directory' (& $c $r.CWD) }
    & $row 'Machine' (& $c $machine)
    if ($r._Transcript -and $r._Transcript -ne '-') { & $row 'Messages' (& $c $r._Transcript) }
    $lines.Add('ctop knows no way to message a Cline session from outside Cline.')
    return ($lines -join "`n")
  }
  if ($r._Agent -eq 'copilot-cli') {
    $client = [string]$r._CopilotCli.Y.client_name
    $lines.Add('GitHub Copilot CLI session' + $(if ($client -eq 'vscode-agent-host') { ' (VS Code''s Copilot CLI agent)' } elseif ($client -eq 'github/cli') { ' (the copilot command)' } else { '' }))
    & $row 'Session ID' (& $c $r._SessionId)
    if ($r.TITLE) { & $row 'Title' (& $c $r.TITLE) }
    & $row 'Kind' (& $c $r.KIND)
    & $row 'State' (& $c $r.STATE)
    if ($r.CWD -and $r.CWD -ne '-') { & $row 'Directory' (& $c $r.CWD) }
    & $row 'Machine' (& $c $machine)
    & $row 'Events' (& $c $r._Transcript)
    if ($r._Gone) {
      & $row 'Resume' (& $c (Get-ResumeCommand $r))
      $lines.Add('It has stopped: another session can continue it with the resume command above.')
    } else {
      # a resume command only once it has stopped, as for every contact
      $lines.Add('ctop knows no way to message a Copilot CLI session while it runs; once it stops, its contact gives the command that continues it.')
    }
    return ($lines -join "`n")
  }
  $src = $r._Src
  # the address is the session's own name (claude agents --json: name); the row's NAME can be a stand-in
  # (an unnamed background session is shown by its job id), which no one can message
  $name = if ($src -and $src.name) { & $c $src.name } else { '' }
  $lines.Add('Claude Code session')
  # the address is the bare name: the messaging tool refuses '@name' (measured on Claude Code 2.1.347)
  & $row 'Name' $(if ($name -and -not $r._Gone) { "$name   (address: $name)" } elseif ($name) { $name } else { '(none)' })
  $pidNo = if ($src -and $src.pid -and -not $r._Gone) { [string]$src.pid } else { '' }
  $regFile = if ($pidNo) { Get-RegistryFile $pidNo } else { '' }
  $peer = Get-RowPeerId $r
  if ($peer) { & $row 'Peer ID' "$peer   (listed peers show it after the name: [$peer])" }
  if ($pidNo) { & $row 'PID' "$pidNo   ($regFile holds the session's current name while it runs)" }
  & $row 'Session ID' (& $c $r._SessionId)
  & $row 'Kind' (& $c $r.KIND)
  & $row 'State' (& $c $r.STATE)
  if ($r.CWD -and $r.CWD -ne '-') { & $row 'Directory' (& $c $r.CWD) }
  & $row 'Machine' (& $c $machine)
  if ($r._Transcript -and $r._Transcript -ne '-') { & $row 'Transcript' (& $c $r._Transcript) }
  if ($r._Gone) {
    & $row 'Resume' (& $c (Get-ResumeCommand $r))
    $lines.Add('It is not running: messages need it running. Resume it first.')
  } else {
    if ($src -and $src.kind -eq 'background' -and $src.id) { & $row 'Attach' "claude attach $(& $c $src.id)" }
    if ($name) { $lines.Add("To reach it, ask Claude in another session on $(& $c $machine) $(if ($peer) { "to list its peers and message the one marked [$peer] (it was named $name when this was copied)" } elseif ($pidNo) { "to read its current name in $regFile and message that name (it was $name when this was copied: a name can change, and another session can take an old one)" } else { "to message $name" }).") }
    else { $lines.Add('It has no name to message it by: give it one with /rename in that session.') }
  }
  return ($lines -join "`n")
}
# Where Claude Code keeps a running session's record, named by its PID (its current name is in it): the sessions
# folder ctop itself reads, under CLAUDE_CONFIG_DIR when that is set. Home is written ~, slashes forward.
function Get-RegistryFile([string]$pidNo) {
  $dir = if ($ConfigDir) { Join-Path $ConfigDir 'sessions' } else { Join-Path (Join-Path $HOME '.claude') 'sessions' }
  ((Format-HomePath $dir) -replace '\\', '/') + "/$pidNo.json"
}
# A path with the home folder at its start written ~. Its letter case is ignored on Windows alone: elsewhere two folders can
# differ by nothing else.
function Format-HomePath([string]$path) {
  $h = ([string]$HOME).TrimEnd('/', '\')
  $case, $ends = if ($IsWindows -or $env:OS -eq 'Windows_NT') { [StringComparison]::OrdinalIgnoreCase, '/\' } else { [StringComparison]::Ordinal, '/' }
  if ($h -and $path.StartsWith($h, $case) -and ($path.Length -eq $h.Length -or $ends.Contains($path[$h.Length]))) { '~' + $path.Substring($h.Length) } else { $path }
}
# d: the id to copy: a session's full id, or a subagent's agent id
function Get-CopyId($r) {
  if ($r._Parent) { return @{ Text = ([IO.Path]::GetFileNameWithoutExtension([string]$(if ($r._NoSave) { $r._SessionId } else { $r._Transcript })) -replace '^agent-', ''); What = 'agent ID' } }
  return @{ Text = [string]$r._SessionId; What = 'session ID' }
}

# ---- keep window ----------------------------------------------------------------------
# How long gone sessions and stopped subagents stay listed, in minutes: 0 = drop at once,
# -1 = forever (∞). One setting for both; + / - step through the ladder in Step-Keep at runtime.
# Gone rows are never pruned by age (Update-Departed): the window is applied when drawing
# (Get-KeptDeparted), so widening it brings older rows back, including ones from earlier runs
# loaded from the closed-sessions log (Import-ClosedHistory).
function ConvertTo-KeepMinutes([string]$Text) {
  $t = "$Text".Trim().ToLowerInvariant()
  if ($t -in 'inf', 'forever', 'all', '∞') { return -1 }
  $most = 1e9   # 1,900 years: a longer window would start before year 1, which stops ctop
  if ($t -match '^\d+(\.\d+)?$') { return [int][math]::Min($most, [math]::Round([double]$t)) }   # bare number = minutes
  # one or more <number><unit> parts, e.g. 2h, 1d12h, 1h 30m; together they must cover the whole text
  $unit = @{ m = 1; h = 60; d = 1440; w = 10080 }
  $parts = [regex]::Matches($t, '(\d+(?:\.\d+)?)\s*([mhdw])\s*')
  $covered = 0; $sum = 0.0
  foreach ($p in $parts) { $covered += $p.Length; $sum += [double]$p.Groups[1].Value * $unit[$p.Groups[2].Value] }
  if ($t -and $parts.Count -and $covered -eq $t.Length) { return [int][math]::Min($most, [math]::Round($sum)) }
  throw "'$Text' is not a keep duration: use minutes (30), 45m, 2h, 1d12h, 1w, or inf"
}
function Format-Keep([int]$Minutes) {
  if ($Minutes -lt 0) { return '∞' }
  if ($Minutes -eq 0) { return '0' }
  $d = [math]::Floor($Minutes / 1440); $h = [math]::Floor(($Minutes % 1440) / 60); $m = $Minutes % 60
  return "$(if ($d) { "${d}d" })$(if ($h) { "${h}h" })$(if ($m) { "${m}m" })"
}
# 15-minute steps up to an hour, then growing, so a few presses reach days. A value set off the
# ladder (-Keep 20) moves to the nearest step in the direction pressed.
function Step-Keep([int]$Minutes, [int]$Direction) {
  $ladder = @(0, 15, 30, 45, 60, 120, 240, 480, 720, 1440, 2880, 4320, 10080, 20160, 43200)
  if ($Direction -gt 0) {
    if ($Minutes -lt 0) { return -1 }
    foreach ($s in $ladder) { if ($s -gt $Minutes) { return $s } }
    return -1
  }
  if ($Minutes -lt 0) { return $ladder[-1] }
  for ($i = $ladder.Count - 1; $i -ge 0; $i--) { if ($ladder[$i] -lt $Minutes) { return $ladder[$i] } }
  return 0
}
# -Keep (alias -Linger) wins; otherwise the old -SubagentWindow seconds, whose 0 meant "until the
# parent goes away" (now ∞); otherwise 15 minutes.
function Resolve-Keep([string]$Keep, [Nullable[int]]$SubagentWindowSeconds) {
  if ("$Keep".Trim()) { return ConvertTo-KeepMinutes $Keep }
  if ($null -ne $SubagentWindowSeconds) {
    if ($SubagentWindowSeconds -le 0) { return -1 }
    return [int][math]::Ceiling($SubagentWindowSeconds / 60)   # never rounds a real window down to "nothing"
  }
  return 15
}
function Test-KeepWindow([datetime]$At, [datetime]$Now, [int]$KeepMinutes) {
  if ($KeepMinutes -eq 0) { return $false }
  return $At.ToUniversalTime() -ge (Get-KeepCut $Now $KeepMinutes)   # a future stamp (clock skew) counts as inside
}
# Where the window starts: for a list, once for all of it. In UTC, and so is what is compared to it: local clocks skip an
# hour in spring and repeat one in autumn.
function Get-KeepCut([datetime]$Now, [int]$KeepMinutes) {
  if ($KeepMinutes -lt 0) { return [datetime]::MinValue }
  return $Now.ToUniversalTime().AddMinutes(-$KeepMinutes)
}
# A working agent is always listed, however long its tool call runs. A stopped one stays for the keep
# window. A thinking one that writes nothing for 15 min is a transcript ending ctop misreads rather
# than a real generation, so it stays for the window but at least 15 min (keep 0 must not drop a
# live agent between two writes).
function Test-SubagentListed([datetime]$LastWrite, [datetime]$Now, [int]$KeepMinutes, [string]$State, [bool]$Finished) {
  if ($State -eq 'working' -and -not $Finished) { return $true }
  if (Test-KeepWindow $LastWrite $Now $KeepMinutes) { return $true }
  if ($State -eq 'thinking' -and -not $Finished) { return (Get-Elapsed $LastWrite $Now).TotalMinutes -le 15 }
  return $false
}
# The gone entries inside the window, most recently gone first (the order history rows are built and
# listed in). Test-KeepWindow for each, with the cutoff worked out once: it runs every frame over the
# whole history.
# Which sessions ctop lists, live or from history: interactive ones, and every kind with -All.
function Test-KindListed([string]$Kind, [bool]$All) { $All -or $Kind -eq 'interactive' }
function Get-KeptDeparted([hashtable]$Departed, [datetime]$Now, [int]$KeepMinutes) {
  if ($KeepMinutes -eq 0) { return }
  $cut = Get-KeepCut $Now $KeepMinutes
  $kept = [object[]]@(foreach ($e in @($Departed.Values)) { if (([datetime]$e.GoneAt).ToUniversalTime() -ge $cut) { $e } })
  $keys = [long[]]::new($kept.Count)
  for ($i = 0; $i -lt $kept.Count; $i++) { $keys[$i] = -([datetime]$kept[$i].GoneAt).ToUniversalTime().Ticks }
  # [Array] casts pick the non-generic, in-place Sort(Array, Array): without them PowerShell 7.6 binds the
  # generic overload to converted copies; [Array]::Sort[long, object](…) needs PowerShell 7.3+
  [Array]::Sort([Array]$keys, [Array]$kept)
  $kept
}
# Who left the roster since the last good poll. Returns one record per newly departed session for
# the closed log; a session id that is live again (resumed) is forgotten. Never prunes by age.
function Update-Departed([hashtable]$Departed, [object[]]$OldRoster, [object[]]$Live, [datetime]$Now) {
  $liveIds = @($Live | ForEach-Object { [string]$_.sessionId })
  foreach ($old in $OldRoster) {
    $id = [string]$old.sessionId
    if ($id -in $liveIds -or $Departed.ContainsKey($id)) { continue }
    # same process, new session id: a /clear (the process carries on as the new id)
    $succ = $Live | Where-Object { $_.pid -and $_.pid -eq $old.pid -and [string]$_.sessionId -ne $id } | Select-Object -First 1
    $succId = if ($succ) { [string]$succ.sessionId } else { '' }
    $Departed[$id] = @{ Session = $old; GoneAt = $Now; Cleared = [bool]$succ; Successor = $succId }
    [pscustomobject]@{ Session = $old; Why = $(if ($succ) { 'cleared' } else { 'closed' }); Successor = $succId }
  }
  foreach ($id in @($Departed.Keys)) { if ($id -in $liveIds) { $Departed.Remove($id) } }
}
# PowerShell 7 can decode ISO strings as DateTime; Windows PowerShell leaves the string.
function ConvertFrom-ClosedAt($value) {
  if ($value -is [datetime]) { return $value }
  try { [DateTimeOffset]::Parse([string]$value, [Globalization.CultureInfo]::InvariantCulture).LocalDateTime } catch {}
}
# The closed-sessions log as Departed entries (newest line per session id), so gone rows from
# earlier runs can be shown. Unreadable lines are skipped. Parsing all of a long log takes seconds, so lines from over
# a day before the keep window are left out first, by comparing text: a line starts with its time (the day: that time is
# local, and zones differ). Not by their place in the log: a clock that was far behind leaves an old time among later ones.
# $Launches is given the launches among those lines (Write-Launches), the last one of each session.
function Read-ClosedHistory([string]$Path, [int]$KeepMin = -1, [hashtable]$Launches = @{}) {
  $h = @{}; $now = Get-Date
  if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $h }
  $from = if ($KeepMin -ge 0) { $now.AddMinutes(-$KeepMin).AddDays(-1).ToString('s') }
  $cut = if ($from) { '{"closedAt":"' + $from } else { '' }; $launchCut = '{"launchedAt":"' + $from
  # shared: another ctop can be writing to it (a UTF-8 BOM, which Windows PowerShell writes, is dropped)
  $lines = @((Read-SharedText $Path).Split([char]10) -cge $cut)
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    $l = $lines[$i]
    if (-not $l.TrimStart().StartsWith('{')) { continue }
    $isLaunch = $l.StartsWith('{"launchedAt":'); if ($isLaunch -and $l -clt $launchCut) { continue }
    try { $r = ConvertFrom-Json -InputObject $l -ErrorAction Stop } catch { continue }
    if ($isLaunch) {
      $id = [string]$r.id; if (-not $Launches.ContainsKey($id)) { $Launches[$id] = @{ By = [string]$r.by; Start = $r.start -as [long]; Cost = $null; Least = $false } }
      continue
    }
    $id = [string]$r.sessionId
    if (-not $id) { continue }
    $at = ConvertFrom-ClosedAt $r.closedAt
    if ($null -eq $at) { continue }
    if ($at.Kind -eq [DateTimeKind]::Utc) { $at = $at.ToLocalTime() }
    if (-not (Test-KeepWindow $at $now $KeepMin)) { continue }
    if ($h.ContainsKey($id) -and $h[$id].GoneAt.ToUniversalTime() -gt $at.ToUniversalTime()) { continue }   # at the same time, the first in the file
    $sess = [pscustomobject]@{ sessionId = $id; name = $r.name; title = $r.title; cwd = $r.cwd; pid = $r.pid; startedAt = $r.startedAt
                               kind = $(if ($r.kind) { [string]$r.kind } else { 'interactive' }); entrypoint = $r.entrypoint }   # entrypoint: VIA
    $h[$id] = @{ Session = $sess; GoneAt = $at; Cleared = ($r.why -eq 'cleared'); Successor = $(if ($r.successor) { [string]$r.successor } else { '' }) }
  }
  return $h
}
# Adds to Departed what the log holds of the keep window, unless that much was read before (HistoryFrom): at the
# start, in the frame that widens the window, and after the clock was set back. Left out: sessions that are live, those this run saw end, and,
# by the same rule as for the live roster, background ones without -All, and those of which nothing is left. LoggedLaunches: the launches it holds.
function Import-ClosedHistory([int]$KeepMin) {
  if ($KeepMin -eq 0) { return }
  $from = Get-KeepCut (Get-Date) $KeepMin
  if ($from -ge $script:HistoryFrom) { return }
  $launches = @{}
  try { $h = Read-ClosedHistory $script:ClosedLogPath $KeepMin $launches } catch { return }   # another program keeps it to itself: the next frame tries again
  $script:HistoryFrom = $from; $script:LoggedLaunches = $launches
  foreach ($x in $script:Roster) { $h.Remove([string]$x.sessionId) }
  foreach ($id in $h.Keys) {
    if (-not $script:Departed.ContainsKey($id) -and (Test-KindListed ([string]$h[$id].Session.kind) ([bool]$All)) -and -not (Test-NothingLeft $h[$id].Session)) { $script:Departed[$id] = $h[$id] }
  }
}
# An ended claude -p run that saved no transcript (--no-session-persistence): there is nothing to show of it, nor to
# resume, so only the closed-sessions list (x) keeps it. Scripts start them by the dozen.
function Test-NothingLeft($sess) { [string]$sess.entrypoint -eq 'sdk-cli' -and -not (Find-Transcript $sess.sessionId) }
# A file's text: all of it, or its first 64 KB and its last MB. A run's result is the last thing in its output, and
# names its session and its cost near its start, before an answer of any length.
function Read-FileEnds([string]$path) {
  $fs = $null
  try {
    $fs = Open-Shared $path; $buf = New-Object byte[] 1MB; $head = ''
    $cut = [math]::Max(0, $fs.Length - $buf.Length)
    if ($cut) { $head = [Text.Encoding]::UTF8.GetString($buf, 0, $fs.Read($buf, 0, 64KB)) + "`n{}`n"; $null = $fs.Seek($cut, 'Begin') }   # {}: no result spans the gap
    return $head + [Text.Encoding]::UTF8.GetString($buf, 0, $fs.Read($buf, 0, $buf.Length))
  } catch { return '' } finally { if ($fs) { $fs.Dispose() } }
}
# Where Claude Code keeps the output of a session's running commands: <temp>/claude/<some hash>/<session id>/tasks on
# Windows (seen in 2.1.329); elsewhere, by that version's code, /tmp/claude-<user id>. Not tested there.
function Get-TempRoot { if ($env:CLAUDE_CODE_TMPDIR) { $env:CLAUDE_CODE_TMPDIR } elseif ($IsWindows -or $env:OS -eq 'Windows_NT') { [IO.Path]::GetTempPath() } else { '/tmp' } }
function Get-TaskDirs([string]$launcher) {
  if (-not $launcher) { return }
  try {
    foreach ($c in [IO.Directory]::GetDirectories((Get-TempRoot), 'claude*')) {
      foreach ($d in $(try { [IO.Directory]::GetDirectories($c) } catch {})) { $t = [IO.Path]::Combine($d, $launcher, 'tasks'); if ([IO.Directory]::Exists($t)) { $t } }
    }
  } catch {}
}
# The files a run's output can be in: written since $since (local time), in the run's folder, the one above, or the
# tasks folder of the session that launched it.
function Get-OutputFiles([string]$cwd, $since, [string]$launcher) {
  $dir = Normalize-Path $cwd; $since = ([datetime]$since).ToUniversalTime()
  foreach ($d in @(if ($dir) { $dir; Split-Path $dir }) + @(Get-TaskDirs $launcher)) {
    if (-not $d) { continue }
    foreach ($f in $(try { [IO.DirectoryInfo]::new($d).GetFiles() } catch {})) {
      if ($f.Extension -notin '', '.json', '.jsonl', '.ndjson', '.txt', '.log', '.out', '.output') { continue }
      $f.Refresh()   # Windows lists a file still being written as it was when it was opened
      if ($f.Exists -and $f.LastWriteTimeUtc -ge $since) { $f }
    }
  }
}
# Whether a cost leaves calls out: on a model with no price (Claude Code's calls, Copilot CLI's), or billed by Copilot and not to a key.
function Test-PartCost($act) { [bool]($act.UnpricedCalls -or $act.Unpriced -or $act.Billed) }
# What a launched session has cost so far, for its launcher's Σ: never less than was seen, for a log can be emptied. $part: some
# of its calls are left out, so that is the least it cost; with none in it nothing is known.
function Set-LaunchCost($launch, [double]$cost, [bool]$part) {
  if ($cost -or -not $part) { $launch.Cost = [math]::Max([double]$launch.Cost, $cost) }
  $launch.Least = $part
}
# The session that launched one, as Sort-Rows saw it last.
function Get-LauncherId([string]$id) { if ($script:Launched -and $script:Launched[$id]) { [string]$script:Launched[$id].By } }
# What such a run cost, by its own output (--output-format json or stream-json), where a script sent that to a file in
# the run's folder or the one above: of 113 runs on one computer, 107 had it there, written 0.3 to 3.1 s before the end
# was seen. Not redirected, it goes to the session that launched the run ($launcher, its ID): into its tasks folder
# while the call runs, and then into its transcript, as the call's result. $null where there is none. $read: the files
# read so far, for the runs that end in one poll.
function Get-OutputCost([string]$id, [string]$cwd, [hashtable]$read = @{}, [string]$launcher) {
  $rx = [regex]('"session_id":\s*"' + [regex]::Escape($id) + '"[^{}]*?"total_cost_usd":\s*(\d[\d.eE+-]*)')
  $said = Find-Transcript $launcher
  foreach ($f in @(Get-OutputFiles $cwd (Get-Date).AddSeconds(-60) $launcher) + @($said)) {
    if (-not $f) { continue }
    if (-not $read.ContainsKey($f.FullName)) { $read[$f.FullName] = Read-FileEnds $f.FullName }
    $text = $read[$f.FullName]
    if ($text.IndexOf($id, [StringComparison]::Ordinal) -lt 0) { continue }   # the pattern alone took 100 ms a file
    if ($f -eq $said) { $text = $text.Replace('\"', '"') }   # the output is a string in the call's record
    $m = $rx.Matches($text)
    if ($m.Count) { return [double]::Parse($m[$m.Count - 1].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture) }
  }
}
# The file a running stream-json run writes: its records are a transcript's, one a line as they come, and the first
# names the session. (A line of errors can come before it: a launcher's tasks folder has both outputs in one file.)
# Its Run is what each record of this run has in it: other runs can write there too.
function Find-OutputStream([string]$id, [string]$cwd, $since, [string]$launcher) {
  $run = '"session_id":"' + $id + '"'
  foreach ($f in @(Get-OutputFiles $cwd $since $launcher)) {
    # 64 KB: a run's first record is some 6 KB long, and runs started together write theirs first
    $head = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((Get-HeadPrint $f.FullName 65536))).Split("`n")
    $first = Select-RunLines $head $run | Where-Object { $_.StartsWith('{"type":"system"') } | Select-Object -First 1
    if ($first) { return ($f | Add-Member -NotePropertyName Run -NotePropertyValue $run -PassThru) }
  }
}
# Peek's line for a gone row. Claude Code deletes transcripts after cleanupPeriodDays (30 by default),
# so an old entry may no longer be resumable.
function Format-GoneNote([string]$Ago, [bool]$Cleared, [string]$Successor, [bool]$HasTranscript) {
  $gone = 'not on disk, so it cannot be resumed'
  if ($Cleared) {
    $as = if ($Successor) { "session $($Successor.Substring(0, [math]::Min(8, $Successor.Length)))…" } else { 'a new session id' }
    if ($HasTranscript) { return "  CLEARED      /clear $Ago ago — the process continues as $as; this pre-clear conversation is still resumable (below)" }
    return "  CLEARED      /clear $Ago ago — the process continued as $as; the pre-clear transcript is $gone"
  }
  if ($HasTranscript) { return "  GONE         left the roster $Ago ago (transcript still on disk; resume below)" }
  return "  GONE         left the roster $Ago ago; its transcript is $gone"
}

# ---- poll result --------------------------------------------------------------------------
# A failed poll is not an empty roster. Only a clean exit with a JSON array counts; anything else
# keeps the last good roster (no row goes "gone", nothing is written to the closed log) and is
# reported on the strip. A successful [] is a real empty roster.
function ConvertFrom-RosterPoll([int]$ExitCode, [string]$Stdout, [string]$Stderr) {
  $why = ''; $sessions = @()
  if ($ExitCode -ne 0) {
    $err = @("$Stderr" -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) | Select-Object -First 1
    $why = "exit $ExitCode" + $(if ($err) { ": $err" })
    if ($why.Length -gt 120) { $why = (Limit-Chars $why 119) + '…' }
  } elseif (-not "$Stdout".Trim()) { $why = 'no output' }
  elseif (-not "$Stdout".TrimStart().StartsWith('[')) { $why = 'output is not a JSON array' }
  else {
    # foreach: PowerShell 7 enumerates the parsed array (nothing for [], the object for one entry),
    # Windows PowerShell returns the array itself; both come out as a flat list. An entry with no session id is
    # left out, as Read-SessionRegistry does: everything known of a session is kept by its id.
    try { $parsed = ConvertFrom-Json -InputObject $Stdout -ErrorAction Stop; $sessions = @(foreach ($x in $parsed) { if ([string]$x.sessionId) { $x } }) }
    catch { $why = 'invalid JSON' }
  }
  if ($why) { return @{ Ok = $false; Why = $why; Sessions = @() } }
  return @{ Ok = $true; Why = $null; Sessions = $sessions }
}

# ---- closed-sessions log ----------------------------------------------------------
# Appended whenever a session leaves the roster; survives ctop restarts. Shown with 'x'.
function Write-ClosedLog($sess, [datetime]$when, [string]$why = 'closed', [string]$successor = '', $cost = $null) {
  if ($script:ReadOnly) { return }   # a snapshot writes nothing
  try {
    $file  = Find-Transcript $sess.sessionId
    $title = Get-SessionTitle $sess.sessionId $file
    $rec = [ordered]@{ closedAt = $when.ToString('o'); why = $why; name = $sess.name; title = $title; sessionId = $sess.sessionId
                       cwd = $sess.cwd; pid = $sess.pid; startedAt = $sess.startedAt; kind = $sess.kind; successor = $successor
                       entrypoint = $sess.entrypoint }
    if ($null -ne $cost) { $rec.cost = $cost }   # only of a run that saved no transcript to read it from (Get-OutputCost)
    Add-Content -LiteralPath $script:ClosedLogPath -Value ($rec | ConvertTo-Json -Compress) -Encoding UTF8
  } catch {}
}
# Adds to the log each launch that it does not hold yet: which session launched one is known only while both run, and the next ctop puts
# the run under its launcher by this once it has ended. Not its command, which can hold a key. Not on the registry's word alone (Read-Roster).
# A build before this one passes over these lines, for they have no sessionId.
function Write-Launches {
  if ($script:ReadOnly -or $script:RosterUnasked -or (Test-LiveOnly) -or -not $script:Launched) { return }   # while a start has read the live ones only: nor the log
  foreach ($id in $script:Launched.Keys) {
    $x = $script:Launched[$id]; $had = $script:LoggedLaunches[$id]
    if ($had -and $had.Start -eq $x.Start -and $had.By -ceq $x.By) { continue }
    $rec = [ordered]@{ launchedAt = (Get-Date).ToString('o'); id = $id; by = $x.By; start = $x.Start }
    try { Add-Content -LiteralPath $script:ClosedLogPath -Value ($rec | ConvertTo-Json -Compress) -Encoding UTF8 -ErrorAction Stop } catch { return }   # held by another program: the next frame tries again
    $script:LoggedLaunches[$id] = $x
  }
}
function Read-ClosedLog([int]$max = 200) {
  if (-not (Test-Path -LiteralPath $script:ClosedLogPath)) { return @() }
  $recs = @()
  try { $lines = (Read-SharedText $script:ClosedLogPath).Split([char]10) -cmatch '^\s*\{(?!"launchedAt":)' } catch { return @() }
  foreach ($l in ($lines | Select-Object -Last $max)) {
    try { $r = ConvertFrom-Json -InputObject $l -ErrorAction Stop } catch { continue }
    if ([string]$r.sessionId) {
      $at = ConvertFrom-ClosedAt $r.closedAt
      if ($null -eq $at) { continue }
      $r.closedAt = $at
      $recs += $r
    }
  }
  # newest first; one entry per session id
  $seen = @{}; $out = @()
  foreach ($r in ($recs | Sort-Object closedAt -Descending)) { if (-not $seen[[string]$r.sessionId]) { $seen[[string]$r.sessionId] = $true; $out += $r } }
  return $out
}
# The closed-sessions list (x), as lines: each record's text without escape sequences of its own.
function Get-ClosedLines([object[]]$recs) {
  $lines = @(@{ Text = "  ctop — closed sessions   ($($recs.Count), newest first; clr = replaced by /clear, still resumable)   log: $($script:ClosedLogPath)"; Inverse = $true }, '')
  if ($recs.Count -eq 0) { $lines += '  (none recorded yet — sessions are logged here when they leave the roster)' }
  foreach ($rec in $recs) {
    $at = ConvertFrom-ClosedAt $rec.closedAt
    if ($null -eq $at) { continue }
    $t = $at.ToString('MM-dd HH:mm')
    $nm = Get-PlainSessionText $rec.name; $nm += ' ' * [math]::Max(0, 14 - (Get-CellWidth $nm))   # cells, not characters
    $lines += "  $t  $(if ((Get-PlainSessionText $rec.why) -eq 'cleared') { 'clr' } else { '   ' })  $nm  $(Get-PlainSessionText $rec.title)"
    $how = if (Find-Transcript $rec.sessionId) { Get-ResumeCommand @{ _SessionId = $rec.sessionId } }
           else { "no transcript on disk: nothing to resume$(if ($rec.cost) { "; it cost `${0:N2}" -f [double]$rec.cost })" }
    $lines += "                              $(Get-PlainSessionText $how)     $(Get-PlainSessionText $rec.cwd)"
  }
  return $lines   # one line each, unrolled: Show-Closed pages them
}
function Show-Closed { Update-TranscriptIndex; $recs = @(Read-ClosedLog); Show-Pager { Get-ClosedLines $recs } }

# ---- Claude Code's live-session registry --------------------------------------
# Every running Claude Code session keeps <config>/sessions/<pid>.json: pid, sessionId, name, kind, cwd,
# startedAt, status, entrypoint, … That is the CLI, its VS Code extension, and anything built on the Claude
# Agent SDK, such as VS Code's own Claude agent (seen 2026-11-01 on Linux and on Windows, with and without a
# claude command installed). `claude agents --json` lists the same sessions. Without the claude command,
# ctop reads these files itself. The *.key files beside them hold secrets: never opened.
# Entries that could not be read this time (being rewritten, or locked) are named in RegistryUnreadable by
# the pid in their file name (<pid>.json), so the caller can tell them from sessions that ended.
$script:RegistryUnreadable = @()
function Read-SessionRegistry([string]$dir) {
  $list = [Collections.Generic.List[object]]::new()
  $unread = [Collections.Generic.List[string]]::new()
  foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.json' })) {
    $o = $null
    try {
      $fs = Open-Shared $f.FullName
      try { $text = [IO.StreamReader]::new($fs).ReadToEnd() } finally { $fs.Dispose() }
      $o = ConvertFrom-Json -InputObject $text -ErrorAction Stop
    } catch { if ($f.BaseName -match '^\d+$') { $unread.Add($f.BaseName) }; continue }   # being written, or not a session entry
    if ($null -eq $o -or -not $o.pid -or -not $o.sessionId) { if ($f.BaseName -match '^\d+$') { $unread.Add($f.BaseName) }; continue }
    $list.Add($o)
  }
  $script:RegistryUnreadable = $unread.ToArray()
  return $list.ToArray()   # callers wrap in @(): none, one or many
}
# A registry file can outlive its session (a crash leaves it behind), and its pid can then be given to
# another process. An entry counts as live only while its pid names a process that started no later than
# the session did: a process that got the pid afterwards started after it. $getStart: pid -> the process's
# start time, $null when no process has that pid, or 'unknown' when the start time cannot be read.
function Test-RegistryLive($entry, [scriptblock]$getStart) { Test-ProcessSince $entry.pid (ConvertFrom-UnixMs $entry.startedAt) $getStart -ProcStart $entry.procStart }
# $id names a process that started no later than $began (+5 s): the one that wrote the entry, not a later
# process given the same pid. $began $null, or a start time that cannot be read: the process is enough;
# with -Verified, a start time that cannot be read is not (the Copilot CLI's locks). -ProcStart: the start of the
# process that wrote the entry, as Claude Code records it on Windows, a FILETIME in text (6 of 6 entries equal to
# Process.StartTime, 2.1.357, 2026-12-23): then only the process that started then. Any other text says nothing.
function Test-ProcessSince($id, $began, [scriptblock]$getStart, [switch]$Verified, [string]$ProcStart) {
  try { $id = [int]$id } catch { return $false }
  $start = & $getStart $id
  if ($null -eq $start) { return $false }
  if ($start -is [string]) { return (-not $Verified) }   # cannot tell: the process is there
  if ($ProcStart -match '^[0-9]{18}$') { return ([math]::Abs(([datetime]$start).ToFileTimeUtc() - [long]$ProcStart) -lt 1e7) }   # within a second
  if (-not $began) { return $true }
  # as instants: a process's start time is local, a lock's or a session's start may be UTC, and two local clock
  # readings disagree by an hour across the autumn change back from daylight time
  return (([datetime]$start).ToUniversalTime() -le ([datetime]$began).ToUniversalTime().AddSeconds(5))
}
# The process of that PID, if there is one. (Get-Process -Id says the same, but Windows PowerShell lists them all for it, 6 ms.)
function Find-Process([int]$id) { try { [Diagnostics.Process]::GetProcessById($id) } catch {} }
function Get-ProcessStart([int]$id) {
  $p = Find-Process $id
  if (-not $p) { return $null }
  # a process this one may not open (another user's, an elevated one, a system process) gives no StartTime,
  # without an error on both runtimes: that is a start time that can't be read, not a missing process
  $s = $null; try { $s = $p.StartTime } catch {}
  if ($null -eq $s) { return 'unknown' }
  return $s
}
# An entry that cannot be read this time (Claude Code rewrites it in place, so a read can catch it half-written)
# is not a session that ended: while its process still runs, the session the last roster had for that pid
# stays. Dropping it would list it as gone and write a false "closed" line to the closed log. After 30 s its status,
# which can be long out of date by then, is dropped: STATE then comes from the transcript (Resolve-State).
function Get-RegistryRoster {
  $live = @(Read-SessionRegistry (Join-Path $ConfigDir 'sessions') | Where-Object { Test-RegistryLive $_ ${function:Get-ProcessStart} })
  $have = @{}; foreach ($e in $live) { $have[[string]$e.pid] = $true }
  $kept = @(foreach ($id in @($script:RegistryUnreadable)) {
    if ($have.ContainsKey($id)) { continue }
    $prev = @($script:Roster | Where-Object { $_ -and [string]$_.pid -eq $id }) | Select-Object -First 1
    if ($prev -and (Test-RegistryLive $prev ${function:Get-ProcessStart})) {
      if (-not $prev._Unread) { $prev | Add-Member -NotePropertyName _Unread -NotePropertyValue (Get-Date) -Force }   # an entry read anew has none
      elseif (Test-Waited $prev._Unread 30) { foreach ($n in 'status', 'state', 'waitingFor') { $prev | Add-Member -NotePropertyName $n -NotePropertyValue $null -Force } }
      $prev
    }
  })
  @($live) + @($kept)
}
# What a session runs in, from its registry entrypoint: cli, vscode (Claude Code's VS Code extension), claude -p
# (one prompt, as scripts run it), sdk (the Claude Agent SDK: VS Code's own Claude agent, or any other program built
# on it), remote (Claude Code on the web); anything else as it is, cleaned and cut short. '-' when unknown.
function Get-EntrypointLabel([string]$entrypoint) {
  $e = (Clean $entrypoint).Trim()
  if (-not $e) { return '-' }
  switch -Regex ($e) {
    '^claude-vscode$' { return 'vscode' }
    '^sdk-cli$'       { return 'claude -p' }
    '^sdk-'           { return 'sdk' }
    default           { if ($e.Length -gt 12) { return $e.Substring(0, 12) } else { return $e } }
  }
}

# ---- Cline ----------------------------------------------------------------------
# Cline (its VS Code extension and its CLI) keeps a folder per session in its sessions folder:
#   <id>/<id>.json           the manifest: session_id, source (vscode, cli, …), pid, status, started_at,
#                            ended_at, exit_code, interactive, provider, model, cwd, prompt, metadata.title,
#                            messages_path
#   <id>/<id>.messages.json  the conversation; each model reply carries metrics: inputTokens, outputTokens,
#                            cacheReadTokens, cacheWriteTokens, cost
# (read in Cline's source, cline/cline a6507a6: sdk/packages/core/src/session/models/session-manifest.ts,
# sdk/packages/core/src/services/session-data.ts, sdk/packages/shared/src/llms/messages.ts). Status:
# idle, running, pending while the session is open; completed, failed, cancelled once it has ended.
# Seen on Windows 2026-11-01: the manifest's status follows the session (running -> idle within 8 s), and
# its pid is the extension host of the VS Code window it runs in, so a live pid means "the window is open",
# not "working": the status says which. A window closed under it ends as failed, exit code 1.
# No SQLite and no cline command are needed: Cline's sessions.db holds the same rows.
function Get-ClineSessionsDir {
  # as Cline resolves it (sdk/packages/shared/src/storage/paths.ts)
  $v = "$env:CLINE_SESSION_DATA_DIR".Trim(); if ($v) { return $v }
  $data = "$env:CLINE_DATA_DIR".Trim()
  if (-not $data) {
    $root = "$env:CLINE_DIR".Trim(); if (-not $root) { $root = Join-Path $HOME '.cline' }
    $data = Join-Path $root 'data'
  }
  return (Join-Path $data 'sessions')
}
# An ISO 8601 time as a local DateTime, or $null. PowerShell 7's ConvertFrom-Json has already made it a
# DateTime; Windows PowerShell 5.1 leaves it a string.
function ConvertFrom-IsoTime($v) {
  if ($null -eq $v) { return $null }
  if ($v -is [datetime]) { return $v.ToLocalTime() }
  $d = [DateTimeOffset]::MinValue
  if ([DateTimeOffset]::TryParse([string]$v, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) { return $d.LocalDateTime }
  return $null
}
# Every session folder's manifest, parsed once per change (one stat per session per poll otherwise). Cline
# rewrites a manifest in place, so a read can catch it half-written: then the last good copy stands.
# Parsing is capped at $budgetMs per call, newest first: a long history must not hold a frame for seconds
# (300 manifests take ~0.5 s); what is left is counted in ClineManifestPending and parsed on the next calls.
$script:ClineManifests = @{}   # manifest path -> @{ Length; Write; M; Began; Ended; Failed; RetryAt }
# Is a cache entry for this version of the file (same length and write time)? A read that failed is
# remembered for that version too (Failed), so an unchanged broken file is not parsed again every frame: it
# is read again when it changes. A file that could not be opened at all (locked: RetryAt) is retried after
# a few seconds even if unchanged.
$script:ClineRetrySec = 5
function Get-RetryAt { [datetime]::UtcNow.AddSeconds($(if ($script:ClineRetrySec) { $script:ClineRetrySec } else { 5 })) }
function Test-ClineFresh($c, [IO.FileInfo]$f) {
  if (-not $c -or $c.Length -ne $f.Length -or $c.Write -ne $f.LastWriteTimeUtc) { return $false }
  return (-not $c.RetryAt -or [datetime]::UtcNow -lt $c.RetryAt)
}
$script:ClineManifestPending = 0
function Read-ClineManifests([string]$dir, [int]$budgetMs = [int]::MaxValue) {
  $list = [Collections.Generic.List[object]]::new()
  $script:ClineManifestPending = 0
  $di = [IO.DirectoryInfo]::new($dir)
  if (-not $di.Exists) { $script:ClineManifests = @{}; return $list.ToArray() }
  $dirs = @(); try { $dirs = $di.GetDirectories() } catch { }
  $files = [Collections.Generic.List[IO.FileInfo]]::new()
  foreach ($d in $dirs) { $f = [IO.FileInfo]::new([IO.Path]::Combine($d.FullName, $d.Name + '.json')); if ($f.Exists) { $files.Add($f) } }
  $arr = $files.ToArray(); $keys = [long[]]::new($arr.Count)
  for ($i = 0; $i -lt $arr.Count; $i++) { $keys[$i] = -$arr[$i].LastWriteTimeUtc.Ticks }
  [Array]::Sort([Array]$keys, [Array]$arr)   # newest first, in place (the casts: see Get-KeptDeparted)
  $seen = @{}; $parsed = 0
  $sw = [Diagnostics.Stopwatch]::StartNew()
  foreach ($f in $arr) {
    $seen[$f.FullName] = $true
    $c = $script:ClineManifests[$f.FullName]
    if (-not (Test-ClineFresh $c $f)) {
      if ($parsed -and $sw.ElapsedMilliseconds -ge $budgetMs) { $script:ClineManifestPending++ }   # at least one a call: always progress
      else {
        $parsed++
        $text = $null; $m = $null; $retry = $null
        try { $text = Read-SharedText $f.FullName } catch { $retry = Get-RetryAt }
        if ($null -ne $text) { try { $m = ConvertFrom-Json -InputObject $text -ErrorAction Stop } catch { } }
        if ($null -ne $m -and $m.session_id -and $null -ne $m.pid -and $m.status) {
          $c = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; M = $m; Began = (ConvertFrom-IsoTime $m.started_at); Ended = (ConvertFrom-IsoTime $m.ended_at) }
        } else {
          # half-written, not a manifest, or not readable: this version is not tried again; the last good
          # copy, if any, stands
          $c = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; M = $(if ($c) { $c.M }); Began = $(if ($c) { $c.Began }); Ended = $(if ($c) { $c.Ended }); Failed = $true; RetryAt = $retry }
        }
        $script:ClineManifests[$f.FullName] = $c
      }
    }
    if ($c -and $c.M) { $list.Add(@{ M = $c.M; File = $f; Began = $c.Began; Ended = $c.Ended }) }
  }
  foreach ($k in @($script:ClineManifests.Keys)) { if (-not $seen.ContainsKey($k)) { $script:ClineManifests.Remove($k) } }
  return $list.ToArray()   # callers wrap in @()
}
# What a session's conversation says: the same fields as Get-LastAction, from <id>.messages.json, read
# again only when the file changes. Tokens and cost are Cline's own figures, summed over its replies;
# CTX is the newest reply's input (fresh + cache read + cache write), as for Claude Code.
$script:ClineMsgCache = @{}   # path -> @{ Length; Write; Result }
# -CachedOnly: no read; the last result (even of an older version of the file), or $null if there is none.
function Read-ClineMessages([string]$path, [switch]$CachedOnly) {
  $out = [ordered]@{ State = '-'; Last = '-'; LastFull = ''; Questions = @(); ToolLog = @(); Handback = $false; Synthetic = $false; SysError = $false; Cwd = ''; GitBranch = ''; ToolMix = ''; Compacts = 0; LastCompactAt = $null; LastCompactTrigger = ''; LastCompactPreTokens = 0; Turns = '-'; Model = '-'; Ctx = '-'; Tools = '-'; TurnStart = $null; Cost = 0.0; InTok = 0; OutTok = 0; CacheR = 0; CacheW = 0; CacheAnchor = ''; CacheTtl = ''; RecacheTok = 0; CacheCompactAt = ''; LastCompactPostTokens = 0 }
  if (-not $path) { return $out }
  $f = $null; try { $f = [IO.FileInfo]::new($path) } catch { return $out }
  if (-not $f.Exists) { return $out }
  $c = $script:ClineMsgCache[$f.FullName]
  if (Test-ClineFresh $c $f) { if ($c.Result) { return $c.Result } else { return $out } }
  if ($CachedOnly) { if ($c -and $c.Result) { return $c.Result } else { return $null } }
  if ($f.Length -gt 64MB) { $out.Last = '(conversation file over 64 MB: not read)'; $script:ClineMsgCache[$f.FullName] = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; Result = $out }; return $out }
  $text = $null; $o = $null; $retry = $null
  try { $text = Read-SharedText $f.FullName } catch { $retry = Get-RetryAt }
  if ($null -ne $text) { try { $o = ConvertFrom-Json -InputObject $text -ErrorAction Stop } catch { } }
  if ($null -eq $o) {
    # caught mid-write, or not readable: the last good read stands, and this version is not tried again
    $prev = if ($c) { $c.Result } else { $null }
    $script:ClineMsgCache[$f.FullName] = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; Result = $prev; Failed = $true; RetryAt = $retry }
    if ($prev) { return $prev } else { return $out }
  }
  $turns = 0; $tools = 0; $counts = @{}; $last = $null
  foreach ($msg in @($o.messages)) {
    if ($null -eq $msg) { continue }
    $last = $msg
    $blocks = @(if ($msg.content -is [string]) { [pscustomobject]@{ type = 'text'; text = [string]$msg.content } } else { $msg.content })
    if ($msg.role -eq 'user') {
      if (@($blocks | Where-Object { $_ -and $_.type -eq 'text' -and "$($_.text)".Trim() }).Count) {
        $turns++
        if ($msg.ts) { $out.TurnStart = ConvertFrom-UnixMs $msg.ts }
      }
    } elseif ($msg.role -eq 'assistant') {
      foreach ($b in $blocks) {
        if ($b -and $b.type -eq 'tool_use') { $tools++; $n = [string]$b.name; if ($n) { $counts[$n] = 1 + [int]$counts[$n] } }
      }
      if ($msg.modelInfo -and $msg.modelInfo.id) { $out.Model = ([string]$msg.modelInfo.id -replace '^claude-', '') }
      $mt = $msg.metrics
      if ($mt) {
        try {
          $in = [long]$mt.inputTokens; $cr = [long]$mt.cacheReadTokens
          $cw = [long]$mt.cacheWriteTokens; $replyOut = [long]$mt.outputTokens
        } catch { continue }
        $out.InTok += $in; $out.OutTok += $replyOut; $out.CacheR += $cr; $out.CacheW += $cw
        $cost = 0.0; if ([double]::TryParse("$($mt.cost)", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$cost) -and -not [double]::IsNaN($cost) -and -not [double]::IsInfinity($cost) -and $cost -gt 0) { $out.Cost += $cost }
        if ($in + $cr + $cw -gt 0) { $out.Ctx = [math]::Round(($in + $cr + $cw) / 1000) }
      }
    }
  }
  $out.Turns = $turns; $out.Tools = $tools
  $out.ToolMix = ($counts.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ' · '
  # STATE and LAST ACTION from the newest message, as for Claude Code: a tool call = working, a prompt or a
  # tool result = thinking (the model's turn), a reply = idle
  if ($last) {
    $blocks = @(if ($last.content -is [string]) { [pscustomobject]@{ type = 'text'; text = [string]$last.content } } else { $last.content })
    $b = @($blocks | Where-Object { $_ -and $_.type -in 'text', 'tool_use', 'tool_result' }) | Select-Object -Last 1
    $text = ''
    if ($b -and $b.type -eq 'tool_use') {
      $out.State = 'working'
      $arg = ''; if ($b.input) { foreach ($p in $b.input.PSObject.Properties) { if ($p.Value -is [string] -and $p.Value.Trim()) { $arg = $p.Value; break } } }
      $text = [string]$b.name + $(if ($arg) { ': ' + $arg })
    } elseif ($b -and $b.type -eq 'tool_result') {
      $out.State = 'thinking'; $text = "result of $($b.name)"
    } elseif ($b) {
      $out.State = if ($last.role -eq 'user') { 'thinking' } else { 'idle' }
      $text = $(if ($last.role -eq 'user') { 'prompt: ' } else { '' }) + [string]$b.text
    }
    if ($text) { $out.LastFull = $text; $out.Last = Get-LastPreview $text }
  }
  $script:ClineMsgCache[$f.FullName] = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; Result = $out }
  return $out
}
# Is what Read-ClineMessages has for this file up to date (or is there no file to read)?
function Test-ClineMessagesFresh([string]$path) {
  if (-not $path) { return $true }
  $f = $null; try { $f = [IO.FileInfo]::new($path) } catch { return $true }
  if (-not $f.Exists) { return $true }
  return (Test-ClineFresh $script:ClineMsgCache[$f.FullName] $f)
}
# The Cline sessions to list, read every -RosterInterval s: open ones (status idle / running / pending,
# pid alive since the session started) and, inside the keep window, ended ones: gone when Cline recorded
# the end, else when its files were last written (an open status with no process: its window closed, and
# Cline will mark it failed the next time it runs). Reading is capped at $budgetMs per call, as for Claude
# Code's gone rows: an open session's conversation is always read, an ended one's only within the budget
# (else its last read, or empty fields), and ClinePending makes the next frames carry on.
$script:ClineAt = [datetime]::MinValue
$script:ClineRows = @()
$script:ClinePending = 0
$script:ClineBuildMs = 120
function Update-ClineRoster([scriptblock]$getStart = ${function:Get-ProcessStart}, [int]$budgetMs = $(if ($null -ne $script:ClineBuildMs) { $script:ClineBuildMs } else { 120 })) {
  $now = Get-Date
  $script:ClineAt = $now
  $sw = [Diagnostics.Stopwatch]::StartNew(); $readOne = $false
  $list = [Collections.Generic.List[object]]::new()
  $entries = @(Read-ClineManifests (Get-ClineSessionsDir) $budgetMs)
  $pending = $script:ClineManifestPending
  foreach ($x in $entries) {
    $m = $x.M
    $kind = if ($m.interactive -eq $false) { 'headless' } else { 'interactive' }
    if (-not (Test-KindListed $kind ([bool]$All))) { continue }
    $status = ([string]$m.status).Trim().ToLowerInvariant()
    $open = $status -in 'idle', 'running', 'pending'
    if (-not $open -and $x.Ended -and -not (Test-KeepWindow $x.Ended $now $script:KeepMin)) { continue }   # ended before the window
    $live = $false
    if ($open -and $null -ne $m.pid) {
      $procId = $null
      try { $procId = [int]$m.pid } catch { $m.pid = $null }   # the cached manifest is retried only after a change
      if ($null -ne $procId) { $live = Test-ProcessSince $procId $x.Began $getStart }
    }
    $msgPath = if ("$($m.messages_path)".Trim()) { [string]$m.messages_path } else { [IO.Path]::Combine($x.File.DirectoryName, [string]$m.session_id + '.messages.json') }
    $lastWrite = $x.File.LastWriteTime
    try { $mf = [IO.FileInfo]::new($msgPath); if ($mf.Exists -and $mf.LastWriteTime -gt $lastWrite) { $lastWrite = $mf.LastWriteTime } } catch { }
    $goneAt = $null
    if (-not $live) {
      if (-not $open) { $goneAt = $x.Ended }
      if (-not $goneAt) { $goneAt = $lastWrite }
      if (-not (Test-KeepWindow $goneAt $now $script:KeepMin)) { continue }
    }
    # an open session's conversation is always read; an ended one's, when it changed, within the budget and
    # at least one a call. One left for later shows its last read (or nothing) and counts as pending, so the
    # next frames carry on until it is read: a conversation that changed is never left stale.
    $fresh = Test-ClineMessagesFresh $msgPath
    if ($fresh -or -not $goneAt -or -not $readOne -or $sw.ElapsedMilliseconds -lt $budgetMs) {
      $act = Read-ClineMessages $msgPath
      if ($goneAt -and -not $fresh) { $readOne = $true }
    } else {
      $pending++
      $act = Read-ClineMessages $msgPath -CachedOnly
      if ($null -eq $act) { $act = Read-ClineMessages '' }
    }
    $list.Add(@{ M = $m; Status = $status; Kind = $kind; Began = $x.Began; GoneAt = $goneAt; Open = $open; LastWrite = $lastWrite
                 MsgPath = $msgPath; Act = $act })
  }
  $script:ClineRows = $list.ToArray()
  $script:ClinePending = $pending
}
# A Cline session as a ctop row: the same fields as a Claude Code row (Build-Rows), _Agent = 'cline'.
function New-ClineRow($e, [bool]$sample) {
  $m = $e.M; $act = $e.Act; $id = [string]$m.session_id; $gone = $e.GoneAt
  $state = if ($gone) { 'gone ' + (Get-Since $gone) }
           elseif ($e.Status -eq 'running') { if ($act.State -in 'working', 'thinking') { $act.State } else { 'working' } }
           else { $e.Status }   # idle, pending
  $cwd = Normalize-Path ([string]$m.cwd)
  $git = Get-GitInfo $cwd
  $startMs = if ($e.Began) { ([DateTimeOffset]$e.Began).ToUnixTimeMilliseconds() } else { $null }
  $title = if ($m.metadata -and "$($m.metadata.title)".Trim()) { [string]$m.metadata.title } elseif ("$($m.prompt)".Trim()) { (([string]$m.prompt).Trim() -split "`n")[0] } else { '' }
  $model = if ($act.Model -and $act.Model -ne '-') { $act.Model } elseif ($m.model) { ([string]$m.model -replace '^claude-', '') } else { '-' }
  $active = $state -in 'working', 'thinking'
  if ($sample -and (Test-SampleActivity ([bool]$gone) $script:History[$id])) { Add-Sample $id $state 0 }
  if ($gone) { [void]$script:FreshIds.Add($id) }   # built every frame: never stale on screen
  [pscustomobject]@{
    NAME     = 'cline-' + $(if ($id -match '_([^_]+)$') { $Matches[1] } else { $id })
    TITLE    = $title
    KIND     = $e.Kind
    VIA      = 'cline'
    STATE    = $state
    PID      = if ($null -ne $m.pid) { $m.pid } else { '-' }
    'CPU(s)' = '-'   # the pid is VS Code's extension host, shared with every other extension: its CPU is not Cline's
    'MEM(MB)'= '-'
    AGE      = if ($startMs) { Get-Age $startMs $gone } else { '-' }
    IDLE     = Get-Since $e.LastWrite
    CACHE    = '-'
    RECACHE  = '-'
    _Cache   = $null
    TURN     = if ($act.TurnStart -and $active) { Get-Since $act.TurnStart } else { '' }
    TURNS    = $act.Turns
    TOOLS    = $act.Tools
    CTX      = if ($act.Ctx -ne '-') { "$($act.Ctx)K" } else { '-' }
    CMP      = ''
    MODEL    = $model
    BRANCH   = $(if ($git.Worktree) { 'wt:' + $git.Branch } else { $git.Branch })
    COST     = if ($act.Cost -gt 0) { '${0:N2}' -f $act.Cost } else { '-' }
    RATE     = Format-Rate ([double]$act.Cost) $e.Began $gone
    ACTIVITY = $script:History[$id]
    'LAST ACTION' = $act.Last
    CWD      = $cwd
    _Agent      = 'cline'
    _Cline      = $e
    _SessionId  = $id
    _Parent     = $null
    _Git        = $git
    _Jobs       = @()
    _KidJobs    = 0
    _Helpers    = 0
    _Hooks      = @()
    _LaunchCwd  = $cwd
    _Order      = 1000000
    _Gone       = $gone
    _Cleared    = $false
    _Successor  = ''
    _LaunchedBy = $null
    _AgentCost  = 0.0
    _AgentN     = 0
    _Act        = $act
    _Transcript = $e.MsgPath
    _StartedAt  = $e.Began
    _Src        = [pscustomobject]@{ sessionId = $id; startedAt = $startMs; cwd = [string]$m.cwd; pid = $m.pid; kind = $e.Kind; title = $title }
    _LiveKids   = 0
    _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null
    _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null
  }
}
function Build-ClinePeek([object]$r) {
  $m = $r._Cline.M; $e = $r._Cline
  $name = (Get-PlainSessionText $r.NAME).Trim(); $source = Get-PlainSessionText $m.source
  $where = switch -Regex ($source) { '^vscode$' { 'in VS Code' } '^cli$' { 'in the cline command' } default { if ($source) { "from $source" } else { '' } } }
  $ended = if ($e.Open) { $null } else { "  ENDED        Cline recorded it as $(Get-PlainSessionText $e.Status)$(if ($null -ne $m.exit_code) { ", exit code $(Get-PlainSessionText $m.exit_code)" })" + $(if ($e.Status -eq 'failed') { '   (also how a session ends when its VS Code window closes)' } else { '' }) }
  $lines = @(
    @{ Text = "  ctop — $name   (live)"; Inverse = $true },
    '',
    "  NAME         $name      a Cline session $where",
    $(if ($r.TITLE) { Peek-Block 'TITLE' $r.TITLE } else { $null }),
    $(if ($r._Gone) { "  GONE         $(Get-Since $r._Gone) ago" } else { $null }),
    $ended,
    $(if ($r._Gone -and $e.Open) { "  NOTE         Cline still lists it as $(Get-PlainSessionText $e.Status), but its process (pid $(Get-PlainSessionText $m.pid)) has gone: its window or command was closed" } else { $null }),
    "  KIND         $(Get-PlainSessionText $r.KIND)",
    "  STATE        $(Paint (Get-PlainSessionText $r.STATE) (Cell-Color 'STATE' $r))      Cline says: $(Get-PlainSessionText $e.Status)",
    "  PID          $(Get-PlainSessionText $r.PID)      $(if ($source -eq 'vscode') { "the VS Code window's extension host: it lives as long as the window, and runs every other extension too" } else { '' })",
    "  STARTED      $(if ($r._StartedAt) { $r._StartedAt.ToString('yyyy-MM-dd HH:mm:ss') } else { '-' })   (age $(Get-PlainSessionText $r.AGE))",
    $(Get-PeekTimeLines $r),
    $(Peek-Block 'TOOLS' "$($r.TOOLS) calls$(if ($r._Act.ToolMix) { ':  ' + $r._Act.ToolMix })"),
    "  CTX          $(Get-PlainSessionText $r.CTX) tokens in context      MODEL $(Paint (Get-PlainSessionText $r.MODEL) (Cell-Color 'MODEL' $r))$(if ($m.provider) { " ($(Get-PlainSessionText $m.provider))" })      BRANCH $(Get-PlainSessionText $r.BRANCH)",
    "  COST         $(Get-PlainSessionText $r.COST) as Cline reports it$(if ($r.RATE -and $r.RATE -ne '-') { "   ($(Get-PlainSessionText $r.RATE)/h)" })     tokens: in $(Get-PlainSessionText $r._Act.InTok)  out $(Get-PlainSessionText $r._Act.OutTok)  cache read $(Get-PlainSessionText $r._Act.CacheR)  cache write $(Get-PlainSessionText $r._Act.CacheW)",
    $(Get-PeekActivityLine $r '█ working', '▒ thinking', '· idle'),
    $(Peek-Block 'LAST ACTION' $(if ($r._Act.LastFull) { $r._Act.LastFull } else { $r.'LAST ACTION' })),
    "  CWD          $(Get-PlainSessionText $r.CWD)",
    "  SESSION ID   $(Get-PlainSessionText $r._SessionId)",
    "  MESSAGES     $(Get-PlainSessionText $r._Transcript)"
  )
  $flat = @(); foreach ($l in $lines) { if ($null -eq $l) { continue }; $flat += $l }
  return ,$flat
}

# ---- GitHub Copilot chats (VS Code) ---------------------------------------------------
# VS Code keeps each Copilot chat as a file in its user data folder (src/vs/workbench/contrib/chat/common/
# model/chatSessionStore.ts at microsoft/vscode 1306698):
#   User/workspaceStorage/<workspace id>/chatSessions/<session id>.jsonl   (a folder or workspace was open)
#   User/globalStorage/emptyWindowChatSessions/<session id>.jsonl          (no folder open)
# The .jsonl is a mutation log (objectMutationLog.ts): {"kind":0,"v":<whole session>} first, then
# {"kind":1,"k":<path>,"v":…} sets, {"kind":2,"k":<path>,"v":[…],"i":n} pushes (cut at i first) and
# {"kind":3,"k":<path>} deletes; after 1024 entries VS Code rewrites the file as one new kind 0. Older chats
# can be a plain .json of the whole session. Each request carries timestamp, modelId, modelState
# ({value: 0 Pending, 1 Complete, 2 Cancelled, 3 Failed, 4 NeedsInput; completedAt}), promptTokens,
# completionTokens, contextUsage {currentTokens, tokenLimit}, copilotCredits and sessionCopilotCredits.
# The chat runs inside VS Code: there is no process of its own. VS Code saves it about once a minute
# (its storage flush), so a finished reply can read Pending for up to a minute (seen 2026-11-01: 57-61 s).
# ctop lists a chat as live while VS Code runs and the chat was written in the last hour or still has an
# unfinished request; older ones, or all of them once VS Code has quit, are gone rows (keep window).

# VS Code's user data folders, as VS Code finds its own (src/vs/platform/environment/node/userDataPath.ts):
# VSCODE_PORTABLE, else VSCODE_APPDATA/<product>, else the platform's application data folder/<product>.
function Get-VSCodeUserDirs {
  $out = [Collections.Generic.List[object]]::new()
  $portable = "$env:VSCODE_PORTABLE".Trim()
  if ($portable) { $out.Add(@{ Product = 'Code'; Dir = [IO.Path]::Combine($portable, 'user-data', 'User') }); return $out.ToArray() }
  $base = "$env:VSCODE_APPDATA".Trim()
  if (-not $base) {
    if ($IsWindows -or $env:OS -eq 'Windows_NT') { $base = "$env:APPDATA".Trim(); if (-not $base) { $base = Join-Path (Join-Path $HOME 'AppData') 'Roaming' } }
    elseif ($IsMacOS) { $base = Join-Path (Join-Path $HOME 'Library') 'Application Support' }
    else { $base = "$env:XDG_CONFIG_HOME".Trim(); if (-not $base) { $base = Join-Path $HOME '.config' } }
  }
  foreach ($p in 'Code', 'Code - Insiders') { $out.Add(@{ Product = $p; Dir = [IO.Path]::Combine($base, $p, 'User') }) }
  return $out.ToArray()
}
# A file:// URI (workspace.json's "folder") as a local path: file:///c%3A/dev/x -> c:\dev\x on Windows.
function ConvertFrom-FileUri([string]$uri) {
  if ($uri -notmatch '^file://') { return '' }
  $p = [Uri]::UnescapeDataString(($uri -replace '^file://[^/]*', ''))
  if ($p -match '^/[A-Za-z]:') { $p = $p.Substring(1) -replace '/', '\' }
  return $p
}
# Is VS Code (this product) running? Process names: Code / code (stable), Code - Insiders / code-insiders.
# $script:CopilotRunning can be set by tests. On macOS the process is named Electron: not looked for there,
# so VS Code counts as running (unverified: macOS is untested).
function Test-VSCodeRunning([string]$product) {
  if ($IsMacOS) { return $true }
  $names = if ($product -eq 'Code - Insiders') { @('Code - Insiders', 'code-insiders') } else { @('Code', 'code') }
  return [bool](Get-Process -Name $names -ErrorAction SilentlyContinue | Select-Object -First 1)
}

# Replaying the log on PowerShell objects (as ConvertFrom-Json gives them): a path is a list of keys and
# array indexes; a set on the root is ignored, as VS Code does.
function Set-ChatNode($node, $key, $value, [switch]$Delete) {
  if ($node -is [Collections.IList]) { $i = [int]$key; if ($i -ge 0 -and $i -lt $node.Count) { $node[$i] = $value }; return }
  if ($null -eq $node) { return }
  $prop = $node.PSObject.Properties[[string]$key]
  if ($Delete) { if ($prop) { $node.PSObject.Properties.Remove([string]$key) }; return }
  if ($prop) { $prop.Value = $value } else { $node | Add-Member -NotePropertyName ([string]$key) -NotePropertyValue $value -Force }
}
# (return ,$x: an array is handed back whole; a one-element array would otherwise arrive as its element)
function Get-ChatNode($node, $key) {
  if ($null -eq $node) { return $null }
  if ($node -is [Collections.IList]) { $i = [int]$key; if ($i -ge 0 -and $i -lt $node.Count) { return ,$node[$i] } else { return $null } }
  $prop = $node.PSObject.Properties[[string]$key]
  if ($prop) { return ,$prop.Value } else { return $null }
}
function Invoke-ChatEntry($state, $e) {
  $k = @($e.k)
  if ($k.Count -eq 0) { return }
  $parent = $state
  for ($j = 0; $j -lt $k.Count - 1; $j++) { $parent = Get-ChatNode $parent $k[$j]; if ($null -eq $parent) { return } }
  $last = $k[$k.Count - 1]
  switch ([int]$e.kind) {
    1 { Set-ChatNode $parent $last $e.v }
    3 { Set-ChatNode $parent $last $null -Delete }
    2 {
      $cur = Get-ChatNode $parent $last
      $arr = @(if ($null -ne $cur) { $cur })
      if ($null -ne $e.i) { $n = [int]$e.i; $arr = @(if ($n -gt 0) { $arr[0..([math]::Min($n, $arr.Count) - 1)] }) }
      $new = [Collections.Generic.List[object]]::new(); foreach ($x in $arr) { $new.Add($x) }; if ($null -ne $e.v) { foreach ($x in @($e.v)) { $new.Add($x) } }   # a null in the list keeps its place
      Set-ChatNode $parent $last $new.ToArray()
    }
  }
}

# What a chat says, in the same fields as Get-LastAction, plus the chat's own (title, credits, state).
function Get-ChatSummary($session) {
  $out = [ordered]@{ State = '-'; Last = '-'; LastFull = ''; Questions = @(); ToolLog = @(); Handback = $false; Synthetic = $false; SysError = $false; Cwd = ''; GitBranch = ''; ToolMix = ''; Compacts = 0; LastCompactAt = $null; LastCompactTrigger = ''; LastCompactPreTokens = 0; Turns = '-'; Model = '-'; Ctx = '-'; Tools = '-'; TurnStart = $null; Cost = 0.0; InTok = 0; OutTok = 0; CacheR = 0; CacheW = 0
                     Effort = ''; ChatState = $null; Credits = 0.0; TokenCost = 0.0; CostFrom = ''; TurnsPriced = 0; TurnsLastCall = 0; TurnsUnpriced = 0; TurnsWithUsage = 0; TierUnsure = $false; ModelId = ''; Title = ''; Created = $null; SessionId = ''; CtxLimit = 0 }
  if ($null -eq $session) { return $out }
  $out.SessionId = [string]$session.sessionId
  if ($session.creationDate) { $out.Created = ConvertFrom-UnixMs $session.creationDate }
  $reqs = @($session.requests | Where-Object { $null -ne $_ })
  $out.Turns = $reqs.Count
  $tools = 0; $counts = @{}; $sumCredits = 0.0; $sessCredits = $null; $tokCost = 0.0; $priced = $false
  foreach ($r in $reqs) {
    $out.InTok += [long]$r.promptTokens; $out.OutTok += [long]$r.completionTokens
    # A chat on the user's own API key is billed by the model's provider, per token: priced like a Claude Code
    # session, from ctop's price table (Claude models). VS Code (chatService.ts, IChatUsage at 1306698):
    # promptTokens is only the turn's LAST model call; modelTotals, when present, sums every call of the turn
    # per model (subagents too), with inputTokens, cachedTokens and outputTokens. With modelTotals the turn is
    # priced from them, cachedTokens at the cache-read price apart from inputTokens: VS Code's Claude adapter
    # maps Anthropic's input_tokens and cache_read_input_tokens to them separately (claudeMapSessionEvents.ts);
    # for the Copilot SDK path, whether inputTokens includes cached ones is not established.
    # Cache creation isn't in modelTotals. Without modelTotals only the last call's input is known: partial.
    $mts = @($r.modelTotals | Where-Object { $null -ne $_ })
    $turnUsage = $false; $turnPriced = $false; $turnUnpriced = $false
    if ($mts.Count) {
      foreach ($mt in $mts) {
        $in = [double]$mt.inputTokens; $ca = [double]$mt.cachedTokens; $ou = [double]$mt.outputTokens
        if ($in + $ca + $ou -le 0) { continue }
        $turnUsage = $true
        $id = Get-CopilotPricingModel $mt.model; $pr = Get-Price $id ([long]($in + $ca))
        # a sum past the size its price goes up at, of calls that can each have been below it
        $short = Get-Price $id
        if ($pr -and $short -and ($short.In -lt $pr.In -or $short.Read -lt $pr.Read -or $short.Out -lt $pr.Out)) { $out.TierUnsure = $true }
        if ($pr) { $turnPriced = $true; $tokCost += ($in * $pr.In + $ca * $pr.Read + $ou * $pr.Out) / 1e6 } else { $turnUnpriced = $true }
      }
    } elseif ($r.promptTokens -or $r.completionTokens) {
      $turnUsage = $true
      $rm = Get-CopilotPricingModel $r.modelId
      $pr = if ($rm) { Get-Price $rm ([long]$r.promptTokens) }
      if ($pr) { $turnPriced = $true; $out.TurnsLastCall++; $tokCost += ([double]$r.promptTokens * $pr.In + [double]$r.completionTokens * $pr.Out) / 1e6 } else { $turnUnpriced = $true }
    }
    # one count per turn: a turn on a priced and an unpriced model is in both TurnsPriced and TurnsUnpriced,
    # so the turns with usage are counted apart
    if ($turnUsage) { $out.TurnsWithUsage++ }
    if ($turnPriced) { $priced = $true; $out.TurnsPriced++ }
    if ($turnUnpriced) { $out.TurnsUnpriced++ }
    $c = 0.0; if ([double]::TryParse("$($r.copilotCredits)", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$c) -and $c -gt 0 -and -not [double]::IsInfinity($c)) { $sumCredits += $c }
    $s = 0.0; if ([double]::TryParse("$($r.sessionCopilotCredits)", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$s) -and $s -gt 0 -and -not [double]::IsInfinity($s)) { $sessCredits = $s }
    foreach ($p in @($r.response)) { if ($p -and $p.kind -eq 'toolInvocationSerialized') { $tools++; $n = if ($p.toolId) { [string]$p.toolId } else { 'tool' }; $counts[$n] = 1 + [int]$counts[$n] } }
  }
  # sessionCopilotCredits is the session's total; the per-request credits summed are only a lower bound
  # (chatService.ts, IChatUsage)
  $out.Credits = if ($null -ne $sessCredits) { $sessCredits } else { $sumCredits }
  # COST in dollars: what GitHub bills (credits at $script:CopilotCreditUsd each) when the chat used Copilot
  # credits, else the token estimate for a chat on an API key; both are shown in peek
  $out.TokenCost = $tokCost
  $rate = if ($null -ne $script:CopilotCreditUsd) { [double]$script:CopilotCreditUsd } else { 0.01 }
  if ($out.Credits -gt 0) { $out.Cost = $out.Credits * $rate; $out.CostFrom = 'credits' }
  elseif ($priced) { $out.Cost = $tokCost; $out.CostFrom = 'tokens' }
  $out.Tools = $tools
  $out.ToolMix = ($counts.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ' · '
  $first = $reqs | Select-Object -First 1
  $title = if ("$($session.customTitle)".Trim()) { [string]$session.customTitle } elseif ($first -and $first.message) { ((([string]$first.message.text).Trim()) -split "`n")[0] } else { '' }
  $out.Title = $title
  $last = $reqs | Select-Object -Last 1
  if ($last) {
    $out.ModelId = [string]$last.modelId
    if ($out.ModelId) { $out.Model = (($out.ModelId -split '/')[-1]) -replace '^claude-', '' }
    # the thinking level the request ran at: VS Code records the model picker's setting on each request,
    # modelConfiguration.reasoningEffort (seen 2026-11-30 in 325 of 586 chat files on one machine; older chats
    # and models without the setting have none)
    $mc = $last.modelConfiguration
    if ($mc -and $mc.reasoningEffort -is [string]) { $out.Effort = ([string]$mc.reasoningEffort).Trim() }
    $ms = $last.modelState
    $out.ChatState = if ($null -ne $ms -and $null -ne $ms.value) { [int]$ms.value } elseif ($null -ne $last.result) { 1 } else { 0 }
    if ($last.timestamp) { $out.TurnStart = ConvertFrom-UnixMs $last.timestamp }
    if ($last.contextUsage -and $last.contextUsage.currentTokens) { $out.Ctx = [math]::Round([double]$last.contextUsage.currentTokens / 1000); $out.CtxLimit = [long]$last.contextUsage.tokenLimit }
    elseif ($last.promptTokens) { $out.Ctx = [math]::Round([double]$last.promptTokens / 1000) }
    # LAST ACTION: the prompt while it is unanswered, else the reply's last tool call or text
    $text = ''
    if ($out.ChatState -in 0, 4 -and $last.message) { $text = 'prompt: ' + [string]$last.message.text }
    else {
      # the reply after its last tool call, its pieces joined: VS Code splits a reply's text around inline
      # references (a file name), so its last piece alone read "** is a PowerShell" (seen 2026-11-10)
      $parts = @($last.response | Where-Object { $null -ne $_ })
      $j = $parts.Count - 1; while ($j -ge 0 -and $parts[$j].kind -ne 'toolInvocationSerialized') { $j-- }
      $sb = [Text.StringBuilder]::new(); $note = ''
      for ($k = $j + 1; $k -lt $parts.Count; $k++) {
        $p = $parts[$k]
        if ($p.kind -eq 'inlineReference') {
          $ref = $p.inlineReference
          $nm = if ($p.name) { [string]$p.name } elseif ($ref.name) { [string]$ref.name } else {
                  $path = if ($ref.path) { [string]$ref.path } elseif ($ref.uri -and $ref.uri.path) { [string]$ref.uri.path } else { '' }
                  ((Get-PlainSessionText $path) -split '/')[-1] }
          [void]$sb.Append($nm)
        } elseif ($p.kind -eq 'progressMessage') {
          if ($p.content -and $p.content.value -is [string]) { $note = [string]$p.content.value }
        } elseif (-not $p.kind -or $p.kind -in 'markdownContent', 'markdownVuln') {
          # the reply's text only: thinking, status and other parts with a string value are not the reply
          if ($p.value -is [string]) { [void]$sb.Append([string]$p.value) }
          elseif ($p.value -and $p.value.value -is [string]) { [void]$sb.Append([string]$p.value.value) }
          elseif ($p.content -and $p.content.value -is [string]) { [void]$sb.Append([string]$p.content.value) }
        }
      }
      $text = $sb.ToString()
      if (-not $text.Trim()) {
        $text = if ($j -ge 0) { 'tool: ' + $(if ($parts[$j].toolId) { [string]$parts[$j].toolId } else { '?' }) } else { $note }
      }
      if ($out.ChatState -eq 2) { $text = 'cancelled' + $(if ($text) { ' · ' + $text }) }
    }
    if ($text) { $out.LastFull = $text; $out.Last = Get-LastPreview $text }
  } else { $out.ChatState = $null }
  return $out
}

# One chat file, read again only when it changes: a .jsonl that was only appended to is replayed from where
# the last read stopped (whole lines only: a line still being written waits for the next read); any other
# change (VS Code compacted it) is read from the start. A failed read is remembered for that
# version of the file, like Cline's (Test-ClineFresh), and a file that could not be opened is retried.
$script:CopilotFiles = @{}   # path -> @{ Length; Write; Offset; Prefix; Session; Result; Failed; RetryAt }
# SHA-256 of a byte array's first $count bytes, as Base64; '' if no SHA-256 is available (every read is
# then a full one). Windows PowerShell 5.1 under a FIPS policy refuses the managed class, so the
# CryptoServiceProvider one is the fallback.
function Get-BytesHash([byte[]]$bytes, [int]$count) {
  $h = $null
  try { $h = [Security.Cryptography.SHA256]::Create() } catch { }
  if (-not $h) { try { $h = New-Object Security.Cryptography.SHA256CryptoServiceProvider } catch { } }
  if (-not $h) { return '' }
  try { return [Convert]::ToBase64String($h.ComputeHash($bytes, 0, $count)) } catch { return '' } finally { $h.Dispose() }
}
$script:CopilotMaxBytes = 64MB
function Read-CopilotChat([IO.FileInfo]$f, [switch]$CachedOnly) {
  $c = $script:CopilotFiles[$f.FullName]
  if (Test-ClineFresh $c $f) { return $c.Result }
  if ($CachedOnly) { if ($c) { return $c.Result } else { return $null } }
  $prev = if ($c) { $c.Result } else { $null }
  # a failed read keeps the last result to show, and drops the replayed session: a replay that stopped
  # part-way may have changed it, so the next read starts over from the beginning
  $fail = { param($retry) $script:CopilotFiles[$f.FullName] = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; Offset = 0; Prefix = ''; Session = $null; Result = $prev; Failed = $true; RetryAt = $retry }; $prev }
  if ($f.Length -gt $(if ($script:CopilotMaxBytes) { $script:CopilotMaxBytes } else { 64MB })) { return (& $fail $null) }
  try {
    if ($f.Extension -eq '.json') {
      $session = ConvertFrom-Json -InputObject (Read-SharedText $f.FullName) -ErrorAction Stop
      $res = Get-ChatSummary $session
      $script:CopilotFiles[$f.FullName] = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; Offset = $f.Length; Prefix = ''; Session = $null; Result = $res }
      return $res
    }
    # The whole file is read each time it changes; only what follows the offset is parsed. What was read
    # before is reused only if the file still starts with exactly those bytes (their SHA-256 matches): that
    # is what an append is. Any rewrite, even one exactly as long as the offset and followed by an append
    # (VS Code compacts the log into one new initial entry), is replayed
    # from the start.
    $fs = Open-Shared $f.FullName
    try {
      $buf = New-Object byte[] $fs.Length; $n = 0
      while ($n -lt $buf.Length) { $r = $fs.Read($buf, $n, $buf.Length - $n); if ($r -le 0) { break }; $n += $r }
    } finally { $fs.Dispose() }
    $session = $null; $from = 0
    if ($c -and $c.Session -and $c.Prefix -and $c.Offset -gt 0 -and $n -ge $c.Offset -and
        (Get-BytesHash $buf ([int]$c.Offset)) -ceq $c.Prefix) { $session = $c.Session; $from = [int]$c.Offset }
    if ($from -gt 0 -and $n -eq $from) {
      # nothing new: the same bytes, written again
      $c.Length = $f.Length; $c.Write = $f.LastWriteTimeUtc; $c.Failed = $null; $c.RetryAt = $null
      return $c.Result
    }
    $end = $n - 1; while ($end -ge $from -and $buf[$end] -ne 10) { $end-- }   # the last whole line ends here
    while ($true) {
      try {
        if ($end -lt $from) {
          if ($from -eq 0 -and $n -gt 0) {
            # one line with no newline yet: a whole kind 0 the writer has not finished, or one that is complete
            $text = [Text.Encoding]::UTF8.GetString($buf, 0, $n); $e = ConvertFrom-Json -InputObject $text -ErrorAction Stop
            if ([int]$e.kind -eq 0) { $session = $e.v; $end = $n - 1 } else { return (& $fail $null) }
          } elseif ($from -gt 0) { return $c.Result }   # an appended line still being written
          else { return (Get-ChatSummary $null) }       # an empty file
        } else {
          $text = [Text.Encoding]::UTF8.GetString($buf, $from, $end + 1 - $from)
          foreach ($line in $text.Split([char]10)) {
            if (-not $line.Trim()) { continue }
            $e = ConvertFrom-Json -InputObject $line -ErrorAction Stop
            if ([int]$e.kind -eq 0) { $session = $e.v } elseif ($null -ne $session) { Invoke-ChatEntry $session $e }
          }
        }
        break
      } catch {
        # an appended line that is not JSON: replay the whole file once before calling it broken (the
        # replayed session may have been changed part-way)
        if ($from -gt 0) { $session = $null; $from = 0; $end = $n - 1; while ($end -ge 0 -and $buf[$end] -ne 10) { $end-- }; continue }
        throw
      }
    }
    $res = Get-ChatSummary $session
    $script:CopilotFiles[$f.FullName] = @{ Length = $f.Length; Write = $f.LastWriteTimeUtc; Offset = $end + 1
                                           Prefix = (Get-BytesHash $buf ($end + 1)); Session = $session; Result = $res }
    return $res
  } catch {
    # could not be opened (locked): try again in a few seconds; anything else (not JSON): when it changes
    $io = $false; $ex = $_.Exception
    while ($ex) { if ($ex -is [IO.IOException] -or $ex -is [UnauthorizedAccessException]) { $io = $true }; $ex = $ex.InnerException }
    return (& $fail $(if ($io) { Get-RetryAt } else { $null }))
  }
}

# The chats to list, read every -RosterInterval s, like Cline's (Update-ClineRoster): newest first, within
# $budgetMs a call (at least one read), the rest pending. A chat's folder comes from its workspace's
# workspace.json. $running: product -> is VS Code running (tests pass their own).
$script:CopilotAt = [datetime]::MinValue
$script:CopilotRows = @()
$script:CopilotPending = 0
$script:CopilotBuildMs = 120
$script:CopilotActiveMin = 60
$script:CopilotStallMin = 10
# Unanswered chats older than the hour are looked for this many days back: the last few days are what matter,
# and reading every chat ever takes 36-74 s on 642 real chats. Older ones are read only when the keep window
# reaches them.
$script:CopilotScanDays = 7
# GitHub's price of one Copilot (AI) credit, in dollars: "1 AI credit = $0.01 USD" (docs.github.com, Copilot
# billing and usage-based billing for individuals, read 2026-11-10). That VS Code's copilotCredits count these
# credits is inference (its credit status type is AiCreditsStatus).
$script:CopilotCreditUsd = 0.01
# Peek's COST line for a Copilot chat: the dollars, and what they come from (credits, tokens, or both)
function Format-CopilotCost($act) {
  $rate = if ($null -ne $script:CopilotCreditUsd) { [double]$script:CopilotCreditUsd } else { 0.01 }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  # what the token price covers: each turn's recorded usage, or only part of it
  $notes = @()
  if ($act.TurnsLastCall) { $notes += "partial: $(Get-PlainSessionText $act.TurnsLastCall) turn(s) record only their last model call's input" }
  if ($act.TurnsUnpriced) { $notes += "partial: $(Get-PlainSessionText $act.TurnsUnpriced) of $(Get-PlainSessionText $act.TurnsWithUsage) turns had usage on a model with no price" }
  $basis = if ($notes) { $notes -join '; ' } else { "from each turn's recorded usage" }
  $tier = if ($act.TierUnsure) { ', or less if its prompts were short' }
  if ($act.Credits -gt 0) {
    $t = (Get-PlainSessionText ('${0:N2}' -f $act.Cost)) + (Get-PlainSessionText ([string]::Format($inv, ' ({0:0.##} Copilot credits at ${1:0.##} each)', $act.Credits, $rate)))
    if ($act.TokenCost -gt 0) { $t += "; its tokens at the API price${tier}: " + (Get-PlainSessionText ('${0:N2}' -f $act.TokenCost)) + " ($basis)" }
    return $t
  }
  if ($act.TokenCost -gt 0) { return (Get-PlainSessionText ('${0:N2}' -f $act.TokenCost)) + " (tokens at the model's API price$tier, $basis)" }
  return 'none recorded'
}
# The catch-up in progress, for the strip: Read (path -> how much of that file is read), Done and Total in bytes, and when
# it began; $null when idle
$script:CopilotScan = $null
function Format-CopilotScan {
  $s = $script:CopilotScan
  if (-not $s -or -not $s.Total) { return '' }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $mb = { param($b) $v = $b / 1MB; [string]::Format($inv, $(if ($v -lt 10) { '{0:0.#}' } else { '{0:0}' }), $v) }
  $text = "$(& $mb $s.Done)/$(& $mb $s.Total)MB"
  $secs = (Get-Elapsed $s.Started).TotalSeconds
  if ($s.Done -gt 0 -and $secs -gt 0) {
    $left = ($s.Total - $s.Done) / ($s.Done / $secs)
    $text += if ($left -ge 90) { [string]::Format($inv, ' ~{0:0}m', $left / 60) } else { [string]::Format($inv, ' ~{0:0}s', $left) }
  }
  return $text
}
$script:CopilotFolders = @{}   # workspace storage folder -> @{ Write; Cwd }
function Get-CopilotChatFiles([string]$userDir) {
  $files = [Collections.Generic.List[object]]::new()
  $add = { param($dir, $ws) try { foreach ($fi in ([IO.DirectoryInfo]::new($dir)).GetFiles()) { if ($fi.Extension -eq '.jsonl' -or $fi.Extension -eq '.json') { $files.Add(@{ File = $fi; Ws = $ws }) } } } catch { } }
  $wsRoot = [IO.Path]::Combine($userDir, 'workspaceStorage')
  if ([IO.Directory]::Exists($wsRoot)) {
    foreach ($ws in @(try { ([IO.DirectoryInfo]::new($wsRoot)).GetDirectories() } catch { @() })) {
      $cs = [IO.Path]::Combine($ws.FullName, 'chatSessions')
      if ([IO.Directory]::Exists($cs)) { & $add $cs $ws.FullName }
    }
  }
  $empty = [IO.Path]::Combine($userDir, 'globalStorage', 'emptyWindowChatSessions')
  if ([IO.Directory]::Exists($empty)) { & $add $empty '' }
  # one row per chat id. A chat can have several files: a .json (older) and a .jsonl, and copies VS Code
  # makes when it moves the chat (opening a folder copies every chat file into the folder's storage, same
  # name, originals kept; chatSessionStore.ts at 1306698). Test-NewerChatFile picks the one that stands.
  $byId = @{}
  foreach ($x in $files) { $id = $x.File.BaseName; $o = $byId[$id]; if (-not $o -or (Test-NewerChatFile $x $o)) { $byId[$id] = $x } }
  return @($byId.Values)
}
# Does chat file $a stand over $b, a copy of the same chat? The one written later; at the same write time
# (a copy can keep the original's), the one created later (the copy); then a folder's over the empty window's.
function Test-NewerChatFile($a, $b) {
  if ($a.File.LastWriteTimeUtc -ne $b.File.LastWriteTimeUtc) { return $a.File.LastWriteTimeUtc -gt $b.File.LastWriteTimeUtc }
  if ($a.File.CreationTimeUtc -ne $b.File.CreationTimeUtc) { return $a.File.CreationTimeUtc -gt $b.File.CreationTimeUtc }
  return [bool]$a.Ws -and -not $b.Ws
}
function Get-CopilotFolder([string]$ws) {
  if (-not $ws) { return '' }
  $meta = [IO.FileInfo]::new([IO.Path]::Combine($ws, 'workspace.json'))
  if (-not $meta.Exists) { return '' }
  $c = $script:CopilotFolders[$ws]
  if ($c -and $c.Write -eq $meta.LastWriteTimeUtc) { return $c.Cwd }
  $cwd = ''
  try { $j = ConvertFrom-Json -InputObject (Read-SharedText $meta.FullName) -ErrorAction Stop; $cwd = if ($j.folder) { ConvertFrom-FileUri ([string]$j.folder) } elseif ($j.workspace) { ConvertFrom-FileUri ([string]$j.workspace) } else { '' } } catch { }
  $script:CopilotFolders[$ws] = @{ Write = $meta.LastWriteTimeUtc; Cwd = $cwd }
  return $cwd
}
function Update-CopilotRoster([scriptblock]$running = ${function:Test-VSCodeRunning}, [int]$budgetMs = $(if ($null -ne $script:CopilotBuildMs) { $script:CopilotBuildMs } else { 120 })) {
  $now = Get-Date
  $script:CopilotAt = $now
  $activeMin = if ($script:CopilotActiveMin) { $script:CopilotActiveMin } else { 60 }
  # the keep window as one cut-off time: Test-KeepWindow per chat file cost ~0.25 ms a call (150 ms for 600)
  $keepMin = [int]$script:KeepMin
  $keepCut = if ($keepMin) { Get-KeepCut $now $keepMin }
  $activeCut = Get-KeepCut $now $activeMin
  $scanCut = $now.ToUniversalTime().AddDays(-$(if ($script:CopilotScanDays) { $script:CopilotScanDays } else { 7 }))
  $sw = [Diagnostics.Stopwatch]::StartNew(); $readOne = $false; $pending = 0
  $read = @{}; $left = 0L   # for the strip, in bytes: what is read of each file that was not up to date, and what is still to read
  $list = [Collections.Generic.List[object]]::new()
  $seen = @{}
  foreach ($ud in @(Get-VSCodeUserDirs)) {
    if (-not [IO.Directory]::Exists($ud.Dir)) { continue }
    $up = [bool](& $running $ud.Product)
    $chats = @(Get-CopilotChatFiles $ud.Dir)
    $arr = [object[]]$chats; $keys = [long[]]::new($arr.Count)
    for ($i = 0; $i -lt $arr.Count; $i++) { $keys[$i] = -$arr[$i].File.LastWriteTimeUtc.Ticks }
    [Array]::Sort([Array]$keys, [Array]$arr)   # newest first, in place (the casts: see Get-KeptDeparted)
    foreach ($x in $arr) {
      $f = $x.File; $seen[$f.FullName] = $true
      $written = $f.LastWriteTime; $at = $f.LastWriteTimeUtc
      $recent = $at -ge $activeCut
      $inKeep = $keepCut -and $at -ge $keepCut
      # what is listed: live candidates (VS Code up, written in the last hour) and gone rows inside the keep
      # window. While VS Code runs, an older chat is live too if it is unfinished, and only reading it tells:
      # each is read once (within the budget, so a first start catches up over a few calls), and one that is
      # finished is not read again until it changes. Only its summary is kept.
      $cached = $script:CopilotFiles[$f.FullName]
      $fresh = Test-ClineFresh $cached $f
      $old = -not ($up -and $recent) -and -not $inKeep
      if ($old -and (-not $up -or $at -lt $scanCut)) { continue }   # older than the 7 days looked through
      if ($fresh -and $cached.RetryAt) { $left += $f.Length }   # it could not be opened, and will be tried again
      if ($old -and $fresh -and -not ($cached.Result -and $cached.Result.ChatState -in 0, 4)) { continue }
      if ($fresh -or -not $readOne -or $sw.ElapsedMilliseconds -lt $budgetMs) {
        $act = Read-CopilotChat $f
        if (-not $fresh) {
          $readOne = $true; $c = $script:CopilotFiles[$f.FullName]
          $read[$f.FullName] = if ($c.Failed) { 0L } else { $f.Length }
          if ($c.RetryAt) { $left += $f.Length }
        }
      } else {
        $pending++; $left += $f.Length; $read[$f.FullName] = 0L
        if (-not $cached) { continue }   # not read yet: nothing to show (it read as idle, whatever it was doing)
        $act = $cached.Result   # what Read-CopilotChat -CachedOnly gives, without a call per file
      }
      if ($null -eq $act) {
        if ($old) { continue }   # it could not be read
        $act = Get-ChatSummary $null
      }
      $unfinished = $act.ChatState -in 0, 4
      if ($old -and -not $unfinished) {
        $c = $script:CopilotFiles[$f.FullName]
        if ($c -and $c.Session) { $c.Session = $null; $c.Offset = 0; $c.Prefix = '' }   # a change is read from the start
        continue
      }
      if ($null -eq $act.ChatState -and -not $act.Turns) { continue }   # an empty chat: nothing asked yet
      # an unanswered chat stays live for 7 days; an older one is gone, shown only once the keep window reaches
      # it (else, with -Keep inf, chats unanswered for weeks would be listed as live)
      $live = $up -and ($recent -or ($unfinished -and $at -ge $scanCut))
      $goneAt = if ($live) { $null } else { $written }
      if ($goneAt -and -not $inKeep) { continue }
      if (-not (Test-KindListed 'interactive' ([bool]$All))) { continue }
      $list.Add(@{ File = $f; Product = $ud.Product; Act = $act; GoneAt = $goneAt; Written = $written; Cwd = (Get-CopilotFolder $x.Ws); Running = $up })
    }
  }
  foreach ($k in @($script:CopilotFiles.Keys)) { if (-not $seen.ContainsKey($k)) { $script:CopilotFiles.Remove($k) } }
  $script:CopilotRows = $list.ToArray()
  $script:CopilotPending = $pending
  # the strip's progress: a catch-up starts when files are left for later, and ends when none is (one that cannot be
  # opened does not keep it up). Each file counts once, at its size now, however often it changes; one that is gone, no more
  if (-not $pending) { $script:CopilotScan = $null }
  else {
    $s = $script:CopilotScan
    if (-not $s) { $s = @{ Read = @{}; Started = $now }; $script:CopilotScan = $s }
    foreach ($k in $read.Keys) { $s.Read[$k] = $read[$k] }
    foreach ($k in @($s.Read.Keys)) { if (-not $seen.ContainsKey($k)) { $s.Read.Remove($k) } }
    $s.Done = 0L; foreach ($n in $s.Read.Values) { $s.Done += $n }
    $s.Total = $s.Done + $left
  }
}
# A Copilot chat as a ctop row: the same fields as a Claude Code row (Build-Rows), _Agent = 'copilot'.
function New-CopilotRow($e, [bool]$sample) {
  $act = $e.Act; $gone = $e.GoneAt
  $id = if ($act.SessionId) { [string]$act.SessionId } else { $e.File.BaseName }
  $stale = (Get-Elapsed $e.Written).TotalMinutes -gt $(if ($script:CopilotStallMin) { $script:CopilotStallMin } else { 10 })
  $state = if ($gone) { 'gone ' + (Get-Since $gone) }
           elseif ($act.ChatState -eq 0) { if ($stale) { 'stalled' } else { 'working' } }
           elseif ($act.ChatState -eq 4) { 'waiting' }
           elseif ($act.ChatState -eq 3) { 'error' }
           else { 'idle' }   # complete, cancelled, or nothing asked yet
  $cwd = Normalize-Path ([string]$e.Cwd)
  $git = Get-GitInfo $cwd
  $began = if ($act.Created) { $act.Created } else { $e.File.CreationTime }
  $startMs = ([DateTimeOffset]$began).ToUnixTimeMilliseconds()
  if ($sample -and (Test-SampleActivity ([bool]$gone) $script:History[$id])) { Add-Sample $id $state 0 }
  if ($gone) { [void]$script:FreshIds.Add($id) }
  [pscustomobject]@{
    NAME     = 'copilot-' + $(if ($id.Length -gt 8) { $id.Substring(0, 8) } else { $id })
    TITLE    = $act.Title
    KIND     = 'interactive'
    VIA      = 'copilot'
    STATE    = $state
    PID      = '-'   # it runs inside VS Code: no process of its own
    'CPU(s)' = '-'
    'MEM(MB)'= '-'
    AGE      = Get-Age $startMs $gone
    IDLE     = Get-Since $e.Written
    CACHE    = '-'
    RECACHE  = '-'
    _Cache   = $null
    TURN     = if ($act.TurnStart -and $state -in 'working', 'waiting') { Get-Since $act.TurnStart } else { '' }
    TURNS    = $act.Turns
    TOOLS    = $act.Tools
    CTX      = if ($act.Ctx -ne '-') { "$($act.Ctx)K" } else { '-' }
    CMP      = ''
    MODEL    = $act.Model
    BRANCH   = $(if ($git.Worktree) { 'wt:' + $git.Branch } else { $git.Branch })
    COST     = if ($act.Cost -gt 0) { '${0:N2}' -f $act.Cost } else { '-' }   # dollars: Copilot credits at their price, or tokens on an API key
    RATE     = Format-Rate ([double]$act.Cost) $began $gone
    ACTIVITY = $script:History[$id]
    'LAST ACTION' = $act.Last
    CWD      = $(if ($cwd) { $cwd } else { '-' })
    _Agent      = 'copilot'
    _Copilot    = $e
    _SessionId  = $id
    _Parent     = $null
    _Git        = $git
    _Jobs       = @()
    _KidJobs    = 0
    _Helpers    = 0
    _Hooks      = @()
    _LaunchCwd  = $cwd
    _Order      = 2000000
    _Gone       = $gone
    _Cleared    = $false
    _Successor  = ''
    _LaunchedBy = $null
    _AgentCost  = 0.0
    _AgentN     = 0
    _Act        = $act
    _Transcript = $e.File.FullName
    _StartedAt  = $began
    _Src        = [pscustomobject]@{ sessionId = $id; startedAt = $startMs; cwd = $cwd; pid = $null; kind = 'interactive'; title = $act.Title }
    _LiveKids   = 0
    _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null
    _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null
  }
}
function Build-CopilotPeek([object]$r) {
  $e = $r._Copilot; $act = $r._Act; $name = (Get-PlainSessionText $r.NAME).Trim()
  $names = @('Pending', 'Complete', 'Cancelled', 'Failed', 'NeedsInput')
  $said = if ($null -ne $act.ChatState -and $act.ChatState -ge 0 -and $act.ChatState -lt $names.Count) { $names[$act.ChatState] } else { 'no request yet' }
  $lines = @(
    @{ Text = "  ctop — $name   (live)"; Inverse = $true },
    '',
    "  NAME         $name      a GitHub Copilot chat in VS Code$(if ($e.Product -ne 'Code') { " ($(Get-PlainSessionText $e.Product))" })",
    $(if ($r.TITLE) { Peek-Block 'TITLE' $r.TITLE } else { $null }),
    $(if ($r._Gone) { "  GONE         $(Get-Since $r._Gone) ago   ($(if ($e.Running) { "not written for over $($script:CopilotActiveMin) min" } else { 'VS Code is not running' }))" } else { $null }),
    "  STATE        $(Paint (Get-PlainSessionText $r.STATE) (Cell-Color 'STATE' $r))      the chat file says: $said$(if ($r.STATE -eq 'stalled') { " (no write for over $($script:CopilotStallMin) min)" })",
    "  LAG          VS Code saves a chat about once a minute: a reply that has finished can still read Pending until then",
    "  PID          none: the chat runs inside VS Code",
    "  STARTED      $(if ($r._StartedAt) { ([datetime]$r._StartedAt).ToString('yyyy-MM-dd HH:mm:ss') } else { '-' })   (age $(Get-PlainSessionText $r.AGE))",
    $(Get-PeekTimeLines $r),
    $(Peek-Block 'TOOLS' "$($r.TOOLS) calls$(if ($act.ToolMix) { ':  ' + $act.ToolMix })"),
    "  CTX          $(Get-PlainSessionText $r.CTX) tokens in context$(if ($act.CtxLimit) { " of $([math]::Round($act.CtxLimit / 1000))K" })      MODEL $(Paint (Get-PlainSessionText $r.MODEL) (Cell-Color 'MODEL' $r))$(if ($act.ModelId) { " ($(Get-PlainSessionText $act.ModelId))" })      BRANCH $(Get-PlainSessionText $r.BRANCH)",
    $(Get-PeekThinkingLine $act),
    "  COST         $(Format-CopilotCost $act)     tokens: prompt $(Get-PlainSessionText $act.InTok)  completion $(Get-PlainSessionText $act.OutTok)",
    $(Get-PeekActivityLine $r '█ working', '· idle', '▁ waiting on you'),
    $(Peek-Block 'LAST ACTION' $(if ($act.LastFull) { $act.LastFull } else { $r.'LAST ACTION' })),
    "  CWD          $(Get-PlainSessionText $r.CWD)",
    "  SESSION ID   $(Get-PlainSessionText $r._SessionId)",
    "  CHAT FILE    $(Get-PlainSessionText $r._Transcript)"
  )
  $flat = @(); foreach ($l in $lines) { if ($null -eq $l) { continue }; $flat += $l }
  return ,$flat
}

# ---- GitHub Copilot CLI ---------------------------------------------------------------
# The copilot command (npm @github/copilot) and VS Code's Copilot CLI agent, which runs the same runtime
# (copilot-runtime.exe; its sessions say client_name vscode-agent-host), keep a folder per session in
# $COPILOT_HOME/session-state/<session id>/ (COPILOT_HOME defaults to ~/.copilot: `copilot help config` and
# `copilot help environment`, CLI 1.0.114):
#   workspace.yaml     id, cwd, git_root, branch, client_name (github/cli, vscode-agent-host), name (the
#                      title: the first prompt unless renamed), created_at, updated_at; flat key: value lines
#   events.jsonl       the event log, only appended to: one {"type":"<type>","data":{…},"id":…,"timestamp":…}
#                      a line, type first (all 27,049 lines of 130 real sessions, 2026-11-22)
#   inuse.<pid>.lock   the pid of the process that has the session open (with inuse.<pid>.hold, held open)
# Seen on Windows 2026-11-22 (CLI 1.0.114): the lock is written as a `copilot -p` run starts and is gone as
# it exits; a session that ended cleanly ends in session.shutdown; a process that was killed leaves its lock,
# and the pid can go to another process later (one stale lock named a pwsh started weeks after it). Each
# model call writes a session.usage_record whose inputTokens is the whole prompt, cache reads and writes
# included (inputTokens >= cacheReadTokens + cacheWriteTokens in all 3,038 records). Its cost is 0 on your
# own key (isByok): such a call is priced here from its tokens at the model's API price.
function Get-CopilotCliHome {
  $v = "$env:COPILOT_HOME".Trim(); if ($v) { return $v }
  return (Join-Path $HOME '.copilot')
}
# workspace.yaml's top-level keys as a hashtable ($null when it can't be read). Quoted values are
# unquoted; a block value (key: | or key: >) is its indented lines, joined with newlines.
function Read-CopilotCliYaml([string]$path) {
  $text = $null; try { $text = Read-SharedText $path } catch { return $null }
  $h = @{}; $block = $null
  foreach ($line in ($text -split "`r?`n")) {
    if ($block) {
      if ($line -match '^(\s|$)') { $h[$block] = $(if ($h[$block]) { $h[$block] + "`n" }) + $line.Trim(); continue }
      $block = $null
    }
    if ($line -notmatch '^([A-Za-z_][\w-]*):[ \t]*(.*)$') { continue }
    $k = $Matches[1]; $v = $Matches[2].Trim()
    if ($v -match '^[|>][-+]?$') { $h[$k] = ''; $block = $k; continue }
    if ($v.Length -ge 2 -and $v[0] -eq [char]34 -and $v[-1] -eq [char]34) { $v = Unescape-Json $v.Substring(1, $v.Length - 2) }
    elseif ($v.Length -ge 2 -and $v[0] -eq [char]39 -and $v[-1] -eq [char]39) { $v = $v.Substring(1, $v.Length - 2).Replace("''", "'") }
    $h[$k] = $v
  }
  return $h
}
# The pid of the live process holding the session, or $null. A lock counts only while its pid names a
# process that started no later than the lock was written (+5 s): a later process given the same pid did
# not write it. The lock's time, not the session's: `copilot --resume` opens an old session in a new process.
# A lock found dead stays dead (no later process can have written it), so it is not looked up again until
# the file changes: looking up 13 stale locks among 139 sessions takes 124 ms a call on Windows PowerShell
# 5.1. A process whose start time can't be read is not shown to have written the lock, and is not the owner:
# one's own copilot processes are taken to have a readable start time on Windows, Linux and macOS, so such a
# lock is dead like the rest.
$script:CopilotCliDeadLocks = @{}   # lock path|write ticks -> $true
function Get-CopilotCliOwner([IO.FileInfo[]]$locks, [scriptblock]$getStart) {
  foreach ($f in $locks) {
    if ($f.Name -notmatch '^inuse\.(\d{1,9})\.lock$') { continue }
    $p = [int]$Matches[1]
    $f.Refresh()   # the list is kept while the folder is unchanged, and a lock written again in place does not change it
    $k = $f.FullName + '|' + $f.LastWriteTimeUtc.Ticks
    if ($script:CopilotCliDeadLocks.ContainsKey($k)) { continue }
    if (Test-ProcessSince $p $f.LastWriteTimeUtc $getStart -Verified) { return $p }
    $script:CopilotCliDeadLocks[$k] = $true
  }
  return $null
}
# A model id as the MODEL column shows it: the provider's prefix and claude- dropped
# (customendpoint/example (local proxy)/gemini-4-argon -> gemini-4-argon, Anthropic/claude-opus-5-5 -> opus-5-5).
function Get-CopilotCliModel([string]$id) { ((("$id".Trim()) -split '/')[-1]) -replace '^claude-', '' }
# One events.jsonl, read as it grows: each call reads only the lines appended since the last (as Update-Scan
# does for a transcript), and starts over when the file was cut, rewritten in place or replaced (its first
# 256 bytes differ, or no line ends where the last read did), or the price table changed. Only the event types below are parsed: a tool's result,
# a hook's output and the like are skipped by their type, which every line starts with.
# A log that can't be opened (held exclusively for a moment) is not a replaced one: the scan comes back
# unchanged with Unread set, and the roster keeps its last read and tries again.
$script:CopilotCliScans = @{}   # events.jsonl path -> scan state
# The thinking level an event records, with the model it goes with: session.start and session.model_change
# carry reasoningEffort (null when the model has none), and so does each model call's usage record (seen
# 2026-11-30 in 3,519 usage records on one machine). -ModelSet: the event changed the model shown (start,
# resume, a model change, a call on another model); one that records no level then leaves none, so a later
# change back to an earlier model does not bring back that model's old level. Otherwise an event without the
# field changes nothing.
function Set-CopilotCliEffort($st, $d, [string]$model, [switch]$ModelSet) {
  $has = $null -ne $d -and $d.PSObject.Properties['reasoningEffort']
  if (-not $has) { if ($ModelSet) { $st.Effort = ''; $st.EffortModel = '' }; return }
  $v = $d.reasoningEffort
  $st.Effort = if ($v -is [string]) { $v.Trim() } else { '' }
  $st.EffortModel = $model
}
function New-CopilotCliScan([IO.FileInfo]$f) {
  @{ Path = $f.FullName; Head = (Get-HeadPrint $f.FullName); Write = 0L; Offset = 0L; PriceVer = $script:PriceVer; Unread = $false
     Started = $null; Model = ''; Effort = ''; EffortModel = ''; Cwd = ''; Branch = ''; Headless = $false; First = ''
     Turns = 0; Tools = 0; ToolCounts = @{}; AfterPrompt = $false
     OpenTools = [hashtable]::new([StringComparer]::Ordinal); OpenTurns = [hashtable]::new([StringComparer]::Ordinal); OpenPerms = [hashtable]::new([StringComparer]::Ordinal)   # ids told apart by case
     Last = ''; LastAt = $null; TurnStart = $null; Cost = 0.0; EarlierCost = 0.0; InTok = 0L; OutTok = 0L; CacheR = 0L; CacheW = 0L
     Calls = 0; Unpriced = 0; UnpricedModels = @{}; Billed = 0; Ctx = 0L; CtxLimit = 0L
     Compacts = 0; LastCompactAt = $null; LastCompactPreTokens = 0L; ShutdownAt = $null; ShutdownType = ''; Error = ''; Aborted = $false }
}
function Update-CopilotCliScan([IO.FileInfo]$f) {
  $st = $script:CopilotCliScans[$f.FullName]
  $write = $f.LastWriteTimeUtc.Ticks
  if ($st) {
    $st.Unread = $false
    $stale = $st.PriceVer -ne $script:PriceVer -or $f.Length -lt $st.Offset -or
             ($f.Length -eq $st.Offset -and $st.Write -and $st.Write -ne $write)
    if (-not $stale -and $f.Length -gt $st.Offset -and $st.Offset -gt 0) {
      # the head compared (Test-SameHead's check), told apart from a head that can't be read
      $hn = [Convert]::FromBase64String("$($st.Head)").Length
      $h = Get-HeadPrint $f.FullName $hn
      if ($hn -and -not $h) { $st.Unread = $true; return $st }
      $stale = $h -cne $st.Head
      if (-not $stale) {
        # what was read ended a line: with no line end there now, the log was written anew from the same start
        $fs = $null
        try { $fs = Open-Shared $f.FullName; $null = $fs.Seek($st.Offset - 1, 'Begin'); $stale = $fs.ReadByte() -ne 10 }
        catch { $st.Unread = $true; return $st } finally { if ($fs) { $fs.Dispose() } }
      }
    }
    if ($stale) { $st = $null }
  }
  if (-not $st) {
    $st = New-CopilotCliScan $f
    if (-not $st.Head -and $f.Length -gt 0) { $st.Unread = $true; return $st }   # not kept: a scan with no head would match any file
    $script:CopilotCliScans[$f.FullName] = $st
  }
  if ($f.Length -eq $st.Offset) { $st.Write = $write; return $st }
  $fs = $null; $buf = $null; $n = 0
  try {
    $fs = Open-Shared $f.FullName
    $null = $fs.Seek($st.Offset, 'Begin')
    $buf = New-Object byte[] ($f.Length - $st.Offset)
    $n = $fs.Read($buf, 0, $buf.Length)
  } catch { $st.Unread = $true; return $st } finally { if ($fs) { $fs.Dispose() } }
  if ($n -le 0) { return $st }
  $lastNl = [Array]::LastIndexOf($buf, [byte]10, $n - 1)
  if ($lastNl -lt 0) { return $st }   # no whole line yet
  if (-not $st.Head) { $st.Head = Get-HeadPrint $f.FullName }   # the file was empty when this scan began
  $st.Offset += $lastNl + 1
  $st.Write = $write
  foreach ($line in ([Text.Encoding]::UTF8.GetString($buf, 0, $lastNl)).Split("`n")) {
    if (-not $line.StartsWith('{"type":"')) { $line = $line.TrimStart([char]0xFEFF, ' ', "`t", "`r"); if (-not $line.StartsWith('{"type":"')) { continue } }
    $q = $line.IndexOf([char]34, 9); if ($q -lt 0) { continue }
    $type = $line.Substring(9, $q - 9)
    if ($type -ceq 'tool.execution_complete') {
      # its result can be megabytes: only its toolCallId, which comes first in its data
      if ($line -match '^\{"type":"tool\.execution_complete","data":\{"toolCallId":"([^"\\]+)"') { $st.OpenTools.Remove($Matches[1]) }
      else { try { $st.OpenTools.Remove([string](ConvertFrom-Json -InputObject $line -ErrorAction Stop).data.toolCallId) } catch { } }
      continue
    }
    if ($type -ceq 'system.message') { if (-not $st.Headless -and $line.Contains('running in non-interactive mode')) { $st.Headless = $true }; continue }
    if ($type -cnotin 'session.start', 'session.resume', 'session.model_change', 'user.message', 'assistant.message', 'assistant.turn_start', 'assistant.turn_end',
                      'tool.execution_start', 'session.usage_record', 'session.compaction_start', 'session.compaction_complete', 'session.shutdown', 'session.error', 'abort',
                      'permission.requested', 'permission.completed') { continue }
    $o = $null
    try { $o = ConvertFrom-Json -InputObject $line -ErrorAction Stop } catch {
      # cut short, or a tool's input it refuses (two keys that differ in case, an empty one): nothing is read from
      # it but that a permission was asked, whose id comes first
      if ($line -match '^\{"type":"permission\.requested","data":\{"requestId":"([^"\\]+)"') { $st.OpenPerms[$Matches[1]] = $true }
      continue
    }
    $d = $o.data; if ($null -eq $d) { continue }
    $at = ConvertFrom-IsoTime $o.timestamp
    switch -CaseSensitive ($type) {
      'session.start' {
        $st.Started = ConvertFrom-IsoTime $d.startTime; if (-not $st.Started) { $st.Started = $at }
        if ($d.selectedModel) { $st.Model = [string]$d.selectedModel; Set-CopilotCliEffort $st $d $st.Model -ModelSet }
        if ($d.context) { $st.Cwd = [string]$d.context.cwd; $st.Branch = [string]$d.context.branch }
      }
      'session.resume' {
        # a session opened again: it runs once more, whatever ended it before. Nothing the last run left
        # pending is still out (a prompt, a tool, a turn, a permission): a killed process writes no shutdown
        # (else a prompt, a kill, then a resume would stay thinking)
        $st.ShutdownAt = $null; $st.ShutdownType = ''; $st.OpenTools.Clear(); $st.OpenTurns.Clear(); $st.OpenPerms.Clear(); $st.AfterPrompt = $false
        # AGE and RATE are of this run, as a Claude Code session's are; COST stays of every run
        if ($at) { $st.Started = $at }; $st.EarlierCost = $st.Cost
        # a new run: its level is what this event records, with the model it names or the one shown (none: no level
        # until a call or a model change says one, never the last run's)
        if ($d.selectedModel) { $st.Model = [string]$d.selectedModel }
        Set-CopilotCliEffort $st $d $st.Model -ModelSet
        if ($d.context -and $d.context.cwd) { $st.Cwd = [string]$d.context.cwd; $st.Branch = [string]$d.context.branch }
      }
      'session.model_change' { if ($d.newModel) { $st.Model = [string]$d.newModel; Set-CopilotCliEffort $st $d $st.Model -ModelSet } }
      'user.message' {
        $text = [string]$d.content
        # a prompt of yours: no source. Not autopilot's own continuation (source autopilot), nor a message
        # another agent sent (source agent-<its session id>). In 180 real prompts, 2026-11-22: 162 with
        # no source, 3 autopilot, 15 agent-…; parentAgentTaskId is on nearly all, so it marks nothing.
        $src = [string]$d.source
        if (-not $d.isAutopilotContinuation -and (-not $src -or $src -eq 'user')) {
          $st.Turns++; $st.TurnStart = $at
          if (-not $st.First -and $text.Trim()) { $st.First = $text.Trim() }
        }
        $st.AfterPrompt = $true; $st.Error = ''; $st.Last = 'prompt: ' + $text; $st.LastAt = $at
      }
      'assistant.turn_start' { $st.OpenTurns["$($d.parentToolCallId)|$($d.turnId)"] = $true; $st.AfterPrompt = $false }
      'assistant.turn_end'   { $st.OpenTurns.Remove("$($d.parentToolCallId)|$($d.turnId)") }
      'assistant.message' {
        $st.AfterPrompt = $false
        $text = [string]$d.content
        if ($text.Trim()) { $st.Last = $text; $st.LastAt = $at }
      }
      'tool.execution_start' {
        $name = [string]$d.toolName
        $st.Tools++; if ($name) { $st.ToolCounts[$name] = 1 + [int]$st.ToolCounts[$name] }
        if ($d.toolCallId) { $st.OpenTools[[string]$d.toolCallId] = $name }
        $arg = ''; if ($d.arguments) { foreach ($p in $d.arguments.PSObject.Properties) { if ($p.Value -is [string] -and $p.Value.Trim()) { $arg = $p.Value; break } } }
        $st.Last = $name + $(if ($arg) { ': ' + $arg }); $st.LastAt = $at
      }
      'permission.requested' { if ($d.requestId) { $st.OpenPerms[[string]$d.requestId] = $true } }
      'permission.completed' { if ($d.requestId) { $st.OpenPerms.Remove([string]$d.requestId) } }
      'session.usage_record' {
        $u = $d.usage; if ($null -eq $u) { break }
        $own = -not $u.parentToolCallId
        try {
          $in = [long]$u.inputTokens; $cr = [long]$u.cacheReadTokens
          $cw = [long]$u.cacheWriteTokens; $out = [long]$u.outputTokens
          if ($own) { $limit = [long]$u.maxPromptTokens }
          $sourceModel = [string]$u.model
        } catch { break }
        $model = Get-CopilotPricingModel $sourceModel
        # billed by Copilot: isByok false, or (from CLI 1.0.116 on, whose records have no isByok) an amount of credits
        # reported for the call: inference from the CLI's published types, as no such record was at hand
        $billed = $u.isByok -eq $false -or ($u.aiCreditsStatus -and $u.aiCreditsStatus -cne 'unavailable')
        $p = if (-not $billed) { Get-Price $model $in -Table $(if ($model -like 'gpt-*') { $script:OpenAIPricing } else { $script:Pricing }) }
        if ($p) { try { $ttl = [long]$u.cachePolicyTtlSeconds } catch { break } }
        $st.Calls++; $st.InTok += $in; $st.OutTok += $out; $st.CacheR += $cr; $st.CacheW += $cw
        if ($own) {   # the session's own context, not a subagent's
          if ($in -gt 0) { $st.Ctx = $in }
          if ($limit -gt 0) { $st.CtxLimit = $limit }
          if ($u.model) {
            # a call on another model than the one shown changes the model shown: its level goes with it, or none
            $changed = (Get-CopilotPricingModel $sourceModel) -cne (Get-CopilotPricingModel ([string]$st.Model))
            $st.Model = $sourceModel; Set-CopilotCliEffort $st $u $sourceModel -ModelSet:$changed
          }
        }
        if ($billed) { $st.Billed++; break }   # billed by Copilot, not to a key: no price here
        if (-not $p) { $st.Unpriced++; if ($model) { $st.UnpricedModels[$model] = $true }; break }
        $wRate = if ($ttl -ge 3600) { $p.W1h } else { $p.W5 }
        $st.Cost += ([math]::Max(0L, $in - $cr - $cw) * $p.In + $cw * $wRate + $cr * $p.Read + $out * $p.Out) / 1e6
      }
      'session.compaction_start' { $st.OpenTurns['compaction'] = $true }   # a model call, in a turn or on its own
      'session.compaction_complete' {
        $st.OpenTurns.Remove('compaction')
        if ($d.success -ne $false) {
          try { $pre = [long]$d.preCompactionTokens } catch { break }
          $st.Compacts++; $st.LastCompactAt = $at; $st.LastCompactPreTokens = $pre
        }
      }
      'session.error' { $st.Error = [string]$d.message; $st.AfterPrompt = $false }
      'abort' { $st.OpenTools.Clear(); $st.OpenTurns.Clear(); $st.OpenPerms.Clear(); $st.AfterPrompt = $false; $st.Aborted = $true }
      'session.shutdown' { $st.ShutdownAt = $at; $st.ShutdownType = [string]$d.shutdownType; $st.OpenTools.Clear(); $st.OpenTurns.Clear(); $st.OpenPerms.Clear(); $st.AfterPrompt = $false }
    }
  }
  return $st
}
# What a session's log says, in the same fields as Get-LastAction (a new object only when the scan read
# something new: the row cache compares them). STATE: waiting (a permission or your answer), working (a tool
# runs), thinking (a model call is out, or a prompt was just sent), idle.
function Get-CopilotCliSummary($st) {
  $out = [ordered]@{ State = '-'; Last = '-'; LastFull = ''; Questions = @(); ToolLog = @(); Handback = $false; Synthetic = $false; SysError = $false; Cwd = ''; GitBranch = ''; ToolMix = ''; Compacts = 0; LastCompactAt = $null; LastCompactTrigger = ''; LastCompactPreTokens = 0; Turns = '-'; Model = '-'; Ctx = '-'; Tools = '-'; TurnStart = $null; Cost = 0.0; InTok = 0; OutTok = 0; CacheR = 0; CacheW = 0
                     Started = $null; Effort = ''; Headless = $false; First = ''; Calls = 0; Unpriced = 0; UnpricedModels = ''; Billed = 0; CtxLimit = 0; ShutdownAt = $null; ShutdownType = ''; Error = ''; Offset = 0L }
  if (-not $st) { return $out }
  # waiting: a permission asked, or the CLI's ask_user tool running (it runs until you answer)
  $out.State = if ($st.OpenPerms.Count -or @($st.OpenTools.Values) -ccontains 'ask_user') { 'waiting' } elseif ($st.OpenTools.Count) { 'working' } elseif ($st.OpenTurns.Count -or $st.AfterPrompt) { 'thinking' } else { 'idle' }
  if ($st.Last) { $out.LastFull = $st.Last; $out.Last = Get-LastPreview $st.Last }
  $out.Cwd = $st.Cwd; $out.GitBranch = $st.Branch
  $out.ToolMix = ($st.ToolCounts.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ' · '
  $out.Compacts = $st.Compacts; $out.LastCompactAt = $st.LastCompactAt; $out.LastCompactPreTokens = $st.LastCompactPreTokens
  $out.Turns = $st.Turns; $out.Tools = $st.Tools; $out.TurnStart = $st.TurnStart
  $out.Model = if ($st.Model) { Get-CopilotCliModel $st.Model } else { '-' }
  $out.Ctx = if ($st.Ctx -gt 0) { [math]::Round($st.Ctx / 1000) } else { '-' }
  $out.Cost = $st.Cost; $out.EarlierCost = $st.EarlierCost; $out.InTok = $st.InTok; $out.OutTok = $st.OutTok; $out.CacheR = $st.CacheR; $out.CacheW = $st.CacheW
  # the thinking level only for the model it was recorded with: a model change, a resume or a call on another
  # model that records none leaves no level, rather than the last model's
  # (compared as the ids pricing uses: the vendor path dropped, the rest kept)
  $em = if ($st.EffortModel) { Get-CopilotPricingModel $st.EffortModel } else { '' }
  $out.Effort = if ($st.Effort -and $em -and $em -ceq (Get-CopilotPricingModel ([string]$st.Model))) { $st.Effort } else { '' }
  $out.Started = $st.Started; $out.Headless = $st.Headless; $out.First = $st.First
  $out.Calls = $st.Calls; $out.Unpriced = $st.Unpriced; $out.UnpricedModels = (@($st.UnpricedModels.Keys) | Sort-Object) -join ', '; $out.Billed = $st.Billed
  $out.CtxLimit = $st.CtxLimit; $out.ShutdownAt = $st.ShutdownAt; $out.ShutdownType = $st.ShutdownType; $out.Error = $st.Error; $out.Offset = $st.Offset
  return $out
}
# The sessions to list, read every -RosterInterval s: live ones (a lock whose process runs), and ended
# ones inside the keep window (gone at their session.shutdown, else when the log was last written: a
# process that was killed writes no shutdown). A session with no events yet (VS Code's agent opens empty
# ones it may never use) is not listed. A live session's log is always read; an ended one's within
# $budgetMs per call, newest first, at least one a call, the rest counted in CopilotCliPending (as Cline);
# a log that can't be read is tried again every call, and spends neither that one read nor the budget.
# Listed whatever their KIND: a `copilot -p` run is headless, and these runs are what this reader is for.
$script:CopilotCliAt = [datetime]::MinValue
$script:CopilotCliRows = @()
$script:CopilotCliPending = 0
$script:CopilotCliBuildMs = 120
$script:CopilotCliYamls = @{}   # workspace.yaml path -> @{ Length; Write; Y }
$script:CopilotCliActs = @{}    # events.jsonl path -> @{ Length; Write; PriceVer; Act; Sig }: one summary object per read
$script:CopilotCliDirs = @{}    # session folder -> @{ Write (the folder's); Locks; EvWrite }
function Update-CopilotCliRoster([scriptblock]$getStart = ${function:Get-ProcessStart}, [int]$budgetMs = $(if ($null -ne $script:CopilotCliBuildMs) { $script:CopilotCliBuildMs } else { 120 })) {
  $now = Get-Date
  $script:CopilotCliAt = $now
  $sw = [Diagnostics.Stopwatch]::StartNew(); $readOne = $false; $pending = 0; $failMs = 0L
  $list = [Collections.Generic.List[object]]::new()
  $root = [IO.DirectoryInfo]::new((Join-Path (Get-CopilotCliHome) 'session-state'))
  $dirs = @(); if ($root.Exists) { try { $dirs = $root.GetDirectories() } catch { } }
  # the keep window as one cut-off time ($null: keep 0, no ended session is listed)
  $keepMin = [int]$script:KeepMin
  $keepCut = if ($keepMin) { Get-KeepCut $now $keepMin }
  # A folder's own write time moves when a file is made or deleted in it (a lock taken or let go, the log
  # started), so its locks are listed again only then. A folder with no lock is a session no process has
  # open, and its log is not written to (inference: every writer seen holds a lock): its log's last write
  # is kept, and an old one costs no look at the disk. 139 folders take 55 ms a call to stat and list on
  # Windows PowerShell 5.1, every -RosterInterval.
  $cands = [Collections.Generic.List[object]]::new()
  $dirSeen = @{}
  foreach ($d in $dirs) {
    $dirSeen[$d.FullName] = $true
    $c = $script:CopilotCliDirs[$d.FullName]
    if (-not $c -or $c.Write -ne $d.LastWriteTimeUtc.Ticks) {
      $locks = [IO.FileInfo[]]@(); try { $locks = $d.GetFiles('inuse.*.lock') } catch { }
      $c = @{ Write = $d.LastWriteTimeUtc.Ticks; Locks = $locks; EvWrite = $null; Pid = $(if ($c) { $c.Pid }) }   # Pid: the process that had it open, until the log is read to its end
      $script:CopilotCliDirs[$d.FullName] = $c
    }
    # a run that a session launched is read to its end, listed or not: its last call is logged as it ends, after the last
    # frame that showed it running, and counts in the launcher's Σ (as in Read-Roster)
    $launch = if ($null -ne $c.Pid -and $script:Launched) { $script:Launched[$d.Name] }
    if ($launch -and $launch.Pid -cne [string]$c.Pid) { $launch = $null }   # you had it open since: not the launcher's
    # no lock, and its log last written before the window: it ended before it (it ends at its last write or before)
    if (-not $launch -and -not $c.Locks.Length -and $null -ne $c.EvWrite -and -not ($keepCut -and $c.EvWrite -ge $keepCut)) { continue }
    $ev = [IO.FileInfo]::new([IO.Path]::Combine($d.FullName, 'events.jsonl'))
    if (-not $ev.Exists) { $c.EvWrite = [datetime]::MinValue; continue }
    $c.EvWrite = $ev.LastWriteTimeUtc
    if ($ev.Length -eq 0) { continue }
    if (-not $launch -and -not $c.Locks.Length -and -not ($keepCut -and $ev.LastWriteTimeUtc -ge $keepCut)) { continue }
    $cands.Add(@{ Dir = $d; Ev = $ev; Locks = $c.Locks; Seen = $c; Launch = $launch })
  }
  if ($script:CopilotCliDirs.Count -gt $dirSeen.Count) { foreach ($k in @($script:CopilotCliDirs.Keys)) { if (-not $dirSeen.ContainsKey($k)) { $script:CopilotCliDirs.Remove($k) } } }
  $arr = $cands.ToArray(); $keys = [long[]]::new($arr.Count)
  for ($i = 0; $i -lt $arr.Count; $i++) { $keys[$i] = -$arr[$i].Ev.LastWriteTimeUtc.Ticks }
  [Array]::Sort([Array]$keys, [Array]$arr)   # newest first, in place (the casts: see Get-KeptDeparted)
  $seen = @{}
  foreach ($x in $arr) {
    $ev = $x.Ev; $dir = $x.Dir.FullName
    $owner = if ($x.Locks.Length) { Get-CopilotCliOwner $x.Locks $getStart } else { $null }
    if ($null -ne $owner) { $x.Seen.Pid = $owner }
    elseif ($x.Launch) { $ev.Refresh(); if (-not $ev.Exists -or $ev.Length -eq 0) { continue } }   # its last call can have come since the folder was listed
    $lastWrite = $ev.LastWriteTime
    $prev = $script:CopilotCliActs[$ev.FullName]
    if ($null -eq $owner -and -not $x.Launch -and -not ($keepCut -and $ev.LastWriteTimeUtc -ge $keepCut)) { continue }   # ended before the window (its lock was stale)
    $seen[$ev.FullName] = $true
    $fresh = $prev -and $prev.Length -eq $ev.Length -and $prev.Write -eq $ev.LastWriteTimeUtc -and $prev.PriceVer -eq $script:PriceVer
    if ($fresh) { $act = $prev.Act }
    elseif ($null -ne $owner -or -not $readOne -or $sw.ElapsedMilliseconds - $failMs -lt $budgetMs) {
      $t0 = $sw.ElapsedMilliseconds
      $scan = Update-CopilotCliScan $ev
      if ($scan.Unread) {
        # can't be read now (held exclusively): the last read stays, not recorded as this length's, so the
        # next call reads it again (not counted pending: a log held for long would make every frame retry).
        # Neither the call's one sure read nor its time is spent on it: else a held newest log would keep an
        # older readable one pending for as long as it is held
        $failMs += $sw.ElapsedMilliseconds - $t0
        if (-not $prev) { continue }   # never read: nothing to show yet
        $act = $prev.Act
      } else {
        if ($null -eq $owner) { $readOne = $true }
        $act = Get-CopilotCliSummary $scan
        if ($prev -and (Get-ActSignature $act) -ceq $prev.Sig) { $act = $prev.Act }   # nothing that shows changed: the same object
        $script:CopilotCliActs[$ev.FullName] = @{ Length = $ev.Length; Write = $ev.LastWriteTimeUtc; PriceVer = $script:PriceVer; Act = $act; Sig = (Get-ActSignature $act) }
      }
    } else {
      $pending++
      if (-not $prev) { continue }   # not read yet: nothing to show
      $act = $prev.Act
    }
    if (-not $act.Turns -and -not $act.Calls) { continue }   # nothing asked yet
    $goneAt = $null
    if ($null -eq $owner) {
      if ($x.Launch) { Set-LaunchCost $x.Launch $act.Cost (Test-PartCost $act); if ($fresh) { $x.Seen.Pid = $null } }   # as it was at the last look: that was its end
      $goneAt = if ($act.ShutdownAt) { $act.ShutdownAt } else { $lastWrite }
      if (-not ($keepCut -and ([datetime]$goneAt).ToUniversalTime() -ge $keepCut)) { continue }
    }
    # workspace.yaml as it is now: read again when its length or write time changes, dropped when it is
    # deleted. One that can't be read keeps the last read, not recorded as read, so the next call tries
    # again. YSig names the read: a gone row is rebuilt when it changes.
    $yf = [IO.FileInfo]::new([IO.Path]::Combine($dir, 'workspace.yaml'))
    $yc = $script:CopilotCliYamls[$yf.FullName]
    if (-not $yf.Exists) {
      if ($yc) { $script:CopilotCliYamls.Remove($yf.FullName); $yc = $null }
    } elseif (-not ($yc -and $yc.Length -eq $yf.Length -and $yc.Write -eq $yf.LastWriteTimeUtc)) {
      $y = Read-CopilotCliYaml $yf.FullName
      if ($y) { $yc = @{ Length = $yf.Length; Write = $yf.LastWriteTimeUtc; Y = $y }; $script:CopilotCliYamls[$yf.FullName] = $yc }
    }
    $y = if ($yc) { $yc.Y } else { @{} }
    $ysig = if ($yc) { "$($yc.Length)|$($yc.Write.Ticks)" } else { '' }
    $list.Add(@{ Agent = 'copilot-cli'; Id = $x.Dir.Name; Dir = $dir; Events = $ev.FullName; Y = $y; YSig = $ysig; Act = $act; Pid = $owner
                 GoneAt = $goneAt; LastWrite = $lastWrite; Cwd = $(if ($y.cwd) { [string]$y.cwd } else { $act.Cwd }) })
  }
  foreach ($k in @($script:CopilotCliActs.Keys)) { if (-not $seen.ContainsKey($k)) { $script:CopilotCliActs.Remove($k); $script:CopilotCliScans.Remove($k) } }
  if ($script:CopilotCliYamls.Count -gt 2 * $list.Count + 50) { $script:CopilotCliYamls = @{} }
  $script:CopilotCliRows = $list.ToArray()
  $script:CopilotCliPending = $pending
}
# A Copilot CLI session as a ctop row: the same fields as a Claude Code row (Build-Rows), _Agent = 'copilot-cli'.
function New-CopilotCliRow($e, [bool]$sample) {
  $act = $e.Act; $id = [string]$e.Id; $gone = $e.GoneAt; $y = $e.Y
  $state = if ($gone) { 'gone ' + (Get-Since $gone) } else { $act.State }
  $cwd = Normalize-Path ([string]$e.Cwd)
  $git = Get-GitInfo $cwd
  $began = if ($act.Started) { $act.Started } elseif ($y.created_at) { ConvertFrom-IsoTime $y.created_at } else { $null }
  $startMs = if ($began) { ([DateTimeOffset]$began).ToUnixTimeMilliseconds() } else { $null }
  $title = if ("$($y.name)".Trim()) { [string]$y.name } elseif ($act.First) { ($act.First -split "`n")[0] } else { '' }
  $kind = if ($act.Headless) { 'headless' } else { 'interactive' }
  $active = $state -in 'working', 'thinking', 'waiting'
  if ($sample -and (Test-SampleActivity ([bool]$gone) $script:History[$id])) { Add-Sample $id $state ([int]$act.Compacts) }
  if ($gone) { [void]$script:FreshIds.Add($id) }
  [pscustomobject]@{
    NAME     = 'cpcli-' + $(if ($id.Length -gt 8) { $id.Substring(0, 8) } else { $id })
    TITLE    = $title
    KIND     = $kind
    VIA      = 'copilot-cli'
    STATE    = $state
    PID      = if ($null -ne $e.Pid) { $e.Pid } else { '-' }
    'CPU(s)' = '-'   # VS Code's agent runtime holds many sessions in one process; the copilot command's is not polled
    'MEM(MB)'= '-'
    AGE      = if ($startMs) { Get-Age $startMs $gone } else { '-' }
    IDLE     = Get-Since $e.LastWrite
    CACHE    = '-'
    RECACHE  = '-'
    _Cache   = $null
    TURN     = if ($act.TurnStart -and $active) { Get-Since $act.TurnStart } else { '' }
    TURNS    = $act.Turns
    TOOLS    = $act.Tools
    CTX      = if ($act.Ctx -ne '-') { "$($act.Ctx)K" } else { '-' }
    CMP      = if ($act.Compacts) { [string]$act.Compacts } else { '' }
    MODEL    = $act.Model
    # Get-GitInfo gives '-' outside a repository, and in a linked worktree whose HEAD can't be read or isn't valid: the
    # branch workspace.yaml recorded then, still marked wt: in a worktree
    BRANCH   = $($b = if ($git.Branch -and $git.Branch -ne '-') { $git.Branch } elseif ($y.branch) { [string]$y.branch } else { '-' }; if ($git.Worktree) { 'wt:' + $b } else { $b })
    COST     = if ($act.Cost -gt 0) { '${0:N2}' -f $act.Cost } else { '-' }
    RATE     = Format-Rate ([double]$act.Cost - [double]$act.EarlierCost) $began $gone
    ACTIVITY = $script:History[$id]
    'LAST ACTION' = $act.Last
    CWD      = $(if ($cwd) { $cwd } else { '-' })
    _Agent      = 'copilot-cli'
    _CopilotCli = $e
    _SessionId  = $id
    _Parent     = $null
    _Git        = $git
    _Jobs       = @()
    _KidJobs    = 0
    _Helpers    = 0
    _Hooks      = @()
    _LaunchCwd  = $cwd
    _Order      = 3000000
    _Gone       = $gone
    _Cleared    = $false
    _Successor  = ''
    _LaunchedBy = Get-Launch $e.Pid ([bool]$act.Headless)   # as a Claude Code session's (Build-Rows)
    _AgentCost  = 0.0
    _AgentN     = 0
    _Act        = $act
    _Transcript = $e.Events
    _StartedAt  = $began
    _Src        = [pscustomobject]@{ sessionId = $id; startedAt = $startMs; cwd = $cwd; pid = $e.Pid; kind = $kind; title = $title }
    _LiveKids   = 0
    _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null
    _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null
  }
}
# What COST covers, for peek: every model call's tokens at the model's API price, or only some of them.
function Format-CopilotCliCost($act) {
  $notes = @()
  if ($act.Unpriced) { $notes += "$(Get-PlainSessionText $act.Unpriced) of $(Get-PlainSessionText $act.Calls) model calls on a model with no price ($(Get-PlainSessionText $act.UnpricedModels))" }
  if ($act.Billed) { $notes += "$(Get-PlainSessionText $act.Billed) of $(Get-PlainSessionText $act.Calls) billed by Copilot, not to a key (not priced)" }
  $head = if ($act.Cost -gt 0) { (Get-PlainSessionText ('${0:N2}' -f $act.Cost)) + " (each model call's tokens at the model's API price)" } else { 'none priced' }
  if ($notes) { $head += '; partial: ' + ($notes -join '; ') }
  return $head
}
function Build-CopilotCliPeek([object]$r) {
  $e = $r._CopilotCli; $act = $r._Act; $y = $e.Y
  $name = (Get-PlainSessionText $r.NAME).Trim(); $client = Get-PlainSessionText $y.client_name
  $where = switch -Regex ($client) { '^github/cli$' { 'run by the copilot command' } '^vscode-agent-host$' { 'run by VS Code''s Copilot CLI agent' } default { if ($client) { "run by $client" } else { '' } } }
  $ended = if ($act.ShutdownAt) { "  ENDED        $(([datetime]$act.ShutdownAt).ToString('yyyy-MM-dd HH:mm:ss'))$(if ($act.ShutdownType) { "   ($(Get-PlainSessionText $act.ShutdownType))" })" }
           elseif ($r._Gone) { '  ENDED        with no shutdown in its log: its process was stopped, or it crashed' } else { $null }
  $lines = @(
    @{ Text = "  ctop — $name   (live)"; Inverse = $true },
    '',
    "  NAME         $name      a GitHub Copilot CLI session $where",
    $(if ($r.TITLE) { Peek-Block 'TITLE' $r.TITLE } else { $null }),
    $(if ($r._Gone) { "  GONE         $(Get-Since $r._Gone) ago" } else { $null }),
    $ended,
    "  KIND         $(Get-PlainSessionText $r.KIND)$(if ($act.Headless) { '   (copilot -p: it runs one prompt, then exits)' })",
    "  STATE        $(Paint (Get-PlainSessionText $r.STATE) (Cell-Color 'STATE' $r))",
    "  PID          $(Get-PlainSessionText $r.PID)      $(if ($client -eq 'vscode-agent-host') { 'VS Code''s Copilot runtime: it holds every session of that window' } elseif ($null -ne $e.Pid) { 'the process holding the session (its inuse lock)' } else { '' })",
    "  STARTED      $(if ($r._StartedAt) { ([datetime]$r._StartedAt).ToString('yyyy-MM-dd HH:mm:ss') } else { '-' })   (age $(Get-PlainSessionText $r.AGE))",
    $(Get-PeekTimeLines $r "      MODEL CALLS $(Get-PlainSessionText $act.Calls)"),
    $(Peek-Block 'TOOLS' "$($r.TOOLS) calls$(if ($act.ToolMix) { ':  ' + $act.ToolMix })"),
    "  CTX          $(Get-PlainSessionText $r.CTX) tokens in context$(if ($act.CtxLimit) { " of $([math]::Round($act.CtxLimit / 1000))K" })      MODEL $(Paint (Get-PlainSessionText $r.MODEL) (Cell-Color 'MODEL' $r))$(if (Get-ThinkingLevel $act) { " ($(Get-ThinkingLevel $act) effort)" })      BRANCH $(Get-PlainSessionText $r.BRANCH)",
    $(if ($act.Compacts) { "  COMPACTIONS  $(Get-PlainSessionText $act.Compacts), the last $(Get-Since $act.LastCompactAt) ago at $([math]::Round($act.LastCompactPreTokens / 1000))K tokens" } else { $null }),
    "  COST         $(Format-CopilotCliCost $act)$(if ($r.RATE -and $r.RATE -ne '-') { "   ($(Get-PlainSessionText $r.RATE)/h)" })",
    "               tokens: prompt $(Get-PlainSessionText $act.InTok) (cache read $(Get-PlainSessionText $act.CacheR), cache write $(Get-PlainSessionText $act.CacheW))  output $(Get-PlainSessionText $act.OutTok)",
    "  PRICES       $(Get-PlainSessionText $script:PriceFrom)",
    $(Get-PeekLauncher $r),
    $(if ($act.Error) { Peek-Block 'ERROR' $act.Error } else { $null }),
    $(Get-PeekActivityLine $r '█ working', '▒ thinking', '· idle', '▁ waiting on you'),
    $(Peek-Block 'LAST ACTION' $(if ($act.LastFull) { $act.LastFull } else { $r.'LAST ACTION' })),
    "  CWD          $(Get-PlainSessionText $r.CWD)",
    "  SESSION ID   $(Get-PlainSessionText $r._SessionId)$(if ($act.Headless -or $r._Gone) { "      resume: $(Get-PlainSessionText (Get-ResumeCommand $r))" })",
    "  EVENTS       $(Get-PlainSessionText $r._Transcript)"
  )
  $flat = @(); foreach ($l in $lines) { if ($null -eq $l) { continue }; $flat += $l }
  return ,$flat
}

# ---- roster feed (asynchronous) ---------------------------------------------
# claude takes 0.4 s of a processor to say who is there, and what it says of a session with a process is what Claude Code's registry has.
# So its last answer (Asked) stands until a file of the registry has changed or a session's process has ended, and for 10 s at most: of a
# background session with no process the registry says nothing.
# What can be seen of the registry without opening a file; $null where it cannot be looked at.
function Get-RegistryStamp { try { 'files:' + (@(foreach ($f in ([IO.DirectoryInfo](Join-Path $ConfigDir 'sessions')).GetFiles('*.json')) { "$($f.Name)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)" }) -join "`n") } catch { $null } }
function Test-AnswerStands($asked, $stamp) {
  if (-not $asked -or -not $stamp -or $asked.Stamp -cne $stamp -or (Test-Waited $asked.At 10)) { return $false }
  foreach ($x in $asked.Sessions) { if ($x.pid -and -not (Find-Process $x.pid)) { return $false } }
  return $true
}
# Starts `claude agents --json` as a windowless child (no console => can't retitle this
# tab or write escapes into it) and returns immediately. Read-Roster polls for completion.
# Where claude's last answer stands, that is the poll's; $now: claude is asked all the same.
function Start-RosterPoll([switch]$now) {
  if (-not $script:ClaudeCmd) {
    # no claude command: the registry is a handful of small files, read now; Read-Roster takes it next
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $script:Poll = @{ Registry = @(Get-RegistryRoster); Started = $sw }
    return
  }
  $stamp = Get-RegistryStamp   # before claude looks: what changes meanwhile is asked for again
  if (-not $now -and (Test-AnswerStands $script:Asked $stamp)) { $script:Poll = @{ Registry = $script:Asked.Sessions; Known = $true; Started = [Diagnostics.Stopwatch]::StartNew() }; return }
  $script:Asked = $null
  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  if ($script:ClaudeCmd -match '\.(cmd|bat)$') {
    $psi.FileName  = 'cmd.exe'
    $psi.Arguments = "/d /c `"`"$script:ClaudeCmd`" agents --json`""
  } else {
    $psi.FileName  = $script:ClaudeCmd
    $psi.Arguments = 'agents --json'
  }
  $psi.UseShellExecute        = $false
  $psi.CreateNoWindow         = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError  = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  # The claude command found at start can be gone or half-written now (uninstalled, or caught mid-update):
  # this poll then reads the registry, as with no claude command at all. A .cmd is run by cmd.exe, which
  # starts whether or not the .cmd is still there: so the file itself is looked for first.
  $proc = $null
  if (Test-Path -LiteralPath $script:ClaudeCmd -PathType Leaf) {
    try { $proc = [System.Diagnostics.Process]::Start($psi) } catch { Write-Trace "claude would not start: $($_.Exception.Message)" }
  } else { Write-Trace "claude is gone: $($script:ClaudeCmd)" }
  if (-not $proc) { $script:Poll = @{ Registry = @(Get-RegistryRoster); Started = [Diagnostics.Stopwatch]::StartNew() }; return }
  # Async readers so a full pipe buffer can never deadlock the child.
  $script:Poll = @{
    Proc    = $proc
    Out     = $proc.StandardOutput.ReadToEndAsync()
    Err     = $proc.StandardError.ReadToEndAsync()
    Started = [System.Diagnostics.Stopwatch]::StartNew()
    Stamp   = $stamp
  }
}

# Returns $true if a fresh roster landed this call.
# ---- background jobs (process tree) ------------------------------------------------
# A session that launched shell work in the background and went idle still has that work running
# as OS processes under its claude process. The process table is read on a background thread at
# the roster cadence (Windows: CIM; elsewhere: ps), so the display never waits on it.
$script:ProcJob = $null; $script:ProcTable = $null; $script:JobMap = @{}   # ProcTable: $null until the processes are read once
# pid -> @{ SessPid; JobPid; Label } for every process inside some session's job: a roster session
# whose own process is in there was launched by that session (e.g. a script that runs claude -p or copilot -p)
$script:LaunchedBy = @{}
$script:ShellOwner = @{}   # the file that a session's shells begin with (Get-ShellFile) -> its process: Pid, Born
# pid -> @{ Id; Model; Effort; Title; Stream } for a session run with --no-session-persistence, by its command line: nothing
# else names them. Stream: the file its stream-json output goes to, if it was found.
$script:Unsaved = @{}
$script:ProcAt = Get-Date; $script:JobCpuPrev = @{}   # job key -> the job as the last poll found it
$script:ProcCpuPrev = @{}   # pid -> @{ Born; Cpu (seconds) } at the previous poll, per process
# Each process: Pid, Ppid, Name, Cmd, Start, Cpu (seconds used), and Born, which with the pid names it from poll to
# poll. Born is the creation time on Windows and the start tick in /proc/<pid>/stat on Linux: Start there is now less
# ps's whole seconds, which moves by a second between polls. '' where neither can be read (then the pid alone does).
# $box (a synchronized hashtable): where the read puts the ps process it starts, so Stop-ProcPoll can end it.
# It must be ended, not abandoned: a thread job still in a native command holds the process open, and
# Stop-Job waits for the command to finish.
$script:ProcScript = {
  param($box)
  $ps = {   # what a ps prints; with $ms, nothing unless it ends well within that time
    param([string]$exe, [string]$argv, [int]$ms = -1)
    $psi = [Diagnostics.ProcessStartInfo]::new($exe, $argv)
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    try {
      $sw = [Diagnostics.Stopwatch]::StartNew(); $p = [Diagnostics.Process]::Start($psi)
      if ($box) { $box.Proc = $p; if ($box.Cancel) { try { $p.Kill($true) } catch {} } }
      $null = $p.StandardError.ReadToEndAsync()
      $out = $p.StandardOutput.ReadToEndAsync()
      # its end first: it can close its output and not end, or leave the output to a program that goes on
      $left = { if ($ms -lt 0) { -1 } else { [int][math]::Max(0, $ms - $sw.ElapsedMilliseconds) } }
      if (-not $p.WaitForExit((& $left)) -or -not $out.Wait((& $left))) { $p.Kill(); return }
      if ($ms -lt 0 -or $p.ExitCode -eq 0) { $out.Result }
    } catch {}
  }
  if ($IsWindows -or $env:OS -eq 'Windows_NT') {
    $byPid = @{}; $gitPs = ''
    foreach ($w in @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, CommandLine, CreationDate, KernelModeTime, UserModeTime, ExecutablePath -OperationTimeoutSec 20 -ErrorAction SilentlyContinue)) {
      $byPid[[int]$w.ProcessId] = [pscustomobject]@{ Pid = [int]$w.ProcessId; Ppid = [int]$w.ParentProcessId; Name = [string]$w.Name; Cmd = [string]$w.CommandLine; Start = $w.CreationDate; Born = [string]$w.CreationDate
                                                     Cpu = ([double]$w.KernelModeTime + [double]$w.UserModeTime) / 1e7 }   # 100 ns units -> seconds
      if (-not $gitPs -and [string]$w.ExecutablePath -match '^(.+\\usr\\bin)\\[^\\]+$' -and [IO.File]::Exists("$($Matches[1])\ps.exe")) { $gitPs = "$($Matches[1])\ps.exe" }
    }
    # Windows goes on naming a parent that has ended, and its PID can be another process's by now: one that began after its child
    foreach ($p in $byPid.Values) { $up = $byPid[$p.Ppid].Start; if ($p.Start -and $up -and $up.ToUniversalTime() -gt $p.Start.ToUniversalTime()) { $p.Ppid = 0 } }
    # What one Git Bash program starts from another has a parent id that names no process, or a helper (env) that hangs
    # from nothing. Git's own ps knows the parent (columns PID PPID PGID WINPID: its own ids, then Windows'); 1: not Git's.
    if ($gitPs) {
      $win = @{}; $up = @{}
      foreach ($l in (& $ps $gitPs '-e' 5000) -split "`n") { if ($l -match '^[A-Z]?\s*(\d+)\s+(\d+)\s+\d+\s+(\d+)\s') { $win[$Matches[1]] = [int]$Matches[3]; $up[$Matches[1]] = $Matches[2] } }
      foreach ($k in $up.Keys) {
        $c = $byPid[$win[$k]]; $to = $win[$up[$k]]
        if ($c -and $to -and $byPid.ContainsKey($to) -and $to -ne $c.Pid) { $c.Ppid = $to }   # one that has ended since is no better than what Windows says
      }
    }
    $byPid.Values
  } else {
    $now = Get-Date
    # -ww: never cut args to the terminal width (ps honors COLUMNS; a cut line loses the tool-wrapper marker)
    (& $ps 'ps' '-ww -eo pid=,ppid=,etimes=,stat=,times=,comm=,args=') -split "`n" | ForEach-Object {
      # stat Z = zombie: exited, just not reaped yet. Finished work is not a running job.
      if ($_ -match '^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\d+)\s+(\S+)\s+(.*)$' -and $Matches[4] -notlike 'Z*') {
        $age = [double]$Matches[3]; if ($age -gt [int]::MaxValue) { $age = 0 }   # ps gave 4123168608 for one that had just started
        $o = [pscustomobject]@{ Pid = [int]$Matches[1]; Ppid = [int]$Matches[2]; Name = $Matches[6]; Cmd = $Matches[7]; Start = $now.AddSeconds(-$age); Born = ''; Cpu = [double]$Matches[5]; Args = $null }
        # ps reports CPU in whole seconds: too coarse for a 2 s rate. Linux keeps clock ticks
        # (1/100 s) in /proc/<pid>/stat: utime and stime are fields 14-15, i.e. 12th-13th after ')', and
        # the start, in ticks since boot, is field 22
        try {
          $st = [IO.File]::ReadAllText("/proc/$($o.Pid)/stat")
          $f = $st.Substring($st.LastIndexOf(')') + 2).Split(' ')
          $o.Cpu = ([double]$f[11] + [double]$f[12]) / 100; $o.Born = $f[19]
          # ps puts blanks between the arguments and drops their quotes; /proc keeps them apart (Get-RunArgs)
          if ($o.Cmd -match '\s--no-session-persistence(\s|$)') { $o.Args = [IO.File]::ReadAllText("/proc/$($o.Pid)/cmdline").TrimEnd([char]0).Split([char]0) }
        } catch {}
        $o
      }
    }
  }
}
function Start-ProcPoll([bool]$soon = $false) {   # $soon: a list waits to be drawn, so not on the spot
  if ($script:ProcJob) { return }
  $script:ProcBox = [hashtable]::Synchronized(@{})
  if (Get-Command Start-ThreadJob -ErrorAction SilentlyContinue) { $script:ProcJob = Start-ThreadJob -ScriptBlock $script:ProcScript -ArgumentList $script:ProcBox }
  elseif (-not $soon) { Set-ProcTable @(& $script:ProcScript $null) }   # no ThreadJob module: run inline
}
# End a process-table read still running (ctop is exiting): end the ps it started, give the job a moment
# to finish, and remove it. Never ends the PowerShell process: ctop may be running inside yours.
function Stop-ProcPoll {
  $j = $script:ProcJob
  if (-not $j) { return }
  if ($j.State -eq 'Running') {
    if ($script:ProcBox) { $script:ProcBox.Cancel = $true; try { $script:ProcBox.Proc.Kill($true) } catch {} }
    $null = Wait-Job $j -Timeout 2
  }
  if ($j.State -ne 'Running') { Remove-Job $j -Force -ErrorAction SilentlyContinue; $script:ProcJob = $null }
}
function Read-ProcPoll {
  $j = $script:ProcJob
  if (-not $j -or $j.State -notin 'Completed', 'Failed', 'Stopped') { return }
  $table = @(Receive-Job $j -ErrorAction SilentlyContinue)
  Remove-Job $j -Force -ErrorAction SilentlyContinue
  $script:ProcJob = $null
  Set-ProcTable $table
}
function Set-ProcTable([object[]]$table) {
  if (-not $table -and $script:ProcTable) { return }   # no process at all: the poll failed, and what the one before found stands
  $script:ProcTable = $table; $script:ProcAt = Get-Date
  Update-JobMap
}
# Long-lived helpers a session hosts that are not "work it is waiting on": MCP servers, language
# servers, console hosts. Also anything started within 15 s of the session process itself.
$script:HelperRx = '(?i)(^|[\\/\s"])(conhost|openconsole)(\.exe)?("|\s|$)|mcp|language-?server|--stdio|tsserver|pyright|gopls|rust-analyzer|eslint_d'
$script:ShellRx  = '(?i)^(bash|sh|zsh|dash|cmd|pwsh|powershell)(\.exe)?$'
# Wait loops: a command that does nothing but wait for something external (a file to appear, a
# marker like rc= in a log, another process to finish). until/while + sleep, a bare sleep, tail -f,
# PowerShell Start-Sleep loops and Wait-Process / Wait-Job.
$script:PollRx = '(?is)\b(until|while)\b.*\b(sleep|Start-Sleep)\b|^\s*(Bash|PowerShell)?\s*(sleep|Start-Sleep)(\s+-\w+)?\s+[\d.]+\s*$|\btail\s+-[fF]\b|\bWait-(Process|Job)\b'
# Whether a job started after an open call was made (Get-LastAction's OpenCalls). 2 s: ps gives whole seconds.
function Test-StartedSince($jb, $at) {
  if (-not $at -or -not $jb.Since) { return $true }   # not known: it may have
  return (([datetime]$jb.Since).ToUniversalTime() - $at).TotalSeconds -gt -2
}
# A command, to compare: a hash of it without blanks, ? and non-ASCII characters, as ps can print a blank or ? for a newline, a tab
# or a letter. None for a command with nothing else in it, or that can't be read.
function Get-CommandKey([string]$cmd) {
  $b = [Text.Encoding]::ASCII.GetBytes(($cmd -creplace '[^!->@-~]+', ''))
  $h = if ($b.Length) { Get-BytesHash $b $b.Length }
  if ($h) { $h.Substring(0, 8) } else { '' }
}
# The call whose command a Bash job runs: @{ Row; Id }, or $null. One made before the job began goes before one made up to 2 s after
# (ps gives whole seconds), then one still open, then the newest. A call starts one process: those in $taken have theirs.
function Find-JobCall($jb, [object[]]$cands, [hashtable]$taken) {
  $key = if ($jb.Kind -eq 'bash') { Get-CommandKey $jb.Full }
  if (-not $key) { return }
  $since = if ($jb.Since) { ([datetime]$jb.Since).ToUniversalTime() } else { [datetime]::MaxValue }
  $found = foreach ($cd in $cands) {
    $open = @(if (-not $cd.Done) { foreach ($c in $cd.Act.OpenCalls) { $c.Id } })   # a finished agent's transcript may still end in a call
    foreach ($c in $cd.Act.ToolLog) {
      if ($c.Key -cne $key -or -not $c.Id -or $taken[$c.Id]) { continue }
      try { $late = (([datetime]$c.At).ToUniversalTime() - $since).TotalSeconds } catch { continue }
      if ($late -lt 2) { @{ Row = $cd.Id; Id = $c.Id; Before = $late -le 0; Open = $open -ccontains $c.Id; Late = $late } }
    }
  }
  $c = $found | Sort-Object { $_.Before }, { $_.Open }, { $_.Late } -Descending | Select-Object -First 1
  if ($c) { @{ Row = $c.Row; Id = $c.Id } }
}
# The row that made the Bash / PowerShell call nearest in time to the job's start, within 15 s; else '', the session.
function Find-NearestCaller($jb, [object[]]$cands) {
  $tool = switch ($jb.Kind) { 'bash' { 'Bash' } 'ps' { 'PowerShell' } }
  $row = ''; $best = 15.0
  if (-not $tool -or -not $jb.Since) { return $row }
  $since = ([datetime]$jb.Since).ToUniversalTime()
  foreach ($cd in $cands) {
    foreach ($c in $cd.Act.ToolLog) {
      if ($c.Tool -ne $tool) { continue }
      # in UTC: a call time read live is a "…Z" string ([datetime] makes it Local), but one restored from the scan cache is a Utc
      # DateTime (ConvertFrom-Json parses ISO dates), and .NET subtracts DateTimes without looking at Kind: a 7 h "gap" in UTC-7
      try { $gap = [math]::Abs((([datetime]$c.At).ToUniversalTime() - $since).TotalSeconds) } catch { continue }
      if ($gap -lt $best) { $best = $gap; $row = $cd.Id }
    }
  }
  return $row
}
# A session's jobs, given to its rows. Its subagents run inside its process, so the process tree can't say whose a job is. The call
# of its command does; once found it is the job's (Call) for as long as that runs. Until one is (it is not written yet, a hook
# rewrote the command, or it is the PowerShell tool's, which can't be read), the time decides, in each frame.
# $cands: @{ Id; Act; Done } of the session (Id '') and its subagents. Gives, by Id: @{ Jobs; ByTime; Running; Started }.
# Running: the open calls whose process is known, the newest first, each @{ Job; Text }. Started: an open call has its process, or
# may have: a job given by time began since the first of them. If neither, the call may be waiting for your approval. (Of two open calls the
# second waits for the first: Claude Code runs a reply's commands one after the other.)
function Split-Jobs([object[]]$jobs, [object[]]$cands) {
  $of = @{}; foreach ($cd in $cands) { $of[$cd.Id] = @{ Jobs = @(); ByTime = @(); Running = @(); Started = $false } }
  $taken = @{}; foreach ($jb in $jobs) { if ($jb.Call) { $taken[$jb.Call.Id] = $jb } }
  foreach ($jb in $jobs) {
    if (-not $jb.Call) { $jb.Call = Find-JobCall $jb $cands $taken; if ($jb.Call) { $taken[$jb.Call.Id] = $jb } }
    $row = if ($jb.Call) { $jb.Call.Row } else { Find-NearestCaller $jb $cands }
    $to = if ($of[$row]) { $of[$row] } else { $of[''] }   # an agent that is not listed (the session was cleared, say)
    $to.Jobs += $jb; if (-not $jb.Call) { $to.ByTime += $jb }
  }
  foreach ($cd in $cands) {
    $mine = $of[$cd.Id]; $first = $null
    if (-not $mine.Jobs) { continue }
    $left = @($mine.ByTime | Where-Object { $_.Kind -eq 'ps' } | Sort-Object { $_.Since } -Descending)
    $mine.Running = @(foreach ($c in $cd.Act.OpenCalls) {
      $first = $c
      # (Job: a call made up from the job itself, Complete-RunAction.) The PowerShell tool's: its newest process since the call
      $jb = if ($c.Job) { $c.Job } elseif ($c.Tool -eq 'PowerShell') { $left | Where-Object { Test-StartedSince $_ $c.At } | Select-Object -First 1 } elseif ($c.Id) { $taken[$c.Id] }
      if ($jb) { @{ Job = $jb; Text = "$($c.Tool) $($c.Cmd)" }; $left = @($left | Where-Object { $_.Pid -ne $jb.Pid }) }
    })
    $mine.Started = [bool]($mine.Running -or ($mine.ByTime | Where-Object { -not $first -or (Test-StartedSince $_ $first.At) }))
  }
  return $of
}
# A row is polling if it has running work and what runs is a wait loop: its open call's command (when working), or each of its
# jobs' (when awaiting). $own: what Split-Jobs gave the row.
function Test-Polling([string]$state, $act, $own) {
  if ($state -eq 'working') { return $own.Started -and $(if ($own.Running) { $own.Running[0].Text } else { [string]$act.LastFull }) -match $script:PollRx }
  if ($state -like 'awaiting*') { return $own.Jobs -and -not ($own.Jobs | Where-Object { [string]$_.Label -notmatch $script:PollRx }) }
  return $false
}
# The open tool call started an agent and is waiting for it: a foreground Agent / Task call, or a
# Skill that runs as a forked subagent (/code-review, seen 2026-10-21). While an agent it spawned
# is still live, the row is waiting on that agent, not stuck or waiting on you. $spawnerId: '' for
# the session (its direct agents have no spawner), else the subagent row's _SessionId.
# thinking counts too when the newest action started agents: parallel Agent calls hand their results
# back one by one, so a result line lands (reads "thinking") while sibling agents are still running
# and the model can't reply until they finish (seen 2026-10-21, a /code-review fan-out of 24 checks).
# Only foreground agents block that way: a parent can really be thinking while background ones run.
function Test-AwaitingAgent([string]$state, $act, [object[]]$kids, [string]$spawnerId) {
  if ($state -notin 'working', 'thinking' -or [string]$act.LastFull -notmatch '^(Agent|Task|Skill)\b') { return $false }
  return [bool](@($kids | Where-Object { $_ -and ([string]$_._Spawner) -eq $spawnerId -and -not $_._Done -and
                                          ($state -eq 'working' -or $_._Shape -ne 'background') }).Count)
}
# A readable label for a job: the command line without the executable's directory. If the deepest
# process is still the shell, pull the user command out of Claude Code's wrapper (eval '...').
function Get-JobLabel([string]$cmd, [string]$name) {
  if (-not $cmd) { return $name }
  $cmd = Get-PlainSessionText $cmd
  # a single quote inside the eval: '\'' or Claude Code's '"'"' ('\"'\"' on a Windows command line); a command of
  # [A-Za-z0-9_./:=@+,-] alone Claude Code leaves bare (eval ./worker.sh). eval is the wrapper's command (after
  # { ; & or |), not the letters in a path's word (retrieval). Between two backslashes Claude Code writes '$'''.
  if ($name -match $script:ShellRx -and $cmd -match "[{;&|]\s*eval (?:'((?:[^']|'\\''|'\\?`"'\\?`"'|'\$''')*)'|([A-Za-z0-9_./:=@+,-]+))") {
    $cmd = ("$($Matches[1])$($Matches[2])" -replace "'\$'''", '' -replace "'\\''|'\\?`"'\\?`"'", "'") -replace '\\"', '"'
    $cmd = $cmd -replace '^\s*cd\s+("[^"]*"|\S+)\s*&&\s*', ''                    # leading cd <dir> &&
    $cmd = $cmd -replace ';\s*echo\s+rc=\$\?\s*$', ''                             # trailing ; echo rc=$?
    $cmd = $cmd -replace '\s+\d?>>?&?\d?\s*("[^"]*"|[^\s&|;]+)?', ''            # redirections: > f, 2>&1, >> f
  }
  $cmd = ($cmd -replace '\s+', ' ').Trim()
  if ($cmd -match '^"([^"]*[\\/])?([^\\/"]+)"(.*)$') { return $Matches[2] + $Matches[3] }
  # drop a leading program's directory (C:\Py\python.exe x -> python.exe x), but only if the first word
  # looks like a program: an assignment (F="C:/a/b.out"; ...) or a quoted string must stay intact
  if ($cmd -match '^([^\s="]*[\\/])?([^\\/\s="]+)(\s.*)?$') { return $Matches[2] + $Matches[3] }
  return $cmd
}
# The command a job runs as it was written, for its peek: the user's command out of Claude Code's Bash wrapper
# (eval '...'), untrimmed, else the whole command line, else the program's name. Get-JobLabel shortens it for
# the table; this keeps the cd, redirections and paths the label drops.
# $winArgv: the line is Windows' own command line (Win32_Process, which $script:ProcScript reads there), so quoted by
# Windows' argument rules; a POSIX ps line gives the arguments as they are.
function Get-JobCommand([string]$cmd, [string]$name, [bool]$winArgv = ($IsWindows -or $env:OS -eq 'Windows_NT')) {
  if (-not $cmd) { return $name }
  $dq = if ($winArgv) { '\\"' } else { '"' }   # how a " inside the -c argument appears on this line
  if ($cmd -match 'shell-snapshots[\\/]snapshot-' -and $cmd -match "[{;&|]\s*eval (?:'((?:[^']|'\\''|'$dq'$dq'|'\$''')*)'|([A-Za-z0-9_./:=@+,-]+))") {
    # a single quote inside the eval ('\'' or Claude Code's '"'"'), or a command Claude Code left bare (Get-JobLabel);
    # then, on Windows, its argument quoting: a quote after n backslashes keeps n/2 of them (a literal \" arrives
    # as \\\").
    $inner = "$($Matches[1])$($Matches[2])" -replace "'\$'''", '' -replace "'\\''|'$dq'$dq'", "'"
    if (-not $winArgv) { return $inner }
    return [regex]::Replace($inner, '(\\+)"', { param($m) ('\' * [math]::Floor($m.Groups[1].Length / 2)) + '"' })
  }
  return $cmd
}
# The arguments of a process in the process table, its program first; none where they can't be told apart. A prompt
# is one of them, and may hold anything: "compare --model haiku with ...".
# $winArgv: as in Get-JobCommand. A quote after n backslashes keeps n/2 of them, and is a quote itself if n is odd.
function Get-RunArgs($p, [bool]$winArgv = ($IsWindows -or $env:OS -eq 'Windows_NT')) {
  if ($p.Args) { return $p.Args }
  $cmd = [string]$p.Cmd
  if ($winArgv) {
    foreach ($m in [regex]::Matches($cmd, '(?s)(?:[^ \t"\\]|\\[^ \t]|\\(?=[ \t]|$)|"(?>(?:[^"\\]+|\\.)*)(?:"|$))+')) {
      [regex]::Replace($m.Value, '(\\*)"', { param($q) $n = $q.Groups[1].Length; ('\' * [math]::Floor($n / 2)) + $(if ($n % 2) { '"' }) })
    }
    return
  }
  # macOS: ps gives the words alone. Only where each is an option, or follows one that can take a value (-p takes
  # none), is none of them the prompt's.
  if ($cmd -match '^(\S*node\S*\s+)?\S+(\s+(-p|--print)(?=\s+-|\s*$)|\s+-(?!(p|-print)(\s|$))\S+(\s+[^-\s]\S*)?)*\s*$') { return $cmd.Trim() -split '\s+' }
}
# What a claude -p run was told: each option with the value it was given last ($true for one that takes none), and
# Title, what to call the run: its --name, else its prompt's first line. The prompt is the first argument that is no
# option and no option's value; it can come by stdin instead. As Claude Code reads them (2.1.329, tried with --model, --add-dir
# and two of the prompt options): what follows an option that needs a value is its value, whatever it says, and -- ends the options.
# The lists are its --help and its CLI reference (23 Dec 2026). One not known here may take a value.
function Read-RunArgs([string[]]$argv) {
  $plain = '^(-[pcv]+|--(print|verbose|bare|brief|chrome|no-chrome|ide|restricted|safe-mode|continue|fork-session|no-session-persistence|strict-mcp-config|disable-slash-commands|(allow-)?dangerously-skip-permissions|exclude-dynamic-system-prompt-sections|forward-subagent-text|include-hook-events|include-partial-messages|replay-user-messages|ax-screen-reader|init|maintenance))$'
  $text = '^(-n|--(name|model|effort|(append-(subagent-)?)?system-prompt(-file)?|system-prompt-snapshot|advisor|agents?|autocompact|correlation-id|debug-file|environment|fallback-model|(in|out)put-format|json-schema|max-budget-usd|max-turns|metadata|permission-(mode|prompts|prompt-tool)|plugin-(dir|url)|ref|remote-control-session-name-prefix|session-id|setting-sources|settings|teammate-mode))$'
  $many = '^--(add-dir|(dis)?allowed-?tools|betas|file|mcp-config|tools)$'   # these take a word, then every one up to the next option
  $o = @{}; $opt = ''; $prompt = ''; $end = $false
  for ($i = $(if ("$($argv | Select-Object -First 1)" -match '(^|[\\/])node(\.exe)?$') { 2 } else { 1 }); $i -lt $argv.Count; $i++) {
    $a = $argv[$i]
    if ($end -or -not $a.StartsWith('-')) {
      if ($end -or -not $opt) { if (-not $prompt) { $prompt = $a } } elseif ($opt -notmatch $many) { $opt = '' }
      continue
    }
    $opt = ''
    if ($a -ceq '--') { $end = $true }
    elseif ($a -match '(?s)^(--[^=]+)=(.*)$') { $o[$Matches[1]] = $Matches[2] }
    elseif ($a -match $text) { $i++; $o[$(if ($a -ceq '-n') { '--name' } else { $a })] = $argv[$i] }
    elseif ($a -match $many) { $i++; $opt = $a }
    elseif ($a -match $plain) { $o[$a] = $true }
    else { $opt = $a }
  }
  $o.Title = if ($o['--name']) { $o['--name'] } else { [string]($prompt -split "`n" | ForEach-Object { ($_ -replace '\s+', ' ').Trim() } | Where-Object { $_ } | Select-Object -First 1) }
  $o
}
# What a row shows of a claude -p run that saves no transcript, beyond its stream's records ($act; none if $streams is
# $false): what its command line says and, with no stream, the commands it is running ($jobs).
function Complete-RunAction($act, $run, $began, [object[]]$jobs, [bool]$streams) {
  if ($act.Model -eq '-') { $act.Model = $run.Model }
  if ($run.Effort) { $act.Effort = $run.Effort }
  $act.Turns = 1; $act.TurnStart = $began   # one prompt, given at its start
  $jobs = @($jobs | Where-Object { $_ } | Sort-Object { $_.Since } -Descending)
  if ($jobs -and -not $streams) {   # no record says which calls are open: each of its commands is one, for a run ends with them
    $act.OpenCalls = @(foreach ($jb in $jobs) { @{ Job = $jb; Tool = $(if ($jb.Kind -eq 'ps') { 'PowerShell' } else { 'Bash' }); Cmd = $jb.Full; At = $(if ($jb.Since) { ([datetime]$jb.Since).ToUniversalTime() }) } })
    $text = "$($act.OpenCalls[0].Tool) $(if ($jobs[0].Full) { $jobs[0].Full } else { $jobs[0].Label })"
    $act.State = 'working'; $act.LastFull = ((Get-PlainSessionText $text) -replace '\s+', ' ').Trim()
    $act.Last = if ($act.LastFull.Length -gt 120) { (Limit-Chars $act.LastFull 119) + '…' } else { $act.LastFull }
  }
  if ($act.Last -eq '-') { $act.Last = 'one prompt, saves no transcript' }
}
# What is known of a session run with --no-session-persistence, by its command line; nothing for any other session.
# $root: its process; $was: what the poll before knew of it.
function Get-UnsavedRun($s, $root, $was) {
  if (-not $root) { if ($was.Id -ceq [string]$s.sessionId) { return $was }; return }   # it has ended, and the roster lists it for one more poll
  if ($root.Cmd -notmatch '--no-session-persistence') { return }
  $argv = @(Get-RunArgs $root); $told = Read-RunArgs $argv
  if ($argv -and -not $told['--no-session-persistence']) { return }   # in its prompt: where its arguments can be told apart, they say
  $model = $told['--model']; $stream = $null
  if ($root.Cmd -match 'stream-json') {
    if ($was.Id -ceq [string]$s.sessionId) { $stream = $was.Stream }
    if (-not $stream -and $root.Start) { $stream = Find-OutputStream $s.sessionId ([string]$s.cwd) ([datetime]$root.Start).AddSeconds(-2) (Get-LauncherId $s.sessionId) }   # -2: ps gives whole seconds
  }
  @{ Id = [string]$s.sessionId; Model = $(if ($model) { $model -replace '^claude-', '' } else { '-' }); Effort = [string]$told['--effort']
     Title = [string]$told.Title; Stream = $stream }
}
# What a process that Claude Code started is: 'bash' or 'ps' (a command of its Bash or PowerShell tool: a job),
# 'hook', or '' (its own plumbing). $root: Claude Code's process; $own: what $c started.
function Get-ChildKind($c, $root, $own) {
  # The PowerShell tool (verified on Windows, 2026-10-01): cmd.exe /c "chcp 65001 & pwsh.exe
  # -Command "$_claudeCodeScript = $env:CLAUDE_CODE_SHELL_LAUNCH..."". Its script travels in an
  # environment variable, which can't be read from outside, so it is labeled by what it runs.
  foreach ($x in @($c) + @($own)) { if ($x -and [string]$x.Cmd -match '_claudeCodeScript|CLAUDE_CODE_SHELL') { return 'ps' } }
  # Claude Code's Bash tool runs every command through a wrapper that sources a snapshot from
  # ~/.claude/shell-snapshots (verified on Windows, 2026-10-01): that is always a job, even if
  # the command mentions "mcp" or started early. Everything else is checked against helpers.
  if ([string]$c.Cmd -match 'shell-snapshots[\\/]snapshot-') { return 'bash' }
  # Not one of the two verified tool wrappers. A shell started by Claude Code that isn't a tool
  # call is a hook run (e.g. bash -c "gk.exe ai hook run --host claude-code", seen 2026-10-01):
  # shown in peek, never treated as work the session is waiting on. What it starts directly (git for
  # branch info, ripgrep, MCP servers, console hosts) is its own plumbing.
  $early = $root.Start -and $c.Start -and (([datetime]$c.Start) - ([datetime]$root.Start)).TotalSeconds -lt 15
  if ([string]$c.Name -match $script:ShellRx -and -not ($early -or "$($c.Name) $($c.Cmd)" -match $script:HelperRx)) { return 'hook' }
  return ''
}
# One walk over a job's processes, from the one it began with. $known: the poll before saw the job. $live: the listed sessions' processes.
#   Procs  each process P, and whether a listed session among them started it (Theirs)
#   Grow   the CPU seconds they used since the poll before; $null where that cannot be told
#   Leaf   the deepest of them, console hosts aside
#   Now    the program doing the work, and how many of it; '' where there is none to name
function Read-JobTree($c, $kids, [bool]$known, [hashtable]$live = @{}) {
  $procs = [System.Collections.Generic.List[object]]::new(); $leaf = $c; $best = 0; $grow = 0.0; $unsure = $false
  $deep = @{}                 # depth -> processes at that depth (not console hosts)
  $byProg = @{}; $busyN = @{}   # program name -> CPU growth this window / processes of it that used CPU
  $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue(@($c, 0, $false))
  while ($q.Count) {
    $p, $d, $theirs = $q.Dequeue(); $procs.Add(@{ P = $p; Theirs = $theirs }); $theirs = $theirs -or $live.ContainsKey($p.Pid)
    # CPU growth per process since the previous poll. Summing totals instead would let a process
    # that exits between polls take its whole history with it and drag the job's rate below zero;
    # a job of many short-lived processes would read 0% exactly when it is busiest.
    $pp = $script:ProcCpuPrev[$p.Pid]; $g = 0.0
    if ($pp -and $pp.Born -ceq $p.Born) { $g = [math]::Max(0.0, [double]$p.Cpu - $pp.Cpu) }   # 0.0, not 0: Max(0, x) picks the integer overload and rounds x away
    elseif ($pp -and -not ($pp.Born -and $p.Born)) { $unsure = $true }   # its start could not be read, then or now: new or not, it cannot be told
    elseif ($known) { $g = [double]$p.Cpu }   # new since the last poll: all of its CPU was spent in this window
    $grow += $g
    if ($p.Name -notmatch '(?i)conhost|openconsole') {
      if ($g -gt 0 -and $p.Name -notmatch $script:ShellRx) { $byProg[$p.Name] = [double]$byProg[$p.Name] + $g; $busyN[$p.Name] = [int]$busyN[$p.Name] + 1 }
      $deep[$d] = @($deep[$d]) + $p
      if ($d -gt $best) { $leaf = $p; $best = $d }
    }
    if ($kids.ContainsKey($p.Pid) -and $d -lt 10) { foreach ($k in $kids[$p.Pid]) { $q.Enqueue(@($k, ($d + 1), $theirs)) } }
  }
  if ($byProg.Count) {
    # where the CPU went this window, and how many of that program's processes were busy
    $top = $byProg.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
    $now = [string]$top.Key; $n = [int]$busyN[$top.Key]
  } else {
    # first poll (no CPU history yet) or nothing used CPU: the deepest process, and its siblings
    $now = if ($leaf -ne $c -and $leaf.Name -notmatch $script:ShellRx) { [string]$leaf.Name } else { '' }
    $n = if ($best -gt 0) { @($deep[$best] | Where-Object { $_.Name -eq $leaf.Name }).Count } else { 0 }
  }
  if ($now -and $n -gt 1) { $now = "$now ×$n" }
  @{ Procs = $procs; Grow = $(if (-not $unsure) { $grow }); Leaf = $leaf; Now = $now }
}
# What a job is called by, for its row: the process whose command line says what the session asked for. A Bash-tool
# job has it in its wrapper, which stays put while the work runs. The deepest process changes as it goes (a test
# script shelling out to git, say), so it is shown separately as a sign of progress, not as the name.
function Get-JobSource($c, [string]$kind, $leaf) {
  if ($kind -eq 'bash') { return $c }
  $bare = -not ([string]$leaf.Cmd -match '\S\s+\S')   # no arguments visible
  if ($leaf -ne $c -and ($leaf.Name -match $script:ShellRx -or $bare)) { return $c }
  return $leaf
}
# The file with which Claude Code's Bash tool begins each shell of a session, by that shell's command line; '' if it is none of its.
# (bash -c "source ~/.claude/shell-snapshots/snapshot-… && eval '…'": what comes after the eval is the command, and what that names says nothing.)
function Get-ShellFile([string]$cmd) { if ($cmd -match '^(?:(?!\beval\s).)*?\bsource\s[^&|;]*?shell-snapshots[\\/](snapshot-[\w.-]+)') { $Matches[1] } else { '' } }
# Adds to $launched what goes on after the shell that started it has ended (… &): no chain of parents leads from the session to it.
# Two things say whose it is. A shell of Claude Code's Bash tool names in its command line a file that one session alone has (Git Bash on
# Windows leaves such a shell behind, though not for nohup or env: D87). And a process seen under a session before stays its own while both
# live. The file counts first: what is remembered can be of a time when the nearest session was not listed yet.
# What such a process starts has the same launcher, up to a listed session: what that one starts is its own, and what hangs from a listed
# session was not left behind (Held), whatever it was seen under. An unread start time does not tell a process from the next one with its
# PID, so nothing is remembered by it.
# It is no job: the session does not wait for it (Left). $live: each listed session's process, and its Born.
function Add-DetachedLaunches([hashtable]$launched, [hashtable]$kids, [hashtable]$live) {
  foreach ($name in @($script:ShellOwner.Keys)) { $o = $script:ShellOwner[$name]; if (-not $o.Born -or $live[$o.Pid] -cne $o.Born) { $script:ShellOwner.Remove($name) } }
  $held = @{}; $todo = [System.Collections.Generic.Queue[object]]::new(); foreach ($id in $live.Keys) { $todo.Enqueue($id) }
  while ($todo.Count) { foreach ($k in $kids[$todo.Dequeue()]) { if (-not $held[$k.Pid]) { $held[$k.Pid] = $true; $todo.Enqueue($k.Pid) } } }
  $found = [System.Collections.Generic.List[object]]::new(); $seen = [System.Collections.Generic.List[object]]::new()
  foreach ($p in $script:ProcTable) {
    if ($launched[$p.Pid] -or $held[$p.Pid]) { continue }
    $o = if ([string]$p.Name -match $script:ShellRx) { $script:ShellOwner[(Get-ShellFile ([string]$p.Cmd))] }; $by = $script:LaunchedBy[$p.Pid]
    if ($o) { $found.Add(@($p, @{ SessPid = $o.Pid; SessBorn = $o.Born; JobPid = [int]$p.Pid; Label = (Get-JobLabel ([string]$p.Cmd) ([string]$p.Name)) })) }
    elseif ($by -and $p.Born -and $by.Born -ceq $p.Born -and $by.SessBorn -and $live[$by.SessPid] -ceq $by.SessBorn) { $seen.Add(@($p, $by)) }
  }
  $found.AddRange($seen)
  foreach ($one in $found) {
    if (-not $launched[$one[0].Pid]) { $todo.Enqueue($one) }
    while ($todo.Count) {
      $p, $by = $todo.Dequeue(); $launched[$p.Pid] = @{ SessPid = $by.SessPid; SessBorn = $by.SessBorn; JobPid = $by.JobPid; Label = $by.Label; Born = $p.Born; Left = $true }
      if (-not $live.ContainsKey($p.Pid)) { foreach ($k in $kids[$p.Pid]) { if ($k -and -not $launched[$k.Pid]) { $todo.Enqueue(@($k, $by)) } } }
    }
  }
}
# What launched the session that a process holds, or nothing. $run: it is a claude -p or copilot -p run. One that you talk to is a session's only
# while the shell of the command that started it goes on: an editor or a terminal that a session opened is yours after that.
function Get-Launch($id, [bool]$run) { $by = if ($null -ne $id) { $script:LaunchedBy[[int]$id] }; if ($run -or -not $by.Left) { $by } }
function Update-JobMap {
  $byPid = @{}; $kids = @{}
  foreach ($p in $script:ProcTable) {
    $byPid[$p.Pid] = $p
    if (-not $kids.ContainsKey($p.Ppid)) { $kids[$p.Ppid] = [System.Collections.Generic.List[object]]::new() }
    $kids[$p.Ppid].Add($p)
  }
  # what this poll finds, each in the place of what the poll before found: read below, replaced at the end
  $map = @{}; $launched = @{}; $unsaved = @{}; $cpu = @{}; $sampled = @{}; $live = @{}
  foreach ($s in $script:Roster) { if ($s.pid -and ($root = $byPid[[int]$s.pid])) { $live[[int]$s.pid] = $root.Born } }
  foreach ($s in $script:Roster) {
    if (-not $s.pid) { continue }
    $sp = [int]$s.pid; $root = $byPid[$sp]
    $run = Get-UnsavedRun $s $root $script:Unsaved[$sp]
    if ($run) { $unsaved[$sp] = $run; if (-not $root -and $script:LaunchedBy[$sp]) { $launched[$sp] = $script:LaunchedBy[$sp] } }
    if (-not $root -or -not $kids.ContainsKey($sp)) { continue }
    $jobs = @(); $helpers = 0; $hooks = @()
    foreach ($c in $kids[$sp]) {
      $kind = Get-ChildKind $c $root $kids[$c.Pid]
      if (-not $kind) { $helpers++; continue }
      if ($kind -eq 'hook') {
        $hooks += @{ Label = (Get-JobLabel ([string]$c.Cmd -replace '^.*?\s-c\s+', '' -replace '\\"', '"' -replace '^"(.*)"$', '$1') ''); Since = $c.Start; Pid = $c.Pid }
        continue
      }
      $file = Get-ShellFile ([string]$c.Cmd); if ($file) { $script:ShellOwner[$file] = @{ Pid = $sp; Born = $root.Born } }
      $key = "$($c.Pid)@$($c.Born)"; $prev = $script:JobCpuPrev[$key]
      $tree = Read-JobTree $c $kids ([bool]$prev) $live; $src = Get-JobSource $c $kind $tree.Leaf
      # CPU rate across the job's whole process tree since the previous poll (needs two polls)
      $rate = $null
      if ($prev -and $null -ne $tree.Grow) { $dt = (Get-Elapsed $prev.At $script:ProcAt).TotalSeconds; if ($dt -gt 0.5) { $rate = $tree.Grow / $dt * 100 } }
      $label = Get-JobLabel $src.Cmd $src.Name
      foreach ($t in $tree.Procs) {
        $id = [int]$t.P.Pid; $cpu[$id] = @{ Born = $t.P.Born; Cpu = [double]$t.P.Cpu }
        # a job can hold a listed session: what that one started is not this one's
        if (-not $t.Theirs) { $launched[$id] = @{ SessPid = $sp; SessBorn = $root.Born; JobPid = [int]$c.Pid; Label = $label; Born = $t.P.Born } }
      }
      $jobs += $sampled[$key] = @{ At = $script:ProcAt; Call = $prev.Call; Label = $label; Since = $c.Start; Pid = $c.Pid; Now = $tree.Now; Cpu = $rate; Kind = $kind; Via = $(if ($kind -eq 'ps') { 'PowerShell tool' } else { '' })
                  Full = $(if ($kind -eq 'ps') { '' } else { Get-JobCommand ([string]$src.Cmd) ([string]$src.Name) }) }   # the PowerShell tool's script can't be read
    }
    $map[$sp] = @{ Jobs = $jobs; Helpers = $helpers; Hooks = $hooks }
  }
  Add-DetachedLaunches $launched $kids $live
  $script:JobMap = $map; $script:LaunchedBy = $launched; $script:Unsaved = $unsaved
  $script:ProcCpuPrev = $cpu; $script:JobCpuPrev = $sampled   # processes and jobs that ended simply drop out
}

# End a poll's process and everything it started. PowerShell 7 (.NET Core 3+) has Kill($true). Windows
# PowerShell 5.1 (.NET Framework) has only Kill(), which ends the process alone: claude.cmd's cmd.exe dies
# and its node lives on, holding the output pipe. There the descendants are found by parent process id,
# which Windows keeps after a parent exits, and stopped as well.
function Stop-RosterPoll($p) {
  if (-not $p) { return }
  $proc = $p.Proc
  if (-not $proc) { return }   # an answer that needed no claude
  if ($proc.GetType().GetMethod('Kill', [Type[]]@([bool]))) {
    try { $proc.Kill($true) } catch {}
  } else {
    $since = (Get-Date) - $(if ($p.Started) { $p.Started.Elapsed } else { [TimeSpan]::Zero }) - [TimeSpan]::FromSeconds(1)
    $tree = @(Get-ProcessDescendants $proc.Id $since)
    try { $proc.Kill() } catch {}
    foreach ($d in $tree) { Stop-IfSame $d }
  }
  try { $proc.Dispose() } catch {}
}
# Windows: every process descended from $rootId, by Win32_Process parent ids, as @{ Id; Created }.
# Parent ids outlive their processes and pids are reused, so a link is followed only when the child was
# created after its parent (an older process naming that pid had another parent of that number), and
# only processes created since $since count at all. ($rootId itself cannot be reused while the caller
# holds its Process object.)
function Get-ProcessDescendants([int]$rootId, [datetime]$since) {
  $kids = @{}; $born = @{ $rootId = $since }
  foreach ($x in @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, ParentProcessId, CreationDate -ErrorAction SilentlyContinue)) {
    if (-not $x.CreationDate -or $x.CreationDate -lt $since) { continue }
    $id = [int]$x.ProcessId; $pp = [int]$x.ParentProcessId
    if ($id -eq $rootId) { $born[$rootId] = $x.CreationDate; continue }
    $born[$id] = $x.CreationDate
    if (-not $kids.ContainsKey($pp)) { $kids[$pp] = [Collections.Generic.List[int]]::new() }
    $kids[$pp].Add($id)
  }
  $out = [Collections.Generic.List[object]]::new(); $seen = @{}; $queue = [Collections.Generic.Queue[int]]::new(); $queue.Enqueue($rootId)
  while ($queue.Count) {
    $id = $queue.Dequeue()
    if (-not $kids.ContainsKey($id)) { continue }
    foreach ($c in $kids[$id]) {
      if ($seen.ContainsKey($c) -or $born[$c] -lt $born[$id]) { continue }   # older than its parent: not its child
      $seen[$c] = $true; $out.Add(@{ Id = $c; Created = $born[$c] }); $queue.Enqueue($c)
    }
  }
  return $out.ToArray()
}
# Stop a process found by Get-ProcessDescendants only if its pid still names that process (same start
# time): between the walk and the stop it may have exited and its pid been given to another.
function Stop-IfSame($d) {
  $gp = Get-Process -Id $d.Id -ErrorAction SilentlyContinue
  if (-not $gp) { return }
  $start = $null; try { $start = $gp.StartTime } catch { return }   # cannot tell: leave it
  if ([math]::Abs(($start - $d.Created).TotalSeconds) -lt 1) { try { $gp.Kill() } catch {} }
}
# Of the sessions a list gives, those that get a row, in its order (_order).
function Select-Sessions([object[]]$sessions) {
  # a pid that is no number would stop ctop wherever a process is looked up by it (of those with no row too: Test-AnswerStands)
  foreach ($x in $sessions) { if ($x.pid) { try { $x.pid = [int]$x.pid } catch { $x.pid = $null } } }
  $sessions = @($sessions | Where-Object { Test-KindListed ([string]$_.kind) ([bool]$All) })
  # One process, one row. After /clear (or a compaction that rolls to a new session id) the
  # supervisor can still list the old session id under the same pid; keep the live one —
  # the entry whose transcript was written most recently, then the newest startedAt.
  $byPid = [ordered]@{}
  foreach ($x in $sessions) {
    $k = if ($x.pid) { [string]$x.pid } else { [string]$x.sessionId }
    $cur = $byPid[$k]
    if (-not $cur) { $byPid[$k] = $x; continue }
    $tNew = Find-Transcript $x.sessionId; $tCur = Find-Transcript $cur.sessionId
    $wNew = if ($tNew) { $tNew.LastWriteTimeUtc } else { [datetime]::MinValue }
    $wCur = if ($tCur) { $tCur.LastWriteTimeUtc } else { [datetime]::MinValue }
    if ($wNew -gt $wCur) { $byPid[$k] = $x }
    elseif ($wNew -eq $wCur) {
      try { $newStart = [long]$x.startedAt } catch { $newStart = 0L }
      try { $curStart = [long]$cur.startedAt } catch { $curStart = 0L }
      if ($newStart -gt $curStart) { $byPid[$k] = $x }
    }
  }
  $i = 0; foreach ($x in $byPid.Values) { $x | Add-Member -NotePropertyName _order -NotePropertyValue $i -Force; $i++; $x }
}
function Read-Roster {
  $p = $script:Poll
  if (-not $p) { return $false }
  if ($p.ContainsKey('Registry')) {   # no claude command: read from the registry. Or claude was not asked again (Known)
    if (-not $p.Known) { $script:PollMs = [int]$p.Started.ElapsedMilliseconds }
    $script:PollAt = Get-Date; $script:Poll = $null
    $res = @{ Ok = $true; Why = $null; Sessions = @($p.Registry) }
  } else {
    if (-not ($p.Proc.HasExited -and $p.Out.IsCompleted)) {
      # Past the deadline, a stuck claude (or a child of it still holding its output open) must not block
      # every later poll: stop it, keep the last roster, count a failure, and poll again on schedule.
      if ($p.Started.Elapsed.TotalSeconds -lt $script:PollTimeoutS) { return $false }
      Stop-RosterPoll $p
      $script:PollMs = [int]$p.Started.ElapsedMilliseconds; $script:PollAt = Get-Date; $script:Poll = $null
      $script:PollFail = "timed out after $([int]$script:PollTimeoutS)s"; $script:PollFails++
      return $false
    }
    $script:PollMs   = [int]$p.Started.ElapsedMilliseconds
    $script:PollAt   = Get-Date
    $script:Poll     = $null
    $raw = $p.Out.Result
    $exit = $p.Proc.ExitCode
    $p.Proc.Dispose()
    $res = ConvertFrom-RosterPoll -ExitCode $exit -Stdout $raw -Stderr $(if ($p.Err.IsCompleted) { $p.Err.Result } else { '' })
    if (-not $res.Ok) { $script:PollFail = $res.Why; $script:PollFails++; return $false }
    # `claude agents --json` does not say what a session runs in, nor the path its peer ID comes from; its registry
    # entry does (entrypoint, messagingSocketPath). While an entry is caught half-written, or is gone a poll before its
    # session, what the last poll knew stands. Either can be of an ended session that had this pid: then neither its id
    # nor its start is this one's.
    $same = { param($o) if ($o -and ($o.sessionId -eq $x.sessionId -or -not $o.startedAt -or $o.startedAt -eq $x.startedAt)) { $o } }
    $reg = @{}; foreach ($e in @(Read-SessionRegistry (Join-Path $ConfigDir 'sessions'))) { $reg[[string]$e.pid] = $e }
    foreach ($x in @($res.Sessions)) {
      $e = & $same $reg[[string]$x.pid]; if (-not $e) { $e = & $same @($script:Roster | Where-Object { $_ -and [string]$_.pid -eq [string]$x.pid })[0] }
      if ($e -and $e.entrypoint -and -not $x.entrypoint) { $x | Add-Member -NotePropertyName entrypoint -NotePropertyValue ([string]$e.entrypoint) -Force }
      if ($e.messagingSocketPath) { $x | Add-Member -NotePropertyName messagingSocketPath -NotePropertyValue ([string]$e.messagingSocketPath) -Force }
    }
    $script:Asked = @{ Stamp = $p.Stamp; At = $script:PollAt; Sessions = @($res.Sessions) }
  }
  if (-not $script:TracedRoster) { $script:TracedRoster = $true; Write-Trace "first roster in (poll $($script:PollMs) ms)" }
  $script:PollFail = $null; $script:PollFails = 0
  $script:RosterAt = $script:PollAt
  $script:BranchCache = [hashtable]::new([StringComparer]::Ordinal)
  Update-TranscriptIndex
  $live = @(Select-Sessions $res.Sessions)
  # departed: anything we knew last poll that isn't in this one; listed while inside the keep window
  $read = @{}
  # Initialize-Feed's list was the registry's word alone: of a session that claude does not list, no end is logged and
  # no launch stays counted
  $was = @(if (-not $script:RosterUnasked) { $script:Roster } else { $script:Launched = $null }); $script:RosterUnasked = [bool]$p.First
  foreach ($d in @(Update-Departed -Departed $script:Departed -OldRoster $was -Live $live -Now (Get-Date))) {
    $id = [string]$d.Session.sessionId; $f = Find-Transcript $id; $cost = $null
    if (Test-NothingLeft $d.Session) { $cost = Get-OutputCost $id ([string]$d.Session.cwd) $read (Get-LauncherId $id); $script:Departed.Remove($id) }
    Write-ClosedLog $d.Session (Get-Date) $d.Why $d.Successor $cost
    # a launched session can have written since the last frame that showed it, and no later one reads it when ended
    # sessions are hidden: its cost is read once more, for its launcher's Σ (Sort-Rows)
    $launch = if ($script:Launched) { $script:Launched[$id] }
    if ($launch -and $launch.Pid -ceq [string]$d.Session.pid) {
      if ($f) { $null = Get-AgentFiles $f $id; $sc = Update-Scan $f $id; Set-LaunchCost $launch ([double]$sc.Cost + (Get-AgentCost $id)) (Test-PartCost $sc) }
      elseif ($null -ne $cost) { $launch.Cost = $cost; $launch.Least = $false }   # what its own result says is the whole
    }
  }
  $script:Roster = $live
  Start-ProcPoll ($script:Start -eq 'roster')   # after the roster: with no Start-ThreadJob (Windows PowerShell 5.1) it reads and maps the jobs here
  return $true
}

# ---- display rows (cheap; runs every tick against the cached roster) --------
# Supervisor status (claude agents --json: status / state / waitingFor) is authoritative when it
# says something the transcript can't know (waiting on input). Where it only says "busy", the
# transcript heuristic supplies the working / thinking split. Unknown values pass through.
function Resolve-State($s, $act, $gone, $cleared = $false) {
  if ($gone) { return $(if ($cleared) { 'cleared ' } else { 'gone ' }) + (Get-Since $gone) }
  if ($s.waitingFor) { return "waiting: $($s.waitingFor)" }
  $sup = ([string]$s.status + [string]$s.state).ToLowerInvariant()
  switch -Regex ($sup) {
    '^$'                       { return $act.State }
    # busy + transcript ends in a tool call -> working (tool in flight); busy + anything else ->
    # thinking (the model is still generating; nothing new on disk yet)
    '^(busy|running|working|active)$' { if ($act.State -eq 'working') { return 'working' } else { return 'thinking' } }
    '^(idle|ready|done|completed|finished)$' { return 'idle' }
    '^(waiting|blocked|paused|permission)'   { return 'waiting' }
    default                    { return $sup }
  }
}

# A gone row's sparkline is sampled only while it still shows activity from when it was live (it scrolls
# off); a history row has none, and sampling it would change every such row's cells every 2 s, so the
# row cache would re-render them all.
function Test-SampleActivity([bool]$Gone, [string]$History) { -not $Gone -or [bool]"$History".Trim() }
function Format-Rate([double]$Cost, $Started, $Now, [string]$More = '') {   # $Now: when it ended, $null while it runs; $More: '+' = at least
  if ($Cost -le 0 -or -not $Started) { return '-' }
  $h = (Get-Elapsed $Started $Now).TotalHours
  # a live one's first 3 minutes say little of the rate it will have
  if ($h -gt $(if ($Now) { 0 } else { 0.05 })) { Format-Dollars ($Cost / $h) '$' $More } else { '-' }
}
# A dollar amount for a cell of $cells: with its cents, in whole dollars or in thousands, the first of them that fits
# behind its $sign with its $more ('+' = at least).
function Format-Dollars([double]$v, [string]$sign, [string]$more = '', [int]$cells = 7) {
  foreach ($t in ("$sign{0:N2}$more" -f $v), ("$sign{0:N0}$more" -f $v), ("$sign{0:N0}k$more" -f ($v / 1000))) { if ($t.Length -le $cells) { break } }
  $t
}
# What a Claude Code session had cost when its first prompt at $at or later came: all it cost, if none did. A session
# you resume keeps every run in one transcript: what one run cost is this at its end, less this at its start.
function Get-CostAt($act, [datetime]$at) {
  $ms = ([DateTimeOffset]$at).ToUnixTimeMilliseconds()
  if ($act.Began -and ([DateTimeOffset]$act.Began).ToUnixTimeMilliseconds() -ge $ms) { return 0.0 }   # the first entry need not be a prompt (a summary)
  foreach ($p in $act.Prompts) { if ($p.At -ge $ms) { return [double]$p.Cost } }
  return [double]$act.Cost
}
# What a session's present run cost, from its $start to its end ($gone; $null while it runs). Its first prompt can come up
# to 0.05 s before that start (776 of 1,092 runs in a closed log); an earlier run's came 17 s before it and more (the 316 others).
function Get-RunCost($act, [datetime]$start, $gone) {
  $(if ($gone) { Get-CostAt $act $gone } else { [double]$act.Cost }) - (Get-CostAt $act $start.ToUniversalTime().AddSeconds(-1))
}
# Gone rows are rebuilt only when their transcript changes. Their clock-dependent cells (Update-GoneRow)
# are refreshed only for the rows on screen: RefreshIds holds the ids drawn last frame (and the peeked
# one), and a row that scrolls into view is caught up before the frame is drawn (main loop), so a
# visible time is always current and an off-screen row costs next to nothing. sessionId -> @{ Key; Row }
$script:GoneRows = @{}
$script:GoneBuildMs = 120   # per frame, for building gone rows not built yet (LiveBuildMs while ctop starts)
$script:GonePending = 0
$script:RefreshIds = [System.Collections.Generic.HashSet[string]]::new()   # refresh these this frame
$script:GoneCheckedAt = [datetime]::MinValue   # when every gone row's transcript was last checked
$script:FreshIds   = [System.Collections.Generic.HashSet[string]]::new()   # refreshed this frame
$script:AgentRows = @{}   # a gone Cline session's or Copilot chat's id -> @{ Key; Row; Act; Sig } (Build-Rows)
# What a Cline or Copilot summary says, as one string: two reads of the same file content give the same.
# An array counts by its length (its items are what LAST ACTION and peek already show).
function Get-ActSignature($act) {
  if ($null -eq $act) { return '' }
  $sb = [Text.StringBuilder]::new()
  foreach ($v in $act.Values) {
    if ($v -is [array]) { [void]$sb.Append('#').Append($v.Count) } elseif ($v -is [datetime]) { [void]$sb.Append($v.Ticks) } else { [void]$sb.Append([string]$v) }
    [void]$sb.Append([char]31)
  }
  return $sb.ToString()
}
function Update-GoneRow($r) {
  if ($r._Agent) {   # another agent's: only its clock cells
    if ($r._Gone) { $r.STATE = 'gone ' + (Get-Since $r._Gone) }
    $w = if ($r._Agent -eq 'cline') { $r._Cline.LastWrite } elseif ($r._Agent -eq 'copilot-cli') { $r._CopilotCli.LastWrite } else { $r._Copilot.Written }
    if ($w) { $r.IDLE = Get-Since $w }
    $r.ACTIVITY = $script:History[$r._SessionId]
    $r._Dirty = $true
    return
  }
  $s = $r._Src
  $file = Find-Transcript $r._SessionId
  $r.STATE    = Resolve-State $s $r._Act $r._Gone ([bool]$r._Cleared)
  $r.IDLE     = if ($file) { Get-Since $file.LastWriteTime } else { '-' }
  $r._Cache   = Get-CacheState $r._Act (Get-Date)
  $r.CACHE    = Format-CacheCell $r._Cache
  $r | Add-Member -NotePropertyName RECACHE -NotePropertyValue (Format-CacheCost $r._Cache (Get-PriceModel $r._Act)) -Force   # Add-Member: a row made without the column has no such property to set
  $r.ACTIVITY = $script:History[$r._SessionId]
  $r._Dirty   = $true   # Render-Table re-formats it
}
# The feeds that build their own rows. State fields name the script variables updated by each poll.
function Get-Feeds {
  if ($null -eq $script:Feeds) {
    $script:Feeds = [Collections.Generic.List[object]]::new([object[]]@(
      @{ Agent = 'cline'; Poll = 'Update-ClineRoster'; Pending = 'ClinePending'; At = 'ClineAt'
         Budget = 'ClineBuildMs'; PendingFiles = 'Cline file(s)'; Rows = 'ClineRows'
         Row = 'New-ClineRow'; Peek = 'Build-ClinePeek'; Resume = $null }
      @{ Agent = 'copilot'; Poll = 'Update-CopilotRoster'; Pending = 'CopilotPending'; At = 'CopilotAt'
         Budget = 'CopilotBuildMs'; PendingFiles = 'Copilot chat file(s)'; Rows = 'CopilotRows'
         Row = 'New-CopilotRow'; Peek = 'Build-CopilotPeek'; Resume = $null }
      @{ Agent = 'copilot-cli'; Poll = 'Update-CopilotCliRoster'; Pending = 'CopilotCliPending'; At = 'CopilotCliAt'
         Budget = 'CopilotCliBuildMs'; PendingFiles = 'Copilot CLI session log(s)'; Rows = 'CopilotCliRows'
         Row = 'New-CopilotCliRow'; Peek = 'Build-CopilotCliPeek'; Resume = { param($r) "copilot --resume $($r._SessionId)" } }
    ))
  }
  return ,$script:Feeds
}
# A background job's row, drawn under the session or subagent that launched it, while that owner is waiting
# on its jobs. A job uses no tokens: COST, CTX and CACHE stay blank. Its age goes in AGE, not TURN (TURN is how
# long the current turn has run, and turns red at 30 min). Its id names its owner after the second '|', so peek,
# copy and the cursor can fall back to the owner when the job row goes (Get-JobOwnerId).
function New-JobRow($jb, [string]$sessionId, [string]$ownerId, $spawner, [int]$depth) {
  $kindName = switch ($jb.Kind) { 'bash' { 'bash' } 'ps' { 'ps' } default { 'job' } }
  $since = if ($jb.Since) { [datetime]$jb.Since } else { $null }
  $now = @(); if ($jb.Now) { $now += [string]$jb.Now }; if ($null -ne $jb.Cpu) { $now += "cpu $([math]::Round([double]$jb.Cpu))%" }
  [pscustomobject]@{
    NAME     = ('  ' * $depth) + '└ ' + $kindName
    TITLE    = [string]$jb.Label
    KIND     = 'job'
    VIA      = ''
    STATE    = if ($since) { "running $(Get-Since $since)" } else { 'running' }   # its age here too: AGE is dropped on a narrow window and under compact, STATE never is
    PID      = $jb.Pid
    'CPU(s)' = '-'
    'MEM(MB)'= '-'
    AGE      = if ($since) { Get-Since $since } else { '-' }
    IDLE     = ''
    _Cache   = $null
    CACHE    = ''
    RECACHE  = ''
    TURN     = ''
    TURNS    = ''
    TOOLS    = ''
    CTX      = ''
    CMP      = ''
    MODEL    = ''
    BRANCH   = ''
    COST     = ''
    RATE     = ''
    ACTIVITY = ''
    'LAST ACTION' = $now -join ' · '
    CWD      = ''
    _Job        = $true
    _Owner      = $ownerId
    _Done       = $false
    _Jobs       = @()
    _SessionId  = "job|$($jb.Pid)|$ownerId"
    _Parent     = $sessionId
    _Spawner    = $spawner        # the subagent row's id when a subagent launched it, else $null (the session did)
    _Shape      = ''
    _Orphaned   = $false
    _Depth      = $depth
    _Order      = 0
    _Gone       = $null
    _Act        = @{}
    _Desc       = ''
    _Transcript = '-'
    _JobRec     = $jb   # its peek page reads the job itself
    _StartedAt  = $(if ($since) { $since } else { [datetime]::MaxValue })
    _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null
    _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null
  }
}
# The processes there are, by PID: what CPU(s) and MEM(MB) are taken from. They are listed once for all rows, for Windows has no
# way to ask for one's memory alone: each process asked for by itself lists them all, 6 ms a session.
function Get-ProcessTable { $t = @{}; foreach ($p in Get-Process) { $t[$p.Id] = $p }; $t }
# What a row says of its process. The CPU time is asked for only now: there is none of one that has ended since the listing, or that this
# one may not open, and Round makes 0 of that.
function Get-ProcessCells($proc) {
  $cpu = if ($proc) { $proc.CPU }
  @{ Cpu = $(if ($null -ne $cpu) { [math]::Round($cpu, 1) } else { '-' }); Mem = $(if ($proc) { [math]::Round($proc.WorkingSet64 / 1MB) } else { '-' }) }
}
# A live session's row before anything of it is read: what Claude Code's own record of it says, and what its process and
# its transcript's write time do. … stands for what is not read yet: a - would say that there is none.
# STATE is Claude Code's word: busy is working or thinking, which only the transcript tells apart.
function New-ListedRow($s, [hashtable]$procs) {
  $act = Get-LastAction $null ''; $file = Find-Transcript $s.sessionId; $use = Get-ProcessCells $(if ($s.pid) { $procs[[int]$s.pid] })
  $state = Resolve-State $s $act $null; $state = switch ($state) { 'thinking' { 'busy' } '-' { '…' } default { $state } }
  [pscustomobject]@{
    NAME     = if ($s.name) { $s.name } elseif ($s.id) { $s.id } else { '-' }
    TITLE    = '…'
    KIND     = $s.kind
    VIA      = Get-EntrypointLabel ([string]$s.entrypoint)
    STATE    = $state
    PID      = if ($s.pid) { $s.pid } else { '-' }
    'CPU(s)' = $use.Cpu
    'MEM(MB)'= $use.Mem
    AGE      = if ($s.startedAt) { Get-Age $s.startedAt } else { '-' }
    IDLE     = if ($file) { Get-Since $file.LastWriteTime } elseif ($script:TranscriptIndex) { '-' } else { '…' }
    CACHE    = '…'
    RECACHE  = '…'
    TURN     = if ($state -eq 'idle') { '' } else { '…' }
    TURNS    = '…'
    TOOLS    = '…'
    CTX      = '…'
    CMP      = '…'
    MODEL    = '…'
    BRANCH   = '…'
    COST     = '…'
    RATE     = '…'
    ACTIVITY = ''
    'LAST ACTION' = '…'
    CWD      = '…'
    _Cache      = $null
    _Jobs       = @()
    _SessionId  = $s.sessionId
    _Parent     = $null
    _Order      = $s._order
    _Gone       = $null
    _Unread     = $true
    _Room       = $null   # Get-FirstList
    _LaunchedBy = Get-Launch $s.pid ([string]$s.entrypoint -eq 'sdk-cli')
    _AgentCost  = 0.0
    _AgentN     = 0
    _Act        = $act
    _Transcript = if ($file) { $file.FullName } else { '-' }
    _StartedAt  = ConvertFrom-UnixMs $s.startedAt
    _Src        = $s
    _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null
    _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null
    _Focus = ''
  }
}
# The owner of a job row's id ('job|<pid>|<owner id>'), else the id itself.
function Get-JobOwnerId([string]$id) {
  if ($id -and $id.StartsWith('job|')) { $p = $id.Split([char]'|', 3); if ($p.Count -eq 3) { return $p[2] } }
  return $id
}
# Whether $seconds have passed since $since. Either way: a clock set back by hand must not make a wait longer.
function Test-Waited($since, [double]$seconds) { [math]::Abs((Get-Elapsed $since).TotalSeconds) -ge $seconds }
# $asked: the ids a key asked something of (a peek, a copy). While starting, their sessions are read before any other.
function Build-Rows([string]$asked = '') {
  if ($script:GoneRows.Count -gt $script:Departed.Count) {
    foreach ($id in @($script:GoneRows.Keys)) { if (-not $script:Departed.ContainsKey($id)) { $script:GoneRows.Remove($id) } }
  }
  $sample = Test-Waited $script:HistoryAt 2
  if ($sample) { $script:HistoryAt = Get-Date }
  # A gone row is built once (reading its transcript), then reused. Building is capped per frame so a
  # long history (startup, or + widening the window) fills in over a few frames, newest first, instead
  # of holding the screen; live sessions are always built. GonePending: rows still to build. One gone row is
  # built on every frame, whatever it takes; the time counts from there ($goneTime), not from the live ones before it.
  $budget = [Diagnostics.Stopwatch]::StartNew()
  $goneTime = [Diagnostics.Stopwatch]::new(); $goneMs = if ($script:Start) { $script:LiveBuildMs } else { $script:GoneBuildMs }
  $script:GonePending = $script:LivePending = $script:AgentPending = $script:CostPending = 0; $goneBuilt = $agentBuilt = $liveBuilt = $false
  $script:FreshIds.Clear()
  # an off-screen gone row is passed through as built; whether its transcript changed (resumed elsewhere,
  # or deleted by Claude Code's cleanup) is checked every frame for the rows on screen and every 30 s for
  # all of them (a check of 300 rows costs ~60 ms: every roster poll it would be a visible hitch)
  $validate = Test-Waited $script:GoneCheckedAt 30
  if ($validate) { $script:GoneCheckedAt = Get-Date }
  $procs = Get-ProcessTable
  $all = [System.Collections.Generic.List[object]]::new(); $firstCost = if ($script:Start) { [Diagnostics.Stopwatch]::new() }
  # while starting, the ones with the least left to read first: most are there long before the longest
  foreach ($x in $(if ($script:Start) { $script:Roster | Sort-Object { Get-UnreadLength ([string]$_.sessionId) }, { [array]::IndexOf($script:Roster, $_) } } else { $script:Roster })) { $all.Add(@{ S = $x; Gone = $null; Cleared = $false; Successor = '' }) }
  $isAsked = { param($id) $asked -and $asked.Contains($id) -and -not $script:LiveRead[$id] }   # (a subagent's or a job's id has its session's in it)
  $only = $script:Start -and @($script:Roster | Where-Object { & $isAsked ([string]$_.sessionId) }).Count
  if ($script:ShowGone -and -not (Test-LiveOnly)) { foreach ($d in $script:KeptGone) { $all.Add($d) } }   # Departed records: Session, GoneAt, Cleared, Successor
  foreach ($e in $all) {
    if ($e.GoneAt) {
      $id = [string]$e.Session.sessionId
      $gc = $script:GoneRows[$id]
      if ($gc -and -not $validate -and -not $script:RefreshIds.Contains($id)) {
        if ($sample) { $h = $script:History[$id]; if ($h -and $h.Trim()) { Add-Sample $id $gc.Row.STATE 0 } }   # its activity scrolls off
        $gc.Row; continue
      }
      $s = $e.Session; $gone = $e.GoneAt; $cleared = $e.Cleared
    } else {
      $s = $e.S; $gone = $null; $cleared = $false
      # while starting, a session is listed in one frame and read in a later one: with much to read (no saved scans),
      # each frame reads as many as it has time for, one at least
      $id = [string]$s.sessionId
      if ($script:Start -and -not $script:LiveRead[$id]) {
        $first = -not $script:LiveRead.ContainsKey($id); $script:LiveRead[$id] = $false
        if ($(if ($only) { -not (& $isAsked $id) } else { $first -or ($liveBuilt -and $budget.ElapsedMilliseconds -ge $script:LiveBuildMs) })) { $script:LivePending++; New-ListedRow $s $procs; continue }
        $liveBuilt = $script:LiveRead[$id] = $true
      }
    }
    if ($gone) {
      $gf = Find-Transcript $s.sessionId
      $gk = Get-GoneKey $gf $e $s.sessionId
      $gc = $script:GoneRows[$s.sessionId]
      if ($gc -and $gc.Key -ceq $gk) {
        # a just-gone row's sparkline keeps scrolling its activity off, on screen or not
        if ($sample -and (Test-SampleActivity $true $script:History[$s.sessionId])) { Add-Sample $s.sessionId $gc.Row.STATE 0 }
        if ($script:RefreshIds.Contains([string]$s.sessionId)) { Update-GoneRow $gc.Row; [void]$script:FreshIds.Add([string]$s.sessionId) }
        $gc.Row; continue
      }
      if ($goneBuilt -and $goneTime.ElapsedMilliseconds -ge $goneMs) { $script:GonePending++; continue }
      $goneBuilt = $true; $goneTime.Start()
      # (re)building: find its agent files first, then key the row on what is there BEFORE anything is
      # read. A write that lands while it is built changes the files, so the next check rebuilds; a key
      # taken after the build could take in that write and never count it.
      $null = Get-AgentFiles $gf $s.sessionId
      $gk = Get-GoneKey $gf $e $s.sessionId
    }
    $use = Get-ProcessCells $(if ($s.pid -and -not $gone) { $procs[[int]$s.pid] })
    $file = if ($gone) { $gf } else { Find-Transcript $s.sessionId }   # a gone row reads the file its key names
    # a claude -p run that saves no transcript: its output, where that is a stream in a file, is read as one
    $run = if (-not $file -and -not $gone -and [string]$s.entrypoint -eq 'sdk-cli') { $script:Unsaved[[int]$s.pid] }
    if ($run.Stream) { $run.Stream.Refresh(); if ($run.Stream.Exists) { $file = $run.Stream } }
    $act  = Get-LastAction $file $s.sessionId
    if ($run) { Complete-RunAction $act $run (ConvertFrom-UnixMs $s.startedAt) $script:JobMap[[int]$s.pid].Jobs ([bool]$file) }
    $cwd  = Normalize-Path $(if ($act.Cwd) { $act.Cwd } else { [string]$s.cwd })   # transcript knows where the session is now
    $git  = Get-GitInfo $cwd
    $state = Resolve-State $s $act $gone $cleared
    if ($state -eq 'idle' -and $act.SysError) { $state = 'error' }   # stopped on a limit / API-error notice
    $jm = if ($s.pid -and -not $gone) { $script:JobMap[[int]$s.pid] } else { $null }
    $jobs = @(if ($jm) { $jm.Jobs })   # @(if ...) — a bare 'if' would unroll a one-job array into the hashtable
    # idle on the transcript, but shell work it launched is still running: it will wake when that ends
    # children are computed even when subagent rows are hidden, so the parent can show how many
    # are live (the rollup badge); they are only emitted when s is on
    $kids = @()
    if (-not $gone) {
      $agentFiles = @(Find-Subagents $(if (-not $run) { $file }) $s.sessionId @($jobs | ForEach-Object { $_.Call.Row } | Where-Object { $_ }) | ForEach-Object { $_ } | Where-Object { $_ -is [System.IO.FileInfo] })
      if ($run) { $agentFiles += @(Get-RunAgents $s.sessionId) }
      foreach ($sf in $agentFiles) {
        $sid  = 'sub:' + $sf.FullName
        $sact = Get-LastAction $(if ($sf.Exists) { $sf }) $sid
        $meta = Get-SubagentMeta $sf
        $stat = $sf   # whose times are the agent's
        if (-not $sf.Exists) {
          $stat = [IO.FileInfo]::new([IO.Path]::ChangeExtension($sf.FullName, '.meta.json'))
          $sact.State = 'thinking'; $sact.Last = 'saves no transcript'
          if (-not $meta.finished) { $script:AgentBorn[$sid] = $stat.CreationTime }   # the file is made anew as the agent ends
          $sact.TurnStart = $script:AgentBorn[$sid]
        }
        # the transcript's verdict, overruled to stopped when Claude Code has marked the agent finished
        # (a kill, or an ending ctop can't read, would otherwise leave it "working"/"thinking")
        $sst0 = if (Test-Finished $sf $meta) { 'idle' } else { $sact.State }
        $spawner = Get-Spawner $sf $meta $agentFiles
        # orphaned: this agent stopped AFTER its spawner had already stopped, so its result had no
        # reader (typical of a background child whose parent didn't wait). Only meaningful for
        # nested agents; a depth-1 agent's spawner is the session, which never "stops" this way.
        $orphaned = $false
        if ($spawner -and $sst0 -eq 'idle') {
          $spFile = Get-Item -LiteralPath $spawner.Substring(4) -ErrorAction SilentlyContinue
          if ($spFile) {
            $spAct = Get-LastAction $spFile $spawner
            $orphaned = ($spAct.State -eq 'idle' -and $spFile.LastWriteTimeUtc -lt $sf.LastWriteTimeUtc)
          }
        }
        $shortId = ($sf.BaseName -replace '^agent-', ''); $shortId = $shortId.Substring(0, [math]::Min(8, $shortId.Length))
        $depth = if ($meta.spawnDepth) { [int]$meta.spawnDepth } else { 1 }
        # its first prompt, within a second of the file's creation; not that time itself, which .NET on Linux gives
        # as the last write
        $began = if ($sact.Began) { $sact.Began } elseif ($sf.Exists) { $sf.CreationTime } else { $sact.TurnStart }
        $kids += [pscustomobject]@{
          NAME     = ('  ' * $depth) + '└ ' + $(if ($meta.agentType) { "$($meta.agentType) ($shortId)" } else { $shortId })
          TITLE    = if ($meta.description) { [string]$meta.description } else { '' }
          KIND     = $(if ($meta.requestShape -eq 'background') { 'subagent·bg' } else { 'subagent' })
          STATE    = $(if ($orphaned) { 'orphaned' } elseif ($sst0 -eq 'idle' -and $sact.SysError) { 'error' } elseif ($sst0 -eq 'idle') { 'stopped' } else { $sst0 })   # idle = stopped (resumable); orphaned = finished after its spawner had
          PID      = '-'
          'CPU(s)' = '-'
          'MEM(MB)'= '-'
          AGE      = Get-Since $began
          IDLE     = if ($sf.Exists) { Get-Since $sf.LastWriteTime } else { '-' }
          _Cache   = ($scache = Get-CacheState $sact (Get-Date))
          CACHE    = Format-CacheCell $scache
          RECACHE  = Format-CacheCost $scache (Get-PriceModel $sact)
          TURN     = if ($sact.TurnStart -and $sst0 -in 'working','thinking') { Get-Since $sact.TurnStart } else { '' }
          TURNS    = '-'
          TOOLS    = $sact.Tools
          CTX      = if ($sact.Ctx -ne '-') { "$($sact.Ctx)K" } else { '-' }
          CMP      = if ($sact.Compacts) { [string]$sact.Compacts } else { '' }
          MODEL    = $(if ($sact.Model -and $sact.Model -ne '-') { $sact.Model } elseif ($meta.model) { [string]$meta.model -replace '^claude-', '' } else { '-' })   # meta holds the requested model when no reply ever came
          BRANCH   = ''
          COST     = if ($sact.Cost -gt 0) { '${0:N2}' -f $sact.Cost } else { '-' }
          RATE     = ''
          ACTIVITY = ''   # sampled after jobs are attributed, so the bar matches the final STATE
          _Done    = ($sst0 -eq 'idle')
          _Jobs    = @()
          _Running = @()   # which of them run its open calls, and _Started: Split-Jobs
          _Started = $false
          _SessPid = $s.pid
          'LAST ACTION' = $sact.Last
          CWD      = '-'
          _SessionId  = $sid
          _Parent     = $s.sessionId
          _Spawner    = $spawner          # 'sub:<file>' of the agent that launched it, or $null = the session did
          _Shape      = [string]$meta.requestShape
          _Orphaned   = $orphaned
          _Depth      = $depth
          _Order      = 0
          _Gone       = $null
          _Act        = $sact
          _Desc       = if ($meta.description) { [string]$meta.description } else { '' }
          _Transcript = if ($sf.Exists) { $sf.FullName } else { '-' }
          _NoSave     = -not $sf.Exists
          _StartedAt  = $began
          _LastWrite  = $stat.LastWriteTime
          _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null   # Sort-Rows / Render-Table fill these
      _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null   # Render-Table's formatted lines and cell widths, reused while the row is unchanged
        }
      }
    }
    $own = Split-Jobs $jobs (@(@{ Id = ''; Act = $act }) + @(foreach ($k in $kids) { @{ Id = $k._SessionId; Act = $k._Act; Done = $k._Done } }))
    $mine = $own['']
    $kidJobs = $jobs.Count - $mine.Jobs.Count
    $jobs = $mine.Jobs
    $jobRows = @()
    foreach ($k in $kids) {
      $its = $own[$k._SessionId]
      $k._Jobs = $its.Jobs; $k._Running = $its.Running; $k._Started = $its.Started
      # a stopped agent that still owns running work isn't done: like a session, it reads awaiting
      $kj = $k._Jobs.Count
      if ($kj -and $k.STATE -in 'stopped', 'error', 'orphaned') {
        $k.STATE = if ($kj -eq 1) { 'awaiting job' } else { "awaiting $kj jobs" }; $k._Done = $false
        # it has stopped, so it has no call in flight: every job it owns is a background one. With subagent
        # rows hidden (s), its jobs go under the session, their nearest visible row, and stand for it.
        foreach ($jb in $k._Jobs) {
          $jobRows += if ($script:ShowSubagents) { New-JobRow $jb $s.sessionId $k._SessionId $k._SessionId ([int]$k._Depth + 1) }
                      else { New-JobRow $jb $s.sessionId $s.sessionId $null 1 }
        }
      }
      if (Test-Polling $k.STATE $k._Act $its) { $k.STATE = 'polling' }
      if (Test-AwaitingAgent $k.STATE $k._Act $kids $k._SessionId) { $k.STATE = 'awaiting agent' }
      if ($k.STATE -in 'stopped', 'orphaned', 'error') { $k.AGE = Get-Since $k._StartedAt $k._LastWrite }   # how long it ran
      $sst = if ($k.STATE -like 'awaiting*' -or $k.STATE -eq 'polling') { 'awaiting' } elseif ($k._Done) { 'idle' } else { $k._Act.State }
      if ($sample) { Add-Sample $k._SessionId $sst $k._Act.Compacts }
      $k.ACTIVITY = $script:History[$k._SessionId]
    }
    if ($state -eq 'idle' -and $jobs.Count) { $state = if ($jobs.Count -eq 1) { 'awaiting job' } else { "awaiting $($jobs.Count) jobs" } }
    # a foreground poll is still the model's current turn (TURN keeps counting); a background poll left
    # running after the turn ended is not, so TURN stays blank for it, as for awaiting job
    $pollInTurn = $false
    if (Test-Polling $state $act $mine) { $pollInTurn = ($state -eq 'working'); $state = 'polling' }
    if (Test-AwaitingAgent $state $act $kids '') { $state = 'awaiting agent' }
    $active = $state -in 'working','thinking','awaiting agent' -or $pollInTurn -or $state -like 'waiting*'   # awaiting agent: still its turn
    $more = if ($run) { '+' } else { '' }   # a stream gives each reply's output tokens as they were when it began; the whole count comes with its result
    $prow = [pscustomobject]@{
      NAME     = if ($s.name) { $s.name } elseif ($s.id) { $s.id } else { '-' }
      TITLE    = $($t = Get-SessionTitle $s.sessionId $file; if ($t) { $t } elseif ($run.Title) { $run.Title } elseif ($run) { '' } elseif ($file) { '(untitled)' } elseif ($s.title) { [string]$s.title } else { '' })   # title: logged one, for a gone row whose transcript was deleted
      KIND     = $s.kind
      VIA      = Get-EntrypointLabel ([string]$s.entrypoint)
      STATE    = $state
      PID      = if ($s.pid) { $s.pid } else { '-' }
      'CPU(s)' = $use.Cpu
      'MEM(MB)'= $use.Mem
      AGE      = if ($s.startedAt) { Get-Age $s.startedAt $gone } else { '-' }
      IDLE     = if ($file) { Get-Since $file.LastWriteTime } else { '-' }
      _Cache   = ($cache = Get-CacheState $act (Get-Date))
      CACHE    = Format-CacheCell $cache
      RECACHE  = Format-CacheCost $cache (Get-PriceModel $act)
      TURN     = if ($act.TurnStart -and $active) { Get-Since $act.TurnStart } else { '' }
      TURNS    = $act.Turns
      TOOLS    = $act.Tools
      CTX      = if ($act.Ctx -ne '-') { "$($act.Ctx)K" } else { '-' }
      CMP      = if ($act.Compacts) { [string]$act.Compacts } else { '' }
      MODEL    = $act.Model
      BRANCH   = $($b = if ($act.GitBranch) { $act.GitBranch } else { $git.Branch }; if ($git.Worktree) { 'wt:' + $b } else { $b })
      COST     = if ($act.Cost -gt 0) { ('${0:N2}' -f $act.Cost) + $more } else { '-' }
      # of this run, as AGE is, where COST is of every run (one that saves no transcript has only the one)
      RATE     = $($start = ConvertFrom-UnixMs $s.startedAt; if (-not $start) { '-' } else { Format-Rate $(if ($run) { $act.Cost } else { Get-RunCost $act $start $gone }) $start $gone $more })
      ACTIVITY = $(if ($sample -and (Test-SampleActivity ([bool]$gone) $script:History[$s.sessionId])) { Add-Sample $s.sessionId $state $act.Compacts }; $script:History[$s.sessionId])
      'LAST ACTION' = $act.Last
      CWD      = $cwd
      # hidden (not in $script:Columns), used by sorting and the peek view
      _SessionId  = $s.sessionId
      _Parent     = $null
      _Git        = $git
      _Jobs       = $jobs
      _Running    = $mine.Running   # which of them run its open calls, and _Started: Split-Jobs
      _Started    = $mine.Started
      _KidJobs    = $kidJobs
      _Helpers    = $(if ($jm) { $jm.Helpers } else { 0 })
      _Hooks      = @(if ($jm) { $jm.Hooks })
      _LaunchCwd  = Normalize-Path ([string]$s.cwd)
      _NoSave     = [bool]$run
      _Unread     = -not $file -and -not $run -and -not $gone -and [string]$s.entrypoint -eq 'sdk-cli' -and $null -eq $script:ProcTable   # whether it saves a transcript is in its command line
      _Order      = $s._order
      _Gone       = $gone
      _Cleared    = $cleared
      _Successor  = $e.Successor
      _LaunchedBy = $(if (-not $gone) { Get-Launch $s.pid ([string]$s.entrypoint -eq 'sdk-cli') })   # @{ SessPid; JobPid; Label } or $null
      # gone or live, a session's subagents cost what they cost: a gone row is built once (then cached),
      # so finding its agent files then is cheap; its agents are not listed as rows
      _AgentCost  = Get-AgentCost $s.sessionId $(if (-not $gone) { $firstCost })
      _AgentN     = $script:AgentFiles[$s.sessionId].All.Count
      _AgentsLeft = $script:AgentFiles[$s.sessionId].Left   # not read yet: what they cost is in no figure
      _Act        = $act
      _Transcript = if ($file) { $file.FullName } else { '-' }
      _StartedAt  = ConvertFrom-UnixMs $s.startedAt
      _Src        = $s
      _Group = $null; _TreeCost = $null; _LaunchCost = $null; _LaunchN = $null; _LaunchUnk = $null; _LaunchMore = $null; _Launcher = $null; _LaunchedNames = $null; _TreeLast = $null   # Sort-Rows / Render-Table fill these
      _Lines = $null; _LinesSig = $null; _Dirty = $true; _Widths = $null   # Render-Table's formatted lines and cell widths, reused while the row is unchanged
      _Focus = ''   # a VS Code window shows it (Update-CodeFocus): the mark after STATE, ◆ (the window used last) or ◇
    }
    $live = @($kids | Where-Object { $_.STATE -in 'working','thinking' -or $_.STATE -like 'awaiting*' }).Count
    # the +N badge stands in for hidden subagent rows; when the rows are shown they speak for themselves
    $prow | Add-Member -NotePropertyName _LiveKids -NotePropertyValue $(if ($script:ShowSubagents) { 0 } else { $live }) -Force
    $script:CostPending += $prow._AgentsLeft
    if ($gone) { $script:GoneRows[$s.sessionId] = @{ Key = $gk; Row = $prow }; [void]$script:FreshIds.Add([string]$s.sessionId) }
    # the session's own job rows: only while it is waiting on its jobs after its turn (awaiting job, awaiting N
    # jobs, or polling once the turn ended) and its transcript has no call open. A session in a turn has its
    # foreground call in the same job list, and a stale supervisor 'idle' can read awaiting job while one is open.
    # Only an open call (working) holds them back: a transcript ending in a user record reads thinking, and a
    # task notification an idle session has not taken up is one, with no call open.
    if (($state -match '^awaiting (job|\d+ jobs)$' -or ($state -eq 'polling' -and -not $pollInTurn)) -and $act.State -ne 'working' -and ($act.State -ne 'thinking' -or $act.NoteOnly)) {
      foreach ($jb in $jobs) { $jobRows += New-JobRow $jb $s.sessionId $s.sessionId $null 1 }
    }
    $prow
    if ($script:ShowSubagents) { $kids }
    if ($script:ShowJobs) { $jobRows }
  }
  # Cline sessions and Copilot chats. A live one is built every frame (there are few). A gone one is built
  # once and reused while its files are unchanged, like a Claude gone row: 600 Copilot chats rebuilt every
  # frame took ~750 ms. New ones are built within the same per-frame budget (at least one), the rest on later frames; a
  # reused row's clock cells are refreshed when it is on screen (Update-GoneRow).
  if (Test-LiveOnly) { return }
  $seenAgent = @{}
  $cliKey = { param($ce, $g) "$($ce.LastWrite.Ticks)|$($ce.GoneAt.Ticks)|$($ce.Cwd)|$($ce.YSig)|$($g.Branch)|$($g.Worktree)|$($g.Main)" }
  foreach ($feed in (Get-Feeds)) {
    $agent = $feed.Agent
    foreach ($ce in (Get-Variable -Scope Script -ValueOnly -Name $feed.Rows -ErrorAction Ignore)) {
      if (-not $ce) { continue }
      $isCline = $agent -eq 'cline'
      if ($ce.GoneAt -and -not $script:ShowGone) { continue }
      if (-not $ce.GoneAt) { & $feed.Row $ce $sample; continue }
      $id = if ($isCline) { [string]$ce.M.session_id } elseif ($agent -eq 'copilot-cli') { [string]$ce.Id } elseif ($ce.Act.SessionId) { [string]$ce.Act.SessionId } else { $ce.File.BaseName }
      $seenAgent[$id] = $true
      # the row is reused while its files and what was read from them are unchanged. The files alone are not
      # enough: a read left for later, or one that failed, shows the last read under the files' new times,
      # and the read that follows must still rebuild the row. A new read is a new summary
      # object; one with the same content (Get-ActSignature) keeps the row.
      # A Copilot CLI row also keys on what git said of its folder when the row was built: its BRANCH falls back to
      # workspace.yaml's while HEAD can't be read, and must take git's once it can, with the log and YAML unchanged.
      # Git is asked again only while that answer was '-' in a repository (HEAD held,
      # empty, missing or not valid HEAD content), at most once a roster poll per folder (Get-GitInfo's cache); a row with a branch, or
      # outside any repository, is not looked up again: 136 cold lookups of folders with no repository above them
      # took 1.1-1.3 s on Windows (both runtimes), too much for every roster poll.
      $hit = $script:AgentRows[$id]
      $key = if ($isCline) { "$($ce.LastWrite.Ticks)|$($ce.GoneAt.Ticks)|$($ce.Status)" } elseif ($agent -eq 'copilot-cli') {
        $g = if ($hit -and $hit.Row._Git -and -not ($hit.Row._Git.Branch -eq '-' -and $hit.Row._Git.Head)) { $hit.Row._Git } else { Get-GitInfo (Normalize-Path ([string]$ce.Cwd)) }
        & $cliKey $ce $g
      } else { "$($ce.Written.Ticks)|$($ce.GoneAt.Ticks)|$($ce.Running)|$($ce.File.FullName)|$($ce.Cwd)" }   # the file and folder: a chat VS Code moved keeps its content and write time
      $same = $false
      if ($hit -and $hit.Key -ceq $key) {
        if ([object]::ReferenceEquals($hit.Act, $ce.Act)) { $same = $true }
        elseif ((Get-ActSignature $ce.Act) -ceq $hit.Sig) { $hit.Act = $ce.Act; $same = $true }
      }
      if ($same) {
        if ($sample) { $h = $script:History[$id]; if ($h -and $h.Trim()) { Add-Sample $id $hit.Row.STATE ([int]$ce.Act.Compacts) } }   # its activity scrolls off
        if ($script:RefreshIds.Contains($id)) { Update-GoneRow $hit.Row; [void]$script:FreshIds.Add($id) }
        $hit.Row; continue
      }
      # no time to build it this frame: the old row, if there is one, until a later frame does
      if ($agentBuilt -and $goneTime.ElapsedMilliseconds -ge $goneMs) { $script:AgentPending++; if ($hit) { $hit.Row }; continue }   # (not in GonePending: the strip's gone x/y is Claude's history)
      $agentBuilt = $true; $goneTime.Start()
      $row = & $feed.Row $ce $sample
      if ($agent -eq 'copilot-cli') { $key = & $cliKey $ce $row._Git }   # keyed on the git answer the row shows
      $script:AgentRows[$id] = @{ Key = $key; Row = $row; Act = $ce.Act; Sig = (Get-ActSignature $ce.Act) }
      $row
    }
  }
  if ($script:AgentRows.Count -gt 2 * $seenAgent.Count + 50) { foreach ($k in @($script:AgentRows.Keys)) { if (-not $seenAgent.ContainsKey($k)) { $script:AgentRows.Remove($k) } } }
}

# Sort parents, keep each parent's subagent rows directly beneath it.
# Deterministic: every mode ends with startedAt (numeric) then sessionId as tiebreaks, so a
# row never moves without a real change. 'activity' ranks working and thinking together, so
# a session cycling through tool calls doesn't hop; only active<->idle transitions move it.
$script:SortModes = @('activity', 'roster', 'start', 'cost', 'ctx', 'cache')
$script:SortMode  = [array]::IndexOf($script:SortModes, $Sort.ToLowerInvariant())   # (ValidateSet takes any case)
# When a row's session started, as a number to sort by: the instant, for local clocks repeat an hour each autumn.
function Get-StartKey($r) { if ($r._StartedAt) { $r._StartedAt.ToUniversalTime().Ticks } else { [long]::MaxValue } }
# The launch of the run that an ended session's row shows, $null if none: seen by this ctop, or by an earlier one (LoggedLaunches). A
# run is known by its start: a later one of the same session, which you resumed, is not the launcher's.
function Find-EndedLaunch($r) {
  $id = [string]$r._SessionId; $start = Get-StartKey $r
  foreach ($x in $script:Launched[$id], $script:LoggedLaunches[$id]) { if ($x -and $x.Start -eq $start) { return ($script:Launched[$id] = $x) } }
}
function Sort-Rows([object[]]$rows) {
  # The fields filled in below. Build-Rows creates rows with them, so filling them is a plain assignment
  # (Add-Member per row per frame would be most of the sort time with a few hundred rows); rows built
  # elsewhere (tests) get them here.
  foreach ($r in $rows) {
    if ($r.PSObject.Properties['_Group']) { continue }
    foreach ($n in '_Group', '_TreeCost', '_LaunchCost', '_LaunchN', '_LaunchUnk', '_LaunchMore', '_Launcher', '_LaunchedNames', '_TreeLast') { if (-not $r.PSObject.Properties[$n]) { $r.PSObject.Properties.Add([psnoteproperty]::new($n, $null)) } }
  }
  $mode = $script:SortModes[$script:SortMode]
  # one clock reading for the whole sort: rows with the same cache deadline get the same key, and the tiebreaks
  # decide between them (a reading per row would give them different keys, and they would swap places from
  # frame to frame)
  $nowUtc = [datetime]::UtcNow
  # the mode's key of each row given, in order (one call for many rows: a call per row would be most of a
  # long history's sort)
  $key = switch ($mode) {
    'activity' { { param($rs) foreach ($r in $rs) { if ($r._Gone) { 3 } elseif ($r.STATE -like 'waiting*') { 0 } elseif ($r.STATE -in 'working','thinking','busy' -or $r.STATE -like 'awaiting*' -or $r.STATE -eq 'polling') { 1 } elseif ($r.STATE -eq 'idle') { 2 } else { 2 } } } }
    'roster'   { { param($rs) foreach ($r in $rs) { [int]$r._Order } } }   # exactly as claude agents --json lists them
    'start'    { { param($rs) foreach ($r in $rs) { 0 } } }
    'cost'     { { param($rs) foreach ($r in $rs) { -[double]$r._Act.Cost } } }
    'ctx'      { { param($rs) foreach ($r in $rs) { if ($r._Act.Ctx -ne '-') { -[double]$r._Act.Ctx } else { 0 } } } }
    'cache'    { { param($rs) foreach ($r in $rs) { $c = $r._Cache
                   # from the anchor, not MsLeft: a row off screen keeps the _Cache it was last drawn with; at most
                   # the TTL, as Get-CacheState has it for an anchor ahead of the clock, and by its very
                   # calculation: anchor + TTL throws at .NET's last time, 9999-12-31, where CACHE shows 5m.
                   # Written out, not a call: a call per row costs 17-65 ms per 1000 rows
                   if ($c -and $c.Anchor -and $c.Ttl) {
                     $len = if ($c.Ttl -eq '1h') { 3600000.0 } else { 300000.0 }
                     $left = [math]::Min($len, $len - ($nowUtc - $c.Anchor).TotalMilliseconds)
                     if ($left -gt 0) { $left } else { 1e12 }
                   } elseif ($c -and $c.Kind -eq 'warm') { [double]$c.MsLeft } elseif ($c -and $c.Kind -eq 'cold') { 1e12 } else { 2e12 } } } }   # soonest cold first
  }
  # Sessions launched by another listed session's job (a script running claude -p or copilot -p) are drawn
  # under that session, after its own subagents. They stay sessions: own row, own subagents. One that runs hangs from the
  # session whose process holds its own; one that has ended keeps its place there, whether its launcher runs or has ended.
  $sessByPid = @{}; $sessById = @{}
  foreach ($r in $rows) {
    if ($r._Parent) { continue }
    if (-not $sessById.ContainsKey($r._SessionId)) { $sessById[$r._SessionId] = $r }
    if (-not $r._Gone) { if ("$($r.PID)" -match '^\d+$') { $sessByPid[[int]$r.PID] = $r }; continue }
    # an ended one's row is drawn again as it is: what an earlier frame's place gave it goes
    $r._Launcher = $r._LaunchedNames = $null
    if ($r._Depth) { $r.NAME = Get-OwnName $r; $r._Depth = 0; $r._Dirty = $true }
  }
  # Every launch seen while ctop runs is remembered (Launched), by session id and apart from the rows: the launcher's
  # Σ keeps what a launched session cost after it ends and after its row goes, and when the launcher itself is
  # resumed under another PID. The cost is the last one a row of the same process showed: what the session costs
  # when you resume it yourself is not the launcher's.
  # session id -> @{ By (the launcher's session id); Pid, Start (its process, and when that began: the run); JobPid, Label (the launcher's job)
  #                  Cost (its own and its agents'; $null: not known, for it has no transcript); Least (it cost that at least) }; Set-LaunchCost writes the last two
  if ($null -eq $script:Launched) { $script:Launched = @{} }
  $launchKids = @{}; $hangsFrom = @{}   # launcher's session id -> the rows drawn under it; a session's id -> its launcher's
  foreach ($r in $rows) {
    if ($r._Parent) { continue }
    $id = [string]$r._SessionId
    if ($r._Gone) {
      if (-not $script:Launched.ContainsKey($id) -and -not $script:LoggedLaunches.ContainsKey($id)) { continue }   # (no call for the rest: a long history is most of the rows)
      $r._LaunchedBy = Find-EndedLaunch $r; if (-not $r._LaunchedBy) { continue }
      $l = $sessById[$r._LaunchedBy.By]
    }
    elseif ($r._LaunchedBy) { $l = $sessByPid[[int]$r._LaunchedBy.SessPid] } else { continue }
    # none under itself: two can have launched each other (one resumed the other)
    $up = if ($l) { [string]$l._SessionId }; while ($up -and $up -ne $id) { $up = $hangsFrom[$up] }
    if (-not $l -or $up) { continue }
    $by = [string]$l._SessionId; $hangsFrom[$id] = $by; if (-not $launchKids.ContainsKey($by)) { $launchKids[$by] = @() }; $launchKids[$by] += $r
    $r._Launcher = ([string]$l.NAME).Trim()
    if ($r._Gone) { continue }
    $was = $script:Launched[$id]; if ($was -and $was.Pid -cne [string]$r.PID) { $was = $null }   # of the same process, what is known of its cost stays
    $script:Launched[$id] = @{ By = $by; Pid = [string]$r.PID; Start = Get-StartKey $r; JobPid = $r._LaunchedBy.JobPid; Label = $r._LaunchedBy.Label; Cost = $was.Cost; Least = [bool]$was.Least }
  }
  foreach ($id in @($launchKids.Keys)) {
    $launchKids[$id] = @($launchKids[$id] | Sort-Object @{ e = { Get-StartKey $_ } }, @{ e = { $_._SessionId } })
    $sessById[$id]._LaunchedNames = @($launchKids[$id] | ForEach-Object { ([string]$_.NAME).Trim() }) -join ', '
  }
  # Live sessions sort on the mode's key. Gone ones always follow them, most recently gone first (ties,
  # which one poll's departures share: session id); in cost / ctx / cache, on the mode's key first, then those. Gone
  # rows get a .NET sort on a string key, the mode's key computed once per row: Sort-Object with script-block
  # keys is most of the sort time with a long history (in cache mode, 52 -> 88 ms a frame at 1,000 gone rows).
  $liveP = [System.Collections.Generic.List[object]]::new(); $goneP = [System.Collections.Generic.List[object]]::new()
  # Keep the newest live copy of each Copilot chat before applying display keys.
  $liveChatIndex = @{}
  foreach ($r in $rows) {
    if ($r._Parent -or $hangsFrom.ContainsKey($r._SessionId)) { continue }
    if ($r._Gone) { $goneP.Add($r); continue }
    if ($r._Copilot) {
      $id = $r._SessionId
      if ($liveChatIndex.ContainsKey($id)) {
        $i = $liveChatIndex[$id]
        if ($r._Copilot.File.LastWriteTimeUtc -gt $liveP[$i]._Copilot.File.LastWriteTimeUtc) { $liveP[$i] = $r }
        continue
      }
      $liveChatIndex[$id] = $liveP.Count
    }
    $liveP.Add($r)
  }
  $parents = @($liveP | Sort-Object @{ e = { & $key $_ } },
                                    @{ e = { Get-StartKey $_ } },
                                    @{ e = { $_._SessionId } })
  if ($goneP.Count) {
    $gone = $goneP.ToArray(); $gk = [string[]]::new($gone.Count)
    $max = [datetime]::MaxValue.Ticks
    $byKey = $mode -in 'cost', 'ctx', 'cache'
    $gks = if ($byKey) { @(& $key $gone) }
    for ($i = 0; $i -lt $gone.Count; $i++) {
      $pre = ''
      if ($byKey) {
        # the mode's key as text that sorts as the number does: the double's bits, the sign bit flipped for
        # 0 and up and every bit for below 0 (+ 0.0 turns -0 into 0, which it equals)
        $b = [BitConverter]::DoubleToInt64Bits([double]$gks[$i] + 0.0)
        $pre = '{0:X16}|' -f $(if ($b -lt 0) { -bnot $b } else { $b -bor [long]::MinValue })
      }
      $gk[$i] = $pre + ('{0:D19}|{1}' -f ($max - ([datetime]$gone[$i]._Gone).ToUniversalTime().Ticks), $gone[$i]._SessionId)
    }
    [Array]::Sort([Array]$gk, [Array]$gone, [Collections.IComparer][StringComparer]::Ordinal)   # in place; see Get-KeptDeparted
    $parents += $gone
  }
  # Σ: own + agents + (recursively) the sessions it launched, running or ended
  $launchedBy = @{}   # launcher's session id -> the ids it launched
  if ($script:Launched.Count) {
    foreach ($r in $rows) {
      if ($r._Parent -or $r._Unread) { continue }
      $x = $script:Launched[[string]$r._SessionId]
      if ($x -and $(if ($r._Gone) { $r._LaunchedBy } else { $x.Pid -ceq [string]$r.PID }) -and $r._Transcript -ne '-') {
        Set-LaunchCost $x ([double]$r._Act.Cost + [double]$r._AgentCost) ($r._NoSave -or $r._AgentsLeft -or (Test-PartCost $r._Act))   # (one that saves no transcript: until its own result says the whole)
      }
    }
    foreach ($id in $script:Launched.Keys) { $by = $script:Launched[$id].By; $launchedBy[$by] = @($launchedBy[$by]) + $id }
  }
  foreach ($r in $rows) {
    if ($r._Parent -or $r._Unread) { continue }
    $own = [double]$r._Act.Cost + [double]$r._AgentCost; $r._LaunchCost = 0.0; $r._LaunchN = $r._LaunchUnk = 0; $r._LaunchMore = ''
    if ($launchedBy.ContainsKey([string]$r._SessionId)) {   # (no call for the rest: a long history is most of the rows)
      # every one it launched, and what those launched in their turn; $seen: two can have launched each other (one resumed the other)
      $seen = @{ [string]$r._SessionId = $true }; $todo = [System.Collections.Generic.Queue[string]]::new(); $todo.Enqueue([string]$r._SessionId)
      while ($todo.Count) {
        foreach ($id in $launchedBy[$todo.Dequeue()]) {
          if (-not $id -or $seen.ContainsKey($id)) { continue }
          $seen[$id] = $true; $todo.Enqueue($id); $x = $script:Launched[$id]
          $r._LaunchN++; $r._LaunchCost += [double]$x.Cost
          if ($null -eq $x.Cost) { $r._LaunchUnk++ }
          if ($null -eq $x.Cost -or $x.Least) { $r._LaunchMore = '+' }
        }
      }
    }
    $r._TreeCost = $own + $r._LaunchCost
  }
  # parent session id -> its agent rows, built once (a lookup per session was O(sessions × rows))
  $kidsOf = @{}
  foreach ($r in $rows) {
    if (-not $r._Parent) { continue }
    $pk = [string]$r._Parent
    if (-not $kidsOf.ContainsKey($pk)) { $kidsOf[$pk] = [System.Collections.Generic.List[object]]::new() }
    $kidsOf[$pk].Add($r)
  }
  $out = [System.Collections.Generic.List[object]]::new(); $done = @{}
  # one session, its subagent tree, then the sessions it launched; $base = how deep the session sits
  function Emit-Group($p, [int]$base, [string]$rootId) {
    if ($done.ContainsKey($p._SessionId)) { return }; $done[$p._SessionId] = $true
    $p._Group = $rootId
    if ($base -gt 0) {
      $p.NAME = ('  ' * $base) + '└ ' + ([string]$p.NAME).Trim()
      $p | Add-Member -NotePropertyName _Depth -NotePropertyValue $base -Force; $p._Dirty = $true
    }
    $out.Add($p)
    # @(if …): an if's output unrolls, so one agent would come back as a bare object, and Windows
    # PowerShell 5.1 gives a PSCustomObject no .Count
    $kids = @(if ($kidsOf.ContainsKey([string]$p._SessionId)) { $kidsOf[[string]$p._SessionId] })
    if ($kids.Count) {
      $place = {   # a subagent row, shifted under a launched session
        param($k)
        $k._Group = $rootId
        if ($base -gt 0) { $k.NAME = ('  ' * $base) + [string]$k.NAME; $k._Depth = [int]$k._Depth + $base }
        $out.Add($k)
      }
      # depth-first: agents spawned by the session, each followed by the agents it spawned, and so on
      $bySpawner = @{}
      foreach ($k in $kids) { $sk = [string]$k._Spawner; if (-not $bySpawner.ContainsKey($sk)) { $bySpawner[$sk] = @() }; $bySpawner[$sk] += $k }
      $stack = New-Object System.Collections.Generic.Stack[object]
      $roots = @($bySpawner[''] | Sort-Object @{ e = { Get-StartKey $_ } }, @{ e = { $_._SessionId } })
      for ($i = $roots.Count - 1; $i -ge 0; $i--) { $stack.Push($roots[$i]) }
      $seen = @{}
      while ($stack.Count -gt 0) {
        $k = $stack.Pop()
        & $place $k; $seen[$k._SessionId] = $true
        $children = @($bySpawner[[string]$k._SessionId] | Sort-Object @{ e = { Get-StartKey $_ } }, @{ e = { $_._SessionId } })
        for ($i = $children.Count - 1; $i -ge 0; $i--) { $stack.Push($children[$i]) }
      }
      # anything whose spawner couldn't be resolved still gets listed
      foreach ($k in @($kids | Where-Object { -not $seen.ContainsKey($_._SessionId) } | Sort-Object @{ e = { Get-StartKey $_ } })) { & $place $k }
    }
    if ($launchKids.ContainsKey($p._SessionId)) {
      foreach ($lk in $launchKids[$p._SessionId]) { Emit-Group $lk ($base + 1) $rootId }
    }
  }
  foreach ($p in $parents) {
    if ($p._Gone -and -not $kidsOf.ContainsKey([string]$p._SessionId) -and -not $launchKids.ContainsKey($p._SessionId)) { $p._Group = $p._SessionId; $out.Add($p); continue }
    Emit-Group $p 0 $p._SessionId
  }
  return $out.ToArray()   # unrolled: the caller wraps it in @()
}

# ---- color -----------------------------------------------------------------------
# ANSI SGR, honored by Windows Terminal / VS Code terminal / PowerShell 7. -NoColor disables.
$script:Color = -not $NoColor
# magenta is 256-color: a terminal's own magenta (35, 95) is nearly unreadable on the selected row's gray
$script:Palette = @{ green = "$([char]27)[32m"; yellow = "$([char]27)[33m"; red = "$([char]27)[31m"
               magenta = "$([char]27)[38;5;177m"; white = "$([char]27)[1;97m"; cyan = "$([char]27)[36m"; dim = "$([char]27)[90m"; bold = "$([char]27)[1m"; off = "$([char]27)[0m"
               bar = "$([char]27)[48;5;236;38;5;248m" }   # the bottom line: its background, and its labels
$script:DarkPalette = $script:Palette
# On a light background: each at least 4.5:1 on white and on the selected row's 254 (computed). The terminal's own
# yellow is 2.6:1 there, and its bright white cannot be seen at all, so a peer ID is bold black.
$script:LightPalette = @{ green = "$([char]27)[38;5;22m"; yellow = "$([char]27)[38;5;94m"; red = "$([char]27)[38;5;124m"
               magenta = "$([char]27)[38;5;91m"; white = "$([char]27)[1;38;5;16m"; cyan = "$([char]27)[38;5;24m"; dim = "$([char]27)[38;5;241m"; bold = "$([char]27)[1m"; off = "$([char]27)[0m"
               bar = "$([char]27)[48;5;252;38;5;239m" }
$script:ThemeNow = 'dark'
function Set-Theme([string]$name) {
  if ($name -notin 'dark', 'light' -or $name -eq $script:ThemeNow) { return }
  $script:ThemeNow = $name
  $script:Palette = if ($name -eq 'light') { $script:LightPalette } else { $script:DarkPalette }
  if (-not $script:BoundParams.ContainsKey('SelectBg')) { $script:SelectBg = if ($name -eq 'light') { '48;5;254' } else { '48;5;238' } }
}
Set-Theme $Theme   # 'auto' changes nothing here: Find-Theme asks, once the window is ctop's
function Paint([string]$text, [string]$color) {
  if (-not $script:Color -or -not $color -or -not $text.Trim()) { return $text }
  $script:Palette[$color] + $text + $script:Palette.off
}
# Whether the last compaction is under 10 minutes old: CMP is purple until then.
function Test-CompactedLately($act) { [bool]($act.LastCompactAt -is [datetime] -and (Get-Elapsed $act.LastCompactAt).TotalMinutes -lt 10) }
# Decide a cell's color from the row. Returns '' for default.
function Cell-Color([string]$col, $r) {
  switch ($col) {
    'STATE'    { if ($r._Gone) { 'dim' }
                 elseif ($r.STATE -eq 'working') {
                   # nothing written for 2 min: if a process has started since the call, the command is executing
                   # (a long foreground run writes nothing until it ends); if not, the call is likely waiting on you
                   if ((Minutes $r.IDLE) -ge 2 -and -not $r._Started) { 'red' } else { 'green' } }
                 elseif ($r.STATE -eq 'thinking') { 'yellow' } elseif ($r.STATE -in 'idle','stopped') { 'dim' }
                 elseif ($r.STATE -eq 'orphaned') { 'yellow' }
                 elseif ($r.STATE -like 'awaiting*' -or $r.STATE -eq 'polling' -or ($r._Job -and $r.STATE -like 'running*')) { 'cyan' }   # running: a background job's row, what its owner awaits
                 elseif ($r.STATE -like 'waiting*' -or $r.STATE -eq 'error') { 'red' } else { '' } }
    'TURN'     { $m = Minutes $r.TURN; if ($m -ge 30) { 'red' } elseif ($m -ge 10) { 'yellow' } else { '' } }
    'IDLE'     { if ($r.STATE -eq 'idle' -and (Minutes $r.IDLE) -ge 30) { 'dim' } else { '' } }
    'MODEL'    { if ($r.MODEL -match $HighlightModel) { 'magenta' } else { '' } }
    'ACTIVITY' { 'spark' }
    'CMP'      { if (-not $r.CMP -or $r._Unread) { '' } elseif (Test-CompactedLately $r._Act) { 'magenta' } else { 'yellow' } }
    'TITLE'    { if ($r.TITLE -eq '(untitled)' -or (Test-SameTitle $r)) { 'dim' } else { '' } }
    'BRANCH'   { if ($r.BRANCH -like 'wt:*') { 'cyan' } else { '' } }
    'KIND'     { if ($r.KIND -like 'subagent*') { 'cyan' } else { '' } }
    'CWD'      { if ($r._LaunchCwd -and -not [string]::Equals($r._LaunchCwd, $r.CWD, [StringComparison]::OrdinalIgnoreCase)) { 'cyan' } else { '' } }
    'COST'     { if ([double]($r._Act.Cost) -ge 100) { 'yellow' } else { '' } }
    'CACHE'    { $c = $r._Cache
                 if (-not $c) { '' }
                 elseif ($c.Kind -eq 'cold') { 'dim' }
                 elseif ($c.Kind -eq 'warm' -and [double]$c.MsLeft -le $(if ($c.Ttl -eq '1h') { 300000 } else { 60000 })) { 'yellow' }
                 else { '' } }
    default    { '' }
  }
}
# An age as Format-Since writes it ("45s", "12m", "6h", "1d1h", "40d") -> minutes, for the color
# thresholds (2 / 10 / 30 min). Days count too: a "1d" read as 0 turned a day-old stall green.
function Minutes([string]$t) {
  if (-not $t) { return 0 }
  $m = 0.0
  if ($t -match '(\d+)d') { $m += 1440 * [int]$Matches[1] }
  if ($t -match '(\d+)h') { $m += 60 * [int]$Matches[1] }
  if ($t -match '(\d+)m') { $m += [int]$Matches[1] }
  if ($t -match '^(\d+)s$') { $m += [int]$Matches[1] / 60 }
  return $m
}
function Paint-Spark([string]$sp) {
  if (-not $script:Color) { return $sp }
  (($sp -replace '(█+)', ($script:Palette.green + '$1' + $script:Palette.off)) -replace '(▒+)', ($script:Palette.yellow + '$1' + $script:Palette.off) -replace '(·+)', ($script:Palette.dim + '$1' + $script:Palette.off)) -replace '(▼)', ($script:Palette.magenta + '$1' + $script:Palette.off) -replace '(▁+)', ($script:Palette.red + '$1' + $script:Palette.off) -replace '(░+)', ($script:Palette.cyan + '$1' + $script:Palette.off)
}

# ---- table renderer with sticky widths -----------------------------------------
# Format-Table -AutoSize re-measures every frame, so columns jitter as values change.
# Instead: bounded columns get a fixed width sized to their longest possible value;
# unbounded ones (NAME, LAST ACTION, CWD) use a high-water mark that only ever grows.
# Priority: lower numbers are hidden first when the window is too narrow. Flex columns
# share the leftover width in proportion to Flex, never below Min. Max caps an Auto column.
$script:Columns = @(
  @{ Name = 'NAME';        Fixed = 0;  Min = 12; Flex = 3; Align = 'L'; Priority = 100 }   # with the [peer ID] (Get-NameTail)
  @{ Name = 'TITLE';       Fixed = 0;  Min = 12; Flex = 3; Align = 'L'; Priority = 95 }   # picker's friendly name
  @{ Name = 'STATE';       Fixed = 8;  Auto = $true; Align = 'L'; Priority = 100 }
  @{ Name = 'CACHE';       Fixed = 5;  Align = 'R'; Priority = 85 }   # prompt cache: minutes left
  @{ Name = 'RECACHE';     Fixed = 7;  Align = 'R'; Priority = 84 }   # what the next turn costs once the cache is cold
  @{ Name = 'TURN';        Fixed = 5;  Align = 'R'; Priority = 90 }   # time on current turn
  @{ Name = 'CTX';         Fixed = 5;  Align = 'R'; Priority = 80 }   # "123K"
  @{ Name = 'CMP';         Fixed = 3;  Align = 'R'; Priority = 79 }   # compactions so far
  @{ Name = 'LAST ACTION'; Fixed = 0;  Min = 16; Flex = 6; Align = 'L'; Priority = 75 }   # the widest share
  @{ Name = 'ACTIVITY';    Fixed = 20; Align = 'L'; Priority = 70 }   # sparkline, 1 col = 2 s
  @{ Name = 'BRANCH';      Fixed = 6;  Auto = $true; Max = 14; Align = 'L'; Priority = 60 }   # longer: on the second line
  @{ Name = 'AGE';         Fixed = 7;  Align = 'R'; Priority = 55 }
  @{ Name = 'CWD';         Fixed = 0;  Min = 14; Flex = 3; Align = 'L'; Priority = 50 }
  @{ Name = 'PID';         Fixed = 6;  Align = 'R'; Priority = 38 }
  @{ Name = 'TURNS';       Fixed = 5;  Align = 'R'; Priority = 35 }
  @{ Name = 'TOOLS';       Fixed = 5;  Align = 'R'; Priority = 30 }
  @{ Name = 'MODEL';       Fixed = 5;  Auto = $true; Align = 'L'; Priority = 78 }   # visible by default: catches an unintended model
  @{ Name = 'VIA';         Fixed = 3;  Auto = $true; Align = 'L'; Priority = 57 }   # what the session runs in: cli, vscode, claude -p, sdk
  @{ Name = 'KIND';        Fixed = 4;  Auto = $true; Align = 'L'; Priority = 20 }
  @{ Name = 'CPU(s)';      Fixed = 7;  Align = 'R'; Priority = 15 }
  @{ Name = 'MEM(MB)';     Fixed = 7;  Align = 'R'; Priority = 10 }
  @{ Name = 'COST';        Fixed = 7;  Align = 'R'; Priority = 65 }   # "$12.34"
  @{ Name = 'RATE';        Fixed = 7;  Align = 'R'; Priority = 45 }   # "$/h"
)
foreach ($c in $script:Columns) { if ($c.Auto) { $c.Floor = $c.Fixed } }
if ($All) { ($script:Columns | Where-Object Name -eq 'STATE').Floor = 12 }   # "waiting: permission prompt"
$script:HighWater = @{}

# Collapse interior whitespace in plain text, keeping leading indentation (subagent depth).
function Clean([string]$text) {
  (Get-PlainSessionText $text) -replace '(?<=\S)\s{2,}', ' '
}

# Exactly $width cells: cut with … when longer, padded when shorter.
function Fit([string]$text, [int]$width, [string]$align) {
  $text = Clean $text
  $w = Get-CellWidth $text
  if ($w -gt $width) { $text = (Limit-Cells $text ([math]::Max(0, $width - 1))) + '…'; $w = Get-CellWidth $text }
  $pad = ' ' * [math]::Max(0, $width - $w)
  if ($align -eq 'R') { $pad + $text } else { $text + $pad }
}

# Allocate widths for a set of columns inside $avail. Returns those there is room for, in declared order, with .Width set, and .X, the
# cell each begins at.
# Auto columns (MODEL, BRANCH, VIA, KIND, STATE) size to their content: grow at once, shrink only 5 minutes after the
# content last needed the width, so the columns do not move back and forth as the longest STATE comes and goes.
$script:AutoWidth = @{}
function Auto-Width([string]$name, [int]$floor, [object[]]$rows, [int]$max = 0) {
  $need = $floor
  $showBadge = $name -eq 'STATE'
  foreach ($r in $rows) {
    $widths = $r._Widths; $l = $null
    if ($null -ne $widths) { $l = $widths[$name] }
    if ($null -eq $l) {
      # Only controls or adjacent whitespace may change in Clean (asked here: a call for each cell costs a frame 15 ms).
      $text = [string]$r.$name
      if ([regex]::IsMatch($text, '\p{Cc}|\s\s')) { $text = Clean $text }
      $l = Get-CellWidth $text; if ($r._Room) { $l = [math]::Max($l, [int]$r._Room[$name]) }
      if ($null -ne $widths) { $widths[$name] = $l }
    }
    if ($showBadge -and ($r._LiveKids -gt 0 -or $r._Focus)) { $l += (Get-StateTail $r).Length }   # rollup badge, VS Code's mark
    if ($l -gt $need) { $need = $l }
  }
  $need = [math]::Max($need, $name.Length); if ($max) { $need = [math]::Min($need, $max) }
  $st = $script:AutoWidth[$name]; $now = [Diagnostics.Stopwatch]::GetTimestamp() / [Diagnostics.Stopwatch]::Frequency   # seconds, whatever the clock is set to
  if (-not $st -or $need -ge $st.Width -or $now - $st.At -ge 300) { $st = @{ Width = $need; At = $now }; $script:AutoWidth[$name] = $st }
  return $st.Width
}

function Layout-Columns([object[]]$candidates, [object[]]$rows, [int]$avail, [string]$sep) {
  $widthsReady = $false
  foreach ($c in $candidates) {
    if (-not $c.Auto -and $c.Fixed -gt 0) { $c.Natural = $c.Fixed; continue }
    if (-not $widthsReady) {
      # Invalidate once before measuring any column, retaining all widths between unchanged frames.
      foreach ($r in $rows) { if ($r._Dirty -or $null -eq $r._Widths) { $r._Widths = @{} } }
      $widthsReady = $true
    }
    if ($c.Auto) { $c.Fixed = Auto-Width $c.Name $c.Floor $rows $c.Max; $c.Natural = $c.Fixed; continue }
    $seen = $c.Min
    foreach ($r in $rows) {
      $l = $r._Widths[$c.Name]
      if ($null -eq $l) {
        $text = Get-ShownText $c.Name $r
        if ([regex]::IsMatch($text, '\p{Cc}|\s\s')) { $text = Clean $text }
        $l = Get-CellWidth $text; if ($r._Room) { $l = [math]::Max($l, [int]$r._Room[$c.Name]) }
        if ($c.Name -eq 'NAME') { $l += (Get-NameTail $r).Length }
        $r._Widths[$c.Name] = $l
      }
      if ($l -gt $seen) { $seen = $l }
    }
    $hw = $script:HighWater[$c.Name]
    if (-not $hw -or $seen -gt $hw) { $script:HighWater[$c.Name] = $seen; $hw = $seen }
    # caps are generous: the allocator only reaches them when the window has room
    $cap = switch ($c.Name) {
      'NAME'  { 32 }
      'TITLE' { 80 }
      'CWD'   { 60 }
      default { if ($script:Compact) { 40 } else { 120 } }
    }
    $c.Natural = [math]::Min($hw, $cap)
  }
  $cols = @($candidates | Sort-Object { -$_.Priority })
  $needNat = { param($cs) ($cs | ForEach-Object Natural | Measure-Object -Sum).Sum + $sep.Length * ($cs.Count - 1) }
  $needMin = { param($cs) ($cs | ForEach-Object { if ($_.Fixed -gt 0) { $_.Fixed } else { $_.Min } } | Measure-Object -Sum).Sum + $sep.Length * ($cs.Count - 1) }
  while ($cols.Count -gt 2 -and (& $needNat $cols) -gt $avail -and $cols[-1].Priority -lt 50) { $cols = @($cols[0..($cols.Count - 2)]) }
  while ($cols.Count -gt 2 -and (& $needMin $cols) -gt $avail) { $cols = @($cols[0..($cols.Count - 2)]) }
  $fixedSum = ($cols | Where-Object { $_.Fixed -gt 0 } | ForEach-Object Fixed | Measure-Object -Sum).Sum
  $left = $avail - $fixedSum - $sep.Length * ($cols.Count - 1)
  $flex = @($cols | Where-Object { $_.Fixed -eq 0 })
  $flexSum = ($flex | ForEach-Object Flex | Measure-Object -Sum).Sum
  foreach ($c in $flex) { $c.Width = [math]::Max($c.Min, [math]::Min($c.Natural, [math]::Floor($left * $c.Flex / [math]::Max(1, $flexSum)))) }
  # raising a column to its minimum can push the total past the budget: take the excess back from
  # whichever flex column has the most room above its minimum, one column-character at a time
  $over = ($flex | ForEach-Object Width | Measure-Object -Sum).Sum - $left
  while ($over -gt 0) {
    $c = $flex | Where-Object { $_.Width -gt $_.Min } | Sort-Object { $_.Width - $_.Min } -Descending | Select-Object -First 1
    if (-not $c) { break }
    $c.Width--; $over--
  }
  $used = ($flex | ForEach-Object Width | Measure-Object -Sum).Sum
  # width a column could not use (its text is shorter than its share) goes to LAST ACTION first
  foreach ($n in 'LAST ACTION','NAME','TITLE','CWD') {
    $c = $flex | Where-Object Name -eq $n
    if ($c -and $left - $used -gt 0 -and $c.Width -lt $c.Natural) { $add = [math]::Min($left - $used, $c.Natural - $c.Width); $c.Width += $add; $used += $add }
  }
  foreach ($c in $cols | Where-Object { $_.Fixed -gt 0 }) { $c.Width = $c.Fixed }
  $x = 0; foreach ($c in $candidates) { if ($c.Name -in $cols.Name) { $c.X = $x; $x += $c.Width + $sep.Length; $c } }
}

# Split a cell into up to $maxLines pieces of $width. Word-wrap on spaces where possible;
# paths wrap from the tail (the identifying part) with the head cut. Last piece gets … if
# anything was left over.
function Wrap-Cell([string]$text, [int]$width, [int]$maxLines, [bool]$isPath) {
  $text = Clean $text
  if ($isPath) { $text = Format-HomePath $text }
  if ((Get-CellWidth $text) -le $width) { return ,@($text) }
  if ($maxLines -le 1) { return ,@((Limit-Cells $text ($width - 1)) + '…') }
  if ($isPath) {
    # keep the tail (it identifies a worktree) in at most $maxLines lines. A wide character that does not
    # fit at a line end leaves that cell empty, so width × lines may not hold: give up a cell and retry.
    $full = $text
    for ($room = $width * $maxLines; $room -ge 1; $room--) {
      $text = if ((Get-CellWidth $full) -gt $room) { '…' + (Last-Cells $full ($room - 1)) } else { $full }
      $parts = @(); $rest = $text
      while ($rest) {
        $head = Limit-Cells $rest $width
        if (-not $head) { $head = [Globalization.StringInfo]::GetNextTextElement($rest, 0) }   # wider than the column
        $parts += $head; $rest = $rest.Substring($head.Length)
      }
      if ($parts.Count -le $maxLines) { break }
    }
    return ,$parts
  }
  $parts = @(); $rest = $text
  while ((Get-CellWidth $rest) -gt $width -and $parts.Count -lt $maxLines - 1) {
    # the most that fits, back to its last space if that keeps at least half the width
    $head = Limit-Cells $rest $width
    if (-not $head) { $head = [Globalization.StringInfo]::GetNextTextElement($rest, 0) }
    $cut = $head.Length
    $sp = $head.LastIndexOf(' ')
    if ($sp -gt 0 -and (Get-CellWidth $head.Substring(0, $sp)) -ge [math]::Floor($width * 0.5)) { $cut = $sp }
    $parts += $rest.Substring(0, $cut).TrimEnd()
    $rest = $rest.Substring($cut).TrimStart()
  }
  if ((Get-CellWidth $rest) -gt $width) { $rest = (Limit-Cells $rest ($width - 1)) + '…' }
  $parts += $rest
  return ,$parts
}

# A session's peer ID: the [9ace4c] Claude Code prints after its name when another session lists its peers (the
# ListAgents tool, whose own word for it is ref). The first 6 hex digits of the SHA-256 of "session:" and the
# session's messagingSocketPath. Claude Code documents no formula: this one was worked out from 2.1.354 on Windows, where it
# gave the ID of each of the 5 sessions listed. '' for a session with no such path: no other session can message it.
function Get-PeerId($src) {
  $path = if ($src) { [string]$src.messagingSocketPath } else { '' }
  if (-not $path) { return '' }
  $b = [Text.Encoding]::UTF8.GetBytes("session:$path")
  $h = Get-BytesHash $b $b.Length
  if (-not $h) { return '' }
  ([BitConverter]::ToString([Convert]::FromBase64String($h), 0, 3) -replace '-').ToLowerInvariant()
}
# The peer ID of a row: a live Claude Code session's. Subagents (reached by their parent alone), jobs, Copilot and
# Cline rows, and gone sessions have none.
function Get-RowPeerId($r) {
  if ($r._Gone -or $r._Parent -or $r._Job -or [string]$r._Agent) { return '' }
  Get-PeerId $r._Src
}
# The peer ID as drawn after its session's NAME, never cut off: "  [9ace4c]".
function Get-NameTail($r) { $id = Get-RowPeerId $r; if ($id) { "  [$id]" } else { '' } }
# TITLE repeats NAME for most sessions now that a session's name follows its title: say so, dimmed, rather than
# repeat it or leave a blank that reads as missing.
function Test-SameTitle($r) {
  $t = Clean ([string]$r.TITLE)
  $t -and -not $r._Parent -and [string]::Equals($t, (Clean (Get-OwnName $r)), [StringComparison]::Ordinal)
}
# NAME on a row drawn under another starts with an indent and a tree glyph: that indent ($null on any other row, where a glyph
# is the name's own), and the name itself.
function Get-NameParts($r) {
  $n = Get-PlainSessionText ([string]$r.NAME)
  if (($r._Parent -or $r._Depth) -and $n -match '^(\s*)[└├] (.*)$') { @{ Indent = $Matches[1]; Own = $Matches[2] } } else { @{ Indent = $null; Own = $n } }
}
function Get-OwnName($r) { (Get-NameParts $r).Own }
# NAME and TITLE merge into one cell, as a spreadsheet merges cells, while TITLE only repeats NAME; they split
# again when the two differ. Only when TITLE is drawn right after NAME, and the name needs the room. A title not read yet
# counts as one that repeats it, or the name would move as the title comes: 143 of 154 did in one closed-sessions log. None of
# 648 repeated a name that Claude Code makes up while a session has no title, of its folder's and two hex digits.
# Where NAME is in $cols (the columns drawn) when they merge on this row, else -1.
function Find-MergedName([object[]]$cols, $r) {
  $ni = -1; for ($k = 0; $k -lt $cols.Count; $k++) { if ($cols[$k].Name -eq 'NAME') { $ni = $k } }
  if ($ni -ge 0 -and $ni + 1 -lt $cols.Count -and $cols[$ni + 1].Name -eq 'TITLE' -and ((Test-SameTitle $r) -or ($r._Unread -and $r.TITLE -ceq '…' -and $r.NAME -cnotmatch '-[0-9a-f]{2}$')) -and
    (Get-CellWidth (Clean ([string]$r.NAME))) + (Get-NameTail $r).Length -gt $cols[$ni].Width) { $ni } else { -1 }
}
# Whether a session's cost has more to it than its own: its agents', read or not yet, or that of sessions it launched, known or not.
function Test-TreeCost($r) { -not $r._Parent -and ($r._LaunchN -or $r._AgentsLeft -or [double]$r._TreeCost -ge [double]$r._Act.Cost + 0.005) }
# + after a tree's cost that is a least amount: a launched session in it has a cost that is not whole, or not known.
function Get-TreeMore($r) { if ($r._NoSave -or $r._LaunchMore) { '+' } else { '' } }
function Get-ShownText([string]$col, $r) {
  if ($col -eq 'TITLE' -and (Test-SameTitle $r)) { return '= NAME' }
  if ($col -eq 'COST' -and ([string]$r.COST).Length -gt 7) { return Format-Dollars $r._Act.Cost '$' $(if ($r.COST.EndsWith('+')) { '+' }) }   # hover and peek show its cents
  [string]$r.$col
}
# The name's lines with its [peer ID] two spaces after the last one; the name gives way, never the ID. When the ID
# does not fit beside the last line, the name's last word goes down with it if the row has a line left and the two
# fit there; otherwise the name is cut to keep the ID beside it, never on a line of its own (the owner: the ID
# matters more than the name, which hover and peek show whole). $cont starts a new line (a child row's rail).
function Add-NameTail([string[]]$pieces, [string]$tail, [int]$width, [int]$maxLines, [string]$cont) {
  $last = $pieces[-1]
  if ((Get-CellWidth $last) + $tail.Length -le $width) { $pieces[-1] = $last + $tail; return ,$pieces }
  $sp = $last.TrimEnd().LastIndexOf(' ')
  $word = if ($sp -gt 0) { $last.TrimEnd().Substring($sp + 1) } else { '' }
  $head = if ($sp -gt 0) { $last.Substring(0, $sp).TrimEnd() } else { '' }
  if ($pieces.Count -lt $maxLines -and $word -and ($head -replace '^[\s└├│]+', '') -and
      (Get-CellWidth ($cont + $word)) + $tail.Length -le $width) {
    $pieces[-1] = $head; $pieces += $cont + $word + $tail
  } else {
    # cut with an ellipsis; where that leaves no letter of the name, a letter without one rather than none
    $room = $width - $tail.Length; $id = $tail.TrimStart()
    $cut = Limit-Cells $last ($room - 1)
    $bare = Limit-Cells $last $room
    $rail = Last-Cells ([regex]::Match($last, '^[\s└├│]*').Value) ($width - $id.Length)   # where no letter fits, a child still hangs from its rail
    $pieces[-1] = if ($cut -replace '[\s└├│]', '') { $cut + '…' + $tail }
                  elseif ($bare -replace '[\s└├│]', '') { $bare + $tail } else { $rail + $id }
  }
  ,$pieces
}
# What a session's STATE cell shows after its state, added when drawn and never part of STATE itself: the +N
# badge (live subagents, while s hides their rows), and VS Code's mark (_Focus): ◆ while the VS Code window used last
# shows the session (where f goes), ◇ while another window does.
function Get-StateTail($r) { $(if ($r._LiveKids -gt 0) { " +$($r._LiveKids)" }) + $(if ($r._Focus) { " $($r._Focus)" }) }
function Format-Row([object[]]$cols, $r, [string]$sep, [int]$maxLines) {
  $cells = @{}; $height = 1
  $tail = Get-NameTail $r; $tailAt = -1
  $ni = Find-MergedName $cols $r; $merge = $ni -ge 0
  $nameW = if ($merge) { $cols[$ni].Width + $sep.Length + $cols[$ni + 1].Width } else { 0 }
  foreach ($c in $cols) {
    if ($merge -and $c.Name -eq 'TITLE') { $cells['TITLE'] = @(); continue }
    $cw = if ($merge -and $c.Name -eq 'NAME') { $nameW } else { $c.Width }
    $v = Get-ShownText $c.Name $r
    $cont = ''
    if ($c.Name -eq 'NAME' -and $null -ne ($name = Get-NameParts $r).Indent) {
      # a child: wrap the name inside its indent, and carry the tree rail down continuation lines
      # deeper than the column has room for: indented less, so 4 cells of the name are left
      $lead = $name.Indent.Substring(0, [math]::Min($name.Indent.Length, [math]::Max(0, $cw - 6)))
      $glyph = if ($r._TreeLast) { '└ ' } else { '├ ' }
      $cont  = if ($r._TreeLast) { '  ' } else { '│ ' }
      $inner = [math]::Max(4, $cw - $lead.Length - 2)
      $wrapped = Wrap-Cell $name.Own $inner $maxLines $false   # already an array (Wrap-Cell returns ,$parts)
      $pieces = @(for ($k = 0; $k -lt $wrapped.Count; $k++) { $lead + $(if ($k -eq 0) { $glyph } else { $cont }) + $wrapped[$k] })
      $cont = $lead + $cont
    }
    elseif ($c.Name -eq 'COST' -and $maxLines -gt 1 -and (Test-TreeCost $r)) {
      $sig = if ($r._AgentsLeft) { 'Σ…' } else { Format-Dollars $r._TreeCost 'Σ$' (Get-TreeMore $r) $c.Width }
      $pieces = @(((Fit $v $c.Width $c.Align)).TrimEnd(), ((Fit $sig $c.Width $c.Align)).TrimEnd())
    }
    elseif ($c.Name -eq 'CTX' -and $maxLines -gt 1 -and (Test-Ceiling $r)) {
      # its line is there before the point is known (not read yet, or no reply yet), or the row would grow as it comes
      $ceil = Get-RowCeiling $r
      $pieces = @(((Fit $v $c.Width $c.Align)).TrimEnd(), $(if ($ceil.Tokens) { ((Fit (Format-Ceiling $ceil.Tokens) $c.Width $c.Align)).TrimEnd() } else { '' }))
    }
    elseif ($c.Name -eq 'ACTIVITY' -and $v -match '^[█▒·▁░▼ ]+\z') {
      # samples, not text: each blank is a 2 s sample, so none is collapsed (Fit's Clean would), and a history
      # shorter than the column (a row newer than ctop's run) is drawn flush right, newest sample at the right
      # edge as on a full one. Drawn from the left it grew rightward while the full ones moved left.
      $pieces = ,@($v.Substring([math]::Max(0, $v.Length - $c.Width)).PadLeft($c.Width))
    }
    elseif ($c.Name -eq 'BRANCH') {
      # a longer name continues on the next line; past the row's lines, or in one line, it keeps its end
      # (a branch's last part names it, as a path's tail does)
      $t = Clean $v
      $pieces = if ($maxLines -gt 1) { Wrap-Cell $t $c.Width $maxLines $true }
                elseif ((Get-CellWidth $t) -gt $c.Width) { ,@([string][char]0x2026 + (Last-Cells $t ($c.Width - 1))) }
                else { ,@($t) }
    }
    elseif ($c.Name -eq 'STATE' -and ($r._LiveKids -gt 0 -or $r._Focus)) {
      $pieces = ,@(((Fit "$v$(Get-StateTail $r)" $c.Width $c.Align)).TrimEnd())
    }
    else {
      $pieces = if ($c.Fixed -eq 0) { Wrap-Cell $v $cw $maxLines ($c.Name -eq 'CWD') } else { ,@((Fit $v $c.Width $c.Align).TrimEnd()) }
    }
    if ($c.Name -eq 'NAME' -and $tail) {
      $pieces = Add-NameTail ([string[]]$pieces) $tail $cw $maxLines $cont
      $tailAt = $pieces.Count - 1
    }
    $cells[$c.Name] = $pieces
    if ($pieces.Count -gt $height) { $height = $pieces.Count }
  }
  $lines = @()
  for ($i = 0; $i -lt $height; $i++) {
    $lines += ($cols | ForEach-Object {
      if ($merge -and $_.Name -eq 'TITLE') { return }   # drawn inside NAME's merged cell
      $w = if ($merge -and $_.Name -eq 'NAME') { $nameW } else { $_.Width }
      $piece = if ($i -lt $cells[$_.Name].Count) { $cells[$_.Name][$i] } else { '' }
      $gap = ' ' * [math]::Max(0, $w - (Get-CellWidth $piece))   # in cells: a CJK name takes two per character
      $padded = if ($_.Align -eq 'R') { $gap + $piece } else { $piece + $gap }
      $color = Cell-Color $_.Name $r
      if ($_.Name -eq 'STATE' -and ($r._LiveKids -gt 0 -or $r._Focus) -and $i -eq 0) {
        # rollup badge: the session's own state in its usual color, then +N live subagents in green, then ◆ or ◇
        $own = Get-PlainSessionText $r.STATE; $badge = if ($r._LiveKids -gt 0) { " +$($r._LiveKids)" } else { '' }
        $mark = if ($r._Focus) { " $($r._Focus)" } else { '' }
        $used = (Get-CellWidth $own) + $badge.Length + $mark.Length   # cells: a state can carry wide text
        if ($used -le $_.Width) {
          (Paint $own $color) + (Paint $badge 'green') + $mark + (' ' * ($_.Width - $used))
        } else { Paint $padded $color }
      }
      elseif ($_.Name -eq 'NAME' -and $i -eq $tailAt) {
        # the [peer ID] in bright white, which nothing else in the table is; what precedes it in the name's own color
        $t = if ($piece.EndsWith($tail)) { $tail } else { $tail.TrimStart() }
        (Paint $piece.Substring(0, $piece.Length - $t.Length) $color) + (Paint $t 'white') + $gap
      }
      elseif ($color -eq 'spark') { Paint-Spark $padded } else { Paint $padded $color }
    }) -join $sep
  }
  return ,$lines
}

# Formatting a row (wrap, pad, color every cell) is the costliest part of a frame, and most rows
# don't change between ticks (a stopped subagent's cells, even its all-dots sparkline, stay put).
# So each row's formatted lines are reused while everything they depend on is unchanged: the
# visible values, the column layout, and the hidden facts that steer colors.
# Keys compare exactly (ordinal): a key is the row's text, and a rename that changes only letter case must redraw.
function New-RowCache { [hashtable]::new([StringComparer]::Ordinal) }
$script:RowCache = New-RowCache
function Row-Key([object[]]$cols, $r, [string]$sig) {
  $sb = [Text.StringBuilder]::new($sig)
  $ctx = $false
  foreach ($c in $cols) { [void]$sb.Append([char]31).Append([string]$r.($c.Name)); if ($c.Name -eq 'CTX') { $ctx = $true } }
  if ($ctx) { $ceil = Get-RowCeiling $r; if ($ceil) { [void]$sb.Append([char]31).Append($ceil.Tokens) } }   # CTX's second line
  # with MODEL, the ids CACHE's cold cost is priced by (Get-PriceModel): two ids of one MODEL can be priced apart.
  # The tree's cost as it is: its cell can be in whole dollars, which round apart where the cents round together.
  [void]$sb.Append([char]30).Append("$([bool]$r._Gone)|$(if ($r._Cache) { "$($r._Cache.Ttl)/$($r._Cache.RecacheTokens)" })|$($r._Act.Model)|$($r._Act.CacheModel)|$($r._Act.CacheSpeed)|$($r._Act.CacheFactor)|$($r._Act.ModelId)|$((Minutes $r.IDLE) -ge 2)|$($r._LaunchCwd)|$(Test-CompactedLately $r._Act)|$($r._Started)|$($r._LiveKids)|$($r._Focus)|$(Get-NameTail $r)|$($r._TreeLast)|$($r._Depth)|$($r._Done)|$($r._Orphaned)|$($r._Parent -ne $null)|$($r._TreeCost)$(Get-TreeMore $r)$([bool]$r._LaunchN)$([bool]$r._AgentsLeft)")
  return $sb.ToString()
}
function Get-RowLines([object[]]$cols, $r, [string]$sep, [int]$maxLines, [string]$sig) {
  $k = Row-Key $cols $r $sig
  $hit = $script:RowCache[$k]
  if ($hit) { return ,$hit }
  if ($script:RowCache.Count -gt 4000) { $script:RowCache.Clear() }   # bound memory over long runs
  $lines = Format-Row $cols $r $sep $maxLines
  $script:RowCache[$k] = $lines
  return ,$lines
}

function Style-Line([string]$text, $r, [string]$selectedId, [bool]$dim) {
  if ($selectedId -and $r._SessionId -eq $selectedId) { return @{ Text = $text; Select = $true } }
  if ($dim -or $r._Gone -or ($r._Done -and -not $r._Orphaned -and $r.STATE -ne 'error')) { return @{ Text = $text; Fg = 'DarkGray' } }
  return $text
}

$script:Layouts = @('wrap', 'truncate')
$script:LayoutMode = [array]::IndexOf($script:Layouts, $Layout.ToLowerInvariant())

# The table, no row of more lines than the $room there is for them, so that a row can always show whole: Head, its two lines, and Body, the
# rows'; RowOf, the row each of Body's lines belongs to (-1: none); Selected, the first and the last line of the selected row in Body; Cols,
# the columns drawn (Layout-Columns), and Hidden, how many there was no room for.
function Render-Table([object[]]$rows, [string]$selectedId, [int]$room) {
  $sep = '  '
  $avail = (Get-WindowWidth) - 2
  if ($MaxWidth -gt 0) { $avail = [math]::Min($avail, $MaxWidth) }
  $cands = @($script:Columns)
  if ($script:Compact) { $cands = @($cands | Where-Object { $_.Priority -ge 60 }) }
  $maxLines = if ($script:Layouts[$script:LayoutMode] -eq 'wrap') { [math]::Max(1, [math]::Min($WrapLines, $room)) } else { 1 }
  $cols = @(Layout-Columns $cands $rows $avail $sep)
  $head = @((($cols | ForEach-Object { Fit $_.Name $_.Width $_.Align }) -join $sep), (($cols | ForEach-Object { '-' * $_.Width }) -join $sep))
  # tree shape: a child is the last at its level if no later sibling (same session, same depth)
  # appears before the group ends or climbs back above its depth
  for ($i = 0; $i -lt $rows.Count; $i++) {
    $r = $rows[$i]
    if (-not $r._Parent -and -not $r._Depth) { continue }   # top-level session
    $last = $true
    for ($j = $i + 1; $j -lt $rows.Count; $j++) {
      $n = $rows[$j]
      if ($n._Group -ne $r._Group) { break }
      if ([int]$n._Depth -lt [int]$r._Depth) { break }
      if ([int]$n._Depth -eq [int]$r._Depth) { $last = $false; break }
    }
    $r._TreeLast = $last
  }
  # a faint rule between sessions: always where a row has two lines, or the table would change its look, and every session
  # its place, as the first subagent is listed (as ctop starts, say). Where a row is one line, only while child rows are listed
  $ruled = $maxLines -gt 1 -or @($rows | Where-Object { $_._Parent -or $_._Depth }).Count -gt 0
  $ruleW = ($cols | ForEach-Object Width | Measure-Object -Sum).Sum + $sep.Length * ($cols.Count - 1)
  $first = $true
  $sig = ((@(foreach ($c in $cols) { "$($c.Name)=$($c.Width)" })) -join ',') + "|$maxLines|$($script:Color)|$($script:ThemeNow)"
  # a changed settings file or variable can move every row's ceiling (CTX's second line): redraw them all
  if ($maxLines -gt 1 -and @($cols | Where-Object Name -eq 'CTX').Count) { $sig += "|$(Sync-SettingsFiles)|$(Get-CompactVars)" }
  $body = [System.Collections.Generic.List[object]]::new(); $rowOf = [System.Collections.Generic.List[int]]::new()   # Lists: += on an array copies it every time
  $selected = $null; $ord = 0
  foreach ($r in $rows) {
    if ($ruled -and -not $r._Parent -and -not $r._Depth -and -not $first) { $body.Add(@{ Text = ('╌' * $ruleW); Fg = 'DarkGray' }); $rowOf.Add(-1) }
    $first = $false
    $start = $body.Count
    # an unchanged row (a gone row off screen, say) reuses its lines without even building its cache key
    if ($r._Dirty -or $r._LinesSig -ne $sig -or $null -eq $r._Lines) {
      $r._Lines = Get-RowLines $cols $r $sep $maxLines $sig; $r._LinesSig = $sig; $r._Dirty = $false
    }
    foreach ($line in $r._Lines) { $body.Add($line); $rowOf.Add($ord) }   # styled by the main loop, on screen only
    if ($selectedId -and $r._SessionId -eq $selectedId) { $selected = @($start, ($body.Count - 1)) }
    $ord++
  }
  return @{ Head = $head; Body = $body; RowOf = $rowOf; Selected = $selected; Cols = $cols; Hidden = $cands.Count - $cols.Count }
}

# ---- peek view ------------------------------------------------------------------
# Full values for one session. A long text, a reply or a command line, in at most 12 lines (Wrap-Line); $mark is before it, and $rail
# before each line it goes on in.
function Peek-Block([string]$label, [string]$text, [string]$mark = '', [string]$rail = '') {
  @{ Text = '  ' + $label.PadRight(13) + $mark + (Clean $text); Rail = $rail; Max = 12 }
}
# How long a job, or the call that is running, has run, and what it does right now. Before the command in peek, so
# it is never the part cut off.
function Format-JobStatus($jb) {
  $bits = @(); if ($jb.Via) { $bits += "via $($jb.Via)" }; if ($jb.Now) { $bits += "now in $($jb.Now)" }
  if ($null -ne $jb.Cpu) { $bits += "cpu $([math]::Round($jb.Cpu))%" }
  $bits += "pid $($jb.Pid)"
  return "running $(Get-Since $jb.Since) ($($bits -join ', '))"
}
# Background jobs in peek, with the table's tree lines; one alone is drawn the same way, so its text stays in place
# when the others end.
function Get-JobLines([object[]]$jobs) {
  $out = @(); $label = 'JOBS'
  for ($i = 0; $i -lt $jobs.Count; $i++) {
    $last = $i -eq $jobs.Count - 1
    $out += Peek-Block $label "$(Format-JobStatus $jobs[$i]) $($jobs[$i].Label)" $(if ($last) { '└ ' } else { '├ ' }) $(if ($last) { '  ' } else { '│ ' })
    $label = ''
  }
  return ,$out
}
# A question the session is waiting on you to answer (AskUserQuestion): each question with its header and
# choices. Answer it in that session; ctop only shows it.
function Get-QuestionLines([object[]]$qs) {
  if (-not $qs -or -not $qs.Count) { return }   # nothing: no line in peek
  $out = @()
  for ($i = 0; $i -lt $qs.Count; $i++) {
    $q = $qs[$i]
    $label = if ($i -eq 0) { 'QUESTION' } else { '' }
    $out += Peek-Block $label $(if ($q.Header) { "[$($q.Header)] $($q.Text)" } else { $q.Text })
    $n = 0
    foreach ($op in @($q.Options)) { $n++; $out += Peek-Block '' "  $n. $op" }
    if ($q.Multi) { $out += Peek-Block '' '  (choose any)' }
  }
  $out += Peek-Block '' 'waiting for your answer in that session (ctop only shows it)'
  return ,$out
}
# A job row's peek: the job itself, with the command whole and as written (Get-JobCommand), and its owner as the frame lists it ($owner: the row the job is drawn under; $null when not listed).
function Build-JobPeek([object]$r, [object]$owner) {
  $jb = $r._JobRec
  $kind = (Get-OwnName $r).Trim()
  $bits = @("PID          $(Get-PlainSessionText $r.PID)")
  if ($jb.Now) { $bits += "now in $(Get-PlainSessionText $jb.Now)" }
  if ($null -ne $jb.Cpu) { $bits += "cpu $([math]::Round([double]$jb.Cpu))%" }
  if ($jb.Via) { $bits += "via $(Get-PlainSessionText $jb.Via)" }
  $ownerLine = if ($owner) {
    "  OWNER        $((Get-OwnName $owner).Trim())   ($(if ($owner._Parent) { 'subagent' } else { 'session' }), $(Get-PlainSessionText $owner.STATE))"
  } else { '  OWNER        not listed' }
  $rest = @(
    "  STATE        $(Paint (Get-PlainSessionText $r.STATE) (Cell-Color 'STATE' $r))",
    ('  ' + ($bits -join '      ')),
    "  STARTED      $(if ($jb.Since) { ([datetime]$jb.Since).ToString('yyyy-MM-dd HH:mm:ss') } else { '-' })   (age $(Get-PlainSessionText $r.AGE))",
    $ownerLine,
    "  KEYS         d copies the job's PID; p, t, y and n copy its owner's"
  )
  if ($jb.Full) { $cmd = [string]$jb.Full; $note = $null }
  else { $cmd = [string]$jb.Label; $note = $(if ($jb.Via -eq 'PowerShell tool') { "               (the PowerShell tool's script can't be read from outside: this is the program it runs)" }) }
  $head = @(@{ Text = "  ctop — job: $kind   (live)"; Inverse = $true }, '')
  # as written: its own lines, and every space (Split-Written)
  $label = 'COMMAND'
  $block = @(foreach ($ln in ($cmd -split '\r?\n')) { @{ Text = '  ' + $label.PadRight(13) + (Get-PlainSessionText $ln); Written = $true }; $label = '' })   # a tab shows as one space: a terminal page has no tab
  return ,@($head + $rest + $block + @($note | Where-Object { $_ }))   # the command last: it can be long, and the rest stays in view
}
# How many compactions, and the last one: when, which kind (Set-CompactKind), its size before and after, and for
# one made while you were away, why. For peek and CMP's hover box.
function Format-Compactions($act) {
  $k = { param($n) "$([math]::Round([double]$n / 1000))K" }
  $size = if (-not $act.LastCompactPreTokens) { '' } elseif ($act.LastCompactLeft) { "$(& $k $act.LastCompactPreTokens) → $(& $k $act.LastCompactLeft) tokens" } else { "$(& $k $act.LastCompactPreTokens) tokens" }
  $idle = Format-Since ([timespan]::FromMinutes([double]$act.LastCompactIdle))
  $kind = switch ($act.LastCompactKind) { 'away' { 'while you were away' } 'break' { "after a break of $idle" } 'full' { 'full' } 'manual' { 'by /compact' } default { '' } }
  $t = "$(Get-PlainSessionText $act.Compacts), $(if ([int]$act.Compacts -gt 1) { 'the last ' })$(if ($act.LastCompactAt) { "$(Get-Since $act.LastCompactAt) ago" } else { 'at an unknown time' })"
  if ($kind) { $t += ", $kind" }
  if ($size) { $t += $(if ($kind) { ": $size" } else { " at $size" }) }
  if ($act.LastCompactKind -eq 'away') {
    $t += ". Claude Code wrote the summary $idle after the last request, $(if ([double]$act.LastCompactIdle -lt 60) { 'before the prompt cache expired, ' })so that coming back costs less"
  }
  return $t
}
# What VS Code's mark on a row means, for peek and STATE's hover box.
function Get-FocusWords([string]$mark) { if ($mark -eq [string][char]0x25C6) { 'the window you used last' } else { 'a window, not the one you used last' } }
function Build-Peek([object]$r, [object]$owner = $null) {
  if ($r._Job) { return ,(Build-JobPeek $r $owner) }
  foreach ($feed in (Get-Feeds)) {
    if ($feed.Agent -eq $r._Agent) { return ,(& $feed.Peek $r) }
  }
  $name = (Get-PlainSessionText $r.NAME).Trim(); $cwd = Get-PlainSessionText $r.CWD; $launchCwd = Get-PlainSessionText $r._LaunchCwd
  $spawner = if ($r._Parent -and $r._Spawner) { (Split-Path (Get-PlainSessionText $r._Spawner) -Leaf) -replace '^agent-|\.jsonl$', '' }
  $running = @($r._Running | Where-Object { $_ })   # goes on LAST ACTION (the newest, of several), not under JOBS
  $jobs = @($r._Jobs | Where-Object { $_ -and $_.Pid -notin @($running | ForEach-Object { $_.Job.Pid }) })
  $lines = @(
    @{ Text = "  ctop — $name   (live)"; Inverse = $true },   # keeps the └: says "subagent" at a glance
    '',
    "  NAME         $name",
    $(if ($peer = Get-RowPeerId $r) { "  PEER ID      $(Paint $peer 'white')      what other Claude sessions see after its name when they list their peers" } else { $null }),
    $(if ($r.TITLE) { Peek-Block 'TITLE' $r.TITLE } else { $null }),
    $(if ($r._Gone) { Format-GoneNote -Ago (Get-Since $r._Gone) -Cleared ([bool]$r._Cleared) -Successor (Get-PlainSessionText $r._Successor) -HasTranscript ($r._Transcript -and $r._Transcript -ne '-') } else { $null }),
    "  KIND         $(Get-PlainSessionText $r.KIND)",
    $(if ($r.VIA -and $r.VIA -ne '-') { "  VIA          $(Get-PlainSessionText $r.VIA)" } else { $null }),
    "  STATE        $(Paint (Get-PlainSessionText $r.STATE) (Cell-Color 'STATE' $r))$(if ($r._SupStatus) { "      supervisor says: $(Get-PlainSessionText $r._SupStatus)" })",
    $(if ($r._Focus) { "  VS CODE      $($r._Focus) open in $(Get-FocusWords $r._Focus)" } else { $null }),
    $(if ($r.STATE -eq 'polling') { "  POLLING      a wait loop: idle until something external changes (a file, a log marker, another process)" } else { $null }),
    $(if ($jobs.Count) { Get-JobLines $jobs } else { $null }),
    $(if (@($r._Hooks | Where-Object { $_ }).Count) { @(@($r._Hooks | Where-Object { $_ }) | ForEach-Object { Peek-Block 'HOOK' "running $(Get-Since $_.Since)   (pid $($_.Pid); a hook, not work the session is waiting on)   $($_.Label)" }) } else { $null }),
    $(if ($r._KidJobs) { "  AGENT JOBS   $(Get-PlainSessionText $r._KidJobs) running under its subagents (peek them to see)" } else { $null }),
    $(if ($r._Helpers) { "  HELPERS      $(Get-PlainSessionText $r._Helpers) long-lived child process(es) not counted as jobs (MCP / language servers / console hosts)" } else { $null }),
    $(if ($r._Act.Synthetic) { "  SYSTEM MSG   the newest message was written by Claude Code itself (model <synthetic>, no API call," } else { $null }),
    $(if ($r._Act.Synthetic) { "               no tokens): typically a usage limit or an API error. Its text is under LAST ACTION." } else { $null }),
    $(if ($r._Parent) { "  PID          runs inside its session's claude process (pid $(Get-PlainSessionText $r._SessPid))" } else { "  PID          $(Get-PlainSessionText $r.PID)      CPU $(Get-PlainSessionText $r.'CPU(s)')s      MEM $(Get-PlainSessionText $r.'MEM(MB)') MB" }),
    "  STARTED      $(if ($r._StartedAt) { $r._StartedAt.ToString('yyyy-MM-dd HH:mm:ss') } else { '-' })   (age $(Get-PlainSessionText $r.AGE))",
    $(Get-PeekTimeLines $r),
    "  CACHE        $(Paint (Get-PlainSessionText (Format-CachePeek $r._Cache (Get-PriceModel $r._Act))) (Cell-Color 'CACHE' $r))",
    $(Peek-Block 'TOOLS' "$($r.TOOLS) calls$(if ($r._Act.ToolMix) { ':  ' + $r._Act.ToolMix })"),
    "  CTX          $(Get-PlainSessionText $r.CTX) tokens in context      MODEL $(Paint (Get-PlainSessionText $r.MODEL) (Cell-Color 'MODEL' $r))      BRANCH $(Get-PlainSessionText $r.BRANCH)",
    $(Get-PeekThinkingLine $r._Act),
    $(Peek-Block 'COMPACTIONS' $(if ($r._Act.Compacts) { "$(Format-Compactions $r._Act). The context now holds a summary, not the full history" } else { 'none' })),
    $(if ($r._NoSave -and ($r._Transcript -eq '-' -or -not $r._Act.OutTok)) { Peek-Block 'COST' $(if ($r._Parent) { 'not known: it is in its run''s' } elseif ($r._Transcript -ne '-') { 'not known yet' } else { 'not known while it runs: its output gives it as it ends, if that is json or stream-json' }) }
      else { "  COST         $(Get-PlainSessionText $r.COST) at list price$(if ($r.RATE -and $r.RATE -ne '-') { "   ($(Get-PlainSessionText $r.RATE)/h)" })     tokens: in $(Get-PlainSessionText $r._Act.InTok)  out $(Get-PlainSessionText $r._Act.OutTok)$(if ($r._NoSave) { '+' })  cache read $(Get-PlainSessionText $r._Act.CacheR)  cache write $(Get-PlainSessionText $r._Act.CacheW)" }),
    $(Get-PeekCacheUseLine $r._Act),
    "  PRICES       $(Get-PlainSessionText $script:PriceFrom)",
    $(Get-PeekActivityLine $r '█ working', '▒ thinking', '· idle', '▁ waiting on you', '▼ compaction'),
    $(if ($r._Desc) { "  TASK         $(Get-PlainSessionText $r._Desc)" } else { $null }),
    $(if ($r._Orphaned) { "  ORPHANED     it finished after its spawner had already stopped: its result reached no reader." } else { $null }),
    $(if ($r._Orphaned -and $r._Spawner) { "               to have it read, resume the spawner (peek it for the command) or the session" } else { $null }),
    $(if ($r._Shape) { "  SHAPE        $(Get-PlainSessionText $r._Shape)" + $(if ($r._Shape -eq 'background') { '   (its spawner keeps working while this runs)' } else { '   (its spawner is blocked until this returns)' }) } else { $null }),
    $(Peek-Block 'LAST ACTION' $(if ($running.Count) { "$(Format-JobStatus $running[0].Job) $($running[0].Text)" } elseif ($r._Act.LastFull) { $r._Act.LastFull } else { $r.'LAST ACTION' })),
    $(Get-QuestionLines @($r._Act.Questions)),
    "  CWD          $cwd",
    $(if ($r._Git.Worktree) { "  WORKTREE     yes — branch $(Get-PlainSessionText $r._Git.Branch)$(if ($r._Git.Main) { "; main repo $(Get-PlainSessionText $r._Git.Main)" })" } else { $null }),
    $(if ($launchCwd -and -not [string]::Equals($launchCwd, $cwd, [StringComparison]::OrdinalIgnoreCase)) { "  LAUNCHED IN  $launchCwd   (session has since moved)" } else { $null }),
    $(if ($r._Parent) { "  PARENT       session $(Get-PlainSessionText $r._Parent)" + $(if ($r._Depth) { "   depth $(Get-PlainSessionText $r._Depth)" }) + $(if ($r._Spawner) { "   spawned by agent " + $spawner.Substring(0, [math]::Min(8, $spawner.Length)) } else { '   spawned by the session' }) } else { "  SESSION ID   $(Get-PlainSessionText $r._SessionId)" }),
    $(if ($r._AgentsLeft) { Peek-Block 'TREE COST' "not read yet: $($r._AgentsLeft) of its $($r._AgentN) subagent$(if ($r._AgentN -ne 1) { 's' }) $(if ($r._AgentsLeft -eq 1) { 'is' } else { 'are' }) still to come" } elseif (Test-TreeCost $r) {
        Peek-Block 'TREE COST' (('${0:N2}' -f [double]$r._TreeCost) + (Get-TreeMore $r) + " at list price: this session " + ('${0:N2}' -f [double]$r._Act.Cost) + $(if ($r._NoSave) { '+' }) +
        " · $(Get-PlainSessionText $r._AgentN) subagent$(if ($r._AgentN -ne 1) { 's' }) " + ('${0:N2}' -f [double]$r._AgentCost) +
        $(if ($r._LaunchN) {
            " · $(Get-PlainSessionText $r._LaunchN) launched session$(if ($r._LaunchN -ne 1) { 's' })" +
            $(if ($r._LaunchUnk -eq $r._LaunchN) { ', cost not known' }
              else { ' ${0:N2}{2} (with their agents; ended ones count too{1})' -f [double]$r._LaunchCost, $(if ($r._LaunchUnk) { "; the cost of $($r._LaunchUnk) is not known" }), $r._LaunchMore }) })) } else { $null }),
    $(Get-PeekLauncher $r),
    $(if ($r._LaunchedNames) { Peek-Block 'LAUNCHED' $r._LaunchedNames } else { $null }),
    $(if (-not $r._NoSave) { "  TRANSCRIPT   $(Get-PlainSessionText $r._Transcript)" }
      else { Peek-Block 'TRANSCRIPT' ('none: the run was started with --no-session-persistence, so nothing is saved' + $(if ($r._Transcript -ne '-') { ". Read from its output, $($r._Transcript): a + is for output tokens it counts only as it ends" })) }),
    '',
    $(if ($r._NoSave -or $r._Unread) { $null }
      elseif ($r._Parent) { "  (subagents run inside the parent session; resume the parent:  $(Get-PlainSessionText (Get-ResumeCommand $r)))" }
      elseif ($r._Gone -and -not ($r._Transcript -and $r._Transcript -ne '-')) { $null }
      else { "  resume in a terminal:   $(Get-PlainSessionText (Get-ResumeCommand $r))" })
  )
  $flat = @(); foreach ($l in $lines) { foreach ($x in $l) { if ($null -ne $x) { $flat += $x } } }   # two jobs are a list of two lists of lines
  return ,$flat
}

# ---- footer -----------------------------------------------------------------------
# A key is brighter than its label. Toggle keys light up (inverse) when their feature is on; mode keys show their
# value in the terminal's own text color. Format-Footer paints the rest.
function Hint([string]$key, [string]$label) { " $(Paint $key 'bold')$(if ($label) { " $label" }) " }
function Lamp([string]$key, [string]$label, [bool]$on) {
  $E = [char]27
  if ($on) { "$E[0;7m $key $label $E[0m" } else { Hint $key $label }
}
function Mode([string]$key, [string]$value) {
  $E = [char]27
  Hint $key "$E[39m$value$E[0m"
}
# A bottom line, at most $cells wide, of the hints that fit: one that does not goes whole, the highest Drop first (0: never).
# Each hint's Text has a blank at both ends; X and W, set here, are the cells its words take in the line.
function Fit-Hints([object[]]$items, [int]$cells) {
  $keep = $items
  while ($true) {
    $line = ' ' + (($keep | ForEach-Object { $_.Text }) -join ' ')
    $drop = if ((Strip-Ansi $line).TrimEnd().Length -gt $cells) { $keep | Where-Object { $_.Drop -gt 0 } | Sort-Object { $_.Drop } -Descending | Select-Object -First 1 }
    if (-not $drop) { break }
    $keep = @($keep | Where-Object { -not [object]::ReferenceEquals($_, $drop) })
  }
  $x = 2; foreach ($hint in $keep) { $hint.X = $x; $hint.W = (Strip-Ansi $hint.Text).Length - 2; $x += $hint.W + 3 }
  return @{ Line = $line; Items = $keep }
}
# Where a click on the bottom line presses which key (Key-Of): @{ X; W; Press }. A hint begins with its key, and all of it presses
# that; one that begins with several (t/y/n/d, ↑↓) has each on its own cells.
function Get-ClickCells([object[]]$items) {
  foreach ($hint in $items) {
    $keys = [regex]::Matches(((Strip-Ansi $hint.Text).Trim() -split ' ')[0], '[↑↓]|[^/↑↓]+')
    foreach ($k in $keys) { if ($keys.Count -eq 1) { @{ X = $hint.X; W = $hint.W; Press = $k.Value } } else { @{ X = $hint.X + $k.Index; W = $k.Length; Press = $k.Value } } }
  }
}
# The keys of the bottom line, for Fit-Hints: q goes last. Tip and More are its hover box: what it shows now and what a press
# does, then what else there is to know.
function Get-FooterItems {
  $sort = $script:SortModes[$script:SortMode]; $next = $script:SortModes[($script:SortMode + 1) % $script:SortModes.Count]
  $order = @{ activity = 'waiting first, then busy, then idle'; roster = 'in the order claude agents lists them'
              start = 'oldest first'; cost = 'highest first'; ctx = 'largest first'; cache = 'soonest cold first' }
  $wrap = $script:Layouts[$script:LayoutMode] -eq 'wrap'
  $keep = $script:KeepMin; $up = Step-Keep $keep 1; $down = Step-Keep $keep -1
  $kept = if ($keep -lt 0) { 'stay listed for good' } elseif ($keep -eq 0) { 'leave the list at once' } else { "stay listed for $(Format-Keep $keep)" }
  $steps = @(if ($up -ne $keep) { "+ $(if ($keep) { 'for' } else { 'to keep them for' }) $(Format-Keep $up)" }
             if ($down -ne $keep) { "- $(if ($down) { "for $(Format-Keep $down)" } else { 'to hide them' })" }) -join ', '
  if ($down) { $steps += '; - until keep 0 hides them' }
  @{ Text = (Hint '↑↓' 'select'); Drop = 10; Tip = 'Moves the cursor from row to row.'; More = 'Home and End go to the first and the last row. Mouse: click a row or an arrow, or turn the wheel.' }
  @{ Text = (Hint 'enter' 'peek'); Drop = 9; Tip = 'Opens peek: everything about the row under the cursor, live.'; More = 'Enter or Esc closes it. Mouse: double-click a row.' }
  @{ Text = (Hint 'PgUp/PgDn'); Drop = 16; Tip = 'Moves the cursor a screenful of rows at a time.'; More = 'Mouse: click PgUp or PgDn.' }
  @{ Text = (Mode 'o' "sort:$sort"); Drop = 8; Tip = "Sorted by $($sort): $($order[$sort]). Press for $next."; More = "Ended sessions come last. The orders, in turn: $($script:SortModes -join ', ')." }
  @{ Text = (Mode 'v' $script:Layouts[$script:LayoutMode]); Drop = 11
     Tip = if ($wrap) { 'Long cells go on in the line below. Press to cut them with … instead.' } else { 'Long cells are cut with …. Press to wrap them onto the line below.' } }
  @{ Text = (Lamp 'c' 'compact' $script:Compact); Drop = 4
     Tip = if ($script:Compact) { 'On: only the essential columns. Press for all that fit.' } else { 'Off: all the columns that fit. Press for the essential ones only.' } }
  @{ Text = (Lamp 's' 'subagents' $script:ShowSubagents); Drop = 2
     Tip = if ($script:ShowSubagents) { 'On: a session''s subagents are listed under it. Press to hide them.' } else { 'Off: subagents are hidden. Press to list them under their sessions.' }
     More = if ($script:ShowSubagents -and $keep) { 'To hide only the stopped ones, press - until it reads keep 0; ended sessions go too.' } }
  @{ Text = (Lamp 'j' 'jobs' $script:ShowJobs); Drop = 3
     Tip = if ($script:ShowJobs) { 'On: background jobs that a session or subagent awaits have rows under it. Press to hide them.' } else { 'Off: background jobs have no rows. Press to list those that a session or subagent awaits, under it.' }
     More = 'Peek lists them either way.' }
  @{ Text = (Lamp 'g' 'gone' $script:ShowGone); Drop = 5
     Tip = if ($script:ShowGone) { 'On: sessions that ended are listed too, dimmed. Press to hide them.' } else { 'Off: sessions that ended are hidden. Press to list them.' }
     More = 'For how long: the keep window (+/-).' }
  @{ Text = (Hint 'p' 'peer ID'); Drop = 6; Tip = 'Copies the row''s peer ID, the [9ace4c] after its name, if it has one.'; More = 'Tell another session on this machine "ask peer 9ace4c ..." and it messages this one. Only running Claude Code sessions have one.' }
  @{ Text = (Hint 'x' 'closed'); Drop = 12; Tip = 'Opens the log of Claude Code sessions that closed, newest first.'; More = 'Each with its title and the command that resumes it.' }
  @{ Text = (Hint 't/y/n/d' 'copy'); Drop = 13; Tip = 'Copies from the row: t its transcript''s path, y the command that resumes it (Claude Code, Copilot CLI), n its contact, d its ID.'
     More = 'A contact says who the session is and how to reach it, if it can be. d is a session''s ID, a subagent''s own, or a job''s PID. Mouse: click the letter.' }
  if ($IsWindows -or $env:OS -eq 'Windows_NT') {
    @{ Text = (Hint 'f' 'vscode'); Drop = 15; Tip = 'Moves the cursor to the session open in the VS Code window you used last, the one marked ◆, or says why it can''t.' }
  }
  @{ Text = (Hint 'r' 'poll'); Drop = 14; Tip = 'Reads the list of sessions now, unless that is under way.'; More = 'ctop does it by itself every few seconds.' }
  @{ Text = (Mode '+/-' "keep $(Format-Keep $script:KeepMin)"); Drop = 7; Tip = "Ended sessions and stopped subagents $kept. Press $steps."; More = 'Mouse: click the + or the -.' }
  @{ Text = (Hint 'h' 'help'); Drop = 1; Tip = 'Opens help: one screen first, then every column, state and key.' }
  @{ Text = (Hint 'q' 'quit'); Drop = 0; Tip = 'Closes ctop. Your sessions go on running.' }
}
function Build-Footer { Fit-Hints @(Get-FooterItems) ((Get-WindowWidth) - 1) }
# Peek's bottom line. $range: which of its lines show, when it is longer than the window. The way out stays, then the range, what
# scrolls and what the arrows do; the copying keys go first.
function Build-PeekFooter([string]$range, [bool]$job, [bool]$mouse) {
  $wheel = if ($mouse) { '/wheel' }; $cells = (Get-WindowWidth) - 1
  (Fit-Hints @(
    if ($range) { @{ Text = " $range "; Drop = 1 }; @{ Text = " PgUp/PgDn$wheel scroll "; Drop = 2 } }
    else { @{ Text = if ($job) { ' job peek ' } else { ' live peek ' }; Drop = 10 } }
    @{ Text = " ↑↓$wheel other row "; Drop = 3 }
    @{ Text = if ($job -or $range -or $cells -lt 17) { ' esc close ' } else { ' esc/enter close ' }; Drop = 0 }   # (17: what the longer one takes)
    if ($job) { @{ Text = " t/y/n its owner's "; Drop = 6 }; @{ Text = ' d PID '; Drop = 5 } }
    else { @{ Text = ' p peer ID '; Drop = 5 }; @{ Text = ' t path '; Drop = 6 }; @{ Text = ' y resume '; Drop = 7 }; @{ Text = ' n contact '; Drop = 8 }; @{ Text = ' d ID '; Drop = 9 } }
    @{ Text = ' h help '; Drop = 4 }
  ) $cells).Line
}

# ---- help overlay -------------------------------------------------------------
function Get-ColumnDescriptions {
  @{ Source = 'J'; Name = 'NAME'; Meaning = @('session name (/rename or --name); for subagents see SUBAGENT NAMES in help (h).',
      '[9ace4c] (bold) = its peer ID, the one Claude Code itself shows beside that name when a session',
      'lists its peers. p copies it: tell another session "ask peer 9ace4c ...". A rename keeps it, a restart',
      'can change it. Where TITLE repeats a name too long for NAME, the name runs on across TITLE') }
  @{ Source = 'T'; Name = 'COST Σ'; Meaning = @('second line of a session''s COST: the session, every subagent',   # 62 cells a line: whole at 80 columns
      'it ran and every session its jobs launched, also those no',
      'longer listed; of those that ended before this ctop started,',
      'the ones listed under it. Breakdown in peek') }
  @{ Source = 'T'; Name = 'TITLE'; Meaning = @('the VS Code picker''s name: custom-title (rename) > ai-title (generated) > summary',
      'record > summary of its FIRST SendMessage (peer sessions) > first human prompt.',
      '(untitled) = the picker shows Untitled too. = NAME (dimmed) = the same as NAME (a longer one runs on into TITLE).',
      'Subagents: their task description. A claude -p run that saves',
      'no transcript: its --name, or else its prompt''s first line,',
      'where the command line has it') }
  @{ Source = 'T'; Name = 'STATE'; Meaning = @('what the session or agent is doing now: working, thinking, idle, awaiting, polling,',
      'error, waiting, gone, cleared, stopped, running Nm (a job row); from its transcript and the supervisor''s status',
      '(J). Each is explained under STATE in help (h)') }
  @{ Source = 'J'; Name = 'KIND'; Meaning = @('interactive (terminal / VS Code), background (agent view), subagent, subagent·bg; job for', 'a background job''s row (see JOB ROWS in help)') }
  @{ Source = 'R'; Name = 'VIA'; Meaning = @('what the session runs in: cli, vscode (the Claude Code extension), claude -p (one',
      'prompt, as scripts run it), sdk (the Claude Agent SDK: VS Code''s own Claude agent,',
      'or another program built on it), remote, cline (a Cline session), copilot (a GitHub',
      'Copilot chat in VS Code), copilot-cli (a GitHub Copilot CLI session: the copilot',
      'command, or VS Code''s Copilot CLI agent)') }
  @{ Source = 'T'; Name = 'CACHE'; Meaning = @('prompt cache: minutes left while warm (yellow near the end), cold once expired, - unknown;',
      'the rule of the Claude Code extension for VS Code. In peek: the next turn warm and cold') }
  @{ Source = 'T'; Name = 'RECACHE'; Meaning = @('what the next turn costs once the cache is cold: the whole context written back at the',
      'cache-write price of its TTL (5m or 1h). After a compaction: the compacted conversation,',
      'at the TTL used before it. Blank when unknown (no cache use, or a model with no price)') }
  @{ Source = 'T'; Name = 'TURN'; Meaning = @('how long Claude has been on this turn (blank when idle). A',   # 62 cells a line: whole at 80 columns
      'prompt of yours starts one, and so can a task notification, a',
      'message from another session or a report from a subagent.',
      'Yellow >= 10 min, red >= 30 min') }
  @{ Source = 'T'; Name = 'LAST WRITE'; Meaning = @('(peek) time since its transcript (Cline: its files) was last',
      'written to') }
  @{ Source = 'T'; Name = 'CTX'; Meaning = @('context size in K tokens (input + cache tokens on the newest',   # 62 cells a line: whole at 80 columns
      'assistant entry). Under it, /967K: the latest point at which',
      'Claude Code compacts it, or the window you set. By default it',
      'compacts a 1M model sooner, at about 367K. Nothing there:',
      'automatic compaction is off, or the model is not known') }
  @{ Source = 'T'; Name = 'CMP'; Meaning = @('compactions so far. Purple = one in the last 10 min, yellow =',
      'older. Each replaces the history with a summary; peek and the',
      'hover box say when, why and how big. While you were away =',
      'summarized after about an hour idle, before the cache expired') }
  @{ Source = 'T'; Name = 'LAST ACTION'; Meaning = @('newest tool call (name + main argument), the start of Claude''s last text (text:),',
      'a subagent''s report (handback:), or a question for you (asks: while it waits for your',
      'answer, asked: after). Peek lists each question with its choices; answer in that session') }
  @{ Source = 'T'; Name = 'ACTIVITY'; Meaning = @('sparkline of STATE, one sample every 2 s (40 s window), newest on the right:',
      '█ working   ▒ thinking   · idle   ░ (cyan) awaiting a background job   ▼ compaction',
      '▁ (red) waiting on you: a permission',
      'prompt or a question. No tokens are consumed while waiting') }
  @{ Source = 'T'; Name = 'BRANCH'; Meaning = @('the gitBranch Claude Code stamps on entries (falls back to .git/HEAD).',
      'wt: prefix = CWD is a linked git worktree. At most 14 wide: a longer name goes on',
      'to the second line, and keeps its end when even that is too short') }
  @{ Source = 'J'; Name = 'AGE'; Meaning = @('how long it has run, and once it has ended, how long it ran:',
      'a session until it closed, a subagent until its last write') }
  @{ Source = 'T'; Name = 'CWD'; Meaning = @('where the session is NOW (newest cwd in its transcript). Cyan = it moved since launch') }
  @{ Source = 'O'; Name = 'PID'; Meaning = @('the claude process''s id; a subagent runs inside its session''s process (no PID)') }
  @{ Source = 'O'; Name = 'CPU(s)'; Meaning = @('CPU time the claude process has used so far, in seconds') }
  @{ Source = 'O'; Name = 'MEM(MB)'; Meaning = @('the claude process''s memory (its working set), in MB') }
  @{ Source = 'T'; Name = 'TURNS'; Meaning = @('what you sent so far: typed prompts and slash commands, those',   # 62 cells a line: whole at 80 columns
      'typed while Claude works too. Not counted: task',
      'notifications, messages from other sessions, and whatever',
      'else Claude Code writes in your place') }
  @{ Source = 'T'; Name = 'TOOLS'; Meaning = @('tool calls so far; peek lists them by tool') }
  @{ Source = 'T'; Name = 'MODEL'; Meaning = @('model on the newest assistant entry that came from the API (a <synthetic> entry, which',
      'Claude Code writes itself for limits / errors, is skipped). Purple when it matches -HighlightModel',
      '(default fable|mythos): catches a session on a model you did not intend. Peek and the hover box add the',
      'thinking level (effort) the session ran at, where the agent records it: Claude Code, Copilot chats, Copilot',
      'CLI (Cline records none)') }
  @{ Source = 'T'; Name = 'COST'; Meaning = @('session spend at API LIST price from per-turn usage (same basis as /usage; not',
      'your plan''s billing). - = nothing it can price. A claude -p',
      'run with --no-session-persistence saves nothing to read: as',
      'it ends, its cost is taken from its output (back in its',
      'launcher, or in a file in its folder or the one above), into',
      'its launcher''s Σ. If that is --output-format stream-json, its',
      'row is filled from it as it runs: a + is for output tokens',
      'it counts only at its end. Σ has a + while a launched one''s',
      'cost is not known, or not whole: calls with no price, say.',
      'Yellow >= $100',
      "Prices: $script:PriceFrom") }
  @{ Source = 'T'; Name = 'RATE'; Meaning = @('$ per hour since the session was started or last resumed: what',
      'that run cost over its AGE. COST is of every run') }
}

# The first page of help: who needs you, what the bar means, the keys. It fits 80x24: at most 21 lines of
# at most 79 cells (a test holds it there). Each STATE word is painted by Cell-Color itself, so it cannot
# drift from the table, and its color is named in words too, so -NoColor still tells them apart.
function Get-HelpCheatSheet {
  $state = {
    param([string]$word, [string]$what, $over = @{})
    $r = [pscustomobject]@{ STATE = $word; IDLE = '0s'; _Jobs = @(); _Gone = $null }
    foreach ($k in $over.Keys) { $r.$k = $over[$k] }
    $color = Cell-Color 'STATE' $r
    $name = if ($color) { $color } else { 'plain' }
    '  ' + (Paint $word.PadRight(9) $color) + ' ' + $name.PadRight(7) + ' ' + $what
  }
  $pair = {
    param([string]$a, [string]$aw, [string]$b, [string]$bw)
    $ca = Cell-Color 'STATE' ([pscustomobject]@{ STATE = $a; IDLE = '0s'; _Jobs = @(); _Gone = $null })
    $cb = Cell-Color 'STATE' ([pscustomobject]@{ STATE = $b; IDLE = '0s'; _Jobs = @(); _Gone = $null })
    '  ' + (Paint $a.PadRight(9) $ca) + ' ' + $ca.PadRight(7) + ' ' + $aw.PadRight(23) +
      (Paint $b.PadRight(9) $cb) + ' ' + $cb.PadRight(7) + ' ' + $bw
  }
  $done = { param([string]$word, $gone) Paint $word (Cell-Color 'STATE' ([pscustomobject]@{ STATE = $word; IDLE = '0s'; _Jobs = @(); _Gone = $gone })) }
  $dim = Cell-Color 'STATE' ([pscustomobject]@{ STATE = 'stopped'; IDLE = '0s'; _Jobs = @(); _Gone = $null })
  $glyph = { param([string]$g, [string]$w) (Paint-Spark $g) + [char]0xA0 + $w }   # (a no-break space: a narrow window keeps the two together)
  @(
    (Paint 'NEEDS YOU' 'bold')
    (& $state 'waiting' 'blocked on your answer or a permission prompt')
    '  asks: in LAST ACTION: a question for you, whatever the row''s color'
    (& $state 'working' 'no write in 2 min, call has no process: often a prompt' @{ IDLE = '3m' })
    (& $state 'error' 'stopped on an error (a usage limit, an API error)')
    (& $state 'idle' 'its turn is over: your move')
    (Paint 'BUSY' 'bold')
    (& $pair 'working' 'a call or reply open' 'thinking' 'the model writes')
    (& $pair 'awaiting' 'its agent or job runs' 'polling' 'a wait loop')
    ((Paint 'DONE' 'bold') + '  ' + ((& $done 'stopped' $null), (& $done 'gone' $true), (& $done 'cleared' $true) -join ' · ') +
      " ($dim); x: recently closed Claude Code sessions")
    ((Paint 'ACTIVITY' 'bold') + '  ' + ((& $glyph '█' 'working'), (& $glyph '▒' 'thinking'), (& $glyph '·' 'idle'),
      (& $glyph '▁' 'waiting'), (& $glyph '░' 'awaiting'), (& $glyph '▼' 'compaction') -join '  '))
    '          one character = 2 s, newest on the right'
    ''
    ((Paint 'MOVE' 'bold') + '  ↑↓ PgUp PgDn Home End · Enter peek (Esc back)')
    ((Paint 'COPY' 'bold') + '  p peer ID · n contact · t transcript · y resume · d id or PID')
    ((Paint 'VIEW' 'bold') + '  o sort · v wrap · c compact · s subagents · j jobs · g gone · +/- keep')
    ((Paint 'MORE' 'bold') + '  x closed log · f the Claude tab in VS Code (Windows) · r poll · q quit')
    $(if ($script:Mouse) { (Paint 'MOUSE' 'bold') + ' click selects a row; point at a cell or a bottom key to see it explained' })
  )
}
function Show-Help {
  Show-Pager { @(
    @{ Text = "  ctop $script:CtopVersion — help"; Inverse = $true }
    Get-HelpCheatSheet   # its own statement: after a comma it would be one nested element
    '',
    @{ Text = '  the full reference: each part opens with what matters most'; Inverse = $true },
    '',
    (Paint 'STATE — session rows' 'bold'),
    '  Red: look at it. Green, yellow and cyan: busy. Dim: your move (idle) or history (gone).',
    '  +N  (as in thinking +1, working +3, idle +2)  shown only while s hides the subagent rows: the',
    '             green +N counts the session''s subagents that are live right now (working or thinking);',
    '             stopped ones are not counted. "idle +2" means the session itself is waiting on you while',
    '             two of its agents are still busy. With the rows shown, each agent''s own STATE says it',
    '  ◆ / ◇  (as in idle ◆)  Windows: a VS Code window has this session open in its active tab: ◆ the window',
    '             you used last (where f goes, and what the cursor follows), ◇ another window. No ◆ when the',
    '             window used last shows a file or a session ctop can''t match (f then says why), unless the',
    '             file is named exactly as a session there is titled: that session is taken for it. Read from the',
    '             windows'' titles every frame: the tab''s label must be the session''s whole title or name (or its',
    '             first 24 characters and …) and the window''s folder the session''s. A file tab marks nothing,',
    '             unless the file is named exactly as a session there is titled. Two sessions that fit one tab,',
    '             or sessions in two folders of one name, are not marked. Claude Code sessions only',
    '  working    last transcript entry is a tool call with no result yet: a command',
    '             running, a file being written, or a call waiting for your',
    '             approval. Green. RED when nothing has been written for 2 min and',
    '             no process has started since the call: often a prompt. A long',
    '             command keeps green; peek''s LAST ACTION says how long it has run.',
    '             A background job does not count as its process: ctop knows a',
    '             job by its command. (The PowerShell tool''s can''t be read: of its',
    '             jobs, one that started since the call counts)',
    '  thinking   the model is generating: your prompt or a tool result landed and nothing has come back,',
    '             or the supervisor says busy while the transcript ends in text (mid-answer). Yellow',
    '  busy       while ctop starts: working or thinking, by Claude Code''s own record of the session; its',
    '             transcript, which tells the two apart, is not read yet. … in any cell: not read yet',
    '  idle       the turn ended in text and the supervisor agrees: waiting on you. Dim',
    '  awaiting agent  its open tool call (Agent, Task, or a Skill that runs as a subagent) is waiting',
    '             for an agent it started, and that agent is still live. Cyan; counted as awaiting',
    '  polling    the running command is a wait loop (until/while … sleep, sleep N, tail -f, Start-Sleep,',
    '             Wait-Process / Wait-Job): the session is waiting for something external to happen (a',
    '             file, a marker like rc= in a log, another process). Cyan, not done; counted as awaiting.',
    '             A poll with no process since its call (it may wait for your',
    '             approval) stays working',
    '  awaiting job / awaiting N jobs  idle on the transcript, but shell work the session launched is',
    '             still running as child processes of its claude process (a background command, a test',
    '             run, a script). It is not done: it wakes when that work ends. Cyan, sorted with the',
    '             active sessions; peek lists each job''s command, how long it has run, and which program',
    '             is using the CPU right now (python.exe ×8 = eight of its processes busy), and its CPU summed over',
    '             its whole process tree (100% = one core; near 0% for minutes means it is blocked on',
    '             something external, or hung). Only work run',
    '             through the Bash or PowerShell tool counts. Hook runs (a shell Claude Code starts for a',
    '             hook, e.g. gk.exe ai hook run) show as HOOK lines in peek and never change STATE. What',
    '             Claude Code starts itself (git, ripgrep, MCP / language servers, console hosts) is plumbing',
    '  error      the turn ended on a notice Claude Code wrote itself (model <synthetic>): a usage limit',
    '             or an API error, not a model reply. Red; LAST ACTION has the text',
    '  waiting: <reason>  the supervisor''s own word for blocked on your input (newer Claude Code).',
    '             Red, sorted to the top',
    '  gone <t>   the session left the roster <t> ago (you closed it, or it ended): this run, or an earlier',
    '             one (from the closed log). Listed while inside the keep window (+/-), dimmed; peek gives',
    '             the resume command, or says its transcript is gone; x lists recently closed ones',
    '  cleared <t>  a /clear: the same process carries on as a NEW session id (the bright row with the',
    '             same NAME). The pre-clear conversation is still resumable; peek shows how',
    '  anything else  a supervisor status ctop does not recognise, shown verbatim — tell the author',
    '',
    (Paint 'STATE — subagent rows' 'bold'),
    '  A subagent never waits on you: stopped means it returned its result.',
    '  working / thinking  as above. A subagent on a long tool call (working) is always listed, however',
    '             old; a thinking one that writes nothing for the keep window (at least 15 min) drops off',
    '  stopped    it returned its result: its transcript ends in text, or (Claude Code 2.1.271+) in a',
    '             SubagentHandback call, whose report LAST ACTION shows as handback: <report>. A subagent',
    '             never waits on you, so',
    '             this is "finished" — but the parent can resume it with SendMessage and it picks up',
    '             its full history; ctop shows it working again if so. Dimmed; drops off when it leaves',
    '             the keep window (+/-; 0 = at once, ∞ = never)',
    '  error      as for sessions: it stopped on a limit / API-error notice, not a result. Red, not dimmed',
    '  awaiting job  a stopped or orphaned subagent whose background job is still running: not done,',
    '             and listed until the job ends. A job is that of the agent (session or subagent) that',
    '             called its command; where none is known to (the PowerShell tool''s can''t be read), of the',
    '             one whose call is closest in time to the job''s start',
    '  orphaned   a NESTED agent that finished AFTER its spawner had already stopped, so its result',
    '             reached no reader (typical of a background child whose parent did not wait). Yellow,',
    '             not dimmed: tokens spent for nothing unless you resume the spawner',
    '',
    (Paint 'READING IT' 'bold'),
    '  Patterns worth a second look.',
    '  working + LAST WRITE climbing (STATE red)   a permission prompt or slow call',
    '  thinking + TURN climbing + solid yellow bar  one long generation; minutes are normal, tens are not',
    '  █▒█▒▒█ alternating                          a healthy loop: tool, think, tool, think',
    '  CTX drops sharply and CMP ticks up          a compaction; peek says why',
    '  many └ rows under one session               fan-out; the title bar count is your gauge',
    '',
    (Paint 'COLUMNS' 'bold'),
    '  Rest the pointer on a cell (Windows) for the same words, beside its value.',
    '  Source: J = claude agents --json, R = Claude Code''s session registry (~/.claude/sessions),',
    '  O = OS, T = transcript file (heuristic). Without the claude command, J comes from R too.',
    '  Cline, Copilot and the Copilot CLI are read from their own files instead: see OTHER AGENTS.',
    ''
    foreach ($column in (Get-ColumnDescriptions)) {
      '  {0,-11} {1}  {2}' -f $column.Name, $column.Source, @($column.Meaning)[0]
      foreach ($line in ($column.Meaning | Select-Object -Skip 1)) { '                 ' + $line }
    }
    '',
    (Paint 'ROWS' 'bold'),
    '  One bright row per session; its agents and jobs are indented under it.',
    '  A bright top-level row is a live session (one per claude process). Indented rows beginning with',
    '  ├ / └ are its subagents (└ marks the last); a deeper one is an agent spawned by the agent above it.',
    '  A whole session drawn under another was launched by it: its process runs in',
    '  one of that session''s jobs (a script running claude -p or copilot -p). Peek',
    '  shows LAUNCHED BY, and on the other LAUNCHED. It stays there, dimmed, as it',
    '  ends. One that no ctop saw running is on its own.',
    '  A claude -p run that saves no transcript leaves the table as it ends; x lists it.',
    '  A faint ╌╌╌ rule separates the sessions; with one line for each row (v), only while a row is drawn',
    '  under another. Dimmed rows are history (gone / cleared sessions, stopped subagents). The tinted row',
    '  is the cursor (↑/↓, Enter to peek).',
    '',
    (Paint 'SUBAGENT NAMES' 'bold'),
    '  "└ <type> (<id>)": what kind of agent it is, and which transcript is its.',
    '  <type>     the agent type Claude Code launched, from the sidecar .meta.json:',
    '               general-purpose  full tool set; the only built-in that can spawn agents of its own',
    '               Explore          read-only research agent (cannot spawn)',
    '               Plan             read-only planning agent (cannot spawn)',
    '               fork             a copy of the parent''s context',
    '               <other>          a custom agent from .claude/agents/ (its file name), or a newer built-in',
    '  <id>       the first 8 chars of the agent id; its transcript is <session>/subagents/agent-<id>.jsonl',
    '  TITLE      the task description the spawner gave it. KIND reads subagent, or subagent·bg for one',
    '             spawned in the background (the spawner kept working instead of waiting for it)',
    '',
    (Paint 'JOB ROWS' 'bold'),
    '  "└ bash" / "└ ps": the shell work a waiting session waits on. Hidden until j (or -Jobs).',
    '  A job is a background command; Claude Code shows it as "shell" under its',
    '  background tasks.',
    '  A session or subagent that reads awaiting job (or polling after its turn) lists each job it is',
    '  waiting on as a row under it: TITLE',
    '  the command, STATE running and how long it has run (running 46m, cyan; AGE the same where the',
    '  window has room), LAST ACTION the program using the CPU and the job''s CPU rate, PID its process.',
    '  COST, CTX and CACHE stay blank (a job spends no tokens). A job row leaves when its process ends,',
    '  and while its owner is in a turn (its foreground call is in the same process list, so peek lists',
    '  jobs then). On a',
    '  job row, Enter peeks the job (its whole command, PID, CPU, start and owner) and d copies its PID;',
    '  p, t, y and n copy the owner''s: the row it is listed under (with s off, a subagent''s job is listed',
    '  under its session). When a peeked job row goes, the peek moves to its owner',
    '',
    (Paint 'OTHER AGENTS' 'bold'),
    '  Cline, Copilot chats and the Copilot CLI are read from their own files: no claude command needed.',
    'CLINE   a Cline session (its VS Code extension or its cline command) is read from its folder in',
    '  ~/.cline/data/sessions (or CLINE_SESSION_DATA_DIR / CLINE_DATA_DIR / CLINE_DIR): STATE from the status',
    '  Cline records (running: working, or thinking when its newest message is a prompt or a tool result),',
    '  the rest from <id>.messages.json. COST is the cost Cline records, not ctop''s price table. PID is the',
    '  VS Code window''s extension host, so CPU and MEM are left blank. Ended sessions stay for the keep window.',
    '',
    'COPILOT   a GitHub Copilot chat in VS Code is read from VS Code''s chat files (User/workspaceStorage/',
    '  <id>/chatSessions, globalStorage/emptyWindowChatSessions; VSCODE_APPDATA / VSCODE_PORTABLE move them).',
    '  It is live while VS Code runs and the chat was written in the last hour, or is unanswered and was',
    '  written in the last 7 days; else gone. While ctop reads chat files left for later, the strip''s',
    '  copilot cell shows MB read of the total and the time left.',
    '  STATE: working (the reply is pending), waiting (it needs your input), stalled (pending, but not written',
    '  for 10 min), idle, error. VS Code saves a chat about once a minute, so a finished reply can read',
    '  working for up to a minute. COST in dollars: Copilot credits at $0.01 each, or, on your own API key,',
    '  tokens at the model''s API price (peek says how much of the usage the file records). No PID: it runs inside VS Code.',
    '',
    'COPILOT CLI   a GitHub Copilot CLI session (VIA copilot-cli: the copilot command, copilot -p runs too, or',
    '  VS Code''s Copilot CLI agent) is read from $COPILOT_HOME/session-state/<id>/ (default ~/.copilot):',
    '  events.jsonl and workspace.yaml. It is live while a process holds its inuse.<pid>.lock, else gone',
    '  (at its session.shutdown, or its last write). Listed whatever its KIND: copilot -p runs are headless.',
    '  COST: each model call''s tokens at the model''s API price (the CLI records cost 0 on your own key).',
    '',
    (Paint 'KEYS' 'bold'),
    '  Every key, in full (the first page has the short list).',
    '       ↑/↓ select row (the list scrolls to keep it in view; the strip shows "rows 12–30 of 45" when it',
    '         does not all fit)   PgUp/PgDn a screenful   Home/End first / last row',
    '       Enter or Space toggle peek (a live detail screen; ↑/↓ inside it switch',
    '         row, PgUp/PgDn scroll one longer than the window; Esc/Enter/q close)',
    '       p copy the row''s peer ID: the [9ace4c] after its name, which Claude Code shows beside that session',
    '         when another one lists its peers. Tell a session on this machine "ask peer 9ace4c ..."; it lists',
    '         its peers and messages that one. Running Claude Code sessions only',
    '       t copy its transcript path   y copy its resume command (Claude Code, Copilot CLI)',
    '       n copy its contact: its name (the address to message it by), peer ID, PID, session ID, kind, state,',
    '         directory, machine, transcript, and how to reach it. Paste it into another Claude session',
    '         on this machine and ask it to message',
    '         that session (Claude Code''s own messaging, by name; ctop sends nothing). A subagent''s contact',
    '         points at its parent session.   d copy the session ID (a subagent: its agent ID; a job: its PID)',
    '       o sort: activity (active above idle, oldest first) | roster (as claude agents lists them) |',
    '         start (never moves) | cost | ctx | cache.   v layout: wrap (long cells continue on the next line',
    '         of their column) | truncate.   c compact (essential columns only)',
    '       s subagent rows   j job rows   g gone/cleared rows   (a toggle that is ON is lit in the footer)',
    '       x closed-sessions log: the Claude Code sessions that left the roster (the last 200 logged),',
    '         newest first, with title and resume command; persists across runs (<config>/ctop-closed.jsonl).',
    '         clr = replaced by /clear',
    '       + / - keep window: how long gone sessions and stopped subagents stay listed. Steps 0 · 15m ·',
    '         30m · 45m · 1h · 2h · 4h · 8h · 12h · 1d · 2d · 3d · 7d · 14d · 30d · ∞ (shown as keep on the strip',
    '         and in the footer). Gone sessions from earlier runs come from the closed log',
    '       f (Windows) put the cursor on the session the VS Code window you used last shows (the one ◆ marks).',
    '         When that window comes to show another session (you switch tabs or windows there), the cursor',
    '         moves to it once by itself; a file tab in between, a rename, or an open peek does not move it',
    '       r poll the roster now   [ / ] tick   h this help   q quit',
    '',
    (Paint 'MOUSE' 'bold'),
    '  Windows only; -NoMouse turns it off.',
    '  Click a row to select it, click it again or double-click to peek, wheel to',
    '  move (in this help and in x, to scroll), click a key of the bottom line to',
    '  press it, click in peek to close it. In peek the wheel scrolls, stops at the',
    '  end, and goes on to the next row''s as you turn it again. To select text in',
    '  the terminal while ctop runs, hold Shift while dragging.',
    '  Rest the pointer on a cell, and a box under it shows the cell whole, with',
    '  what its column means. Rest it on a key of the bottom line, and a box above',
    '  it says what the key does. Either box closes at a key press, or when the',
    '  pointer moves off, or (where Windows can tell) to another window; a key''s',
    '  box also at a click that presses the key, or after 10 s.',
    '',
    (Paint 'HEADER (the title bar and the strip under it)' 'bold'),
    '  The title bar counts sessions; the strip measures ctop itself: how fresh the data is, how long a frame takes.',
    '  title bar   clock; live sessions / working / idle; live subagents (stopped, orphaned); gone sessions.',
    '              While ctop starts, what it still reads is beside the clock (loading details: 6 of 16',
    '              sessions): till that is gone, rows can still come, and the counts grow',
    '  tick        display refresh period (ms); where a frame takes over half of it, ctop rests as long',
    '              again, 2 s at most. [ / ] adjust by 50ms; floor 50',
    '  frame       measured ms to build the last frame: roster / process harvest, cache save, rows, table.',
    '              Building only: not drawing it, nor (with the worker) sending it to the display.',
    '              ctop runs as two processes: this one reads keys and draws, a worker builds frames, so a',
    '              slow frame never holds up keys (q quits at once; "updating…" means the worker is busy)',
    '  roster age  time since ctop last knew who is there: by `claude agents --json` (without the claude',
    '              command, by the registry), or as nothing had changed since; * = poll in flight',
    '  last poll   measured ms that call took (runs async; display never waits on it). FAILED×N: the',
    '              last N polls failed (non-zero exit, no output, not a JSON array, or no answer within',
    '              5 s / 5 roster intervals, after which it is stopped and tried again); the previous',
    '              roster stays on screen unchanged and nothing is marked gone until a poll succeeds',
    '  keep        the keep window (+/-): how long gone sessions and stopped subagents stay listed',
    '  gone N      gone sessions inside the keep window (hidden: g has them switched off)',
    '  hidden N cols  columns the window is too narrow for (low priority first). Peek shows everything.',
    '',
    (Paint 'LAYOUT' 'bold'),
    '  The table fills the window; widths stay put so nothing jitters.',
    '  Cap the width with -MaxWidth. Extra width widens LAST ACTION first, then',
    '  TITLE / CWD, toward their full text. MODEL, BRANCH (up to 14), VIA, KIND and',
    '  STATE fit their content: they widen at once, and narrow after 5 minutes.',
    '  Column widths are sticky within a run so nothing jitters. Rows: one process = one row; after',
    '  /clear the old id may linger in the roster, ctop keeps the entry with the freshest transcript.',
    '',
    (Paint 'COLORS' 'bold'),
    '  The table''s colors, all in one place (darker on a light background).',
    '  STATE: red waiting, error, and working with no write in 2 min and no process',
    '         since the call · green working · yellow thinking, orphaned ·',
    '         cyan awaiting, polling, a job''s running · dim idle, stopped, gone',
    '  TURN yellow at 10m, red at 30m · COST yellow at $100 · CACHE yellow about to go cold, dim cold ·',
    '  cyan a worktree BRANCH (wt:), a moved CWD, a subagent KIND ·',
    '  bold a session''s peer ID (after NAME) · purple a highlighted MODEL,',
    '  a CMP within 10 min (yellow after), ▼ in ACTIVITY ·',
    '  dim TITLE (untitled), or = NAME',
    '',
    'All data is local (supervisor socket, OS, files under ~/.claude). No model calls, no tokens.',
    'T-columns depend on the undocumented transcript JSONL shape and may break on updates.'
  ) }
}

# ---- main loop ----------------------------------------------------------------
# Two loops, decoupled:
#   feed    : roster poll, async, every $RosterInterval s (or on 'r'), never blocks
#   display : every $Tick ms, re-derives STATE/LAST/IDLE/CPU from local files + OS,
#             and repaints immediately whenever a roster poll lands.
# The header shows real numbers: measured poll latency, roster age, and how long the
# last frame took to build+draw, so you can see where the time actually goes.
$script:Roster   = @()
$script:ClosedLogPath = if ($ClosedLog) { $ClosedLog } else { Join-Path $ConfigDir 'ctop-closed.jsonl' }
# An option that cannot be used: says why, and ends the worker, which was started with it. (Both are checked here, not before it starts:
# a good start would wait for that.)
function Exit-Refused([string]$why) {
  [Console]::Error.WriteLine("ctop: $why")
  if ($script:EarlyWorker) { try { $script:EarlyWorker.Proc.Kill() } catch { } }
  exit 2
}
if ($PricingFile) {
  try { $pf = Import-PricingFile $PricingFile; $script:Pricing = $script:OpenAIPricing = $pf.Table; $script:PriceVer = $pf.Ver; $script:PriceFrom = "-PricingFile $PricingFile" }
  catch { Exit-Refused "-PricingFile: $($_.Exception.Message)" }
}
try { $script:KeepMin = Resolve-Keep -Keep $Keep -SubagentWindowSeconds $(if ($PSBoundParameters.ContainsKey('SubagentWindow')) { $SubagentWindow } else { $null }) }
catch { Exit-Refused "-Keep $($_.Exception.Message)" }
$script:Departed = @{}      # filled by Import-ClosedHistory and Read-Roster, in whichever process builds frames
$script:HistoryFrom = [datetime]::MaxValue   # how far back Import-ClosedHistory has read the log: MinValue = all of it
$script:LoggedLaunches = @{}   # session id -> @{ By; Start } of the last launch that the log holds of it (Import-ClosedHistory, Write-Launches)
$script:FeedOwner = $false
$script:LastFrameMs = 0
$script:LastSave = Get-Date
$script:ShowGone = $true
$script:Poll     = $null
$script:PollMs   = 0
$script:Asked    = $null   # claude's last answer: Stamp (Get-RegistryStamp as it was asked), At, Sessions
$script:RosterAt = $null   # when the last GOOD roster landed (roster age, empty-roster message)
$script:PollAt   = $null   # when the last poll finished, good or failed (schedules the next one)
$script:PollFail = $null   # why the last poll failed; $null after a good one
$script:PollFails = 0      # consecutive failed polls
$script:PollTimeoutS = [math]::Max(5, 5 * $RosterInterval)   # a poll running longer is stopped and counted as failed
$selectedId = $null       # session id of the highlighted row
$script:ScrollTop = 0     # first visible body line when the list is taller than the window
$script:PeekId = $null    # when set, the peek screen for this session is drawn live instead of the table
$script:ShowSubagents = -not $NoSubagents
$script:ShowJobs = $Jobs -and -not $NoJobs   # job rows start hidden (the owner's choice, 17 Dec 2026)
$script:Compact = [bool]$Compact
$sorted     = @()
$origTitle = $Host.UI.RawUI.WindowTitle
$tick = [math]::Max(50, $Tick)

# ---- mouse (Windows console) ------------------------------------------------------
# .NET's Console.ReadKey / KeyAvailable discard every input record that isn't a key, so with the
# mouse on, ctop reads the console input queue itself (ReadConsoleInputW): key records become
# ConsoleKeyInfo for the usual key handling, mouse records become actions. Modes per
# learn.microsoft.com/windows/console/setconsolemode (read 2026-10-21): ENABLE_MOUSE_INPUT 0x10;
# QuickEdit 0x40 must be off for clicks to reach the program; changing it needs ENABLE_EXTENDED_FLAGS 0x80.
$script:Mouse = $false; $script:ConModeOld = $null
$script:ConSrc = @'
using System; using System.Runtime.InteropServices; using System.Collections.Generic;
namespace CtopCon {
  [StructLayout(LayoutKind.Sequential)] public struct KEY_EVENT_RECORD { public int bKeyDown; public ushort wRepeatCount; public ushort wVirtualKeyCode; public ushort wVirtualScanCode; public ushort UnicodeChar; public uint dwControlKeyState; }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSE_EVENT_RECORD { public short X; public short Y; public uint dwButtonState; public uint dwControlKeyState; public uint dwEventFlags; }
  [StructLayout(LayoutKind.Explicit)] public struct INPUT_RECORD { [FieldOffset(0)] public ushort EventType; [FieldOffset(4)] public KEY_EVENT_RECORD Key; [FieldOffset(4)] public MOUSE_EVENT_RECORD Mouse; }
  public class Ev { public int Kind; public ushort Vk; public char Ch; public uint Ctrl; public int Repeat; public int X; public int Y; public uint Buttons; public uint Flags; }
  public static class Fs {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode, EntryPoint = "MoveFileExW")] static extern bool MoveFileEx(string src, string dst, uint flags);
    // MOVEFILE_REPLACE_EXISTING 0x1 | MOVEFILE_WRITE_THROUGH 0x8
    public static bool MoveOver(string src, string dst) { return MoveFileEx(src, dst, 0x9u); }
  }
  // The titles of one program's visible top-level windows, in EnumWindows' order: topmost first, so the first is the
  // one of them used last (seen on Windows 11; Microsoft does not document the order). GetWindowText does not send a message to another process's window (it
  // reads the caption the system keeps), so a hung program can't hold this up.
  public static class Win {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetWindowTextW")] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode, EntryPoint = "QueryFullProcessImageNameW")] static extern bool QueryFullProcessImageName(IntPtr h, uint flags, System.Text.StringBuilder s, ref uint n);
    static string ExeName(uint pid) {
      IntPtr h = OpenProcess(0x1000u, false, pid);   // PROCESS_QUERY_LIMITED_INFORMATION
      if (h == IntPtr.Zero) return "";
      try { var sb = new System.Text.StringBuilder(1024); uint n = (uint)sb.Capacity; return QueryFullProcessImageName(h, 0, sb, ref n) ? System.IO.Path.GetFileName(sb.ToString()) : ""; }
      finally { CloseHandle(h); }
    }
    public static string[] Titles(string exe) {
      var list = new List<string>(); var names = new Dictionary<uint, string>();
      EnumProc f = (h, l) => {
        if (!IsWindowVisible(h)) return true;
        var sb = new System.Text.StringBuilder(1024);
        if (GetWindowText(h, sb, sb.Capacity) <= 0) return true;
        uint pid; GetWindowThreadProcessId(h, out pid);
        string name; if (!names.TryGetValue(pid, out name)) { name = ExeName(pid); names[pid] = name; }
        if (string.Equals(name, exe, StringComparison.OrdinalIgnoreCase)) list.Add(sb.ToString());
        return true;
      };
      EnumWindows(f, IntPtr.Zero);
      GC.KeepAlive(f);
      return list.ToArray();
    }
    // Is the pointer over the terminal's window? 1 yes, 0 no, -1 cannot tell. A program in Windows Terminal or in VS
    // Code's terminal has a stand-in console window that the terminal's window owns; in a terminal that set no owner, or
    // hides its console, nothing says which window it is.
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetClassNameW")] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
    public static int PointerOver() {
      IntPtr own = GetAncestor(GetConsoleWindow(), 3u); POINT p; var name = new System.Text.StringBuilder(64);   // 3 GA_ROOTOWNER, 2 GA_ROOT
      if (!IsWindowVisible(own) || GetClassName(own, name, name.Capacity) == 0 || name.ToString() == "PseudoConsoleWindow" || !GetCursorPos(out p)) return -1;
      return GetAncestor(WindowFromPoint(p), 2u) == own ? 1 : 0;
    }
  }
  public static class Con {
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr GetStdHandle(int n);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetConsoleMode(IntPtr h, out uint m);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetConsoleMode(IntPtr h, uint m);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetNumberOfConsoleInputEvents(IntPtr h, out uint n);
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode, EntryPoint = "ReadConsoleInputW")] static extern bool ReadConsoleInput(IntPtr h, [Out] INPUT_RECORD[] b, uint len, out uint read);
    static IntPtr In { get { return GetStdHandle(-10); } }
    public static long Enable() {   // returns the old mode, or -1
      uint m; if (!GetConsoleMode(In, out m)) return -1;
      uint n = (m | 0x10u | 0x80u) & ~0x40u;
      return SetConsoleMode(In, n) ? (long)m : -1;
    }
    public static void Restore(long m) { if (m >= 0) SetConsoleMode(In, (uint)m | 0x80u); }
    public static Ev[] Read() {
      var list = new List<Ev>(); uint n;
      if (!GetNumberOfConsoleInputEvents(In, out n) || n == 0) return list.ToArray();
      var buf = new INPUT_RECORD[Math.Min(n, 64u)]; uint got;
      if (!ReadConsoleInput(In, buf, (uint)buf.Length, out got)) return list.ToArray();
      for (int i = 0; i < got; i++) { Ev e = ConvertRecord(buf[i]); if (e != null) list.Add(e); }
      return list.ToArray();
    }
    // One console record as ctop's event, or null for a record that is no command.
    public static Ev ConvertRecord(INPUT_RECORD r) {
      if (r.EventType == 2)
        return new Ev { Kind = 2, X = r.Mouse.X, Y = r.Mouse.Y, Buttons = r.Mouse.dwButtonState, Flags = r.Mouse.dwEventFlags };
      if (r.EventType != 1) return null;
      ushort vk = r.Key.wVirtualKeyCode;
      bool altKey = vk == 0x12 || vk == 0xa4 || vk == 0xa5;
      if (r.Key.bKeyDown == 0) {
        // Alt+numpad, an IME and some pastes deliver the finished character on Alt's release, with no key-down
        if (!altKey || r.Key.UnicodeChar == 0) return null;
        return new Ev { Kind = 1, Vk = 0, Ch = (char)r.Key.UnicodeChar, Repeat = 1 };
      }
      // a modifier or lock key on its own: Shift, Ctrl, Alt, Caps/Num/Scroll Lock, left and right variants
      if ((vk >= 0x10 && vk <= 0x12) || vk == 0x14 || vk == 0x90 || vk == 0x91 || (vk >= 0xa0 && vk <= 0xa5)) return null;
      if ((r.Key.dwControlKeyState & 0x3u) != 0) {
        // the digits of Alt+numpad composition (and numpad navigation keys with NumLock off) are no commands
        if (vk >= 0x60 && vk <= 0x69) return null;
        if ((r.Key.dwControlKeyState & 0x100u) == 0 && (vk == 0x0c || vk == 0x2d || (vk >= 0x21 && vk <= 0x28))) return null;
      }
      return new Ev { Kind = 1, Vk = vk, Ch = (char)r.Key.UnicodeChar, Ctrl = r.Key.dwControlKeyState, Repeat = Math.Max(1, (int)r.Key.wRepeatCount) };
    }
  }
}
'@
# The compiled console helper's DLL: named by a hash of the source (String.GetHashCode is randomized per
# process in .NET Core) and by the runtime, since a DLL PowerShell 7 compiled doesn't load in Windows
# PowerShell 5.1 ("Unable to load one or more of the requested types", measured 2026-11-13).
function Get-ConDllPath {
  $h = Get-SourceTag $script:ConSrc
  Join-Path $ConfigDir "ctop-con-$h-$(Get-DllRuntime).dll"
}
# The 8 hex digits in a helper DLL's name: the start of its source's SHA-256, through Get-BytesHash, which falls
# back to the CryptoServiceProvider class where a FIPS policy refuses SHA256.Create() on Windows PowerShell 5.1
# (without it the name would throw there, CtopJson would be compiled in memory on every start, and CtopCon not
# at all).
function Get-SourceTag([string]$src) {
  $b = [Text.Encoding]::UTF8.GetBytes($src)
  $h = Get-BytesHash $b $b.Length
  if (-not $h) { throw 'no SHA-256 here' }
  [BitConverter]::ToString([Convert]::FromBase64String($h), 0, 4) -replace '-'
}
# The runtime in a helper DLL's name: 'desktop' (Windows PowerShell 5.1), or 'core' and .NET's major version
# (PowerShell 7.4 runs on .NET 8, 7.6 on .NET 10, and a DLL compiled on a newer .NET does not load on an older).
function Get-DllRuntime { if ($PSVersionTable.PSEdition -eq 'Core') { "core$([Environment]::Version.Major)" } else { 'desktop' } }
# Loads $typeName from the DLL $dll, compiling $src into it first when it is not there; $true when loaded.
# Compiled under a name of its own and renamed into place (Import-ConType says why). Every path is taken
# literally: Add-Type reads -OutputAssembly and -Path as wildcards, so a config folder with [ or ] in its name
# would never keep a DLL and would compile on every start; the DLL is compiled from
# inside the folder under a plain name. One that is there but damaged (no assembly, or one that does not load) is
# compiled again and replaced; one that can't be replaced (in use), or can't be opened for the moment, is left.
# A compile that leaves no DLL is not tried again. $refs: assemblies the source needs beyond the defaults.
# $noWrite (a snapshot): only an existing DLL is loaded, and nothing is compiled, renamed or deleted.
function Import-HelperDll([string]$src, [string]$dll, [string]$prefix, [string]$typeName, [string[]]$refs = @(), [switch]$noWrite) {
  $dir = Split-Path -Parent $dll; $cannot = $false
  for ($try = 0; $try -lt 4; $try++) {
    # Read once, then loaded from those bytes: the file is touched by that one read and never held after it. A DLL
    # that can't be read for the moment (another program holding it: an IOException) may well be whole, and is
    # waited for, not deleted. Damaged is what .NET says is no assembly (BadImageFormatException), or an assembly
    # without the type: compiled again. Not checked by its path and then loaded from it (LoadFrom): a program
    # taking it between the two would make the load fail, which would be taken for damage; and an assembly
    # without the type, loaded from its path, would hold its own file, which could then never be replaced.
    $missing = -not [IO.File]::Exists($dll); $bad = $false; $bytes = $null
    if (-not $missing) { try { $bytes = [IO.File]::ReadAllBytes($dll) } catch { } }   # held, denied, or gone: not damage
    if ($null -ne $bytes) {
      try { $null = [Reflection.Assembly]::Load($bytes); if ($typeName -as [type]) { return $true }; $bad = $true } catch {
        $x = $_.Exception; while ($x.InnerException) { $x = $x.InnerException }
        $bad = $x -is [BadImageFormatException]
      }
    }
    if ($noWrite) { return $false }
    if (-not $missing -and -not $bad) { Start-Sleep -Milliseconds (50 * ($try + 1)); continue }   # can't be opened for the moment, or gone
    if ($cannot) { break }   # compiling again would fail the same way
    # A damaged DLL goes only as the one compiled here takes its place. By then another ctop may have put a whole one there:
    # as good, and nothing is lost by that. Where nothing compiles, neither is ever taken away.
    $name = "$prefix-tmp-$PID-" + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.dll'
    $tmp = Join-Path $dir $name
    $pushed = $false; $cannot = $true
    try {
      # from inside the folder (entered literally), under a name with no wildcard in it: Add-Type reads
      # -OutputAssembly as a wildcard path, so a folder with [ or ] (and a temp folder with them too) would
      # never get a DLL
      Push-Location -LiteralPath $dir -ErrorAction Stop; $pushed = $true
      $opt = if ($PSVersionTable.PSEdition -eq 'Core') { @{ CompilerOptions = '/optimize+' } } else { @{} }   # (5.1 has no such option, and needs none)
      Add-Type -TypeDefinition $src -OutputAssembly $name -OutputType Library -ReferencedAssemblies $refs @opt -ErrorAction Stop
      Pop-Location; $pushed = $false; $cannot = -not [IO.File]::Exists($tmp)
      # not Move-Over: on 5.1 it needs one of these DLLs itself
      try { if ($bad) { [IO.File]::Replace($tmp, $dll, [NullString]::Value) } else { [IO.File]::Move($tmp, $dll) }; Remove-OldConDlls $dll $prefix } catch { }   # lost the race: the winner's DLL is there
    } catch { }
    finally { if ($pushed) { Pop-Location }; if ([IO.File]::Exists($tmp)) { try { [IO.File]::Delete($tmp) } catch { } } }
  }
  return [bool]($typeName -as [type])
}
# Deletes the helper DLLs of other sources for this runtime, and those whose name lacks the runtime. The other
# runtime's are left alone: deleting them would make PowerShell 7 and 5.1 recompile on every switch. One that a
# running process loaded from its path is locked, and stays (ctop itself loads a copy of its bytes). $prefix:
# ctop-con (CtopCon) or ctop-json (CtopJson, the transcript reader).
function Remove-OldConDlls([string]$keep, [string]$prefix = 'ctop-con') {
  $ed = if ($keep -match '-(core\d*|desktop)\.dll$') { $Matches[1] } else { return }
  $old = [datetime]::UtcNow.AddMinutes(-10)
  $p = [regex]::Escape($prefix)
  Get-ChildItem -LiteralPath (Split-Path -Parent $keep) -Filter "$prefix-*.dll" -File -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -ne $keep -and ($_.Name -match "^$p-[0-9A-Fa-f]{8}(-$ed)?\.dll$" -or
                   ($ed -match '^core\d' -and $_.Name -match "^$p-[0-9A-Fa-f]{8}-core\.dll$") -or   # the older name, without .NET's version
                   ($_.Name -like "$prefix-tmp-*.dll" -and $_.LastWriteTimeUtc -lt $old)) } |   # a compile killed before its rename
    Remove-Item -Force -ErrorAction SilentlyContinue
}
# Loads CtopCon (Windows only); $true when it is loaded. Compiled once to a DLL beside the caches: compiling
# on every start would cost ~1 s. Compiled under a name of its own, then renamed into place, so ctops starting
# together never write the shared DLL at once: else one would lose and find no helper (in 2 to 7 of 8 Windows
# PowerShell 5.1 processes started at once). A ctop that
# loses the rename loads the winner's DLL, which a rename only ever shows whole. ctop.ps1 stands alone: with no
# config folder to keep the DLL in (a machine with only VS Code and Copilot has no ~/.claude), one it can't write,
# or a snapshot that finds none there, CtopCon is compiled in memory (that ~1 s at each such start) rather than
# not loaded, which would leave no mouse. No folder is created.
function Import-ConType {
  if ('CtopCon.Con' -as [type]) { return $true }
  if (-not ($IsWindows -or $env:OS -eq 'Windows_NT')) { return $false }
  $dll = $null
  try { if ($ConfigDir -and (Test-Path -LiteralPath $ConfigDir -PathType Container)) { $dll = Get-ConDllPath } } catch { }
  if ($dll -and (Import-HelperDll $script:ConSrc $dll 'ctop-con' 'CtopCon.Con' -noWrite:([bool]$script:ReadOnly))) { return $true }
  try { Add-Type -TypeDefinition $script:ConSrc -ErrorAction Stop } catch { }
  return [bool]('CtopCon.Con' -as [type])
}
# ---- the session a VS Code window shows (Windows) ---------------------------------------
# VS Code names each window after its active tab: "<tab label> - <folder> - Visual Studio Code". A Claude Code
# session open as an editor tab is labeled with its title, cut to its first 24 characters and "…" when longer
# (seen on Windows on 14 and 15 Dec 2026). A window whose label is a listed VS Code session's whole title or
# name, or that cut, with the session's folder as its folder, shows that session: ctop marks its row (◆ or ◇ in
# STATE), f puts the cursor on the session the VS Code window used last shows, and when that window comes to show
# another session the cursor moves there once. Exact only: with a file tab active the label is the file's name, and
# a prefix match would mark a session titled after that file while you read it. One label that fits two sessions
# marks neither. Copilot chats are not matched: their tab labels were not seen.
# The titles of VS Code's windows, last used first; $null where they can't be read (not Windows, no helper).
function Get-CodeWindowTitles {
  if (-not ($IsWindows -or $env:OS -eq 'Windows_NT')) { return $null }
  try { if (-not (Import-ConType)) { return $null }; return ,@([CtopCon.Win]::Titles('Code.exe')) } catch { return $null }
}
# A window title as its tab label and folder, split from the right (a session title can hold " - "); $null when it
# is not "<label> - <folder> - Visual Studio Code" (a window with no folder open, say).
function ConvertFrom-CodeTitle([string]$title) {
  $suffix = ' - Visual Studio Code'
  if (-not $title -or -not $title.EndsWith($suffix, [StringComparison]::Ordinal)) { return $null }
  $rest = $title.Substring(0, $title.Length - $suffix.Length)
  $i = $rest.LastIndexOf(' - ', [StringComparison]::Ordinal)
  if ($i -lt 1) { return $null }
  @{ Label = $rest.Substring(0, $i); Folder = $rest.Substring($i + 3) }
}
# Is $label what VS Code's tab shows for a session titled $title: the whole title, or past 24 characters, the
# first 24 and "…"?
function Test-CodeLabel([string]$label, [string]$title) {
  if (-not $title -or -not $label) { return $false }
  if ($label -ceq $title) { return $true }
  $title.Length -gt 24 -and $label -ceq ($title.Substring(0, 24) + [char]0x2026)
}
# A row a VS Code window can show: a live Claude Code session started by its VS Code extension (not a subagent,
# a job, a gone session or another agent's chat).
function Test-CodeCandidate($r) {
  -not $r._Gone -and -not $r._Parent -and -not $r._Job -and -not [string]$r._Agent -and [string]$r.VIA -eq 'vscode'
}
# What VS Code's windows show, against the rows. Marked: the ids of the sessions some window shows. Front: the id
# the window used last shows, or ''. Why: when Front is '', what f says. $titles: the windows' titles, last used
# first, or $null where they can't be read.
function Find-CodeSessions($titles, [object[]]$rows) {
  if ($null -eq $titles) { return @{ Marked = @(); Front = ''; Why = 'f works on Windows only: it reads the titles of VS Code''s windows' } }
  $titles = @($titles)
  if (-not $titles.Count) { return @{ Marked = @(); Front = ''; Why = 'no VS Code window is open' } }
  $cands = @(foreach ($r in $rows) { if (Test-CodeCandidate $r) { $r } })
  $marked = [System.Collections.Generic.List[string]]::new(); $front = ''; $why = ''
  for ($w = 0; $w -lt $titles.Count; $w++) {
    $t = ConvertFrom-CodeTitle ([string]$titles[$w])
    $hits = [System.Collections.Generic.List[string]]::new(); $dirs = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($t) {
      foreach ($r in $cands) {
        $dir = $(if ($r._LaunchCwd) { [string]$r._LaunchCwd } else { [string]$r.CWD }).TrimEnd('\', '/')
        $leaf = @($dir -split '[\\/]')[-1]   # either separator: the folder's own name wherever the path was written
        if (-not [string]::Equals($leaf, $t.Folder, [StringComparison]::OrdinalIgnoreCase)) { continue }
        [void]$dirs.Add($dir)
        if ((Test-CodeLabel $t.Label ([string]$r.TITLE)) -or (Test-CodeLabel $t.Label ([string]$r.NAME))) {
          $id = [string]$r._SessionId; if (-not $hits.Contains($id)) { $hits.Add($id) }
        }
      }
    }
    # two folders of the window's folder name with sessions listed: the title can't say which one it is
    if ($dirs.Count -gt 1) {
      if ($w -eq 0) { $why = "sessions in two folders named $(Get-PlainSessionText $t.Folder) are listed here: ctop can't tell which the VS Code window used last shows" }
      continue
    }
    if ($hits.Count -eq 1) {
      if (-not $marked.Contains($hits[0])) { $marked.Add($hits[0]) }
      if ($w -eq 0) { $front = $hits[0] }
    }
    elseif ($w -eq 0) {
      $why = if ($hits.Count) { 'two sessions listed here fit the tab of the VS Code window used last: neither is taken' }
             else { 'the VS Code window used last shows no Claude Code session listed here (a file, or a tab ctop can''t match)' }
    }
  }
  @{ Marked = $marked.ToArray(); Front = $front; Why = $why }
}
# Once a frame, by whoever builds frames: reads the windows' titles (only while a session started in VS Code is
# listed; ~1 ms), marks the rows they show (_Focus), and notes what f goes to (CodeFront, CodeWhy). Every frame, not
# every roster poll: f acts on the frame drawn after it was pressed, which must have seen a tab you just switched to,
# and a switch made while a peek is open must be seen while it is open. When the window used last comes to show
# another session than the last one it was seen to show, Follow gets a new Seq: the display moves the cursor there
# once. A file tab in between, a rename (the same session), other windows and a switch seen while a peek is open
# ($script:PeekId: the view this frame draws) move nothing; nor does the first session seen. $read: what reads the
# titles.
function Update-CodeFocus([object[]]$rows, [scriptblock]$read = $script:ReadCodeWindows) {
  # (a cheap test first: a long history is hundreds of gone rows, and a frame costs per row)
  $cands = @(foreach ($r in $rows) { if (-not $r._Gone -and [string]$r.VIA -eq 'vscode' -and (Test-CodeCandidate $r)) { $r } })
  if (-not $cands.Count -or -not $read) { $script:CodeFront = ''; $script:CodeWhy = 'no session started in VS Code is listed here'; return }
  $m = Find-CodeSessions (& $read) $cands
  if ($m.Marked.Count) {
    foreach ($r in $cands) {
      $id = [string]$r._SessionId
      if ($m.Marked -contains $id) { $r | Add-Member -NotePropertyName _Focus -NotePropertyValue $(if ($id -ceq $m.Front) { [string][char]0x25C6 } else { [string][char]0x25C7 }) -Force }
    }
  }
  if ($m.Front) {
    if ($script:CodeLast -and $m.Front -ne $script:CodeLast -and -not $script:PeekId) {
      $script:FollowN = [int]$script:FollowN + 1
      $script:Follow = @{ Seq = "$PID-$($script:FollowN)"; Id = $m.Front }
    }
    $script:CodeLast = $m.Front
  }
  $script:CodeFront = $m.Front; $script:CodeWhy = $m.Why
}
# a snapshot reads no windows: it would compile the helper for a mark nobody can act on
$script:ReadCodeWindows = if ($Snapshot) { $null } else { ${function:Get-CodeWindowTitles} }
function Enable-Mouse {
  if ($NoMouse -or -not ($IsWindows -or $env:OS -eq 'Windows_NT')) { return }
  try {
    if (-not (Import-ConType)) { $script:Mouse = $false; return }
    $old = [CtopCon.Con]::Enable()
    if ($old -ge 0) { $script:ConModeOld = $old; $script:Mouse = $true }
  } catch { $script:Mouse = $false }
}
function Disable-Mouse { if ($null -ne $script:ConModeOld) { try { [CtopCon.Con]::Restore($script:ConModeOld) } catch {} } }
# One queue for keys and mouse: Next-Input returns a ConsoleKeyInfo, a CtopCon.Ev (mouse), or $null.
$script:InQ = [System.Collections.Generic.Queue[object]]::new()
# A console key record as a ConsoleKeyInfo, or $null. ConsoleKey names only some key codes, and casting any
# other (a lone Alt is 18) throws, which stopped ctop: such a key keeps its character with key None, or is
# dropped when it has none.
function ConvertFrom-ConsoleKeyEvent($e) {
  $vk = [int]$e.Vk
  $key = [Enum]::ToObject([ConsoleKey], 0)
  if ([Enum]::IsDefined([ConsoleKey], $vk)) { $key = [ConsoleKey]$vk }
  elseif ([char]$e.Ch -eq [char]0) { return $null }
  [ConsoleKeyInfo]::new([char]$e.Ch, $key, (($e.Ctrl -band 0x10) -ne 0), (($e.Ctrl -band 0x3) -ne 0), (($e.Ctrl -band 0xC) -ne 0))
}
function Add-ConsoleInputEvents($events) {
  foreach ($e in $events) {
    if ($e.Kind -eq 1) {
      $ki = ConvertFrom-ConsoleKeyEvent $e
      if ($null -eq $ki) { continue }
      for ($r = 0; $r -lt [math]::Min($e.Repeat, 10); $r++) { $script:InQ.Enqueue($ki) }
    } else { $script:InQ.Enqueue($e) }
  }
}
function Next-Input {
  $held = 0
  if ($script:ThemeAsk) { Add-WaitingInput; $held = Read-TerminalReply }
  elseif ($script:InQ.Count -eq 0) { Add-WaitingInput }
  if ($script:InQ.Count -gt $held) { return $script:InQ.Dequeue() }
  return $null
}
# A key that opens a page, held down or pressed again while ctop was busy, opens it once: its repeats are not for that page, though the
# pointer moved between them (a page takes only the wheel). What was typed after them is.
function Skip-Repeats([ConsoleKeyInfo]$k) {
  Add-WaitingInput
  while ($script:InQ.Count) {
    $n = $script:InQ.Peek()
    if ($(if ($n -is [ConsoleKeyInfo]) { $n.KeyChar -cne $k.KeyChar } else { Get-WheelNotches $n })) { return }
    $null = $script:InQ.Dequeue()
  }
}
function Add-WaitingInput {
  if ($script:Mouse) { Add-ConsoleInputEvents ([CtopCon.Con]::Read()); return }
  while ([Console]::KeyAvailable) { $script:InQ.Enqueue([Console]::ReadKey($true)) }
}
# ---- dark or light: the terminal's background color ---------------------------------------
# OSC 11 with a ? asks for it, and a terminal that knows answers "ESC ] 11 ; rgb:RRRR/GGGG/BBBB" and BEL or ESC \.
# "ESC [ c" (DA1), asked right after, is one nearly every terminal answers, so one that ignores the first question
# does not cost the whole wait. Both answers arrive as typed keys, and c, d and f in them are ctop's own keys:
# while an answer may still come, Read-TerminalReply takes it out of the queue, however late or in whatever order.
$script:ThemeAsk = $null   # while an answer may come: @{ Sw; Color; Da; Held; HeldSw }
$script:ThemeWaitMs = 300; $script:ThemeListenMs = 10000
function Get-BackgroundTheme([string]$spec) {
  if ($spec -notmatch '^rgba?:([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})(/|$)') { return $null }
  $v = foreach ($hex in $Matches[1], $Matches[2], $Matches[3]) { [Convert]::ToInt32($hex, 16) / ([math]::Pow(16, $hex.Length) - 1) }
  if (0.299 * $v[0] + 0.587 * $v[1] + 0.114 * $v[2] -gt 0.5) { 'light' } else { 'dark' }
}
# Takes the terminal's answers out of the queue and applies the theme. Returns how many keys at the queue's end
# may be the start of an answer still arriving. A lone Esc is held 100 ms: it may be the key. More of an answer is held
# until its end comes, or dropped when ctop stops listening; a key typed inside one is lost with it. Once a
# lone Esc was let go, an answer is known without it; until then [ and ] alone are ctop's keys.
function Read-TerminalReply {
  $ask = $script:ThemeAsk
  $items = $script:InQ.ToArray(); $text = [Text.StringBuilder]::new(); $owner = [Collections.Generic.List[int]]::new()
  for ($i = 0; $i -lt $items.Count; $i++) {
    $k = $items[$i]
    if ($k -isnot [ConsoleKeyInfo]) { continue }
    # on Linux and macOS .NET reads ESC and the character after it as one key, Alt with that character
    if ($k.Modifiers -eq [ConsoleModifiers]::Alt -and $k.KeyChar -ne [char]27) { $null = $text.Append([char]27); $owner.Add($i) }
    $null = $text.Append($k.KeyChar); $owner.Add($i)
  }
  $t = $text.ToString(); $drop = @{}; $hold = @{}
  $esc = if ($ask.EscOut) { '\x1b?' } else { '\x1b' }
  # the \ that ends an answer can come without its ESC: .NET on Linux drops it when nothing follows
  foreach ($m in [regex]::Matches($t, "$esc\]11;([^\x07\x1b\\]*)(?:\x07|\x1b?\\)|$esc\[\?[^c\x1b]*c")) {
    for ($j = $m.Index; $j -lt $m.Index + $m.Length; $j++) { $drop[$owner[$j]] = $true }
    if ($m.Groups[1].Success) { $ask.Color = $true; Set-Theme (Get-BackgroundTheme $m.Groups[1].Value) } else { $ask.Da = $true }
  }
  $part = [regex]::Match($t, "(?:\x1b|$esc\](?:1(?:1(?:;[^\x07\x1b\\]*\x1b?)?)?)?|$esc\[(?:\?[^c\x1b]*)?)`$")
  $over = ($ask.Color -and $ask.Da) -or $ask.Sw.ElapsedMilliseconds -gt $script:ThemeListenMs
  $lone = $part.Value.Equals("$([char]27)")   # not -ceq: on PowerShell 7 a bare Esc is -ceq to an empty string
  if ($over) {
    $script:ThemeAsk = $null
    if ($part.Success -and -not $lone) { for ($j = $part.Index; $j -lt $t.Length; $j++) { $drop[$owner[$j]] = $true } }
  }
  elseif ($part.Success) {
    if (-not $part.Value.Equals($ask.Held)) { $ask.Held = $part.Value; $ask.HeldSw = [Diagnostics.Stopwatch]::StartNew() }
    if (-not $lone -or $ask.HeldSw.ElapsedMilliseconds -le 100) {
      for ($j = $part.Index; $j -lt $t.Length; $j++) { $hold[$owner[$j]] = $true }
    } else { $ask.EscOut = $true }
  } else { $ask.Held = '' }
  if ($drop.Count -or $hold.Count) {
    $script:InQ.Clear()
    for ($i = 0; $i -lt $items.Count; $i++) { if (-not $drop[$i] -and -not $hold[$i]) { $script:InQ.Enqueue($items[$i]) } }
    for ($i = 0; $i -lt $items.Count; $i++) { if ($hold[$i]) { $script:InQ.Enqueue($items[$i]) } }
  }
  return $hold.Count
}
function Find-Theme {
  if ($Theme -ne 'auto' -or -not $script:Color -or $env:TERM -in 'linux', 'dumb') { return }
  try {
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return }
    $null = [Console]::KeyAvailable   # .NET readies the terminal for keys first, so the answer is not echoed
    $script:ThemeAsk = @{ Sw = [Diagnostics.Stopwatch]::StartNew(); Color = $false; Da = $false; Held = ''; HeldSw = $null }
    $e = [char]27
    [Console]::Write("$e]11;?$e\$e[c"); [Console]::Out.Flush()
    while ($script:ThemeAsk -and -not $script:ThemeAsk.Color -and -not $script:ThemeAsk.Da -and $script:ThemeAsk.Sw.ElapsedMilliseconds -lt $script:ThemeWaitMs) {
      Start-Sleep -Milliseconds 10
      Add-WaitingInput
      $null = Read-TerminalReply
    }
  } catch { Write-SwallowedErrors }
  Write-Trace "theme: $($script:ThemeNow)"
}
function Key-Of([string]$what) {
  switch ($what) {
    '↑'      { [ConsoleKeyInfo]::new([char]0,  [ConsoleKey]::UpArrow,   $false, $false, $false) }
    '↓'      { [ConsoleKeyInfo]::new([char]0,  [ConsoleKey]::DownArrow, $false, $false, $false) }
    'PgUp'   { [ConsoleKeyInfo]::new([char]0,  [ConsoleKey]::PageUp,    $false, $false, $false) }
    'PgDn'   { [ConsoleKeyInfo]::new([char]0,  [ConsoleKey]::PageDown,  $false, $false, $false) }
    'Enter'  { [ConsoleKeyInfo]::new([char]13, [ConsoleKey]::Enter,     $false, $false, $false) }
    'Escape' { [ConsoleKeyInfo]::new([char]27, [ConsoleKey]::Escape,    $false, $false, $false) }
    default  { [ConsoleKeyInfo]::new([char]$what, [ConsoleKey]([int][char]$what.ToUpper()), $false, $false, $false) }
  }
}
# A wheel event's notches, up positive (MOUSE_WHEELED: the high word of the button state is the signed delta,
# 120 a notch); a part of a notch (a touchpad) counts as one. 0 for any other mouse event.
function Get-WheelNotches($e) {
  if (-not ($e.Flags -band 4)) { return 0 }
  $hw = [int](($e.Buttons -shr 16) -band 0xFFFF); $delta = if ($hw -ge 0x8000) { $hw - 0x10000 } else { $hw }   # [int16]65416 throws in PowerShell
  if ($delta -eq 0) { return 0 }
  $n = [math]::Max(1, [math]::Floor([math]::Abs($delta) / 120))
  return [int]$(if ($delta -gt 0) { $n } else { -$n })
}
# ---- pages: help (h) and the closed-sessions log (x) -------------------------------------
# Both are longer than a window. Any key pages forward, and closes on the last page; q and Esc close. The wheel
# (Windows, mouse on) moves $WheelLines lines a notch, ↑/↓ a line, PgUp/PgDn a page, and none of them closes:
# where the mouse is off, a terminal sends the wheel as ↑/↓. Clicks and pointer moves do nothing here.
$script:WheelLines = 3
# One input against a page showing $per of $count lines from line $top (0-based): @{ Top; Close }, or $null
# for an input that changes nothing.
function Step-Pager([int]$top, [int]$per, [int]$count, $inp) {
  $last = [math]::Max(0, $count - $per)   # the top line of the last page
  $to = { param([int]$t) @{ Top = [math]::Min($last, [math]::Max(0, $t)); Close = $false } }
  if ($inp -isnot [ConsoleKeyInfo]) {
    $n = Get-WheelNotches $inp
    if (-not $n) { return $null }
    return & $to ($top - $n * $script:WheelLines)
  }
  if ($inp.KeyChar -eq 'q' -or $inp.Key -eq [ConsoleKey]::Escape) { return @{ Top = $top; Close = $true } }
  switch ($inp.Key) {
    ([ConsoleKey]::UpArrow)   { return & $to ($top - 1) }
    ([ConsoleKey]::DownArrow) { return & $to ($top + 1) }
    ([ConsoleKey]::PageUp)    { return & $to ($top - $per) }
    ([ConsoleKey]::PageDown)  { return & $to ($top + $per) }
  }
  if ($top -ge $last) { return @{ Top = $top; Close = $true } }
  return & $to ($top + $per)
}
# Shows the lines $page gives, a window at a time (three rows kept for the footer and a margin, while there are rows enough), until
# closed. A new theme makes them anew, a new width wraps them anew, and at every size the window is where the reader scrolled to.
function Show-Pager([scriptblock]$page) {
  $top = 0; $drawn = $null; $size = $null; $made = $null; $cells = $null
  # where the reader scrolled to last, as the page was then: sought from the last size instead, it would creep up in a drag, and be lost
  # in a window tall enough for all of it
  $read = $null
  while ($true) {
    $w = try { Get-WindowWidth } catch { 0 }; $h = Get-WindowHeight
    if ($size -and "${w}x$h" -ne $size) { Clear-Screen; $drawn = $null }   # the terminal reflowed the old lines
    $size = "${w}x$h"
    if ($made -cne "$script:ThemeNow" -or $cells -ne $w - 1) {
      if ($made -cne "$script:ThemeNow") { $made = "$script:ThemeNow"; $text = @(& $page) }
      $cells = $w - 1; $drawn = $null
      $shown = Wrap-Page $text $cells; $lines = $shown.Lines
    }
    if ($read -and -not $drawn) { $top = Find-SameText $read.Page $read.Line $shown }
    $per = [math]::Max(1, [math]::Min($h - 1, [math]::Max(4, $h - 3)))   # never more than Write-Frame draws
    $top = [math]::Min($top, [math]::Max(0, $lines.Count - $per))   # the window grew
    if ($drawn -ne "$top/$per") {
      $end = [math]::Min($lines.Count, $top + $per)
      $foot = Fit-Hints @(
        @{ Text = " lines $($top + 1)-$end of $($lines.Count) "; Drop = 1 }
        if ($lines.Count -gt $per) { @{ Text = ' wheel ↑/↓ PgUp/PgDn: scroll '; Drop = 3 } }
        @{ Text = if ($end -lt $lines.Count) { ' space: next page ' } else { ' space: close ' }; Drop = 2 }
        @{ Text = ' q: close '; Drop = 0 }   # not any key: those that scroll never close
      ) $cells
      Write-Frame $lines.GetRange($top, $end - $top).ToArray() $foot.Line
      $drawn = "$top/$per"
    }
    $inp = Next-Input
    if ($null -eq $inp) { Start-Sleep -Milliseconds 30; continue }   # a resize redraws on the next pass
    $s = Step-Pager $top $per $lines.Count $inp
    if (-not $s) { continue }
    if ($s.Close) { return }
    if ($s.Top -ne $top) { $top = $s.Top; $read = @{ Page = $shown; Line = $top } }
  }
}
# A mouse event, as what it means here: @{ Select = <row ordinal> } or @{ Key = ConsoleKeyInfo } (the wheel: with its
# Notches, which scroll an open peek first: Step-Wheel) or $null.
#   left click on a row: select it (on the already selected row: open its peek); double-click: peek
#   wheel: one row per notch; click a key of the bottom line ($clicks: Get-ClickCells): that key; in peek, a click closes it
function Resolve-Mouse($e, [object[]]$clicks, [bool]$inPeek, [int]$selOrd) {
  $y = $e.Y - $(try { [Console]::WindowTop } catch { 0 })
  $n = Get-WheelNotches $e
  if ($n) { return @{ Notches = $n; Key = (Key-Of $(if ($n -gt 0) { '↑' } else { '↓' })) } }
  if ($e.Flags -band 4) { return $null }   # a wheel event with no delta
  $left = ($e.Buttons -band 1) -ne 0
  $dbl  = ($e.Flags -band 2) -ne 0
  if (-not $left -or ($e.Flags -band 1)) { return $null }   # release, other buttons, plain moves
  if ($inPeek) { if ($dbl) { return $null }; return @{ Key = (Key-Of 'Escape') } }
  $h = try { (Get-WindowHeight) } catch { 0 }
  if ($y -eq $h - 1) {
    foreach ($k in $clicks) { if ($e.X -ge $k.X -and $e.X -lt $k.X + $k.W) { return @{ Key = (Key-Of $k.Press) } } }
    return $null
  }
  # by Count: PowerShell reads a one-element map, [0] (one row of one line), as false
  if ($null -eq $script:BodyMap -or @($script:BodyMap).Count -eq 0 -or $y -lt $script:BodyY0) { return $null }
  $i = $y - $script:BodyY0
  if ($i -ge $script:BodyMap.Count) { return $null }
  $ord = $script:BodyMap[$i]
  if ($ord -lt 0) { return $null }
  if ($dbl) { return @{ Select = $ord; Key = (Key-Of 'Enter') } }
  if ($ord -eq $selOrd) { return @{ Key = (Key-Of 'Enter') } }
  return @{ Select = $ord }
}

# ---- the hover line ----------------------------------------------------------------
# With the mouse on (Windows), the console reports pointer moves. The footer then shows the cell under the
# pointer in full, and what its column means, in the help screen's own words: a tooltip, in a console.
# The column of $cols, those drawn, under cell $x of row $r; $null on a gap between columns or past the end.
function Get-ColumnAt([int]$x, $r, [object[]]$cols) {
  $ni = Find-MergedName $cols $r
  for ($k = 0; $k -lt $cols.Count; $k++) {
    $last = if ($k -eq $ni) { $cols[$k + 1] } else { $cols[$k] }
    if ($x -ge $cols[$k].X -and $x -lt $last.X + $last.Width) { return $cols[$k] }
  }
  return $null
}
function Get-ColumnMeaning([string]$name) {
  foreach ($column in (Get-ColumnDescriptions)) {
    if ([string]::Equals($column.Name, $name, [StringComparison]::OrdinalIgnoreCase)) {
      return ($column.Meaning -join ' ').Trim()
    }
  }
  return $null
}
# ---- the auto-compact ceiling (CTX's second line) -------------------------------------------------
# The documented rule (code.claude.com/docs/en/model-config, "Extended context", "Turn off 1M context",
# "Set the auto-compact window" and "Default auto-compact thresholds", read 2026-11-13 and again 2026-11-22).
# With no window set, a model with a native 1M window (Fable, Sonnet 5+, Haiku 5.5, Opus 4.7+; and Mythos,
# taken as Fable: the docs name Fable only, and the API's model list gives Mythos the same 1M) compacts at
# about 967K at the latest, and that is what CTX shows (the owner's choice, 2026-12-21). Since Claude Code 2.1.334
# the default is a 400K window, compacted at about 367K, or later in some sessions (read 2026-12-21);
# Opus/Sonnet 4.6 reach 1M only through their [1m] variant (an ID ending in [1m]), and compact at its context
# limit, 1M; without [1m] they compact at 200K; with CLAUDE_CODE_DISABLE_1M_CONTEXT=1 every model is held to
# 200K. A window set in CLAUDE_CODE_AUTO_COMPACT_WINDOW wins over the settings files; in the files, the
# highest-precedence one (managed > project local > project > user) that sets a window for the model
# (modelSettings.<model>.autoCompactWindow) or for every model (the top-level autoCompactWindow)
# decides, the model's own over the top-level in one file; "auto" means the default. Any window is capped
# at the model's context window. With automatic compaction off there is no such point: autoCompactEnabled false in the
# highest-precedence file that sets it, or DISABLE_AUTO_COMPACT or DISABLE_COMPACT on, whatever the setting says
# (settings-reference and env-vars, read 2026-12-24).
# The variables: Claude Code writes a settings file's env block into its own environment, over the
# value it inherited from the shell (code.claude.com/docs/en/settings-reference, "How env values interact
# with your shell"), the highest-precedence file's value when several set it. So ctop takes them from the
# settings files' env blocks first, and from its own environment (its best guess at the shell's) only when
# no file sets them; "" in a file cancels the shell's value.
# Not seen by ctop: a --autocompact launch flag, a subagent's own window, idle compaction, the environment
# of the process that started Claude Code (ctop reads its own), whether a project's env block applies yet
# (Claude Code waits for the folder to be trusted), a session told to leave settings files out (--setting-sources),
# and a launch environment the Claude Desktop app builds, which outranks the files.
$script:ClaudeHome = $ConfigDir
$script:ManagedSettingsPath = if ($IsLinux) { '/etc/claude-code/managed-settings.json' }
                              elseif ($IsMacOS) { '/Library/Application Support/ClaudeCode/managed-settings.json' }
                              else { 'C:\Program Files\ClaudeCode\managed-settings.json' }
$script:CeilingCache = [hashtable]::new([StringComparer]::Ordinal)   # settings file path -> @{ At; Write; Data } (re-read when it changes, checked every 5 s)
$script:CeilingGen = 0       # counts changes seen in those files: part of the table's row signature
$script:CeilingFrom = Get-Date   # when it was last emptied
# Write: the file's write time and length ('' when there is no file), set only by a read that succeeded,
# so a file that could not be read (locked, half written, empty or blank, no JSON object) is read again at
# the next check; until then its last good settings stand (none, if it was never read). A file gone is read:
# no settings.
function Read-SettingsFile([string]$path) {
  $now = [datetime]::UtcNow
  $c = $script:CeilingCache[$path]
  if ($c -and ($now - $c.At).TotalSeconds -lt 5) { return $c.Data }
  $data = $null; $write = ''
  try {
    if (Test-Path -LiteralPath $path -PathType Leaf) {
      $i = Get-Item -LiteralPath $path
      $write = "$($i.LastWriteTimeUtc.Ticks)/$($i.Length)"   # the length too: a rewrite can keep the write time
      if ($c -and $c.Write -eq $write) { $data = $c.Data }
      else {
        # only a whole JSON object is settings: an editor rewriting the file leaves it empty or blank for a
        # moment, and that is a read that failed, not a file that sets nothing; {} is one
        $text = [string](Read-SharedText $path)
        if ([string]::IsNullOrWhiteSpace($text)) { throw 'empty or blank (being written?)' }
        # -NoEnumerate (PowerShell 7): without it, [{...}] comes back as its one object and passes for a whole
        # one; 5.1's ConvertFrom-Json, which lacks the switch, hands back the array itself
        $o = if ($PSVersionTable.PSVersion.Major -ge 7) { ConvertFrom-Json -InputObject $text -NoEnumerate } else { $text | ConvertFrom-Json }
        if ($o -isnot [System.Management.Automation.PSCustomObject]) { throw 'no JSON object' }
        $data = ConvertTo-Hashtable $o
      }
    }
  } catch {
    Write-Trace "settings ${path}: $_"
    if ($c) { $c.At = $now; return $c.Data }
    $script:CeilingCache[$path] = @{ At = $now; Write = $null; Data = $null }   # $null: no read yet
    return $null
  }
  if ($c -and $c.Write -ne $write) { $script:CeilingGen++ }   # changed, appeared or went away: rows drawn from it are stale
  $script:CeilingCache[$path] = @{ At = $now; Write = $write; Data = $data }
  return $data
}
# Re-checks every settings file read so far (each at most every 5 s), so a change is seen on the next frame
# even when no row is being formatted; returns the change count. Once an hour it forgets them all, those of folders
# no listed session is in among them: what is still asked for is read again.
function Sync-SettingsFiles {
  if (Test-Waited $script:CeilingFrom 3600) { $script:CeilingCache.Clear(); $script:CeilingFrom = Get-Date; $script:CeilingGen++ }
  # memo entries' keys start with a NUL (compared as a char: String.StartsWith(string) is culture-aware on .NET 5+)
  foreach ($p in @($script:CeilingCache.Keys)) { if ($p[0] -ne [char]0) { [void](Read-SettingsFile $p) } }
  return $script:CeilingGen
}
# A window value as tokens, clamped to 100K..1M; 'auto' -> 'auto'; $null when it is no window. $bareK: a
# bare number from 100 to 1000 means thousands (the command's and the flag's form, not the variable's).
function ConvertTo-WindowTokens($v, [bool]$bareK) {
  if ($null -eq $v) { return $null }
  $t = ([string]$v).Trim()
  if ($t -eq 'auto') { return 'auto' }
  if ($t -notmatch '^(\d+(?:\.\d+)?)\s*([kKmM]?)$') { return $null }
  $n = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture)
  switch -CaseSensitive ($Matches[2].ToLowerInvariant()) { 'k' { $n *= 1000 } 'm' { $n *= 1000000 } default { if ($bareK -and $n -ge 100 -and $n -le 1000) { $n *= 1000 } } }
  return [long][math]::Min(1000000, [math]::Max(100000, $n))
}
# The settings files for a session in $cwd, highest precedence first.
function Get-SettingsFiles([string]$cwd) {
  $s = [string][IO.Path]::DirectorySeparatorChar   # joined as text: Path.Combine throws on a character 5.1 deems invalid
  $files = @($script:ManagedSettingsPath)
  if ($cwd) { $p = $cwd.TrimEnd([char[]]'\/') + $s + '.claude' + $s; $files += ($p + 'settings.local.json'), ($p + 'settings.json') }
  $files += ([string]$script:ClaudeHome).TrimEnd([char[]]'\/') + $s + 'settings.json'
  return $files
}
# A variable as Claude Code would see it: @{ Value; From }, from the highest-precedence settings file whose
# env block sets it, else from ctop's own environment.
function Get-SessionEnv([string]$name, [string[]]$files) {
  foreach ($f in $files) {
    $d = Read-SettingsFile $f
    if ($d -and $d.env -is [hashtable] -and $d.env.ContainsKey($name)) { return @{ Value = [string]$d.env[$name]; From = "$name in the env block of $f" } }
  }
  return @{ Value = [Environment]::GetEnvironmentVariable($name); From = $name }
}
# ctop's own variables that a compaction point goes by, as they are now.
function Get-CompactVars { "$env:CLAUDE_CODE_AUTO_COMPACT_WINDOW|$env:CLAUDE_CODE_DISABLE_1M_CONTEXT|$env:DISABLE_AUTO_COMPACT|$env:DISABLE_COMPACT" }
# What turns automatic compaction off for a session with these settings files, or $null while it is on.
function Get-CompactOff([string[]]$files) {
  foreach ($name in 'DISABLE_AUTO_COMPACT', 'DISABLE_COMPACT') {
    $v = Get-SessionEnv $name $files
    if ([string]$v.Value -in '1', 'true', 'yes', 'on') { return $v.From }
  }
  foreach ($f in $files) {
    $d = Read-SettingsFile $f
    if ($d -and $d.autoCompactEnabled -is [bool]) { return $(if (-not $d.autoCompactEnabled) { "autoCompactEnabled in $f" }) }   # this file decides
  }
}
# @{ Tokens; Source } for a Claude model, @{ Off; Source } where automatic compaction is off, for any, or $null. $ctxK: the
# context seen, in K tokens (a 4.6 model past 200K must be running its [1m] variant). Kept for 5 s, and until a
# settings file or ctop's own variables change: a row's cache key and its CTX cell both ask, and working it out
# reads four files' entries.
function Get-CompactCeiling([string]$model, [string]$cwd, [double]$ctxK) {
  $mk = "`0$model`0$cwd`0$($ctxK -gt 200)`0$(Get-CompactVars)"   # `0: no file path
  $now = [datetime]::UtcNow
  $m = $script:CeilingCache[$mk]
  if ($m -and $m.Gen -eq $script:CeilingGen -and ($now - $m.At).TotalSeconds -lt 5) { return $m.Result }
  $res = Find-CompactCeiling $model $cwd $ctxK
  $script:CeilingCache[$mk] = @{ At = $now; Gen = $script:CeilingGen; Result = $res }
  return $res
}
function Find-CompactCeiling([string]$model, [string]$cwd, [double]$ctxK) {
  $files = Get-SettingsFiles $cwd
  $never = Get-CompactOff $files   # whatever the model is
  if ($never) { return @{ Off = $true; Source = $never } }
  $ext = $model -match '\[1m\]'   # an explicit [1m] ID: the 1M window (case-insensitive, as Claude Code reads it)
  $model = $model -replace '(?i)\[1m\]', ''
  if ($model -match '^(opus|sonnet|haiku|fable|mythos)-') { $model = 'claude-' + $model }   # ctop keeps the short name
  if ($model -notmatch '^claude-') { return $null }
  $canon = $model -replace '-\d{8}$', ''
  $native1M = $canon -match 'fable|mythos|sonnet-([5-9]|\d\d)|haiku-([5-9]|\d\d)|opus-4-([7-9])|opus-([5-9]|\d\d)'
  $off = Get-SessionEnv 'CLAUDE_CODE_DISABLE_1M_CONTEXT' $files
  $off1M = $off.Value -eq '1'
  $window = if ($off1M) { 200000 } elseif ($native1M -or $ext -or $ctxK -gt 200) { 1000000 } else { 200000 }
  $set = $null; $from = ''
  $envW = Get-SessionEnv 'CLAUDE_CODE_AUTO_COMPACT_WINDOW' $files
  $w = ConvertTo-WindowTokens $envW.Value $false
  if ($w -is [long]) { $set = $w; $from = $envW.From }
  else {
    foreach ($f in $files) {
      $d = Read-SettingsFile $f
      if (-not $d) { continue }
      $own = $null
      if ($d.modelSettings -is [hashtable] -and $d.modelSettings[$canon] -is [hashtable]) { $own = ConvertTo-WindowTokens $d.modelSettings[$canon].autoCompactWindow $false }
      $top = ConvertTo-WindowTokens $d.autoCompactWindow $false
      $w = if ($null -ne $own) { $own } else { $top }
      if ($null -eq $w) { continue }
      if ($w -is [long]) { $set = $w; $from = if ($null -ne $own) { "modelSettings.$canon.autoCompactWindow in $f" } else { "autoCompactWindow in $f" } }
      break   # this file decides, even with 'auto'
    }
  }
  if ($null -ne $set) { return @{ Tokens = [long][math]::Min($set, $window); Source = $from } }
  if ($window -eq 1000000 -and $native1M -and -not $off1M) { return @{ Tokens = 967000; Latest = $true; Source = 'the most a 1M window allows; Claude Code''s default is sooner, at about 367K' } }
  if ($window -eq 1000000 -and $ext) { return @{ Tokens = 1000000; Source = 'the model''s [1m] window: its ID asks for extended context' } }
  if ($window -eq 1000000) { return @{ Tokens = 1000000; Source = 'the model''s [1m] window: context past 200K' } }
  $why = if ($off1M) { $off.From -replace '^CLAUDE_CODE_DISABLE_1M_CONTEXT', 'CLAUDE_CODE_DISABLE_1M_CONTEXT=1' } else { 'Claude Code''s default for this model' }
  return @{ Tokens = 200000; Source = $why }
}
function Format-Ceiling([long]$tokens) {
  $k = [math]::Round($tokens / 1000)
  if ($k -ge 1000) { return '/' + ('{0:0.#}' -f ($tokens / 1000000.0)).Replace(',', '.') + 'M' }
  return '/' + $k + 'K'   # 999,500 rounds to 1000K: shown as /1M above, not six characters in CTX's five
}
# The ceiling for a row, or $null: Claude Code rows only (Copilot and Cline compact by their own rules).
# Whether a row can have such a point, known or not: a job has no context, and the other agents' is not known.
function Test-Ceiling($r) { $r._Act -and -not $r._Job -and -not $r._Agent }
function Get-RowCeiling($r) {
  if (-not (Test-Ceiling $r)) { return $null }
  $k = 0.0; [void][double]::TryParse([string]$r._Act.Ctx, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$k)
  # the row's CWD: the transcript's cwd normalized (Git Bash writes /c/dev/x), or the registry's before the
  # transcript has one; '-' on a row that shows none
  $cwd = [string]$r.CWD; if (-not $cwd -or $cwd -eq '-') { $cwd = Normalize-Path ([string]$r._Act.Cwd) }
  Get-CompactCeiling ([string]$r._Act.Model) $cwd $k
}

# What the hover box says about one cell: its column and row, the whole value, and what the column means.
function Get-HoverParts($r, [string]$name) {
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $v = if ($r._Unread -and [string]$r.$name -eq '…') { 'not read yet' } else { switch ($name) {
    'CACHE'       { Format-CachePeek $r._Cache (Get-PriceModel $r._Act) }
    'RECACHE'     { $d = Get-CacheColdDollars $r._Cache (Get-PriceModel $r._Act)
                    if ($null -ne $d) { '$' + $d.ToString('0.00', $inv) + " to write $([math]::Round([double]$r._Cache.RecacheTokens / 1000))K tokens back into the cache ($($r._Cache.Ttl))" } else { [string]$r.RECACHE } }
    'CTX'         { $ceil = Get-RowCeiling $r
                    $unknown = if ($r.CTX -eq '-') { 'tokens in context not known' }
                    $now = if ($unknown) { $unknown } else { "$($r.CTX) tokens in context" }
                    if ($ceil.Off) { "$now; automatic compaction is off ($($ceil.Source))" }
                    elseif ($ceil) { "$now; compacts at $(if ($ceil.Latest) { 'the latest at ' })about $([math]::Round($ceil.Tokens / 1000))K ($($ceil.Source))" } elseif ($unknown) { $unknown } else { [string]$r.CTX } }
    'CMP'         { if ($r.CMP) { Format-Compactions $r._Act } else { '' } }
    'LAST ACTION' { if ($r._Act.LastFull) { [string]$r._Act.LastFull } else { [string]$r.$name } }
    'MODEL'       { $t = [string]$r.MODEL; $e = Get-ThinkingLevel $r._Act
                    if ($e) { "$t · thinking $e" } else { $t } }
    'COST'        { $t = [string]$r.COST
                    if ($r._AgentsLeft) { $t += ' · what its subagents cost is not read yet' }
                    elseif (Test-TreeCost $r) { $t += ' · whole tree Σ$' + ([double]$r._TreeCost).ToString('0.00', $inv) + (Get-TreeMore $r) }
                    $t }
    'STATE'       { if ($r._Focus) { "$([string]$r.STATE) · $($r._Focus) open in VS Code: $(Get-FocusWords $r._Focus)" } else { [string]$r.STATE } }
    default       { [string]$r.$name }
  } }
  $v = ((Clean ([string]$v)) -replace '\s+', ' ').Trim(); if (-not $v) { $v = '-' }
  $who = (Clean (Get-OwnName $r)).Trim()
  $of = if ($r._Job) { switch ($name) {   # a job's cells that are not what they are of a session
    'NAME'        { 'the shell that runs it: bash, or ps for the PowerShell tool''s' }
    'TITLE'       { 'the command that runs in the background; the session or subagent that started it waits for it' }
    'PID'         { 'the job''s own process (d copies its ID)' }
    'LAST ACTION' { 'what the command runs now, and the CPU that the whole job uses' }
  } }
  $mean = ((Clean ([string]$(if ($of) { $of } else { Get-ColumnMeaning $name }))) -replace '\s+', ' ').Trim()
  return @{ Title = "$name · $who"; Value = $v; Meaning = $mean }
}
# Words of $text in lines of at most $w cells, at most $max lines (the last cut with …).
function Split-Words([string]$text, [int]$w, [int]$max) {
  $out = [System.Collections.Generic.List[string]]::new(); $cur = ''
  foreach ($word in ($text -split ' ')) {
    if (-not $word) { continue }
    while ((Get-CellWidth $word) -gt $w) {   # a word longer than a line: break it
      if ($cur) { $out.Add($cur); $cur = '' }
      $head = Limit-Cells $word $w; $out.Add($head); $word = $word.Substring($head.Length)
    }
    $try = if ($cur) { "$cur $word" } else { $word }
    if ((Get-CellWidth $try) -le $w) { $cur = $try } else { $out.Add($cur); $cur = $word }
  }
  if ($cur) { $out.Add($cur) }
  if ($out.Count -gt $max) {
    $keep = @($out.GetRange(0, $max)); $keep[$max - 1] = (Limit-Cells $keep[$max - 1] ($w - 1)) + [char]0x2026
    return $keep
  }
  return @($out)
}
# The hover box for this frame, or $null: with the pointer over a cell of a row (not the header, a line
# between rows, a gap between columns, or peek), a framed box under that row (above it when there is no
# room below), lined up with the column: @{ X; Y; Lines } in screen cells, lines already painted.
# Over a key of the bottom line, the box is above that line, lined up with the key.
# $shown is what is where in the frame: Cols, the columns; BodyMap, the row on each line of the table (-1: none), from line BodyY0 on; and
# Keys, those of the bottom line (Build-Footer's Items).
# The box holds the cell's whole value and the column's whole meaning. It never covers the hovered row's
# own lines, the footer, or anything outside the window: when neither side has room for all of it, it takes
# the side with more room and is cut to fit, the meaning first, then the value (its last line ends in …).
# With no room for even one line of it on either side, there is no box.
function Get-HoverBox($view, [object[]]$sorted, [int]$width, [int]$height, $shown) {
  if ($view.PeekId -or -not $view.Hover) { return $null }
  $inner = [math]::Min(56, $width - 5)   # the box and its frame in the first $width - 1 cells, all Write-Frame draws of a line
  if ($inner -lt 4) { return $null }
  $hx = [int]$view.Hover.X
  if ([int]$view.Hover.Y -eq $height - 1) {
    $key = $shown.Keys | Where-Object { $hx -ge $_.X -and $hx -lt $_.X + $_.W } | Select-Object -First 1
    if (-not $key) { return $null }
    $x = $key.X
    $parts = @{ Title = (Strip-Ansi $key.Text).Trim(); Value = $key.Tip; Meaning = $key.More }
    $top = $height - 1; $below = $height
  } else {
    $map = @($shown.BodyMap); $i = [int]$view.Hover.Y - $shown.BodyY0
    if ($i -lt 0 -or $i -ge $map.Count -or [int]$map[$i] -lt 0 -or [int]$map[$i] -ge $sorted.Count) { return $null }
    $ord = [int]$map[$i]
    $col = Get-ColumnAt $hx $sorted[$ord] $shown.Cols
    if (-not $col) { return $null }
    $parts = Get-HoverParts $sorted[$ord] $col.Name
    $x = $col.X; $top = $shown.BodyY0 + [array]::IndexOf($map, $ord); $below = $shown.BodyY0 + [array]::LastIndexOf($map, $ord) + 1
  }
  # the room below what is hovered (the footer line kept) and above it
  $roomBelow = [math]::Max(0, ($height - 1) - $below)
  $roomAbove = [math]::Max(0, $top)
  $body = @(Split-Words $parts.Value $inner ([int]::MaxValue))
  $mean = if ($parts.Meaning) { @(Split-Words $parts.Meaning $inner ([int]::MaxValue)) } else { @() }
  $want = 2 + $body.Count + $mean.Count
  if ($want -le $roomBelow) { $room = $roomBelow; $y = $below }
  elseif ($want -le $roomAbove) { $room = $roomAbove; $y = $top - $want }
  else {
    $room = [math]::Max($roomBelow, $roomAbove)
    if ($room -lt 3) { return $null }   # the frame and one line
    $fit = $room - 2
    if ($body.Count -ge $fit) { $body = @(Split-Words $parts.Value $inner $fit); $mean = @() }
    else { $mean = @(Split-Words $parts.Meaning $inner ($fit - $body.Count)) }
    $y = if ($room -eq $roomBelow) { $below } else { $top - $room }
  }
  $title = Limit-Cells $parts.Title ($inner - 2)
  $lines = [System.Collections.Generic.List[string]]::new()
  $lines.Add('┌ ' + $title + ' ' + ('─' * [math]::Max(0, $inner - (Get-CellWidth $title))) + '┐')
  foreach ($l in $body) { $lines.Add('│ ' + $l + (' ' * ($inner - (Get-CellWidth $l))) + ' │') }
  foreach ($l in $mean) { $lines.Add('│ ' + (Paint ($l + (' ' * ($inner - (Get-CellWidth $l)))) 'dim') + ' │') }
  $lines.Add('└' + ('─' * ($inner + 2)) + '┘')
  $boxW = $inner + 4
  $x = [math]::Max(0, [math]::Min($x, $width - 1 - $boxW))
  return @{ X = $x; Y = $y; Lines = @($lines) }
}
# The start of a painted text, $n cells of it, without the reset Truncate-Ansi ends it with.
function Get-FirstCells([string]$text, [int]$n) { $t = Truncate-Ansi $text $n; $t.Substring(0, $t.Length - 4) }
# The frame's lines, $cells wide, with the box drawn over them: the cells beside the box look as they do without
# it, a dim or selected row's too.
function Add-HoverBox([object[]]$lines, $box, [int]$cells) {
  if (-not $box) { return ,$lines }
  $out = [System.Collections.Generic.List[object]]::new(); foreach ($l in $lines) { $out.Add($l) }
  $boxW = Get-CellWidth (Strip-Ansi $box.Lines[0]); $off = "$([char]27)[0m"
  for ($k = 0; $k -lt $box.Lines.Count; $k++) {
    $y = $box.Y + $k
    while ($out.Count -le $y) { $out.Add('') }
    $text = Format-Line $out[$y] $cells
    # a wide character cut by an edge of the box: a blank in its other half
    $left = Get-FirstCells $text $box.X
    $left += ' ' * ($box.X - (Get-CellWidth (Strip-Ansi $left)))
    $rw = [math]::Max(0, $cells - $box.X - $boxW); $rest = Get-CellWidth (Last-Cells (Strip-Ansi $text) $rw)
    $under = Get-FirstCells $text ($cells - $rest)   # up to where the text goes on: its color codes are still in force there
    $codes = -join ([regex]::Matches($under, '\x1b\[[0-9;]*m') | ForEach-Object { $_.Value })
    $out[$y] = $left + $off + $box.Lines[$k] + $codes + (' ' * ($rw - $rest)) + $text.Substring($under.Length) + $off
  }
  return ,$out.ToArray()
}

# ---- one frame -------------------------------------------------------------------
# What the view asks for, put where the rows are built and drawn from.
function Set-View($view) {
  $script:PeekId = $view.PeekId
  $script:KeepMin = [int]$view.KeepMin; $script:ShowSubagents = [bool]$view.ShowSubagents; $script:ShowJobs = [bool]$view.ShowJobs; $script:Compact = [bool]$view.Compact
  $script:SortMode = [int]$view.SortMode; $script:LayoutMode = [int]$view.LayoutMode; $script:ShowGone = [bool]$view.ShowGone
  Set-Theme $view.Theme   # the display process asked the terminal; a worker has none to ask
}
# Everything a frame needs from the outside world (roster, transcripts, processes) and everything it
# draws, for one view: selection, peek, toggles, window size. The in-process loop calls it every tick;
# in worker mode the worker process calls it for each request and sends the result back as JSON, so
# the display process never waits on files. Returns Format-Frame's packet.
function Invoke-Frame($view) {
  $frameSw = [Diagnostics.Stopwatch]::StartNew()
  Set-View $view
  if (@($view.Actions) -contains 'poll' -and -not $script:Poll) { Start-RosterPoll -now }   # r
  if ($script:FeedOwner -and (Test-Waited $script:LastSave 60)) { Save-ScanCache; $script:LastSave = Get-Date }

  # feed: harvest a finished poll, and (re)start one if it's time
  $null = Read-Roster
  Read-ProcPoll
  $selectedId = if ($script:Start -and -not $view.Rev) { $null } else { $view.SelectedId }   # while starting, till a key: the first row, whichever that comes to be
  Step-Start ([bool]($view.PeekId -or $view.CopyFor))
  if ($script:Start -eq 'rest' -and $null -eq $script:ProcTable) { Start-ProcPoll }   # the first look, which a start waits for: without a good answer of claude's no other begins
  $time = if ($script:Start) { @{ budgetMs = $script:LiveBuildMs } } else { @{} }   # for each feed's files: its own BuildMs, but while ctop starts as much as the live rows get
  foreach ($feed in $(if (-not (Test-LiveOnly)) { Get-Feeds })) {
    if ((Get-Variable -Scope Script -ValueOnly -Name $feed.Pending -ErrorAction Ignore) -or
        (Test-Waited (Get-Variable -Scope Script -ValueOnly -Name $feed.At -ErrorAction Ignore) $RosterInterval) -or
        @($view.Actions) -contains 'poll') { & $feed.Poll @time }
  }
  if (-not $script:Poll -and $script:PollAt -and (Test-Waited $script:PollAt $RosterInterval)) { Start-RosterPoll; if (-not $script:Poll.Proc) { $null = Read-Roster } }   # an answer that needed no claude is here

  # display
  if (-not (Test-LiveOnly)) { Import-ClosedHistory $script:KeepMin }   # (reads only when the window starts earlier than what was read)
  $script:KeptGone = @(Get-KeptDeparted $script:Departed (Get-Date) $script:KeepMin)   # once per frame: rows and the strip's count
  $rows = @(Build-Rows "$($view.PeekId) $($view.CopyFor)")
  Complete-Start
  if (Test-AllRead) { Update-CodeFocus $rows }   # ◆ / ◇ on the sessions VS Code's windows show; what f goes to
  $packet = Format-Frame $view $rows $selectedId
  Write-Launches
  $script:LastFrameMs = [int]$frameSw.ElapsedMilliseconds
  # how long, from its start, the frame is left alone at least: what it took and as long again, or a table that takes longer than the tick
  # keeps a processor core busy all the time. Not over 2 s: a computer that sleeps during a frame makes it hours. Not while something is
  # still to come: it is these frames that read it
  $packet.Rest = if (Test-AllIn) { $script:LastFrameMs + [math]::Min(2000, $script:LastFrameMs) } else { 0 }
  Write-SwallowedErrors
  return $packet
}
# Draws a frame of these rows, as they are: nothing is polled or read for it but the ended ones that came into sight.
# Returns the frame's lines and footer, the row ids in screen order (for the keys), the mouse map, and what the copy
# keys need for the selected row. While ctop starts, a row that is not among these is still to come: the cursor, an open
# peek and a copy wait for it, and let go once the start is over.
function Format-Frame($view, [object[]]$rows, $selectedId) {
  $sorted = @(Sort-Rows $rows)   # before the counts: it drops the older copy of a chat two VS Codes have open
  # one pass (five Where-Object pipelines over a long history cost more than the rest of the header)
  $topL = [System.Collections.Generic.List[object]]::new(); $goneN = 0; $subs = 0; $subsDone = 0; $subsOrph = 0
  foreach ($r in $sorted) {
    if ($r._Job) { continue }   # a background job's row: its owner already reads awaiting
    if ($r._Parent) { if ($r._Done) { $subsDone++ } else { $subs++ }; if ($r._Orphaned) { $subsOrph++ } }
    elseif ($r._Gone) { $goneN++ }
    else { $topL.Add($r) }
  }
  $top = $topL.ToArray()
  $working = @($top | Where-Object { $_.STATE -in 'working','thinking','busy' -or $_.STATE -like 'waiting*' }).Count
  $idle    = @($top | Where-Object { $_.STATE -eq 'idle' }).Count
  $await   = @($top | Where-Object { $_.STATE -like 'awaiting*' -or $_.STATE -eq 'polling' }).Count
  $rosterAge = if ($script:RosterAt) { Get-Since $script:RosterAt } else { '…' }
  $keptGone  = $script:KeptGone.Count
  $pollFlag  = if ($script:Poll) { '*' } else { ' ' }
  $w = if ($MaxWidth -gt 0) { [math]::Min((Get-WindowWidth), $MaxWidth + 1) } else { (Get-WindowWidth) }
  # title bar: name + clock on the left, counts right-aligned (within MaxWidth)
  $clock = "  ctop  $(Get-Date -Format 'HH:mm:ss')"; $loading = Get-LoadingText $top $goneN; $left = if ($loading) { "$clock   $loading" } else { $clock }
  $parts = @("$($top.Count) session$(if ($top.Count -ne 1) { 's' })", "$working working", "$idle idle")
  if ($await) { $parts += "$await awaiting" }
  if ($subs -or $subsDone) { $parts += "$subs subagent$(if ($subs -ne 1) { 's' })" + $(if ($subsDone) { " ($subsDone stopped" + $(if ($subsOrph) { ", $subsOrph orphaned" }) + ")" }) }
  if ($goneN) { $parts += "$goneN gone" }
  # narrow window: tighten the separators, then say only that it loads, then drop trailing counts, rather than cut mid-word
  $right = ($parts -join '  ·  ') + '  '
  if ($left.Length + 1 + $right.Length -gt $w - 1) { $right = ($parts -join ' · ') + ' ' }
  if ($loading -and $left.Length + 1 + $right.Length -gt $w - 1) { $left = "$clock   loading…" }
  while ($left.Length + 1 + $right.Length -gt $w - 1 -and $parts.Count -gt 1) { $parts = $parts[0..($parts.Count - 2)]; $right = ($parts -join ' · ') + ' ' }
  $title = $left + (' ' * [math]::Max(1, ($w - 1) - $left.Length - $right.Length)) + $right
  # instrument strip: fixed-width cells with explicit dividers. In its middle, once the table is laid out: how many columns are hidden
  $strip = @(('  ' + (Cell 'tick'   "$([int]$view.Tick)ms" 14) + '│ ' +
                  (Cell 'frame'  $(if ($script:LastFrameMs) { "$($script:LastFrameMs)ms" } else { '…' }) 14) + '│ ' +
                  (Cell 'roster' "$rosterAge$pollFlag" 12) + '│ ' +
                  $(if ($script:PollFail) { Cell 'poll' "FAILED×$($script:PollFails)" 16 } else { Cell 'poll' $(if ($script:PollAt) { "$($script:PollMs)ms" } else { '…' }) 16 }) +
           $(if ($script:Compact) { '│ compact ' })), '', (
           '│ ' + (Cell 'keep' (Format-Keep $script:KeepMin) 12) +
           $(if ($script:CopilotScan) { '│ ' + (Cell 'copilot' (Format-CopilotScan) 22) }) +
           $(if ($keptGone) { '│ ' + (Cell 'gone' $(if ($script:GonePending -and $script:ShowGone) { "$($keptGone - $script:GonePending)/$keptGone" } else { "$keptGone$(if (-not $script:ShowGone) { ' hidden' })" }) 14) }) +
           '│ ' + (Cell 'build' $script:CtopVersion 20)))   # labeled and away from the clock: a bare date beside it reads as "now"
  $frame = @()
  $frame += @{ Text = $title; Inverse = $true }
  $frame += @{ Text = -join $strip; Fg = 'DarkCyan' }
  $frame += ''
  $shown = @{ Cols = @(); BodyMap = @(); BodyY0 = 0; Keys = @() }; $pageRows = 1
  if ($rows.Count -eq 0) {
    # nothing to draw, live or gone: no row can be selected, peeked or copied
    $sorted = @(); if (-not $script:Start) { $selectedId = $null; $script:PeekId = $null }
    $hiddenGone = if (-not $script:ShowGone -and $script:KeptGone.Count) { "; g shows $($script:KeptGone.Count) gone" } else { '' }
    $frame += if ($script:RosterAt -and -not $script:ClaudeCmd) { "(no Claude Code sessions running: none in $(Join-Path $ConfigDir 'sessions'), and no claude command$hiddenGone)" }
              elseif ($script:RosterAt) { "(no interactive sessions reported by 'claude agents --json'$hiddenGone)" }
              elseif ($script:PollFail) { "('claude agents --json' failed: $($script:PollFail); retrying every $RosterInterval s)" }
              else { '(polling…)' }
  } else {
    if (-not $selectedId -or (-not $script:Start -and -not ($sorted._SessionId -contains $selectedId))) {
      # a job row that went (its job ended, or its owner took a turn) hands the cursor to its owner
      $owner = Get-JobOwnerId $selectedId
      $selectedId = if ($owner -and $owner -ne $selectedId -and ($sorted._SessionId -contains $owner)) { $owner } else { $sorted[0]._SessionId }
    }
    # a peeked job row that went hands the peek to its owner if listed, else the peek closes
    if ($script:PeekId -and -not $script:Start -and -not ($sorted._SessionId -contains $script:PeekId)) {
      $owner = Get-JobOwnerId $script:PeekId
      $script:PeekId = if ($owner -ne $script:PeekId -and ($sorted._SessionId -contains $owner)) { $owner } else { $null }
    }
    # Render, then see which rows are on screen. A gone row that scrolled into view since the last frame
    # was not refreshed by Build-Rows (only last frame's visible rows are): refresh it and render once
    # more (only changed rows are re-formatted), so a visible age is never stale, even for one frame.
    # rows left for the body: the footer takes the last line, the title/strip/blank and the column header's two take the rest.
    # Where that leaves none, the blank goes, then the strip, then the title: the selected row matters more
    $room = (Get-WindowHeight) - 1 - $frame.Count - 2
    if ($room -lt 1) { $frame = @($frame | Select-Object -First ([math]::Max(0, $frame.Count + $room - 1))); $room = 1 }
    for ($pass = 0; $pass -lt 2; $pass++) {
      $tbl = Render-Table $sorted $selectedId $room; $body = $tbl.Body; $lineRow = $tbl.RowOf
      $shown.Cols = $tbl.Cols; $shown.BodyY0 = $frame.Count + $tbl.Head.Count   # screen line of the first body line (for mouse clicks)
      $vis = @(); $where = ''
      if ($body.Count -le $room) {
        $script:ScrollTop = 0; $pageRows = [math]::Max(1, $sorted.Count); $shown.BodyMap = $lineRow; $vis = @(0..($sorted.Count - 1))
        $body = @(for ($li = 0; $li -lt $body.Count; $li++) { $x = $body[$li]; $rowOf = $lineRow[$li]; if ($x -is [string] -and $rowOf -ge 0) { Style-Line $x $sorted[$rowOf] $selectedId $false } else { $x } })
      }
      else {
        # scroll just enough to keep every line of the selected row visible
        if ($tbl.Selected) {
          if ($tbl.Selected[0] -lt $script:ScrollTop) { $script:ScrollTop = $tbl.Selected[0] }
          if ($tbl.Selected[1] -ge $script:ScrollTop + $room) { $script:ScrollTop = $tbl.Selected[1] - $room + 1 }
        }
        $script:ScrollTop = [math]::Max(0, [math]::Min($script:ScrollTop, $body.Count - $room))
        $vTop = $script:ScrollTop; $end = $vTop + $room - 1
        # a wrapped row cut by the window edge would read as a shorter row: leave it out entirely
        $cutTop = if ($vTop -gt 0 -and $lineRow[$vTop] -ge 0 -and $lineRow[$vTop - 1] -eq $lineRow[$vTop]) { $lineRow[$vTop] } else { -2 }
        $cutEnd = if ($end + 1 -lt $lineRow.Count -and $lineRow[$end] -ge 0 -and $lineRow[$end + 1] -eq $lineRow[$end]) { $lineRow[$end] } else { -2 }
        $slice = [System.Collections.Generic.List[object]]::new(); $visRows = [System.Collections.Generic.List[int]]::new()
        $shown.BodyMap = [System.Collections.Generic.List[int]]::new()
        for ($li = $vTop; $li -le $end -and $li -lt $body.Count; $li++) {
          $rowOf = $lineRow[$li]
          if ($rowOf -ge 0 -and ($rowOf -eq $cutTop -or $rowOf -eq $cutEnd)) { $slice.Add(''); $shown.BodyMap.Add(-1); continue }
          $x = $body[$li]; if ($x -is [string] -and $rowOf -ge 0) { $x = Style-Line $x $sorted[$rowOf] $selectedId $false }
          $slice.Add($x); $shown.BodyMap.Add($rowOf); if ($rowOf -ge 0) { $visRows.Add($rowOf) }
        }
        $vis = @($visRows | Select-Object -Unique)
        $vMin = ($vis | Measure-Object -Minimum).Minimum; $vMax = ($vis | Measure-Object -Maximum).Maximum
        $pageRows = [math]::Max(1, $vMax - $vMin)
        $body = $slice.ToArray()
        $where = "   │ rows $($vMin + 1)–$($vMax + 1) of $($sorted.Count)"   # where we are, in the instrument strip
      }
      $stale = @(foreach ($i in $vis) { $r = $sorted[$i]; if ($r._Gone -and -not $script:FreshIds.Contains([string]$r._SessionId)) { $r } })
      foreach ($r in $stale) { Update-GoneRow $r; [void]$script:FreshIds.Add([string]$r._SessionId) }
      if (-not $stale) { break }
    }
    # next frame refreshes what is on screen now, and the peeked row
    $script:RefreshIds.Clear()
    foreach ($i in $vis) { [void]$script:RefreshIds.Add([string]$sorted[$i]._SessionId) }
    if ($script:PeekId) { [void]$script:RefreshIds.Add([string]$script:PeekId) }
    if ($tbl.Hidden) { $strip[1] = '│ ' + (Cell 'hidden' "$($tbl.Hidden) cols" 15) }
    if ($frame.Count -gt 1) { $frame[1].Text = (-join $strip).TrimEnd() + $where }
    $frame += $tbl.Head + $body
  }
  $foot = Build-Footer; $shown.Keys = $foot.Items
  # the hover box: drawn over the table, under the cell the pointer rests on (Windows, mouse on)
  $lines = Add-HoverBox $frame (Get-HoverBox $view $sorted (Get-WindowWidth) (Get-WindowHeight) $shown) ((Get-WindowWidth) - 1); $footer = $foot.Line; $clicks = @(Get-ClickCells $foot.Items)
  $w = Get-WindowWidth; $h = Get-WindowHeight; $peekMax = $null   # how far the open peek can be scrolled: not known till its row is there
  # the open peek's place: as it came, where its row is still to come; none, where the frame closed the peek or gave it to a job's owner
  $place = $steps = $null; if ($script:PeekId -and [string]$script:PeekId -ceq [string]$view.PeekId) { $place = $view.PeekPlace; $steps = $view.PeekSteps }
  if ($script:PeekId) {
    $pr = $sorted | Where-Object _SessionId -eq $script:PeekId | Select-Object -First 1
    if ($pr) {
      $owner = if ($pr._Job) { $sorted | Where-Object _SessionId -eq (Get-JobOwnerId $pr._SessionId) | Select-Object -First 1 }
      $text = Build-Peek $pr $owner; $page = Fit-Peek $text $w $h; $lines = $page.Lines.ToArray(); $peekMax = $page.Max; $range = ''
      $place = Step-Place $place $steps $text $page $w $h; $steps = $null
      if ($peekMax) {   # longer than the window: it shows from the line it is scrolled to, under its title
        $top = $place.Top; $last = $lines.Count - 1 - $peekMax + $top
        $range = "lines $(if ($top) { $top + 2 } else { 1 })–$($last + 1) of $($lines.Count)"
        $lines = @($lines[0]) + @($lines[($top + 1)..$last])
      }
      $footer = Build-PeekFooter $range ([bool]$pr._Job) ([bool]$view.Mouse); $clicks = @()   # (a click in peek closes it)
    }
    elseif (-not $script:Start) { $script:PeekId = $null }
  }
  # what p / t / y / n / d copy: for the session a waiting copy asked for (CopyFor), else the selected row
  # (the display process has no rows of its own)
  $copyId = if ($view.CopyFor) { [string]$view.CopyFor } else { $selectedId }
  # a job row copies its owner's peer ID, transcript, resume command and contact, and its own PID for d, under the id it
  # was asked for; a job row that has gone has no PID left to copy (d says so), while its owner's still copy
  $job = if ($copyId -and $copyId.StartsWith('job|')) { $sorted | Where-Object _SessionId -eq $copyId | Select-Object -First 1 }
  $sel = if ($copyId) { $sorted | Where-Object _SessionId -eq (Get-JobOwnerId $copyId) | Select-Object -First 1 }
  $copy = $null
  if ($sel -and -not $sel._Unread) {   # (one not read yet: the copy waits for it, as for any frame that has not come)
    $cid = if ($job) { @{ Text = [string]$job._JobRec.Pid; What = 'job PID' } } elseif ($copyId -ne (Get-JobOwnerId $copyId)) { @{ Text = ''; What = 'job PID' } } else { Get-CopyId $sel }
    $copy = @{ Id = [string]$copyId; Transcript = $(if ($sel._Transcript -and $sel._Transcript -ne '-') { [string]$sel._Transcript } else { '' })
               Resume = (Get-ResumeCommand $sel); Contact = (Format-Contact $sel); PeerId = (Get-RowPeerId $sel); IdText = $cid.Text; IdWhat = $cid.What }
  }
  return @{ Lines = @($lines); Footer = $footer; Clicks = $clicks; Ids = @(foreach ($r in $sorted) { [string]$r._SessionId }); SelectedId = $selectedId
            PeekId = $script:PeekId; PeekPlace = $place; PeekSteps = $steps; PeekMax = $peekMax; W = $w; H = $h; PageRows = $pageRows; BodyMap = @($shown.BodyMap); BodyY0 = $shown.BodyY0; Copy = $copy
            More = (Test-LiveOnly) -or [bool]$script:LivePending; Unread = -not (Test-AllRead); Starting = [bool]$script:Start; PollBusy = [bool]$script:Poll; Rev = $view.Rev; Front = [string]$script:CodeFront; FrontWhy = [string]$script:CodeWhy; Follow = $script:Follow }
}

# ---- views, keys and drawing (shared by both modes) -------------------------------------
# A view is what the user controls: selection, peek, toggles, keep window, tick. Keys change it;
# Invoke-Frame draws it. Rev counts changes, so a worker's frame can be matched to the view it drew.
function New-View {
  [pscustomobject]@{ Rev = 0; Theme = $script:ThemeNow; SelectedId = $null; PeekId = $null; WheelAt = $null; Tick = [math]::Max(50, $Tick); KeepMin = $script:KeepMin
                     ShowSubagents = [bool]$script:ShowSubagents; ShowJobs = [bool]$script:ShowJobs; Compact = [bool]$script:Compact; SortMode = [int]$script:SortMode
                     LayoutMode = [int]$script:LayoutMode; ShowGone = [bool]$script:ShowGone; Actions = @(); PendingCopies = @(); CopyFor = $null
                     FrontFor = $null     # f pressed: the Rev of the frame that answers it (Complete-Front)
                     FollowSeen = $null   # the worker's last move to VS Code's session (Follow.Seq) taken, so each is taken once
                     PeekPlace = $null; PeekSteps = @()   # where the open peek stands, and how far it was scrolled since, a step at a time (Step-Place)
                     Mouse = [bool]$script:Mouse   # the bottom line names the wheel only where there is one
                     Hover = $null }   # the pointer, in window cells (the hover line); not a reason to redraw at once
}
# Which peek is open ($null: none), from its top. Every key that changes it asks here, so that how far one was scrolled
# is never taken for another's, nor for its own when it is opened again.
function Open-Peek($view, $id) { $view.PeekId = $id; $view.PeekPlace = $null; $view.PeekSteps = @(); $view.WheelAt = $null; $view.Rev++ }
# Takes over what the last frame settled: the cursor, when its row went; the peek, when a job's became its owner's; and its place.
function Sync-View($view, $packet) {
  if ([string]$packet.PeekId -cne [string]$view.PeekId) { $view.WheelAt = $null }
  $view.SelectedId = $packet.SelectedId; $view.PeekId = $packet.PeekId; $view.PeekPlace = $packet.PeekPlace; $view.PeekSteps = @(foreach ($by in $packet.PeekSteps) { $by })
}
# Scrolls the open peek by $by lines, in the next frame; $false where the last one shows that it is at that end already: one of the view
# as it is now, in a window of this size, with the peek in it.
function Step-Peek($view, [int]$by, $packet) {
  if ($null -ne $packet.PeekMax -and [int]$packet.Rev -eq [int]$view.Rev -and [int]$packet.W -eq (Get-WindowWidth) -and [int]$packet.H -eq (Get-WindowHeight) -and
      [int]$packet.PeekPlace.Top -eq $(if ($by -lt 0) { 0 } else { [int]$packet.PeekMax })) { return $false }
  $view.PeekSteps = @($view.PeekSteps) + $by; $view.Rev++
  return $true
}
# Where the open peek's $page (Fit-Peek), its $text in a window of $w by $h, now stands: Top, how many lines are above the window. In the
# size of the last frame ($place) that is its number, and else the text its reader scrolled to last (Read: a place too), which that size's
# page of the $text tells. Then come the $steps taken since, each held to the page. Read stays till one moves it: taken anew at each
# size, it would creep up in a drag.
function Step-Place($place, $steps, [object[]]$text, $page, [int]$w, [int]$h) {
  $same = { param($p) [int]$p.W -eq $w -and [int]$p.H -eq $h }; $read = $place.Read; $from = 0
  if (& $same $place) { $from = [math]::Min([int]$place.Top, $page.Max) }
  elseif ($read) {
    $was = Fit-Peek $text $read.W $read.H; $from = [math]::Min([int]$read.Top, $was.Max)   # (it can have got shorter)
    if ($from) { $from = [math]::Max(0, [math]::Min($page.Max, (Find-SameText $was ($from + 1) $page) - 1)) }
  }
  $top = $from; foreach ($by in $steps) { $top = [math]::Max(0, [math]::Min($page.Max, $top + $by)) }
  $now = @{ Top = $top; W = $w; H = $h }
  if (-not $read -or $top -ne $from -or (& $same $read)) { $read = $now }
  $now + @{ Read = $read }
}
# The wheel over the open peek: whether it used up the notches. Past the peek's end they go to the next row's, as ↑/↓
# do; but a turn that has just reached the end stops there, or the rest of it would run on into another session's.
function Step-Wheel($view, [int]$notches, $packet) {
  if (Step-Peek $view (-$notches * $script:WheelLines) $packet) { $view.WheelAt = Get-Date; return $true }
  return $view.WheelAt -and -not (Test-Waited $view.WheelAt 0.4)
}
# One key against the view and the last frame drawn (its row ids, page size). Returns what the loop must
# do beyond redrawing: quit, help, closed (the log), poll, or copy-<p|t|y|n|d>; $null for nothing more.
function Apply-Key($view, $k, $packet) {
  # Commands are plain keys (Shift only picks punctuation). An Alt or Ctrl chord belongs to the terminal or
  # the OS: Alt+q must not quit. AltGr (reported as Alt+Ctrl) types a character, such as ] on a German
  # keyboard, and that character is taken as typed.
  $mods = $k.Modifiers -band ([ConsoleModifiers]::Alt -bor [ConsoleModifiers]::Control)
  if ($mods) {
    $altGrText = $mods -eq ([ConsoleModifiers]::Alt -bor [ConsoleModifiers]::Control) -and -not [char]::IsControl($k.KeyChar) -and
                 -not [char]::IsLetterOrDigit($k.KeyChar)
    if (-not $altGrText) { return $null }
    $k = [ConsoleKeyInfo]::new($k.KeyChar, [Enum]::ToObject([ConsoleKey], 0), $false, $false, $false)
  }
  $ids = @($packet.Ids); $idx = [array]::IndexOf($ids, [string]$view.SelectedId); $page = [math]::Max(1, [int]$packet.PageRows)
  if ($view.PeekId -and $k.Key -in [ConsoleKey]::PageUp, [ConsoleKey]::PageDown) {
    $by = [math]::Max(1, (Get-WindowHeight) - 2)   # the peek's title and the footer stay
    $null = Step-Peek $view $(if ($k.Key -eq [ConsoleKey]::PageUp) { -$by } else { $by }) $packet
    return $null
  }
  $to = $null
  switch ($k.Key) {
    'UpArrow'   { if ($idx -gt 0) { $to = $idx - 1 } }
    'DownArrow' { if ($idx -ge 0 -and $idx -lt $ids.Count - 1) { $to = $idx + 1 } }
    'PageUp'    { if ($ids.Count) { $to = [math]::Max(0, $idx - $page) } }
    'PageDown'  { if ($ids.Count) { $to = [math]::Min($ids.Count - 1, [math]::Max(0, $idx) + $page) } }
    'Home'      { if ($ids.Count) { $to = 0 } }
    'End'       { if ($ids.Count) { $to = $ids.Count - 1 } }
    { $_ -in 'Enter', 'Spacebar' } { Open-Peek $view $(if ($view.PeekId) { $null } else { $view.SelectedId }); return $null }
    'Escape'    { if ($view.PeekId) { Open-Peek $view $null }; return $null }
  }
  if ($null -ne $to) {
    if ($ids[$to] -cne [string]$view.SelectedId) { $view.SelectedId = $ids[$to]; $view.Rev++; if ($view.PeekId) { Open-Peek $view $view.SelectedId } }
    return $null
  }
  $c = [string]$k.KeyChar
  switch -CaseSensitive ($c) {
    'q' { if ($view.PeekId) { Open-Peek $view $null; return $null }; return 'quit' }
    'r' { $view.Actions = @(@($view.Actions) + 'poll'); $view.Rev++; return 'poll' }
    '+' { $view.KeepMin = Step-Keep $view.KeepMin 1 }
    '=' { $view.KeepMin = Step-Keep $view.KeepMin 1 }   # + without Shift
    '-' { $view.KeepMin = Step-Keep $view.KeepMin -1 }
    ']' { $view.Tick = [math]::Max(50, [int]$view.Tick - 50) }
    '[' { $view.Tick = [math]::Min(5000, [int]$view.Tick + 50) }
    's' { $view.ShowSubagents = -not $view.ShowSubagents }
    'j' { $view.ShowJobs = -not $view.ShowJobs }
    'c' { $view.Compact = -not $view.Compact }
    'o' { $view.SortMode = ([int]$view.SortMode + 1) % $script:SortModes.Count }
    'v' { $view.LayoutMode = ([int]$view.LayoutMode + 1) % $script:Layouts.Count }
    'g' { $view.ShowGone = -not $view.ShowGone }
    'h' { return 'help' }
    'x' { return 'closed' }
    'f' { $view.FrontFor = [int]$view.Rev + 1 }   # taken from the frame drawn for this key (Complete-Front): it reads VS Code's windows anew
    { $_ -in 'p', 't', 'y', 'n', 'd' } { return "copy-$c" }
    default { return $null }
  }
  $view.Rev++
  return $null
}
# p / t / y / n / d copy what belongs to the session selected when the key was pressed. The frame on screen
# carries copy data for one session (Copy); when that is not the one, the request waits in order, with its
# session, and the next frame is asked for that session's data (CopyFor). The selection moving on in the
# meantime does not change what is copied; a session that is no longer listed is not copied at all.
function Invoke-CopyKey([string]$what, $packet, $view) {
  $id = [string]$view.SelectedId; if (-not $id) { return }   # no row yet
  if (-not @($view.PendingCopies).Count -and $packet.Copy -and [string]$packet.Copy.Id -eq $id) { Copy-From $what $packet.Copy; return }
  $view.PendingCopies = @(@($view.PendingCopies) + @{ What = $what; Id = $id })
  $view.CopyFor = [string]@($view.PendingCopies)[0].Id
}
function Complete-PendingCopies($packet, $view) {
  while (@($view.PendingCopies).Count) {
    $head = @($view.PendingCopies)[0]
    if ($packet.Copy -and [string]$packet.Copy.Id -eq [string]$head.Id) { Copy-From $head.What $packet.Copy }
    elseif (-not $packet.Starting -and @($packet.Ids) -notcontains [string]$head.Id) {
      Set-Flash 'not copied: that session is no longer listed'
    }
    else { break }   # its data has not come yet
    $view.PendingCopies = @(@($view.PendingCopies) | Select-Object -Skip 1)
  }
  $view.CopyFor = if (@($view.PendingCopies).Count) { [string]@($view.PendingCopies)[0].Id } else { $null }
}
# f: the cursor (and an open peek) to the session the VS Code window used last shows, read by the first frame drawn
# for the view the key made (FrontFor), so a tab switched to just before f counts; or a flash saying why not.
function Complete-Front($packet, $view) {
  if ($null -eq $view.FrontFor -or [int]$packet.Rev -lt [int]$view.FrontFor) { return }
  $waits = 'f waits: not every session is read yet'
  if ($packet.Unread) { Set-Flash $waits; return }   # one of those can be the one that fits
  if ($script:Flash -ceq $waits) { Set-Flash '' 0 }
  $view.FrontFor = $null
  $front = [string]$packet.Front
  if (-not $front -or @($packet.Ids) -notcontains $front) {
    Set-Flash $(if ($packet.FrontWhy) { [string]$packet.FrontWhy } else { 'the VS Code window used last shows no session listed here' }); return
  }
  if ([string]$view.SelectedId -ceq $front -and (-not $view.PeekId -or [string]$view.PeekId -ceq $front)) { return }
  $view.SelectedId = $front; $view.Rev++; if ($view.PeekId) { Open-Peek $view $front }
}
# The worker's move to the session the VS Code window used last has come to show (Follow: Seq and Id), taken once
# per Seq: never while a peek is open, and not to a session no longer listed.
function Complete-Follow($packet, $view) {
  $f = $packet.Follow
  if (-not $f -or [string]$f.Seq -ceq [string]$view.FollowSeen) { return }
  $view.FollowSeen = [string]$f.Seq
  $id = [string]$f.Id
  if ($view.PeekId -or @($packet.Ids) -notcontains $id -or [string]$view.SelectedId -ceq $id) { return }
  $view.SelectedId = $id; $view.Rev++
}
# The command that resumes a row's session in a terminal (what y copies), or '' when its agent has none: Cline
# and Copilot chats. A subagent resumes with its parent session.
function Get-ResumeCommand($r) {
  if ($r._NoSave) { return '' }
  if (-not [string]$r._Agent) { return "claude --resume $(if ($r._Parent) { $r._Parent } else { $r._SessionId })" }
  foreach ($feed in (Get-Feeds)) {
    if ($feed.Agent -eq $r._Agent -and $feed.Resume) { return & $feed.Resume $r }
  }
  return ''
}
function Copy-From([string]$what, $c) {
  switch ($what) {
    'p' { if ($c.PeerId) { Copy-Text $c.PeerId "peer ID $($c.PeerId)" } else { Set-Flash 'no peer ID: only a running Claude Code session that other sessions can message has one' } }
    't' { if ($c.Transcript) { Copy-Text $c.Transcript 'transcript path' } }
    'y' { if ($c.Resume) { Copy-Text $c.Resume 'resume command' } else { Set-Flash 'no resume command for this session (Cline, Copilot chats and claude -p runs that save nothing have none)' } }
    'n' { Copy-Text $c.Contact 'contact' }
    'd' { if ($c.IdText) { Copy-Text $c.IdText $c.IdWhat } else { Set-Flash 'that job has ended: no PID to copy' } }
  }
}
# Draw a frame (with a copy flash in the footer while it lasts) and keep what the mouse needs.
function Show-Packet($packet, [string]$note = '') {
  if (-not $script:TracedRows -and @($packet.Ids).Count) { $script:TracedRows = $true; Write-Trace 'first frame with sessions drawn' }
  $foot = if (Test-Flash) { "  ► $(Get-PlainSessionText $script:Flash)" } elseif ($note) { $note } else { [string]$packet.Footer }
  $script:ShownFooter = $foot
  $script:ShownClicks = @(if ($foot -ceq [string]$packet.Footer) { $packet.Clicks })   # a click presses a key only on these
  $script:BodyMap = @($packet.BodyMap); $script:BodyY0 = [int]$packet.BodyY0
  Write-Frame @($packet.Lines) $foot
}
function Get-PointerOver { try { [CtopCon.Win]::PointerOver() } catch { -1 } }
function Test-HoverOnKeys($view) { $view.Hover -and [int]$view.Hover.Y -eq $(try { Get-WindowHeight } catch { 0 }) - 1 }   # the bottom line
# Keys and mouse waiting now, against the view; returns 'quit' or $null. Shared by both loops.
function Read-Keys($view, $packet) {
  $any = $false
  while ($null -ne ($inp = Next-Input)) {
    if (-not ($inp.Flags -band 1)) { $any = $true }   # the pointer moved: with one process too, the hover box waits for the next frame
    $k = $inp
    if ($inp -isnot [ConsoleKeyInfo] -and ($inp.Flags -band 1) -and -not ($inp.Buttons -band 0xFFFF)) {
      # a pointer move: the next frame (Get-FrameGap) shows the hover line; no Rev++, or every move
      # would ask the worker for a frame
      $view.Hover = [pscustomobject]@{ X = [int]$inp.X; Y = [int]$inp.Y - $(try { [Console]::WindowTop } catch { 0 }) }
      $script:HoverAt = [datetime]::UtcNow
      continue
    }
    if ($inp -is [ConsoleKeyInfo]) { $view.Hover = $null }   # typing: the footer's key hints come back
    if ($inp -isnot [ConsoleKeyInfo]) {   # a mouse event
      $ids = @($packet.Ids)
      $act = Resolve-Mouse $inp $script:ShownClicks ([bool]$view.PeekId) ([array]::IndexOf($ids, [string]$view.SelectedId))
      if (-not $act) { continue }
      # (one just opened over the table, not drawn yet: it is the peek's; from peek to peek a fast turn goes on through the rows)
      if ($act.Notches -and $view.PeekId -and (-not $packet.PeekId -or [string]$packet.PeekId -ceq [string]$view.PeekId) -and (Step-Wheel $view $act.Notches $packet)) { continue }
      if ($null -ne $act.Select -and $act.Select -lt $ids.Count) { $view.SelectedId = $ids[$act.Select]; $view.Rev++ }
      if (-not $act.Key) { continue }
      $k = $act.Key
      if (Test-HoverOnKeys $view) { $view.Hover = $null }
    }
    $what = Apply-Key $view $k $packet
    switch -Wildcard ($what) {
      'quit'   { return 'quit' }
      'help'   { Skip-Repeats $k; Show-Help; $view.Rev++ }
      'closed' { Skip-Repeats $k; Show-Closed; $view.Rev++ }
      'copy-*' { Invoke-CopyKey $what.Substring(5) $packet $view }
    }
  }
  # a box closes once the pointer is over another window: the console does not report that it left, so Windows is asked
  if ($view.Hover -and $script:Mouse -and (Get-PointerOver) -eq 0) { $view.Hover = $null }
  # a key's box closes after 10 s too: where Windows cannot tell, the pointer still leaves the window by this line. And
  # it closes while the line shows a message in place of the keys
  if ((Test-HoverOnKeys $view) -and (-not $script:ShownClicks.Count -or ([datetime]::UtcNow - $script:HoverAt).TotalSeconds -gt 10)) { $view.Hover = $null }
  if ($script:ThemeNow -and $view.Theme -ne $script:ThemeNow) { $view.Theme = $script:ThemeNow; $view.Rev++; $any = $true }   # a late answer
  if ($any) { return 'keys' }
  return $null
}

# ---- data feed --------------------------------------------------------------------------
# Whoever builds frames owns the feed: the closed-sessions history, the transcript index, the roster
# poll and the scan cache. In worker mode that is the worker; the display process reads none of it.
# Only the sessions are looked up here, in Claude Code's registry: a few small files, where claude takes up to a
# second to list the same ones. What it lists then stands. With none in the registry, ctop waits for claude.
function Initialize-Feed([bool]$drawn = $false) {   # $drawn: another process draws these sessions' list (Get-FirstList)
  Write-Trace 'feed: start'
  # sessionId -> @{ Session; GoneAt; Cleared; Successor }: every session that left, this run or an earlier
  # one (closed log); the keep window picks which are drawn
  $script:Departed = @{}; $script:HistoryFrom = [datetime]::MaxValue
  $script:Start = 'roster'
  $listed = @(Get-RegistryRoster)
  if ($listed.Count) { $script:Poll = @{ Registry = $listed; First = $true; Started = [Diagnostics.Stopwatch]::StartNew() }; $null = Read-Roster }
  else { Update-TranscriptIndex }   # (the history asks it what is left of a session)
  if ($drawn) { foreach ($x in $script:Roster) { $script:LiveRead[[string]$x.sessionId] = $false } }
  Start-RosterPoll
  Write-Trace "feed: ready ($($listed.Count) sessions in the registry, roster poll started)"
}
# A start is drawn in layers, so that what is known shows before what takes longer to read:
#   list   the live sessions, as Claude Code records them; no transcript is opened
#   live   those sessions in full, with the subagents listed; the first start, or one after an update that reads transcripts
#          differently, has a lot to read: then more of them each frame (LiveBuildMs), the shortest first
#   rest   everything: what all their subagents cost, the ended sessions, Cline, Copilot. The title says what is still to come (Get-LoadingText) until all of
#          it is in, the processes too, and claude has answered: it can name sessions that the registry did not. Those too are
#          listed first and read a frame later
#   $null  from then on
# Before the first frame it is 'roster'. With a worker, the display process draws the list itself (Get-FirstList), and the
# worker begins with 'live'. No figure is shown from the last run, nor half counted: a cell not read is …
# With no live session to show first, the rest comes at once, and in a snapshot, which has no later frame, all of it does.
# With a peek open or a copy waiting (the worker stopped, and this process starts over) its session is read in the first frame.
$script:Start = $null; $script:LiveBuildMs = 2000
$script:LiveRead = @{}   # while starting: session id -> whether it is read ($false: listed only)
$script:LivePending = $script:AgentPending = $script:CostPending = 0   # this frame's sessions not read yet; Cline's and Copilot's ended ones left for a later frame; subagents not read yet, for their cost
function Test-LiveOnly { $script:Start -in 'roster', 'list', 'live' }   # nothing but the live sessions yet
function Step-Start([bool]$asked = $false) {   # before a frame's rows: the layer it draws. $asked: as Build-Rows'
  if (-not (Test-LiveOnly)) { return }
  $unread = @($script:Roster | Where-Object { -not $script:LiveRead[[string]$_.sessionId] }).Count
  $script:Start = if ($script:ReadOnly) { $null } elseif (-not $unread) { 'rest' } elseif ($script:Start -eq 'roster' -and -not $asked -and -not $script:LiveRead.Count) { 'list' } else { 'live' }
  if ($script:Start -ne 'list' -and -not $script:FeedOwner) { Load-ScanCache; $script:LastSave = Get-Date; $script:FeedOwner = -not $script:ReadOnly }   # (its owner saves it: not before it is loaded)
}
# Whether every live session is in this frame's rows, and read: claude has answered, or failed to. Until then another can fit f better.
function Test-AllRead { -not $script:LivePending -and [bool]($script:PollFail -or ($script:RosterAt -and -not $script:RosterUnasked)) }
# Whether the frame has everything: no row or cost is left for a later one.
function Test-AllIn { (Test-AllRead) -and -not ((Test-LiveOnly) -or $script:GonePending -or $script:AgentPending -or $script:CostPending -or $null -eq $script:ProcTable -or (Test-FeedLeft)) }
function Complete-Start { if (Test-AllIn) { $script:Start = $null } }   # after a frame's rows: whether they were the last to come
function Test-FeedLeft {   # whether a feed has files that it has not read yet
  foreach ($feed in (Get-Feeds)) { if (Get-Variable -Scope Script -ValueOnly -Name $feed.Pending -ErrorAction Ignore) { return $true } }
  return $false
}
# What a start still waits for, for the title; '' once it is over. $top, $goneN: the live sessions of the frame, and how many
# ended ones it has. Counts, not one percentage of it all: how many Cline and Copilot sessions there are is known only as they are read,
# so the ended ones have a total once those are.
function Get-LoadingText([object[]]$top, [int]$goneN) {
  if (-not $script:Start) { return '' }
  $unread = @($top | Where-Object { $_._Unread }).Count; $goneLeft = $script:GonePending + $script:AgentPending
  if ($unread) { "loading details: $($top.Count - $unread) of $($top.Count) session$(if ($top.Count -ne 1) { 's' })" }
  elseif ($goneLeft -and -not (Test-FeedLeft)) { "loading ended sessions: $goneN of $($goneN + $goneLeft)" }
  elseif ($script:CostPending -and -not (Test-LiveOnly) -and -not (Test-FeedLeft)) { $n = ($top | Measure-Object _AgentN -Sum).Sum; "loading subagents' costs: $($n - $script:CostPending) of $n" }
  elseif ($top.Count) { 'loading other sessions' }
  else { 'loading sessions' }
}

# How long after a frame's start the next one is due that nobody asked for, in ms. (A key asks for one at once.)
function Get-FrameGap($view, $packet) { if ($packet.More) { 0 } else { [math]::Max([int]$view.Tick, [int]$packet.Rest) } }

# ---- one process -------------------------------------------------------------------------
# Build, draw, then service keys until the next frame is due. Every key already typed is handled before the next
# frame however long the last one took; a burst (+ + +) is applied together and drawn once.
function Invoke-InProcessLoop($view) {
  $winW = Get-WindowWidth; $winH = Get-WindowHeight
  while ($true) {
    if ((Get-WindowWidth) -ne $winW -or (Get-WindowHeight) -ne $winH) {
      $winW = Get-WindowWidth; $winH = Get-WindowHeight
      Clear-Screen   # the terminal reflows old lines on resize; wipe them, including the last column
    }
    $loopStart = [Diagnostics.Stopwatch]::StartNew()   # a gap runs from frame start to frame start: building and drawing count in it
    $packet = Invoke-Frame $view
    $view.Actions = @(); Sync-View $view $packet
    Complete-PendingCopies $packet $view
    Complete-Front $packet $view
    Complete-Follow $packet $view
    Show-Packet $packet
    while ($true) {
      $r = Read-Keys $view $packet
      if ($r -eq 'quit') {
        # copies asked for just before q: finish them first (their data is one frame away)
        if (@($view.PendingCopies).Count) { Complete-PendingCopies (Invoke-Frame $view) $view }
        return
      }
      $left = (Get-FrameGap $view $packet) - $loopStart.ElapsedMilliseconds
      if ($r -or $left -le 0 -or $view.Rev -ne $packet.Rev -or (Get-WindowWidth) -ne $winW -or (Get-WindowHeight) -ne $winH) { break }
      if (-not (Test-Flash) -and $script:ShownFooter -like '  ►*') { Show-Packet $packet }   # a flash ran out
      # a poll that just finished mid-sleep: draw it now rather than waiting out the gap
      if ($script:Poll -and $script:Poll.Proc.HasExited -and $script:Poll.Out.IsCompleted) { break }
      Start-Sleep -Milliseconds ([math]::Min(20, $left))
    }
  }
}

# ---- worker process ---------------------------------------------------------------------
# By default ctop runs as two processes: this one only reads keys and draws, and a worker (the same
# script, started with -Worker) reads transcripts, the roster and the process table and builds frames.
# One request (the view and the window size) and one reply (the frame) per line, as JSON escaped to
# ASCII so neither side's encoding matters. One request is in flight at a time, always the newest view,
# so a slow frame never stops keys (q included) from being read and acknowledged.
# Closing its input tells the worker to stop: it saves its scan cache and exits on its own. Quitting does
# not wait for that: a worker busy with a slow frame finishes it, finds no one to send it to, and exits.
# (Killing it would lose the cache save.)
function Stop-Worker($w) {
  if (-not $w) { return }
  try { $w.Proc.StandardInput.Close() } catch {}
  try { $null = $w.Proc.WaitForExit(200) } catch {}
}
function Get-WorkerFault($w) {
  $err = ''; try { if ($w.Err.IsCompleted) { $err = ([string]$w.Err.Result -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1) } } catch {}
  $code = ''; try { if ($w.Proc.HasExited) { $code = "exit $($w.Proc.ExitCode)" } } catch {}
  ((@($code, $err) | Where-Object { $_ }) -join ': ')
}
# The worker's own loop: settings came on its first input line (see the top of the script).
function Invoke-WorkerLoop {
  try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch {}
  Initialize-Feed $true
  $first = $true
  while ($null -ne ($line = [Console]::In.ReadLine())) {
    if ($first) { Write-Trace 'first request received'; $first = $false }
    $req = ConvertFrom-Json -InputObject $line
    $script:FixedSize = @{ W = [int]$req.W; H = [int]$req.H }
    $p = Invoke-Frame $req.View
    $json = ConvertTo-AsciiJson $p
    [Console]::Out.WriteLine($json); [Console]::Out.Flush()
    if ($env:CTOP_TRACE -and $script:TracedFrames -lt 6) { $script:TracedFrames++; Write-Trace "frame $($script:TracedFrames) sent: $(@($p.Ids).Count) rows, built in $($script:LastFrameMs) ms, $($json.Length) bytes" }
  }
}
# The live sessions by name, drawn from Claude Code's registry alone, or $null where it has none to list: what the display
# process shows while the worker reads. It asks and reads nothing else, and keeps nothing of it: the feed is the worker's.
# _Room is about the cells that the details will need, a long last action among them, so that fewer columns move when
# those come. It is a guess: the widths kept for later frames are those of cells that were read.
function Get-FirstList($view) {
  $s = @(Select-Sessions @(Get-RegistryRoster)); if (-not $s) { return }
  $script:Start = 'list'; Set-View $view; $procs = Get-ProcessTable
  Format-Frame $view @(foreach ($x in $s) { $r = New-ListedRow $x $procs; $r._Room = @{ 'LAST ACTION' = 120; CWD = ([string]$x.cwd).Length; MODEL = 9 }; $r })
  $script:HighWater = @{}; $script:AutoWidth = @{}
}
# The display process: keys, requests, replies, drawing. Falls back to one process if the worker fails.
function Invoke-FrontendLoop {
  $view = New-View
  $foot = Fit-Hints @(@{ Text = (Hint 'h' 'help'); Drop = 1 }, @{ Text = (Hint 'q' 'quit'); Drop = 0 }) ((Get-WindowWidth) - 1)
  $packet = @{ Lines = @(@{ Text = "  ctop  $(Get-Date -Format 'HH:mm:ss')   starting…"; Inverse = $true }); Footer = $foot.Line; Clicks = @(Get-ClickCells $foot.Items); Ids = @(); PageRows = 10; BodyMap = @(); BodyY0 = 0; Rev = -1 }
  $w = $script:EarlyWorker   # started at the top of the script
  if (-not $w) { return (Invoke-Fallback $view "worker did not start: $($script:EarlyFault)") }
  $sent = -1; $tickSw = [Diagnostics.Stopwatch]::StartNew(); $dirty = $true; $listed = $false
  # "updating…": a key changed the view and its frame has not come within 300 ms (the worker is busy).
  # Only a key starts this clock: the first frame being slow is not a key waiting.
  $keySw = [Diagnostics.Stopwatch]::new(); $keyRev = $null; $noted = $false
  # a frame asked for and not in after 5 s: the screen is that old, so say so (and count up)
  $askSw = [Diagnostics.Stopwatch]::new(); $staleSec = 0
  $winW = Get-WindowWidth; $winH = Get-WindowHeight
  try {
    while ($true) {
      $revBefore = $view.Rev
      $keys = Read-Keys $view $packet
      if ($keys -ne 'quit' -and $view.Rev -ne $revBefore -and $null -eq $keyRev) { $keyRev = $view.Rev; $keySw.Restart(); $noted = $false }
      if ($keys -eq 'quit') {
        # copies asked for just before q: wait (up to 2 s) for the frame that carries their data
        $qsw = [Diagnostics.Stopwatch]::StartNew()
        while (@($view.PendingCopies).Count -and $qsw.ElapsedMilliseconds -lt 2000 -and -not $w.Proc.HasExited) {
          if (-not $w.Reply) {
            $line = ConvertTo-AsciiJson @{ W = $winW; H = $winH; View = $view }
            try { $w.Proc.StandardInput.WriteLine($line); $w.Proc.StandardInput.Flush() }
            catch { Write-SwallowedErrors; break }
            $w.Reply = $w.Proc.StandardOutput.ReadLineAsync()
          }
          if ($w.Reply.Wait(50)) {
            $line = $w.Reply.Result; $w.Reply = $null
            $p = if ($null -ne $line) { Read-WorkerFrame $line }
            if (-not $p) { break }
            Complete-PendingCopies $p $view
          }
        }
        return
      }
      # a key that leaves the view as it is does not wait for the next frame either: what a copy says is shown, and a box it closes goes
      if ($keys) { $sent = -1; if (Test-Flash) { $dirty = $true } }
      if ((Get-WindowWidth) -ne $winW -or (Get-WindowHeight) -ne $winH) {
        $winW = Get-WindowWidth; $winH = Get-WindowHeight; Clear-Screen; $view.Rev++; $dirty = $true
      }
      if ($w.Reply -and $w.Reply.IsCompleted) {
        $line = $null; try { $line = $w.Reply.Result } catch {}
        $w.Reply = $null
        if ($null -eq $line) { return (Invoke-Fallback $view "worker stopped ($(Get-WorkerFault $w))" $w) }
        $got = Read-WorkerFrame $line
        if (-not $got) { return (Invoke-Fallback $view 'worker sent an unreadable frame' $w) }
        $packet = $got; $staleSec = 0
        if ([int]$packet.Rev -eq [int]$view.Rev) { Sync-View $view $packet }
        if ($null -ne $keyRev -and [int]$packet.Rev -ge [int]$keyRev) { $keyRev = $null; $noted = $false }   # the key's frame is in
        Complete-PendingCopies $packet $view
        Complete-Front $packet $view
        Complete-Follow $packet $view
        $dirty = $true
      }
      if (-not $w.Reply) {
        if ($w.Proc.HasExited) { return (Invoke-Fallback $view "worker stopped ($(Get-WorkerFault $w))" $w) }
        if ($view.Rev -ne $sent -or $tickSw.ElapsedMilliseconds -ge (Get-FrameGap $view $packet)) {
          $req = @{ W = $winW; H = $winH; View = $view }
          try { $w.Proc.StandardInput.WriteLine((ConvertTo-AsciiJson $req)); $w.Proc.StandardInput.Flush() }
          catch { return (Invoke-Fallback $view "worker stopped ($(Get-WorkerFault $w))" $w) }
          $w.Reply = $w.Proc.StandardOutput.ReadLineAsync(); $askSw.Restart()
          $sent = $view.Rev; $view.Actions = @(); $tickSw.Restart()
          if (-not $listed) {
            $listed = $true; $list = Get-FirstList $view
            if ($list -and -not $w.Reply.IsCompleted) { $packet = $list; Sync-View $view $packet; $dirty = $true }   # a frame that came meanwhile says more
          }
        }
      }
      $waitSec = if ($w.Reply) { [int][math]::Floor($askSw.ElapsedMilliseconds / 1000) } else { 0 }
      if ($dirty) { Show-Packet $packet; $dirty = $false; Write-SwallowedErrors }   # (the display's own: the worker writes its own)
      elseif ($waitSec -ge 5 -and $waitSec -ne $staleSec) {
        $why = if ([int]$packet.Rev -lt 0) { "  starting: no frame yet after $waitSec s   (q quits)" } else { "  not updated for $waitSec s: the worker is busy   (keys are taken, q quits)" }
        Show-Packet $packet $why; $staleSec = $waitSec; $noted = $true
      }
      elseif ($null -ne $keyRev -and -not $noted -and $keySw.ElapsedMilliseconds -ge 300) {
        Show-Packet $packet '  updating…   (the worker is busy: keys are taken, q quits)'; $noted = $true   # a key, acknowledged
      }
      elseif (-not (Test-Flash) -and $script:ShownFooter -like '  ►*') { Show-Packet $packet }   # a flash ran out
      Start-Sleep -Milliseconds 10
    }
  } finally { Stop-Worker $w }
}
# One reply from the worker, read and checked: the frame, or $null when it is not one (not JSON, or without
# what the display needs). The display treats a worker that sends something else like one that stopped.
function Read-WorkerFrame([string]$line) {
  try { $p = ConvertFrom-Json -InputObject $line -ErrorAction Stop } catch { return $null }
  if ($null -eq $p -or $p.GetType().FullName -ne 'System.Management.Automation.PSCustomObject') { return $null }
  $isInt = { param($v) $v -is [int] -or $v -is [long] }
  if ($p.Lines -isnot [array] -or -not (& $isInt $p.Rev)) { return $null }
  foreach ($l in $p.Lines) { if ($null -ne $l -and $l -isnot [string] -and $l.GetType().FullName -ne 'System.Management.Automation.PSCustomObject') { return $null } }   # a null line draws as blank
  if ($null -ne $p.Footer -and $p.Footer -isnot [string]) { return $null }
  foreach ($list in $p.Ids, $p.Clicks) { if ($null -ne $list -and $list -isnot [array]) { return $null } }
  return $p
}
# No worker: carry on in this process, and say why on the footer for a while.
function Invoke-Fallback($view, [string]$why, $w = $null) {
  Stop-Worker $w
  $script:Mode = 'InProcess'
  Set-Flash "$(Get-PlainSessionText $why); running in one process" 10
  Initialize-Feed
  Invoke-InProcessLoop $view
}

# Windows consoles default to the OEM code page (437), which lacks ▁ ▼ ↑ ↓ … — they print as ? or .
# Switch to UTF-8 for ctop's lifetime; the original is restored on exit.
$origOutEnc = [Console]::OutputEncoding
if ($Snapshot) {
  $cw = $(try { [Console]::WindowWidth } catch { 0 })
  $script:FixedSize = @{ W = $(if ($MaxWidth -gt 0) { $MaxWidth + 1 } elseif ($cw -gt 0) { $cw } else { 201 }); H = 100000 }
  $script:ReadOnly = $true                 # writes nothing: no scan cache, no closed-log entries
  $script:GoneBuildMs = [int]::MaxValue    # every row in the one frame
  foreach ($feed in (Get-Feeds)) { Set-Variable -Scope Script -Name $feed.Budget -Value ([int]::MaxValue) }
}
if ($script:Mode -ne 'Worker') { try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch {} }
try {
  if ($script:Mode -eq 'Worker') { Invoke-WorkerLoop }
  elseif ($Snapshot) {
    Initialize-Feed
    while (-not (Read-Roster) -and $script:Poll) { Start-Sleep -Milliseconds 25 }   # the one frame shows the roster
    # ...and what the sessions run (jobs, CPU, memory): the process table is read after the roster, in the
    # background. Wait for it, a bounded while; if it is not in by then, say so rather than show none.
    if ($null -eq $script:ProcTable) { Start-ProcPoll }   # (as in Invoke-Frame: none has begun without a good answer of claude's, or on Windows PowerShell 5.1)
    $psw = [Diagnostics.Stopwatch]::StartNew()
    while ($script:ProcJob -and $psw.ElapsedMilliseconds -lt 10000) { Read-ProcPoll; if ($script:ProcJob) { Start-Sleep -Milliseconds 25 } }
    $procNote = if ($script:ProcJob) { 'note: process data (jobs, CPU, memory) not read within 10 s: not shown' }
    $packet = Invoke-Frame (New-View)
    $sw = $script:FixedSize.W - 1
    foreach ($item in @($packet.Lines)) {
      $t = Strip-Ansi (Protect-TerminalText $(if ($item -is [string]) { $item } else { [string]$item.Text }))
      [Console]::Out.WriteLine((Limit-Cells $t $sw).TrimEnd())
    }
    if ($procNote) { [Console]::Out.WriteLine($procNote) }
    foreach ($feed in (Get-Feeds)) {
      $pending = Get-Variable -Scope Script -ValueOnly -Name $feed.Pending
      if ($pending) { [Console]::Out.WriteLine("note: $pending $($feed.PendingFiles) not read yet: their rows show what was read before") }
    }
    $unread = @(@($script:ClineManifests.Values) + @($script:ClineMsgCache.Values) | Where-Object { $_.Failed }).Count
    if ($unread) { [Console]::Out.WriteLine("note: $unread Cline file(s) could not be read: a session is not listed, or its row has no figures") }
  }
  else {
    [Console]::CursorVisible = $false
    Clear-Screen
    $Host.UI.RawUI.WindowTitle = 'ctop'
    Enable-Mouse
    Find-Theme
    if ($script:Mode -eq 'InProcess') { Initialize-Feed; Invoke-InProcessLoop (New-View) }
    else { Invoke-FrontendLoop }
  }
}
catch {
  $script:Fatal = $_
}
finally {
  Stop-RosterPoll $script:Poll
  Stop-ProcPoll   # a process-table read still running: end its ps, so nothing holds the process open
  if ($script:FeedOwner) { Save-ScanCache }
  if ($script:Mode -ne 'Worker') {
    try { [Console]::OutputEncoding = $origOutEnc } catch {}
    if (-not $Snapshot) {   # a snapshot changed none of this
      Disable-Mouse   # give the console its QuickEdit / mouse mode back, crash or not
      [Console]::CursorVisible = $true
      $Host.UI.RawUI.WindowTitle = $origTitle
      Set-ConsoleCursor 0 ((Get-WindowHeight) - 1)
      Write-Host ''
    }
    if ($script:Fatal) {
      Write-Host (Protect-TerminalText "ctop $script:CtopVersion stopped: $($script:Fatal.Exception.GetType().Name): $($script:Fatal.Exception.Message)") -ForegroundColor Red
      Write-Host $script:Fatal.ScriptStackTrace -ForegroundColor DarkGray
    }
  }
}
# a crash is a failure to whoever ran ctop (a wrapper, a test): say so on stderr and in the exit status
if ($script:Fatal) {
  [Console]::Error.WriteLine((Protect-TerminalText "ctop $script:CtopVersion stopped: $($script:Fatal.Exception.GetType().Name): $($script:Fatal.Exception.Message)"))
}
if ($script:Fatal) { exit 1 }
