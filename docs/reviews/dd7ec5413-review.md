---
reviewed_at: 2026-12-17T18:34:32+05:30
staged_against: dd7ec5413
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, asserted_fixture_value, missing_input, function_exception_swallow]
findings_count: 5
verdict: accepted
verdict_note: accepted by the coordinator 2026-12-17 (founder standing rule 2026-12-16): no P0/P1; findings 1, 2, 3, 5 fixed and mutation-proven in the fold commit, finding 4 filed as OI-694; CI green on the fold commit before the merge.
---

# Code Review — dd7ec5413 (PR 551, "PR 2b", OI-604 part 2)

Scope: commits 7f28208c8 and 63b5d78dc (head dd7ec5413 is a merge of main). Everything below was run in a private
clone (scratchpad `seat551`, detached at dd7ec5413); nothing inside the repo or its worktrees was edited.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/train/services/log_exercise_logic.dart:126-150 (`logSetBoundsError`), lib/features/ai_coach/widgets/log_workout_sheet.dart:49-56 (`isComplete`) and :58-69 (`boundsError`), lib/features/ai_coach/services/tool_dispatcher.dart:396-398 and :437-443
- **claim:** Claim A ("the sheet never confirms what the dispatcher then refuses") is false for a SETS box of `0` (also `00`). The rule checks only the UPPER half of sets (`sets > 20`); the mirror, `sets < 1`, is unguarded. The sheet's SETS box (`WardNumberInput` 2.0) accepts `0`, `isComplete` is true (`int.tryParse('0')` is 0, not null), `boundsError` is null, LOG WORKOUT enables and the intent is built with `sets: 0`. `_executeLogSet` passes the rule, builds `List.generate(0, ...)`, and `WorkoutWriteService.logExercise` returns `WriteResult.fail('sets must be non-empty')` (workout_write_service.dart:173-174), so the card fails with that internal wording after a confirmed APPLY. The server tool has the mirror outside the port (`logSet.ts`: `sets: z.number().int().min(1)`), so coach tool and app rule differ on `sets` (rule 25 says a difference is a defect) and the "port is the only bound" comment in logSet.ts is not quite true for the lower side.
- **verification:** probe widget test (added to my clone of `log_workout_sheet_completed_day_test.dart`, same `open()` fixture): `PROBE sets=0 ... enabled=true line=false`, `sets=00 enabled=true line=false`. For comparison the existing 21-sets case shows the line and disables the button. Dispatcher side by code read (workout_write_service.dart:173).
- **suggested-fix:** add the lower bound to the one rule (`kLogSetsMin = 1`, `sets < kLogSetsMin` returns a message such as "A log holds at least 1 set.") in the Dart rule AND the TS port, add `sets: 0` rows to `log_set_bounds_fixture.json` (both sides read it), then drop the tool's own `.min(1)` if the port covers it; add a sheet test entering `0`.
- **status:** fixed in the fold commit: `logSetBoundsError` (Dart) and its port refuse a count below 1 (`kSetsTooFewMessage` / `SETS_TOO_FEW_MESSAGE`, `A log needs at least 1 set.`); four fixture rows; the sheet shows it for `0` and `00` and disables LOG WORKOUT, the dispatcher refuses with it. The tool's field `.min(1)` stays as a floor that answers first, like reps. The edit sheet's legacy aggregate row keeps what it did for a changed 0 (pinned). Mutants: the Dart bound dropped (5 red), the TS bound dropped (3 red), the edit sheet refusing 0 (1 red).

