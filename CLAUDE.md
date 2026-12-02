# ctop: notes for Claude

ctop is one PowerShell script, `ctop.ps1`: a `top`-style monitor of the Claude sessions on a computer. README.md describes what it does; this file is how to work on it.

## How to report

- Name guesses and inference as such, in contrast with deterministic proof. Every factual claim is:
  - **verified**: say how (source file at a commit, a command and its output, a test seen red then green);
  - **inference**: say from what;
  - **unverified / a guess**: say what would settle it.
- Never state a negative ("there is no X") as fact without having looked.
- Don't turn one data point into a requirement. Write "tested on X", and say what is untested.

## Supported agents

ctop supports exactly these, and no others (not Roo Code, Zoo Code, Kilo Code, Continue or others):
- **Claude Code:** the CLI and its VS Code extension.
- **GitHub Copilot, built into VS Code:** its chats, including on Claude models or a Claude API key, and its Claude agent.
- **GitHub Copilot CLI:** the `copilot` command, its `copilot -p` runs, and VS Code's Copilot CLI agent.
- **Cline.**

**Requirement:** assume nothing from Anthropic is installed: no `claude` CLI, no standalone Claude Code, no Claude Code extension. A user may install only VS Code and configure Copilot with a Claude API key. ctop must start and work there.

Unanswered Copilot chats are looked for 7 days back, not forever: the owner's decision. Don't widen it without asking.

## Builds

- Release notes go in `CHANGELOG.md` (newest first). A build bumps `$script:CtopVersion`, the `VERSION` line in `.NOTES`, and adds its `CHANGELOG.md` entry; a test checks all three agree.

## Pull requests

- **Every time a PR is opened or reported on, state its merge status in plain words:** **ready to merge** (CI green and nothing else pending), or **not ready**, and what it waits on (CI still running, an audit, a fix). Put the same in a "Merge status" section of the PR description, and update it when the status changes. "I opened the PR" alone reads as "ready".
- **`main` is protected:** every change goes through a PR, admins included; no force-push, no deletion; no approving review required. Requiring CI to pass before a merge is planned. Once it is on, a PR whose last commit is `[skip ci]` cannot merge until a commit without it is pushed.
- **Stacked PRs:** a branch takes the one below it by merge, never rebase (a force-push is refused). Merge a stack with merge commits, not squash: a squashed PR leaves the next one holding its commits again. Merged branches are not deleted automatically, so GitHub does not retarget the next PR: change its base to `main` before merging it.

## Audits

Every PR is audited before it merges.

