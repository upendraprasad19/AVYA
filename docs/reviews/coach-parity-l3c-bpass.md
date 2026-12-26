---
reviewed_at: 2026-12-01T13:01:32+05:30
branch: coach-parity-l3c
review_type: b-pass
staged_against: 698b97be
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on main...698b97be, the CI-green head of PR #377; one delta seat on the fold commit)
lens_set: [writer_reader_drift, test_passes_for_wrong_reason, guard_without_its_mirror, ist_date_handling, prompt_contract, kill_switch_wiring, record]
findings_count: 17
verdict: accepted
verdict_note: no P0/P1; 15 findings from three seats and 2 from the delta seat on fa5647e1, each closed or verified clean; the delta seat's surviving mutant is red after a test-only fold
---

# B-pass review - coach/app one rule, Landing 3c (the coach is told what its last plan changes really did)

Scope: PR #377 at `698b97be` (CI green). Plan `docs/plans/2026-12-01-coach-parity-l3c-recent-actions.md`; record
`docs/plan-reviews/coach-parity-l3c.md`; closure `docs/audit/coach-parity-l3c.closure.yaml`; diagnose `a7e3c9`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `698b97be`: `bpass-l3c-a`, `-b`, `-c`; each
brief carried the discipline preamble, the recorded decisions, the author's 40 mutants so the seat aimed elsewhere,
and an exhaustive command list: file reads, read-only git, named test files, no scripts, no network, no database).
Every report was saved to the scratchpad as it arrived (`l3c/bpass_{a,b,c}_report.md`).
- **Seat A (the client record):** every list type by every outcome traced against the card; races, owner, Clear,
  midnight; 9 mutants, 3 survived.
- **Seat B (the snapshot):** every `buildAiContext` caller and the push path; the trim; `istDateTimeStr`; the
  registry and contract docs; 11 mutants, 4 survived.
- **Seat C (the server and docs):** both proxies' wiring, prompt safety, the addendum vs the app's result names,
  the docs; 11 mutants, 6 survived.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P2 | `minutes_ago`'s clamp at 0 unpinned (a clock stepped back would send a negative age; RV7 green) | FIXED: test "a clock that stepped back never sends a negative minutes_ago"; mutant A7 red |
