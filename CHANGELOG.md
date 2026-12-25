# ctop changelog

Calendar versioning: `YYYY.MM.DD.N`, the build date, then that day's build number. Newest first.

## 2026.12.25.3 — ctop asks Claude Code who is there only when something has changed

- ctop ran `claude agents --json` every 2 s, at 0.4 s of a processor each time. What that says of a running session is what Claude Code
  has written in `~/.claude/sessions/`. So ctop now looks there every 2 s, at names, sizes and times only, and runs the command when a file
  has changed, when a session's process has ended, when the last answer was an error, when you press `r`, and every 10 s in any case.
- Measured on one busy Windows machine with 9 or 10 running sessions, the two versions side by side for 90 s: on PowerShell 7 ctop and all
  that it starts use 0.62 of a processor core and used 0.76, and in a second run 0.52 and used 0.63. On Windows PowerShell 5.1 it is
  0.68 and was 0.73. The screen is updated as often as before.
- In 580 answers over 25 minutes there, none had changed without one of the files changing too.
- With `-All`, a background session that has no process of its own is not in those files. What ctop shows of it can be some 12 s old; it
  was 2 s. Whether that goes for one with a process too was not tried.
- `CPU(s)` shows `-` where the time of a session's process cannot be read, or the process has just ended. It showed 0.
- Without the `claude` command nothing changes: ctop reads those files itself, as before.

## 2026.12.25.2 — rare cases in which a session was listed under the wrong one

- A session that you talk to is listed under another one only while the shell of the command that opened it goes on. In an editor or a
  terminal that a session had opened, a `claude` that you started yourself was under that session, and in its `Σ`, as long as both ran.
- What a hook or an MCP server of a launched session starts is no longer under the session that launched that one. It is on its own.
- A run is no longer put under a session because its shell's command names that session's snapshot file (`cat …/snapshot-…`): only the
  file that the shell begins with counts.
- A run that a launched session sent to the background goes under that session once it is listed. Where ctop had first seen it before, it
  stayed under the outer one.
- Windows goes on naming a process's parent after that has ended, and gives its PID to another process later. If that one belonged to a
  session, what the ended one had started was under that session for as long as both ran. ctop now takes no process for the parent of
  one that began before it.
- Where the start of a process cannot be read, as on macOS, a new session that gets the PID of an ended one does not get its runs.
- Each was found by reading the code, not seen in use, and is tried with made-up processes only.

## 2026.12.25.1 — an update of the screen takes half as long

- With 8 running sessions, which have had 326 subagents, an update takes 0.10 s on PowerShell 7 and took 0.19 s; on Windows PowerShell
  5.1 it takes 0.60 s and took 0.79 s. So the figures change more often: 3.6 times a second instead of 2.6 (5.1: 0.8 instead of 0.6).
- Counted with all that ctop starts, PowerShell 7 uses 0.63 of a processor core and used 0.74; 5.1 uses 0.7 as before, for more updates.
  (Measured on one busy Windows machine, 25 Dec 2026, the two versions side by side for a minute each. Not measured on Linux or macOS.)
- It shows the same as before. Two things took the time: Windows lists every process to say how much memory one has, and ctop asked for
  each session's by itself; and the folders of the subagents were listed slowly, with one more look at a file for each subagent.

## 2026.12.24.13 — a run sent to the background stays under its session

- A `claude -p` or `copilot -p` run goes on after the shell that started it has ended where a session's command sent it to the background
  with `&`. It stood on its own then, or left its session's rows as the shell ended. It is under its session now, and in its `Σ`, where
  ctop saw it there before the shell ended. ctop looks every few seconds, and such a shell often ends at once.
- On Windows it is also there where ctop came too late, if the command started the program itself (`copilot -p … &`): Git Bash leaves a
  shell behind, and ctop knows whose it is by the file that Claude Code begins each of a session's shells with, once it has seen one of them at work.
- Where ctop came too late, a run still stands on its own if `nohup`, `env` or a script started it (`nohup copilot -p … &`,
  `bash run.sh &`), and on Linux and macOS, where bash leaves no such shell behind (not tried there). On macOS it does so wherever its
  shell has ended: ctop cannot read there when a process began, so it cannot tell it from a later one with the same PID.
- The session does not wait for such a run, so it is no job of it: `JOBS` and STATE leave it out, as before.
- Tried on Windows with a real `copilot -p` run (CLI 1.0.129) that a Claude Code session sent to the background, the model's answer made up: it was under
  that session 4 s after it came into the list, and as it ended.

## 2026.12.24.12 — a launched session stays under its launcher when it ends

- A `claude -p` or `copilot -p` run that a session's command started stays under that session when it ends: dimmed, in the place it had,
  for as long as ended sessions are listed. It moved to the ended ones at the bottom. If the launcher has ended too, the run is listed
  with it there. One that is still running when its launcher ends stands on its own, as before.
- ctop remembers who launched a run. After you start it again, a run that has ended is still under its launcher and in its `Σ`. For this it
  adds a line for each launch to its closed-sessions log: the time, the IDs of the two sessions and the run's start, not the command.
- A run that no ctop of this version or later saw running stands on its own once it has ended, as before: nothing that Copilot CLI writes
  says who launched it. So does a session that you have run again yourself since.
- Tried on Windows with a real `copilot -p` run (CLI 1.0.129) that a Claude Code session launched, the model's answer made up: it stayed
  under that session as it ended, and was there again after ctop was started anew.

## 2026.12.24.11 — ctop rests between two updates of the screen

- Once ctop has started, it rests after each update of the screen for as long as the update took, 2 s at most. With many sessions an
  update takes longer than the 250 ms of the tick, and ctop kept a processor core busy all the time.
