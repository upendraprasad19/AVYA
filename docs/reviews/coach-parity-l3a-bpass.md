---
reviewed_at: 2026-12-01T09:42:00+05:30
branch: coach-parity-l3a
review_type: b-pass
staged_against: 225199c2
blast_radius: account
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on origin/main...225199c2, the CI-green head; one delta seat on the fold commit)
lens_set: [writer_reader_drift, guard_without_its_mirror, asserted_fixture_value, test_passes_for_wrong_reason, ist_date_handling, provider_lifecycle, registry_range]
findings_count: 16
verdict: accepted
verdict_note: no P0/P1; 16 findings (15 from three seats, 1 from the delta seat), every one closed or verified clean; the delta seat's P2 is closed by a test with its mutant red
---

# B-pass review - coach/app one rule, Landing 3a (the coach is told the schedule as the app shows it)

Scope: PR #375 at `225199c2` (CI green, plan-generator sweeps ran). Plan
`docs/plans/2026-12-01-coach-parity-l3a-schedule-as-shown.md`; record `docs/plan-reviews/coach-parity-l3a.md`;
closure `docs/audit/coach-parity-l3a-bpass.closure.yaml`.

Seats (all fresh, context-blind Sonnet; each brief quoted the recorded decisions, listed the author's own mutants so
the seat aimed elsewhere, and carried an exhaustive command list: file reads, read-only git, named test files, no
scripts, no network, no database). Seats A and B each mutated in their own detached worktree (`l3a-review-a`,
`l3a-review-b`); seat C was read-only.
- **Seat A (the coach snapshot).** `today_workout` / `yesterday_workout.name`, `weekly_sessions`, the lookahead,
  `week_label`. 4 mutants: 1 killed, 3 survived (findings A1 to A3); one finding by reading (A4); one equivalent (A5).
- **Seat B (the strip rule, the provider, the visible widget).** 9 mutants: 5 killed, 3 survived (findings B1 to
  B3), 1 equivalent (`isToday: false` in the provider: `isPast` is already false for today); one stated exposure
  checked (B4).
- **Seat C (citations and records).** Mapped all 24 structured registry cites of the four moved files through the
  diff hunks: all correct. Seven stale cites or counts in docs (C1 to C6).

No P0 or P1.

## Findings

| # | Sev | Lens | Finding | Outcome |
|---|---|---|---|---|
| A1 | P2 | test_passes_for_wrong_reason | `today_workout.name` null rule tested only for `moved` today; `dropped`, and yesterday, untested (M5 survived) | fixed: one test per terminal status, today and yesterday; M5 red |
| A2 | P2 | ist_date_handling | `weekly_sessions`' 7-day loop on `nowWall()` untested under a test clock (M11, `DateTime.now()`, survived) | fixed: a case on a fixed IST day the real clock is not; M11 red |
| A3 | P2 | asserted_fixture_value | the legacy `?? ex['name']` fallback never exercised (M1 survived) | fixed: verified no writer stores `name` alone (the generator, `_normalizeExercises` and the restore, `sync_workout.dart:2098-2099,2711-2712`, store both); a hand-built legacy row pins it; M1 red |
| A4 | P2 | guard_without_its_mirror | two days with one title but different exercises became ONE session carrying the first day's list | fixed in code: one session per distinct day (title AND exercise list); test; the grouping-by-title mutant red. Docs amended (contract, naming, CLAUDE.md, record, closure) |
| A5 | P3 | test_passes_for_wrong_reason | `isToday: i == 0` cannot change the result when `isPast` is false (equivalent mutant) | verified clean: kept, it states the day to the one rule |
| B1 | P2 | guard_without_its_mirror | the pre-onboarding dot had no widget test (M1 survived) | fixed: a row from the real pre-onboarding writer shape; dot asserted, dash absent; a plain rest day keeps the dash; M1 red |
| B2 | P2 | guard_without_its_mirror | today's planned dumbbell and a future planned day untested (M3 survived) | fixed: both asserted; M3 red |
| B3 | P2 | test_passes_for_wrong_reason | no test taps a cell; the row a tap hands to the day sheet unpinned (M9 survived) | fixed: a tap asserts the date and the row's `workout_name` / `status`; M9 red |
| B4 | P3 | provider_lifecycle | the strip now refreshes only on `calendarWeekProvider` invalidation | verified clean: a background restore invalidates it (`invalidateOnBackgroundRestore` -> `invalidateOnRetry`, `home_screen.dart:168`); the cited `day_detail_sheet.dart:339` is a comment, not a write |
| C1 | P2 | registry_range | diagnose reader cites 1510 / 1246 / 1364 / 198 stale | fixed: 1523 / 1256 / 1377 / 199. The seat's fifth cite (`home_provider.dart` line 95) is correct (line 95 is the `calendarDayStatusOf(` call): false alarm |
| C2 | P3 | record | OI-548 cites `1361,1754` and `workout_repository.dart:945` stale | fixed: `1371,1774` (after the fold) and `947`; the OI-390 cite `1361-1376` on another line left alone |
| C3 | P3 | record | "26 rows" in the closure and the record | fixed: 31 |
| C4 | P3 | record | closure commit placeholder `coach-parity-l3a@l3a-amendment` | fixed: `c3a366cd` |
| C5 | P3 | missing_file | the record cites this review before it existed | fixed by this file |
| C6 | P3 | record | "17 changed paths" | fixed: 23 (re-measured: account) |

