---
reviewed_at: 2026-12-01T13:06:15+05:30
branch: coach-parity-l3d-i
review_type: b-pass
staged_against: f9583a87
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on main...f9583a87, the CI-green head of PR #378; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, guard_without_its_mirror, writer_reader_drift, prompt_contract, record]
findings_count: 11
verdict: accepted
verdict_note: no P0/P1; 9 findings from three seats (one real defect: a week start not checked to be a Monday) and 2 from the delta seat on 48231be7, each closed or verified clean; the delta seat's one surviving non-equivalent mutant is red after a test-only fold
---

# B-pass review - coach/app one rule, Landing 3d-i (every coach tool date is a real day)

Scope: PR #378 at `f9583a87` (CI green). Plan `docs/plans/2026-12-01-coach-parity-l3d.md` (3d-i); record
`docs/plan-reviews/coach-parity-l3d-i.md`; closure `docs/audit/coach-parity-l3d-i.closure.yaml`; diagnose `b4d2e6`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `f9583a87`; each brief carried the discipline
preamble, the recorded decisions, the author's six mutants and an exhaustive command list). Reports saved to the
scratchpad as they arrived (`l3d_i/bpass_ab_reports.md`).
- **Seat A (the nine fields and their readers):** 13 mutants, 4 survived (2 of them near-equivalent, 1 equivalent on
  a UTC server).
- **Seat B (`invalidArgsDetails`, the declarations golden, the test itself):** 6 mutants, 1 survived.
- **Seat C (records, missed fields, queued intents):** 4 mutants, all killed (one only by the golden).

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P2 | the regex anchors were unpinned (`ISO_DATE` unanchored survived: a date followed by a time passed the shape check) | FIXED: trailing time / space and a leading space in the malformed test for every field; direct `isRealCalendarDate` cases; N1, N2 red |
| A2 | A | P3 | a non-leap Feb 29 was never refused in a test; month / day clauses each survive | FIXED: 2026-02-29 and 2027-02-29 in every field's impossible list; the single-clause mutants are EQUIVALENT (N7, N8; reasoning in the diagnose) |
| A3 | A, C | P2 | `rescheduleWeek.weekStart` "must be a Monday" was not checked; the planner reads seven days from it as the Monday, so a Wednesday spans two weeks | FIXED: `isMondayIfRealDate` / `MONDAY_MESSAGE` in `iso_date.ts`, a second refine on the field (an impossible day still gets one issue); N4, N5, N6 red |
| B1 | B | P2 | `invalidArgsDetails`'s path join for a nested / indexed / empty path was unpinned (`join("/")` survived) | FIXED: hand-built issues test; N3 red |
| B2 | B | P3 | five fields' shape message changed from zod's "Invalid" to "must be YYYY-MM-DD", not stated | FIXED: stated in the diagnose (intended; declarations unchanged) |
| C1 | C | P3 | three writer lines in the diagnose cited the wrong line | FIXED: 24 / 32, 17, 28 (re-measured; rescheduleWeek's moved to 17 with the new import) |
| C2 | C | P3 | the `switch_goal_diff.dart` reader had no path | FIXED: full path |
| C3 | C | P3 | record `bpass: pending` and the closure's commit placeholder | FIXED in the delta-seat commit (verdict and SHA) |
| C4 | C | P3 | the omitted-field tests cannot tell refine-before-optional from `.optional().refine(v => v === undefined \|\| ...)`; only the golden can | VERIFIED: the golden is the placement pin (seat C's mutant reddened it), stated in the diagnose |

Noted, not findings: years 0000-0099 are refused (`Date.UTC` maps them to 19xx; no real flow); intents are not persisted
(1 h TTL, `build()` returns `[]`), so an impossible date already queued cannot outlive the deploy hour.

## Mutants after the folds

N1-N6 red; N7, N8 equivalent (see the diagnose). The original six author mutants still red on the fold commit.

## Delta seat

One fresh context-blind seat on the fold commit `48231be7` (worktree `bpass-l3di-d`): no P0/P1/P2.

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P3 | `MONDAY_MESSAGE` text unpinned (`MONDAY_MESSAGE = REAL_DATE_MESSAGE` survived: the model would be told the wrong reason) | FIXED (test only): the literal text asserted; the same mutant re-run is red (1) |
| D2 | P3 | `getUTCDay` vs `getDay` survives | VERIFIED: equivalent on a UTC host (the Edge runtime and this VPS); the weekday of a written date is the same in Dart and `Date.UTC` |

Also equivalent, recorded: the two refines' order swapped (they never both fire: decision D1). Checked clean by the seat:
no other tool, prompt or snapshot key gives the model a non-Monday week start (`week_start` in the snapshot is
`DaySwapRules.mondayOf`).

## Tuning entry
- **2026-12-01** - blast-radius platform - 9 findings; 0 false_alarm; tuning: two seats independently reported a
  description-only constraint ("must be a Monday") as out of scope, and it was a real defect once the app reader was
  read: a seat brief for a schema change should ask "does every constraint the description states have a check, and
  what does the app reader do with a value that breaks it"; a malformed-input sample that also fails an unanchored
  regex ("30-02-2026") cannot pin the anchors: use trailing / leading text.