- Measured on a busy Windows machine with PowerShell 7 and 10 running sessions, all that ctop starts counted: 0.9 of a core instead of 1.3,
  and 1.6 updates a second instead of 3.2 (25 s each).
- What you see of it: figures change about half as often there, and the box over a cell can come later by as long as an update takes (0.3 s
  there). A key is answered as fast as before, and what a copy key says shows at once: it waited for the next update. Where an update
  takes less than half the tick, nothing changes. `[` and `]` still set the tick, but ctop updates no more often than this.
- While something is still to come, at a start or after `+`, ctop does not rest.

## 2026.12.24.10 — a Copilot CLI run on one of OpenAI's GPT-6 models has a cost

- `COST` of a Copilot CLI session on a GPT-6 model with your own key is its tokens at OpenAI's API price, as it is at Anthropic's for a
  Claude model. It showed `-`. The models: `gpt-6.3-astra`, `gpt-6.2-astra`, `gpt-6-astra`, `gpt-6.2-sol`, `gpt-6.1-sol`, `gpt-6-sol`,
  `gpt-6.1-terra` and `gpt-6-luna`. OpenAI's prices are higher for the whole of a call whose prompt is over 272,000 tokens, and so are
  ctop's. Where a Claude Code session launched the run, its cost now counts in that session's `Σ`, which no longer ends in `+` for it.
- A call that Copilot bills has no price in ctop. Logs since Copilot CLI 1.0.116 no longer say whose key a call was on, so ctop now also
  goes by whether they give an amount of credits for it. That is from the CLI's published types: no such log was at hand.
- A chat in VS Code on one of these models still shows no dollars at API price: ctop can't tell which of its counts include cached tokens.
- With `-PricingFile`, your table replaces OpenAI's prices too.
- Both price pages were read on 24 Dec 2026. No Claude price has changed.

## 2026.12.24.9 — a start that has to read everything shows your sessions sooner

- On its first start, and after an update that takes something else from a transcript, ctop reads every transcript from its beginning. Such
  a start now begins with the sessions that have the least to read, and reads what their subagents cost only once all of them have their
  details. It began with whichever session came first in Claude Code's list, and read all its subagents with it.
- Until a session's subagents are read, `COST` shows `Σ…` under the session's own cost, and peek says how many are still to come. The
  title bar counts them: `loading subagents' costs: 281 of 609`. The total comes once it is whole. Where another session launched that one,
  the launcher's total ends in `+` until then.
- Reading a transcript takes about a quarter less time.
- Measured on a busy Windows machine with PowerShell 7: 10 running sessions with 609 subagents, 1.8 GB of transcripts, nothing saved, one
  start of each build. Three sessions had their details after 5 s; the last build had its first after 16 s. Seven had them after 12 s (43 s),
  all ten after 21 s (48 s), and the start was over after 42 s (49 s). Both builds find the same in each of the 620 transcripts.
- A start from what an earlier one saved takes as long as before, under 10 s there. This update can use what builds since 2026.12.24.6 saved.

## 2026.12.24.8 — Copilot CLI runs are listed under the session that launched them

- A Copilot CLI session that a Claude Code session's command started (a script with `copilot -p` in it, say) is drawn under that session,
  as a `claude -p` run is. Its peek says LAUNCHED BY, and its cost counts in the launcher's `Σ`, also once it has ended. When it ends it
  moves to the ended ones, as any session does. One that you start yourself, or that VS Code's Copilot CLI agent runs, stays on its own.
- `Σ` ends in `+` where a launched session made calls that ctop has no price for: a model that is not in its table, as OpenAI's GPT models
  are not, or calls that Copilot bills. Where it has a price for none of them, peek says that the session's cost is not known. The same goes
  for a `claude -p` run on such a model, which counted as $0.00.
- While ctop starts, the title bar gives a count of the ended sessions (`loading ended sessions: 30 of 202`) once the files of Cline and
  Copilot have been read. Before that its total could be too low.
- Tried with real `copilot -p` runs on Windows, started from Git Bash.

## 2026.12.24.7 — a start says how far it is, and no longer drags

- While ctop starts, the title bar says beside the clock what it still reads: `loading details: 6 of 16 sessions`, then
  `loading other sessions` (the ended ones, Cline, Copilot), with a count where the ended ones take longer than a refresh:
  `loading ended sessions: 30 of 202`. Once that is gone, everything has been read once, the processes too. A narrow window has
  `loading…`. It said `16 sessions so far`.
- The ended sessions come many to a refresh and not one by one. ctop gave them 0.12 s of each refresh, counted from the refresh's start;
  your running sessions alone could take longer than that, and then each refresh added one ended session. The time now counts from the
  first ended one, and is 2 s as ctop starts. The files of Cline, of Copilot's chats and of Copilot CLI have 0.12 s each, and get 2 s each
  as ctop starts. ctop looks at the time between two sessions: one that takes long is read to its end.
- Measured on a busy Windows machine with PowerShell 7, 11 to 13 running sessions, two starts each. With `-Keep 3h`, 66 ended ones: the
  start is over, with all of them in, after 20 and 23 s. The last build had 49 of them after 60 s. With `-Keep 6h`, 221 ended ones: after
  27 s; it was 39 of them after 60 s (one start). With the default 15 minutes, one or none ended, there is little to gain: 10 and
  12 s, it was 12 and 13 s.
