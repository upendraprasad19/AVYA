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
