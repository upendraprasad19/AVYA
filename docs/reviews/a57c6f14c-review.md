---
reviewed_at: 2026-12-23T08:58:10+05:30
staged_against: a57c6f14c (base 9d175fd2d, PR 606)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal
---

# Code Review: AS5b-2 landing B (a57c6f14c, one commit)

No P0, no P1. One P2 (the rule's margin), six P3. 16 test files run in the seat copy, 472 tests, all green; 10 mutants of my own, all red in the union of the two files that own the code, one of them (M4) alive in the pure-rule file.

## Finding 1 - P2 - guard_without_its_mirror (rule: margin judged on one week)
- **file:line:** lib/features/train/services/training_days_proposal.dart:112-132 (`before` is taken from the FIRST differing movable week; the margin loop reads only it)
- **claim:** D1.2 says every day the plan would gain needs 3 of 4 and every day it would lose at most 1 of 4. The code tests "gained" and "lost" against `before` of one week. When the movable weeks disagree with each other (the first differing week was day-swapped by the user, or half moved by another route), a day that is gained in a LATER week is never tested, and the accept moves every movable week to the usual days. The card text also describes the first week only ("Your plan has ...").
- **verification:** scratch test in the seat copy (not kept): week 1 `srssrrr` (Mon Wed Thu), week 2 Mon Tue Thu, pattern Mon 8 / Tue 2 / Wed 5 / Fri 8 of 8, usual [1,3,5]. Result: raised=true, before=[1,3,4]. The same pattern against two Mon Tue Thu weeks: raised=false (Wed 5 of 8 is under 6). The mover then moves week 2's Tue session to Wed.
- **suggested-fix:** run the margin loop once per differing movable week (each with its own `before`) and return null when any of them fails. Add the case to training_days_proposal_test.dart ("weeks that disagree").
- **status:** fixed: the margin is asked of every week that would move; test with two different weeks.

## Finding 2 - P3 - writer_reader_drift (template day loses its stamps)
- **file:line:** lib/features/train/services/training_days_mover.dart:140-190 with lib/core/services/day_swap/day_swap_rules.dart:identityOf, lib/core/services/template_service.dart:146-157
- **claim:** `TemplateService.assignTemplateToDate` writes a row with only `date`, `week`, `type: custom_template`, `template_id`, name, focus, exercises, status, is_swapped, completed_at (upsertScheduled replaces the row whole). `landed` gives the receiving date the identity of the row that was THERE, so the date a template session leaves comes out as a rest row with no `phase`, `day_of_week`, `week_character` (nor `is_hold` / `hold_ordinal` in a hold week). A user swap does the same, but the mover does it on its own for every week that holds a template, and the plan counts a template week as movable.
- **verification:** scratch test on the behavioral fixture (not kept): template at Tue 2026-12-29, move: old date keys = [arranged_at_ms, date, exercises, source, status, type, updated_at_ms, week, workout_name], type rest; new date keeps phase, day_of_week, week_character. Readers that tolerate it: `bucketPastRows` carry-forward (workout_schedule_read_service.dart:2030-2060); the cloud push writes `day_of_week` null (sync_workout.dart:899).
- **suggested-fix:** either leave a week with a `custom_template` row out of `movableWeeks` (and say so on the card, like the other count), or give the rest row the stamps of its week's other rows. A test: template week, every stamp of the receiving date present.
- **status:** fixed: the rest row left behind takes week, phase, character and hold stamps from the other row of its week and the weekday from its date; template test in a hold week.

## Finding 3 - P3 - guard_without_its_mirror (a stop on the other mount is overridden)
- **file:line:** lib/features/profile/widgets/proposal_card.dart:51-72 and proposal_engine.dart:`_lastPerCode`
- **claim:** while a move runs on one mount, the reason sheet is open on the other (`_running` is per card state). "Don't suggest this" is recorded at once (a bool answer); the run then records `accepted` with a later `seq`, and `_lastPerCode` takes the accept: the stop is gone. Not reproduced in a test; read from the code. A not-now or too-much is harmless (the accept holds 14 days anyway).
- **verification:** `ProposalCards` gives each mount its own `ProposalCard` state; the second tap while busy shows the busy line, but "Not now" is not blocked there.
- **suggested-fix:** none needed if the founder accepts it; else record the stop only when no run is on (a static in-flight flag read by `_decide`, the one plan D2 named and the record dropped).
- **status:** fixed: a stop given during the move is recorded again after the accept, so it stays the last answer and the days are remembered; widget test.

## Finding 4 - P3 - writer_reader_drift (words: "from Monday")
- **file:line:** lib/core/copy/proposal_copy.dart:t1Change (doc comment "[monday] is the first day that changes"), training_days_proposal.dart:`fromMonday`, proposals_provider.dart:_t1
- **claim:** `fromMonday` is always next Monday, not the first week that changes. When next week is already on the days, or holds a completed, moved, skipped or missing row (only "another number of sessions" is said on the card), "move to Mon, Wed and Fri from Monday 28 Dec" names a week that stays. The comment says the opposite of the code. Also "and later phases use those days" is true only while `enable_proposals` is on and the days per week are unchanged (`chosenTrainingDays` reads the key only with the flag off).
- **verification:** `trainingDaysProposal` return (`fromMonday: from`); `_ask({'2026-12-28': _mwf, '2027-01-04': _mtt})` in the test already has first change on 4 Jan.
- **suggested-fix:** pass the Monday of the first week that changes into the words, keep `fromMonday` for the mover; reword the comment; the founder reads the "later phases" line before the flip.
- **status:** fixed: the card names the Monday of the first week that differs, and only weeks from there are moved. "Later phases" holds while the days per week stay; it is on the founder's list with the words.

## Finding 5 - P3 - guard_without_its_mirror (test: weeks word)
- **file:line:** test/train/training_days_proposal_test.dart (`_pattern` span 35 only)
- **claim:** `(pattern.spanDays / 7).ceil()` is pinned only by the behavioral test. In the pure file the span is 35, a multiple of 7, where ceil and floor agree. Mutant M4 (`.floor()`) is green there and red only in training_days_move_behavioral_test.dart (1 failure).
- **verification:** M4 below.
- **suggested-fix:** one pure case with span 22 (4 weeks) and 36 (6).
- **status:** fixed: a span of 36 days.

## Finding 6 - P3 - blast_radius_mismatch (docs: "turned away by the lock itself")
- **file:line:** docs/plan-reviews/as5b2-training-days-card.md (Changed while building), lib/features/train/services/training_days_mover.dart:57-76
- **claim:** the second-run exclusion and the `busy` answer exist only while `disable_phase_advance_lock` is off (pro_phase_advance.dart:110-113 runs the body when it is on). With it on, two mounts run at once; the loser's exchanges are refused in the lock, it stops, and both can record an accept. The plan had a process-wide flag for exactly this; the record drops it. Related: while the mover holds the lock, `planWindowPinnedByAdvance` is true (pro_phase_advance.dart:197-206) and Train's plan repair waits on it (train_provider.dart:1006); both are harmless for a short run, and the splash advance, the reconciler (3 tries, 1 s apart) and graduation get `busy` for the length of the run.
- **verification:** read the lock and its readers.
- **suggested-fix:** a sentence in the record naming the kill switch; optionally a static flag in the mover as the plan said.
- **status:** fixed: the mover refuses a second run itself, also with the lock switched off; test with the kill switch on; the record is corrected.

## Finding 7 - P3 - writer_reader_drift (doc claim "any device zone", midnight)
- **file:line:** lib/features/train/services/training_days_mover.dart:84-90 and :95-101
- **claim:** (a) `planEnd()` says "its calendar date, in any device zone". The stored end is `monday.add(Duration(days: 27))` on a LOCAL DateTime (workout_schedule_read_service.dart:252); in a zone with a clock change inside the phase it is 23:00 of Saturday, so the last week is left out (conservative, no wrong write). Not a risk in IST. (b) `fromMonday` is checked against today once, at the start; a run that straddles Sunday midnight keeps moving a week that has begun, including today's session. A tap in the last seconds of Sunday only.
- **verification:** read; not run.
- **status:** fixed: the doc comment; every exchange checks that its week has not begun. The clock-change zone stays as it is (the last week is left out, nothing wrong is written).

## Items C1 to C8 (result lines)
See "Seat notes" below.

## Founder triage notes
The words are on the list the founder confirms before `enable_proposals` flips. Added with the fixes, from the plan review of AS5c-1: no card before the restore of this run has settled.

## Tuning entry
- **2026-12-23** - blast-radius account - 7 findings; 0 false_alarm; tuning: none.

## Seat notes

### Result lines
- C1 The rule: branches and boundaries read and run. Margin edges (3 of 4 gained, 1 of 4 lost) exact: M2, M3 red. Few occurrences: with 3 or 4 occurrences a gained day needs all or 3 of them, a lost day cannot have been trained once in 3; consistent with D1. Week rows that disagree: FINDING 1 (margin on the first differing week only, confirmed by a scratch run). Hold week: movable like any week (planned rows, `is_hold` stays with the date, test fixture week 4). Template day: counted as a session, FINDING 2. Rest hybrid: `isRest` true, counted as rest on both sides, `buildSwap` moves it like a rest row. Coach-moved row (`status: moved`/`dropped`): week left out whole (sessionsOf null), correct and silent on the card. User-swapped row: week stays movable, the exchanged rows lose `is_swapped` / `original_date` by design (M6 red). Last week of a phase: `_weeks` keeps a week whose Sunday is on or before plan_end (M5 red: 8 failures over both files). Plan end with a time of day or offset: parsed `DateTime.tryParse`, y/m/d of the parsed value; naive local strings are the only writers seen; FINDING 7a for a zone with a clock change. An end with a `Z` and a real instant would shift a day (no writer found).
- C2 The mover: each exchange goes through `swapScheduledDays`: two-date lock in sorted order, deep copies, completed refused, pre-mark and post-mark of the unpushed marker, `_swapRowsUnchanged` re-check, all four keys or none with roll-back, ONE `syncWorkoutData` and ONE `pushSnapshot` per exchange (both coalesced at the service: sync_service.dart:1484-1491) then ONE plan push (20 s bound, unawaited). The mover's `build` re-checks owner, both movable, a is a session, b is rest. Keys a schedule row can hold (from the writers: workout_write_service stamps, workout_schedule_read_service:297-345/518-623, template_service:146-157, tool_dispatcher:1040-1090/1130-1160, workout_schedule_write_service:250-276, swap_service:600-640): date, week, phase, day_of_week, week_character, is_hold, hold_ordinal, reason STAY (identityKeys); is_swapped, original_date, arranged_at_ms, rescued_into are markers, rebuilt (the mover then removes the first two; arranged_at_ms kept on both rows, as the restore merge needs); source, updated_at_ms re-stamped by the write; everything else TRAVELS: type, status, workout_name, workout_focus, workout_day_index, exercises (sets, swapped_from), warmup, cooldown, finisher, template_id, completed_at, rescheduled_via, rescheduled_at, moved_to / moved_via / moved_at and dropped_* (those two statuses keep the week out). Backups: `travelBackup` re-dates onto the new identity, `_unmarked` strips marks, a null backup deletes. Owner: checked in each build and again at the end (the `none` on a switch is covered by the "on days: true" case). Lock: held for the whole run; turned away meanwhile: the splash advance (`ifBusy: false`), `PhaseProgressReconciler` (3 tries, 1 s apart, then a skipped-event), graduation, ProPhaseEnsure (`busy`), a second card (`busy`). The plan window reads as pinned and Train's repair waits (benign). Kill switch: FINDING 6. Calls per tap: N exchanges x (sync + snapshot, coalesced) + 1 plan push; N is at most days-per-week per week.
- C3 Readers: streak and freeze read past rows and logs (a future date's row is not read); allowance is a counter, not the stamps (day_swap_allowance.dart), and the test pins no userBox key; week completion keys on `week` (identity, stays); Train strip/badges: `CalendarWeekNotifier` (home_provider.dart:75-103) reads rows by date, the MOVED tag goes from exchanged rows only; `workoutDayForDate` (train_provider.dart:886-905) reads `week`/`day_of_week` of the date's own row; the plan-integrity reconciler's `needsHeal` (plan_integrity_reconciler.dart:375) fires only for a workout row with no exercises, and the restore merge keeps local rows by `arranged_at_ms` (:177-232) plus the unpushed marker; no local notification is scheduled from rows (no flutter_local_notifications use), the server reads the plan manifest (`_shared/schedule_rows.ts`), which is why the plan push matters and why a failed push leaves the old days to the server until the next sweep (same as a day swap); the coach snapshot reads the strip rows and is pushed per exchange. No reader found that undoes or doubles a move; the one misread is FINDING 2's missing stamps.
- C4 The provider: rebuilds on token, `calendarWeekProvider` (refresh after a workout, a plan change, the rollover, a phase build, the accept's own invalidate), days per week. Cost: every rebuild runs `getWorkoutLogs()` (a pass over the whole workoutBox, a Map copy per log) and about 4 passes of 7 row reads per week; the free user pays it too because `raisable` drops T1 after the rule ran (a P3 observation, not filed as a finding). A throw: caught, telemetry, null (one event per rebuild). Sign-out and switch: '<anon>' or `currentOwnerFullId != token` gives null; the session opening later is followed by the profile and week providers. Flag OFF: `ProposalCards` is not mounted (home_screen.dart:582, captains_log_screen.dart:86), so nothing is created or read.
- C5 The card: bool path unchanged for every other code (`answer is bool`, proposal_card_test and proposal_cards_test green). Double tap: `_decided || _running` in `_decide`, buttons disabled (`onPressed: null`); the test taps twice before the first pump. Both mounts: the second gets `busy`; the first records. Dispose: container, notifier and owner taken before the first await, `context.mounted` before the line. Account switch mid-move: `none` and no record. PRO lapse mid-move: the move completes and records (the gate ran at the tap). Reason sheet on the other mount: FINDING 3. Screen reader and large text: the label changes to MOVING... on a disabled button, the result line is a snackbar; nothing announces the start; layout is a wrapping Text, minHeight 48. The record failing after the rows moved: `moved` with `record()` false gives no line, the rule then returns null and the card goes, the log lacks the accept, so the next phase uses the default days (the plan says so; nothing tells the user).
- C6 The words: states the rule can raise: plain and true except FINDING 4 (from Monday; "later phases use those days" with the flag off or after a change of days per week). `trainingDays` of 7 days says "Every day" but cannot be reached (a 7-day plan has nothing to move). Dates via `_dayMonth` are right for 28 Dec; the list words for 1, 2, 3 days read correctly. `partly`, `none`, `busy` lines are true; `none` also answers a Monday that has begun, and the card rebuilds on the rollover with a new Monday.
- C7 The tests: not vacuous that I found; the clock is fixed (Monday noon IST), no real time, order or zone dependence except TZ=Asia/Kolkata (the seat script sets it; the "four zones" were NOT re-run). The fixture's plan writes all keys the mover touches, hold week included, but has no template row (FINDING 2) and no weeks that disagree (FINDING 1). Mutants of my own (all applied, confirmed by grep -c of the new text = 1):
  - M1 training_days_proposal.dart nextExchange second loop `at[k] > days[k]` -> `>=`: proposal test 3 failed.
  - M2 `done < 3 * times` -> `done <= 3 * times`: proposal test 1 failed.
  - M3 `lost && done > times` -> `lost && done >= times`: proposal test 1 failed.
  - M4 `(pattern.spanDays / 7).ceil()` -> `.floor()`: proposal test 0 failed (alive); behavioral 1 failed.
  - M5 `.compareTo(planEnd) <= 0` -> `< 0`: proposal 4 failed, behavioral 4 failed.
  - M6 mover `_unmarked` without `..remove('original_date')`: behavioral 2 failed.
  - M7 mover `build` without the in-lock `_isOwner` check: behavioral 2 failed.
  - M8 mover `fromMonday.compareTo(istTodayStr()) <= 0` -> `< 0`: behavioral 1 failed.
  - M9 provider without `currentOwnerFullId != token`: behavioral 1 failed.
  - M10 card `_decided = done` -> `_decided = true` in `_wait`: behavioral 1 failed.
  Each was restored from the worktree after its run (diff -q clean on the mover, checked).
- C8 Counts and cites: `athlete_state_registry_test` (pattern readers, now 4 importers) green; `signed_out_provider_rebuild_behavioral_test` green (248); `captains_log_test` green; `training_pattern_*` and the zone probe green; the sot line range of `sessionDayOf` is 83-96 and the code's doc comment starts at 83, signature 90, end 96: right. No other test or script builds a `TrainingPattern` literal. Docs of the diff: every statement checked; false or loose: the doc comment of `t1Change` (FINDING 4), "turned away by the lock itself" without its kill switch (FINDING 6), "in any device zone" (FINDING 7a). The context-artifact budget file was not touched: lib/features/train/CLAUDE.md is 55667 bytes against a recorded 41400 (it was 55403 at the base, so this commit adds 264); I could not run the gate, see Not done.

### Counts
- Test files run in the seat copy: 16, tests 472, failures 0. training_days_proposal_test 9; training_days_move_behavioral_test 17; proposals_flag_off_identity 8; proposal_pro_gate 14; proposal_cards 3; proposal_card 11; day_rollover_provider_invalidation_behavioral 16; signed_out_provider_rebuild_behavioral 248; athlete_state_registry 40; captains_log 29; training_pattern 32; training_pattern_rows 4; proposal_decisions_behavioral 13; paywall_feature_label 8; training_pattern_zone_probe 9; proposal_engine 11.
- Mutants: 10, red in the union 10, alive in the pure file 1 (M4).
- Findings: 7 (P0 0, P1 0, P2 1, P3 6).

### Not done
- The behavioral test in other zones (UTC, east of IST, the fourth): the allowed script fixes TZ=Asia/Kolkata.
- No dart script gate (pre-commit loop, check_context_artifact_budget, check_sot_registry_parity, validate_audit_closure, copy centralization), no `flutter analyze`, no deno: not allowed.
- No device or web run of the card; "MOVING..." and the snackbars are seen only through widget tests.
- Finding 3 and the kill-switch run of Finding 6 are read, not run. The DST case of Finding 7 is read, not run.
- Server side: `workout-window-closing` and `streak-guardian` were not read past `schedule_rows.ts`; I did not check what they send in the minutes between a move and its plan push.
- I did not read the whole of docs/plans/athlete-state-as5b2-training-days.md "Tests B" against every test by name (checked: rule branches, margin edges, Monday and Sunday, no plan, hold week, partly moved plan, template backup, failure at each exchange, completed midway, owner midway, lock busy, card double tap, both mounts, disposed, free, PRO lapsed, flag OFF identity via proposals_flag_off_identity_test; not found as tests: "both index bases" and "a template week" with identity).
- Cite shifts in docs/sot_registry.yaml for the new `training_days_move` concept use `1-9999` sentinels; the one real range (`sessionDayOf`) was re-opened by hand; no other range of a diffed file was walked.
