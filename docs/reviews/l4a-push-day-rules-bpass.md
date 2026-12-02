---
reviewed_at: 2026-12-01T20:53:08+05:30
branch: l4a-push-day-rules
review_type: b-pass
staged_against: ccee20e9
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on 2c881b4d..ccee20e9, the CI-green head of PR #386; one delta seat on the fold commit)
lens_set: [writer_reader_drift, test_passes_for_wrong_reason, guard_without_its_mirror, wire_format, fail_direction, record]
findings_count: 25
verdict: accepted
verdict_note: three seats; one P1 (the 9 pm list read sent a JS array as a jsonb containment filter, which PostgREST turns into an array literal Postgres rejects, so the push would never have sent; verified at the library source and live), eleven P2 (test gaps, a today-row case the freshness guard missed, an unanchored presence pin) and eight P3; all folded, 19 fold mutants and 4 new SQL mutants red; the delta seat on the fold found five test gaps (three P2, two P3), all folded, its five surviving mutants now red
---

# B-pass review - coach/app one rule, Landing 4a (the evening pushes follow the week strip and the streak walk)

Scope: PR #386 at `ccee20e9` (CI green; `2c881b4d` = the main commit it is merged with). Plan
`docs/plans/2026-12-01-coach-parity-l4.md` (4a); record `docs/plan-reviews/l4a-push-day-rules.md`; diagnose `85e99f`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `ccee20e9`; each brief carried the discipline
preamble, the recorded decisions D-1..D-6, the author's mutants and an exhaustive command list). Reports saved to the
session scratchpad as they arrived (not committed).
- **Seat A (the SQL function and its one reader):** 9 mutants (4 SQL on copies through the docker rehearsal, 3 on the
  reader, 2 against the Dart presence pins), 5 survived. It confirmed the manifest rule, that one bad key cannot raise
  for the chunk (the MATERIALIZED CTEs are load-bearing: `NOT MATERIALIZED` raised `2026-02-30`), the privileges and
  the reader's slice, chunk and page boundaries.
- **Seat B (the two ports and the app-side parity test):** 9 mutants (7 port, 2 on the app's own code), 5 survived. It
  confirmed the parser regex is byte-identical to the SDK's and the skip set equals the walk's two `continue`s.
- **Seat C (the three handlers):** 15 mutants, 10 survived. It found the P1 by reading the pinned postgrest-js source.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| C1 | C | P1 | `listUsersWithWeek` called `.contains("weeks", [monday])` on a jsonb column; postgrest-js 2.119.2 (`index.cjs:1740`) sends an array as `cs.{2026-11-30}`, which jsonb rejects (22P02), so every 9 pm run would fail toward "send nobody"; the fake asserted the array shape | FIXED: `.contains("weeks", JSON.stringify([monday]))`; verified live read-only (`weeks @> '["2026-11-30"]'` matches 5 of 25 plan rows; `'{2026-11-30}'::jsonb` raises 22P02); a wire test drives the REAL supabase-js builder with a capturing fetch and asserts `weeks=cs.["2026-11-30"]`; the fake refuses a non-string; the array mutant reddens both |
| C2 | C | P2 | the cron-log row's markers on the early returns were untested (window-closing's no-planned return carries `schedule_read_failed` / `schedule_rows_empty`; a dropped summary survived); streak-guardian's two early returns omitted `dry_run: true` from the response | FIXED: an optional `logCronEnd` seam in both deps (`const logCronEnd = deps.logCronEnd ?? logCronEndReal`, so every call keeps its literal text for the adoption gate); every return path asserts its row; the two early responses carry `dry_run`; mutants red |
| C3 | C | P2 | `scheduleRowsEmpty`'s `readable.length > 0` clause untested | FIXED: every at-risk user unreadable -> no read, no alarm, a clean cron row; mutant red |
| C4 | C | P2 | the preference, degraded-read and same-day dedup gates had no behavioural test (pre-existing) | FIXED: window-closing (`workout_reminders` off skips, another key does not; degraded read sends nobody; a `workout_window` push today is not repeated, another type is) and streak-guardian (`streak_protection` dedup); four mutants red |
| C5 | C | P2 | the expected Monday came from the handler's own helper; a Monday-from-tomorrow mutant survived Monday to Saturday | FIXED: an optional `todayIST` seam; the oracle is `istMondayDateStr`; a Sunday run reads its own week's Monday and that Sunday's row; mutant red |
| C6 | C | P2 | i-see-you's Saturday gate was source-pinned only (an inverted deep-streak gate and a Friday check survived) | FIXED: `checkFirstInStreakSaturday` moved, unchanged in behaviour, to `i-see-you-callout/saturday.ts` with a `nowMs` / `readDeep` seam; `saturday_test.ts` (Saturday in IST while Friday in UTC, no deep streak, not Saturday, no log today); the default gate pinned; three mutants red |
| C7 | C | P3 | the test suites' `TODAY` is computed at module load, the handler's per request | FIXED: `mkDeps` pins the handler's `todayIST` to the suite's `TODAY` |
| A1 | A | P2 | the Dart presence pins could pass with the protection gone: `SECURITY DEFINER` was also matched by the self-check's RAISE text; `> 100` matched `> 1000` | FIXED: `^SECURITY DEFINER$` (multi-line) and no `SECURITY INVOKER`; numbers anchored `(?!\d)`; the null-argument line, the tiebreak, `week_start <= p_to` and `kv.d >= 1` pinned |
| A2 | A | P2 | the non-array page test was green for the wrong reason (`for...of` throws on `{rows: []}`); a string page iterates and ends the paging with `failed: false` | FIXED: string and empty-string page cases; the dropped `!Array.isArray` guard reddens them |
| A3 | A | P2 | SQL: `week_start <= p_to` -> `<` and `kv.d >= 1` -> `>= 0` survived (no one-day read ending on a listed Monday, the 9 pm push's own shape; no `schedule_2026-11-00` key) | FIXED: cases C13 (a one-day Monday read) and the day-00 key; mutants M18, M19 red |
| A4 | A | P3 | the null-offset guard had no case | FIXED: C14; mutant M20 red |
| A5 | A | P3 | `(user_id, day)` uniqueness relied on Monday `week_start`s, which no schema check enforces: two overlapping listed weeks give two rows and a non-total `ORDER BY` | FIXED: `ORDER BY user_id, day, week_start` (a total order; the later week last, as the app's restore merges listed weeks in `week_start` order and the later overwrites, `sync_sched_weeks.dart`); C15; mutant M21 red |
| A6 | A | P3 | a page cut by a lower `db-max-rows` reads as a short page; paging across calls is not one snapshot | STATED (diagnose): the project's max-rows is the 1000 the page size assumes; a push between pages can only drop a row (quieter) |
| A7 | A | P3 | `->>` turns a non-string JSON value into text where the app would read it as absent | STATED (diagnose): every app writer stores these keys as strings |
| B1 | B | P2 | `streakIsCurrent` never read TODAY's raw row: a completed-early row (finished the day before) is counted by the walk today but not by the stored value, while the strip still draws it planned, so both guardian gates passed and the push quoted N while Home showed N+1 | FIXED: a completed raw today is fresh only when `last_workout_date` is today AND its `completed_at` reads today; fixture cases on both sides (the app's walk is asserted to DIFFER from the stored value via the real completion door run on `completed_on`); a TS-only case for an older `last_workout_date`; three mutants red |
| B2 | B | P2 | the bookkeeping writes `last_workout_date` on every completion but `current_streak_days` only once the restore has settled: the push can quote the previous value | STATED (streak_fresh.ts header, diagnose): not visible in these rows; the next app open rewrites the value |
| B3 | B | P2 | the parse fixture lacked 5-6 digit and signed years, month / day 00 and minute offsets that move the date (four mutants survived) | FIXED: six parse cases, expected values confirmed by the app's own `DateTime.tryParse` + `istDateStr`; three mutants red; the range-edge mutant is unreachable (the app's `istDateStr` throws a RangeError at that edge, so no stored value can be there) |
| B4 | B | P3 | no leftover `paused` row between | FIXED: a case on both sides (the walk differs from the stored value); mutant red |
| B5 | B | P3 | a non-string `completed_at` (the app throws), the JS range edge | STATED: unreachable |
| B6 | B | P3 (Q2) | freeze refills / a null refill stamp can also move the walk | STATED (diagnose, with the freeze-cutoff residual) |

