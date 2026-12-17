# Coach one-rule, Batch 5: coach-logged cardio and timed sets, meal suggestions, shared exercise names

Plan v7, CONVERGED at plan review #6 (its 7 wording points folded; rewritten whole after plan reviews #1 to #4, round #5's 8 findings folded: 17, 9, 10, 6, 8; the "needs content" function of v2 to v4 is REMOVED, see Fix 2; PR 1 only is specified here; PR 2 to PR 4 get their own sections, each reviewed twice before its build).

Branch `coach-one-rule-b5`. Rule: root `CLAUDE.md` §4.4 rule 25. Every item was re-read against `main` at
`f5b721a68` on 2026-12-17 by two read-only seats; line numbers are that tree's.

Execution mode: **inline** (one session, one worktree per PR, PRs landed one after another). Tier: **L** (Edge
Functions and AI prompt text).

| PR | Items | Surface |
|---|---|---|
| 1 | OI-693, OI-694 | a cardio or timed exercise logged through the coach (tool, dispatcher, tag draft) |
| 2 | OI-650 | `suggestMeal`: own foods whatever the cuisine, the tool forced on a clear meal ask, one own-food slot |
| 3 | OI-599, OI-651 | `suggestMeal` food type and carbs against the app's rules; the strategy the coach names |
| 4 | OI-610, OI-611 | a name shared by a library row and an approved custom row |

Founder choices: asked in chat 2026-12-17 with a recommendation each; no answer yet; built as recommended and
changeable. For PR 1: "the coach's log saves minutes and distance with Train's limits, and the confirm card saves the
distance it shows".

Feature flag (§4.6): none added for PR 1. The app side is a wider input on an existing door (the old payload shape
still works); the server side is two optional tool fields. Rollback is a redeploy of the previous versions, read
before each deploy.

---

## PR 1. OI-693 and OI-694: a cardio or timed exercise told to the coach is saved as Train would save it

### Writers and readers (measured)

- Server tool `supabase/functions/_shared/tools/workout/logSet.ts`: schema `exerciseId`, `weightKg` (>= 0), `reps`
  (int >= 1), `sets` (int >= 1), all required; `superRefine` calls `logSetBoundsError({weightKg, reps, sets})`
  (`_shared/log_set_bounds.ts`); `intentBuilder` payload `{exerciseId, weightKg, reps, sets}`; `LOG_SET_REPS_HINT`
  tells the model the tool has no duration. The captain manual routes "I went on a long walk" to `logSet (cardio
  walk) - if user provides duration` (`_shared/captain_manual.ts:597`).
- App dispatcher `lib/features/ai_coach/services/tool_dispatcher.dart` `_executeLogSet` (`:378`): refuses a payload
  with a null `reps`; builds `ExerciseSet(weightKg, reps)` rows with no duration or distance and calls
  `WorkoutWriteService.logExercise` with no `loggingTypeHint`.
- Writer `lib/core/services/workout_write_service.dart` `logExercise` (`:145-168`): resolves the logging type itself
  (`_resolveLoggingType`, `:416-450`: library name, then a `cardio` / `distance` hint, then the stored row, then the
  data shape) and clears the fields the type does not keep (`fieldsClearedFor`, `:103-120`): a library `timed`
  exercise logged with reps 30 is stored as an empty set (reps cleared, no duration). Bounds on the raw values:
  `setBoundViolation` (`:502`), `kMaxSetDurationSec = 21600`, `kMaxSetDistanceKm = 300` (`:85-86`).
- Train's input rule `lib/features/train/services/log_exercise_logic.dart`: `logSetBoundsError` (weight, reps, sets,
  type) and, for time and distance, text helpers (`timedSecondsTooLong`, `cardioMinutesTooLong`, `kmTooFar`) with the
  messages of `lib/core/copy/set_log_copy.dart:13-15` (`kSetSecondsMaxMessage` "Up to 6 hours per set.",
  `kSetMinutesMaxMessage` "Up to 360 min per set.", `kSetKmMaxMessage` "Up to 300 km per set.").
- Tag draft: `_parseExercise` (`lib/features/ai_coach/providers/ai_coach_provider.dart:2505-2540`) reads
  `duration_mins` and `distance_km` for cardio and per-set `distance_km` for other types; the card prints
  `30min · 5.0km` (`workout_log_confirm_card.dart:540-550`); `draftExerciseSets`
  (`conversational_log_handler.dart:270-285`) writes `ExerciseSet(weightKg: 0, reps: 0, durationSec: mins * 60)`:
  the distance is never passed, and a distance-only draft is written as a 0-second set; `submitWorkoutDraft` passes
  no `loggingTypeHint`, so a cardio draft of a name in no library is stored as `timed`; `draftBoundsError` checks no
  duration or distance, so 361 minutes is refused by the writer in its own technical words.
- The tool card `lib/features/ai_coach/widgets/tool_confirm_card.dart:325-331` builds the `log_set` line from the
  PAYLOAD (`'$name - ${w}kg x $reps x $sets sets'`); the server's `previewSummary` is only its fallback (`:360`) and
  the text of `coach_action_log.dart:123` and `intent_terminal_pill.dart:51`.
- The draft card `workout_log_confirm_card.dart:540-550`: `_summary` returns for a cardio draft BEFORE `_badSet`,
  the only place `draftBoundsError` is shown (`:509-513`).
- The coach's Log workout sheet `lib/features/ai_coach/widgets/log_workout_sheet.dart:58-64` runs
  `logSetBoundsError` over each row, so it never confirms what the dispatcher refuses.
- `zodToGemini.ts:30-35`: an `.optional()` field is declared with `nullable: true`.
- Prompt: since Batch 3 the tag instructions drop the distance under the parity option
  (`_shared/write_claim_prompt.ts:126-131`, `DRAFT_TYPES_SENTENCE_NEW`, `DRAFT_CARDIO_EXAMPLE_NEW`, applied by
  `draftTypesSwap` when `opts.waterSizes`), because the draft did not save it.

### Fix

