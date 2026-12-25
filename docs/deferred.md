# Deferred bugs and limitations

Known problems left in place on purpose. Each entry says where it is, what happens, and what would fix it.

Flaky tests are listed in `CLAUDE.md`.

## What to fix, in order

The owner wants faults fixed, not queued (23 Dec 2026). This is the order.

1. **Wrong figures, wrong states and crashes:** none
2. **Display and help:** none
3. **Code that only a maintainer meets:** none
4. **Larger, each with a design first:** D116
5. **Not in the queue:** no fix is known, it waits on evidence ctop does not have, or the fix costs more than the fault.
   Each entry keeps what would change that: D4, D5, D6, D7, D8, D11, D12, D13, D14, D15, D17, D18, D22, D23, D26, D30, D31, D32, D38,
   D39, D43, D50, D51, D52, D55, D57, D58, D59, D65, D66, D74, D75, D76, D77, D78, D79, D83, D84, D87, D89, D91, D95, D96,
   D99, D100, D102, D103, D104, D106, D107, D108, D110, D111, D112,
   D113, D114, D115, D117. (D7, D12 and D32 on the owner's word, 24 Dec 2026. Look at
   one again when what its entry says would call for it has happened.)

## Behaviour

### D4. Liveness is a heuristic, not proof of process identity

- **Where:** `Test-ProcessSince`, for Claude Code's registry entries, Cline sessions and, with `-Verified`, Copilot CLI's
  locks. On Windows a registry entry is checked by its `procStart` instead, which is the process's own start time.
- **What happens:** an entry counts as live while its pid names a process that started no later than the session plus 5 s.
  A pid reused within those 5 s is taken for the session. For registry entries and Cline sessions a start time that cannot
  be read (another user's process, a system one) counts as live too, whatever `procStart` says; for a Copilot CLI lock it
  does not. By `procStart`, a process that started within a second of the session's is taken for it. On macOS a job's
  process has no start tick, so a pid reused within two seconds keeps the last one's CPU. A look at the processes that
  leaves out a job that still runs, or its start, loses which call started it: it is looked for again (D74). Where no start is given at
  all, a job on a reused pid keeps the last one's call. Neither was seen outside a test. While the last answer of `claude` stands (10 s,
  build 2026.12.25.3) a session is looked for by its pid alone: one that crashed stays listed that long if its pid was reused within 2 s.
- **What would change that:** what `procStart` holds on Linux and macOS: one look at an entry on each.

### D5. The cache can be fooled by a write that keeps both length and write time

- **Where:** `Test-ClineFresh`. This also applies to the transcript caches that key on length and write time, and to Copilot chats: their SHA-256 prefix check runs only once the file's length or write time has changed.
- **What happens:** a file version is identified by its length and last write time. A writer that changes the content but keeps both is not noticed, and the old state still shows.
- **Transcripts too:** since 2026.12.23.7 a saved scan of the same length and write time is taken without a look at the file's
  start, so a transcript replaced by another with both the same keeps the old one's figures (under 1 in 1,000 starts, Sol's
  estimate on PR #20). So does a subagent's marks file, for whether it has ended (under 1 in 10,000, his estimate on PR #21). One that is longer and begins the same is read on from the old length, whatever was rewritten before it.
- **A session's state too:** a registry file rewritten so is not noticed until `claude` is asked again, 10 s later (build 2026.12.25.3).
  It takes a disk that keeps times to half a second or worse, as FAT's 2 s: `claude` itself takes longer than a tick of NTFS or ext4.