## Delta seat (fresh, context-blind, detached worktree at `16fad747`)

10 mutants on the fold, 5 survived. It confirmed the Saturday move is behaviour-preserving (only the clock argument
changed, same clock by default; one call site), that the new today rule only adds a `return false` (never louder),
that `dartTryParseIstDate` is the parser the strip uses, that every `logCronEnd` call (the catch path too) goes
through the bound local and production cannot take the seams, and that the wire test uses the handler's own
supabase-js URL and version (the bare-string mutant reddens it). Report saved to the session scratchpad (not committed).

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P2 | no case for a completed today with a null / unparseable `completed_at` and `last == today` (a null read as today survived; today's answer, not fresh, is the quieter one) | FIXED: a TS test over the fixture's "last workout is today" case with the stamp removed, blank, junk and out of range; mutant red |
| D2 | P2 | the loader's later-week-wins was pinned only in SQL (an earlier-wins loader survived) | FIXED: two rows for one day in SQL order; the Map holds the second; mutant red |
| D3 | P2 | the catch path's `failed` cron-log row was unasserted in both handlers | FIXED: a throw inside each run -> sanitised 500 with `request_id` and one `failed` row; both mutants red |
| D4 | P3 | the all-logged return's schedule flags were unasserted | FIXED: real and dry run; mutant red |
| D5 | P3 | the IST-Saturday / UTC-Friday test asserted `gte` only (+23 h survived) | FIXED: `lt` asserted; mutant red |

## Mutants after the folds

19 handler / port mutants (the table is reproduced in the diagnose; the scratch copy is not committed), all red; SQL M18-M21
red in the docker rehearsal (C1-C15, M1-M21 all killed).

## Tuning entry
- **2026-12-01** - blast-radius platform - 20 findings; 0 false_alarm; tuning: a hand fake that accepts whatever shape
  the code passes pins the call shape, not the contract. For a PostgREST filter on a jsonb column the seat read the
  pinned library source and found the array literal; the fix test drives the REAL client builder with a capturing
  fetch and asserts the URL, the only layer that can see the wire format. Add to every seat brief that touches a
  query: "check every filter value against the column type at the library source, and prefer a real-builder wire test
  to a fake". Second: a freshness guard over "days after X" must also ask what TODAY's own row does to the walk.