## Finding 2 — P2 — writer_reader_drift
- **file:line:** lib/features/ai_coach/services/conversational_log_handler.dart:317-338 (`draftBoundsError`, `type` = the model's raw string when `timed`/`cardio`), :480-486 (`logExercise` is called WITHOUT a type), lib/core/services/workout_write_service.dart:416-453 (`_resolveLoggingType`: library row first, then the data shape)
- **claim:** the draft helper keys the rule on the type the MODEL wrote, but the writer never receives that type; it resolves the type from the exercise library (or the set shape). The two can differ, in both directions: (a) the model labels "Bench Press" `timed` (or `cardio`): `draftBoundsError` passes no weight/reps check, the writer resolves `weight_reps` from the library and stores reps 500 / weight 900. This is exactly the "a type the model chose must not skip the bounds" hole the author closed for invented strings, left open for the two strings that are allowed to skip. (b) the model labels "Push Up" `bodyweight_reps` (or anything non-timed/cardio) with a weight: the null-type rule refuses weight over 500 although the writer would clear the weight for a library `bodyweight_reps` row (Train would never hold it). The diagnose doc's `forbidden_patterns_checked` and `kDraftLoggingTypes` ("the types the draft saves") assume the label is what the writer uses; it is not (the fixture's own `not_saved` list is also wrong the other way: the writer saves any type).
- **verification:** probe in my clone, `DraftExercise(name: 'Bench Press', ...)` through `draftBoundsError`: `timed [reps 500, kg 900] -> null`; `weight_reps [reps 500, kg 900] -> 0:Weight must be <= 500 kg`; `bodyweight_reps [reps 10, kg 600] -> 0:Weight must be <= 500 kg`; `distance [reps 100] -> 0:Reps must be <= 60`; `cardio [reps 100] -> null`. Writer behaviour by code read (no type is passed to `logExercise`).
- **suggested-fix:** derive the type the way the writer does (extract `_resolveLoggingType`'s library-then-shape step as a pure helper, or call a public resolver) and feed THAT to `logSetBoundsError`; if that is too wide, always pass a null type for reps and weight (strictest) and let the card's edit sheet fix a bodyweight row. Add a test where the model's label and the library type disagree, mutating the helper to use the label.
- **status:** fixed in the fold commit: `draftBoundsError` runs the rule with a NULL type for every non-cardio exercise, as the sheet and the dispatcher do, because the writer resolves the type from the library and not from the model's label. Stated in the code and the diagnose doc: a set carrying reps above 60 or a weight above 500 kg is refused whatever its label (so a `bodyweight_reps` label with 600 kg is still refused; the user edits the set). Tests over six labels; mutant (the `timed` label trusted again) 1 red.

## Finding 3 — P3 — blast_radius_mismatch (registry row coverage)
- **file:line:** docs/architecture/coach-one-rule.md (the `fn:ai-media-proxy` row "workout logging types in the media prompt", about line 175; no `fn:ai-proxy` twin near line 134), supabase/functions/_shared/testdata/draft_logging_types_fixture.json
- **claim:** `icbfLogInstructions` (the CHAT prompt, served by ai-proxy) changes in the same commit with the same sentence (`cardio (minutes)`, example without distance), but only the media function has a registry row for it. The header says each surface has one row per rule it states. Also the fixture and `kDraftLoggingTypes` are described as "the logging types the tag draft saves" while `weighted_bodyweight` is saved too (it is listed under `not_saved`), so the name overstates; it is the list the PROMPT names.
- **verification:** `deno` run of both builders with `{waterSizes: true}` and all `mealItems`/`workoutAsk` combinations: no `distance`/`km` text left in either (8 combinations, 0 hits). `grep -n "logging types" docs/architecture/coach-one-rule.md` shows the media row only. The registry test passes on CI, so the gap is in the test's reach, not a red.
- **suggested-fix:** add an `fn:ai-proxy` row for the same rule pointing at the same fixture, and reword the fixture `_note` / `kDraftLoggingTypes` doc to "the types the prompt names".
- **status:** fixed in the fold commit: a `fn:ai-proxy` row for the chat tag instructions (same fixture, same test); `kDraftLoggingTypes` and the fixture now say 'the types the model is told to send' and the fixture key is `not_named`.

## Finding 4 — P3 — writer_reader_drift
- **file:line:** lib/features/ai_coach/services/conversational_log_handler.dart:271-276 (`draftExerciseSets`, cardio branch), lib/features/ai_coach/widgets/workout_log_confirm_card.dart:541-546 (`_summary`)
- **claim:** the PR's premise is "the draft saves minutes only", but the cardio branch still treats a distance-only exercise as loggable (`mins <= 0 && distanceKm <= 0` is the only empty test): it writes one set with `durationSec: 0` and drops the km, and the card still prints `5.0km` for it as if it were kept. With the prompt no longer offering a distance field, a model that still sends `distance_km` (the client parses it: ai_coach_provider.dart:2518) now shows a number the save discards.
- **verification:** code read only (not run). The client parse of `distance_km` is a plain `as num?`, so an old-style numeric reply does not crash; a string value would throw (pre-existing).
- **suggested-fix:** make the cardio branch require `mins > 0` and have the card drop the km part (or say "distance not saved"), with one test each.
- **status:** filed as OI-694 on docs/audit/open_issues.md (pre-existing; verified in the code: `draftExerciseSets` writes minutes only, the card prints the km). It shares one decision with OI-693.

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** lib/features/ai_coach/widgets/workout_log_confirm_card.dart:144 (`canLog = draftHasLoggableSet(draft)`), lib/features/ai_coach/services/conversational_log_handler.dart:476-479
- **claim:** the card's CONFIRM stays enabled when EVERY exercise is over the rule: `canLog` knows only "has a set that carries something". The tap then runs a full failed attempt that writes nothing (the row text does say why, and the pencil/DISCARD are the way out, so there is no loop). The user is asked to confirm what cannot be saved; the mirror of the OI-361 rule (nothing to write, nothing to confirm) is not applied to "nothing the rule allows".
- **verification:** code read; `draftBoundsError` is not consulted by `canLog`. Not run.
- **suggested-fix:** `canLog` also requires at least one exercise with `draftBoundsError == null` (one helper, shared with the submit as OI-361 did).
- **status:** fixed in the fold commit: the card enables CONFIRM on `draftHasConfirmableSet` (an exercise with a set and none past the rule); the 'no sets' line still follows `draftHasLoggableSet`. Widget test (every exercise past the rule: disabled, rows say why, nothing written; a mixed draft: enabled). Mutants: the predicate ignoring the bounds (1 red), the card back on the old check (1 red).

## Checked clean

1. Sheet vs dispatcher (all cases except sets 0, Finding 1): both call `logSetBoundsError(weightKg, reps, sets, loggingType: null)` on the same parsed values (`_confirm` builds the payload with `double.tryParse`/`int.tryParse` of the same text `boundsError` parses). Probe of the sheet: `500.00` enabled, `500.001` is cut to `500.00` by the 4.2 box, `1e2`, `NaN`, `Infinity`, `-0` are rejected by the formatter (text unchanged), `007` becomes `00`; so NaN / negative-zero cannot reach the rule. Reps `0` and `61`, weight `501`, sets `21` refused on both; `weight 0` allowed on both.
2. Tag draft, other cases: reps-only and weight-only sets pass (each is passed only when above 0); a blank row before a bad row keeps the row index (`DraftBoundsIssue(i, ...)`, mutant M2 below reddens a test); more than 20 carrying sets gives the count line (probe: `weight_reps` and `timed` with 21 sets both `null:A log holds at most 20 sets.`); a failed exercise is retried only on a CONFIRM tap, with edit and DISCARD available (card code), so no automatic loop. (Types: see Finding 2.)
3. Other callers: `grep` of lib/ and supabase/functions/ finds `createCustomExercise` callers (dispatcher :661, create sheet :448), `createTemplate` (dispatcher :1714 only), `submitWorkoutDraft` (card :115 only); no other door writes a template or custom-exercise name (`upsertTemplate`/`upsertCustomExercise` callers are the builder, the repository writers and the edit sheet, whose name is read-only). No second copy of 3 or 60 for names: the only `60` hit is `_refusalName` (workout_repository.dart:1633, a display clip of a quoted name, not a bound); `3-60` survives only in `parity_text_legacy.ts` as the OFF-switch text, by design; prompts, captain manual and tool descriptions carry none.
4. Template Builder: unchanged edit of a stored long name saves, a rename to another long name is refused, to 60 saves, clearing is refused (tests plus mutants M3, M4 below); a create opened with `editData` and no `templateId` passes `originalName: null`, so the length is checked (the mutant for this is in the author's list); `maxLength` is null for a stored name over 60 so the field never cuts it. Emoji: Flutter's `maxLength` counts characters while the rule counts UTF-16 units, so a name can show `40/60` and still be refused with "60 characters or less" (the plan states it); I did not run it (unverified, see below).
5. Server port vs app rule: I enumerated all 65536 UTF-16 units through Dart `String.trim()` and through `dartTrim`: both strip exactly `9-d,20,85,a0,1680,2000-200a,2028,2029,202f,205f,3000,feff` (identical sets). Zero-width U+200B and U+180E are stripped by neither; length is UTF-16 units on both sides (a lone surrogate is 1, an emoji 2). JS `trim()` differs from Dart only on U+0085.
6. zod: I built `toolToFunctionDeclaration` for `createCustomExercise` and `createCustomTemplate` at c1c820f29 and at dd7ec5413 and diffed the JSON: the only difference is the exercise name description (`3-60` to `1-60`); the template declaration is byte-identical. A non-string name (`undefined`, `null`, 5, `{}`, `["a"]`) fails with zod's own type message and never reaches the refine; `""`, `"  "` give the empty message; a 61-char name gives the length message.
7. Prompts: both builders with the opt-in ON, 8 option combinations each: zero `distance`/`km` hits; the client keeps parsing a numeric `distance_km` (ai_coach_provider.dart:2518, 2530) without a throw.
9. Docs: `check_sot_registry_parity` PASS, `check_sot_registry_citations` PASS (0 unresolved dated >= 2026-08-01); I spot-checked 8 shifted `line_range` cites in conversational_log_handler.dart and the dispatcher against the +1 import / +2 / +6 hunks: correct. `pinned` rows: both tool files import `customNameError` from `custom_name_rules.ts`. The `own:` reasons hold: `WorkoutRepository.createCustomExercise` (workout_repository.dart:1347-1480) validates only name and the defaults' bounds, no category or logging-type check; the Template Builder screen has no sets / exercises-per-day / days ceiling (grep of the screen), only the tool's zod (`min(1).max(10)`, `.max(15)`, `.max(7)`, day name `.max(40)`).

## Mutants run (my clone; each applied once, match count 1, restored)

Dart (tests: coach_draft_bounds_behavioral, coach_log_set_bounds_doors, template_builder_name_guard, draft_logging_types_parity, custom_name_parity, log_workout_sheet_completed_day; baseline +40 green):
- M1 sheet `boundsError` passes `sets: null`: RED (1, the sheet 21-sets case).
- M2 `DraftBoundsIssue(i, e)` replaced by a compacted index (blank rows not counted): RED (1, "the set is named by its row, blanks counted").
- M3 builder compares `trimmed == originalName` (untrimmed stored name): RED (1).
- M4 `templateBuilderNameMaxLength` boundary `<=` to `<`: RED (1).
- M7 `draftBoundsError` stops passing `timed` as the type: RED (1).
- M8 `kDraftLoggingTypes` loses `cardio`: RED (1).
- M9 `_confirm`'s own `if (_firstBoundsError != null) return;` removed: SURVIVES (0 red). Equivalent today: `_confirm` is reachable only from the button, which is already disabled; a future second caller (Done key) would be unguarded. Not a finding.
- M10 `if (!isComplete) return null;` plus an extra empty-weight early return: SURVIVES, equivalent.

Deno (custom_name_rules_test, exercise_cues_test, createCustomExercise_test, createCustomTemplate_test; baseline 72 passed):
- D1 `dartTrim` whitespace test reduced to NEL or space: RED (1, only the exercise_cues test; the name fixture alone would not catch a dartTrim that dropped NBSP/ideographic space, since the name fixture's non-ASCII case is U+0085).
- D2 `dartTrim` end loop removed: RED (9).
- D3 `dartTrim` start loop removed: RED (10).

What the author's 37 does not cover (and the above found): the sets lower bound (Finding 1), and the label-versus-library type (Finding 2): every draft test labels the exercise with the type the test expects, so none has the label and the writer disagree.

## Could not verify
- Emoji `maxLength` behaviour in a running TextField (read from Flutter's documented grapheme-cluster counting, not run).
- Finding 4 and 5 by execution (code read only); Finding 4's "0-second cardio set" depends on `setBoundViolation(0, null)` accepting 0, which I did not run.
- The live deployed ai-proxy / ai-media-proxy prompt bytes (no network or deploy allowed); I ran the builders from source.
- My probe widget test ended `[E]` in my clone for font loading reasons (google_fonts offline) after printing its results; the printed values are the data used above.

## Founder triage notes

## Tuning entry
- **2026-12-17** - blast-radius platform - 5 findings; 0 false_alarm; tuning: lens 6 (guard_without_its_mirror) gains two prompts for "coach door reuses an app rule": ask of every RANGE rule whether its LOWER half exists on the door (a sets box that takes 0), and ask of every rule keyed on a label the model sends whether the WRITER uses that label or resolves its own (draft `loggingType` versus `_resolveLoggingType`).