- **Why kept:** ordinary writes change one or the other. A same-length write racing a read on Windows (Node's `fs.writeFileSync`) recovers on the next read.
- **Possible fix:** none planned.

### D6. The retry after a locked file is "after 5 s", not "at 5 s"

- **Where:** `$script:ClineRetrySec`.
- **What happens:** a file that couldn't be opened becomes eligible again after 5 s. The retry itself happens at the next roster update, so recovery can take up to 5 s plus `-RosterInterval`.
- **Why kept:** working as designed; recorded so the "5 s" isn't read as exact.

### D7. `$ErrorActionPreference = 'SilentlyContinue'` is global

- **Where:** the script-level setting near the top of `ctop.ps1`.
- **What happens:** every cmdlet error in ctop is silent unless code checks for it. `CTOP_TRACE` records them, but by default nothing is shown.
  A cell whose step failed can show `-` or its last value, and nothing says that it did. One whole start on one machine swallowed
  two errors (24 Dec 2026), both harmless: a process that had just ended, and no console to ask for its size.
- **Possible fix:** set `SilentlyContinue` only around the reads that expect to fail (files mid-write, processes gone), and keep the default elsewhere.
  It would show little: most reading is done in the worker, whose error output is not on the screen.
- **What would call for it:** a cell with `-` or an old value that proves to hide a fault.

### D8. Copilot chats: "live" is a heuristic

- **Where:** `Update-CopilotRoster` and `New-CopilotRow`.
- **What happens:**
  - VS Code doesn't say which chats are open. ctop counts a chat as live while VS Code runs and the chat was written in the last hour or is unfinished.
  - An unanswered chat is looked for 7 days back. One abandoned within that time, say in a VS Code that crashed, shows as `stalled` or `waiting` until it is answered, cancelled or deleted in VS Code, or until it is 7 days old. Inference, not checked: cancelling it in VS Code marks it finished.
  - A Pending request with no write for 10 min shows as `stalled`.
  - VS Code saves about once a minute, so a finished reply can show as working for up to a minute.
  - On macOS, VS Code's process is not looked for, so it always counts as running.
- **Why kept:** nothing more exact is on disk.
- **Possible fix:** none planned. The macOS check needs a real Mac.

### D11. Fedora 45 is untested: PowerShell 7.6.9 cannot install Pester there

- **Where:** not in ctop: PowerShell itself. CI's Fedora job is pinned to `fedora:44`.
- **What happens:** `./ctop.ps1 -Version` runs and prints the version; then `Install-Module Pester` aborts with "No usable version of libssl was found" (exit 134), so no test runs. Fedora 45's image has `openssl-libs-4.0.3` and only `libssl.so.4` (checked in a `fedora:45` container). Inference: PowerShell 7.6.9's .NET looks for OpenSSL 3 or older, and needs it for network use. Whether ctop itself works there (it makes no network calls) is untested.
- **Why kept:** not ctop's code; the CI job needs Pester, which needs the network.
- **Possible fix:** move CI to `fedora:latest` once a PowerShell release, or a Fedora OpenSSL 3 compatibility package, works there. Neither has been checked.

### D12. One large chat file is read in one go

- **Where:** `Read-CopilotChat` (the whole file is parsed at once); called from `Update-CopilotRoster`, which `Invoke-Frame` calls.
- **What happens:** the per-call budget is checked between files, so a single large chat in the window or the 7-day horizon delays that frame for as long as its read takes: a 28.8 MB chat takes 2.1 s in one roster call on either runtime. The strip's `copilot` cell can't move during it; the frontend shows the screen's age once a frame is 5 s late. Keys still work in the default two-process mode.
  A chat over 64 MB is not read at all (`CopilotMaxBytes`): it has no row, or keeps the one it had below that size. Of 648 chats on
  one machine (24 Dec 2026) 10 are over 5 MB, the largest 102.5 and 78.8 MB; none of these was written to since 11 Oct.
- **Why kept:** the 7-day horizon and the strip's progress cell stand in for a background reader.
- **Possible fix:** read Copilot chats on a background thread (a runspace, since `Start-ThreadJob` may be missing on 5.1), and remember finished chats between runs.
- **What would call for it:** a Copilot chat of tens of MB in use.

### D13. The `copilot` cell goes while a chat that is locked still waits to be read

- **Where:** the end of `Update-CopilotRoster`.
- **What happens:** when the only chats left to read are ones that another program holds open, the strip's `copilot` cell goes,
  and they are read 5 s later without it. (Sol's round 1 on PR #19: under 1% of catch-ups, his estimate.)
- **Why kept:** meant so: a file that can never be opened would keep the cell up for good.
- **What would change that:** a chat seen to stay locked for long, and missed.

### D14. The CACHE countdown can differ from the extension's by about a second

- **Where:** `Update-Scan` (compact boundary, user and assistant lines) and `Get-CacheState`.
- **What happens:** ctop takes a compaction's time from its `compact_boundary` entry, the extension also from the
  `isCompactSummary` one about a second later; and the extension times a live session's calls by when its window got them.
  At a minute's edge the cell can say `cold` for `1m`, and peek and CMP's box a second more or less.
- **Why kept:** 80 of 80 real transcripts agree with the extension's own rule on the cache's start, its length, the
  compaction and the tokens (extension 2.1.323). The time a window got a call is not on disk.

### D15. Without a C# compiler, transcripts are read by a regex reader

- **Where:** `Get-EntryReader` and `Read-EntryRx` (with `Get-JsonRx`), used by `Update-Scan` only when `Import-JsonType` can't compile or load CtopJson.
- **What happens:** the regex reader skips a line shorter than 20 characters or naming none of the kinds read (a newer skipped entry still gives cwd and branch), and reads the lines Claude Code writes as CtopJson does: on 31,800 lines (4,800 real ones) it agrees on every real line. On a 45.6 MB transcript it takes 3.3 to 4.0 s on PowerShell 7 and 9.2 to 9.6 s on Windows PowerShell 5.1, where a field read costs more. It does not read as JSON.parse does:
  - keys written with escapes (`"\u0074ype"`) are not recognized, and numbers other than plain integers (`3.0`, `3e0`) count as 0;
  - a container written twice (a message, a usage, a content) keeps members of the first; a block's `type` or `name` written twice is read from the first;
  - some invalid lines are read: a trailing comma, a mismatched bracket, a bad escape, `+3`, a bareword;
  - on PowerShell 7, an escaped string that looks like a date (a timestamp with an escape in it) is turned into a date by `Unescape-Json`'s `ConvertFrom-Json`.
- **Why kept:** CtopJson compiles wherever PowerShell 7 runs (Roslyn ships with it) and on Windows PowerShell 5.1 (the .NET Framework's `csc`); the fallback is for a machine where even that is blocked. A transcript Claude Code writes holds none of the lines above.
- **Possible fix:** none planned; `CTOP_TRACE` says which reader a process uses.

### D17. A hover box can stay up when the pointer leaves the table without going to another window

- **Where:** `Read-Keys` keeps the last pointer position in `$view.Hover`; `Get-HoverBox` draws from it.
- **Was:** the console sends a mouse record only while the pointer is inside its window (learn.microsoft.com, MOUSE_EVENT_RECORD), so ctop sees no departure, and the box stayed until the pointer came back or a key was pressed. The owner met it daily. Since 2026.12.22.4 `Read-Keys` asks Windows, while a box is up, which window is under the pointer (`Get-PointerOver`), and closes the box when it is not the terminal's. The owner chose this over a time limit (ledger 1222-UM 6, 22 Dec 2026): a limit would also close a box while it is read, and LAST ACTION's holds the whole last reply.
- **What is left:** the box stays when the pointer jumps from a cell to another part of the terminal's own window with no cell between (Windows Terminal's tabs or scroll bar, VS Code's editor beside its terminal), and while the pointer is parked on a cell. Where Windows cannot tell which window is the terminal's (a bare pseudoconsole, a hidden console) or where the pointer is, it closes as before. Where it names no window under the pointer, or finds none that one belongs to, the box closes, as over another window; over the terminal that would take a failed call, and the next pointer move opens a box again (Sol's round 2 on PR #13, by injected failures). A frame already on its way when the pointer leaves is drawn with the box, and the next, about a tick later, without it. After a click on a key of the bottom line with no pointer move before it, a cell's box stays. The box over a key of the bottom line also closes after 10 s (2026.12.22.2). A drag with a button held keeps the old position too, and a busy worker takes a box away only when it answers; a frame drawn again as a message ends can bring its box back for a moment (Sol's rounds 1 and 2 on PR #11).
- **Checked:** in the owner's Windows Terminal and in the terminals of two VS Code windows, a program is told its own terminal's window, 81 of 81 points inside it read as over it, and the live pointer read as over the one it was on and as elsewhere for the others. Not checked: a tab dragged out into a window of its own, and the classic console window.
- **Possible fix:** compare the pointer with the rectangle of the text area. Not worth it unless the rest turns out to be common.

### D18. A Copilot CLI log appended to with no lock held is missed, and so is one kind of rewrite

- **Where:** `Update-CopilotCliRoster` (a folder with no lock whose log was last written before the keep window is not looked
  at again until the folder's own write time moves) and `Update-CopilotCliScan`.
- **What happens:** such a session, appended to, stays unlisted until its folder changes or ctop starts again. And a log
  written anew that is longer, starts with the same bytes and has a line end exactly where ctop had stopped reads as an append.
- **Why kept:** neither has been seen. Every writer seen holds the lock (inference), and a look at every old log on each
  poll is the cost the roster avoids.

### D22. CACHE reads one shape of time; the extension's Date.parse reads many more

- **Where:** `ConvertFrom-CacheTime`.
- **What ctop reads:** a whole date and time with seconds, an optional fraction of any length (cut to the millisecond, as V8 cuts it) and an explicit zone, `Z` or `+hh:mm` / `-hh:mm`, with nothing before or after it: `2026-11-13T12:00:00.000Z`. The date and time as written must exist, and so must the instant in UTC (years 1 to 9999). This is the shape Claude Code writes: every timestamp in a sample of 300 transcripts (150 main, 150 subagent; 200,100 lines, 159,656 timestamps), 2026-11-23, was `YYYY-MM-DDTHH:MM:SS.fffZ`. Anything else is no time: no anchor, request or compaction.
- **What happens:** the extension reads a transcript's times with JavaScript's `Date.parse`, and V8 reads more than ctop does: a date alone (`2026-11-13`, `2026-11`, `2026`, as UTC), no seconds (`12:00Z`), no zone (local time, including the hour a DST change folds or skips), lowercase `t` and `z`, a space for `T`, an offset without its colon (`+0100`), `24:00`, a day past the month's end (`2026-11-31`), six-digit and out-of-range years, a final newline, and its legacy forms (`Fri, 13 Nov 2026 12:00:00 GMT`, `2026/11/13 12:00`, `2026-1-13`, even `1`). A transcript with such a time gets a cache anchor or compaction from the extension and none from ctop. On a 721-case matrix against the extension's own functions (Node 24.22.1, V8 13.6), on both runtimes: 594 cases differ, every one of them a time V8 reads and ctop does not; no time is read by ctop and not by V8, and none is read by both at different instants.
- **Why kept:** no real transcript has been seen with another shape, and reading more of V8's grammar means matching its local-time rules, DST folds, normalisation and runtime differences exactly.
- **Possible fix:** when a real transcript shows another shape, add exactly that shape, with its V8 value as the test.

### D23. Fast mode, US-only inference and the Batch API: what is still priced at standard rates

- **Where:** `Get-Price` (its `$speed`), `Get-PriceFactor`, and the cost line of `Update-Scan`. Since 2026.11.30.3 a Claude Code
  call is priced by its usage's `speed`, `inference_geo` and `service_tier` (the owner's decision, 30 Nov 2026:
  price all three, though none has been seen in this machine's logs). Rates: the pricing page and the fast mode
  page, read 2026-11-30.
- **What happens:**
  - **Not checked against a real fast, US-only or batch call.** The three field names are real: this
    project's Claude Code transcripts hold `"speed":"standard"`, `"inference_geo":"global"` and
    `"service_tier":"standard"` (3,451 of each, counted 2026-11-30). The values ctop prices by (`"fast"`,
    `"us"`, `"batch"`, read exactly) are from the documentation; no transcript on this machine holds one, and
    every test line is written by hand. A value spelled another way would price at standard rates without a
    word. Fast mode in Claude Code on a subscription needs usage credits turned on (the owner tried `/fast`
    on 30 Nov 2026: "Fast mode requires usage credits"), so a live check is a paid step.
  - **Copilot CLI, Copilot chats and Cline** record none of the three (Copilot CLI: 162 sessions'
    `session.usage_record` events searched), so their calls stay at standard rates; Cline reports its own cost.
  - **A fast call on a model with no fast rate on the page** is priced at its standard rates. The page lists
    Fable 5.2, Mythos 5.2, Opus 5.5 and Opus 5; ctop adds Opus 4.8 at the $10/$50 it had until 30 Nov 2026. A
    transcript from when an older model had a fast mode (not on the page now) is under-counted.
  - **A later line of a call that left the three fields out** would re-price the call at standard rates, and
    a line with no model is priced by the last model seen (that part as on `main`). Claude Code repeats the
    whole usage on each line of a reply: of 75,240 calls in 400 transcripts on this machine (2026-12-01), none
    had lines that disagreed on which of the fields were there.
  - **US-only on a model before Claude 4.6** would be multiplied too; the API refuses the parameter there, so
    no such call should exist. **RECACHE after a batch call** is halved like the call, though the next turn
    need not be a batch one.
  - **Priority Tier** is contract pricing, not on the list price page: priced at standard rates.
  - **Peek does not say** that a session's calls were fast, US-only or batch; COST and RECACHE just come out at
    those rates.
- **Possible fix:** run one turn with fast mode on and compare COST with the usage page; add a rate where a real
  transcript shows a mode that is not priced; name the mode on peek's PRICES line.

### D26. Copilot CLI STATE: the cases left

- **Where:** `Update-CopilotCliScan` and `Get-CopilotCliSummary`.
- **What happens:** a `copilot -p` run's permission check shows `waiting` until the CLI denies it unattended: real waits were
  a median 3 ms and at most 4.7 s. And a line ctop cannot parse is skipped (0 of 28,310 real lines), unless it is a permission
  whose `requestId` comes before what cannot be parsed. An error with its turn still open leaves `thinking` (0 of 12).
- **Why kept:** hiding the first could hide a real wait: in 5 of 8 real sessions resumed after `-p`, the log does not say
  how they were resumed.

### D30. Edge cases no real input reaches

- A `claude` launcher that starts but cannot run Claude Code (an npm `.cmd` whose package an update has moved away: Node
  exits 1) gives a failed poll, which keeps the last roster instead of reading the registry. Reproduced with a shim npm's own
  `cmd-shim` generated; a live update not run. A fix changes the rule that a failed poll keeps the roster: the owner's choice.
- Peek's CACHE USE line: a token total past 2^53, read back from a saved scan, is not exact, and a count near
  `decimal.MaxValue` overflows. A later line of a recent call can change the call's saving but not its token counts, which
  are taken at first sight, as COST's are (D23).
- COST, Claude Code: a reply's later line that comes more than 8 replies after its last one is not counted (none in 4,582 real
  transcripts, counted 2026-11-23).
- A copy key queued behind another waits for the next frame that is due by itself: up to the tick, 250 ms by default, or longer where a
  frame takes over half of that.
- A settings file that is being rewritten at the moment when ctop forgets those it has read (once an hour): what it set is not known
  until the next look, 5 s later.
- What ctop remembers of a subagent's marks and launcher, of a session's compactions and list of subagent files, and of a Cline session's
  last action stays for as long as ctop runs (read in the code; its size was not measured).
- When the `claude` command will not start and no session is found, the empty table still names `claude agents --json` as the
  source.

### D31. Two parts of the design review not taken

- **Where:** Astra's design review at `a785237` proposed twelve steps (`docs/design-review.md`): six are in `docs/refactor-plan.md`, as five steps, and
  the others came with 2026.12.24.5, but for these two.
- **What happens:**
  - `Get-LastAction` finds where a turn begins by looking for pieces of text in a transcript's line, where the review asks for the parsed
    fields (step 5). In all 6,366 transcripts on one machine (10.5 GB, 1,452,876 lines of a user or of Claude, 24 Dec 2026) no line reads
    differently by the two. The text of 81 names a call whose result it does not bring, and none of those calls was one of the same file.
  - Help and the closed-sessions log have a loop of their own (step 12), so no frame is asked for while one is open. As it closes, the table
    is as it was when the page opened, until the next frame comes; and a session that ended meanwhile goes into the log only then.
- **Why kept:** parsing every line costs time in each frame, most where a tool's result is large. The loop costs a user one frame.
- **What would change it:** Claude Code writing its lines in another form (blanks between a name and its value, for one), or text of that form
  inside a line that is no turn's start; a page that has to show something live.

### D32. VS Code and VS Code Insiders: two chat orders under one budget

- **Where:** `Update-CopilotRoster` sorts each product's chats on its own and reads VS Code's before Insiders',
  under one frame's budget.
- **What happens:** with both products installed and more chats to read than a frame has time for, an Insiders
  chat newer than every VS Code one can wait an extra frame or more. This is the same on `main` (2026.11.29.1).
- **Why kept:** the shared budget was found by Sol's round 1 on PR #7 (29 Nov 2026). Two fixes in a row
  each opened new classes (read capacity, then frame latency with one product), so the part was taken out at
  the three-round limit.
- **Possible fix:** one candidate order across products without counting a later product's discovery against
  an earlier product's reads, nor granting extra time when there is one product.
- **What would call for it:** a user of ctop with chats in both products.

### D38. Job rows: what a hidden owner and a narrow window leave out

- **Where:** job rows (2026.12.14.1): `New-JobRow`, the job attribution and row gates in `Build-Rows`, the transcript
  classifier's `NoteOnly`, `Get-JobOwnerId`, `Build-JobPeek`, and the cursor, peek and copy lookups in
  `Invoke-Frame`. Found in Sol's preliminary skim of PR #18 at `f0ad052`
  (14 Dec 2026, `C:/work/jobs/ctop-pr18-prelim/final.md`), weighed NOTEs there or argued to NOTEs by the owner's
  choice (ledger 1214-KS 7, option (a)).
- **What happens:**
  - With subagent rows hidden (`s` off), a subagent's job row is listed under its session, and `t`, `y` and `n` on
    it copy that session's (as the CHANGELOG and help say; its own peek and `d` are the job's); the session's peek
    shows only a count of its subagents' jobs, as on `main`, and toggling `s` closes a peek open on the subagent
    or on one of its jobs (the job row's id names the row it is listed under).
  - At 80 columns a job row shows no CPU: it is in LAST ACTION, which that width drops for every row, as on `main`.
    Its age is in STATE (`running 46m`) at every width.
  - A subagent marked as finished whose last call has no result: its peek shows that call's command as running, and its row reads
    `awaiting job`.
  - A job whose PID is reused by another job of the same owner, with no frame between, keeps the old row's id, so
    the cursor stays on the new job.
  - A copy key pressed on a job row as it leaves, while an older worker reply is in flight, can be dropped (about
    one frame).
  - On Windows PowerShell 5.1, an owner id holding `|` defeats `Get-JobOwnerId` (a synthetic id; no real session
    or agent id has one).
  - When a peek closes because its job and owner both went, the first table frame after it shows no hover box (the
    next one does).
  - A task notification that lands after a finished reply lets a session's job rows show while its transcript
    reads `thinking` (the 423 case). One the session does take up shows them until the model's first reply
    line lands, if the supervisor's `idle` has not cleared by then. A session with no supervisor status whose
    transcript ends in an untaken notification reads `thinking`, and lists no job rows (Sol's round 1 on 7b91e58,
    a fixture; how often a live roster entry has no status is not known). Sol's fresh round on 867c7b7 found
    more shapes that list none (the reply before the notification a plain string, an attachment line the
    prefilter takes for a record, or that reply outside the first 256 KB of the tail), and one that lists them in
    a later turn: a text preamble that lands before the supervisor's `idle` clears. All fixtures; how often each
    happens live is not known.
  - A `d` pressed as a job row goes can say the wrong thing: with its owner gone too, the session's "no ID"
    flash; when its owner merely took a new turn, "that job has ended" though the process still runs.
  - The job page shows a tab in a command as one space (a terminal page has no tab), so a `<<-` heredoc's
    indentation reads as spaces.
  - A job's TITLE drops a backslash before a double quote on a POSIX `ps` line (`printf "a\"b"` shows as
    `printf "a"b"`): the label's clean-up turns `\"` into `"` whatever the line's source. Its peek keeps it.
  - The command is rebuilt by undoing Claude Code's quoting of the process line (`Get-JobCommand`), read against
    Claude Code 2.1.329's quote builder: `''`, a bare `[A-Za-z0-9_./:=@+,-]` word, or single quotes with `'"'"'`.
    A later Claude Code that quotes differently, or whose wrapper runs an unquoted `eval` of its own before the job's
    (2.1.329's runs none; its macOS `git grep` helper's quoted `'eval'` is skipped), shows the wrong command. So does a
    snapshot path holding `{`, `;`, `&` or `|` and then `eval ` (`Research & Eval Results`): the path's text is taken
    for the job's. The transcript's Bash call holds the command as written; reading it from there would end this.
- **Why kept:** each needs `s` off, a rare timing, a synthetic id or a later Claude Code, shows right in the peek, or is
  harm `main` already does; none makes the main path (a session waiting on its jobs lists them) fail.
- **Possible fix:** carry the launcher on the row and resolve keys, peek and eligibility from it whatever row is
  drawn above it (Sol's invariant: "a job's eligibility and action target follow its launcher throughout the
  job's lifetime"); add the job's start time to the row id. Since 2026.12.24.6 a job keeps the call that started it, and
  its launcher with that; what is left here costs less than another mechanism for it.


### D39. VS Code's session: what the match does not cover

- **Where:** `Get-CodeWindowTitles`, `ConvertFrom-CodeTitle`, `Test-CodeLabel`, `Find-CodeSessions` and
  `Update-CodeFocus` (2026.12.15.1), and `CtopCon.Win` in the console helper's source.
- **What happens:**
  - Only VS Code's default window title (`<tab> - <folder> - Visual Studio Code`) is read. A custom
    `window.title`, a profile name, the unsaved-changes dot, a multi-root workspace, a remote window
    (`[WSL: …]`, `[SSH: …]`) and VS Code Insiders mark nothing.
  - Claude Code in the sidebar instead of an editor tab marks nothing (inference: the window title then names the
    active file). Copilot chats are left out: their tab labels were not seen.
  - The 24-character cut and its `…` were read from two windows on one machine (14 and 15 Dec 2026). A title of
    25 characters matches whether shown whole or cut.
  - A file tab whose name is exactly a VS Code session's title or name, or that title's first 24 characters and `…`
    (a file literally named so), in that session's folder, marks the session, and `f` and the follow go to it (Sol's preliminary skim of PR #19, H1, 15 Dec 2026, `C:/work/jobs/ctop-pr19-prelim/final.md`;
    the README, help and CHANGELOG say so). So does a tab whose label a session renamed away from while another
    listed session now has that title, until the tab's label catches up.
  - A workspace folder whose name holds ` - ` is split at the last one, so its sessions are not matched.
  - The rule that two folders of one name mark nothing counts only folders with a listed session started in VS Code:
    a second checkout whose only listed sessions run in a terminal does not make the name ambiguous (Sol's round 1,
    `C:/work/jobs/ctop-pr19-round1/final.md`). A wrong mark then also needs that checkout's window to show a label
    exactly equal to the other checkout's session's title.
  - A tab switched within one frame before a peek closes can still move the cursor once the peek is closed; so can
    `f` pressed and then an arrow key before the frame answering `f` is drawn (the cursor goes to VS Code's session).
  - The mark widens STATE's measuring: a few ms a frame at 300 gone rows were measured before the width check was
    limited to marked and badged rows (Sol, same skim); not measured since.
  - "The window used last" is the first VS Code window in `EnumWindows`' order, which walks the Z order; seen to
    follow the focus twice on this machine, not documented by Microsoft as an order.
  - The first session ctop sees in that window moves nothing: following starts on the first change after ctop
    starts (or after the worker restarts).
  - A session given no prompt yet has no title, so its tab is not matched, and a window showing one has no mark; it
    is matched once its first prompt gives it a title (the owner, 15 Dec 2026: a third window's two new sessions
    showed no mark until one was prompted). What such a tab's label is was not seen.
  - Linux and macOS: no mark, and `f` says Windows only. Inference, not tried: on X11 the same titles in the same
    order are readable (`xprop -root _NET_CLIENT_LIST_STACKING`, then each window's `_NET_WM_NAME`); Wayland
    compositors do not let one program read another's window titles; macOS gives window titles only to a program
    with the Screen Recording permission.
- **Why kept:** every case fails to no mark but three: a file named exactly as a session's title in its folder, a
  rename onto another session's old title, and a switch or key within one frame of closing a peek or pressing `f`;
  each needs a coincidence of names or timing, and moving the cursor again undoes it.
- **Possible fix:** read the window title's shape from VS Code's `window.title` setting; ask the Claude Code
  extension which session its active tab holds, if it ever says.

### D43. In a window of a few columns or lines, things are cut

- **Where:** `Layout-Columns`, `Fit-Hints`, `Wrap-Line` and the frame's final cut.
- **What happens:** below about 12 columns a row's `[peer ID]` is cut at the window's edge, a width at which no other column shows
  (Sol's round 1 on PR #2), and so is the key that closes: under 12 columns in a peek, 11 in help and 9 in the table. Below 21
  columns peek's sparkline goes on in a second line. A character two cells wide does not show in a line of one; under 19 columns
  a job's command that has any, or wide gaps, breaks its lines in odd places (Sol, round 1 on PR #24). In a window under 4 lines the
  table shows no row, and in one of 2 a peek shows its title only; under 38 columns the title bar's count is cut in the middle; in one of 4, the box over a key of the bottom line can cover the
  selected row. (The bottom line and the rest: Sol's rounds on PR #19.)
- **Possible fix:** none planned; a window that small shows nothing usable.

### D50. Help's first page leaves out the rarer states and glyphs

- **Where:** `Get-HelpCheatSheet`: the ACTIVITY legend names `░` awaiting only, though polling samples it too;
  the first page names no job `running`, `orphaned`, Copilot's `stalled` or Cline's `pending`.
- **What happens:** a user meets those on the table and finds them in the reference, not on the first page,
  which has no room left at 80x24. Sol's round 1 on PR #4 (`C:/work/jobs/ctop-pr4-round1/final.md`) found no
  decision that goes wrong for want of them.
- **Possible fix:** a fifth BUSY/DONE line if the page ever gains room. Cline's `pending` has no entry in the
  reference either (Sol's round 2).

### D51. Help's asks: cue points at a column a narrow window hides

- **Where:** `Get-HelpCheatSheet`'s NEEDS YOU line "asks: in LAST ACTION"; at 80 columns the table hides LAST
  ACTION, in the ordinary layout and in compact (as on `main`).
- **What happens:** at that width the cue's column is not on screen; peek (Enter) shows LAST ACTION and the
  QUESTION. Sol's round 3 on PR #4 (`C:/work/jobs/ctop-pr4-round1/final3.md`).
- **Possible fix:** say "(peek shows it)" on the cue when the page gains room, or keep LAST ACTION at 80 columns.

### D52. A reused PID can carry the last session's peer ID, if that session's record has no start time

- **Where:** `Read-Roster`'s registry lookup by PID, on the `claude agents --json` path.
- **What happens:** a record that names another session and no `startedAt` is taken for a session that began a new
  conversation in the same process. Every record seen has a start.
- **Why kept:** without the start, nothing tells the two apart.

### D55. A session with a peer ID but no name

- **Where:** `Get-RowPeerId`, `Format-Contact`.
- **What happens:** ctop shows its ID, and the contact says to name it first. Whether Claude Code lists such a
  session, and can message it, is untested.
- **Possible fix:** try it with a live unnamed session, then make the two agree.

### D57. A terminal's answer can outlive ctop

- **Where:** `Read-TerminalReply`, and quitting.
- **What happens:** an answer later than ten seconds is read as keys, and one still coming at `q` goes to the shell. No
  terminal has been seen to do either.
- **Possible fix:** on quitting, wait briefly for an answer still owed.

### D58. A key typed in the middle of a terminal's answer can let its rest act as keys

- **Where:** `Read-TerminalReply`.
- **What happens:** the answer and your keys come the same way, so a key that lands inside the answer's first characters
  hides it, and a `c` or `\` inside it ends it early; the rest is read as keys, and `d` copies an ID. It needs an answer
  (about 24 characters) that arrives in pieces, and a key pressed between them, in ctop's first ten seconds. Seen only
  in a test that puts the key there.
  In the same way, `[?` typed just before an answer whose Esc was already let go as a key hides that answer, and an Esc
  typed there is taken as part of it.
- **Possible fix:** take no command until the queue has been quiet for a moment after part of an answer was seen.

### D59. The kind of a compaction is worked out from times, and can be wrong when they are odd

- **Where:** `Set-CompactKind`, and the `compact_boundary` branch of `Update-Scan`.
- **What happens:** an automatic compaction reads `full` until its summary is read, a moment later, and stays so when the
  summary, or a time, is missing. A background notification that arrives after a long idle time counts as a prompt
  (`after a break`). A boundary of a sidechain, or one whose time does not read, can take or give another's kind. None of
  these was among 183 compactions on one machine.
- **Possible fix:** also read Claude Code's own mark, `precomputed`, once it is documented.

### D65. A launched session that is run again elsewhere moves its cost, and what it launches, between launchers

- **Where:** `$script:Launched` in `Sort-Rows`, which keeps one launch for each session, the last one, not one for each run of it.
- **What happens:** P's job launches C. If another session's job then resumes C, C's whole cost counts for that session
  and none of it for P. If you resume C yourself and it launches D, D's cost is added to P's `Σ` too. C's own later cost
  is not, unless C is a `claude -p` session that you resumed and ended while no ctop ran: its transcript does not say when a run began,
  so ctop, started again within the keep window of its first end, takes your run for the launched one.
- **Why kept:** none of the 188 Claude Code sessions on one machine that a program launched was ever resumed. A script there did
  resume three Copilot CLI ones, 6 or 7 times each in an evening (24 Dec 2026); whether other sessions launched some of those runs, their
  logs do not say.
- **Possible fix:** remember each run (session ID and start, as the log's launch lines have it) with what it cost and what it launched.

### D66. TURNS counts by the shapes Claude Code writes today

- **Where:** `Update-Scan`, where `Turns` goes up.
- **What happens:** an interruption written as plain text or with spaces in its JSON, a message from another session
  without `isMeta`, and a notification inside a content block would each count as a turn. None is in 1,052 transcripts on
  one machine (12,211 notifications and 49 interruptions). So would a notification or command output without its closing
  tag, or with text after it: one of those notifications, a cloud review's, has its findings after the tag. So would one
  whose text holds its own closing tag. `main` counted them all. The other way round, a prompt that is nothing but a
  pasted notification or command output is not counted, nor is a prompt typed while Claude worked that does not say who
  sent it (no `origin`: 13 of 1,256 on the same machine, from older versions). A prompt typed while Claude worked is known
  by its exact JSON text, which another spacing would hide and another attachment that quotes it would add (none of 234 on
  that machine).
- **Possible fix:** read the entry's own mark of where it came from (`origin`, `promptSource`), once it is documented.

### D74. Whose a process is: what a call's command can't tell

- **Where:** `Split-Jobs`, `Find-JobCall` and `Find-NearestCaller` (2026.12.24.6), and what reads their answer: peek, STATE and its color.
- **What happens:**
  - The PowerShell tool's command can't be read from outside, so the time decides whose its process is, and its newest process since
    the call is taken for the open call's. If one reply starts a PowerShell job in the background and then makes a PowerShell call that
    waits for your approval, peek shows the job's time on that call, and it stays green. Of 75,842 shell calls on one machine
    in 14 days, none was the PowerShell tool's. The same goes for a command that a hook or a later Claude Code writes otherwise. And a `claude -p`
    run whose output holds no records does not read `polling` while such a command waits in a loop.
  - ctop starts while a job runs: its call is looked for among the last 40 of each row listed. An agent's job whose call is older than
    those, or whose agent has left the keep window, goes to the session. In those 14 days that was 2.9 and 1.4 of the 48.7
    hours that agents' background jobs ran; with five starts a day (a guess), one job in 3,000 or fewer.
  - A job keeps the first call it is matched to. Two that run the same command can have each other's: called within 2 s,
    or both running as ctop starts. If a job's own call is not in the transcript yet and an earlier one of the same command is, that one
    has the job for good; then the open call shows no process, and turns red after 2 minutes while its command runs. Not seen: the
    call was there before its command ran in 5 of 5 tries (24 Dec 2026).
  - As ctop starts, a call that still runs but has 40 later shell calls beside it is not matched: peek lists its command under JOBS.
  - The 2 minutes to red count from the transcript's last write, so a task notification that lands while a call waits for your
    approval starts them again.
  - A call that starts no process and takes over 2 minutes with nothing wrong (a slow MCP tool) turns red.
  - A call of the newest reply is missed when the reply's earlier lines are outside the tail that is read (256 KB; up to
    16 MB while no reply is in it), or when a prompt lies between its lines; its process then stays under JOBS.
  - A task notification that lands after you interrupted a turn makes STATE `thinking` until the next entry.
  - A call's result is looked for in the record's text: a blank after `"tool_use_id":`, or a user record that names the
    call in another field, would be misread; so would a subagent's record in an old transcript with a blank after
    `"isSidechain":`. None was seen. A result read while it is half written ends the call a
    moment early.
  - `ps` on macOS prints a command of several lines as several lines (inference, not run): such a command has no call, so the time
    decides, and while it runs it stays under JOBS.
- **What would change that:** a process that names its call, or Claude Code's own record of its background tasks, if one is documented.


### D75. In a very small window, the marks' hover box loses its text

- **Where:** `Get-HoverParts` and `Get-HoverBox` (2026.12.22.1).
- **What happens:** where the hover box has room for only a few lines, a long STATE can push out the words that explain `◆` or
  `◇`, and a window under about 9 lines cuts the longest keys' words. From Sol's round 1 on PR #10.
- **Possible fix:** put the mark's words first in the box.

### D76. What the bottom line's boxes leave unsaid

- **Where:** `Get-FooterItems` (2026.12.22.2).
- **What happens:** `o` does not say how subagents, launched sessions and ended sessions are placed; `v` does not say that
  a wrapped cell still ends after its lines (`-WrapLines`); `j` does not say that a hidden subagent's job goes under the
  session, nor that peek lists it on the subagent only; `p`, `t`, `y` and `n` on a job's row copy its owner's, and `t` does
  nothing where there is no transcript. From Sol's round 2 on PR #11. Help says most of it.
- **Possible fix:** none planned: a box is a few lines, to be read at a glance.

### D77. With `-NoColor`, the rows beside a hover box still lose their look

- **Where:** `Add-HoverBox`, and `Write-Frame`'s way without color.
- **Problem:** with `-NoColor`, a dim row under a hover box turns bright, and the selected row loses its inverse, on the lines
  the box lies over. In color this is cured (2026.12.22.3): the box is put into the row's painted text. Without color a line
  has no codes to keep, and `Write-Frame` sets one console color for a whole line. Read from the code, not seen.
- **Possible fix:** let a line without color be drawn in parts, each with its own console color. Not worth it unless someone
  uses `-NoColor` with the mouse.

### D78. A color sequence cut short in a name can take up to three letters after it

- **Where:** lines that are put together first and cleaned whole: the hover box's MODEL and CTX, a subagent's NAME, and peek's TOOLS,
  JOBS, HOOK, LAUNCHED and LAST ACTION.
- **What happens:** a name that ends in the start of a color sequence takes what follows for its end. Nothing reaches the
  terminal. (Read in the code while the messages of the bottom line were cured, 2026.12.23.6.)
- **Why kept:** no name seen has one.
- **Possible fix:** clean each name before it goes into its line, as the messages do.

### D79. Two limits of the tooltips on hiding stopped subagents

- **Where:** the boxes over `s subagents` and `+/- keep` (`Get-FooterItems`), `Test-SubagentListed`.
- **Problem:** in a window 6 lines high the `s` box is cut before `keep 0`. And a subagent shown as thinking that has written
  nothing for over 15 minutes goes at `keep 0` too, though it does not read stopped; that rule is meant (it is a transcript
  ctop misreads), and the boxes do not say it (Sol's round 2 on PR #12).
- **Possible fix:** none planned.

### D83. After a long STATE, a narrower window can hide a column for 5 minutes

- **Where:** `Layout-Columns` drops columns that do not fit beside the widths `Auto-Width` holds.
- **Problem:** in a window of about 100 to 200 columns, a long STATE or MODEL can push out a whole column (COST, BRANCH, AGE
  or CWD, by the width). It came back after about 5 seconds; since 2026.12.22.4 it takes 5 minutes. Measured on one made-up
  row over 321 widths: 87 lose a column after `awaiting 2 jobs`, 141 after `waiting: permission prompt`; at 208, none.
- **Possible fix:** drop a held width before dropping a column. Not done: the column would come and go with each state, which
  is what the hold is for. The owner's window is 208 wide; ask if someone on a narrower one minds.

### D84. TURN can still restart partway through a turn

- **Where:** `Update-Scan`, which moves `TurnStart` on every user entry but a tool result, a compaction's summary, and three
  it knows by their shape: a skill's text with its link to the call, a stop hook's feedback and a goal's check-in as text.
- **What happens:** a report or a message that arrives before Claude's first reply moves it: the transcript does not say
  which of them started the work. Over 73 transcripts of 14 days on one machine, at most 18 of 163 turns of 10 minutes or
  more read a minute or more short for it.
- **Possible fix:** none known.

### D87. What a `claude -p` run that saves no transcript can show, and what some of them cost

- **Where:** `Get-OutputCost`, `Find-OutputStream`, `Complete-RunAction`, `Get-RunAgents`. `--no-session-persistence` writes no
  transcript. ctop takes what the run's command line, its processes and its subagents' `.meta.json` tell, and what its own
  output says: in a file in the run's folder or the one above (107 of 113 such runs on one computer, 23 Dec 2026), or back in
  the session that launched it.
- **A `json` or plain-text run has no live CTX, CACHE, TOOLS or COST, and no way to them is known.** Checked 23 Dec 2026 on Windows
  with Claude Code 2.1.329, in free runs against a stand-in API: between its start and its end such a run writes no token,
  context or cost figure anywhere, and with Read, Grep and Glob as its only tools it writes nothing at all; its registry entry
  says busy throughout; `~/.claude.json` gets no figures from it; no request its message pipe takes returns any; its byte
  counters leave out the network. Linux and macOS not checked. Claude Code's OpenTelemetry export gave the prompt,
  model, effort, tokens, cost and tool calls live, but it is off unless a user turns it on, and a run with
  `--setting-sources ""` does not read it from the user's settings: the owner decided the same day that ctop cannot rely
  on users having it. Leaving out `--no-session-persistence` gives a run an ordinary row.
- **The cost is not known** of a run with plain-text output, or whose output goes to another folder, to a program, into
  UTF-16, or into a file last written over a minute before the end was seen; peek says so of the launcher's total;
  `x` lists only the ends ctop saw, with the cost, and no total holds it. One that ends within a poll or two of its start
  (about 5 s) may never be known for a `claude -p` run: it stays in the table as a closed session with nothing in its row.
- **The launcher is not known** of a run that no ctop saw running (D115), nor of one whose starting shell ended before ctop
  looked, unless a shell of Claude Code's own is left between the two: that names a file of its session (`Get-ShellFile`), which ctop
  learns from any shell it sees under that session. Git Bash on Windows leaves one where the command starts a Windows program with `&`;
  where it starts `nohup`, `env` or a script, that takes the shell's place (seen with the first two, 25 Dec 2026).
  Of 15 launches with `&` in 14 days on one computer at least 8 were through a script or `env`, counted by their commands (24 Dec 2026).
- **Other cells:** without `--name`, a run whose prompt came by stdin has no TITLE, and on macOS none has (`ps` does not say
  there where one argument ends). A run given several prompts (`--input-format stream-json`) counts as one. Its row is empty
  until the first look at the processes, some 5 s. A command that one of its subagents runs shows as the run's own.
- **A `stream-json` output** gives a reply's output tokens as they were when the reply began (20 in the records against 94 in the
  result, one real run). So COST is a least amount until the end, with a `+`; a run that is killed leaves that amount, and the
  `+`, in its launcher's total. The amount is rounded to the cent as any other, up as well as down.
- **Which stream is found (PR #16's rounds 1 to 3):** a run's first record has to name its session within the file's first
  64 KB. Runs started together into one file, as several in one call that is not redirected are, write theirs at once, some
  6 KB each: of 13 such, 12 were found. One further on has a row like a `json` run's. MODEL is the one asked
  for until the first reply. A run that ends in an error reads `working` for its last poll. Files are looked through again on
  each poll until a stream is found.
- **Whose a record is** goes by the text of its line: it has the run's `"session_id"`, and a subagent's has a
  `"parent_tool_use_id"`. A tool whose own input has a field of either name would mislead that: none of 1,475,691 lines of
  6,190 transcripts on one computer has one (23 Dec 2026).
- **The command line:** `-nName`, a name written onto its option, gives no TITLE. An option newer than ctop's lists that takes
  a value which looks like an option (`--later --model=x`) has that value read as the option.
- **The cost taken from the launcher's transcript** is the last figure there beside the run's session ID: a later message that
  quotes another figure for the same ID is taken for it (under 1%, his estimate). A run started with `--resume` and
  `--no-session-persistence` has an old transcript: ctop reads that, and not the run's output (a fixture; not tried).
- **Its subagents** show no CTX, TOOLS or COST. In a `stream-json` run the output has their records, by the ID of the call that
  started them: ctop counts those in the run's cost and shows them nowhere else. How long one ran is known only if ctop saw it
  running, for Claude Code makes its `.meta.json` anew as it ends.
- **The launcher's tasks folder** is `<temp>/claude/<hash>/<session ID>/tasks` (seen on Windows). Elsewhere ctop looks in
  `/tmp/claude-…`, as Claude Code's own code names it: not tested there. A call's result that Claude Code cuts short for its
  length can leave out the cost.
- **Also (PR #15's round 1), each estimated under 1% of batches of runs:** two results for one session ID, in two files or
  in two runs, can give the older one's cost; a cost that is no number stops that poll's reading; a cost of $0 is in the
  total and not in `x`; a run that takes another's pid in the
  poll its registry entry is missing is given the other's kind and peer ID.
- **Also (its round 2), each estimated under 1%:** ctop reads a file's first 64 KB and last MB, so a result in the middle of a
  longer file that several runs add to is missed; a file read while its last figure is half written gives that half; one
  that a run adds to after ctop read it for another run of the same poll is not read again. On macOS, where the words are all
  there is, an option's text that holds `--model x` can be taken for the model, and a prompt's `--no-session-persistence`
  for the option, until that run's transcript appears.
- **Possible fix:** a subagent's figures from the run's `stream-json` records; `x` could say of a killed run's cost that it is at
  least that. For the live figures of a `json` or plain-text run, none known.

### D89. A resumed session whose transcript has a cost and no prompt has no RATE

- **Where:** `Get-CostAt`, which tells the runs in a transcript apart by their first prompts.
- **What happens:** with none, what the present run cost reads as nothing. None of 129 transcripts was so (23 Dec 2026).
- **Why kept:** nothing else in the transcript says where one run ends and the next begins.

### D91. A million dollars is cut in its cell

- **Where:** `Format-Dollars`, for COST, RATE and `Σ`, 7 cells wide.
- **What happens:** `$1,000k+` ends in an ellipsis. The highest COST seen is $552 (23 Dec 2026).
- **Why kept:** no session comes near it.

### D95. A fast turn of the wheel in peek can pass a long one, and its stop goes by the clock

- **Where:** `Read-Keys` and `Step-Wheel` (Sol, round 1 on PR #18).
- **What happens:** a fast turn over peeks that fit passes a long one that was not drawn yet, and so does a notch right behind `↑` or `↓`
  (Sol, round 1 on PR #24). A terminal that reports several notches at once moves one row for them. A notch in the moment between another key, or a change of the window's size, and the next frame, over a
  peek that fits, is used up instead of going to the next row's.
- **Also:** the 0.4 s stop at a peek's end is told by the computer's clock: set back in those moments, it ends early or lasts
  up to 0.4 s more (Sol, round 2 on PR #18; under 0.1% of stops, his estimate).
- **Why kept:** turning back undoes it, or one more notch does, and the length is known only once a peek is built.

### D96. A run whose starter has ended hangs from nothing

- **Where:** `Update-JobMap`, which follows parent ids through the process table; the same before 2026.12.23.5 (Sol, round 1 on PR #18).
- **What happens:** when a process between a session and a run it started ends first, the run is no longer in that session's job.
  From then on it is not drawn under it, unless ctop saw the launch before; then its cost stays in the launcher's `Σ`.
- **Why kept:** the process table has no trace of who started the one that ended.

### D99. Until claude answers, the first list is the registry's word alone

- **Where:** `Initialize-Feed` and `Read-Roster` (Sol, round 1 on PR #20).
- **What happens:** a session that ends, or is cleared, between the first list and claude's first answer is not in the
  closed-sessions log. While claude keeps failing, one that has ended stays listed, under `poll FAILED`.
- **Why kept:** under 1% of starts each, his estimate. Before 2026.12.23.7 ctop did not know of a session that ended before
  claude's first answer either, and a failing claude has always left the last list standing.
- **The list and the details too,** since 2026.12.24.1: the display process reads the registry for the list, and the worker reads it
  again for the details. A session that only the worker found shows at once with its details, not by name first. Where two entries
  name one process, the list takes the one that started last and the details the one written to last (under 1 in 100 and 1 in 1,000
  starts, Sol's estimates on PR #21). The next frame is right.

### D100. A killed subagent that Claude Code did not mark finished looks at work

- **Where:** `Test-Finished` and the state read from the end of its transcript; the same in every version so far.
- **What happens:** if its transcript ends in a call that never got a result, that reads as a call that is running: the row says
  `working` while its session runs, however old it is. A stop that Claude Code records in the transcript reads as stopped.
- **What would change that:** another sign that a subagent has ended. 529 of 536 had the mark on the owner's machine
  (23 Dec 2026), and none of the other 7 was listed as working.

### D102. Claude's first answer can leave a launched session wrong in its launcher's total

- **Where:** `Read-Roster`, where the first answer starts the launches (`$script:Launched`) anew (Sol, round 2 on PR #20).
- **What happens:** a launch seen before that answer is recorded again only if the processes still show who launched whom; if the
  process between them has ended by then, its cost is left out. And where claude cannot be started, the registry's list stands
  for its answer: a session that a later, real answer does not have stays in the total, as before 2026.12.23.7.
- **Why kept:** well under 1% of starts each, his estimate. Before, ctop knew of no launch that early.
- **Possible fix:** keep who launched a session with the session, by both processes' ids and start times, and the list's source
  with the list.

### D103. A key can go to the row that was selected before, while a frame is on its way

- **Where:** `Sync-View` and `Invoke-FrontendLoop`: a key counts at once, the screen is the last frame that came (Sol, round 1 on
  PR #21; the same in every version with a worker).
- **What happens:** with two keys within one frame's time, a frame asked for before the first can come between them and show another
  row as selected; the second key, `y` say, still goes to the first one's row. The message names what was copied. Also: the clock in the title is the last
  frame's, so it stands still while ctop starts, between the list and the details.
- **Why kept:** under 1 in 100 starts, his estimate, and a second try works.
- **Possible fix:** one identity for the row that shows and the row that keys go to.

### D104. What can still move a session, or its name, as the details come

- **Where:** `Render-Table`, `Format-Row`, `Find-MergedName` and `Layout-Columns` (Sol, round 1 on PR #22).
- **What happens:** the first list cannot know what it has not read.
  - A name breaks at another word where the columns get another width: where every last action is short, NAME grows into the room
    left. In a window of 208, 6 of his 16 made-up sessions' names did, and 12 before 2026.12.24.2.
  - A title counts as the name again till it is read, but for a name that ends as Claude Code's own do (`-3f`). A name you gave
    that ends so is cut to its column in the list, and one with another title is cut when that comes.
  - Where CTX is hidden (60 columns), a long title can add a line; with `-WrapLines 3`, a long last action a third one.
  - Two sessions change places when `busy` turns out to be `idle`.
- **The line between sessions, too:** it is always there, so a window with 20 sessions and 44 lines shows 13 of them, and 19 before,
  while no row is drawn under another; one with four lines for the table shows one, and two before. At the edge of such a window it can
  stand beside a row that is left out because it does not fit. Drawn only where all fits, it would come and go with a session.
- **The line under CTX, too:** it is kept wherever a compaction point can come, and stays empty where none does: under an ended session
  without a reply, or one of a model ctop does not know. A window of 44 lines with 20 of those, and short details, shows 13; it showed 20.
- **Why kept:** the widths and the rest are in the transcripts, which the list is there not to wait for. Scrolling, or `v`,
  shows the other sessions.

### D106. A helper DLL put in place at the last try is not used by the ctop that made it

- **Where:** `Import-HelperDll` (Sol, round 1 on PR #23). Three tries have to fail first: another program holds the file, each time.
- **What happens:** the fourth try puts the DLL there and does not load it, so this ctop compiles its helper in memory, as it does where
  no DLL can be kept. The next start loads the DLL. Also, by Windows' documentation, a replacement can fail after the old file is gone; then
  the next try, or the next start, compiles one.
- **Why kept:** it costs one start about a second. Neither has been seen; he put both in by hand.

### D107. The compaction point goes by the settings ctop reads, not by those the session read

- **Where:** `Get-SettingsFiles` and `Get-SessionEnv`; the comment above `$script:ClaudeHome` lists what they cannot see.
- **What happens:** a session started with `--setting-sources project` leaves your own settings out, and one started from another shell can
  have other variables. If those are what sets its compaction point, or turns automatic compaction off, CTX and the box over it are wrong for it
  (Sol, round 1 on PR #23; uncommon, his estimate). The box names the file or the variable it goes by.
- **Possible fix:** for `--setting-sources`, the command line of the session's process, as `claude -p` runs are read now. Not for the variables:
  a process's environment holds its keys too, and ctop has no business there.

### D108. What moves the text of a scrolled peek still

- **Where:** `Step-Place`. While the window keeps its size, the place is the number of a line. When the size changes, it is the text that is
  now at the line you scrolled to last, at the size it had then.
- **What happens:** a line that comes or goes above moves the text by one, at one size as ever. Where one did after a change of size, and
  you have not scrolled since, the next change of size can also move it by the difference: that line took two rows at one width and
  one at the other, say. Back at the first size it is where it would be had the window stayed. And a page asked for just before a change
  of size shows for a moment at the new one, cut at the right, as the table does (both: Sol's reviews of the design).
- **Why kept:** a peek's lines have no names of their own to look for in a later frame, two of a job's can be the same, and scrolling
  puts it right. Leaving out that late page would leave the window empty during a drag.

### D110. The edges of a start: what can keep it open, and what waits for it

- **Where:** `Complete-Start`; `Read-ProcPoll`, which has no time limit.
- **What happens:** a start is over once a frame has nothing left to read. Were a session to end in each refresh, faster than ctop
  reads them, the title bar would say `loading …` until that stops (Sol, round 1 on PR #27, with made-up sessions; well under 1% of
  starts, his estimate).
  The same goes for a look at the processes that never ends: on Linux and macOS `ps` has no time limit here (on Windows both parts have
  one). Until it ends, a cursor or a peek whose row has gone is not moved to another (Gemini, round 2; well under 0.1% of starts, its
  estimate).
  While a start reads its ended sessions, a peek, a moved cursor or a copy waits for the refresh under way and shows
  with the next. One took 4 to 8 s on a busy machine with 66 ended sessions; it can take 8 s and more where all four agents have
  many (Gemini, round 3: under 5% of starts). A copy asked for right before `q` is lost where that takes over 2 s.
  On Windows PowerShell 5.1 the processes are looked at twice where the sessions are read before claude has answered, 0.5 to 1 s more (its
  estimate). With an empty registry the text can go about a second before the jobs of a session that only claude names.
  Once the start is over, a `claude` that goes on failing brings no new look at the processes: jobs started later do not show (as before).
- **Why kept:** it is true then that ctop still reads. A `ps` that hangs leaves the jobs unknown with any wording; what would end it is a time
  limit in `Read-ProcPoll`, as `Read-Roster` has. A shorter time for the refresh that answers a key would make that key's answer quicker and
  the start longer: worth it if a start is ever long enough to be used while it runs.

### D111. What a launched Copilot CLI session's cost can get wrong in its launcher's total

- **Where:** `Update-CopilotCliRoster`, `Set-LaunchCost`, `New-CopilotCliRow`. ctop knows a run by its session's ID and by the process that
  holds the session's lock; once it has ended, by its start (`Find-EndedLaunch`).
- **What happens (Sol, rounds 1 and 2 on PR #28, with made-up logs and processes; none seen):** you resume a run yourself before ctop's next look after
  its end, 2 s: its last call is not counted, or, where yours has ended by then too, yours is. If you resume it while the launched run still
  runs, yours can be taken for the launcher's for good (Neon on PR #32, by reading). A launcher that resumes a session you had used
  counts all of it. A process that gets the PID of a launched one, and opens another session before the next look at the processes, hangs
  from the wrong launcher until that look, and again once it has ended. A log rewritten to hold no call keeps the amount and loses the `+`; while a log can't be read, the
  amount before its last call shows with no `+`. A log that is deleted, or left with no prompt, is looked for at each poll until the folder goes. A session whose calls cost $0.00 and then has one with no price reads `$0.00+`, not unknown.
- **Also:** the calls of a launched Claude Code session's subagents that have no price give no `+`; a run that a subagent started is drawn under the
  session, as a `claude -p` run is.
- **Why kept:** each needs a resume within seconds, a PID used again at once or a log that something else changes. No model without a price is in
  the 1,500 newest subagent transcripts of one computer (24 Dec 2026).
- **Possible fix:** as D65's: remember each run (session ID, PID and start) with what it cost.

### D112. A start that has to read every transcript takes as long as the reading does

- **Where:** `Update-Scan`, on the first start and on the first after `$script:ScanVer` or `$script:PriceVer` was raised.
- **What happens:** 1.8 GB takes about 40 s: 21 s till all of ten sessions had their details, then their 609 subagents, for their cost
  (24 Dec 2026, a busy Windows machine).
- **What was tried:** reading with several threads of one process was twice as fast, with up to 6 GB of memory; with 4 helper processes,
  10 s to the details and 15 s in all, not counting ctop's own start, with 1.1 to 2.2 GB of memory each; 6 were no faster.
- **The order it reads in (Gemini, PR #29; each under 5% of such starts, its estimate, and no figure is wrong for it):** a session that comes
  once the others have their details (one that only claude names, or after a /clear) can wait 2 s a refresh for subagents' costs. One whose
  transcript was cut, written anew or moved to another folder since the last start can be taken before shorter ones.
- **Why kept:** it is once after such an update, your sessions are listed within 3 s, and most have their details within 12.
- **Possible fix:** go on showing what the last version saved while the transcripts are read again. Its figures would be the old version's until
  then, wrong ones that the update corrects among them.

### D113. Copilot CLI calls whose price the log does not settle

- **Where:** the `session.usage_record` case of `Update-CopilotCliScan`.
- **What happens (inference from the published types of CLI 1.0.129; no such call is in the logs of one computer):** a session set to the
  `flex` service tier is priced at standard rates, where OpenAI's flex rates are half. A call that Copilot bills, for which the log gives no
  credits (`aiCreditsStatus` is `unavailable`), looks like one on your own key, and gets its API price.
- **Why kept:** the CLI's records name neither the tier nor the key of a call since 1.0.116.
- **Possible fix:** for the tier, follow `session.start`'s `serviceTier` and `session.service_tier_changed`, once a log has them. For the
  key, none without another field in the record.

### D114. A subagent's transcript that can't be opened counts as $0.00

- **Where:** `Update-Scan`, `Get-AgentCost`.
- **What happens (Gemini, PR #29, read, not run; before that PR too):** while another program holds the file so that nothing else can read it, the
  session's `Σ` leaves out what that subagent cost, with nothing that says so. ctop tries again with each refresh.
- **Why kept:** Claude Code does not hold its files so; none has been seen.
- **Possible fix:** an `Unread` mark on the scan, as a Copilot CLI log's has, and a `+` after the `Σ`.

### D115. A launched run that no ctop saw running stands on its own

- **Where:** `Update-JobMap`, which learns from the processes who launched whom; `Write-Launches` and `Read-ClosedHistory`, which keep it.
- **What happens:** a run that began and ended while no ctop ran, between two of ctop's looks at the processes, or while only a build before
  2026.12.24.12 ran, is listed on its own once it has ended, and is in no launcher's `Σ`. So is one that ended more than a day after its
  launch was logged, if ctop was started only after that end: of the log, ctop reads the keep window and the day before it. After a start a
  launcher's `Σ` has only the ended runs that are listed, and nothing says that there were more: those past the keep window, and
  `claude -p` runs that saved no transcript.
- **What was looked at (24 Dec 2026, one computer):** a Copilot CLI session's folder, the `session.start` and `session.resume` lines of its
  log and Copilot's own logs (`~/.copilot/logs`) name no other session and no parent process. A launcher's transcript has the command,
  which need not name the session, and a session can name one that it did not launch.
- **Also:** ctops that run at the same time each add a line for a launch, as does each start with `keep 0`, which does not read the log.
  None is ever taken out, as with closed sessions. 5,000 of them add about 0.1 s to a start.
- **Why kept:** a guess, by time or by folder, would put some runs under the wrong session.
- **Possible fix:** none, until a run's own files name its launcher.

### D116. ctop uses over half a processor core on a computer with many sessions

- **Where:** `Invoke-Frame`, `Start-RosterPoll`.
- **What happens:** with 9 sessions, 0.52 of a core on PowerShell 7 (25 Dec 2026). An update of the screen takes 0.10 s, 3.6 times a
  second, whether something has changed or not: 0.35. The display takes 0.05. What takes the rest was not measured.
  On Windows PowerShell 5.1 an update takes 0.60 s: 0.16 to draw the table, 0.24 to ask for the sessions and processes, which it does
  between two updates on PowerShell 7.
- **Why kept:** what took half of an update is gone (build 2026.12.25.1), and `claude` is asked only when something has changed (build
  2026.12.25.3); this is a larger change.
- **Possible fix:** build only the rows whose files, process or state have changed.

### D117. A run in the background can be listed under the wrong session, or lose its launcher, in a few rare cases

- **Where:** `Add-DetachedLaunches`, `Update-JobMap`, `Get-ShellFile`. From the audits of PR #33 and #35, by reading; how often is the
  reader's estimate, and none was seen. Build 2026.12.25.2 closed the others that they found.
- **Under the wrong session, in its `Σ` and in the log:**
  - a `claude -p` or `copilot -p` run that you start yourself in an editor, a terminal or a `tmux` server that a session's command
    opened, as long as both live;
  - what a launched session starts before it is listed, if its shell had ended by then: it stays the outer session's;
  - what a `copilot -p` run starts goes to the Claude Code session that started that one.
- **In the `Σ` of a session that it is no longer under:** one that you talk to, begun while the command that opened its editor or terminal
  still ran (`code --wait`). Once that has ended it is on its own, but counts there, and is under that session again when it ends
  (under 0.05% of sessions).
- **After `/clear`** a run that goes on is the new session's, as a job is (1 to 5% of such runs).
- **On its own while it runs:** once one look at the processes or the sessions misses it or its session. Its cost stays in the `Σ`. And
  one that ctop came too late for, where the path of the session's snapshot file has `&`, `;` or `|` in it, or that of `bash.exe` the
  word `eval`.
- **Why kept:** each needs a memory of its own for a case that nobody has met.
- **Possible fix:** none that is worth its cost, at these rates.

## Not yet checked (not bugs)

- **Background sessions that have a process, with `-All`:** whether Claude Code writes a change of their state or name in
  `~/.claude/sessions/`, or only in `~/.claude/jobs/`. If only there, ctop shows it up to some 12 s late (build 2026.12.25.3), not 2 s; `r`
  asks at once. One such session, watched beside that folder, would settle it.
- **Copilot CLI sessions launched on Linux or macOS:** drawn under their launcher on Windows only so far; elsewhere it rests on the same
  walk through the process table that places `claude -p` runs, and on tests with made-up processes.
- **Cline's command started by a Claude Code session:** none seen; its row stays on its own.
- **Cline's `cost`:** that it is in dollars is inference. Whether it equals the manifest's `metadata.totalCost` is unverified. A run that prints both would settle it.
- **AGE and RATE after a /clear:** whether Claude Code gives the new session a start of its own is not known: no such pair in
  the closed-sessions log here. If it keeps the process's, both count the time before the /clear.
- **The `cli` VIA label:** never seen from a real terminal `claude` session.
- **A Copilot chat that VS Code moves between workspaces:** not yet seen on a real machine; ctop keys chat rows on the chat's id across every chat folder, so a copy should show as one row.
- **A Copilot chat after File > Add Folder to Workspace:** its workspace is then an untitled multi-root workspace, whose `workspace.json` names a `.code-workspace` file rather than a folder, so CWD would show that file's path (inference, not run).
- **Copilot credits:** that VS Code's `copilotCredits` are GitHub AI credits at $0.01 each is inference; no chat that used credits has been seen.
- **The SHA-256 fallback under a FIPS policy:** tested only by an injected failure, not on a real FIPS-enabled Windows PowerShell 5.1.