Design rule of this version: **a call with no duration and no distance takes today's path, byte for byte** (same checks, same sentences, same payload, same card line), with one addition on both paths: the type-field check of Fix 3. Only a call that carries a duration or a distance above 0
takes the new path. "Above 0" decides the path and what
is stored, because a model fills an unused number with 0: a duration or distance goes into a stored set only when
above 0, else null (never 0). The RULE is handed every NON-ZERO reps, duration and distance on both paths (so a
negative one is refused in the rule's own sentence at the app doors; the server schema refuses a negative first),
and weight and sets always. That holds for the tool, the dispatcher and the sheet; the tag draft hands the rule only values above 0, weight included (a negative stays with the writer and the card's own text, as two existing tests pin).

1. **One rule gains time and distance.** App `logSetBoundsError` (`log_exercise_logic.dart`) gets `int? durationSec`
   and `double? distanceKm` (checked whenever given, for every type and a null type): below 0 is refused
   (`kDurationNegativeMessage` "Duration cannot be negative.", `kDistanceNegativeMessage` "Distance cannot be
   negative."); above `kMaxSetDurationSec` returns `kSetSecondsMaxMessage`; above `kMaxSetDistanceKm` returns
   `kSetKmMaxMessage`. Order: weight, reps, duration, distance, sets. The three text helpers
   (`timedSecondsTooLong`, `cardioMinutesTooLong`, `kmTooFar`) keep their meaning "above the ceiling": each
   compares the rule's answer to ITS max message (`== kSetSecondsMaxMessage`, `== kSetKmMaxMessage`, as
   `edit_workout_log_sheet.dart:1301` does for sets), so a typed "-5" or "-1" is still "not too long" and Train's
   cards and `validateSetInputs` answer as today. No call is added inside Train's `_validateSetInputs`
   (`rep_input_validation_test.dart:130` counts 2 there). Server `_shared/log_set_bounds.ts` ports the same
   (`LOG_DURATION_MAX_SEC`, `LOG_DISTANCE_MAX_KM`, the two negative messages, the two max messages). Fixture
   `log_set_bounds_fixture.json`: constants `durationMaxSec`, `distanceMaxKm`; new cases (1, 21600, 21601 seconds;
   0.1, 300, 300.1 km; a negative of each; each with a null type and with `timed`, `cardio`, `distance`,
   `weight_reps`); the case keys are `durationSec` and `distanceKm` on both sides; a field that is not given is omitted (no null values); no case the tool runs pairs `reps: 0` with a duration or distance (the port called directly refuses that 0, the tool never hands it over), so the Deno `toolCases` filter also requires its fields to be defined, and the `constants` equality on both sides gains the two new constants in the same commit. The Deno fixture test calls the port
   directly for every case and drives the tool schema only for cases the field schema admits (no negative).
2. **The tool takes them.** `logSet.ts`: `reps` becomes `z.number().int().min(0).optional()`; new
   `durationSeconds` (`z.number().int().min(0).optional()`, per set) and `distanceKm`
   (`z.number().nonnegative().optional()`, per set); `weightKg` and `sets` stay required. `superRefine`:
   - no duration and no distance above 0 (today's path): `logSetBoundsError({weightKg, reps: reps ?? 0, sets})`,
     so reps of 0, null or absent answers the rule's own "Reps must be at least 1 per set." alone (today reps 0
     answers with zod's too-small text AND that sentence, and an absent reps is `invalid_args`; stated). The hint
     is appended only for the too-HIGH message, as today. There is NO separate "needs content" function:
     the rule's reps floor is that check.
   - otherwise: `logSetBoundsError` with weight and sets always, and reps, duration, distance each when non-zero.
   `LOG_SET_REPS_HINT` is rewritten (it says the tool "records weight x reps only"): a duration goes in
   `durationSeconds`, not in reps. Payload: the four old keys always (`reps` the given value or 0; an older app
   build therefore refuses a reps-less card with "Reps must be at least 1 per set." and writes nothing) plus
   `durationSeconds` / `distanceKm` only when above 0. `previewSummary`: today's line verbatim on today's path
   ("Log: Push Up 0kg × 10 × 3 sets" unchanged); on the new path only the parts above 0, in the order kg, reps, duration, distance, sets, a duration in
   minutes when the seconds divide by 60, else in seconds ("Log: Walk 30 min · 5 km × 1 set", "Log: Plank 45 s × 3
   sets"). New field descriptions: `durationSeconds` "Seconds per set, for a timed hold or a cardio session. A
   walk, run or ride is ONE set: sets 1, weightKg 0, no reps."; `distanceKm` "Kilometres per set, for a walk, run
   or ride. Omit when there is none." Tool `description`: its first sentence "Log a completed exercise (sets × reps × weight)." becomes
   "Log a completed exercise (sets × reps × weight, or a duration and/or a distance for a timed or cardio
   exercise)."; the rest of the text and the `selectionHints` are unchanged (so the parity row `logSet.description` is sentence-level: new = the new sentence, old = the old sentence, which
   is not a substring of the new one; `description.split(new).join(old)` works on the merged text). `reps` description:
   "Repetitions per set." becomes "Repetitions per set. Omit for a timed or cardio log." (row `logSet.reps`, path
   `reps`). Both OLD texts go to `PARITY_TOOL_OLD` in `_shared/parity_text_legacy.ts` under the same ids.
3. **The dispatcher passes them.** `_executeLogSet` (name, position and the `_maybeCompleteScheduledDay` call
   inside it are kept; two source tests slice it): `reps` read as `?? 0` (a payload with no `reps` key used to answer 'Invalid log_set intent payload.' and now answers the reps sentence; the server never sends that shape); `durationSeconds`, `distanceKm` read as nullable numbers.
   - today's path (no duration and no distance above 0): `logSetBoundsError(weightKg, reps, sets, null
     type)` with reps as given (plus a non-zero, that is negative, duration or distance, which the rule refuses), so `(80, 0, 3)` still answers `kRepsTooLowMessage`
     (`coach_log_set_bounds_doors_test.dart:~167-171` stays green) and sets are `ExerciseSet(weightKg, reps)`.
   - new path: `logSetBoundsError` with weight and sets always and reps, duration, distance when non-zero.
     Sets are `ExerciseSet(weightKg, reps, durationSec, distanceKm)`. `loggingTypeHint`: `'cardio'` when a
     distance and a duration are given, `'distance'` when only a distance is, else none (the writer honours a hint
     only when the library does not know the name). Exactly when the library type is null AND the duration is above 0 AND reps
     and distance are not, the weight written is 0 (the writer's data-shape rule stores a duration WITH a
     weight as `weight_reps` and clears the duration; with weight 0 it is `timed`, which keeps no weight anyway). In every other case the weight is kept and the writer decides.
   - both paths, after the name is resolved: the TYPE-FIELD check. The library lookup loop of
     `_resolveLoggingType` (`workout_write_service.dart:416-430`: `exerciseBox` only, trimmed case-insensitive
     name, a row with an empty type is unknown, the same `catch`) is extracted as public static
     `WorkoutWriteService.libraryLoggingTypeOf(name)`; the private resolver calls it, behaviour unchanged. New
     pure `logSetTypeFieldError({name, type, reps, durationSec})` in `log_exercise_logic.dart`: a time or rep type
     must carry its own field, as Train's form demands. `timed` with no duration above 0: "<name> is logged by
     time. Give a duration." Any type other than `timed`, `cardio`, `distance` (the library holds only
     `weight_reps` and `bodyweight_reps` besides) with no reps above 0: "<name> is logged by reps. Give the reps."
     `cardio`, `distance` and a null type ask nothing (a Farmers Carry or Sled Push sent the old way keeps its
     weight and reps, `fieldsClearedFor` `:103-120`). So a duration alone on Bench Press, 50 kg with a duration and
     no reps on Bench Press, and reps alone on a Plank (stored as an EMPTY set today and counted by
     `loggedNameForPlannedExercise` as logged) are refused and nothing is written.
   The import at `tool_dispatcher.dart:44` gains the new name in its `show` list.
4. **The coach's Log workout sheet** (`log_workout_sheet.dart`; boxes for sets, reps and kg) must not confirm what
   the dispatcher refuses and must not dead-end. The dispatcher's id-to-name step (`_resolveExerciseName(id) ??
   id`, `tool_dispatcher.dart:2200`) becomes a top-level function both call, so the sheet looks the type up by
   exactly the name the dispatcher will use; it does so ONCE per row in `_load`, before the capture is built,
   inside one try/catch that falls back to "no type, a rep row" (the resolver reads `exerciseBox` and `customBox`
   unguarded, and `test/widgets/log_workout_sheet_completed_day_test.dart` loads the sheet with neither open). For
   a row whose type is `timed`: no reps prefill is taken from the plan (library text such as "30-60 sec" would
   otherwise prefill 21 through `planRepsPrefill`'s range rule; the box starts blank; today that 21 lands in the
   REPS box); the middle box (the same controller) is labelled "SEC" with `ints: 5`; the KG box may be left blank (read as 0 in `boundsError` and in the payload);
   `isComplete` asks for sets and a seconds value above 0 (a typed 0 is an incomplete row, shown with no message,
   as a blank is); `boundsError` passes `reps: null` and `durationSec` = the box's value; the intent carries `durationSeconds` with `reps: 0` and a
   `previewSummary` in seconds ("3×45s"). A row of any other type is exactly today's (same keys, same text, same
   prefill), plus the type-field check in `boundsError` (a rep row always has reps, so it never fires there).
   A library `cardio` or `distance` row in the sheet still takes reps and kg and is stored as today; the sheet has
   no minutes or km box. That gap is not OI-693's or OI-694's; it is filed as a new OI with
   `sh scripts/mint_oi.sh` in this PR.
5. **The tool card shows what it will save.** Top-level pure `logSetCardSummary(name, payload)` in
   `tool_confirm_card.dart`, used by its `log_set` branch: a payload with no duration and no distance above 0
   prints today's line verbatim (the raw `${w}` interpolation, so "60.0kg" from the sheet and "0kg" for a
   bodyweight log are unchanged); otherwise only the parts above 0: minutes when the seconds divide by 60, else
   seconds; km with one decimal as the Train chips print ("Walk — 30 min · 5.0 km × 1 set"). The server preview
   says "5 km"; the two lines are not the same text and need not be (the preview is the fallback and the text of
   the action log, the terminal pill and `tool_confirm_sheet.dart:140`).
6. **The tag draft saves what its card shows.** `draftExerciseSets` (`conversational_log_handler.dart:270-285`): a
   cardio draft gives one set carrying `durationSec` (only when minutes > 0, else null, never 0) and `distanceKm`
   (when > 0); with neither, no set (unchanged). A non-cardio set that already carries (`_draftSetCarries` is
   unchanged: a distance alone does not make a set, OI-361) passes its `distanceKm` when > 0.
   `submitWorkoutDraft` passes the dispatcher's hint rule: `'cardio'` with minutes and a distance, `'distance'`
   with a distance only, none with minutes only (an unknown name told with minutes only is stored `timed` through
   both doors, as today). `draftBoundsError`: values go to the rule only when above 0 (a negative stays with the
   writer, as `coach_log_set_bounds_doors_test.dart:104` says); a cardio draft's minutes-as-seconds and km go
   through the rule, and since the card shows MINUTES it answers `kSetMinutesMaxMessage` ("Up to 360 min per
   set.", Train's cardio sentence) where the rule says `kSetSecondsMaxMessage`; a non-cardio set's duration and
   distance go through the rule too; every written set, the cardio one included, goes through
   `logSetTypeFieldError` with the library type looked up once per exercise. Every issue of a cardio draft has
   `setIndex: null`. This refuses a weight-only set on a library rep exercise (written today as 0 reps; fixable in
   the card's edit sheet, which edits weight and reps) and so reverses Batch 3's "a weight-only set is still
   written" for names the library knows; reworded: the doc comments at `conversational_log_handler.dart:287-324`
   (`kDraftLoggingTypes`, `DraftBoundsIssue`, `draftBoundsError`), the `reason:` strings at
   `test/contracts/coach_log_set_bounds_doors_test.dart:40` and
   `test/ai_coach/coach_draft_bounds_behavioral_test.dart:128`. The card (`workout_log_confirm_card.dart`): inside
   the cardio branch of `_summary`, before its own return, the issue's message is returned when there is one. Km
   printing is unchanged. Stated dead end: the edit sheet edits weight and reps only and a cardio draft has no
   rows, so a draft refused for 361 minutes, 301 km, or a missing duration on a library timed exercise can only be
   discarded and told again (DISCARD is always shown); the card says why.
7. **The prompt says so again.** The four `DRAFT_*` strings and `draftTypesSwap` are deleted from
   `_shared/write_claim_prompt.ts` (only that file, at its two `draftTypesSwap` call sites `:142` and `:189`, and `water_sizes_test.ts` use them); the base text, which names
   `cardio (time/distance)` and shows `"distance_km":5`, is true again; the comment at `:121-124` is rewritten.
   `water_sizes_test.ts`: `undoDraftTypes` and the OI-604 test (`:69-97`) go; the remaining comparison is
   `on == base.replace(WATER_LINE_OLD, waterSizesLine())`; the type-sentence test (`:100-104`) reads the BASE
   sentence with the token regex `/([a-z_]+) \(/g` for `types` and `not_named` (both checked against the extracted TOKENS, never by substring: "distance" occurs inside "time/distance"); the `includes("distance")` assertions go; a new assertion: the cardio example
   carries `distance_km`. The fixture's `_note` is reworded; its lists are unchanged. Parity rows: the tool
   `description` and the `reps` description (texts that exist today and change), each OLD text into
   `PARITY_TOOL_OLD`; the ON golden re-captured with
   `supabase/functions/_shared/testdata/capture_on_3d_iii_golden.ts`; the count at `parity_text_rules_test.ts:227`
   goes from 27 to 29. The two new fields have no old text and are served the same with the switch on or off
   (stated). The manual's walk line (`captain_manual.ts:597`) is already true and is not edited.
8. **Frozen goldens.** `parity_texts_pre_3d_iii.json` holds logSet's whole declaration (four required properties,
   `reps` as `{type, description}`; `_shared/tools/zodToGemini.ts:30-35` gives an optional field `nullable: true`
   and emits no minimum). Not re-captured: a test helper `withoutLogSetTimeFields(decls)` removes
   `durationSeconds` and `distanceKm` from logSet's properties, deletes `nullable` from `reps`, puts `reps` back
   into `required` at its old position, and THROWS when any of the four is not as expected. Every logSet
   comparison of `parity_text_rules_test.ts` goes through it (`:183-186`, `:206-207`, `:347-348`, `:359-360`,
   `:367-369`), and so does any other golden reader the whole Deno suite shows comparing logSet. Stated: with
   `DISABLE_COACH_PARITY_TEXT_RULES` on, the served declaration keeps the two new fields and a nullable `reps` (a
   shape, not a text rule), every pre-existing description at its old bytes.
9. **Registry, docs, board.** `coach-one-rule.md`: `tool:logSet` (`:75`) States cell widens to weight, reps,
   duration, distance and sets, stays `pinned`; `fn:ai-proxy` (`:141`) and `fn:ai-media-proxy` (`:178`) say
   "cardio is minutes and a distance". `docs/sot_registry.yaml`: the concept holding `logSetBoundsError` /
   `draftBoundsError` / `_executeLogSet` (its `_ExerciseCapture.boundsError` entry near `:21374` included).
   `docs/naming_conventions.md:580`. `lib/features/train/CLAUDE.md:81` and `lib/features/ai_coach/CLAUDE.md`
   (`:26` and the dispatcher, card, sheet, draft). The `logSet.ts:28` comment. OI-693 and OI-694 move to
   `closed_issues.md` (neither title is a 4f title); the new sheet OI is opened.

### After the B-pass (docs/reviews/66519a1c2-review.md)

The type-field check judges by `WorkoutWriteService.knownLoggingTypeOf` (the library's type, else the type of the
row the day already holds), at the dispatcher, the sheet's check and the draft: the writer re-shapes stored and new
sets by ONE type, so a set of another shape is refused instead of being appended empty. A name nothing knows yet,
sent reps and a duration with no distance, is a rep log (the duration is not stored); this replaces the line below
that said it is stored `timed`.

### Stated

- A cardio log with a distance changes that exercise's PR value from time to distance, exactly as a Train log with a
  distance does (`_shared/pr_value.ts:151-197` and its app twin).
- A distance alone is accepted from the coach (the writer keeps a km-only cardio set); Train's cardio FORM asks for
  minutes first. The difference is the form's.
- A name the library does not know, logged with a duration and no distance, is stored as `timed` through the tool
  and through the draft (the type resolver never reads the custom box; "Walking" is such a name). With a distance
  too it is stored as cardio through the hint. Sent with reps as well and weight 0, it is still `timed` and the reps are not kept. If the same name already holds a weighted set that day, the
  writer's data-shape rule reads the row as `weight_reps` and the duration is not kept.
- A library `timed` or rep exercise logged with a distance as well loses the distance, and a library rep exercise logged with reps and a duration loses the duration (the writer's table). "The
  card saves the distance it shows" holds for a library cardio or distance name and for a name in no library.
- The writer caps each set, not their sum: `sets: 20` of 6 hours each is accepted, as in Train.
- The "logged by time / by reps" sentences are the app's alone: the server tool has only a name and cannot know
  the library type at schema time, so the model learns of the refusal from the failed card.
- An app build older than this PR that receives a reps-less card refuses it and writes nothing. Web gets the new
  app at merge; phones with the next build.
- With the write-claim rule on (live), nothing about when a log is saved changes: the card still waits for APPLY.

### Tests

- Deno `_shared/log_set_bounds_test.ts` and Dart `test/contracts/log_set_bounds_parity_test.dart`: the new constants
  and cases, each side reading the one fixture. The source pin at `log_set_bounds_test.ts:74` is repointed to the
  two calls of the new `superRefine`. Its `toolCases` loop now gets the RULE's sentence for the "reps 0" case (the reps part of the floor skip goes; a negative weight and sets below 1 still produce zod's text plus the rule's). Dart: "-5" and "-1" through the three
  helpers and `validateSetInputs` answer as before.
- Deno `tools/__tests__/logSet_test.ts`: a walk (`weightKg 0, sets 1, durationSeconds 1800, distanceKm 5`) is
  accepted with the payload above; `{reps: 0, durationSeconds: 1800}` and, after `nullAsAbsent(schema, args)` as
  the tool loop applies it, `{reps: null, durationSeconds: 1800}` are accepted with `reps: 0` in the payload;
  `{80, reps 0, sets 4}` (`:49`, kept), an absent reps, and all-zero are refused with "Reps must be at least 1 per
  set." (no hint; the hint stays with the too-high message); 21601 s and 300.1 km are refused with the rule's sentences; the old four-field call is
  byte-identical in payload and preview, weighted and bodyweight.
- Dart behavioural (real Hive, real writer, each test SEEDS `exerciseBox` with the rows it needs;
  `setUpHiveForTests` opens it empty, which is why no existing test changes), extending
  `test/contracts/coach_log_set_bounds_doors_test.dart`: the dispatcher logs a library `timed` exercise with
  1800 s (stored `duration_sec 1800`); a library `cardio` exercise with 1800 s and 5 km (both stored); a name in
  no library with both (cardio, distance kept), with a distance only (distance), with a duration only (timed) and
  with a duration and 20 kg (timed with its duration, not a 20 kg set of 0 reps); a library rep exercise with
  1800 s and no reps, and the same with 50 kg, write NOTHING and answer "<name> is logged by reps. Give the reps."; a library `timed`
  exercise with reps only writes nothing and answers "<name> is logged by time. Give a duration."; neither refusal completes the planned
  day; a Farmers Carry sent the old way is stored as today; the old reps payload on a weight exercise is stored
  as before; `(80, 0, 3)` still answers `kRepsTooLowMessage`; a payload with a negative duration or distance answers the rule's negative sentence and writes nothing; `durationSeconds: 0` beside a distance stores no duration key.
- Sheet (widget test, seeded library): a `timed` plan row whose plan reps read "30-60 sec" shows SEC, blank;
  accepts 5 digits; is complete with a blank KG; is not complete with SEC 0; sends `durationSeconds`; the applied
  intent stores `duration_sec`. A rep row's payload is key-for-key today's. A row whose id is not in the box (`ex_bench`) is a rep row for the sheet and for the dispatcher. With `exerciseBox` not open the sheet loads and every row is a rep row (`log_workout_sheet_completed_day_test.dart` stays green).
- Tool card widget test: a duration-only payload, a duration-and-distance payload, and the old payload weighted
  and bodyweight (both byte-identical to today's line).
- Draft (seeded library where a type matters): `{duration_mins 30, distance_km 5}` for a library cardio name and
  for an unknown name stores 1800 s and 5 km as cardio; distance-only stores the km and no duration key of 0;
  minutes-only for an unknown name is stored `timed`; 361 minutes shows "Up to 360 min per set." and 301 km the km
  sentence ON THE CARD (widget test) and both are refused at submit; a non-cardio set with weight, reps and a
  distance passes the distance; a non-cardio set with ONLY a distance is still not written (new case in
  `zero_set_completion_behavioral_test.dart`); a weight-only set on a library rep exercise shows `set N:` with the
  reps sentence; a cardio-labelled draft of a library rep exercise is refused.
  `draft_logging_types_parity_test.dart:25-41` is rewritten and renamed to the new fact.
- Readers afterwards: `snapshotLoggedExercise` shows `duration_min` / `distance_km` for the coach-logged cardio row
  (through the real builder function).
- `parity_text_rules_test.ts` through the helper, and the helper's own throw test; `water_sizes_test.ts` as in
  Fix 7; `server_text_snapshot_paths_test.dart` (new words go into `server_text_words.json` with a category).

### Mutation (each applied once, match count checked, restored)

The duration ceiling removed on each side; the tool's new path taken for every call (the reps-0 refusal must
redden); the tool passing a 0 reps to the rule on the new path (the `reps: 0` walk must redden); the tool's today-path call given `reps` undefined instead of `?? 0` (the absent-reps refusal must redden); the dispatcher storing a 0 duration; the dispatcher not handing a negative duration to the rule; the sheet's lookup guard removed (the unopened-box test must redden); the type-field check removed in the dispatcher and in the draft, and its rep branch alone (the 50 kg case must redden); the
dispatcher dropping `distanceKm`; the dispatcher's hint removed (the unknown name loses its distance); the
unknown-name weight kept with a duration; the tool card's legacy branch removed (the bodyweight old payload must
redden) and its new branch reading reps only; the sheet sending `reps` for a timed row, counting SEC 0 as
complete, and keeping the plan prefill for a timed row; `draftExerciseSets` dropping the distance again; a
distance-only draft writing `durationSec: 0`; `_draftSetCarries` counting a distance (the OI-361 pin must redden);
the cardio `_summary` returning before the issue; a text helper turned into `!= null` (the "-5" test must redden);
the golden helper made to tolerate a missing field.

### Cross-cutting

One diagnose doc (`...-b5a693`, id grepped free first; `related_bugs` c3f604, d4f604). SoT registry cites remapped
once, new entries written AFTER the shift. Gate loop, whole-project analyze, whole Deno suite, `deno check` of
`ai-proxy`, `ai-media-proxy`, `weekly-report`; `test/contracts`, `test/ai_coach`, `test/features/ai_coach`,
`test/train`, `test/features/train`, `test/widgets`. Then PR, CI, an independent B-pass, the plan-review record,
merge, deploy (every bundle that holds a changed `_shared/` file, found by emitting every payload), verify,
records.

## PR 2. OI-650: the coach's meal suggestions use the user's saved foods, and a clear meal ask always runs the suggestion tool

Plan v3 (after review rounds 1 and 2). Branch `coach-one-rule-b5b`. Tier L (Edge Function code). Execution
mode: inline. Bundle to deploy: `ai-proxy` only (the one caller of `runToolLoop` / `geminiChatWithTools`;
six other bundles carry `gemini.ts` but never reach the changed path, so they are not redeployed). The
merge needs `docs/plan-reviews/coach-one-rule-b5b.md` with `bpass: accepted`; the deploy runs under the
founder's standing go of 2026-12-17 for this programme's routine deploys.

### What is wrong today (measured, `supabase/functions/_shared/`)

1. `tools/nutrition/suggestMeal.ts:308`: `if (p.indianOnly) return { picks: [], notes: [OWN_CUISINE_NOTE] };`.
   The model sends `cuisine: "indian"` on most asks, so the user's saved foods (`user_custom_foods`, read by
   `saved_foods.ts` `loadSavedFoodRows`) are dropped on most asks.
2. `gemini.ts:1039-1041`: every tool round is `functionCallingConfig: { mode: "AUTO" }`. On the founder's
   message "Suggest a high protein dinner now again" the model answered with no tool call, so no saved
   food and no stored filter applied.
3. `suggestMeal.ts:504-516`: one sort (protein-target hit, then protein per 100 kcal, then distance from
   70 % of the budget) and `slice(0, 5)`. A saved food with ordinary protein density never reaches the five.

Writers: the app's custom food sheet writes `user_custom_foods`. Readers: `suggestMeal` only (through
`saved_foods.ts`). The app has no suggestion list of its own (registry row `tool:suggestMeal`, line 71), so
there is no app rule to port: the three rules below are the server's own and get `own:` rows.

Bug history: `coach-suggest-own-foods.md` (OI-623) decided "no cuisine tag, so an Indian-only request offers
none" on purpose; this PR reverses that decision (founder question 3 of 2026-12-17, built as recommended).
Not a recurrence of a past defect.

### Fix

**A. A saved food is offered whatever cuisine is asked.** `ownPicksFor` skips the early return. Every
other filter stays (food type by name, calorie ceiling, exclude list, carb cap). `OWN_CUISINE_NOTE` is NOT
edited (it is the switched-off text and a test imports it). A NEW constant `OWN_ANY_CUISINE_NOTE` =
"The user's saved foods are not tagged by cuisine: they are offered for an Indian-only request too. Do not
call one Indian unless its name says so." is put FIRST among `ownPicksFor`'s notes (`unshift` after the
loop, before the carbs-unknown note: the position the old note had), only when `indianOnly` is true AND at
least one own pick survived the filters.

**C. One of the five places goes to the user's best saved food.** After the sort and BEFORE any note is
computed from the picks: `const firstOwn = candidates.findIndex((p) => "own" in p)`. When `firstOwn >= 5`
(so no own pick sits in places 0..4), the five are `candidates.slice(0, 4)` plus `candidates[firstOwn]`,
and `OWN_SLOT_NOTE` = "The last pick is the user's saved food that fits best; it ranks below the others on
protein for this budget. Offer it as their own food, not as the top choice." is pushed right after the
"No options reach N g protein" note's position (before the food-type note), so the existing note order is
kept. Otherwise `slice(0, 5)` as today. "Best" is the tool's own ranking; nothing new is ranked. A saved
food with unknown protein can take the place (its `unknown` list and `OWN_PICK_NOTE` already tell the
model). The "no option reaches N g", ml and own-pick notes read the FINAL five. `total_candidates_searched`
is unchanged. With a protein target an own non-hit can replace the library's fifth hit: intended.

Switch for A and C together: `DISABLE_SUGGESTMEAL_OWN_FOOD_REACH` (exactly `"true"`, read per call like
the tool's three other switches, `suggestMealOwnFoodReachOff()`): ON = the early return with the old note
and the plain `slice(0, 5)`. It is read once in `defaultHandler` and passed to the pure `ownPicksFor` as a
new field `anyCuisine` (false = the early return, also when own foods exist). The older switches keep
their order: the pre-2b switch runs the legacy handler (untouched, ignores this one);
`DISABLE_SUGGESTMEAL_OWN_FOODS` reads no saved food at all.

**B. A clear meal ask runs `suggestMeal` first.**

New pure file `_shared/meal_ask.ts`:

- `isClearMealAsk(message: string): boolean`. Rounds 1 and 2 each found new false positives of a
  "match a phrase anywhere, then hold on a deny list" rule ("what do I have today", "what should I eat
  tomorrow", "suggest a dinner for my wife"): a deny list is open on one side. v3 replaces it with ONE
  whole-message grammar: the normalised message must match from its first to its last character, so any
  word the grammar does not know ("tomorrow", "for my wife", "to lose weight", "with paneer", "at a
  restaurant", a second sentence) makes it false by construction. There is no hold list.
  - Normalise: lower case, U+2019 to `'`, every run of whitespace to one space, trimmed. Empty or longer
    than 160 characters = false.
  - Building blocks (plain strings joined into ONE `RegExp`, built once, no `g` flag, anchored `^…$`):
    - `PRE` = `(?:(?:hey|hi|hello|ok|okay|so|coach|captain|please|pls|can you|could you|will you),? )*`
    - `MEALTIME` = `(?:breakfast|lunch|dinner|snack|snacks|meal)`; `MEAL` = `(?:MEALTIME|meals|food)`
    - `ADJ` = `(?:high[- ]protein|protein[- ]rich|healthy|light|quick|low[- ]carb|veg|vegetarian|filling|good|post[- ]workout|pre[- ]workout)`
    - `QTY` = `(?:a|an|some|one|two|three|[1-5])`
    - `VERB` = `(?:suggest|recommend|give me|tell me|i need|i want)(?: me)?`
    - `FOR` = `(?: for (?:my )?(?:a )?MEALTIME)`
    - `CORE` = one of:
      1. `what (?:should|can|shall|could|do) i eat` + `FOR?`
      2. `what (?:should|can|shall|could) i have` + `FOR` (mandatory: "what do I have today" is a workout question)
      3. `what to eat` + `FOR?`
      4. `VERB(?: QTY)?(?: ADJ)*(?: MEAL| something to eat| to eat)` + `FOR?`
      5. `VERB something` + `FOR` (mandatory)
      6. `what do you (?:suggest|recommend)` + `FOR` (mandatory)
      7. `(?:any |some )?(?:ADJ )*MEAL (?:ideas?|suggestions?|options|recommendations?)`
      8. `(?:any |some )?(?:ideas|options|suggestions)` + `FOR` (mandatory)
      9. `what'?s a good(?: ADJ)* MEALTIME`
      10. `(?:MEALTIME (?:mein|me) )?kya kha(?:u|un|oon|ou|ye)` and `kya khana chahiye`
    - `TAIL` = `(?: (?:now|today|tonight|right now|again|this (?:morning|afternoon|evening)|(?:after|before) (?:my |the )?(?:workout|gym)|please|pls))*`
    - whole pattern: `^` `PRE` `(?:CORE)` `TAIL` `[ ?.!]*` `$`
  - Stated outcomes (each a fixture row). TRUE: "Suggest a high protein dinner now again" (the founder's
    message), "what should I eat for dinner?", "what should i eat tonight", "what should I eat after my
    workout", "can you suggest a dinner", "dinner ideas?", "suggest two high protein snacks", "suggest
    something for dinner", "what do you suggest for dinner", "whats a good dinner", "dinner mein kya khau",
    "what should I eat??". FALSE (today's AUTO; the model may still call the tool): "what do I have today",
    "what can I make with paneer", "is paneer a good dinner", "is oats a good breakfast idea", "kya khana
    healthy hai", "suggest a dinner plan for the week", "what should I eat to lose weight", "what should i
    eat tomorrow", "what do i eat for muscle gain", "suggest a dinner for my wife", "what should I eat
    without carbs", "what should i eat at a restaurant? menu has biryani", "suggest something", and by
    design also the two-part messages "I had a heavy lunch, what should I eat for dinner?", "what should I
    eat for dinner and move my workout to tomorrow", "what should i eat for dinner with 500 calories left"
    (the grammar cannot tell a harmless lead-in from a second request, so it does not try).
- `remainingKcalOf(snapshot: unknown): number | null`: `daily_targets.calories` minus
  `today_nutrition.calories_logged`, both finite numbers, and `targets_are_default !== true`; else null.
- `forcedFirstToolFor(p: { message, snapshot, isPro, off }): "suggestMeal" | null`: the name only when
  `!off && isPro && isClearMealAsk(message)` and the remaining budget is from 50 to 3000 inclusive (the
  tool's own schema range; under 50 or with no target the tool's text tells the model NOT to call it).
- `isSuggestMealForceDisabled(get = (n) => Deno.env.get(n))`: `DISABLE_SUGGEST_MEAL_FORCE` exactly `"true"`.

Wiring:

- `ai-proxy/index.ts`: the switch is read once per request next to the other three; ONE call
  `forcedFirstToolFor({ message, snapshot: snapshot_json, isPro: isProUser, off })` (the handler holds
  `snapshot_json`, any JSON value, and `isProUser` in scope at the `runToolLoop({` call; only the chat path
  reaches it); its result is passed as `forceFirstTool`; the existing size log line gains
  `suggest_meal_forced=<bool>` (what was ASKED).
- `tool-loop.ts`: new optional `forceFirstTool?: string`. Round 0 passes `forcedFunction: name` to
  `geminiChatWithTools` only when `visibleTools` holds a declaration of that name; every later round passes
  nothing. No new catch, no second call in the loop: `roundsExecuted`, token accounting, the exhaustion
  alert and the apology path are untouched. On round 0, only when a forced tool was asked, it logs
  `[tool-loop] forced_first_tool=<applied|not_applied> request_id=…` from the result's `forcedApplied`
  (what was SENT).
- `gemini.ts`: new optional `forcedFunction?: string` on `GeminiToolsOptions` and `CallOnceWithToolsArgs`.
  Body: `forcedFunction ? { mode: "ANY", allowedFunctionNames: [forcedFunction] } : { mode: "AUTO" }`; an
  absent option is today's bytes. `GeminiToolsResult` gains `forcedApplied: boolean` (the successful
  attempt was sent with `ANY`).
- **Fail-safe, inside `geminiChatWithTools`** (the repo cannot prove this model accepts `ANY`; the Google
  docs describe it for generateContent without naming the slug). A local `let forced = forcedFunction`,
  cleared at entry when the module flag `forcedFunctionRefused` is set. `callArgs` carries
  `forcedFunction: forced`. The step sits AFTER the existing dummy-signature block and reads the final
  `result` of the attempt: when that result is `!ok`, `status === 400`, `!signatureMissing`, and the attempt
  was sent with a forced function, set `forced = undefined` and re-send THAT attempt once unforced. Only
  when the re-send is `ok` is the module flag set (the 400 was caused by forcing; this isolate stops
  forcing), with the log `[geminiChatWithTools] forced function refused (400), unforced ok: forcing off for
  this isolate request_id=…`; when the re-send fails too the flag is left alone and the log says
  `400 not caused by forcing`. The re-send's result then flows through today's logic. A signature 400 keeps
  today's dummy retry, still forced; if that retry answers a plain 400 the step above applies to it.
  Costs: an unsupported `ANY` = one wasted request, once per isolate; a 429, 5xx, timeout or empty reply =
  exactly today's requests (the forced config stays on the fallback model); a 400 with another cause = one
  extra request, then today's message and `attemptStatuses`. `_resetForcedFunctionRefusedForTest()` clears
  the flag; the tests that touch it reset it in `try/finally`.
- A forced call whose args fail the schema follows today's path (`invalid_args` back to the model, round 1
  is AUTO). Round 0 carries only client text history, so thought signatures are unaffected. Forcing does
  not touch the completion tile, day-swap routing or the write-claim note (all after the call).

### Stated

- The cuisine description ("Only 'indian' is enforced…") and the tool description are untouched: both stay
  true for the library rows, and the OFF parity golden pins them.
- B applies to PRO callers only (`suggestMeal` is a PRO tool; a free caller keeps today's answer).
- B forces only a message that is nothing but a meal ask. A meal ask with a lead-in, a second request or a
  word the grammar does not know stays AUTO, as today (the safe direction).
- No app half, no device check owed.

### Registry, board, docs

- `docs/architecture/coach-one-rule.md` line 71 (`tool:suggestMeal`, own foods): reworded (offered for any
  cuisine; one place of five). New row `tool:suggestMeal | a clear meal ask runs the tool first | own:` with
  this plan's path and the reason. Nothing there cites OI-650, so closing it trips no T4 / T7 check;
  `coach_one_rule_registry_test.dart` is run after the board edit all the same.
- `docs/plans/coach-suggest-own-foods.md` decisions 4 to 6: a dated note that OI-650 reversed the cuisine
  rule and added the place. `supabase/functions/CLAUDE.md` row `saved_food_resolution` reworded the same
  way, plus a short `_shared/meal_ask.ts` line in "Shared helpers".
- `docs/architecture/ai.md` switch list: both new switches. `docs/naming_conventions.md`: the two switch
  names, `meal_ask.ts`, `forceFirstTool`, `forcedFunction`.
- `docs/sot_registry.yaml`: every cite of the edited files remapped (`citemap_apply.py`, shifter first),
  then one new concept `coach_meal_ask_forced_tool` (writer `_shared/meal_ask.ts`, readers `ai-proxy`,
  `tool-loop.ts`, `gemini.ts`; `behavioral_test_path` the loop test, `behavioral_test_path_gemini` and
  `behavioral_test_path_meal_ask` the two others). `_shared/meal_ask.ts` stays out of
  `server_text_snapshot_paths_test.dart`'s file list (it holds no text a model reads).
- OI-650 closed (appended to `closed_issues.md`); ONE new OI for the removal of both switches together with
  the `OWN_CUISINE_NOTE` branch and the refusal flag (`sh scripts/mint_oi.sh`).
- Diagnose doc `docs/diagnoses/2026-12-18-coach-meal-suggestion-skips-saved-foods-<id>.md` (id grepped
  for a collision first).

### Tests

- First step of the build, BEFORE any edit: capture `testdata/suggest_meal_pre_oi650.json` from the
  untouched handler over a set of requests that includes saved foods above and below the cut, with and
  without `cuisine: "indian"`, a protein target, a carb cap and unknown macros. Two existing tests change
  expectation under the new default (measured by reviewer 2 on a scratch copy): `suggestMeal_own_foods_test.ts`
  "cuisine indian: own foods are not tagged, none is offered…" (:144) and "the own note comes from the
  FINAL picks: an own food outside the top five adds no note" (:247). Both keep their old expectation under
  the new switch and get a new-default twin; the whole `suggestMeal*_test.ts` set is re-run to confirm no
  third one.
- `suggestMeal_own_foods_test.ts`: cuisine indian offers the own food with `OWN_ANY_CUISINE_NOTE` once,
  before a carbs-unknown note, and never `OWN_CUISINE_NOTE` (no note when none survives, none without
  `cuisine`); the fifth place goes to the best own food when five library rows outrank it (places 1 to 4
  unchanged, the library's fifth gone, `OWN_SLOT_NOTE` once, after the protein note and before the
  food-type note); two own foods below the cut = only the better one; an own food at exactly place five
  (index 4) = no replacement, no duplicate, no slot note; an unknown-protein own food takes the place and
  carries `unknown`; under the carb cap an own food with unknown carbs never takes it; with a protein
  target the "no option reaches" note is right both when the placed pick is the only hit lost and when no
  pick is a hit; with the new switch ON every request of the golden answers byte for byte, notes in order.
- `_shared/meal_ask_test.ts` over `_shared/testdata/meal_ask_fixture.json` (about 100 messages
  `{text, ask}`: every stated outcome, each CORE alone and with PRE, FOR and TAIL, upper case, extra
  spaces, the curly apostrophe, a clear ask padded by TAIL words to exactly 160 and 161 characters, empty,
  trailing "??", a clear ask followed by " and log it", one preceded by "i ate dal, "); the whole fixture
  is run TWICE in one test (the `g`-flag trap); `remainingKcalOf` / `forcedFirstToolFor` tables (free,
  switch, 49 / 50 / 3000 / 3001, logged above the target, numeric targets WITH `targets_are_default: true`,
  null targets, missing keys, a string snapshot).
- `_shared/tool-loop_forced_first_tool_test.ts` (`installFakeFetch`): round 0 body `mode: "ANY"` with the
  one name and round 1 `AUTO`; no option = `AUTO` (the first pin of AUTO); the tool absent from the visible
  list (free caller) = `AUTO`; the `forced_first_tool=applied` / `not_applied` log line (`not_applied`
  after the flag is set), none when no tool was asked.
- `_shared/gemini_forced_function_test.ts`: `[400, ok]` = two requests on the SAME model, bodies ANY then
  AUTO, the answer returned, `forcedApplied` false, the flag set; a following forced call sends `AUTO` at
  once and forces again after the reset; `[400, 400, 400]` = three requests, models primary, primary,
  fallback, bodies ANY, AUTO, AUTO, today's message and `attemptStatuses`, the flag NOT set (the next forced
  call still sends `ANY`); `[503 primary, ok fallback]` = the fallback body still `ANY`, `forcedApplied`
  true; a signature 400 then ok = the dummy retry is still `ANY` and no unforced re-send happens; a
  signature 400, a plain 400, then ok = the third request is `AUTO`.
- `test/contracts/coach_meal_ask_wiring_test.dart` (presence, as `coach_write_claim_wiring_test.dart`):
  ai-proxy calls `forcedFirstToolFor(` once with `message`, `snapshot_json`, `isProUser` and
  `isSuggestMealForceDisabled()` un-negated as `off`, and `forceFirstTool` sits inside the `runToolLoop({`
  call. `deno check --node-modules-dir=none` over `ai-proxy/index.ts` and the new test files. Before the
  commit, the windowed source pins over `ai-proxy/index.ts` are run (`coach_write_claim_wiring_test`,
  `quota_refund_wiring_test`, `hard_failure_apology_texts_parity_test`, `ai_proxy_placeholder_resolution*`)
  with the rest of `test/contracts`.
- `coach_one_rule_registry_test.dart`, `server_text_snapshot_paths_test.dart` (the notes name no snapshot
  key), whole Deno suite, the usual Dart folders.

### Mutation (each applied once, match count checked, restored)

1 restore the early return; 2 push the new cuisine note with no surviving pick; 3 push it without
`indianOnly`; 4 `push` instead of `unshift` (order, with a carbs-unknown note present); 5 place the own
pick first instead of fifth; 6 take the LAST own pick; 7 search for the own pick with `>= 0` (duplicates a
pick already in the five); 8 `>= 5` to `>= 4` (the slot note at index 4 reddens); 9 the slot note pushed
last; 10 invert the new switch; 11 drop `^`; 12 drop `$`; 13 drop the 160 bound; 14 a `g` flag on the
pattern; 15 drop the apostrophe normalisation; 16 pattern 2 with `FOR` optional; 17 `>= 50` to `> 50`;
18 `<= 3000` dropped; 19 the subtraction reversed; 20 drop `isPro`; 21 ignore `targets_are_default`;
22 force on every round; 23 force without the visible-list check; 24 remove the refused-400 downgrade;
25 the downgrade keeps the forced config; 26 the flag set before the re-send's result is known; 27 the
flag never read at entry; 28 the `!signatureMissing` clause removed; 29 `allowedFunctionNames` dropped
from the body; 30 `forcedApplied` always true; 31 ai-proxy passes the switch negated (presence pin).

### After round 3 (CONVERGED, no P0 / P1; its P2 / P3 folded here and they override the text above)

- Grammar, narrower where round 3 found an arguable force: core 1 is `what (?:should|shall|could) i eat` +
  `FOR?`, and `what (?:can|do) i eat` only with a mandatory `FOR` ("what do I eat" / "what can I eat" alone
  read as a habit or a restriction question). `i need` / `i want` leave `VERB`; they match only as
  `(?:i need|i want) something to eat` + `FOR?`. Core 7 may start with `give me ` or `what are some `.
  Each CORE is wrapped in its own group and the alternation is wrapped again before `TAIL`.
  "what should I eat today" stays forced: the budget is what is left of the day, which is what the tool
  takes. Pattern 2's mandatory `FOR` is there for "what should I have today" (a workout question as much
  as a meal one), not for "what do I have today" (which has no `do` alternative at all).