- With `-InProcess`, ctop takes keys between two refreshes only. While it starts, a refresh can be about 2 s longer than it was for each of
  the four that has many ended sessions (Claude Code, Cline, Copilot's chats, Copilot CLI), or more where one session takes long. Without
  it ctop takes keys at once, but until the start is over a peek or a moved cursor shows with the next refresh, which can take as long.
- In a window with no room for three counts (about 50 columns) the title bar leaves out the last ones whole. It cut one in the middle.
- The title bar says `1 session` and `1 subagent`; it said `1 sessions`.
- Background jobs, and what is known of a `claude -p` run by its command line, show also while `claude agents --json` fails from the start,
  and in a `-Snapshot` on Windows PowerShell 5.1. ctop had not looked at the processes there.

## 2026.12.24.6 — each background job under the agent that started it

- A background job is listed under the session or subagent that called its command, for as long as it runs. It went to whoever made a shell
  call nearest to its start, so an agent that was done could read `awaiting job` while the one that waits read `stopped`: by an estimate
  from 14 days on one machine, for about 1 in 20 background jobs. It also moved to another row once its agent had made 40 more
  calls, or had left the list.
- A subagent whose background job runs stays listed until the job ends, whatever the keep window. An `orphaned` one with such a job reads
  `awaiting job`, and lists it.
- `working` turns red after 2 minutes also when only a background job runs beside a call that waits for your approval; the job kept it
  green, or `polling`. (Not beside a PowerShell job that started since the call: ctop can't read the PowerShell tool's commands.)
- A job's row says what its cells are of a job, in the box under the pointer: its NAME, TITLE, PID and LAST ACTION had a session's words.
- When a look at the processes fails, the jobs stay as they were. They were gone for that look.
- The first start of this build reads each transcript again, once: the sessions show at once, and their details as they are read.
- ctop grows less while it runs (it grew by about 3.5 MB a day): it forgets transcripts and settings files that no session has used for
  a while.

## 2026.12.24.5 — the arrows and the page keys of the bottom line can be clicked

- A click on `↑` or `↓` in the bottom line moves the cursor a row, and one on `PgUp` or `PgDn` a screenful (Windows, with the mouse on).
  Every other key there could be clicked already.
- `q` typed right behind `h` or `x` closes the page it opened. It was dropped, and took a second press.
- Help and the closed-sessions log keep their place when the window gets so tall that all of the page shows, and shorter again. They
  went back to the top.
- `hidden N cols` counts the columns hidden in the table under it. After a change of size it was the count of the frame before.
- `-Snapshot` builds its frame once, where it took two to get that count right: 0.5 to 0.6 s less with 12 to 14 rows on a busy Windows
  machine, 2.2 s less with 194. Its strip says `frame …`, since no frame came before it.
- ctop ends at once when it refuses a `-Keep` or a `-PricingFile`. Its second process went on for about 3 s, and a program that read ctop's
  output waited for it.
- Peek names the main repository of a worktree also where that is a bare repository or a submodule: it read the name off the folder's path.

## 2026.12.24.4 — a scrolled peek keeps its place when the window changes its size

- A peek you have scrolled stays at the text you were reading when the window gets wider, narrower, taller or shorter, in one step or in a
  long drag, and is back at the same line at the size it had. It kept the number of the line, and the lines above take more or fewer at
  another width, so other text came up. Near the end of a peek, where too little text follows to fill the window, yours is further down in it.
- Page keys and the wheel count from there, also in the moment before the window is drawn at its new size. Page keys pressed
  before another row's peek is drawn keep to its length, and so does the wheel over one you just opened: it opened the next row's. (A fast
  turn from peek to peek still passes a long one that is not drawn yet.)
- A peek whose session is still to come, while ctop starts, keeps its place until the session is there.
- While the window keeps its size, a line that comes or goes above still moves the text by one, as before.

## 2026.12.24.3 — no compaction point where automatic compaction is off

- With automatic compaction turned off in Claude Code, CTX no longer shows `/967K` under a session's context size, and the box over it
  says that it is off, and by what: `autoCompactEnabled` set to false in a settings file (the Auto-compact row of `/config`), or
  `DISABLE_AUTO_COMPACT` or `DISABLE_COMPACT` in a settings file or in the environment ctop was started in.
- A damaged helper DLL in Claude's folder is replaced once a new one is compiled, and never taken away before.

## 2026.12.24.2 — the table keeps one look, from the first list on

- The faint line between two sessions is always there. It came with the first row drawn under a session (a subagent, a job) and went
  with the last, and every session moved up or down for it, at each start too.
- It takes a line for each session but one: in a window too short for them all, fewer show at once while no such row is listed. With
  one line for each row (`v`) it comes and goes with those rows as before.
- A Claude Code session has its two lines from the start: in the first list, and while Claude has not replied in it yet. It had one,
  and grew when its compaction point came to be known.
- In the first list a name runs on under TITLE, as it does later. It can still break at another word as the details come and the
  columns get their widths, and that of a session you named yourself, with another title, can be cut to its own column.

## 2026.12.24.1 — the sessions are listed while their details are read

**Starting**
- ctop has two processes, and both work from the first moment now: one lists your sessions while the other reads their details. Before,
  the second one did both, one after the other.
- Measured on a busy Windows machine with PowerShell 7, nine sessions that had run about 540 subagents: the sessions show at 2.4 to
  2.8 s, their details at 4.9 to 5.5 s. With the last build, just before and after, it was 2.6 to 3.2 s and 5.4 to 6.4 s.
- On Windows PowerShell 5.1 the details show at 6.8 to 7.7 s; it was 21 to 23 s. Loading the figures saved by the last run took 13 s
  of that, and takes about 1 s now.
- The first list keeps room for what the details usually need, a long last action among them, so fewer columns move when those come.
  That is a guess: some still move, one can come or go, and where every session's last action is short more can move than without it.
  With nine sessions in a window 250 characters wide 8 of 16 moved, by 16 characters at most, and none went; without that room 15
  did, by up to 49, and four more went. With `-InProcess` they move as before.
- While ctop starts, the cursor, an open peek and a copy you asked for wait for a row that is still to come, also when the second
  process has stopped and ctop starts over in one.

**Running**
- A subagent that has ended, and is no longer listed, is not looked into again until one of its files changes. Its cost
  counts as before. In the same measurement a refresh took 0.31 s, and 0.45 s with the last build (medians).
- With no session listed, the strip no longer says `hidden N cols` of a table that is gone.

## 2026.12.23.7 — your sessions show first, then their details

**Starting**
- Your running sessions show first, by name and state, as Claude Code records them. Then come their details and
  subagents, then the ended sessions, Cline and Copilot. Before, the screen stayed empty until most of that had been read.
- Measured on a busy Windows machine, nine sessions that had run 536 subagents: the sessions show 2.2 to 2.6 s after the start, their
  details by 5.5 s, everything by 6 s. It was 10.6 to 11.7 s before anything showed.
- A cell that is not read yet shows `…`, never a figure from the last run. STATE says `busy` until ctop knows whether the session is
  working or thinking, and the title bar says `so far` until every row is in and claude has answered.
- Peek at a session that is not read yet, or copy from it, and ctop reads that one first. `f` waits until claude has answered and
  all are read.
- A first start, or one after an update that reads transcripts differently, fills the sessions in one after another. With 1.4 GB of
  transcripts to read, the sessions show at 2.7 s, the first one's details at 9 s, everything at 26 s. It was 69 s before anything showed.
- PowerShell 7 on Windows reads those 1.4 GB in 24 s and not 70. It hands the text of every call to the virus scanner, and ctop made a
  call for each line; it now makes one for all of a file's lines.
- The transcript of a subagent that Claude Code has marked finished is no longer opened to see whether it still runs.

## 2026.12.23.6 — nothing is cut in a narrow window, and seventeen queued display faults

**Narrow and short windows**
- In help, the closed log and peek, a line longer than the window goes on in the next one, under its own text. It lost its end, with
  no mark: at 80 columns over half of help's lines did, and COST in every session's peek. In a window as wide as the text nothing changes.
- Help and the closed log follow the window's width, and a light background, while they are open, and stay at the text you were
  reading. A peek you have scrolled does not yet: at another width it can show another part of the same peek, till you scroll back.
- The bottom line of help and the closed log names the keys that close them: `space: close`, `q: close`. It said `any key`, which the
  keys that scroll do not do. In a window of a few lines it names the lines that show, and `PgDn` skips none.
- The bottom line leaves out whole hints where they do not fit, in peek too, and keeps the way out, down to a window of 12 columns.
- The selected row shows in a very short window, down to 4 lines, however long its title.
- A background job's peek shows every space of its command in a very narrow window too.
- A session launched by another keeps its tree line beside its peer ID in the narrowest NAME column.

**Names**
- `n` copies a session's name with every space in it, so another session finds it by that name.
- A session whose own name starts with `└ ` or `├ ` keeps it: in the table, in TITLE, in the hover box and in its job's peek.
- `~` stands for your home folder only: not for a neighbour such as `/home/ann2`, nor, off Windows, for a folder that differs from it
  by letter case.
- Where a name runs on across TITLE, the hover box is NAME's on all of it.
- A broken escape sequence in a name no longer cuts off the message around it.

**Also**
- Peek says when a Copilot chat could have cost less than it shows, for a model priced by the length of a prompt (Haiku 5.5): VS Code
  records only a turn's sum.
- The `copilot` cell counts each chat file once, at its size now. A chat written again made the total grow, and one that could not be
  opened counted as read.
- With `-InProcess`, moving the mouse no longer makes ctop build frame after frame.

## 2026.12.23.5 — the wheel scrolls a long peek, and the last of the queued wrong figures

**Peek**
- The mouse wheel scrolls a peek that is longer than the window, and past its end goes on to the next row's. A turn that reaches
  the end stops there for a moment first, so it does not run on into another session's. In a peek that fits, the wheel goes to the
  next row's at once, as before. The bottom line says so: `↑↓/wheel other row`, and `PgUp/PgDn/wheel scroll` where there is more to read.
- A background job's peek has its whole command, after the job's facts, however long: it scrolls. It was cut to the window.
- Going to another row's peek and back starts at the top. A peek that was scrolled, and got shorter since, pages from what it shows.
- TREE COST counts every session below this one: those it launched, and those they launched in their turn. Its dollars already did;
  how many there are, and how many have no known cost, were of the first level alone. It is shown whatever they cost, $0.00 too,
  and all of it in a narrow window.
- The table shows a `Σ` with a `+` as soon as a session has launched one whose cost is not known, as peek does. It showed the
  session's own cost alone, as if that were all.

**Wrong figures and states**
- A `claude -p` run started by another run is listed under that run, not at times under the session that started the first.
- A Copilot chat that ctop has not read yet, in its first moments, is not listed; it was listed as `idle` whatever it did.
- The keep window is right across the autumn clock change too, and in spring for a Copilot chat. A job's CPU, a message on the bottom
  line and ctop's short waits no longer go wrong when the clock changes while they run, and rows keep their order in the hour that
  autumn repeats.
- On Windows, Git's `ps`, which ctop asks who started what in Git Bash, can no longer hold up the list of jobs by hanging, nor hide a
  job by an answer that is cut short or out of date.
- The box over CTX says that the tokens are not known where the cell shows `-`.

## 2026.12.23.4 — queued faults: wrong figures, wrong states and crashes

**Claude Code**
- A session you resume has a RATE: what it cost since you resumed it, over the time since then.
- A question waiting for you stays in LAST ACTION and peek when a notification or another call lands beside it; and LAST ACTION and
  CTX no longer read `-` while more than 256 KB of results come in.
- STATE, MODEL, EFFORT, CTX and LAST ACTION stay the session's past a subagent's records in its transcript, where older versions of
  Claude Code wrote them; and a workflow's agents show their CACHE.
- A dated Fable 5 or Mythos 5 model id (`claude-fable-5-20251221`) is priced as version 5, not 5.2; and COST keeps a reply's final
  output when an earlier line of it is copied later.
- A launcher's `Σ` keeps what a launched session cost when that session's transcript is deleted while it runs, or emptied.
- A compaction recorded with no size or time no longer shows those of the one before it.
- A new session that gets an ended session's PID no longer shows that session's peer ID.
- Without the `claude` command: a crashed session is no longer listed as live when Windows gave its PID to a program started within
  5 seconds of it, and one whose record cannot be read for 30 seconds takes its STATE from its transcript.
- With brackets in the config folder's path, sessions have their title, cost and subagents.
- A malformed PID or subagent depth no longer stops ctop.

**GitHub Copilot and Cline**
- A Copilot CLI session you open again counts AGE, STARTED and RATE from then, not from its first start.
- Copilot CLI's STATE: `thinking` while it compacts between turns, `idle` once a prompt ended in an error, `waiting` for a
  permission whose input ctop cannot parse. A log or a lock written anew is noticed.
- A chat that two VS Codes have open counts once in the title bar.
- ACTIVITY of an ended session scrolls off, as a Claude Code session's does.
- `-Snapshot` says how many Cline files could not be read.

**Everywhere**
- COST and RATE of $1,000 and more, and a `Σ` of $99.995 to $99.999, are shown whole. A `Σ` of $1,000 to $9,999 has all its
  dollars (`Σ$2,100`, it was `Σ$2k`), unless a `+` takes the place.
- BRANCH shows git's branch in a repository made with `--ref-format=reftable`.
- When the clock is set back an hour, as each autumn, ctop no longer stops looking for new and ended sessions for that hour. AGE,
  IDLE, TURN and RATE are right across both changes, and the keep window across the spring one.
- One old time in the closed-sessions log no longer hides the ended sessions logged before it, and `+` no longer ends ctop's worker
  while another program has that log open.
- A child row nested four deep or more keeps to its column. A very large `-Keep` no longer stops ctop at start.
- On Linux: a process that has just started is not missed for a poll, a job's CPU is blank for a moment where it was wrong, and two
  folders whose names differ only in case each show their own BRANCH and title.
- The first start reads the running sessions' transcripts again, once, before it lists anything: 18 to 43 s on one computer.

## 2026.12.23.3 — a `claude -p` run that saves no transcript has a row like any other, as far as it can be told

- TITLE is the run's `--name`, or else the first line of its prompt when the command line has it. Peek has its thinking level,
  from `--effort`.
- While one of the run's own commands runs, STATE is `working` and LAST ACTION is that command, taken from its processes. Both
  said the same thing whatever it did.
- A run with `--output-format stream-json` is read as it runs, as a transcript is: CTX, CACHE, TOOLS, tokens, COST, RATE and
  LAST ACTION are live. COST and RATE end in `+`: the output gives each reply's output tokens as it begins, and the whole
  count only at the end. `x` and the launcher's `Σ` have the final cost. Until then that `Σ` ends in `+` too, as it does while
  a launched session's cost is not known.
- A run's output is found where it is not redirected, too: it goes to the session that launched the run, first into a file of
  Claude Code's temporary folder, then into that session's transcript. (In a file in the run's folder or the one above, as before.)
- Its subagents have rows under it: name, type, title, model, and whether they still run. Their CTX, TOOLS and COST show `-`:
  they save nothing either. Their cost is in the run's.
- Peek says that such a run saves nothing, and which file it is read from; it no longer says that a run whose cost is not
  known yet cost `-` for 0 tokens. It gives no `claude --resume` line: there is nothing to resume. `y` says so too.
- For every session: while one call of a reply still runs and another made with it is done, STATE is `working` and LAST ACTION
  names the one that runs. It was `thinking`, with the one that was done.
- In its last few seconds, a run that had ended was drawn blank and on its own. It keeps its row until it goes.
- A run with `json` or plain-text output still shows no CTX, CACHE, TOOLS or COST while it runs: nothing on disk has them.

## 2026.12.23.2 — `claude -p` runs: whose they are, and what they cost

- A `claude -p` run that a session's script starts is drawn under that session on Windows too when the script runs in Git Bash:
  it stood alone, as if it were nobody's. VIA says `claude -p`, not `sdk`.
- One run with `--no-session-persistence` saves no transcript, and its row was blank. While it runs, MODEL is the one it was
  started with, and LAST ACTION says `one prompt, saves no transcript`. As it ends it leaves the table, for there is
  nothing left to show or resume; `x` lists it.
- What such a run cost was in no total. It is now taken from its own output as it ends, if that went to a file in its folder or
  the one above, and counts in the launcher's `Σ`: 107 such runs, $195.46, on one computer in one day. Peek's TREE COST
  says how many launched sessions have no known cost. The README says which files are looked in; one in UTF-16, as Windows
  PowerShell 5.1's `>` writes it, is not.
- `x` offers no `claude --resume` for a session with no transcript on disk: there is nothing to resume.

## 2026.12.23.1 — peek says what each time is, and AGE stops at the end

- Peek's line `IDLE … TURN … TURNS …` is now three, in every agent's peek: `LAST WRITE  4s ago, to its transcript`,
  `TURN  37m so far`, and `TURNS  6  prompts and slash commands you sent`. The line began with IDLE whatever the session was
  doing. Copilot CLI's MODEL CALLS is on the TURNS line. A subagent's peek has no TURNS: you type to its session. Cline's
  LAST WRITE is to its files: its messages, or its record of the session.
- AGE stops when a session closes, or a subagent stops: it then says how long it ran. It kept counting. RATE divides by the
  same time, so a closed session's no longer falls while it is listed. A Copilot chat with a cost has a RATE.
- A Claude Code session you resumed has no RATE. It divided all the session ever cost by the time since you resumed it:
  $187 over 7 minutes, after a restart of VS Code.
- TURN no longer starts again when Claude loads a skill in the middle of a turn, or when a stop hook or a goal's check-in
  sends it back to work. A forked subagent has a TURN: it showed `-`.
- TURNS counts the prompts you type while Claude works. It left them out.
- Peek keeps the THINKING line when it does not fit the window and the MODEL line has no room for the level: scroll to it.
  It was left out.
- Peek's SUBAGENT JOBS is AGENT JOBS, and lines up with the rest.
- Peek of a closed session with no transcript says that it is not on disk, not that it no longer is: some save none.
- Help says what starts a turn, and that a `claude -p --no-session-persistence` run saves nothing to read a cost from.
- On Linux, a subagent's AGE and STARTED count from its first prompt. They counted from its last write.
- The first start reads each transcript again from its beginning, once, and shows no session until it has read those of the
  live ones and their subagents: 20 to 40 seconds with 800 MB of transcripts.

## 2026.12.22.4 — columns that hold still, and no tooltip left behind

- STATE, MODEL, BRANCH, VIA and KIND stay as wide as they have been until 5 minutes after their content last needed it.
  It was about 5 seconds, so the columns to their right moved back and forth as the longest state came and went, or as
  VS Code's mark moved to another row. They still widen at once. In a window under about 200 columns, a column that had
  to make room stays hidden as long.
- A hover box closes when the pointer goes to another window. It stayed until the pointer came back or a key was pressed.
  It still does in a terminal that does not tell Windows which window it is; Windows Terminal and VS Code do.

## 2026.12.22.3 — a bottom line that looks like one

- The bottom line has a faint background of its own, and each key is brighter than its label. It was in the same gray as
  the rows of stopped and ended sessions, and right under them. The keys, their order and the lit toggles are as before.
- The bottom line of peek, help and the closed log has the background too, as do the messages shown there.
- A color code in a message shown on that line, from a folder's or a tab's name, no longer colors it.
- `-NoColor` looks as it did.
- The boxes over `s subagents` and `+/- keep` say how to hide only the stopped subagents: `-`, down to `keep 0`.
- A hover box leaves the rows beside it as they look without it. A dim row turned bright for as long as a box lay over
  part of it, the selected row lost its background there, and colors right of the box went.

## 2026.12.22.2 — the bottom line's keys, explained

- With the mouse on (Windows), rest the pointer on a key of the bottom line and a box above it says what the key does:
  for a toggle, whether it is on; for the sort order, the layout and the keep window, which one is in force and what a
  press changes it to. The box closes when the pointer moves off, at a key press, at a click that presses a
  key, or after 10 seconds. Peek's own bottom line has no such boxes.

## 2026.12.22.1 — jobs apart from the running command, in peek

- Peek lists a session's background jobs together under JOBS, with the table's `├` and `└`; one job alone is drawn the
  same way. The command the session is running right now is no longer among them: LAST ACTION says how long it has run,
  its CPU and its PID. Of several commands running at once, it shows the newest.
- A running command is given to the session or subagent whose open call it is, unless two of them run the same command. It
  could go to another of them that made a call at about the same moment: by an estimate from 14 days of one machine's
  transcripts, 4% of the commands sessions ran and 42% of those their subagents ran.
- `working` turns red while a background job runs, if nothing has been written for 2 minutes and no process has started
  since the session's call (the oldest still open, of several): it may be waiting for your approval. It used to stay green
  (or read `polling`) as long as any job ran. A job that started after the call, as the same reply's can, still keeps it
  from turning red.
- The hover box on a STATE marked `◆` or `◇` says what the mark means.
- A job's command with two backslashes in a row (`\\`) is shown whole. It was cut at the first of them, in 4 of 43 real
  commands.

## 2026.12.21.5 — VS Code's session, in peek too

- Peek shows the mark the table does, on a VS CODE line under STATE that also says it in words: `◆` for the session the
  VS Code window you used last has open, `◇` for one another window has open.
- Peek of a session with two or more running jobs, or hooks, shows them. It showed a blank line for each.

## 2026.12.21.4 — a faster start

- Live sessions show sooner when ctop starts, most of all with many ended sessions in the closed-sessions log: with
  8,586 of them, on a busy machine, after 6.2 s instead of 8.7 s on PowerShell 7, and 8.2 s instead of 12.6 s on
  Windows PowerShell 5.1. ctop asks for the live sessions first, and works back through the log's lines only to the start
  of the keep window, not through all of them.
- `+` goes further back through the log when it widens the window: the first time `∞` is reached, a log that long takes a
  second or so (4 s on Windows PowerShell 5.1). It used to take that at every start.

## 2026.12.21.3 — figures that were wrong, and all of a long peek

- **TURNS counts what you sent:** typed prompts and slash commands. It also counted task notifications, messages from
  other sessions, slash commands' output and interruptions: over 1,046 sessions on one machine, 37,186 for about 10,100. TURN
  is unchanged: a notification still starts a turn. Every transcript is read again once.
- **Peek scrolls:** `PgUp` and `PgDn` in peek move through one longer than the window, whose footer says which lines
  it shows. In a 24-line window a second question's choices could not be seen at all. The keys used to move to another
  session; `↑` and `↓` still do.
- **`Σ` under COST keeps what ended:** the cost of a session that another one's job launched (a script running
  `claude -p`, say) stays in the launcher's `Σ` after it ends. It used to drop out. ctop knows of a launch only while it
  runs, so after a restart `Σ` leaves out those that ended before.
- **A job's CPU on Linux** no longer jumps to many times what it uses (195% to 1883% in 6 of 54 readings of jobs
  using one core), or goes missing for a poll.
