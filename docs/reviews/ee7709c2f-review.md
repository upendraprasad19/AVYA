---
reviewed_at: 2026-12-26T16:33:28+05:30
staged_against: ee7709c2f30f2480045d4ee0864e3ba594b4dfd9
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, function_exception_swallow, unawaited_no_error_sink, secrets_in_tree]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal
---

# Code Review — ee7709c2f (records-one-unit, OI-761), base 120894d16

No P0, P1 or P2. Five P3. The rule itself held up: 800 random histories (2478 names) gave the same record, unit and day from the Deno port and from the app; 600 random Hive histories gave list and chart peak equal and the newest mark in the listed unit (1446 checks).

## Finding 1 — P3 — writer_reader_drift
- **file:line:** lib/features/ai_coach/services/ai_snapshot_builder.dart:1909 (`cur.day.compareTo(day) >= 0` in `_rulePrTimelineSummary`) and :1993-1998 (the day's pick in `_ruleExerciseHistory`)
- **claim:** On a day on which one name has rows in two units, the coach snapshot's `recent_prs` and `exercise_history` keep the FIRST row walked (Hive key order), while the PR list and the chart take the unit by name (`exercisePrUnitOf`: "so the order of the rows never decides"). The coach then states another record than the app (harm b), and which one depends on a key suffix.
- **verification:** probe test (own copy of the coach-readers test, deleted again): rows `exlog_2026-11-22_a` = 14 reps and `exlog_2026-11-22_b` = 12 kg. Printed: `list=[12 kg] recent=[14 reps] hist=[14 reps]`. The shipped OI-761 test (device_pr_rule_coach_readers_behavioral_test.dart, the new test) uses the suffixes the other way round (`_a` kg, `_b` reps) and so passes by coincidence of key order; `reason: '14 reps are not more than 12 kg'` is true only because kg was walked first.
- **suggested-fix:** in both readers, on the same day prefer the row whose unit is `exercisePrUnitOf`'s (or, when the unit is not known there, the smaller unit name), and add the swapped-suffix case to the test.
- **status:** fixed: both readers take the first unit by name on one day, as the PR list does; the test runs with the rows in both orders.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/badge_service.dart:103 (`countPrDays(prFlagDetailsOf(keyedRows).values.where((f) => f.beaten))`)
- **claim:** No test pins that the badge count is per name and day. The new test asserts `countBeatenPrs(...) == 1`, but only ONE mark is beaten there (the reps row is the first in its unit, so not beaten); `.length` gives 1 as well. The other two callers' tests (assisted_lift_behavioral_test.dart:247, exlog_type_filter_reader_drift_behavioral_test.dart:108) have no two-unit day.
- **verification:** by reading, not run (the coach-readers test is not on my run list): break `return countPrDays(\n        prFlagDetailsOf(keyedRows).values.where((f) => f.beaten));` -> `return prFlagDetailsOf(keyedRows).values.where((f) => f.beaten).length;` leaves every assertion of those three files unchanged. The other `countPrDays` callers are pinned (`total_prs` 2 of 3 marks, and the shared count fixture).
- **suggested-fix:** one case with kilos 10 then 12 and reps 12 then 14 on the SAME later day: two beaten marks, count 1.
- **status:** fixed: the test has two raised records on one day in two units; the break is caught.

## Finding 3 — P3 — blast_radius_mismatch (a false comment on the port)
- **file:line:** supabase/functions/_shared/pr_count.ts:4-9
- **claim:** The header says `prFlagsOf` "flags ONE row per exercise name per workout day, and every PR count the app shows is the number of flagged rows". Since this change it flags one row per name, day and unit, and the counts are `countPrDays`. The next sentence ("equal to the number of flagged rows whenever the cloud holds one flagged row per name and day") is now the normal case for two-unit names, not an odd one.
- **verification:** `sed -n 1,12p supabase/functions/_shared/pr_count.ts`; the new case in pr_count_fixture.json has 3 flags and expected_count 2.
- **suggested-fix:** one sentence: marks are per name, day and unit; the count is one per name and day.
- **status:** fixed: the comment says one mark per name, day and unit, and one count per name and day.

## Finding 4 — P3 — blast_radius_mismatch (a wrong citation)
- **file:line:** docs/diagnoses/2026-12-26-record-compares-unlike-units-f27c60.md:16
- **claim:** the reader `_PrFlagsRun.flagGroupSteps` is cited at line 244; in this tree it is at lib/features/train/services/exercise_pr_flags.dart:254.
- **verification:** `grep -n "flagGroupSteps(" lib/features/train/services/exercise_pr_flags.dart` gives 254 (the definition).
- **suggested-fix:** 254.
- **status:** fixed.

## Finding 5 — P3 — blast_radius_mismatch (the plan and the issue say two things)
- **file:line:** docs/plans/records-one-unit.md:24 and :47; docs/audit/open_issues.md OI-761 block (line 7980)
- **claim:** §3.1 says "receipts, the PR count and the cloud's `is_pr` stay as they were"; §4 says "The PR count can change once", and the change does move the count (`countPrDays`, and 30 reps no longer beat 20 kg). Second: OI-761 says "Blocked on: none" while the ai-proxy deploy waits for the founder's go; CLAUDE.md §1 wants such a wait in "Blocked on" (Status stays OPEN).
- **verification:** read both lines; `grep -n "Blocked on" docs/audit/open_issues.md` at the OI-761 block.
- **suggested-fix:** §3.1: "marks of the earlier rows stay"; OI-761 "Blocked on: the founder's go for the ai-proxy deploy".
- **status:** fixed: the plan's sentence and the "Blocked on" line.

## Seat notes
- K1: every changed line read (flags, series, repository, finish lines, badge, snapshot, port, both tools). Only finding 1 came out of it. Cost: `exercisePrRowsOf` values and dates every row for the series too (about 70 ms per call on 6000 rows in the test VM, five calls timed; the old series skipped other names early), once per Home build; I judge it no stall (the list build already did the same per row), not a finding.
- K2: probe test, 600 random histories in a real Hive box (names in spellings, cardio, distance, an unknown type, an assisted name, undated rows, created_at-only days): list and chart peak agree whenever the PR's row has a day; every row of a name is in the PR's unit; the unit is the same on a shuffled row order; the newest mark in the listed unit has the PR value. 1446 checks, 80 histories with two marks of one name and day. Green. The shipped 300-history test also ran green.
- K3: 800 random server-shaped histories (one row per day and name, 7 types, three spellings, 2478 names), the Deno port (`valueLogs`, `exercisePr`) against the Dart rows walk (`exercisePrRowsOf` + `exercisePrRowReplaces`): 0 differences in value, unit and day. Undated rows cannot exist on the server (the restore always has a day), so the undated-first-by-name tie has only the unit tests on both sides (both read the same cases). Fixture: gen_pr_value_fixture.py regenerated = pr_value_fixture.json (13 cases), identical.
- K4: readers of `is_pr` / `PrFlag` / `bestOf` walked: receipt (one line per name, first PR row), badge (finding 2), snapshot (finding 1), finish lines (unit in the key, tested), the push (the fingerprint holds `is_pr`, so only rows whose mark flips are sent again: names with two units; names with one unit have one ladder, identical to before), `exlogTwinPrFlags` (ORs twins of one day and id whatever the unit, as before), `pr-detection` and `i-see-you-callout` (use `.logs`, never `.pr`), `weekly-report` (counts is_pr rows, so two marks of one name and day count 2 there; only with twin rows, as before, not a regression), `prJourneyNote` (already filters by the PR's unit). Graduation top PRs read the list. No other hit.
- K5: round 1 and 2 answers are in the code and right (marks per unit; chart and list share `exercisePrRowsOf`; `countPrDays`; the loads-only rise and the note; the unit in the finish key). New hole opened by the round-2 answer P3-3: finding 1 (the day pick). The record still says `verdict: pending` and has no `bpass:` line; expected until this review is triaged, the merge needs both.
- K6: three breaks run and caught: (1) exercise_pr_series.dart `unitDay = row.day ?? '';` -> `unitDay = '';` (earlier_best test: 1 red); (2) finish_pr_lines.dart `out['$nameKey|$day|${f.value?.unit}'] = f;` -> `out['$nameKey|$day'] = f;` (finish_pr_lines_test: 8 red); (3) getExerciseHistory.ts `Math.max(...loads.map(` -> `Math.max(...history.map(` (1 red). One survivor by reading: finding 2 (break A below). Breaks to hand over, exact text, each unique in its file: A badge_service.dart from `    return countPrDays(\n        prFlagDetailsOf(keyedRows).values.where((f) => f.beaten));` to `    return prFlagDetailsOf(keyedRows).values.where((f) => f.beaten).length;`, expected red: none today. B ai_snapshot_builder.dart from `          !(v.unit == cur.flag.value!.unit &&\n              v.value > cur.flag.value!.value)) {` to `          !(v.value > cur.flag.value!.value)) {`, expected red: device_pr_rule_coach_readers_behavioral_test.dart (OI-761 test; by reading). C pr_value.ts from `l.value.unit !== unit` to `false`, expected red: pr_value_test.ts, server_pr_value_parity_test.dart (cases L, M). D getPRTimeline.ts from `mixedUnitsNote(live)` to `mixedUnitsNote(values.logs)`, expected red: getPRTimeline_test.ts (the range case). B, C, D by reading, not run.
- K7: false statements: findings 3, 4, 5. The rest read true: plan facts F1-F6 (F6's plan exists), the registry rows (line ranges follow the shifted code, CI is green), coach-one-rule rows, the naming row, OI-768 (filed, not touched), the diagnosis' "deferred" tier 6 (the deploy waits for the founder). The "Breaks" counts (15 / 17 / 3 + 7) I cannot check; I ran 3 of my own.

## Not done
- No run of device_pr_rule_coach_readers_behavioral_test.dart, server_pr_count_parity_test.dart or the badge tests with breaks (not on my list); B, C, D and A are by reading.
- I ran one `deno run` script (a throw-away cross-check of the port, in the scratchpad) although the brief lists `deno test` only; it reads local files and nothing else.
- The "Breaks" runs on GitHub named in the diagnosis (51930734338, 51932172034) are not checked (no network).
- `getExerciseHistory`'s window best takes `bestOf(data)` over every log the `ilike` on `exercise_id` returned, not only one name key (as before the change); I did not look for a history where two name keys share an `exercise_id`.
- 11 test or break runs of the 25; no full suite.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-26** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none (lens 6 mutate-and-run found the badge survivor only by reading; add "a count test needs a case where the count differs from the row count" to the guard lens next time it recurs).
