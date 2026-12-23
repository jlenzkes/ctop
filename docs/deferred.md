# Deferred bugs and limitations

Known problems left in place on purpose. Each entry says where it is, what happens, and what would fix it.

Flaky tests are listed in `CLAUDE.md`.

## What to fix, in order

The owner wants faults fixed, not queued (23 Dec 2026). This is the order.

1. **Wrong figures, wrong states and crashes:** D89 first, then D1, D2, D3, D4, D9, D14, D16, D18, D25, D26, D30, D35,
   D52, D54, D60, D63, D64, D68, D70, D71, D72, D80, D81, D92, D93
2. **Display and help:** D13, D20, D40, D41, D42, D44, D45, D46, D47, D49, D53, D56, D61, D62, D67, D69, D78, D82, D90, D91
3. **Code that only a maintainer meets:** D24, D34, D36, D37, D48
4. **Larger, each with a design first:** D7, D12, D29, D31, D32, D38, D74, D88
5. **Not in the queue:** no fix is known, it waits on evidence ctop does not have, or the fix costs more than the fault.
   Each entry keeps what would change that: D5, D6, D8, D11, D15, D17, D22, D23, D39, D43, D50, D51, D55, D57, D58, D59,
   D65, D66, D75, D76, D77, D79, D83, D84, D87

## Behaviour

### D1. A kept registry session shows a frozen status while its entry stays unreadable

- **Where:** `Get-RegistryRoster`. This only applies without the `claude` command.
- **What happens:** while a session's `~/.claude/sessions/<pid>.json` can't be read and its process still runs, ctop keeps the last roster's entry for it. Its STATE stays whatever it was last read as, for as long as the file stays unreadable, not just a few seconds. Process liveness is still checked on every poll.
- **Why kept:** dropping the session instead would log a false "closed" line.
- **Possible fix:** cap how long a kept entry lasts (say 30 s), or mark its row as unreadable in peek.

### D2. A snapshot doesn't say when a Cline file could not be read

- **Where:** the `-Snapshot` notes at the end of `ctop.ps1`; failed reads in `Read-ClineManifests` and `Read-ClineMessages`.
- **What happens:** `-Snapshot` notes only files left for later because of the per-frame read limit. A manifest that can't be read or parsed is left out silently. A conversation that can't be read shows its last good read, which in a fresh snapshot process is nothing, so the row has empty cost and tokens with no note.
- **Possible fix:** count the cache entries marked `Failed`, and print "note: N Cline file(s) could not be read".

### D3. `CTOP_TRACE` loses swallowed errors when over 256 land between two frames

- **Where:** `Write-SwallowedErrors`.
- **What happens:** PowerShell keeps only the newest `$MaximumErrorCount` (256) errors. If more arrive between two calls, the oldest are gone before ctop reads them: of 300 generated at once, 44 are lost. Nothing in the trace says errors were missed.
- **Why kept:** a burst that large between two frames would itself be unusual, and the trace is a diagnostic.
- **Possible fix:** when the remembered mark is no longer in `$Error`, write "errors may have been missed" to the trace.

### D4. Liveness is a heuristic, not proof of process identity

- **Where:** `Test-ProcessSince`. It is used for Claude registry entries and Cline sessions, and, with `-Verified`, for the Copilot CLI's locks.
- **What happens:** an entry counts as live while its pid names a process that started no later than the session plus 5 s, compared as instants. For registry entries and Cline sessions, a start time that can't be read also counts as live; for a Copilot CLI lock it does not. A process ctop may not open (another user's, a system one) has no readable start time: seen for pid 4 from an unelevated shell, on PowerShell 7.6.10 and Windows PowerShell 5.1. A pid reused by a process started within those 5 s, or one whose start time is hidden, is taken for the session. An elevated process of the same user is not one of these: an unelevated shell read its start time on both runtimes (2026-11-23).
- **Possible fix (inference, not checked):** Claude Code's registry entries carry a `procStart` field. Comparing that to the process's real start time could replace the 5 s window for Claude sessions. What `procStart` holds, and in what format, has not been checked.

### D5. The cache can be fooled by a write that keeps both length and write time

