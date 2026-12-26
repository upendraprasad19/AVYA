---
reviewed_at: 2026-12-03T13:49:09+05:30
staged_against: cd798d9ea (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats, context-blind: seat A the client code lenses, seat B mutation in its own isolated worktree of cd798d9ea, seat C the server half and the contract records)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 11
verdict: accepted
verdict_note: no P0 or P1 from any seat; seat B's two P2 and every P3 folded or answered (diagnose docs/diagnoses/2026-12-03-coach-pr-readers-one-rule-4b8d2e.md, section "B-pass (PR 410, three seats on cd798d9ea) and its fold"); founder standing authorisation for the coach-parity board (pushes, merges, deploys)
---

# Code Review (B-pass) - OI-538 Landing 4e-i-b2a-ii, PR #410

CI on PR #410 was green on `cd798d9ea` (full suite, sweeps ran) before the seats were dispatched. No seat found a P0
or P1: the ON paths never read the stored flag, OFF is origin/main's output, the push reads one entry inside its
window. Seat B ran 22 mutants of its own (18 red, 4 green) and one boundary gap; the fold pinned all five. The fold
re-ran the coach readers file (42), the PR value parity suite, the morning-alert Deno suite (46) and
`_shared/pr_value_test.ts`, whole-project analyze and the gate loop.

## Seat A (client half)

### Finding A1 - P3 - writer_reader_drift (Dart vs TS parity)
- **file:line:** `lib/core/services/workout_read_service.dart` `aggregateDistanceKm` vs `supabase/functions/_shared/pr_value.ts:115-124`
- **claim:** after the build's totality fix, an overflowing distance sum gave 0 in Dart and Infinity in TS (ruling (c): a difference is a defect).
- **status:** accepted, folded. Dart is now the port's rule exactly (`roundToDouble`, Infinity on overflow, a non-finite value is none; it also removed a pre-existing int64 clamp of `round()` past 9.2e18 km). Pinned on both sides; the snapshot omits a non-finite `distance_km`. Mutants M30, M31, M32 red.

### Finding A2 - P3 - doc hygiene
- **file:line:** `ai_snapshot_builder.dart` `snapshotLoggedExercise` doc block
- **claim:** the `[isPr]` paragraph sat after `@visibleForTesting`, detached from the method.
- **status:** accepted, folded (annotation moved below the doc block).

### Finding A3 - P3 - test name
- **file:line:** `test/ai_coach/closeout_snapshot_keys_test.dart:41-48`
- **claim:** the repointed "(rule OFF)" test sets the switch itself; checked benign (per-test Hive).
- **status:** no action.

## Seat C (server half and records)

### Finding C1 - P3 - test coverage
- **file:line:** `supabase/functions/morning-alert/handler_test.ts` (the wiring case)
- **claim:** only the window's lower edge was wired end to end.
- **status:** accepted, folded: a PR dated today stores no line.

### Finding C2 - P3 - copy
- **file:line:** `supabase/functions/morning-alert/message.ts:101`
- **claim:** "recently" for a PR up to 7 days old.
- **status:** no change: the window is 7 days, "recently" is accurate for it.

### Finding C3 - P3 - guard_without_its_mirror
- **file:line:** `message.ts` `generateFreeAlert(..., yesterdayIST?)`
- **claim:** a caller omitting the argument silently loses the line.
- **status:** no change: the plan's recorded choice (seven old call shapes), safe direction, pinned at two and three arguments.

## Seat B (mutation, 22 mutants, 4 green)

### Finding B1 - P2 - guard_without_its_mirror
- **file:line:** `message.ts:32` `recent[0]`
- **claim:** `recent[recent.length - 1]` stayed green.
- **status:** accepted, folded: two-entry cases (the first named; a first outside the window gives no line). T13 red.

### Finding B2 - P3 - guard_without_its_mirror
- **file:line:** `message.ts:37` text `maxLen: 40`
- **claim:** raising it to 200 stayed green.
- **status:** accepted, folded: a 100-character text is capped at 40. T14 red.

### Finding B3 - P2 - guard_without_its_mirror
- **file:line:** `ai_snapshot_builder.dart` `_snapshotPrFlags` catch
- **claim:** `rethrow` stayed green; the "unreadable = unavailable" half had no test.
- **status:** accepted, folded. No box state makes ONLY the rule's read throw (the seat's suggested malformed row breaks `loadAllExercisePRs` first), so the guard was extracted into the pure `snapshotPrFlagsOf(enabled:, build:)` and pinned with a throwing builder. M33 (rethrow) and M36 (the switch ignored, 3 red) red.

### Finding B4 - P3 - guard_without_its_mirror (probably equivalent)
- **file:line:** `_rulePrTimelineSummary` `cur.day.compareTo(day) >= 0`
- **claim:** `> 0` stayed green (one flagged row per name and day by construction).
- **status:** accepted, folded: pinned with two hand-built flagged rows of one name key on one day (the first walked stays). M34 red.

### Finding B5 - P3 - guard_without_its_mirror
- **file:line:** `exercise_pr_flags.dart` `aggregateSetCount(row) <= 1`
- **claim:** `<= 2` stayed green; the two-set boundary was unpinned.
- **status:** accepted, folded: a two-set row with no `sets[]` gives null. M35 red.

## Founder triage notes
Triaged by the session under the founder's standing authorisation for the coach-parity board; every finding is in the
closure ledger `docs/audit/l4e1b2-coach-readers.closure.yaml`.

## Tuning entry
- **2026-12-03** - blast-radius platform - 11 findings; 0 false_alarm; tuning: none to the lens set. Instance for guard_without_its_mirror: a seat's suggested fixture for a defensive catch (a malformed row) also broke an unrelated reader earlier in the same build, so it could never isolate the guard; when no input reaches a guard alone, extract the guard into a pure function and feed it a throwing dependency. Instance for writer_reader_drift: a totality fix on the app side of a ported rule (Dart `aggregateDistanceKm`) must be checked against the port the same day; the fix itself created the divergence, and the parity fixture had no non-finite case.
