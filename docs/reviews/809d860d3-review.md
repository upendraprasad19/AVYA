---
reviewed_at: 2026-12-27T12:39:27+05:30
staged_against: 809d860d344c6f4029cc92ea0d7f896710911f0e
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; all six findings answered
---

# Code Review — slower-pace-card (BASE 6d917f1fd .. HEAD 809d860d3)

Result in one line: no P0 and no P1. No path gives less food (the 50 kcal bar is checked against the STORED target, `pace_proposal.dart:100`). One P2 (the card never comes for the users at the calorie floor) and five P3.

## Finding 1 — P2 — guard_without_its_mirror (harm d: the card never comes)
- **file:line:** lib/features/profile/services/pace_proposal.dart:94-100 (`slowerPace`: ONE step, then the 50 kcal bar), `kSlowerPace` :27-30
- **claim:** For a user whose target is held at the calorie floor (1,200 for a woman, 1,500 for a man), Aggressive -> Balanced gives 0 to 59 kcal, so `slowerPace` returns null and no card comes, although Slow would give 150+ kcal. These are the users with the least food, falling lifts and a falling weight: the card is out of reach for exactly them. Where the first step gives 50 to 99 kcal the card offers a "slower pace" worth 60 kcal.
- **verification:** probe test (own file, deleted), `paceProposalOf` on a woman, 160 cm, 26, desk job, 3 days, trend -1% a week: 55 kg Aggressive stored 1200 -> Balanced 1260 (+60, card with a 60 kcal step); 50 kg Aggressive stored 1200 -> null (+null); 45 kg Aggressive stored 1200 -> null. Source: `BmrCalculator.calculateTargets` clamps at `calorieFloorOf` (bmr_calculator.dart:257-258). The behavioral test uses an 80 kg man only; no test has a floor-held profile.
- **suggested-fix:** when the next pace gives less than `kCalorieStepMinKcal`, try the pace after it (Aggressive -> Slow) and say so in the card (`was` / `to` already carry the names); or say in the plan that floor users never get the card. Add a floor-held fixture to `pace_proposal_test.dart`.
- **status:** fixed: `slowerPace` goes on to the next slower pace when one step gives less than 50 kcal; tests at 40, 50 and 55 kg.

## Finding 2 — P3 — guard_without_its_mirror (harm d: the card comes when it should not; f: a text)
- **file:line:** lib/features/profile/services/pace_proposal.dart:77-80
- **claim:** The deficit bar has no upper bound. `weightMovementOf` (weight_trend.dart:97-109) calls a rate over `kTrendMaxSharePerWeek` (1.5% a week) `fastDown`, "not a pace to read ... (illness, water or a one-off step)"; `paceProposalOf` takes any rate at or below -0.25% a week, so a crash, water loss or an illness drop raises the card with "Your weight goes down, but ... Your pace may be too fast for you". It only offers MORE food, so no (a) harm, but the card then speaks of a pace the weight does not show.
- **verification:** probe, 80 kg man, Balanced, trend -2.5 kg a week (3.1%): `paceProposalOf` returns a card (2,044 kcal). The burn card has the same guard (`lastWeeks.state == tooFast`, burn_proposal.dart:177-179). No test has a rate above the cap.
- **suggested-fix:** also require `weightMovementOf(trend) == WeightMovement.down` (or `rate.abs() <= kTrendMaxSharePerWeek * kg`) and test both sides.
- **status:** fixed: only while `weightMovementOf` says `down`; a test on both sides of 1.5%.

## Finding 3 — P3 — writer_reader_drift (harm e: the rest of a hand change)
- **file:line:** lib/features/profile/services/pace_proposal.dart:44-47 (`kPaceMovedKcal = 100`, comment "a step of the pace is 120 kcal and more"), proposals_provider.dart:196-200
- **claim:** The comment and the plan table are false for floor-held users (step 50-99, see finding 1), for light users on a Cut (below 43.6 kg: 2.75 kcal a kg) and for the legacy `recompose` goal (half the deficit: 83 kcal at 60 kg, probe: stored 1,466 -> 1,549). A pace changed by hand in Edit Profile for such a user moves the history by less than 100, `movedAfter` says no, and N7 offers the next step at once (two steps in two days). The same hole opens when the accept's record fails after the write (a stored change, no decision): the history entry is under 100 and the card returns the same day for the next pace.
- **verification:** the same probe; `movedAfter` (target_history_service.dart:212-224) compares the span with `kcal` only. `test/contracts/slower_pace_card_behavioral_test.dart:396-421` pins 27/28 days and 220 kcal steps only.
- **suggested-fix:** rest on the pace itself as well as the kcal: record the day of the last `pace_preference` change (goal_change_stamp has the pattern) or lower the bar to `kCalorieStepMinKcal` and prove the weight alone stays under it; correct the comment.
- **status:** fixed: the bar is 1 kcal for each kilogram of the weight (a step is 2.75, or 1.375 for the older goal; the weight alone moves under 0.8). At the least the app plans a change can still be smaller; the plan says so.