- **Where:** `Test-ClineFresh`. This also applies to the transcript caches that key on length and write time, and to Copilot chats: their SHA-256 prefix check runs only once the file's length or write time has changed.
- **What happens:** a file version is identified by its length and last write time. A writer that changes the content but keeps both is not noticed, and the old state still shows.
- **Why kept:** ordinary writes change one or the other. A same-length write racing a read on Windows (Node's `fs.writeFileSync`) recovers on the next read.
- **Possible fix:** none planned.

### D6. The retry after a locked file is "after 5 s", not "at 5 s"

- **Where:** `$script:ClineRetrySec`.
- **What happens:** a file that couldn't be opened becomes eligible again after 5 s. The retry itself happens at the next roster update, so recovery can take up to 5 s plus `-RosterInterval`.
- **Why kept:** working as designed; recorded so the "5 s" isn't read as exact.

### D7. `$ErrorActionPreference = 'SilentlyContinue'` is global

- **Where:** the script-level setting near the top of `ctop.ps1`.
- **What happens:** every cmdlet error in ctop is silent unless code checks for it. `CTOP_TRACE` records them, but by default nothing is shown.
- **Possible fix:** set `SilentlyContinue` only around the reads that expect to fail (files mid-write, processes gone), and keep the default elsewhere.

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

### D9. A cached gone Cline or Copilot row stops recording activity

- **Where:** `Build-Rows`, the loop over `ClineRows` and `CopilotRows`.
- **What happens:** a gone row reused from the cache doesn't add activity samples, so its activity column stops moving, and a Cline row's RATE isn't refreshed.
- **Why kept:** the session is gone, so there is little activity to show.
- **Possible fix:** add a sample for reused rows, as Claude's gone rows do (`Add-Sample`).

### D11. Fedora 45 is untested: PowerShell 7.6.9 cannot install Pester there

- **Where:** not in ctop: PowerShell itself. CI's Fedora job is pinned to `fedora:44`.
- **What happens:** `./ctop.ps1 -Version` runs and prints the version; then `Install-Module Pester` aborts with "No usable version of libssl was found" (exit 134), so no test runs. Fedora 45's image has `openssl-libs-4.0.3` and only `libssl.so.4` (checked in a `fedora:45` container). Inference: PowerShell 7.6.9's .NET looks for OpenSSL 3 or older, and needs it for network use. Whether ctop itself works there (it makes no network calls) is untested.
- **Why kept:** not ctop's code; the CI job needs Pester, which needs the network.
- **Possible fix:** move CI to `fedora:latest` once a PowerShell release, or a Fedora OpenSSL 3 compatibility package, works there. Neither has been checked.

### D12. One large chat file is read in one go

- **Where:** `Read-CopilotChat` (the whole file is parsed at once); called from `Update-CopilotRoster`, which `Invoke-Frame` calls.
- **What happens:** the per-call budget is checked between files, so a single large chat in the window or the 7-day horizon delays that frame for as long as its read takes: a 28.8 MB chat takes 2.1 s in one roster call on either runtime. The strip's `copilot` cell can't move during it; the frontend shows the screen's age once a frame is 5 s late. Keys still work in the default two-process mode.
- **Why kept:** the 7-day horizon and the strip's progress cell stand in for a background reader.
- **Possible fix:** read Copilot chats on a background thread (a runspace, since `Start-ThreadJob` may be missing on 5.1), and remember finished chats between runs.

### D13. The `copilot` progress cell counts attempted reads, not unique bytes

- **Where:** `Update-CopilotRoster` (the end, where `$script:CopilotScan` is kept) and `Format-CopilotScan`.
- **What happens:**
  - A file read again counts again, and can grow the total.
  - A read that failed on a lock still counts as done. The cell can go before that file's retry is due.
  - A file that shrank or was deleted keeps the total at its high point, so the cell can go before 100%.
  - No overflow, no total that drops during a catch-up, and no cell that stays after the reading is done has been found.
- **Possible fix:** count each file version once, by path, length and write time, and leave failed reads out of the done count.

### D14. The CACHE countdown can differ from the extension's by about a second

- **Where:** `Update-Scan` (compact boundary, user and assistant lines) and `Get-CacheState`.
- **What happens:**
  - The extension also marks compaction from a user entry with `isCompactSummary`; ctop only from the `compact_boundary` entry. Claude Code writes both together, about a second apart.
  - While a session is live, the extension times each call by when its window received it; ctop has only the transcript's timestamps.
  - Either can move a minute boundary or the moment the cache goes cold by about a second.
- **Why kept:** a second is below what the minute cell can show. 80 of 80 real transcripts agree on anchor, TTL, compaction and tokens with a re-implementation of the extension's rule (`webview/index.js`, extension 2.1.323).
- **Possible fix:** take the compaction time from whichever of the two entries comes first. The live receive time can't be read from disk.

### D15. Without a C# compiler, transcripts are read by a regex reader

- **Where:** `Get-EntryReader` and `Read-EntryRx` (with `Get-JsonRx`), used by `Update-Scan` only when `Import-JsonType` can't compile or load CtopJson.
- **What happens:** the regex reader skips a line shorter than 20 characters or naming none of the kinds read (a newer skipped entry still gives cwd and branch), and reads the lines Claude Code writes as CtopJson does: on 31,800 lines (4,800 real ones) it agrees on every real line. On a 45.6 MB transcript it takes 3.3 to 4.0 s on PowerShell 7 and 9.2 to 9.6 s on Windows PowerShell 5.1, where a field read costs more. It does not read as JSON.parse does:
  - keys written with escapes (`"\u0074ype"`) are not recognized, and numbers other than plain integers (`3.0`, `3e0`) count as 0;
  - a container written twice (a message, a usage, a content) keeps members of the first; a block's `type` or `name` written twice is read from the first;
  - some invalid lines are read: a trailing comma, a mismatched bracket, a bad escape, `+3`, a bareword;
  - on PowerShell 7, an escaped string that looks like a date (a timestamp with an escape in it) is turned into a date by `Unescape-Json`'s `ConvertFrom-Json`.
- **Why kept:** CtopJson compiles wherever PowerShell 7 runs (Roslyn ships with it) and on Windows PowerShell 5.1 (the .NET Framework's `csc`); the fallback is for a machine where even that is blocked. A transcript Claude Code writes holds none of the lines above.
- **Possible fix:** none planned; `CTOP_TRACE` says which reader a process uses.

### D16. A pending question can be hidden from LAST ACTION and peek

- **Where:** `Get-LastAction`'s backward search for where the current turn starts: it tests whole lines with `Contains`, not the entry's own `type`.
- **What happens:** an unanswered AskUserQuestion is shown, but if a later tool call in the same message has `"type":"user"` anywhere in its input, the search takes that line for a user turn and the question disappears from LAST ACTION. The CACHE column is not affected.
  Two more ways, both reproduced: a user entry that answers nothing (a task notification, say) written while the
  question is open makes it read `asked`, with STATE still `waiting`; and more than 256 KB of results from calls made
  beside the question push it out of the part of the file that is read (LAST ACTION and CTX then read `-`).
- **Why kept:** no real transcript has been seen to hit it: of 104 questions in 5,735 transcripts on one machine, none
  had a user entry before its answer, and none was over 256 KB from the end.
- **Possible fix:** two, since neither covers the other. For the first two ways, classify turn boundaries by the entry's
  own fields, e.g. with CtopJson (`[CtopJson.Reader]::Read`). For the third, where the question is not in what is read at
  all, keep the calls still open across the end of the part read, as the Copilot CLI's reader does.

### D17. A hover box can stay up when the pointer leaves the table without going to another window

- **Where:** `Read-Keys` keeps the last pointer position in `$view.Hover`; `Get-HoverBox` draws from it.
- **Was:** the console sends a mouse record only while the pointer is inside its window (learn.microsoft.com, MOUSE_EVENT_RECORD), so ctop sees no departure, and the box stayed until the pointer came back or a key was pressed. The owner met it daily. Since 2026.12.22.4 `Read-Keys` asks Windows, while a box is up, which window is under the pointer (`Get-PointerOver`), and closes the box when it is not the terminal's. The owner chose this over a time limit (ledger 1222-UM 6, 22 Dec 2026): a limit would also close a box while it is read, and LAST ACTION's holds the whole last reply.
- **What is left:** the box stays when the pointer jumps from a cell to another part of the terminal's own window with no cell between (Windows Terminal's tabs or scroll bar, VS Code's editor beside its terminal), and while the pointer is parked on a cell. Where Windows cannot tell which window is the terminal's (a bare pseudoconsole, a hidden console) or where the pointer is, it closes as before. Where it names no window under the pointer, or finds none that one belongs to, the box closes, as over another window; over the terminal that would take a failed call, and the next pointer move opens a box again (Sol's round 2 on PR #13, by injected failures). A frame already on its way when the pointer leaves is drawn with the box, and the next, about a tick later, without it. After a click on a key of the bottom line with no pointer move before it, a cell's box stays. The box over a key of the bottom line also closes after 10 s (2026.12.22.2). A drag with a button held keeps the old position too, and a busy worker takes a box away only when it answers; a frame drawn again as a message ends can bring its box back for a moment (Sol's rounds 1 and 2 on PR #11).
- **Checked:** in the owner's Windows Terminal and in the terminals of two VS Code windows, a program is told its own terminal's window, 81 of 81 points inside it read as over it, and the live pointer read as over the one it was on and as elsewhere for the others. Not checked: a tab dragged out into a window of its own, and the classic console window.
- **Possible fix:** compare the pointer with the rectangle of the text area. Not worth it unless the rest turns out to be common.

### D18. A Copilot CLI log rewritten with the same start, or appended to with no lock held, is missed

- **Where:** `Update-CopilotCliScan` (a log is taken for replaced only when it shrank, kept its length under a new write time, or its first 256 bytes differ), and `Update-CopilotCliRoster` (a folder with no lock whose log was last written before the keep window is not looked at again until the folder's own write time moves).
- **What happens:** measured as limits, on PowerShell 7.6.10 and Windows PowerShell 5.1:
  - a log rewritten to a longer one that starts with the same 256 bytes is read as an append: what was read from the old content stays (1 turn kept, 0 on a fresh read);
  - a session with no lock whose log was last written before the keep window, then appended to, stays unlisted until its folder's write time moves (a lock taken) or ctop starts again (0 rows, 1 on a fresh roster).
- **Why kept:** both rest on the reader's two assumptions: the CLI only appends to `events.jsonl`, and only a process holding the session's lock writes to it (inference: every writer seen holds one). Whether the CLI ever breaks either is unverified. Statting every old unlocked log each call is the cost the roster avoids.
- **Possible fix:** for the first, a hash of the bytes up to the offset, as the Copilot chat reader keeps, at the cost of reading the whole log on each change; for the second, stat old unlocked logs every few calls instead of never.

### D20. With `-InProcess`, every pointer move builds a frame at once

- **Where:** `Read-Keys` sets `$any` for every input record, a pointer move included, so `Invoke-InProcessLoop` leaves its tick and builds the next frame straight away.
- **What happens:** with `-InProcess` (not the default, which builds frames in the worker), moving the pointer keeps ctop building frames back to back, one per pass of the 20 ms wait, instead of one per tick. One pointer move makes `Read-Keys` return `keys` (checked with `Next-Input` replaced in a test script; not timed in a real console). The worker mode is not affected: a move asks the worker for nothing (`Rev` is not raised).
- **Why kept:** not measured as a cost.
- **Possible fix:** set `$any` only for input that is not a plain pointer move, so the hover box waits for the tick, as the comment in `Read-Keys` already says it does.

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

### D24. A helper DLL published while a damaged one is moved aside can be left under a temporary name

- **Where:** `Import-HelperDll`, the branch for a damaged DLL (`$bad`): the DLL is renamed aside, compared there with the bytes read, then deleted or renamed back.
- **What happens:** if another ctop publishes a valid DLL between this one's read of the damaged DLL and its rename, the rename moves the valid one aside. Until it is renamed back, a lookup with no compiler finds no DLL; a ctop stopped between the two renames leaves the valid DLL under its `ctop-*-tmp-*` name, and `Remove-OldConDlls` deletes it 10 minutes later. Measured with the timing and the interruption injected and compilation disabled, on PowerShell 7.6.10 and Windows PowerShell 5.1: the canonical DLL absent, the valid image under the temporary name, and both lookups (during the gap and after) failing. How often a real process stops there is not estimated.
- **Why kept (an argument, not verified):** the harm needs a ctop with no compiler, but the DLL it would lose was published by a ctop of the same runtime on the same machine, which compiled it there; so that runtime has a compiler, and the loser compiles the DLL again on its next start. A machine whose compiler goes away between two ctop starts of the same runtime, or a config folder shared between machines, would break the argument.
- **Possible fix:** when the file renamed aside is not the damaged one, leave it where it lands as the published DLL (rename back only if the canonical name is still free, else load from the aside copy), and have a lookup that finds no DLL also look for a recent valid `ctop-*-tmp-*` before giving up.

### D25. In a reftable repository, BRANCH does not show git's branch

- **Where:** `Get-GitInfo`.
- **What happens:** a repository made with `git init --ref-format=reftable` keeps its refs in `.git/reftable/`, and its `.git/HEAD` is a stub, `ref: refs/heads/.invalid`, that git never uses (git's reftable documentation, "Layout"). Git 2.56.1 reports `main` there; ctop shows `-`, because the stub's name fails git's name rules (a part starting with `.`), measured on PowerShell 7.6.10 and Windows PowerShell 5.1. So a Copilot CLI row shows the branch its `workspace.yaml` recorded, a Claude Code row the transcript's `gitBranch`, and a Cline or Copilot chat row `-`; a gone Copilot CLI row there asks git again every roster poll (one read of HEAD).
- **Why kept:** reading a reftable means parsing its binary blocks (or running git).
- **Possible fix:** when `.git/reftable/tables.list` exists, read HEAD's record from the newest table it names (the reftable format's ref block), or run `git symbolic-ref --short HEAD` for such repositories only.

### D26. Copilot CLI STATE: cases no real log has shown

- **Where:** `Update-CopilotCliScan` and `Get-CopilotCliSummary`.
- **What happens:** each was run with a synthetic log on PowerShell 7.6.10 and Windows PowerShell 5.1 (2026-11-23); none occurs in the 146 real sessions of one Windows machine, replayed line by line through ctop's own reader:
  - a compaction outside any turn shows `idle`, since `session.compaction_start` is not read (all 42 real compactions ran inside a turn);
  - a line whose `data` has two keys differing only in letter case, or an empty key, is dropped whole on both runtimes, and one nested deeper than 100 on 5.1, so a permission asked there shows `thinking` (0 of 28,310 real lines);
  - a `copilot -p` run's permission check shows `waiting` until the CLI denies it unattended: real waits were a median 3 ms and at most 4.7 s;
  - `session.error` leaves a pending prompt open (`thinking`), and its message stays in peek after later turns succeed (all 12 real errors came after a turn ended; 1 session went on for 5 more prompts);
  - open tool, turn and permission ids are matched without letter case (no two real ids differ only in case);
  - a lock rewritten in place by a later process with the same pid is not seen until the folder changes;
  - `workspace.yaml`: a block value ends at a line of only spaces (no real file has a block value).
- **Why kept:** none is reached by what the CLI writes.
- **Possible fix:** read `session.compaction_start`; pick the state-bearing fields out of a line without parsing all of it; clear `Error` on the next prompt; use ordinal maps for the open ids.

### D29. Long runs: caches grow, and settings files are re-checked for every folder ever seen

- **Where:** script caches keyed by session or file (`TailCache`, `MetaCache`, `SpawnerCache`, `SidecarCache`, `AllAgents`, `History`, `CompactSeen`, `ScanVerified`, `ClineMsgCache`, the in-memory `ScanCache`, `CeilingCache`), and `Sync-SettingsFiles`.
- **What happens:** measured on one machine's real transcripts (2026-11-23), about 78 KB of heap per transcript, about 3.5 MB a day at that machine's rate. `Sync-SettingsFiles` stats two settings files for every working folder seen, 2-5 ms each, at most every 5 s: about 25 ms per 5 s after a week, 120 ms after a month, at that machine's rate of new folders (arithmetic from those measurements).
- **Why kept:** slow; nothing wrong is shown.
- **Possible fix:** prune these caches against the listed sessions when the scan cache is saved, and check settings files only for listed sessions' folders.

### D30. Edge cases no real input reaches

Each was run on PowerShell 7.6.10 and Windows PowerShell 5.1 (2026-11-23); what real data was counted is in parentheses.

- A Claude Code transcript first seen empty keeps no head, so a longer file replacing it reads as an append, and the scan cache drops it at the next start (no real transcript is empty).
- A row nested four deep or more (a launched session holding a depth-3 subagent) is wider than NAME in a narrow window (real subagents nest at most 3 deep).
- COST cuts a session's own cost of $1,000 or more to `$1,234…`, and `Σ` cuts $99.995 to $99.999 (the highest real session cost was $552).
- Path caches would collide on a case-sensitive file system for two folders differing only in case.
- A sidechain line in a main transcript sets the session's model (no real transcript has one; pricing is not affected).
- Peek's CACHE USE line (`Get-PeekCacheUseLine`; Sol's round 2 on PR #16, 1 Dec 2026, not among the cases run on 23 Nov): a token total past 2^53 read back from a saved scan is a double, so the share is exact only from a fresh scan; a row built by hand with a count near `decimal.MaxValue`, or a double of 1e26, overflows the share's arithmetic. And a later line of a recent call can change the call's saving but not its token counts, which are taken at first sight, as COST's are (Claude Code repeats the whole usage on every line of a reply: D23).
- A copy key queued behind another waits up to one frame tick, 250 ms by default.
- `-Keep` above about 1.0e9 minutes stops ctop at start.
- A `claude` launcher that starts but cannot run Claude Code (an npm `.cmd` whose package an update has moved
  away: Node exits 1) gives a failed poll, which keeps the last roster instead of reading the registry; the same
  on `main`. Reproduced with a shim npm's own `cmd-shim` generated, on both runtimes; a live update not run.
- A bad `-Keep` or `-PricingFile` starts a worker that rejects it and exits about 3 s later.
- A Copilot chat edit that pushes a `null` drops it (none of 4,848 real edits holds one).
- COST, Claude Code: a reply's later line that comes more than 8 replies after its last one is not counted, so
  a larger final output then would be lost; and a later copy of only an earlier block of a recent reply replaces
  its final usage (neither shape is in 4,582 real transcripts, counted 2026-11-23).
- The keep window compares local clock times: across the spring change to daylight time, a session that ended
  inside the window can count as an hour older and be left out, for every agent (run on both runtimes with a
  fixed clock; the same on `main`).
- `↑↓ select` and `PgUp/PgDn` in the footer are not clickable.
- When the `claude` command will not start and no session is found, the empty table still names
  `claude agents --json` as the source.

### D31. Design refactor steps not taken

- **Where:** Astra's design review at `a785237` proposed twelve steps (`docs/design-review.md`); six of them are in `docs/refactor-plan.md`, as five steps.
- **What happens:** each leaves a duplicated decision in place. Three are reached by ordinary use: after a resize
  that changes which columns fit, the strip's `hidden N cols` is one frame stale; a click on `↑↓ select` or
  `PgUp/PgDn` in the footer does nothing; a bad `-Keep` or `-PricingFile` starts a worker before it is rejected (D30).
  The other three (turn boundaries, the main path, the pager's input) no real input is known to reach:
  - footer clicks are rebuilt from the footer's text by regex (`Resolve-Mouse`), so `↑↓ select` is not clickable (D30);
  - the status strip reads the hidden-column count a frame behind, which `-Snapshot` works around by drawing twice;
  - a bad `-Keep` or `-PricingFile` starts a worker before it is rejected (D30);
  - `Get-LastAction` finds turn boundaries by substring (D16);
  - the main checkout's path comes from a `.git/worktrees/` path pattern, not from `commondir`;
  - help and the closed-sessions list share one pager (`Show-Pager`, 2026.12.17.1) that reads the input queue
    (`Next-Input`, so the wheel reaches it), but it still drains the queue on opening and blocks the display loop
    while open, its line offset outside the view. So a `q` typed right behind `h` or `x` is dropped and takes a
    second press, and no frame is asked for while a page is open (Sol's skim of PR #3).
- **Why kept:** the owner chose five steps first (29 Nov 2026).
- **Possible fix:** the review's steps 9, 7, 6, 5, 10 and 12, in that order, each with the conditions the review gives
  it (`docs/design-review.md`), not only this summary: return action spans with the footer; return one layout result per frame;
  validate options before starting the worker; classify turn boundaries by parsed fields; read the main path
  from `commondir`; keep the pager's offset in the view and draw it from the frame loop (step 12's other half).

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

### D34. Nothing checks the shape of a column description

- **Where:** `Get-ColumnDescriptions`, the one list help's COLUMNS lines and hover's meanings are read from
  (2026.11.29.3), and the two tests in `tests/Cache.Tests.ps1` ('the CACHE column') that search ctop.ps1's
  text for `@{ Name = '<column>';`.
- **What happens:** nothing a user sees today. A record written `Meaning = 'text'` (a string, not an array) would
  make help draw only its first character (`Show-Help` indexes `Meaning[0]`) while hover reads it whole. And the
  list's records put `Source` before `Name` only so those text searches still find the table's own `Name`
  declarations: written name-first, the IDLE test fails though the table is right. Found by Claude's round-1
  review of refactor step 2 (29 Nov 2026), NOTEs N2 and N3; N2 read, N3 shown by that review in memory.
- **Why kept:** every record is an array and source-first today; a repair round for a latent trap was not worth
  its cost.
- **Possible fix:** `@($column.Meaning)` in `Show-Help`, or a test that every `Meaning` is a `string[]`; find
  `$script:Columns` by its syntax tree in those two tests, as `tests/Display.Tests.ps1:399` does.

### D35. A malformed value in the roster or a subagent's metadata still stops ctop

- **Where:** the roster PID in `Update-JobMap` and the process, job and launch lookups in `Build-Rows`, a PID
  that overflows in `Sort-Rows`, and subagent `spawnDepth` in `Get-Spawner` and `Build-Rows`.
- **What happens:** on 29 Nov 2026, the builder reproduced conversion failures with synthetic roster PIDs in
  `Update-JobMap` and the process lookup in `Build-Rows`, an overflowing PID in `Sort-Rows`, and bad
  `spawnDepth` in both consumers. Claude's round-1 snapshots showed ctop stopping with malformed roster PIDs
  and bad `spawnDepth`. Both ran on PowerShell 7 and Windows PowerShell 5.1. Claude Code writes these values
  itself, and no real file is known to contain a malformed one.
- **Why kept:** these conversions are outside refactor step 3, which closed the sites listed in D27.
- **Possible fix:** convert each value once when its record enters ctop, in `Read-Roster` for the roster
  and where ctop reads the subagent's metadata for `spawnDepth`.

### D36. Column measuring repeats `Clean`'s test for what it may change

- **Where:** `Auto-Width` and `Layout-Columns` (2026.11.29.5): each measures a value raw unless it matches
  `\p{Cc}|\s\s`, and only then passes it through `Clean`.
- **What happens:** nothing a user sees today. The guard is exact for `Clean` as written (Claude's round-3 review
  of refactor step 4, 30 Nov 2026, checked 430,180 strings on both runtimes with no difference), but it restates
  what `Clean` may change, and nothing checks that the two stay in step: a later change to `Clean` would leave
  layout measuring raw text. No test covers the `\s\s` half (a copy without it passed the unit suite on
  PowerShell 7), and no timing test covers a frame of changed rows, the case the guard exists for (refactor step
  4's round 2 measured 1.6x `main` without it).
- **Why kept:** the step had used its three review rounds; the guard closed the slowdown and changes nothing a
  user sees.
- **Possible fix:** give `Clean` the early return itself, so the one rule decides; add a width test for
  `fix  the   bug` (11); add a timing test for a screenful of changed rows against `main`'s ratio.

### D37. A feed's tag and state names are also spelled outside the feed list

- **Where:** `Get-Feeds` (2026.11.30.1). Each row builder writes its own `_Agent` literal (`New-ClineRow`,
  `New-CopilotRow`, `New-CopilotCliRow`); `Get-RowCeiling` decides "is this a feed row?" by listing the three VIA
  tags; the list names each feed's state (`Pending`, `At`, `Rows`, `Budget`) by variable name, read with
  `Get-Variable -ErrorAction Ignore`.
- **What happens:** nothing a user sees today: the names and tags are correct (read in Claude's round-1 review of
  refactor step 5, 30 Nov 2026). A later edit that drifts one would fail silently: a wrong `Pending` name stops
  pending-driven polls and the snapshot's "not read yet" note with no test failing; a builder's tag that differs
  from its entry gives its rows Claude's peek and no resume command; a new feed gets Claude's compact ceiling.
- **Why kept:** none of these is among the consumers refactor step 5 names, and no user is worse off than before
  it; the review weighed them NOTEs.
- **Possible fix:** let `Build-Rows` stamp `_Agent` from the feed, make `Get-RowCeiling` test `[bool]$r._Agent`,
  and add a test that every name in every feed entry is assigned at ctop's top level.

### D38. Job rows: what a hidden owner, a wrong match and a narrow window leave out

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
  - When a stopped subagent leaves the keep window, its job is matched to the session instead, and has no row
    while that session is in a turn.
  - At 80 columns a job row shows no CPU: it is in LAST ACTION, which that width drops for every row, as on `main`.
    Its age is in STATE (`running 46m`) at every width.
  - A process that no open call's command claims (2026.12.22.1), such as a background job whose call has its result, or
    that two rows' calls claim, goes to the nearest Bash or PowerShell call within 15 s. A wrong match can give a stopped
    subagent a foreground call's process, which then shows as a job row; a finished sidecar can mark a subagent stopped
    while its transcript still has a call open; and the row a running command was taken from reads red after 2 minutes
    with nothing written, though nothing is wrong. Measured with fixtures. An estimate from 14 days of one machine's
    transcripts (22 Dec 2026), with a process starting 1.85 s after its call, the median of 157: the nearest call is
    another transcript's for 802 of 19,859 calls of sessions, and for 9,793 of 23,110 of subagents. Possible fix: keep
    each call's command in the scan (`ToolLog`), and match by it.
  - A job whose PID is reused by another job of the same owner, with no frame between, keeps the old row's id, so
    the cursor stays on the new job.
  - A copy key pressed on a job row as it leaves, while an older worker reply is in flight, can be dropped (about
    one frame).
  - On Windows PowerShell 5.1, an owner id holding `|` defeats `Get-JobOwnerId` (a synthetic id; no real session
    or agent id has one).
  - The hover box on a job row's cells gives the session meanings: PID "Claude's PID" (the number is the job's),
    and TITLE, LAST ACTION and AGE likewise. When a peek closes because its job and owner both went, the first
    table frame after it still shows no hover box (the next one does).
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
  - At 80 columns a long owner name pushes the owner's STATE off the job page's OWNER line.
  - The job page shows a tab in a command as one space (a terminal page has no tab), so a `<<-` heredoc's
    indentation reads as spaces. In a window of 8 or 9 lines the page's own KEYS line is cut; the footer still
    names the keys.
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
  job's lifetime"); add the job's start time to the row id; a job-specific PID caption.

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

### D40. Merged NAME and TITLE: hover still sees two columns

- **Where:** `Format-Row`'s merge (2026.12.15.2) and `Get-ColumnAt`.
- **What happens:** where TITLE repeats a name too long for NAME, the name runs on across both cells. Hovering
  the right half of that merged cell opens TITLE's box (showing the same name), and the two cells between them,
  which now hold name text, open no box. No box shows a wrong value. (A Q3 review of PR #2's prototype, 15 Dec 2026.)
- **Possible fix:** let `Get-ColumnAt` take the row and answer NAME across a merged row's whole span.

### D41. A session name that starts with a tree glyph

- **Where:** `Test-SameTitle` and `Format-Row` (2026.12.15.2).
- **What happens:** a top-level session whose name itself begins with `└ ` or `├ ` is compared with its TITLE as
  if the glyph were a launched session's tree prefix: a TITLE equal to the whole name stays split, and one equal
  to the rest shows `= NAME`. Peek shows both whole. (Sol's round 1 of PR #2, `C:/work/jobs/ctop-pr2-round1/final.md`.)
- **Possible fix:** strip the prefix only from a row that has one (a launched session shown under its launcher).

### D42. The registry path under a home-like folder on a case-sensitive file system

- **Where:** `Get-RegistryFile` (2026.12.15.2).
- **What happens:** a `CLAUDE_CONFIG_DIR` that differs from the home folder's path only in letter case is written
  with `~`, which on a case-sensitive file system names a different folder. Measured on Windows (where it is the
  same folder); the Linux and macOS consequence is inference. (Sol's round 1 of PR #2.)
- **Possible fix:** compare case-sensitively where the file system is, or write the full path.

### D43. A window narrower than NAME's minimum clips a peer ID

- **Where:** `Layout-Columns` and the frame's final cut (2026.12.15.2).
- **What happens:** below about 12 columns, the whole frame is cut at the window's edge and a row's `[peer ID]` with
  it. Seen in a snapshot at 11 columns (Sol's round 1 of PR #2), a width at which no other column shows.
- **Possible fix:** none planned; a window that narrow shows nothing usable.

### D44. The contact's name collapses repeated spaces

- **Where:** `Format-Contact`, its `Clean` of the registry's name; `main` before 2026.12.15.2 did the same.
- **What happens:** a session named with two spaces in a row (`team  alpha`) is given in the contact as
  `team alpha`. Whether Claude Code's messaging tool then finds it is untested. The PID and registry file in the
  same contact lead to the exact name. (Sol's round 1 of PR #2.)
- **Possible fix:** give the address from the registry's name as written, after removing control characters only.

### D45. A tight NAME cell drops a launched session's tree rail

- **Where:** `Add-NameTail`'s cut (2026.12.15.2).
- **What happens:** a launched session shown under its launcher, in a 12-cell NAME, has its
  indent and rail fill the cells left beside the peer ID, so the cut shows the bare `[9ace4c]` without the rail (a
  15-cell NAME shows `  ├ f  [9ace4c]`). The whole ID stays; peek shows the name. (Sol's round 2 of PR #2,
  `C:/work/jobs/ctop-pr2-round1/final2.md`.)
- **Possible fix:** keep the rail with the ID where there is no room for a letter of the name beyond it.

### D46. The pager's range and page step assume more rows than a tiny window has

- **Where:** `Show-Pager` (`$per` is the window's height less 3); `Write-Frame` draws at most height less 1 lines.
- **What happens:** in a window of four rows or fewer, the footer names more lines than show (`lines 11-14` with
  three drawn) and PgDn skips the hidden one. Found by Sol's round 1 on PR #3, measured at a simulated height
  of 4 (`C:/work/jobs/ctop-pr3-round1/final.md`). `main` clips the body at that size too; the range text is new. Enlarging the window recovers.
- **Possible fix:** take the page size from the rows `Write-Frame` will draw.

### D47. A page that fits in one screen says "any key to close", but the scroll keys keep it open

- **Where:** `Show-Pager`'s footer, and `Step-Pager`, where the wheel, the arrows and PgUp/PgDn never close.
- **What happens:** with everything on one page (an empty closed log, say), the footer says `any key to close`;
  ↓, PgDn and the wheel do nothing, and space, `q` or Esc closes it. Sol's round 1 on PR #3 (`C:/work/jobs/ctop-pr3-round1/final.md`).
- **Possible fix:** name a closing key the page accepts (`q or space to close`).

### D48. An ACTIVITY value ending in a line feed takes the sparkline path

- **Where:** `Format-Row`'s ACTIVITY branch: the regex `^[...]+$` accepts a value that ends in one line feed.
- **What happens:** nothing today: every producer gives `Add-Sample`'s glyphs or an empty value. A future
  producer that appends a line feed would skip `Fit`'s cleanup. Sol's round 1 on PR #3 (`C:/work/jobs/ctop-pr3-round1/final.md`).
- **Possible fix:** anchor with `\z` so every character must be a sample.

### D49. Help's reference lines run past 79 cells

- **Where:** `Show-Help`, below the first page: most of the reference's lines are 80 to 130 cells wide (a Q3
  reviewer's count on 17 Dec 2026: 180 of 243 lines over 79), and `Write-Frame` cuts a line at the window's width with no mark.
- **What happens:** in a window under about 130 columns some reference lines lose their ends. The first page
  fits 80x24, and a test holds it there; the reference is as wide as it was on `main`.
- **Why kept:** the help rework (2026.12.17.2) reordered the reference and gave each part a takeaway; rewrapping
  some 240 lines by hand was not part of it.
- **Possible fix:** wrap reference lines to the window when the page is drawn, continuing under the line's own
  indent, rather than rewrapping the text by hand. (Sol's round 1 on PR #4: 180 lines over 79 cells at
  eb9a321, 183 at 3b9856e, the same five over 119 at both.)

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

### D52. A reused PID can carry the last session's peer ID

- **Where:** `Read-Roster`'s registry lookup by PID, on the `claude agents --json` path.
- **What happens:** a new session given an ended session's PID shows that session's ID until its own record is
  read. Both states Sol constructed failed; the next good poll corrects it. The ended session is gone, so a
  message to that ID finds no one rather than the wrong one.
- **Possible fix:** match the record's start time as well as its PID.

### D53. Narrow windows drop the peer ID key, or the keep item, from a footer

- **Where:** `Build-Footer` and the peek footers.
- **What happens:** at 80 columns `p peer ID` pushes `+/- keep` out of the table's footer, and at 60 it goes itself;
  a live peek's later hints are clipped at 80; a job's peek names `p` in its body, not its footer. Every key works.
  Below about 60 columns the keys that never drop are clipped too, and the box over what is left of one, or over the last column, which is never written, names it whole.
- **Possible fix:** shorter hints, or whole items dropped by priority in the peek footers too.

### D54. A dated Fable 5 or Mythos 5 id would match the 5.2 price

- **Where:** `$script:Pricing`'s `fable-5-2|mythos-5-2` row; the same before 2026.12.21.1.
- **What happens:** `claude-fable-5-20251221` fits `fable-5-2`. No such id has been seen.
- **Possible fix:** end each version in the table at a word boundary.

### D55. A session with a peer ID but no name

- **Where:** `Get-RowPeerId`, `Format-Contact`.
- **What happens:** ctop shows its ID, and the contact says to name it first. Whether Claude Code lists such a
  session, and can message it, is untested.
- **Possible fix:** try it with a live unnamed session, then make the two agree.

### D56. Open help keeps the colors it was built with

- **Where:** `Show-Help` builds its lines before `Show-Pager` reads keys.
- **What happens:** when the terminal's background answer comes while help is open, the open pages keep the dark colors.
  Closing help brings the right ones.
- **Possible fix:** rebuild the lines when the theme changes.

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

### D60. A compaction with a size or time missing shows the one before it

- **Where:** the `compact_boundary` branch of `Update-Scan`.
- **What happens:** `LastCompactPreTokens` and `LastCompactAt` keep the last value read, so a boundary without one shows the
  previous compaction's. The same before 2026.12.21.2; no current transcript lacks them.
- **Possible fix:** clear both at each boundary.

### D61. A Copilot chat on a model priced by prompt size can be priced at the higher tier

- **Where:** `Get-ChatSummary`, `Get-Price`.
- **What happens:** VS Code records a turn's tokens as one sum over its model calls. Haiku 5.5 costs more for a prompt over
  100k tokens, so a turn of two 60,000-token calls is priced as one of 120,000: $0.06 where it cost $0.012. Only a chat
  with no credits recorded is priced from its tokens. Haiku 5.5 is the only model in the table priced this way.
- **Why kept:** the sum alone cannot say how many calls it was.
- **Possible fix:** a word on peek's COST line when the two tiers would give different prices.

### D62. In a very short window the selected row can be blank

- **Where:** `Invoke-Frame`, where a wrapped row cut by the window's edge is left out whole.
- **What happens:** when the selected row takes more lines than the table has, it is left out: at 100x10 with
  `-WrapLines 6`, one session with a 150-character title shows blank lines under a header that counts it. At 12 rows it
  shows.
- **Possible fix:** wrap a row to no more lines than the table has.

### D63. Two live copies of one Copilot chat count as two sessions in the title bar

- **Where:** `Invoke-Frame`'s counts, taken before `Sort-Rows` keeps the newest copy.
- **What happens:** the header says one session more than the table shows. From reading the code; no such pair has been
  seen on a real machine.
- **Possible fix:** count after the copies are dropped.

### D64. A config folder with brackets in its path finds no transcripts

- **Where:** `Update-TranscriptIndex` and `Get-AgentFiles`, which pass folders to `Get-ChildItem -Path`, where `[lab]` is a
  pattern.
- **What happens:** with `CLAUDE_CONFIG_DIR` set to `C:\work\[lab]`, say, sessions are listed with no title, cost or
  subagents. From reading the code, not run.
- **Possible fix:** `-LiteralPath` for the folders.

### D65. A launched session that is run again elsewhere moves its cost, and what it launches, between launchers

- **Where:** `$script:Launched` in `Sort-Rows`, which knows a launched session by its ID, not by each run of it.
- **What happens:** P's job launches C. If another session's job then resumes C, C's whole cost counts for that session
  and none of it for P. If you resume C yourself and it launches D, D's cost is added to P's `Σ` too. C's own later cost
  is not.
- **Why kept:** none of the 188 sessions on one machine that a program launched was ever resumed.
- **Possible fix:** remember each run (session ID and PID) with what it cost and what it launched.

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

### D67. Peek keys typed faster than frames come can scroll past the end, or back to an old place

- **Where:** `Apply-Key`, `Get-PeekTop`.
- **What happens:** `PgDn` pressed twice and `PgUp` once before the next frame can leave the peek at its end; `↓` then `↑`
  as fast show the first session's peek where it was scrolled to. In a window of two lines only the title and the footer
  show. The next key puts it right.
- **Possible fix:** hold the offset to the last frame's peek length in `Apply-Key`, and clear it on every change of row.

### D68. A process whose start tick cannot be read for one poll shows a wrong CPU

- **Where:** `$script:ProcScript` and `Update-JobMap`.
- **What happens:** when `/proc/<pid>/stat` cannot be read for one poll and can for the next, the process counts as a new
  one, and its CPU so far as used since the last poll. Seen in a test only. On macOS there is no start tick: a PID reused
  within two seconds is taken for the same process.
- **Possible fix:** no rate for a process whose start tick appears or goes.

### D69. A long job's command is cut in peek though peek scrolls

- **Where:** `Build-Peek`'s job part, which cuts the command to the window's height and says how many lines are left.
- **What happens:** `PgDn` cannot reach the rest; a taller window shows it, as before 2026.12.21.3.
- **Possible fix:** give peek the whole command, now that it scrolls.

### D70. A line out of order in the closed-sessions log hides older ones

- **Where:** `Read-ClosedHistory`, which reads the log from its end and stops at the first line outside the keep window.
- **What happens:** the log is written in the order sessions end. A line written while the computer's clock was far
  behind has a time long past: gone sessions logged before it are not listed until the window is `∞`, or until that
  line's own time is inside it. Two copies of ctop that log at the same moment can also write in the wrong order. And
  if the clock is set back while ctop runs, sessions that come back inside the window are not looked for until it is
  widened further. None of the 8,586 lines of one log was out of order.
- **Possible fix:** two, one for each cause. For lines out of order: compare every line's time, without building the
  records of those outside the window. For a clock set back: read again when the window's start moves back in time
  (`Import-ClosedHistory` remembers the window's length, not where it started).

### D71. A launched session whose transcript is gone or emptied loses its cost from the launcher's `Σ`

- **Where:** `Read-Roster`, which reads a launched session's cost once more as it leaves, and `Build-Rows`, which records
  the cost of each row it draws in `$script:Launched`.
- **What happens:** if the transcript was deleted or emptied by the time the session ends, that read gives $0, and the
  cost seen until then leaves the launcher's `Σ`. Before 2026.12.21.3 it always left when the session ended.
- **Possible fix:** keep the cost seen last when the transcript is missing or shorter than what was read.

### D72. `+` can end the worker if another program holds the closed-sessions log open at that moment

- **Where:** `Read-ClosedHistory`, whose `ReadAllLines` does not share the file with a writer; `Import-ClosedHistory`
  calls it when the keep window is widened. Before 2026.12.21.4 the log was read only at the start.
- **What happens:** on Windows, a second ctop that is writing a line at that moment (a few milliseconds) makes the read
  fail; the worker ends, and ctop goes on in one process, or ends if it cannot read the file either. Starting it again
  is enough. Seen only with a file held open on purpose.
- **Possible fix:** read it through `Open-Shared`, as transcripts are, and set `HistoryKeep` only after a read that worked.

### D74. The running command: what telling it apart from the background jobs leaves out

- **Where:** `Get-RunningCalls` and `Test-CallStarted` (2026.12.22.1), and the job attribution in `Build-Rows`.
- **What happens:**
  - The PowerShell tool's command can't be read from outside, so its newest process since the call is taken. If one
    reply starts a PowerShell job in the background and then makes a PowerShell call that waits for your approval, peek
    shows the job's time on that call. Of 40,222 shell calls on one machine in 14 days, none was the PowerShell tool's.
  - A background job that started after the call was written, or less than 2 s before, counts as the call's process, as
    the same reply's can; so does the process of an older call still open. A call that then waits for your approval keeps
    `working` green, and a wait loop reads `polling`, as before. In 14 days on one machine, 411 of 33,508 replies with a
    shell call made both kinds; in 10 the other call was open for 2 minutes or more.
  - STATE reads `thinking` if a task notification lands while a call runs (none did in those 14 days).
  - A call that starts no process and takes over 2 minutes with nothing wrong (a slow MCP tool) turns red while an older
    job runs, as it already did with no job. In those 14 days no such call was open beside an older job.
  - Two commands that differ only in blanks, `?` or non-ASCII characters count as the same, as do two identical ones: a
    background job that started less than 2 s before the call, or after it, is then taken for the call's.
  - A call of the newest reply is missed when the reply's earlier lines are outside the tail that is read (256 KB), or
    when a prompt or notification lies between its lines; its process then stays under JOBS.
  - A call's result is looked for in the record's text: a blank after `"tool_use_id":`, or a user record that names the
    call in another field, would be misread. Neither was seen. A result read while it is half written ends the call a
    moment early.
  - `ps` on macOS prints a command of several lines as several lines (inference, not run): such a running command would
    stay under JOBS.
- **Possible fix:** let `Build-Rows`, which gives a process to the open call whose command it runs, keep that pairing on
  the row, for peek, STATE and its color to read instead of asking again.

### D75. In a very small window, JOBS and the marks' hover box lose their text

- **Where:** `Get-JobLines` and `Get-HoverParts` / `Get-HoverBox` (2026.12.22.1).
- **What happens:** at about 18 columns the label and the tree line take all of a JOBS line. Where the hover box has room
  for only a few lines, a long STATE can push out the words that explain `◆` or `◇`, and a window under about 9 lines cuts the longest keys' words. From Sol's round 1 on PR #10.
- **Possible fix:** put the mark's words first in the box; peek's other lines are no better at that width.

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

### D78. A broken escape sequence in a folder's name can cut the end of a message

- **Where:** `Show-Packet`, which cleans a message whole, names from outside included.
- **Problem:** when `f` cannot choose between two windows, its message names their folders. A name that holds the start of a
  terminal title sequence with no end takes the rest of the message with it, the reason included (Sol's round 2 on PR #12,
  reproduced with made-up names on both PowerShells). Nothing reaches the terminal.
- **Possible fix:** clean each name before it goes into the message.

### D79. Two limits of the tooltips on hiding stopped subagents

- **Where:** the boxes over `s subagents` and `+/- keep` (`Get-FooterItems`), `Test-SubagentListed`.
- **Problem:** in a window 6 lines high the `s` box is cut before `keep 0`. And a subagent shown as thinking that has written
  nothing for over 15 minutes goes at `keep 0` too, though it does not read stopped; that rule is meant (it is a transcript
  ctop misreads), and the boxes do not say it (Sol's round 2 on PR #12).
- **Possible fix:** none planned.

### D80. A change of the computer's clock moves the moment a column narrows

- **Where:** `Auto-Width`, which counts its 5 minutes on the wall clock (UTC).
- **Problem:** set forward, the clock ends the 5 minutes early; set back, it makes them longer by as much (Sol's round 1 on
  PR #13, by an injected clock). The column is a few cells too narrow or too wide until then. Time zones do not matter.
- **Possible fix:** count on a monotonic clock (`Stopwatch`), here and wherever ctop measures a wait.

### D81. On Linux, a process that has just started can be missed by one poll

- **Where:** `$script:ProcScript`, the `ps` branch: `[int]$Matches[3]`, a process's age in seconds (`etimes`).
- **Problem:** `ps` printed 4123168608 for one on debian:12 (CI run 51190256589, 22 Dec 2026), too large for an Int32. By
  the code (inference), ctop then lists the process before it twice and leaves this one out, until the next poll, about 2 s
  later. Inference: `ps` subtracts a start a moment after its own reading of the clock, and the result wraps.
- **Possible fix:** read the age as a double and take one above `[int]::MaxValue` as 0.

### D82. At 80 columns, over half of help's reference lines lose their end

- **Where:** `Show-Help`'s lines after the first page.
- **Problem:** 169 of 313 lines are longer than an 80-column window shows (counted by Sol, round 1 on PR #13; the same on
  `main`). The first page and the passages changed since PR #4 fit.
- **Possible fix:** wrap help's lines to the window when they are drawn, rather than rewrite them one by one.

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
  UTF-16, or into a file last written over a minute before the end was seen; peek says so of the launcher's total. Nor is
  the launcher known when the shell that started the run has ended (`nohup … &`), nor a run that ended before ctop started;
  `x` lists only the ends ctop saw, with the cost, and no total holds it. One that ends within a poll or two of its start
  (about 5 s) may never be known for a `claude -p` run: it stays in the table as a closed session with nothing in its row.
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
  total and not in `x`; one under half a cent is in the total and draws no `Σ`; a run that takes another's pid in the
  poll its registry entry is missing is given the other's kind and peer ID.
- **Also (its round 2), each estimated under 1%:** ctop reads a file's first 64 KB and last MB, so a result in the middle of a
  longer file that several runs add to is missed; a file read while its last figure is half written gives that half; one
  that a run adds to after ctop read it for another run of the same poll is not read again. On macOS, where the words are all
  there is, an option's text that holds `--model x` can be taken for the model, and a prompt's `--no-session-persistence`
  for the option, until that run's transcript appears.
- **Possible fix:** a subagent's figures from the run's `stream-json` records; `x` could say of a killed run's cost that it is at
  least that. For the live figures of a `json` or plain-text run, none known.

### D88. The first start after an update that reads transcripts differently shows no session until it has read the live ones

- **Where:** `Update-Scan` and `Load-ScanCache`: saved figures from an older `$script:ScanVer` are dropped, and the first
  poll reads every live session's transcript, and its subagents', from the beginning. Ended ones can wait for later frames.
- **What happens:** with 371 transcripts, 795 MB in all, the table stayed empty for 18 to 43 s (23 Dec 2026, three starts
  on a busy machine); a start with its saved figures took 7.7 s. The screen says `(polling…)`, then that the worker is
  busy, not what it reads or how far it is.
- **Possible fix:** list the rows first and fill in the figures as each transcript is read; or, smaller, say on the screen
  what is being read, and how much is left.

### D89. What a resumed session cost an hour is not known

- **Where:** `Build-Rows` for Claude Code, whose start is its process's; `Update-CopilotCliScan`'s `session.resume`, which
  keeps the first start.
- **What happens:** a Claude Code session you resume counts AGE from the resume, and its COST is all it ever cost, so it has
  no RATE. That is common: 316 of 1,092 runs in one closed-sessions log (23 Dec 2026). A Copilot CLI session you resume
  counts AGE and RATE from its first start, the time it was closed included. ctop knows a resumed one by its first
  prompt, over a second before this start: one whose transcript holds a cost and no prompt would get a RATE (none in 129
  transcripts).
- **Possible fix:** RATE from the cost since this run began, with AGE of the same run in both.

### D90. At 80 columns, Copilot CLI's peek cuts the thinking level

- **Where:** the CTX line of `Build-CopilotCliPeek`, which carries the model and its level.
- **What happens:** `(high effort)` shows as `high ef` when the context's size and limit and the model fill the line.
- **Possible fix:** a THINKING line of its own, as the other peeks have.

### D91. A RATE of $1,000 an hour or more is cut in its cell

- **Where:** the RATE column, 7 cells wide.
- **What happens:** `$21,600.00` shows as `$21,60…`. Mostly a short run's, now that an ended one has a RATE however short.
  The hover box shows it whole, on Windows; so does peek, except a Copilot chat's, which leaves RATE out.
- **Possible fix:** leave out the cents from $1,000.

### D92. A run that itself starts runs can be shown under the wrong one, and its unknown costs are not told further up

- **Where:** `Update-JobMap`, which gives a process to the last listed session whose job holds it; `Sort-Rows`, where
  `Sum-Launched` goes down every level and the count of unknown costs beside it does not.
- **What happens:** when a launched session launches another, the order of the list decides which of the two it is drawn
  under. The first launcher's TREE COST adds up the dollars of both levels, but counts only its own runs with no known
  cost. Estimated under 1% of batches (PR #15's round 1).
- **Possible fix:** the nearest listed session up the process tree owns the run, and one walk gives both the dollars and
  the count.

### D93. On Windows, Git's own ps can disturb or hold up the process table

- **Where:** `$script:ProcScript`, which asks Git's `ps.exe -e` for the parents Windows does not know.
- **What happens:** a `ps` that prints a parent Windows no longer lists, or part of its table, replaces a parent id that was
  good, and a job or a hook goes unseen for that poll. One that never ends would stop the table from being read again, and
  on Windows PowerShell 5.1 the whole poll. Neither has been seen; estimated well under 1% of polls (PR #15's round 1).
- **Possible fix:** a deadline for `ps`, and Windows' parent kept unless `ps` ended well and names a listed one.

## Not yet checked (not bugs)

- **Cline's `cost`:** that it is in dollars is inference. Whether it equals the manifest's `metadata.totalCost` is unverified. A run that prints both would settle it.
- **AGE and RATE after a /clear:** whether Claude Code gives the new session a start of its own is not known: no such pair in
  the closed-sessions log here. If it keeps the process's, both count the time before the /clear.
- **The `cli` VIA label:** never seen from a real terminal `claude` session.
- **A Copilot chat that VS Code moves between workspaces:** not yet seen on a real machine; ctop keys chat rows on the chat's id across every chat folder, so a copy should show as one row.
- **A Copilot chat after File > Add Folder to Workspace:** its workspace is then an untitled multi-root workspace, whose `workspace.json` names a `.code-workspace` file rather than a folder, so CWD would show that file's path (inference, not run).
- **Copilot credits:** that VS Code's `copilotCredits` are GitHub AI credits at $0.01 each is inference; no chat that used credits has been seen.
- **The SHA-256 fallback under a FIPS policy:** tested only by an injected failure, not on a real FIPS-enabled Windows PowerShell 5.1.
