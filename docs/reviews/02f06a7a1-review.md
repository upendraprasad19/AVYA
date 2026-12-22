---
reviewed_at: 2026-12-22T07:10:00+05:30
staged_against: acb6761d1 (branch as2d4-bonus-entries, PR 596) vs origin/main (three-dot); delta 02f06a7a1 (CI green on 02f06a7a, every job)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, copy_voice, doc_drift]
findings_count: 6
verdict: accepted
---

# Code Review (B-pass) - AS2d4 usual sleep and usual steps (acb6761d1)

No P0, no P1. One P2, four P3. Items C1-C8 and the docs pass are answered in "Seat notes".

## Finding 1 - P2 - writer_reader_drift
- **file:line:** lib/features/profile/services/health_habits.dart:38-53 (the marker rule); lib/core/services/steps_reread.dart `_pass` (`answered++` on `stored.success`); lib/core/services/health_write_service.dart `raisePastSteps` (`steps <= 0 ... return WriteResult.ok`, writes nothing); lib/core/services/sync/sync_health.dart:609-620 (restore writes the cloud count as `step_<day>`).
- **claim:** `usualSteps` reads the marker `steps_reread_on` as "the 14 days before it hold their FULL count". The marker only says every day was ANSWERED. A day for which the phone answers 0 ("no data", which `raisePastSteps` documents) counts as answered and writes nothing, so the row keeps whatever it held. After a restore onto a new phone (or any phone whose health store has no history for those days) the rows are the cloud's counts, which are the old "midnight to last sync" partial counts (the OI-724 defect), every day is answered with 0, the marker is set, and the log then says "About N a day", at `high` from 12 days, for a number that is too low. An ordinary user who changed phone is told a false usual.
- **verification:** read `StepsReread._pass` and `raisePastSteps`; a behavioural test with 14 restored rows (`source: cloud_restore`) plus a reader answering 0 for every day leaves marker == today and `captainsLogProvider` entry `known`. The plan's D2 and the tests (captains_log_usual_behavioral_test.dart) only cover rows that `raisePastSteps` raised.
- **suggested-fix:** count a row only when it is one the pass could have corrected: e.g. skip rows whose `source` is `cloud_restore` (or accept only `health_connect` rows), or make a 0 answer not count toward the marker. Otherwise state it as a known limit in athlete-state.md and the plan.
- **status:** fixed in 02f06a7a1 (diagnose 3c8e1f): a 0 answer no longer answers a day whose row holds steps; regression test "a 0 answer backs no stored count", 3 mutants red. The suggested `cloud_restore` filter would not have caught restored rows (they keep the cloud's source); the delta pass confirmed it.

## Finding 2 - P3 - copy_voice
- **file:line:** lib/core/copy/captains_log_copy.dart:`sleepUsual` (about line 128); test/features/profile/captains_log_test.dart:401, 403.
- **claim:** `'About ${minutes ~/ 60}h ${minutes % 60}m'` prints "About 7h 0m" and "About 8h 0m" at every whole hour (the test pins them). The plan's own example is "About 6h 50m"; a whole hour reads like a machine, not like the Wardroom's plain voice.
- **verification:** `grep -n "7h 0m" test/features/profile/captains_log_test.dart`.
- **suggested-fix:** print "About 7h" when minutes % 60 == 0; update the two pins.
- **status:** fixed in 02f06a7a1: "About 7h", "About 10m"; tests updated.

## Finding 3 - P3 - copy_voice
- **file:line:** lib/core/copy/captains_log_copy.dart `sleepNeedsMore`, `stepsNeedsMore`; health_habits.dart:`_usualOf` (`newest.isBefore(today - 7)`).
- **claim:** "one of them in the last week" is the rule "newest at most 7 days before today", i.e. 8 calendar days including today. For steps the day must also be at most the marker's day minus 1, so a user whose marker is old, or never set (a pass that never gets all 14 days answered), reads "Shows from 10 days with steps in two weeks" while holding 30 days of steps: the sentence promises something the user already has.
- **verification:** `usualSteps` with `checkedOn: null` and 30 days of rows gives `needsMore` and this text.
- **suggested-fix:** word it "in the last 7 days" and, for steps without a usable marker, say nothing about days with steps (or show no entry until the marker exists).
- **status:** fixed in 02f06a7a1 for sleep ("in the last 7 days", kUsualFreshDays pinned to the words); the steps sentence is finding 6.

## Finding 4 - P3 - guard_without_its_mirror
- **file:line:** lib/features/profile/providers/captains_log_provider.dart:103-107 (`istTodayStr()`) vs the comment above the provider ("the others theirs from the food history, so those speak of one day").
- **claim:** the two new entries take their day from the clock, the other four from `history.todayKey`. A log built at 23:59 and rebuilt by a write at 00:00 is consistent, but any build that reuses `history` across midnight (the provider is rebuilt only on writes) can show the new entries on a different day than the rest. The comment's claim "speak of one day" is now false for these two.
- **verification:** read the comment at lines 48-54 and the two cases.
- **suggested-fix:** pass `history.todayKey` when it is readable, `istTodayStr()` only as the fallback the plan wants for an unreadable history; or reword the comment.
- **status:** fixed in 02f06a7a1: the provider comment states that the two take today from the clock and what that moves.

## Finding 5 - P3 - doc_drift
- **file:line:** docs/plans/athlete-state-as2d4-bonus-entries.md "Docs" row; lib/core/services/CLAUDE.md:59.
- **claim:** the plan promises "profile and services CLAUDE.md with the context budget checked"; the diff changes lib/features/profile/CLAUDE.md only. lib/core/services/CLAUDE.md:59 still names `sleepHoursByDay` as the one row rule and says nothing of `stepsByDay` / `stepsCheckedOn`, the second reader of `step_*` rows.
- **verification:** `git diff --stat origin/main...acb6761d1 | grep CLAUDE`.
- **suggested-fix:** add one clause to the services row, or strike "services" from the plan.
- **status:** fixed in 02f06a7a1: lib/core/services/CLAUDE.md daily_steps row names the marker rule and the readers.

## Delta pass on 02f06a7a1 (same seat)
0 P0, 0 P1, 0 P2, 1 P3. F1, F2, F4, F5 fixed; F3 fixed for sleep. 5 mutants, all red. The diagnose writer cite was 3 lines off (98, now 101), fixed in the acceptance commit.

## Finding 6 - P3 - copy_voice (delta)
- **file:line:** lib/core/copy/captains_log_copy.dart `stepsNeedsMore` (about line 138).
- **claim:** "...one of them in the last 7 days, once those days have been read again from your phone." is shown for every `needsMore` steps entry. A user whose marker is fine and who simply has 6 days with steps is told to wait for a re-read that is not pending; "those days" also has no clear referent. The sentence is true without a marker, only half true with one (the brief says true both ways).
- **verification:** `usualSteps(_run(1,6), _today, checkedOn: _today)` is `needsMore` with this text.
- **suggested-fix:** drop the clause, or keep it and call it a rule ("days count once your phone has read them again").
- **status:** fixed in the acceptance commit: the steps sentence reads "..., one of them in the last 7 days, checked against your phone.", a condition on the days, true with and without a marker; test and plan updated.

### Delta item results

1. **F1 FIXED, rule right.** `steps_reread.dart:98` skips only `steps == 0 && _storedSteps(day) > 0`. Mirror cases: stored 0 -> `_storedSteps` 0, answered; row with no `steps`, non-Map row -> 0, answered; answer 0 < stored but non-zero answer (e.g. 600 < 700) -> goes to `raisePastSteps`, no-op, answered (a limit the diagnose doc states); a real zero day with no row -> answered, marker written (new test second half). Hourly retry: unanswered pass sets `_waitUntil` (+1 h), so a new-phone user re-reads 14 days an hour for up to 14 days; local reads only, no server call: acceptable, stated in the diagnose doc. Your claim about `source` is TRUE: `_restoreStepsLogs` writes `map['source'] ?? 'cloud_restore'` (sync_health.dart:588-620), so my cloud_restore filter would not have caught restored rows. Withdrawn.
2. **Fixtures: claims intact.** The "never lowers" test now answers 600 (< stored 700) for the day that used to answer 0; the 0-over-stored case moved to the new test, so nothing is lost. The retry test's second pass answers 6000 for the day its first pass stored; it still proves the retry asks all 14 days and finishes. Neither hides a path.
3. **F2 FIXED.** `sleepUsual`: h==0 -> "About 10m"; m==0 -> "About 7h"; else "About 7h 10m"; tests pin 7h, 8h, 10m, 9m, 1m, 1h 50m.
4. **F3 sleep sentence and 7-day wording FIXED** (`kUsualFreshDays` pinned to 7 in the test). Steps sentence: NEW FINDING P3 above.
5. **F4 FIXED (comment).** True as written: the two take the clock's day, the rest `history.todayKey`; only window edges move. Behaviour unchanged.
6. **F5 FIXED.** services/CLAUDE.md daily_steps row names the marker rule, the 0-answer rule, diagnose `3c8e1f`, and `stepsByDay`/`stepsCheckedOn`.
7. **Diagnose doc: claims true.** Cites checked: `_restoreStepsLogs` at sync_health.dart:588; `_syncStepsLogs` exists (371); steps_reread.dart line 98 is now the skip, `answered++` is 101 (the doc's writer cite 98 names the old counting site, off by 3: not a false claim). Plugin claim verified in health-13.3.1 HealthDataReader.kt:510 `response[StepsRecord.COUNT_TOTAL] ?: 0L`.
8. **New defect:** none beyond Finding 1.

Mutants (seat copy, each confirmed applied with grep -c 1):
1. skip bound `> 0` -> `> 999999` (guard off): steps_reread_behavioral_test 1 red.
2. drop `steps == 0 &&` (any stored row skips): 3 red.
3. skip every 0 answer (`if (steps == 0) continue`): 5 red.
4. `_storedSteps` default 0 -> 1: 5 red.
5. captains_log_copy `sleepUsual` always prints minutes: captains_log_test 1 red.

### Not done
- No analyze, no full suite; only steps_reread_behavioral_test and captains_log_test, one at a time.
- No device or real restore; Health Connect behaviour read from plugin source only.
- Did not re-run the first review's other test files on the new tree.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16): every finding terminal, CI green on 02f06a7a. The entry words stay on the founder's list with the rest of the Captain's Log.


## Tuning entry
- **2026-12-22** - blast-radius platform - 6 findings (5, plus 1 on the delta); 0 false_alarm (one suggested fix was wrong: a `cloud_restore` filter, restored rows keep the cloud source); tuning: none (a stored "checked" marker is a statement about answers, not about values: read what the marker's writer counts as done before trusting it as a completeness proof).

## Seat notes
Result lines (one per item):
- C1 health_habits.dart: windows, bars, forgetting, marker (absent, broken, future) behave as the plan says (mutants 1-4 redden tests). "Behind" marker: days after the marker are left out, correct. Found the marker's meaning gap: F1 (P2). Sleep: no false statement found; median is robust to a short nap row; rows 18:00-18:00 are the phone's, existing rule.
- C2 stepsByDay / stepsCheckedOn / sleepHoursByDay: writers of step_* are health_sync_service.dart:356 (native, today), health_write_service `raisePastSteps` (reread), sync_health.dart:609 (restore, cloud count), dev simulation; none by hand or coach. All carry `type: step_log` and a numeric `steps`; the reader skips others (also `steps_reread_on`, which does not start with `step_`). Sleep rows read by the one row rule (`sleepHoursOfRow`, `duration_hrs` for a restore). Units fine (hours, steps). Gap: F1 only.
- C3 captains_log.dart: other kinds unchanged (builder cases untouched, only the return type is nullable); a null leaves the entry out and keeps order (enum order); a throw gives `failed` for the two kinds and reports once; an entry that leaves and returns is rebuilt each time. Clean.
- C4 news card / announced: both kinds are announced when `known` only (`knownKindsOf`), by `CaptainsLogKind.name`; a key stays in the map, so an entry that leaves and returns is not announced again, and one known at the baseline never is. A user without a watch never reaches "every kind in the map", so one daily look: as documented. Home prints titles only, no number. Clean.
- C5 provider: it watches no health box (documented), so after a sync while the screen is open the new night shows next time the log is built; same for midnight (F4). Flag OFF: `_mayTouch` checks the flag before any read of the log, the route redirects; nothing new runs. Account change: provider watches the auth token. Cost note (not a finding): each build scans every key of healthBox twice (sleep, steps).
- C6 copy: F2, F3. Thousands separator fine up to 999,999; rounding to 100 / 10 min as planned; singular/plural cannot occur (known needs 10/14 or more); nothing judges health, no advice, no target.
- C7 mutants (each in the seat copy, confirmed applied with grep -c):
  1. health_habits.dart `final checked = marker != null && !marker.isAfter(today)` -> `marker != null`: health_habits_test 1 red.
  2. `last: _back(checked ? marker : today, 1)` -> `last: checked ? marker : _back(today, 1)`: 2 red.
  3. `kUsualFreshDays = 7` -> 8: 2 red.
  4. `kUsualForgetDays = 28` -> 29: 1 red.
  5. health_read_service.dart `stepsByDay` `steps > 0` -> `steps >= 0`: captains_log_usual_behavioral_test 1 red.
  6. provider `checkedOn: health.stepsCheckedOn()` -> `checkedOn: istTodayStr()`: behavioral test 1 red.
  (An attempted mutant `|| true` in `usualSteps` did not compile: no proof, discarded.) No test found green for a wrong reason; the missing case is F1 (restored rows with a 0-answer pass).
- C8 log_exercise_finish_dialog_test.dart `complete(tester, done)`: it cannot hang (200 x 50 ms = 10 s at most, then pumpAndSettle). It cannot pass without the save: `done` is `h.state.isComplete`, the very condition the next line asserts, so when COMPLETE never saves the loop runs out after 10 s and `expect(h.state.isComplete, isTrue)` is red (slower, same verdict). Test 3 asserts `active_session` is null after: `ActiveWorkoutPersistence.clearState()` runs in the button before `completeWorkout()` (finish_dialog.dart:253), so exiting the loop on `isComplete` does not race it. One remark: a test that seeds an already-complete state would skip the wait, but it would equally pass the assertion; no change needed.
- Docs line by line: sot_registry cites checked against the code (stepsByDay 258-276, sleepHoursByDay 53-64, sleepHoursForDate 39-48, latestWeightKg 34-37 all match); athlete-state.md rows match the code (28 days, 14 / 21, 10 / 12, 7 days, "14 days before the marker's day"); naming_conventions, functionality-flow PROF-23, design section 3, ship_dark entry, profile CLAUDE.md: no false statement found beyond F4's comment and F5. The athlete-state.md steps row and the sot note state "only days a pass has checked count" - true of the code but see F1 for what "checked" proves. Plan-review record: `bpass: pending`, consistent.

Not done:
- No full-suite or analyze run; only the two test files named above, one at a time.
- Did not run captains_log_test / news-slot / screen tests under mutation (C3, C4 read by hand).
- No check of the Health Connect plugin's answer for a day with no data (read only the repo's own comments saying it answers 0).
- No device or web run; no Supabase or restore replay (F1 is from code reading plus the restore writer, not an executed restore).
- Did not measure the cost of the two healthBox key scans.