- **An audit continues only while its results are worth its cost.** The owner's words: "[The reviewer] likes to over-engineer and expand scope. It's remarkably useful, but needs constraints. ... audits can continue as long as there is value. IOW, is the results worth the cost? If not, stop, because we've lost the point." Before sending another round, weigh what the last round found (could real input reach it? would a user see it?) against another review run plus a repair round, and say which way it falls.
- **Cross-lineage:** what Claude wrote, a reader from another model family (GPT through Codex, or Gemini) reviews; what such a reader wrote, Claude reviews.
- **Every brief, to any reader, opens with what done means and the main path - the user's task from what they ask for to what they get back, in the owner's words where the record has them - and carries the bar below and the *Finding weights* paragraph below, both copied as they stand:** a finding about what the PR does is weighed by the bar; every other finding HOLDS only when someone would decide differently because of it; otherwise it is a NOTE, and a pass whose findings are all NOTEs approves. A reader handed no main path names the task itself; one who disputes it shows the task in the owner's requirement or a test, and weighs by that.
- **The bar is the change, weighed whole.** A finding about what a PR does holds a merge only when a user is worse off with it merged than without it: the user's task fails on the main path, or the PR does not do there what it promises (its CHANGELOG entry, its commit message); or the PR costs its users more than it gains them, weighing how likely and how bad together - who is hurt, how often, how badly and what they must do to recover, against who gains and how much. Harm a user cannot undo by trying again (a wrong figure that looks right, a session lost) weighs heaviest, with its likelihood written down as what a user must do to reach it, and is never held because it is conceivable. Count how often users reach the trigger and how often it then fails, or estimate both and write the estimates down; where two fair estimates would decide it differently, it holds and the author puts the choice to the owner. A main-path failure the reader could have run and did not holds until it is run; one that cannot be run on the review machine is weighed on its evidence. Anything else - an edge case, a rare race, a refinement - is a NOTE with a `docs/deferred.md` entry, and so is harm `main` already does as often and as badly that the PR does not promise to cure.
- **No count of rounds ends an audit; a fix that needs another mechanism does.** A round is one returned one-pass review of a frozen head. The first round hunts; later rounds verify the fix and report what they come across. No fix for a behavior finding until it has a witness - a script its reader left, the case run by the author, or, where it cannot be run on the review machine, the frozen lines that show it - and before each rebrief, rerun every witness left for this PR at the new head, or reread those lines there, and quote what each showed. Each rebrief says what the last round established, what the next must verify and what it costs; when it can name nothing established, stop, and a hold still open is cut or brought to the owner as below. From the second round on, each fix brief names the design flaw the fixes work around (or says there is none). A hold on what the last fix introduced is closed by taking that out, correcting a line of it, or the reader's own words - never by another mechanism on top of it. A fix that replaces the mechanism under review is a redesign: it ends the audit, and the replacement gets a fresh design review before it is built into the PR. When closing a hold would take another mechanism, stop: take out the part that will not settle and record it in `docs/deferred.md`, or bring the owner one screen - what will not settle, what can be cut, what another round costs - and let him answer cut, continue or reframe.
- **One Gemini review at a time, and it answers one narrow question, never a whole PR.** Two whole-PR reviews run together used up the Gemini quota before either finished.
- **A review round that is owed is written here, with where its report will land, until the report is back,** so a session that ends mid-review leaves the next one a handle.
  - **Owed now:** none. PR #17's audit (this section's bar and stop, ported from genai-mil) ended with Sol's round 3, `VERDICT: APPROVE`, `C:/work/jobs/ctop-auditbar-sol/final3.md` (round 1 `final.md`, OBJECT 7 holds; round 2 `final2.md`, OBJECT 3 holds, all in lines the round-1 repair added). PR #16's audit (peek's CACHE USE line) ended with Sol's round 2, `VERDICT: APPROVE`, `C:/work/jobs/ctop-pr16-prelim/final3.md` (round 1 `final2.md`, the preliminary skim `final.md`, in the same folder). PR #15's audit ended with Sol's round 2, `VERDICT: APPROVE`, `C:/work/jobs/ctop-pr15-prelim/final3.md` (round 1 `final2.md`, the preliminary skim `final.md`, in the same folder). (Before it: PR #13, the Linux/macOS mouse, was closed unmerged on the owner's word on 30 Nov 2026, after Sol's round 2, `VERDICT: OBJECT (9 HOLDS)`, `C:/work/jobs/ctop-mouse-round2/final.md`; its commits stay at `refs/pull/13/head`. PR #12's audit ended with Sol's round 9, `VERDICT: APPROVE`, `C:/work/jobs/ctop-pr12-round9/final.md`.)
- **Finding weights** (the paragraph each brief carries): "Weigh a finding about what the PR does by the bar in the brief. Weigh every other finding by the decision it changes, regardless of edit size. Weigh it HOLDS when you can name who would decide what differently because of it as it stands: a wrong verdict, behavior or outcome for a user or maintainer, a false instruction, closure condition or claim a session would follow, or a promise that fails. A true finding is a NOTE when you can name no such decision, as with wording, placement, style or a citation that still lands on the passage it means. One word that reverses a claim is HOLDS. A finding you cannot weigh is HOLDS. Only a HOLDS finding is an objection, and a pass whose findings are all NOTEs approves. Each reader alone can re-weigh its own finding; the author may argue a finding's weight once."