- Also fixed: `-Sort Cost` and `-Layout Wrap`, with a capital, gave the cache order and the truncated layout; on
  Windows PowerShell 5.1 a `-Snapshot` listed no jobs and showed a session waiting on one as `idle`; one session listed
  without an ID stopped ctop; gone sessions never appeared while live ones took a whole frame's time; a STATE in
  Chinese, Japanese or Korean was cut with room to spare; `Get-Help` said `-NoSubagents` skips reading subagents.

## 2026.12.21.2 — which kind of compaction, and why

- Peek's COMPACTIONS line, and the hover box on CMP, say what the last compaction was: `full`, `while you were
  away`, `after a break`, or `by /compact`, with the size before and after. Claude Code summarizes a conversation
  left idle for about an hour, before the prompt cache expires, and uses the summary when you come back; ctop now
  says so, instead of `auto` for both.
- `/967K` under CTX stays, and is now described as what it is: the latest point at which Claude Code compacts. By
  default it now compacts a 1M model at about 367K.

## 2026.12.21.1 — peer IDs you can copy; Opus 5.6 and Sonnet 5.6 prices

- After a live session's NAME, ctop now shows its peer ID (`[9ace4c]`) in place of its PID: the ID Claude Code
  itself shows beside that session when another session lists its peers. Say "ask peer 9ace4c" and the other
  session finds it in its own list, with nothing to look up. In bold bright white (black on a light background),
  no longer dimmed.
- New key `p` copies the selected session's peer ID, from the table or from peek. Peek has a PEER ID line, and
  `n`'s contact gives the ID. A session no other session can message shows none (it showed its PID).
- Purple is lighter (a highlighted MODEL, a CMP in the last 10 min, `▼` in ACTIVITY): on the selected row it was
  nearly unreadable.
- ctop reads well on a light background too. As it starts it asks the terminal for its background color, and on a
  light one uses darker colors and a light selected row. A terminal that does not answer gets the dark colors, as
  before; `-Theme light` or `-Theme dark` decides it. `-SelectBg` still wins for the selected row.
- Opus 5.6 is priced at its own rates ($4 in, $20 out, $0.20 cache reads). It had been priced as Opus 5
  ($5, $25, $0.50), so at standard speed its COST, RATE and RECACHE read too high. Sonnet 5.6's cache reads are now $0.10, not
  $0.20. Totals saved at the old rates are recomputed. Every other price on the page was checked again and is unchanged.

## 2026.12.17.2 — help opens with a one-screen summary

- `h` opens on one screen (it fits 80x24) that says who needs you: `waiting`, a red `working`, `error` and
  `idle` first, then the busy states, then the done ones, each painted in the table's own color and named in
  words (so `-NoColor` still tells a red `working` from a green one); the ACTIVITY glyphs; and the keys in
  four rows. With the mouse on, a tip to rest the pointer on a cell.
- The full reference follows, reordered by what you look up: STATE, patterns to read, columns, rows, the
  other agents, keys, mouse, the header, layout, colors. Each part opens with one line saying what matters.
- Fixed: `n`'s contact was described with an `@address` (it gives the bare name, and the PID); the columns'
  note pointed to a CLINE part "below" that was above; the mouse paragraph split COLUMNS from its list. The
  column meanings, which the hover box shows too, no longer say "above".

## 2026.12.17.1 — the wheel scrolls help and the closed log; job rows start hidden

- Help (`h`) and the closed-sessions log (`x`) scroll: the wheel (Windows, mouse on) moves 3 lines a notch,
  `↑` `↓` a line and `PgUp` `PgDn` a page, and none of them closes the page. Where the mouse is off, a
  terminal that sends the wheel as `↑` `↓` scrolls them too. Any other key still pages on and closes on the
  last page; `q` and `Esc` close. The footer says which lines show (`lines 41-80 of 212`). Until now the
  mouse did nothing there, and `↑` paged forward like any key.
- Job rows start hidden: `j` shows them, or `-Jobs` at start. A waiting session's STATE (`awaiting job`) and
  its peek name its jobs as before. `-NoJobs` is still accepted; given with `-Jobs`, it wins.
- ACTIVITY: a sparkline shorter than the column (a session that appeared after ctop started) is drawn flush
  right, its newest sample at the right edge as on a full one. Drawn from the left, it grew rightward while
  every full one moved left, so it looked to run backwards. A blank sample (a state with no glyph) keeps its
  place too: two or more in a row used to be drawn as one, which moved the samples after them.

## 2026.12.15.2 — a handle for each peer session

- Each live Claude Code session shows its PID after its name, dimmed: `footest  [27556]`. The PID always
  stays beside the name: the name's last word moves down with it, or else the name is cut short, never the PID. Give it to another session ("lanecheck with peer 27556"): that session finds
  the current name in `~/.claude/sessions/27556.json`, so the handle still works after a rename or a `/clear`.
  The contact gives the path, under `CLAUDE_CONFIG_DIR` when that is set. Subagents, jobs, Copilot and Cline
  rows, and gone sessions have none. NAME is wider to make room.
- TITLE shows a dimmed `= NAME` where it would repeat NAME: a session's name now follows its title, so most did.
  Where that name is too long for NAME, NAME and TITLE merge into one cell and the name runs on across both.
- `n`'s contact gives the address as the bare name (the messaging tool refuses `@name`) and the PID. A live
  Copilot CLI session's contact says that a resume command comes once it stops.

## 2026.12.15.1 — the session in front of you in VS Code

- Windows: the row of each Claude Code session that a VS Code window has open in its active editor tab is
  marked after its STATE, within a frame of the tab being opened or switched to (ctop reads the windows' titles with
  every frame): `◆` for the window you used last (`idle ◆`), where `f` goes, and `◇` for the other windows. No
  row has `◆` while the window used last shows a file, unless the file is named exactly as a session in that folder
  is titled (that session is then taken for it).
- `f` puts the cursor on the session the VS Code window you used last shows, as read after the key (in peek, the
  peek goes there too). When nothing matches, or off Windows, the footer says why and the cursor stays.
- When that window comes to show another session (you switch tabs or windows there), the cursor moves to it once
  by itself. A file or diff tab in between, a rename, the same session again, another VS Code window's change,
  and any change while a peek is open do not move it; nothing moves it back on a timer.
- A session is matched only when the tab's label is exactly its title or name, or its first 24 characters and
  `…`, and the window's folder is the session's: a file tab marks nothing (unless the file is named exactly as a
  session in that folder is titled), and two sessions that fit one tab, or sessions in two folders of one name, are
  neither marked nor gone to. Copilot chats are not matched. The footer shows `f vscode` on Windows.
- The console helper DLL is compiled once more, as its source changed.

## 2026.12.14.1 — a waiting session lists its background jobs

- A session that reads `awaiting job`, `awaiting N jobs`, or `polling` after its turn lists each background job
  it is waiting on as a row under it (`└ bash`, `└ ps`): TITLE its command, STATE `running` and how long it
  has run (`running 46m`, cyan; it stays when a narrow window or compact drops AGE), AGE the same, LAST ACTION
  the program using the CPU and the job's CPU rate, PID its process. COST, CTX and CACHE stay blank. A stopped
  subagent that still owns a job (`awaiting job`) lists it under itself. Until now the table showed only the
  STATE word, and what the job was took a peek.
- A job row shows only while its owner waits on its jobs: never for the call a session is working on, which is
  in the same process list, and not while its owner is in a later turn (peek still lists the job then). It
  leaves when its process ends.
- `j` (or `-NoJobs` at start) hides and shows job rows, apart from `s`. With subagent rows hidden, a
  subagent's job is listed under its session.
- Enter on a job row peeks the job: its whole command as it was written (the cd, redirections and paths the
  table's TITLE drops, its own lines and spaces; a tab shows as a space), given every line the window has, its
  PID, the program using the CPU and its CPU rate, when it started, and its owner with the owner's STATE. `d`
  copies the job's PID. `t`, `y` and `n` copy its owner's transcript path, resume command and contact: the row
  it is listed under (with subagent rows hidden, a subagent's job is listed under its session). When a selected
  or peeked job row goes, the cursor and the peek move to its owner, not to the top of the list; a `d` asked for
  as it goes says the job has ended.
- The title bar counts job rows as neither sessions nor subagents.

## 2026.12.01.1 — peek says what the prompt cache saved

- A Claude Code row's peek has a `CACHE USE` line under COST: the share of the session's prompt tokens read
  from the prompt cache, and the dollars that saved at list price, net of what the cache cost to write
  (`99.5% of the prompt read from the cache · saved ≈ $1,239.70 at list price, net of cache writes`). A read
  saves the input price less the read price; a write costs its write price less the input price. The figure
  is negative when the writes cost more than the reads saved. A session with no priced call shows the share
  alone, and one with some calls that have no price says `the calls with a price saved ≈ …`.
  Copilot and Cline rows have no such line.
- Totals saved by an older build are recomputed once.

## 2026.11.30.3 — fast mode, US-only inference and the Batch API are priced

- COST and RATE now price a Claude Code call the way it was billed, from three fields of its usage. ctop counted
  all three at standard rates.
  - **Fast mode on a standard model id** (`"speed":"fast"`): the model's fast rates, twice the standard ones
    ($8/$40 per million on Opus 5.5, $16/$80 on Fable 5.2 and Mythos 5.2, $10/$50 on Opus 5, and on Opus 4.8,
    whose fast mode ended on 30 Nov 2026), with the cache prices scaled the same.
  - **US-only inference** (`"inference_geo":"us"`): 1.1 times every price, fast mode included.
  - **The Batch API** (`"service_tier":"batch"`): half of every price.
- RECACHE and peek's next-turn estimate follow the speed and geography of the call that set the cache.
- `-PricingFile`: a fast call is looked up as `<id>-fast` (`claude-opus-5-5-fast`). If the first rule that fits
  that is a fast rule, one that does not fit the plain id as well, it prices the call; otherwise the id's own
  rule does. Put a fast rule above any broader rule that fits both ids. The US-only and batch factors multiply
  the file's rates too.
- Totals saved by an older build are recomputed once. Copilot CLI, Copilot chats and Cline record none of the
  three fields, so their rows are unchanged. No real call in any of the three modes has been seen yet: see D23 in
  `docs/deferred.md`.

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
