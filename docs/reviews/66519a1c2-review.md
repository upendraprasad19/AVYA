---
reviewed_at: 2026-12-18T00:27:20+05:30
staged_against: 66519a1c2
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 6
verdict: accepted
verdict_note: accepted by the coordinator 2026-12-18 once all six findings were terminal (5 fixed, 1 stated) and CI was green on the fix commit; founder standing direction 2026-12-16.
---

# Code Review — 66519a1c2

Scope: `git diff origin/main...HEAD` (38 files). Scratch clone at head; 17 mutants run (list at the end). No P0 or P1 found.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/ai_coach/services/tool_dispatcher.dart:402 (`final distanceKm = (distanceRaw ?? 0) > 0 ? distanceRaw : null;`), tests `test/contracts/coach_log_time_distance_doors_test.dart`, `test/contracts/coach_log_set_bounds_doors_test.dart`
- **claim:** the dispatcher's "a 0 distance is not given" guard has no test. The duration twin is pinned, the distance one is not. With the guard weakened to `>= 0`, a payload `{reps: 0, weightKg: 0, sets: 1, distanceKm: 0}` makes `timeOrDistance` true, hands the rule `reps: null`, passes bounds and the type-field check for an unknown name, and writes an empty set that counts as logged. That is the bug class this batch exists to close. The server tool never sends a 0 distance, so only a replayed payload, an older server or the sheet could reach it, but the dispatcher states the rule itself.
- **verification:** mutant M2 (`> 0` to `>= 0` on distance): `coach_log_time_distance_doors_test.dart` 16/16 pass and `coach_log_set_bounds_doors_test.dart` 9/9 pass, so it survived. The same mutant on duration (M2b) fails 1 test. `grep -n "distanceKm': 0"` in the new test file has no hit; line 108 only passes a non-zero `distanceKm`.
- **suggested-fix:** add a dispatcher case with `distanceKm: 0` and `reps: 0` that must be refused by the rule's reps floor, and one with `distanceKm: 0` and reps 10 that takes the old path.
- **status:** fixed. Test 'F1' in `test/contracts/coach_log_time_distance_doors_test.dart`: a 0 distance with reps 0 is refused by the reps floor and writes nothing; with reps it takes the old path and stores no distance or duration key. The reviewer's mutant (`>= 0` on the distance) now reddens 1 test.

## Finding 2 — P2 — writer_reader_drift
- **file:line:** lib/features/ai_coach/services/tool_dispatcher.dart:431-440 (`storedWeightKg`), lib/core/services/workout_write_service.dart:469-474 (`_resolveLoggingType` data-shape fallback)
- **claim:** for a name the library does not know, a call with reps above 0, weight 0 and a duration reaches the writer as `{weight 0, reps R, duration D}`. The fallback reads `hasDur && !hasWeight` as `timed`. `fieldsClearedFor('timed')` then clears reps, so the user's reps are dropped without a word and the row is stored as a timed set. Before this change a call with reps and no duration was stored as `bodyweight_reps`, so a call that now adds `durationSeconds` loses what it used to keep. The dispatcher only covers the `reps <= 0` case (comment at :425-427). The same retyping applies when an exlog row for that name already exists with another stored type (the stored type is honoured only for cardio and distance), so a later duration call can retype the day's row and clear the earlier sets' reps and weight. The model-facing text invites the call: `durationSeconds` is described as "for a timed hold or a cardio session" and `reps` as optional.
- **verification:** read `_resolveLoggingType` and `fieldsClearedFor` (workout_write_service.dart:103-122, :437-470). Not run end to end. A grep of the new door tests shows no case with an unknown name, reps above 0, weight 0 and a duration.
- **suggested-fix:** refuse (as `logSetTypeFieldError` does for type mismatch) or pass a hint so the stored type is deterministic when reps and a duration both come with an unknown name; or state the drop in the tool's `durationSeconds` text ("omit reps").
- **status:** fixed, verified first in `logExercise` (`workout_write_service.dart`: the type is resolved over the stored AND the incoming sets and every set is re-shaped by it). Two changes in `_executeLogSet`: (a) the type-field check judges by `WorkoutWriteService.knownLoggingTypeOf(name, date)`, the library's type, else the type of the row the day already holds, so a duration onto a stored rep row (it was appended as an EMPTY set) and reps onto a stored timed row (it retyped the row) are refused; the tag draft and the sheet's check use the same function. (b) a name nothing knows yet, with no distance, is made one shape: with reps it is a rep log as that call always was (the duration is not stored), with a duration and no reps a timed log with weight 0. Tests 'F2' (two) and the draft case; mutants 43, 44, 45 red.

