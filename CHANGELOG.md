# ctop changelog

Calendar versioning: `YYYY.MM.DD.N`, the build date, then that day's build number. Newest first.

## 2026.11.30.3 — the mouse on Linux and macOS, with -Mouse

- With `-Mouse`, the mouse works in Linux and macOS terminals as it does on Windows; it is off there by
  default, and the keys then come through .NET as before. Click a row to select it, click it again or
  double-click to peek, scroll with the wheel, click footer items, and rest the pointer on a cell for its
  hover box. ctop asks the terminal for xterm's mouse reports (modes 1000, 1003, 1006) and bracketed
  paste, and reads the terminal's keys and reports itself from its terminal device in raw mode, so F1, a
  legacy report and a paste are told apart from mouse reports, and a report split across reads is joined
  (unless the split is more than 50 ms right after its first byte, or more than a second: D38). Keys are
  read as .NET reads an xterm-style terminal's (rxvt's keypad Home included); a terminal whose own key table
  says otherwise is not followed (D41), and one with SCO's keys (`TERM` naming `sco`) keeps .NET's reader and
  gets no mouse. The mouse comes on once ctop's terminal helper is loaded (on a first run, a
  few seconds after the first frame, while it compiles); without `stty` or a compiler, or with input and
  output on different terminals, it stays off. The terminal is put back on exit, on Ctrl+Z (taken again on
  `fg`; after `bg` ctop runs on in the background, reading and drawing nothing, until `fg`), and on `kill`
  or a closed terminal; where no shell could run `fg` (a terminal that runs ctop directly), Ctrl+Z stops
  nothing, as without `-Mouse` (the mouse is off for a moment). Mouse
  reports are off while help or the closed-sessions list is shown. Hold Shift (Option in macOS Terminal
  and iTerm2) to select text; `-NoMouse` wins over `-Mouse`. After `kill -9`, run `reset`. Tested under
  tmux and `script` on Ubuntu 24.04, started both as `pwsh -File` and from an interactive pwsh; macOS is
  untested.

- `-M` is still `-MaxWidth`, as before there was a `-Mouse`.

## 2026.11.30.2 — the thinking level

