---
reviewed_at: 2026-12-26T08:32:24+05:30
staged_against: fc70b411d293f81a64a229d74f4735fd2b5c0bd6
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, blast_radius_mismatch, history_reader, inserted_lines_cites, docs_false_statement]
findings_count: 4
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; GitHub's checks were green on the reviewed commit.
---

# Code Review — coach-sheet-as-train (base f2752696c, head fc70b411d)

No P0, no P1. No test or Dart command was run (brief forbids it); every claim below is read from the tree at fc70b411d.

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** lib/features/ai_coach/widgets/log_workout_sheet.dart:138-148 (`isComplete`), 154-157 (`boundsError` returns null when `!isComplete`), 463 (`onPressed: _allComplete && boundsError == null`)
- **claim:** harm (b): the button is grey with no line above it for a typed 0 in the one box a timed, cardio or distance row is about (SEC 0, MIN 0 or 0.00, KM 0). Train says why (`kEnterDurationMessage`, `kEnterDistanceMessage`). This is named in the plan ("a 0 for a time or a distance is not explained in words", plan-review P3-2 accepted), so it is a known and accepted gap, not a surprise. The mirror of the same gap is new with this diff: a day of four rows where the third is a run with MIN `0` stays grey and nothing marks WHICH row.
- **verification:** `sed -n 138,157p` of the file; the tests `a run` and `a carry` assert `said(tester) == null` for the 0 case, so the silence is pinned on purpose.
- **suggested-fix:** none needed to merge. If wanted: let `boundsError` return Train's `kEnterDurationMessage` / `kEnterDistanceMessage` when a typed (not blank) 0 makes the row incomplete.
- **status:** fixed. A typed 0 for a time or a distance is explained in Train's words.

## Finding 2 — P3 — writer_reader_drift
- **file:line:** lib/features/ai_coach/widgets/log_workout_sheet.dart:138-148 (`isComplete` default branch `_ => true`) against lib/features/train/services/log_exercise_logic.dart:316-322 (`case 'weight_reps'`: `weight <= 0` is refused)
- **claim:** a `weight_reps` row (516 library exercises) with KG typed `0` is complete, passes `logSetBoundsError` (null type: weight 0 is inside) and is stored as a 0 kg set; Train refuses it ("Enter weight before marking complete"). For an OWN `weight_reps` exercise the writer's shape inference (`workout_write_service.dart:490-498`, `hasWeight` false) then stores `bodyweight_reps`, so a 0 kg typed in the sheet changes the stored type of the row; a later Train log with weight on the same day retypes it again. The plan lists this as a choice ("Refusing a typed 0 kg ... the coach's store path takes it, from the sheet and from the chat") and the sheet allowed 0 kg before this diff, so it is not a regression.
- **verification:** `sed -n 310,335p lib/features/train/services/log_exercise_logic.dart`; `sed -n 474,500p lib/core/services/workout_write_service.dart`. No test types KG `0` on a weight row.
- **suggested-fix:** keep as decided; add a test that pins the decision (KG `0` on a `weight_reps` row is live and stores 0 kg), so a later "fix" in one door does not make the two differ unseen.
- **status:** fixed. The decision stays and a test pins it.

## Finding 3 — P3 — docs_false_statement
- **file:line:** docs/diagnoses/2026-12-26-coach-sheet-asks-every-exercise-for-kg-6d97b2.md, `regression_test_planned` ("eight behavioural tests")
- **claim:** `test/ai_coach/log_workout_sheet_boxes_test.dart` has 10 `testWidgets` (`grep -c "testWidgets(" = 10`): one fonts warm-up and nine behavioural ones. The plan's section 4 lists the same nine. "eight" is wrong by one.
- **verification:** `grep -c "testWidgets(" test/ai_coach/log_workout_sheet_boxes_test.dart`
- **suggested-fix:** say "nine".
- **status:** fixed. Ten, with the one added now.

## Finding 4 — P3 — blast_radius_mismatch / guard_without_its_mirror
- **file:line:** lib/features/ai_coach/widgets/log_workout_sheet.dart:171-180 (`boundsError`, the type-field check) with lines 79-83 (`type`)
- **claim:** for an OWN exercise the sheet's `type` is the plan row's, but the type-field check runs on `knownLoggingTypeOf(logName, today)`, the day's stored row. When they differ (own exercise planned as a time, today's row holds reps) the line above LOG WORKOUT reads "X is logged by reps. Give the reps." and the row has no REPS box: a dead end with a message about a box that is not there. The plan names this ("cannot be logged here", goes away with OI-266). Reported only so the record shows the seat saw it; the same also happens the other way round (row of a time, plan says reps).
- **verification:** read of lines 79-83 and 171-180; `logSetTypeFieldError` at log_exercise_logic.dart:206-221.
- **suggested-fix:** none for this merge; the plan owns it. A cheap mirror would be to take the stored row's type for `boxes` too, when the library has none.
- **status:** no change here. The message is right about what the store would do and a test pins it now; the type itself becomes one answer in OI-759, the next branch to land.