## Finding 4 — P3 — function_exception_swallow (K2: the kill switch of the history)
- **file:line:** lib/core/services/target_history_service.dart:178-185 (`read` returns `const []` on any throw), :32 (`killSwitch`: `reconcile` writes nothing), proposals_provider.dart:196
- **claim:** With `configBox['disable_target_history'] == true`, or when `read()` throws (closed box, no session), `movedAfter` sees no entries and the card is NOT rested by a hand change: the rule fails open with no telemetry and no test. The card only raises the target, so no (a) harm.
- **verification:** read of `read`/`reconcile`; no test of the switch in the four files.
- **suggested-fix:** one line in the plan ("with the history off the hand rest does not exist") and a test that pins it, or make the provider return null when the switch is on.
- **status:** fixed: with the history switched off there is no card.

## Finding 5 — P3 — blast_radius_mismatch (harm e: two target changes)
- **file:line:** lib/features/profile/widgets/proposal_cards.dart:113-120 (`_oneTarget` wraps N2/N5/N7 after the gate), lib/features/profile/widgets/burn_correction_line.dart:125 (USE THE FORMULA, not wrapped), :170-190 (PRO path `unawaited(gateAndVerify(... onPro: accept))`)
- **claim:** `_oneTarget` serialises only what already passed the gate and only the three cards. (1) An N2 tapped by a PRO user waits in `gateAndVerify` (a server check); an N7 tapped and finished in that time rests N2 in the log, yet the N2 tap in flight then writes its correction too: two target changes inside seconds. (2) USE THE FORMULA is no part of the lock. Both stay correct in value (each write recomputes under the profile lock from the stored profile, and the lines show the stored number), so this is the order of events, not a wrong target. `_targetMoving` cannot stay locked: `finally` resets it on every path (checked, no early return between set and try).
- **verification:** code read; `test/contracts/slower_pace_card_behavioral_test.dart:547-563` taps two free cards only.
- **suggested-fix:** accept: say it in the plan's "Not done"; or move `_oneTarget` outside the gate and add USE THE FORMULA.
- **status:** no change: the question about PRO is answered on the phone at once for this key (`featureWeeklyCheck` is not one the server verifies), so no tap waits in it. USE THE FORMULA stands in the plan's "Not done".

## Finding 6 — P3 — guard_without_its_mirror (K9: two breaks no test finds)
- **file:line:** (a) lib/features/profile/widgets/proposal_cards.dart:295-298; (b) lib/core/services/target_history_service.dart:222
- **claim:** Two breaks on a copy leave all 16 tests of `slower_pace_card_behavioral_test.dart` green (and `git diff` confirmed each applied):
  - (a) `if (set == null ||` -> `if (set == null || !done ||`: a stored change whose record did not follow gets no `invalidateProfileDerivedSurfaces` and no "Your pace is ... now" line. The record's answer 6 ("a change that was stored is said and shown, also when its record did not follow") has no test; the only failing-write test fails the WRITE.
  - (b) `return seen.isNotEmpty && seen.last - seen.first >= kcal;` -> `(entries.last.calories - (held?.entry.calories ?? entries.first.calories)).abs() >= kcal`: only the net change is seen, so a pace changed and changed back by hand inside the 28 days (history 2,124 -> 2,344 -> 2,124) no longer rests the card. The test has no there-and-back entry list.