The registry range of `_getCurrentPlanSummary` grows with the A4 fold: 1523-1583 -> 1523-1590 (re-measured from the
method's signature and closing brace).

## Mutants after the folds

| Mutant | Tests red |
|---|---|
| A-M5 a dropped day still named | 1 |
| A-M11 the week on the device clock | 1 |
| A-M1 the legacy `name` fallback removed | 1 |
| A-F4 sessions grouped by title only | 1 |
| B-M1 no pre-onboarding mark | 1 |
| B-M3 no today dumbbell | 1 |
| B-M9 a tap passes no row | 1 |

Each applied once (marker count 1), run against its test file, the file restored and its sha256 checked.

## Delta seat

A fresh Sonnet seat reviewed the fold commit 6dad1086 (CI-green; diff `225199c2..6dad1086 -- lib test`) in a detached
worktree. Baseline 19/19 green in its tree. No P0 or P1. Its mutants, all applied (marker count 1) and restored (sha256
equal): key by title only (1 red), key by title and exercise COUNT (1 red), the legacy `name` fallback removed (1 red),
the strip's joined-later dot off (1 red), the tap payload nulled (1 red). Readers of `weekly_sessions`: none in `lib/` or
`supabase/functions/` (prompt pass-through only); at most 7 entries, as before; `current_plan_summary` is never trimmed.

- **D1 (P2, test gap) - closed.** Nothing pinned that sets and reps are part of the key: a key of title and exercise
  NAMES would pass. New case "same title and exercises with a different prescription are two sessions" (a heavy and a
  light Legs day of one lift). Mutant: the key built from title and exercise names only -> 1 red (that case); restored,
  sha256 equal. 16 tests green under Asia/Kolkata.
- Two nits, no change: the int-versus-double split of an identical prescription (`3` vs `3.0`) only adds an entry, no
  writer produces both; the first-seen order assertion depends on `_day(i)` being `nowWall() + i`, which it is
  (`_day` in the test file).

The D1 fold is a test only, so no second delta seat.

## Tuning entry
- **2026-12-01** - blast-radius account - 15 findings; 1 false_alarm (a line cite called blank that is the cited call; ask seats to quote the line's text with every "stale" cite); tuning: the seats again found every survivor outside the author's mutant list, so listing it stays; new: a seat that mutates a WIDGET should be asked which of its states (each branch of the indicator, a tap's payload) no test can see, because the author's widget test asserted only the cells the change was about.