- Fixture rows added for the mandatory `FOR` of each core: FALSE "what should I have today", "what should
  i have", "what can i have", "what do you suggest", "any ideas", "suggestions", "what do i eat", "what can
  I eat", "i want lunch", "i need dinner"; TRUE "what can i eat for dinner", "give me dinner ideas",
  "i want something to eat". Mutants added: 32 core 5 / 6 / 8 `FOR` optional (one each); 33 the 400 guard
  widened to 429 (a `[429 primary, ok fallback]` case: the fallback stays `ANY`, no unforced re-send);
  34 `off` ignored; 35 the switch read as `!== "false"`.
- `OWN_SLOT_NOTE` = "The last pick is the user's saved food that fits best; it ranks below the others for
  this budget. Offer it as their own food, not as the top choice." (the sort is not protein alone).
- `forcedApplied` is true only when a forced function was sent AND the request carried tools.
- ai-proxy computes `const forceFirst = forcedFirstToolFor({...})` BEFORE the `runToolLoop({` call and
  passes `forceFirstTool: forceFirst` (an inline call would put `});` inside the window
  `coach_write_claim_wiring_test.dart` reads).
- The two signature cases of the gemini test call `geminiChatWithTools` directly with a history holding a
  model `functionCall` part without a signature, and a 400 body containing "thought signature" (otherwise
  the dummy block never runs).
- `dart run scripts/check_context_artifact_budget.dart` after the doc edits.

### After the B-pass (docs/reviews/74024becc-review.md)

5 findings (2 P2, 3 P3), all terminal. Fixed: a forced attempt that comes back with no reply (an empty candidate, `MALFORMED_FUNCTION_CALL`; not a deterministic content block) is re-sent once unforced on the same model, the isolate flag untouched; the unforced re-send after a signature retry is pinned to carry the dummy-signed history; `remainingKcalOf` rows for a missing calorie target; negative fixture rows for other verbs; two loop tests in which the forced round really calls `suggestMeal` (invalid args, a throwing handler). Stated: the isolate flag is set from one request (tracked in OI-698); meal asks with "before my workout", "again" or "veg" are forced on purpose. 7 more mutants, all red.