## Seat notes

K1 (lib/ diff line by line): no crash found. A null plan value, an empty text, a text that is no number (`double.tryParse` null -> row incomplete, never a throw), an unknown or non-String `logging_type` (`switch` falls to null / default boxes, tested), a lone `.` (blank only where the box may be blank), a 5-digit prefill beyond a box's limit (the formatter is never stricter than the text there), a controller that is gone (controllers are disposed only in the State's `dispose`, after the children's own). `_logNameAndType` swallows any throw and falls back to `(exerciseId, null)`: then `logName` is the id even when `coachExerciseNameForId` would have answered (only `coachExerciseNameForId` can throw; `libraryLoggingTypeOf` guards itself): same as before this diff. The cite shifts of `docs/sot_registry.yaml` were checked by hand (K7). `formatExactDistance` and `formatExactDuration`: every typable value gives the right text; I walked the regex `\.?0+$` over `10.000`, `100.0`, `5.100`, `0.5`, `1.0`. `logSetCardSummary`: the model's own payload with weight 0 and reps above 0 now prints "10 reps x 3 sets" (was "0kg x 10 x 3 sets"), as the plan says in section 3.4.

K2 (isComplete / boundsError / payload): no input found where the button is live and the payload differs from the boxes. Checked: `_value` (trim, `double.tryParse`, `.` blank only if `_mayBeBlank`), `_seconds` (SEC box as whole seconds, else MIN through `cardioMinutesToSeconds`, which is Train's parser; `0.00`..`0.00x` min rounds to 0 s and is incomplete), `_reps` (only a REPS box counts; other rows send `reps: 0` and hand the rule `reps: null`), `_kg` (0 when blank and allowed), `_km`, SETS (`int.tryParse`, `?? 1` unreachable behind `isComplete`). Grey with no reason: a typed 0 time or distance (Finding 1), and a stored-row/plan type mismatch shows a message that names a missing box (Finding 4). A weight row with KG 0 is live (Finding 2).

K3 (controllers): created once per row in the constructor from `boxes` (type is fixed, so `values` never changes shape), disposed once in the State's `dispose`; `onChanged` calls `setState` on the State, which is alive while any box is. Focus: SETS and every box but the last of the last row have Next; the last box of the last row has Done (`identical(c, _captures.last)`), also for rows of one box (REPS alone, SEC alone). The rows live in a lazy `ListView.separated(shrinkWrap)`: Next from the last box of a row to a row that is not built yet is the same as before this diff. Nothing wrong found.

K4 (dispatcher's one line): callers of `_executeLogSet`: the sheet (adds the key only for an own exercise the plan calls cardio), the model's `logSet` tool (the server's `intentBuilder` names its keys one by one, `supabase/functions/_shared/tools/workout/logSet.ts:82-95`: no `loggingTypeHint` can come from the model), a queued intent (persisted payloads of older builds have no such key: `== 'cardio'` is false, the old `null`), the tag draft (does not use the dispatcher, `conversational_log_handler.dart:566` calls the writer with its own hint). With a distance the line is untouched. Without a distance and without the word it is `null` as before. Only the new combination (duration, no distance, the word) differs. No other caller stores another type than before.

K5 (stored row vs Train, six types): library types: the writer resolves by the library first (`_resolveLoggingType`), then `fieldsClearedFor` re-shapes both, so the stored row is Train's for `weight_reps`, `bodyweight_reps`, `weighted_bodyweight`, `timed` (weight 0, reps 0, seconds), `cardio` (seconds, km only if above 0, reps cleared), `distance` (km, kg, reps cleared). Own exercises: `cardio` (minutes alone via the new hint; with km via the distance branch), `distance` (hint `distance` when km given), `timed` (shape: duration, no weight -> timed) are Train's; own `bodyweight_reps` and own `weight_reps` with weight are Train's by shape; own `weighted_bodyweight` is stored as `weight_reps` (or `bodyweight_reps` with a blank kg) from the sheet AND from Train (Train's hint is ignored for anything but cardio/distance): equal, and the plan says so. Differences: Finding 2 (weight 0). Train `source` is `active_workout`, the sheet's is `ai_coach`, as for every coach log.

K6 (tests): the ten tests of the new file and the two older sheet tests in `compass_redesign_test.dart` (OI-693 group; they pin a timed row's 0, 21601 and "logged by time" silence, which makes several breaks I first listed red) cover the boxes, bounds, payload keys, the hint (five payloads) and the card line well. Breaks I expect to stay GREEN (coordinator to run on GitHub), each exact text unique in its file:
1. file `lib/features/ai_coach/widgets/log_workout_sheet.dart`, from `      loggingType: null,` to `      loggingType: type,` (the sheet then skips the 500 kg ceiling for a carry or a run, which the dispatcher still applies: nothing types a KG above 500 on a carry; the carry test types 24). Expected red: none.
2. same file, from `          type: libraryType ??\n              WorkoutWriteService.knownLoggingTypeOf(logName, nowWall()),` to `          type: libraryType,` (the day's stored row no longer judges an own exercise). Expected red: none (no test of the sheet has a stored row of today).
3. same file, from `cardioMinutesToSeconds(values[_Box.minutes]?.text ?? '')` to `((_value(_Box.minutes) ?? 0) * 60).floor()` (MIN `0.01` becomes 0 s: incomplete, where Train takes 1 s). Expected red: none (the tests type 10, 12.5, 361, 0).
4. same file, from `      (b == _Box.kg && (type == 'distance' || type == 'weighted_bodyweight'));` to `      (b == _Box.kg && (type == 'distance' || type == 'weighted_bodyweight' || type == 'weight_reps'));` (a weight row may stay blank: Finding 2's neighbour). Expected red: `a weight row still needs its weight` (canLog false at the start) and the `compass_redesign_test.dart` KG-garbage test; I expect this one RED, listed as a control.
5. file `lib/features/ai_coach/widgets/tool_confirm_card.dart`, from `  final kg = w is double ? formatWeightDisplayValue(w) : w;` to `  final kg = w;` Expected red: `log_set_card_summary_test.dart` ('60kg' vs '60.0kg'), `compass_redesign_test.dart` 'Log Bench Press'. A control.
6. file `lib/core/utils/cardio_format.dart`, from `  final under = km < 1;` to `  final under = km <= 1;` Expected red: `log_set_card_summary_test.dart` 'a distance is said as it is stored' (1.0 -> '1000 m'). A control.
The first three are the ones I think nothing catches.

K7 (documents): checked against the code. The plan, the record and the diagnosis agree with the code on boxes, digits (REPS 3.0 in the sheet, 2.0 in Train), order, the one word `cardio`, 872/516/239/102/8/7 (re-counted from `assets/data/exercise_library.json`), 399 of 872 wrong for the template guess (re-run: 399, also with `handstand` and `l-sit`, which the OI-759 text leaves out of its list: not false, incomplete), `workout_log_exercises` columns, line cites `log_workout_sheet.dart:184` (payload), `:102` (boxes), `tool_dispatcher.dart:380` (`_executeLogSet`), `set_input_row.dart:167` (`_buildInputs`). One false statement: the diagnosis says "eight behavioural tests", there are nine (Finding 3). `workouts.md` has no false statement (every box, digit, blank rule and the sentence on the hint match the code). OI-697 in `closed_issues.md`: status, dates, surfaces and outcome match; the entry is gone from `open_issues.md`; OI-759 and OI-760 exist. `docs/sot_registry.yaml`: the dispatcher got +5 lines after line 477 (hunks `475,0 -> 476,3` and `477 -> 480,3`); the three cites after it were moved by +5 and each lands right: `669-694` (`_executeRequestCompletionTile`, doc comment starts at 666 in the new file as the old range started at its old doc comment), `825-849` twice (`_saveCoachInjuryToProfile`), `line: 1469` (the `box.put('current_plan', ...)` line); `230-237` is above the hunk and unmoved. Every other cite of the four changed lib files in the registry is `1-9999`. The bare `tool_dispatcher.dart:529` in the prose of a registry note (line 16542) was already stale before this diff (the method is at 700). The changed `method:` strings of the sheet rows read true.

Not done: no Dart, Flutter or test run (forbidden); the 44 + 20 breaks of the diagnosis were not re-run; no check on a device or at 320 dp; the server's `logSetPreview` fallback text (`"${distanceKm} km"`) was read but not compared with the app's card (coach prose is not pinned by `coach-one-rule.md`, row `tool:logSet` pins the bounds only); `PlannedExercise` and swap writers were not re-read for plan F3 ("a swapped row carries the type"); the web build and Safari were not considered (no regex lookbehind was added: checked).

## Triage notes
Four of four terminal. Breaks 1 to 3 of the seat notes have a test each now.

## Tuning entry
- **2026-12-26** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (a diff that cites per-type expectations is best read against the older tests of the same widget: two OI-693 tests in compass_redesign_test.dart turned three of the seat's first break ideas from green to red).