## Design refactor (done)

The design refactor the owner chose, `docs/refactor-plan.md`, landed as five PRs (#5, #8, #9, #10, #11). The review's steps the owner did not take are D31 in `docs/deferred.md`.

## Known problems

Known problems left in place on purpose, each with where it came from, where it is, and what would fix it, are in `docs/deferred.md`, with what is not yet checked. Add to it when a problem is found and not fixed.

## Flaky tests

Each has failed once or a few times and passed on rerun, with no code change. When one fails: rerun the job, and add a line here if it is a new one.
- **`Integration.Tests.ps1`, 'lists the whole history at keep ∞':** waits 30 s for all 300 gone rows; a slow runner showed 266/300. Inference: the wait is tight. Fix: a longer wait.
- **`Integration.Tests.ps1`, 'costs about the same with 300 gone rows as with the screenful that is visible':** the 300-row median landed exactly on the limit, 1.5 × the screenful's median. Inference: a limit set from one noisy median. Fix: a margin that does not scale with one fast median.
- **`Process.Tests.ps1`, 'ends a hung parent and its child together' (Windows PowerShell 5.1):** the parent was still alive after the test's 500 ms wait. Cause not known.
- **`Cline.Tests.ps1`, 'counts a changed ended conversation as still to read when there is no time for it, and reads it on a later call' (PowerShell 7):** expected 2, got 1. Inference: the test's time budget is tight on a loaded machine. It failed again in a full PowerShell 7 suite run on `cache-share-peek` (1 Dec 2026, `ClinePending` 0 where above 0 was expected), then passed 2 of 3 runs of its file alone, the third failing with expected 2, got 1.
- **`Copilot.Tests.ps1`, 'lists the chats VS Code has open lately as live, with their state' (Windows PowerShell 5.1):** COST `-` instead of `$1.50`. Cause not known. It also failed with STATE `idle` instead of `stalled` in a full 5.1 suite run on `refactor/3-bad-record` (29 Nov 2026); run 12 times in one fresh 5.1 process, on `main` and on that branch alike, it failed on the first run and passed the other 11, both times. It failed again with STATE `idle` instead of `working` in a full 5.1 suite run on `refactor/5-feeds-and-pricing` (30 Nov 2026); run alone four times in each of four fresh 5.1 processes, two on `main`'s `ctop.ps1` and two on that branch's, it failed on the first run in every process and passed the other three. Inference: something on a process's first run, not this test's timing alone.
- **`Copilot.Tests.ps1`, 'peeks and gives a contact block, with dollars and the credits behind them, and no resume command' (Windows PowerShell 5.1):** `MethodException: Cannot find an overload for "op_Subtraction"` in `New-CopilotRow`, once in a full suite run on `refactor/3-bad-record` (29 Nov 2026); it passed three reruns there and three on `main`. Cause not known.
- **`Integration.Tests.ps1`, 'shows the question in LAST ACTION and its choices in peek' (debian:12, PowerShell 7.6.10, Expect):** it expected the question's second choice (`2. Postgres: Matches production`) and the screen showed the question and its first choice only, on `main`'s CI run 45330088556 at `a785237`, the merge of PR #2 (24 Nov 2026); the failed job passed on rerun at the same commit (29 Nov 2026). Cause not known. It failed again on rockylinux:9 in PR #5's run 46295649511 (29 Nov 2026) and passed on rerun.
- **`Integration.Tests.ps1`, 'cost about what ASCII titles do (a screenful of Hebrew or Chinese titles, frame median)' (ubuntu:22.04, PowerShell 7.7.0, Expect):** a frame median of 111 against a limit of 103, in PR #5's run 46295649511 (29 Nov 2026); passed on rerun. Inference: a limit relative to one noisy median, as with the 300-gone-rows test.

## CI cost

Don't run CI on a push whose code is already known to build (notes only, for example): put `[skip ci]` in the commit message, check that no run started, and cancel one that did.