- Peek shows the thinking level the session ran at, and the MODEL hover box (where ctop has the mouse: Windows) adds it
  (`opus-5-5 · thinking high`), where the agent records it: Claude Code (the `effort` of the reply whose
  model is shown) and Copilot chats (the model picker's reasoning effort on the last request), on a
  `THINKING` line under the MODEL line (on a window too short for it, after the model if the line still
  fits); and Copilot CLI, whose peek showed it already as `(high effort)` and still does, now only with the
  model it was recorded for (a model change, or a call on another model, that records none shows none).
  Cline records none.
- The built-in price table was checked against Anthropic's pricing page and is unchanged.

## 2026.11.30.1 — refactor step 5, one list of feeds, and one model id for pricing

- `-PricingFile` now sees a Copilot chat's or Copilot CLI session's model id in the same form as Claude Code's.
  ctop drops the vendor prefix and keeps `claude-` (`copilot/claude-opus-5-5` → `claude-opus-5-5`), so a rule
  anchored on `^claude-` can price all three. A rule anchored on the short form (`^opus-5-5`) no longer
  matches a Copilot row whose id carries `claude-`. The built-in price table is unchanged. MODEL still shows
  the short name. The Copilot CLI peek's no-price note names the id rules see.
- Cline, Copilot chats and Copilot CLI now use one feed list and keep their existing behavior.

## 2026.11.29.5 — refactor step 4, one rule for session text

- Session text with terminal escape codes now reads the same in the table, hover box, peek, closed-sessions
  list and copied contacts. ctop removes 7-bit and 8-bit CSI and OSC codes whole. A table cell could show
  `[31m` or an OSC 52 payload, and peek, the closed-sessions list and copied contacts could show an 8-bit
  code's `31m`. Table cells now replace remaining C1 control characters with spaces.

## 2026.11.29.4 — refactor step 3, a bad value costs one record, not ctop

- ctop keeps showing sessions when it encounters unreadable counts in a Cline reply, a bad PID in a Cline manifest
  or the session registry, unreadable usage data in a Copilot CLI event, an unreadable closed-sessions log line,
  or a bad start time when two roster entries share a PID. Cline replies with bad counts still contribute tool
  calls and model information.

## 2026.11.29.3 — refactor step 2, column meanings as data

- Help and hover now read the same column descriptions from one list. The wording and layout stay the same.

## 2026.11.29.2 — Copilot sessions read newest first

- **Copilot chats and Copilot CLI sessions are read newest first**, as they were meant to be. When a frame has
  time for only some of them (at start, or after many changed), ctop read them in the order it found them
  instead. For Copilot CLI sessions that was the order the file system lists the folder in (by name on NTFS, not
  by name on FAT or most Linux file systems). For chats it was the order their discovery left, not sorted by
  name. The sort that was to order them sorted a copy and left the list as it was. Cline's sessions were read
  newest first already. With both VS Code and VS Code Insiders, each one's chats are read newest first, VS Code's
  before Insiders' (D32).
- **A Copilot chat live in both VS Code and VS Code Insiders shows its most recently written copy in every sort
  mode.** Peek, hover and `t` (copy transcript path) use that same copy.

## 2026.11.29.1 — row-cache keys: exact text, bounded size

- **A session renamed only in letter case shows its new name** (`build` to `Build`). The row cache compared its
  keys without case, so it kept drawing the old spelling until another cell changed.
- **LAST ACTION holds at most 120 characters of the action for Cline, Copilot chats and the Copilot CLI**, by
  the rule Claude Code's `text:` already used (after its `text:` prefix); peek and hover still show the whole text.
  Each formatted row was cached under a key that held the whole last reply (a median of 4,089 characters on one
  machine's Copilot CLI sessions). A cell with room for more (a wide LAST ACTION wrapped over its two lines) now
  shows at most those 120 characters, fewer where its lines break between words. Claude Code's `text:` is now
  cleaned before the cut, as the other agents' text is: a run of ASCII control characters becomes one space,
  which counts toward the 120. C1 control characters (U+0080 to U+009F) still count one each (D21).
- **LAST ACTION is cut only where a character the table draws ends**, for every agent: an emoji sequence or a
  flag stays whole, as it does in the table's cells. Windows PowerShell 5.1 knows such characters by older
  rules, and its cells and cuts split them the same way.

## 2026.11.23.24 — fixes from two code audits

- **`-Snapshot` lists every Copilot CLI session** in the keep window. It listed as many as it could read in 120 ms
  (2 of 137 on one machine), and its note spoke of rows it had not printed.
- **COST counts each reply once.** Claude Code writes a reply as several lines, and can write it again much later,
  copied whole or with every count 0. A reply whose lines had another reply's between them, or that came again, was
  counted again (14 of 4,542 real transcripts, 0.4% to 30% over), and a zeroed copy could undo a reply's cost.
  Checked against one charge per reply on 221 real transcripts: equal on every one. Saved scans are redone once.
- **A Copilot CLI question to you shows `waiting`** (its `ask_user` tool), not `working`.
- **A `claude` command that has gone, or will not start** (uninstalled, or caught mid-update), no longer stops
  ctop: that poll reads Claude Code's session registry instead. A launcher that starts but whose program is gone
  (an npm `.cmd` mid-update) still shows a failed poll and keeps the last roster, as before.
- **TURN and CMP are right after a restart on Windows PowerShell 5.1**: the turn start and last compaction it had
  saved came back off by the UTC offset.
- **`y` copies a Copilot CLI session's resume command** (`copilot --resume <id>`), peek shows it for an ended
  interactive session too, and `y` says so when a session has no resume command.
- **More footer items can be clicked**: `v truncate`, and each key of `t/y/n/d copy` and `+/- keep`.
- **A git submodule is no longer shown as a linked worktree** (`wt:`).
- **Session text cannot recolor peek or the closed-sessions list**: escape sequences in it are taken out.
- **Liveness compares times as instants**, so a Copilot CLI session is not shown gone across the autumn clock
  change, and a process whose start time cannot be read (one ctop may not open) is no longer taken for no process.

## 2026.11.23.23 — first build in this repository

ctop is `top` for AI coding agents: one PowerShell script that shows every Claude session on the computer, live, in
one terminal window. It reads files on the computer and makes no model calls, so watching costs no tokens.

- **The agents it watches** (VIA column): Claude Code, the CLI and the VS Code extension (`cli`, `vscode`); GitHub
  Copilot's Claude agent in VS Code (`sdk`); GitHub Copilot chats in VS Code, on any model or your own Claude API key
  (`copilot`); the GitHub Copilot CLI (`copilot-cli`); and Cline (`cline`). None needs the others: ctop runs with only
  VS Code and Copilot installed, and nothing from Anthropic. Claude Code's background sessions show with `-All`.
- **STATE** says what each session is doing: `working`, `thinking`, `idle`, `awaiting`, `polling`, `error`, `gone`,
  and `waiting` (blocked on you by a question or a permission prompt), shown in red.
- **CACHE** estimates the minutes before a Claude Code session's prompt cache goes cold, and **RECACHE** what writing
  the context back costs once it has.
- **CTX** is the context size, with the estimated auto-compact point under it; CMP counts compactions.
- **COST** is the spend at API list price, with `Σ` summing a session with its subagents and the sessions it
  launched, and **RATE** is dollars an hour; `-PricingFile` replaces the built-in price table.
- **LAST ACTION** shows the newest tool call, the start of the last reply, a question for you (`asks:`), or a
  subagent's report.
- **Peek** (`Enter`) is a live page for one session. On Windows the mouse selects rows and opens peek, and resting
  the pointer on a cell opens a box with its whole value and what the column means.
- **The keep window** (`+` / `-`, from `0` to `∞`) keeps closed sessions and stopped subagents on screen. Closed
  sessions are logged with their resume commands (`x`), and gone rows from earlier runs are read back from that log.
- **Contacts:** `n` copies a session's contact, to paste into another Claude Code session so it can message that
  one; `y`, `t` and `d` copy its resume command, transcript path and session ID.
- Runs on Windows and Linux (macOS is untested), on PowerShell 7 and Windows PowerShell 5.1.