## Finding 3 — P3 — guard_without_its_mirror (test proves less than it claims)
- **file:line:** lib/features/ai_coach/services/tool_dispatcher.dart:431-436 (`storedWeightKg` condition `distanceKm == null`)
- **claim:** the `distanceKm == null` term is unpinned. Without it, a log with a duration, a distance and a weight (a weighted ruck, unknown name, hint `cardio`) loses its weight although the writer keeps weight for cardio.
- **verification:** mutant M8 (`reps <= 0 && distanceKm == null` to `reps <= 0`): all 25 tests in `coach_log_time_distance_doors_test.dart`, `coach_log_set_bounds_doors_test.dart`, `log_set_card_summary_test.dart`, `compass_redesign_test.dart`, `coach_draft_bounds_behavioral_test.dart` and `zero_set_completion_behavioral_test.dart` pass.
- **suggested-fix:** one case: unknown name, weight 10, duration 1800, distance 3 stores weight 10 with type `cardio`.
- **status:** fixed. Test 'F3': a weighted ruck keeps its weight as cardio. The reviewer's mutant (the shape rule ignoring the distance) now reddens 1 test.

## Finding 4 — P3 — guard_without_its_mirror (test gap)
- **file:line:** supabase/functions/_shared/tools/workout/logSet.ts:85-92 (intentBuilder `given(...)` spreads), tests `supabase/functions/_shared/tools/__tests__/logSet_test.ts`
- **claim:** the plan says "a payload with neither behaves exactly as before" and "only a value above 0 counts", but no test sends `durationSeconds: 0` or `distanceKm: 0` with reps and checks the payload keys. A regression that sends the 0 value through leaves downstream behaviour the same (the dispatcher ignores a 0), so it would also change the intent payload that an older app build, the action log and the tool card read.
- **verification:** mutant M10 (`given(args.durationSeconds)` to `args.durationSeconds !== undefined` in the payload spread): `logSet_test.ts` 14/14 and `parity_text_rules_test.ts` pass.
- **suggested-fix:** add a call `{reps: 10, durationSeconds: 0, distanceKm: 0}` and assert the payload has exactly today's four keys.
- **status:** fixed. `logSet_test.ts`: reps with a 0 duration and a 0 distance build exactly the old four-key payload and preview. The reviewer's mutant now reddens 1 test.

## Finding 5 — P3 — blast_radius_mismatch (second commit's test)
- **file:line:** test/ai_coach/coach_tag_tile_lines_behavioral_test.dart:733-736
- **claim:** the midnight fix reads one second later when half an hour later crosses the IST day. If the turn itself is stamped in the last second before IST midnight, `turn + 1 s` is also the next day and the test fails again (a one-second window, plus setup time between the stamp and the read). In the last half hour the test also no longer pins the "30 minutes later still open" read; it pins only a 1 s read. Product code unchanged, so no product risk.
- **verification:** read the diff (`git show 66519a1c2`); not run.
- **suggested-fix:** pick the read time as `min(turn + 30 min, end of turn's IST day minus 1 s)` or pin the clock with the existing `nowWall` seam.
- **status:** fixed. When half an hour later is another IST day the test reads at the turn's own instant, which is always its own day. On every other run it still pins the 30-minute-later read.

## Finding 6 — P3 — writer_reader_drift (card line)
- **file:line:** lib/features/ai_coach/widgets/tool_confirm_card.dart:500-506 (`distanceKm.toStringAsFixed(1)`)
- **claim:** the approval card prints the distance with one decimal, while the dispatcher stores the exact value (the writer keeps 3 decimals, `roundKm`). A user who says 5.25 km sees "5.3 km" on the card and gets 5.25 stored. The card's stated purpose (OI-693) is to show what it will save. Train's chips print one decimal too, so it is consistent with Train, but not with what is stored.
- **verification:** read `logSetCardSummary` and `roundKm` (workout_write_service.dart:~523). Mutant M6 (`toStringAsFixed(2)`) is caught by `log_set_card_summary_test.dart`, so the one-decimal choice is pinned on purpose.
- **suggested-fix:** none needed if the founder accepts Train's rounding; otherwise print up to 2 decimals without trailing zeros.
- **status:** accepted as built, stated. The card prints the distance as Train's set chips do (one decimal, pinned on purpose); the stored value keeps the writer's three decimals. Showing more decimals on this one card would make it differ from every other place the app prints a logged distance.

## Checks that found nothing