| A2 | A | P2 | the 120-rune cap on `error` unpinned (RV9 green; the "error dropped" mutant did not prove the bound) | FIXED: test "the error text is cut at 120 runes"; A9 red |
| A3 | A | P3 | the 24 h window boundary (`<`) unpinned (RV8 green) | FIXED: test "an entry exactly 24 h old is outside the window"; A8 red |
| A4 | A | P3 | `reject` recorded `declined` for a `pending` card already past its hour but not yet swept, which the user could no longer apply (`confirm` refuses it) | FIXED: `declines` = `intent.isActionable`; test "dismissing a card past its expiry records nothing"; A10 (the old status-only rule) red |
| A5 | A | P3 | the brief named results `partial` / `not_applied` | VERIFIED CLEAN: a brief error; the code's six names and the addendum's agree (Deno test compares the sets) |
| B1 | B | P2 | `istDateTimeStr` DATE double shift survived (no case in the IST evening, 18:30-23:59) | FIXED: 19:00 and 23:59 IST cases; B1 red |
| B2 | B | P2 | newest-first not pinned at the snapshot (reversing survived) | FIXED: test "the snapshot lists the newest action first" through `buildAiContext`; B2 red |
| B3 | B | P2 | "counted in the budget" not pinned (emitting after the trim survived; test s used a hand-built map) | FIXED: test "recent_actions is counted in buildAiContext's own budget" (fixture just under 8,500 without entries, three max-size entries, output <= 8,500 with the entries); B3 red |
| B4 | B | P3 | `_getRecentActions` was inserted between `_getThisWeekWorkouts`' doc and its method | FIXED: moved above, each doc on its own method |
| B5 | B | P3 | `t.toLocal()` for `istDateOf(t)` passes under TZ=Asia/Kolkata (CI's zone) | VERIFIED: equivalent under IST by construction; the same mutant run under TZ=UTC fails 2 tests, and the clean file passes under TZ=UTC (recorded) |
| B6 | B | P3 | `docs/snapshot_contract.yaml` says it lists every emitted key; `recent_actions` (never pushed) is absent | FIXED: header note naming the never-pushed chat-only key (and the null-aware `hold`, `plan_status`) |
| B7 | B | P3 | margin note: `recent_actions` (about 1.1-1.2 KB) is never trimmed | VERIFIED: B3's test proves `buildAiContext` stays within 8,500 with three maximum entries; the 10K compaction is test s |
| C1 | C | P2 | the proxy wiring was pinned by call ORDER only: an argument swap, `true` for the rule, an inverted switch read, `|| true` and a hard-coded log value survived (6 mutants) | FIXED: the per-request wiring is ONE pure helper `recentActionsAddendumFor(ruleOn, snapshot, get)` (reads the switch once, checks the snapshot, returns text and both flags), tested behaviourally; each proxy's exact call text, the log interpolation and the absence of the raw calls are pinned; C1-C9 red |
| C2 | C | P3 | `supabase/functions/CLAUDE.md` read as if both proxies log the two flags | FIXED: "ai-proxy logs ... in its size line, ai-media-proxy logs neither" |
| C3 | C | P3 | `hasRecentActions` true for `[1]` / `[null]` | FIXED: needs one entry that is an object with a string `result`; C8 red |

Noted, not findings: `CoachActionLog.now` is the real clock, not the dev time-travel clock `nowWall()`; write and read
use the same clock (dev panel only). Seat B ran one empty heredoc outside its list (a no-op, no file touched).

## Mutants after the folds

All on the fold commit, each applied once (count checked), the file restored after each:
- Server (`write_claim_prompt_test.ts` and its two siblings): C1 media `ruleOn` -> `true`, C2 media snapshot forced,
  C3 helper switch inverted, C4 media text always, C5 ai-proxy `ruleOn` -> `true`, C6 log `present` hard-coded, C7
  helper ignores `present`, C8 `hasRecentActions` length only, C9 helper reads the real env: all red (1 each).
- Client (`coach_recent_actions_writer_to_reader_test.dart` + provider test): A7 clamp removed, A8 window `<=`, A9 cap
  1100, A10 old reject rule: all red. B1 date double shift, B2 reversed, B3 emit after the trim: red. B4 `toLocal`
  under TZ=UTC: 2 red (equivalent under TZ=Asia/Kolkata, stated).

## Delta seat

One fresh context-blind seat on the fold commit `fa5647e1` (worktree `bpass-l3c-d`): no P0/P1/P2.

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P3 | `reject`'s tests covered only the unswept expired card; a rule widened to every status but executed / rejected (expiry kept) went red on one test only | FIXED (test only): cases for `expired`, `confirming` and `executing` cards record nothing; that mutant re-run is red (3) |
| D2 | P3 | the exact log pin is string-brittle (`present && true`, equivalent, goes red) | VERIFIED: kept on purpose (seat C's hard-coded-log mutant needs the exact pin) |

Checked clean by the seat: the switch is read once per request inside the helper in both proxies, never at module
load; no other `recent_actions` use in either proxy; ai-proxy's size log follows the call on every chat turn; the three
`reject` callers are DISMISS taps; the budget and newest-first tests see what they claim.

## Tuning entry
- **2026-12-01** - blast-radius platform - 15 findings; 0 false_alarm; tuning: a handler wiring pinned by the ORDER of
  call names lets argument swaps, inverted switch reads and hard-coded log values through (6 survivors in seat C), so a
  brief for any proxy change should ask the seat to mutate each ARGUMENT and the switch definition, and the author
  should put per-request wiring in one pure helper with exact call-text pins; seat A's three surviving bounds (a
  clamp, a cap, a strict `<`) show that a "dropped" mutant never proves a bound: every bound gets its own case; seat
  B's IST-evening date shift is the OI-494 double-shift class again, so a new IST formatter needs an 18:30-23:59 IST
  case.