- **verification:** `TZ=Asia/Kolkata flutter test --no-pub test/contracts/slower_pace_card_behavioral_test.dart`: `+16: All tests passed!` for each break; tree restored from a copy (`git status` clean, HEAD 809d860d3).
- **suggested-fix:** (a) a widget test with `ProposalDecisionStore` made to refuse the record after the write (the owner's decide returns false) that expects the new pace shown and the line; (b) a history `[(-50,2124),(-20,2344),(-3,2124)]` that expects null.
- **status:** fixed: a test whose record is refused after the write, and a history that goes there and back.

## Seat notes

- K1 The rule and the numbers stored: never less food, holds (`after - stored >= 50`, stored read as the stored number, `pace_proposal.dart:100`). Goals: `lose_fat` and, through `storedGoalOf`, legacy `recompose` (deltaMult -0.5 in the targets, but Edit Profile would re-save it as Cut: legacy, testing accounts only; not a finding). Patch = `pace_preference` + the six `correctedTargetKeys`, all present in `NutritionTargets.toMap` (bmr_calculator.dart:392-403), on the basis weight; differs from Edit Profile by the weight difference (stated in the plan; the basis is the OLDER, heavier weight for a loser, so the stored number is the higher one, about 40 kcal at 2 kg). Findings 1, 2.
- K2 The rest: after an accept of n1/n2/n5/n7 `calorieCardRests` rests N7 28 days and N5 14 (borders pinned by `burn_correction_accepts_test.dart`); by hand `movedAfter` borders hold (day -28 is free, -27 rests; `>` vs `>=` of later entries and `!held.assumed` are equivalent mutants), first entry, second phone (`adoptFromCloud` before the profile write, provider rebuilds on the restore ticks); midnight: the day is watched before the rest is asked (proposals_provider.dart:189-193), same as N2. Findings 3, 4, 6b.
- K3 The hold: an answer holds (`fell != null`), no answer holds (`!read`), a failed read holds (catch -> `read:false`); N2 and N5 both (`p.lower`, one place, :144-148); it follows the lifts (the provider watches `calendarWeekProvider`, which `invalidateWorkoutSurfaces` and the rollover rebuild). The hold is not tied to a goal: a user on Maintain or Build whose lifts fell also gets no "eat less" card (by plan).
- K4 The tap: other account (`stillOwner` under the lock, owner re-read after, `decide` refuses a changed owner), other pace (`was_pace`/`value` compared, said), a failed write (reported once, `profile[pace] != set.to` returns), a stored change without its record (said and shown; untested, finding 6a). `_oneTarget` cannot stay locked. Finding 5.
- K5 Providers: `paceCandidateProvider` rebuilds on profile, decisions, trend (a record, value equality), the day; `fallenLiftsProvider` on the calendar week (a workout write, the rollover) and the restore ticks only; no meal or step watcher; the walk over the box happens only when a card is found or a lowering card is up. `TargetHistoryService.read()` per rebuild is a parse of at most 400 maps. Clean.
- K6 The words: reason, change, note, done are true for every user who can get the card, except the "Your weight goes down" claim for a crash (finding 2) and a 50-99 kcal "slower pace" (finding 1). "Carbs and fat follow" is as true as the N2 note.
- K7 Writer and reader drift: `pace_preference` literal equals `kPaceKey`; patch keys equal `correctedTargetKeys`; payload 'value' / 'was_pace' / 'fell' / 'of' / 'kcal_*' (< 4 KB, code `n7` fits `^[a-z][a-z0-9_]{0,23}$`, migration 218:36); enum order only used by `code.index` for the sort (n7 after n5, ahead of n6: it takes a slot from T-cards when three are open); the sot_registry cites of every changed Dart file mapped through the diff hunks by script: 14 old cites, all present shifted, none stale. No `kCalorieCodes` reader got n7 by mistake (`lastCalorieAccept`, `firstCorrectionIsFree` keep it out; test pins it).
- K8 The first review's answers: 1 true (day watched before the rest); 2 true (`read:false`); 3 true (the note makes no strength promise); 4 half true (hand changes of 100 kcal and more only; finding 3); 5 true (test exists); 6 half true (code right, the "record did not follow" half untested, finding 6a); 7 true (`_oneTarget`, gate caveat finding 5); 8 true; 9, 10 true (plan text; weight test exists). The break list "47 tests of four files green" matches my 9 + 16 runs of two of them.
- K9 The tests: two breaks no test finds, by trying them: 6a and 6b (both `+16: All tests passed!`).

## Not done
- Did not run `burn_correction_accepts_test.dart` or `proposal_engine_test.dart` (only the changed assertions were read); ran `pace_proposal_test.dart` (9 pass), `slower_pace_card_behavioral_test.dart` (16 pass, unbroken) and one probe file of my own (deleted).
- No break of `_oneTarget` for N5 alone, no check of the Edit Profile screen by running it, no device run, no read of the live project (none allowed).
- Did not verify `sync_profile.dart` pushes the six numbers with the pace (N2 uses the same keys).
- The plan reviews' own claims about breaks 1-25 were not re-run.

## Triage

Five fixed, one left with its reason. Every fix has a break that a test finds; see the record.

## Tuning entry
- **2026-12-27** - blast-radius account - 6 findings; 0 false_alarm; tuning: ask of every "one step, then a bar" rule what it does at the calorie floor, and of every rule built on a trend whether it also reads the trend's own upper cap (`weightMovementOf`).