- Writer/reader trace for the new fields. Library types in the seed data are only `weight_reps`, `bodyweight_reps`, `timed`, `cardio`, `distance` (counted in `assets/data`), so `logSetTypeFieldError` is correct for every library string. `weighted_bodyweight` comes only from custom data and is treated as a rep type, as intended. `libraryLoggingTypeOf` is a verbatim extraction of the old loop (same `break`, same catch). Cloud push clamps a per-set duration to 3600 (sync_workout.dart:517-529, `wls_duration_secs_realistic`), the same for Train rows. No new CHECK is violated by a coach row. PR detection reads weight types only (exercise_pr_flags.dart:316-324). `loggedNameForPlannedExercise` is name-based, so a timed row with only `duration_sec` counts as logged.
- Old path: server `reps: min(0).optional()` with `reps ?? 0` into the rule gives the old refusal for 0 or absent reps, with the rule's sentence instead of Zod's. That is the only visible change for the old path and it is the stated one. The dispatcher and the tool agree on which inputs take the old path (checked: reps 0 plus duration, reps absent plus distance, negative duration with distance).
- Helpers `timedSecondsTooLong`, `cardioMinutesTooLong`, `kmTooFar` after the refactor: negative, NaN and Infinity inputs give the same booleans as before (checked by reading the rule's order of returns).
- `withoutLogSetTimeFields` cannot hide a change to any other declaration. It throws unless both fields are `nullable`, `reps` is nullable, and `required` has no reps; a mutation of an unrelated logSet text (M15) reddens 3 parity tests. The removed `water_sizes_test.ts` cases are replaced by one regex pinned to `draft_logging_types_fixture.json`; the water-line assertion (`on === base.replace(WATER_LINE_OLD, waterSizesLine())`) is kept.
- Manual: `captain_manual.ts:597` ("logSet (cardio walk) if user provides duration") is now true. No manual line says logSet cannot take a duration.
- Registry: 41 changed `sot_registry.yaml` cites of changed files compared base-line text to head-line text; all equal. The 9 unchanged cites of changed files point at equal text. `closed_issues.md` diff is 22 insertions, 0 deletions. OI-697's "15 library names" matches 8 cardio plus 7 distance rows.

## Mutants run (all in the scratch clone, restored after each)

| id | mutation | result |
|---|---|---|
| M1 | tool `nonZero` passes 0 | killed (logSet_test.ts, 1 fail) |
| M2 | dispatcher distance guard `>= 0` | SURVIVED (finding 1) |
| M2b | dispatcher duration guard `>= 0` | killed (1 fail) |
| M3 | dispatcher hint `cardio` becomes `distance` | killed (1 fail) |
| M4 | `logSetTypeFieldError` rep branch `> 0` to `>= 0` | killed (2 fail) |
| M5 | draft per-set branch drops `distanceKm` | killed (1 fail) |
| M6 | card `toStringAsFixed(2)` | killed (1 fail) |
| M7 | sheet timed payload sends the typed value as `reps` | killed (1 fail) |
| M8 | `storedWeightKg` drops `distanceKm == null` | SURVIVED (finding 3) |
| M9 | server `LOG_DISTANCE_MAX_KM` 301 | killed (both Deno files) |
| M10 | tool payload spreads on `!== undefined` | SURVIVED (finding 4) |
| M11 | `durationText` `sec % 60 < 1` | equivalent mutant (integer input), not counted |
| M12 | sheet timed `isComplete` SEC `>= 0` | killed (1 fail) |
| M13 | draft hint always `distance` | killed (3 fail) |
| M14 | tool intent `reps ?? 1` | killed (1 fail) |
| M15 | unrelated logSet field text changed | killed (3 parity fails) |
| M17 | zod `reps.min(-5)` | equivalent (the rule refuses negative reps either way) |

## Not checked

- No device run, no live Edge Function call, and no run of the full Dart or Deno suites (rule). Finding 2 is by reading, not by an executed write.
- `docs/plans` and the plan's review rounds were not re-read beyond the PR 1 section; the diagnose doc's list of 33 mutants was not compared to mine line by line.

## Founder triage notes

Coordinator: every finding was re-read in the code before it was acted on. Finding 2 was read in `logExercise` and turned out wider than stated (an empty set appended to a stored rep row), so the fix covers the stored row's type too.

## Tuning entry
- **2026-12-18** - blast-radius platform - 6 findings; 0 false_alarm; tuning: none (3 of 6 are surviving mutants of guards whose twin was pinned: the "mirror of a pinned guard" check found them).
