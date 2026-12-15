# Refactor plan

From Astra's (Codex, `gpt-6.2-astra`, high effort) design review of `ctop.ps1` at `a785237`, weighed by Claude on
29 Nov 2026. The owner chose six of its twelve steps, as these five (review steps 3 and 4 are merged into step 5),
in this order (29 Nov 2026). Each lands as its own PR, audited as usual. Line numbers are for `a785237`. Steps the
review proposed and the owner did not take are D31 in `docs/deferred.md`.

**The review is the specification:** `docs/design-review.md`, kept in full. Each entry below is a summary; a step is
done when its review step's conditions hold (what it must preserve, its guards and its acceptance cases), not only
the summary's. Where the two differ, the review wins, except for the owner's decisions recorded here.

The shared flaw, in the review's words: "consumers repeat a decision another part of ctop already has enough
information to make." Each step gives one decision one authoritative result. A step that only moves code without
removing a duplication or a failure class is out of scope.

## 1. Row-cache keys: exact text, bounded size (XS)

- **What:** `$script:RowCache` (`ctop.ps1:5075`) compares keys without letter case, so a case-only rename shows the
  old spelling (D30). Cline, Copilot chat and Copilot CLI rows put the whole last reply in `Last` (`:2754`, `:3098`,
  `:3656`), so each key carries it (D28).
- **Done when:** the cache compares ordinally; `Last` is cut with `Limit-Chars` to 120 characters (as D28 proposes),
  `LastFull` stays whole for peek and hover. Tests: a case-only rename redraws; a long reply's row key is bounded; and
  `(Get-HoverParts $r 'LAST ACTION').Value` is the whole reply (the value, before the hover box clips it to the window).
  Review step 11.

## 2. Column meanings as data (S): review step 8

- **What:** hover finds each column's meaning by walking `Show-Help`'s syntax tree, testing character offsets 14 and
  17 and evaluating a line's code (`ctop.ps1:5825-5838`).
- **Done when:** one ordered list of (name, source, meaning) feeds both `Show-Help` and hover; the tree walk, the
  offsets and the evaluation are gone. Guarded by `tests/Hover.Tests.ps1:24-46`; compare help's text before and after.

## 3. A bad value costs one record, not ctop (S-M): review step 1

- **What:** unguarded casts on agent files (D27) end ctop through its one top-level `catch` (`ctop.ps1:6641`). The
  Copilot CLI reader adds to its totals before a later cast can throw (`:3625-3630`).
- **Done when:** each such record is applied whole or not at all; a rejected record is traced and not re-read; other
  sessions keep showing. Test: a bad record between two good ones, both runtimes, totals equal the two good ones.

## 4. One rule for session text (S): review step 2

- **What:** four cleaners: `Protect-TerminalText` (output, keeps ctop's own colors), `Remove-EscapeSequences` /
  `Get-PlainView` (peek, closed list), the same regex copied in `Get-ContactText` (`:2244`), `Clean` (cells) plus
  hover's own C1 step (`:6020`). `tests/Hover.Tests.ps1:78` currently expects leftover `31m` text.
- **Done when:** session text is made plain once, before layout, by one function every view uses; the copy, the
  hover step and the recursive row copy are gone; `Protect-TerminalText` stays as the output guard.

## 5. One list of feeds, and one model id for pricing (M): review steps 3 and 4

- **What:** each non-Claude agent is wired in by hand at the poll loop (`:6136-6138`), row building (`:4574`), peek
  (`:5185-5187`), contact (`:2294`) and snapshot. This caused the `-Snapshot` Copilot CLI gap and the missing
  `copilot --resume`. Both Copilot readers price by the display name (`:3025`, `:3511`): D19.
- **Done when:** Cline, Copilot chat and Copilot CLI are entries in one ordered list (agent tag, poll, pending
  state, row builder, peek builder, resume command) that the poll loop and snapshot enumerate; Claude Code keeps its
  own path. Pricing uses one id form for every agent: **the owner's D19 decision (29 Nov 2026)** is the model id
  with the vendor prefix dropped and `claude-` kept (`copilot/claude-opus-5-5` -> `claude-opus-5-5`), the form
  Claude Code rows already use, for table-priced usage only (Cline reports its own recorded cost). MODEL still shows
  the short name. `-PricingFile`'s help says which id rules see,
  and the CHANGELOG entry says that a rule anchored on the short form (`^opus-5-5`) no longer matches a Copilot row
  whose id carries `claude-`.
