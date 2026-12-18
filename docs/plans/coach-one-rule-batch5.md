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

## PR 3. OI-599: the coach's meal suggestions judge a food's type and carbs by the app's rule

Plan v5 (after four review rounds; each re-measured the table below independently and confirmed it). WHERE THE TEXT BELOW AND THE "After round 3" / "After round 4" SUBSECTIONS AT THE END DIFFER, THE LATEST SUBSECTION WINS. Branch `coach-one-rule-b5c`. Tier L (Edge Function code, the food asset, a data migration file).
Execution mode: inline. OI-651 (the Keto / Low carb account) is a separate defect and gets its own PR after
this one. Bundle to deploy: `ai-proxy` (the only bundle that holds `suggestMeal.ts`).

### Measured before planning (2026-12-18, `main` at `062328e46`)

The app's rule for "does this food suit this food type" over ANY food row is the food search's
(`lib/features/nutrition/services/diet_plan_food_search.dart:207-222`): a row whose tag is missing is hidden
from everyone but a non-vegetarian, then `DietPlanGenerator.passesDiet(row, pref, family: searchFamilyOf(row))`
(`diet_plan_generator.dart:1339`; `searchFamilyOf` at `diet_plan_food_search.dart:71`: the catalog family of
the id, else egg / fish from four word lists). The coach's rule is `suggestMeal.ts`'s own: column filters plus
the regexes `EGG_RE` / `FISH_RE` / `MEAT_RE` / `VEGAN_ABSOLUTE_RE` (`animalRowAllowed`, `veganRowAllowed`).

A scratch Dart test wrote the app's verdict for each of the 1,444 rows of `assets/data/food_database.json`
and a script ran the coach's rule over the same rows:

| food type | app passes | coach passes | differ |
|---|---|---|---|
| vegan | 643 | 638 | 5: Vada Pav F0055, Pav Bhaji F0056, Cold Coffee F0068, Honey Chilli Potato F0262, Honey F0723 (all tagged `is_vegan: true`; the coach's word list drops them, the app offers them) |
| veg | 1248 | 1248 | 0 |
| eggetarian | 1283 | 1283 | 0 |
| pescatarian | 1340 | 1339 | 1: Fish Oil Capsule (1g) F0846 (the app's search lists it; the coach never suggests a capsule) |

No row has a missing tag (0 of 1,444). None of the six rows is in the diet plan catalog (no id match in
`lib/features/nutrition/services/`), so the generated plans and their goldens do not read them. The catalog
family is not needed to reproduce the app's verdicts: the four word lists alone give the same answer on every
row (0 differences; the one family that differs, Paneer Bhurji "paneer" vs "egg" by name, is `is_veg: true`
and passes either way).

Carbs: the coach caps `carbs_std` per standard serving at 6 g for keto, 25 g for low carb and for a vegan on
keto (`suggestMeal.ts:213-228`), and leaves protein powders out under a cap. The app caps only keto, at
`kKetoItemCarbCap = 6` (`curated_diet_plan_generator.dart:147`, on `carbs_std` times the entry's smallest
portion), has NO per-food cap for low carb (it plans to the day's carbs target), and plans a vegan on keto as
low carb (`diet_strategies.dart:88-90`).

So the two rules are already equal on the data except for five wrong tags, and the real differences are the
low-carb cap and the fact that nothing holds them equal: two hand-written copies with no shared fixture.

### Fix (founder choices 1a and 1b of 2026-12-17, built as recommended, changeable)

**1. One rule in the app, one function.** `diet_plan_food_search.dart` gains
`bool searchPassesFoodType(Map<String, dynamic> row, String dietPreference)`: the WHOLE predicate the search
applies today at lines 207-222 (a missing `is_veg`, or for a vegan a missing `is_vegan`, is hidden unless
non-veg; then `passesDiet(row, pref, family: searchFamilyOf(row))`), moved verbatim; `searchDietPlanFoods`
calls it. This is the registry's App symbol, so the parity test pins what the search runs, not a hand-made
composition.

**1b. ONE name rule for the egg and fish exception, the better of the two, written once.** Rounds 1 and 2
both found the same thing from opposite sides: the app's lists and the coach's lists each know names the other
does not, and patching one list toward the other (v2) left holes ("Egg Hotdog", "Egg and Meat Pie" would have
reached an eggetarian; "Tuna Egg Salad" would have left a pescatarian, reversing a decision the coach's tests
pin). So v3 does not patch: `searchFamilyOf`'s name part is rewritten once as the UNION rule, and the port is
the same three pattern strings.
- Three exported pattern strings in `diet_plan_food_search.dart`, each the whole regex source, matched on the
  lower-cased name:
  - `kSearchEggPattern` = `\b(?:egg|eggs|omelette|omelet|bhurji|anda)\b` (the app's, unchanged);
  - `kSearchFishPattern` = the app's alternation (substring matching kept: "Fishcake" is fish) plus `basa`,
    `seafood`, `sushi`, `sashimi`, `bangda`, `\bbass\b`, and `sea bass` removed (covered by `\bbass\b`);
  - `kSearchMeatPattern` = the app's alternation plus `murgh`, `gosht`, `kheema`, `kabab`, `seekh`, `tangdi`,
    `nihari`, `haleem`, `rogan`, `ribs`, `jerky`, `hot ?dog`, `frankfurter`, `mcmuffin`, `meat`.
- Before the meat test two phrases are rewritten: other-bird eggs to `egg` (today's `_otherBirdEgg`) and
  `\bcrab\s*meat\b` to `crab` (so "Crab Meat (canned)" stays fish with `meat` in the list; measured: the only
  asset names holding `meat` are that row and "Goat Meat (cooked)").
- Family: a meat word = none. Else an egg word and a fish word TOGETHER = fish (today: none). Else egg, fish,
  or none. So "Tuna Egg Salad" reaches a pescatarian and not an eggetarian, as the coach does today.
- Against today's coach on an `is_veg: false` row the new rule blocks every name the coach blocks (its meat
  list is a superset, its fish list a superset for the eggetarian test) and allows every name the coach allows
  for a pescatarian or eggetarian, plus `bhurji` names and substring fish names ("Fishcake"); against today's
  app it changes: egg-and-fish names (now fish), names with the added fish words (now fish), names with the
  added meat words beside an egg or fish word (now none). The coach's whole existing name corpus
  (`suggestMeal_test.ts:245-258` and `:318-331`) goes into the fixture's hand rows with the verdicts those
  tests expect.
- Measured gate: the generator must show NO asset row changing verdict (round 2 measured: none; one family
  changes, F0775 "Sushi Roll (Veg)", `is_veg: true`, verdict unchanged). A changed verdict stops the build.
- `searchFamilyOf` is called only by the search (the generator, the provider and the swap pass the catalog
  family), so nothing else moves.

**2. The port.** New `supabase/functions/_shared/diet_filter.ts`:
- `SEARCH_EGG_PATTERN` / `SEARCH_FISH_PATTERN` / `SEARCH_MEAT_PATTERN`: the same three strings.
  `searchFamilyOf(name)`: the same rewrites and order. The catalog family is not ported: on the asset the name
  rule alone gives every verdict (measured by the author and by both review rounds); the fixture reddens the
  day that stops being true.
- `passesFoodType(row: { name; is_veg; is_vegan }, type: FoodTypeKey): boolean`: the port of
  `searchPassesFoodType`, the two exact-name lists included.
- `KETO_ITEM_CARB_CAP = 6`; `itemCarbCapFor(strategy, type)`: 6 when the PLANNED strategy is keto (keto and
  not vegan), else null. The app side is `planStrategyFor(strategy, foodType) == keto ? kKetoItemCarbCap :
  null`: the fixture pins the strategy-to-cap table (all 3 x 5 cells) and the number, not the basis.
- Fixture `_shared/testdata/diet_filter_fixture.json`: `{ keto_item_carb_cap, caps: [...15 cells], patterns:
  { egg, fish, meat }, exact_names: { non_veg: [...], dairy_or_egg: [...] }, rows: [{id, name, is_veg,
  is_vegan, pass}] }`, `pass` four characters (vegan, veg, eggetarian, pescatarian). Because the pattern
  strings and the two exact-name lists are IN the fixture, a word added or removed on one side only is red on
  that side (the Dart test: the file differs; the Deno test: the port's exported strings and lists must equal
  the fixture's), so no per-word probe rows are needed. Rows: EVERY asset row, and hand rows for behaviour:
  the coach's name corpus above; a missing `is_veg`; a missing `is_vegan`; `is_vegan: true` with `is_veg:
  false`; `is_vegan: true` with `is_veg` missing; each exact-name-list name with the opposite tag; duck / quail
  / goose egg; "Egg Duck Bowl"; egg and fish in one name; "Crab Meat Salad"; "Basa Fillet, Grilled"; "Egg
  Hotdog"; "Fishcake"; "Mushroom Bhurji" (`is_veg: false`); upper case.
  It is WRITTEN by the Dart test `test/contracts/server_diet_filter_parity_test.dart` from
  `searchPassesFoodType`, the three pattern constants, the two name lists (exposed for the test),
  `planStrategyFor` and `kKetoItemCarbCap`; it fails when the file differs and rewrites it under
  `RECORD_DIET_FILTER_FIXTURE=1` (a Dart-written fixture is new here: the app is the source), and a second test proves the
  comparison is live (a one-character change of the expected text is reported as a difference).
  `_shared/diet_filter_test.ts` runs the port over every row and the cap table, asserts the exported patterns
  and lists equal the fixture's, and checks each asset-derived row against the asset's id, name and tags.

**3. `suggestMeal` uses it.** In `defaultHandler` the select gains `is_veg, is_vegan`, and EVERY library row
of EVERY food type is kept only when `passesFoodType(row, type)` (the column filters stay as the query's
pre-filter). `animalRowAllowed` leaves the library path. Kept beside the port, each an `own:` or OI row:
- a capsule is never suggested to an eggetarian or a pescatarian (`CAPSULE_RE` on their `is_veg = false` rows,
  exactly where it runs today; a non-vegetarian's rows are not name-filtered today and stay so, pinned by a
  test): the app's search may list a fish-oil capsule so it can be logged; a meal suggestion does not offer one;
- for a vegan, `veganRowAllowed` runs after the port until the cloud's five tags are corrected (item 5). On the
  corrected asset it rejects no row the tags pass (pinned, see Tests), and with the cloud's old tags it keeps
  hiding the five, so no combination of old or new app, old or new cloud tags is worse than today;
- the user's saved foods are judged by name (`ownNameAllowed`, unchanged: no tags) with the coach's own
  `EGG_RE` / `FISH_RE` / `MEAT_RE`, which therefore stay in `suggestMeal.ts` beside the port's patterns (the
  app's search does not filter a saved food by diet at all): an `own:` row says so.
Carbs: `itemCarbCapFor`. Keto (not vegan): 6 g per standard serving and protein powders left out, as today.
Low carb, and a vegan on keto: NO per-food cap and powders are offered again (they rank high on protein per
kcal: a stated consequence of choice 1b); one note replaces the old filter line: "Diet strategy: Low carb. The
app plans Low carb by the day's carbs target, not per food: picks are not filtered by carbs, so prefer the
lower-carb ones and say the carbs."
The note is pushed where the old filter line is pushed (before any early return, so an empty answer carries it
and the note order of the goldens holds), only when the strategy READ is low carb, or keto with a vegan stored
type; the strategy is already "balanced" for a non-PRO caller, a failed profile read or the strategy switch,
so none of those gets it. With no cap, a low-carb caller's saved foods are no longer left out for unknown
carbs (`ownPicksFor` receives a null cap): stated.
The app's SEARCH applies no carbs cap at all, even for keto (`diet_plan_food_search.dart:4-6`); its generator
and swap do. The coach keeps the keto cap as the generator's rule on a single serving: an `own:` row says so.

Switch `DISABLE_SUGGESTMEAL_APP_DIET_FILTER` (exactly `"true"`, read per call): the old filter and caps,
verbatim (`animalRowAllowed`, `carbsStdCapFor`, `LOW_CARB_CARBS_STD_CAP`, the old note and its label test stay
in the file, still exported, for it); the two tag columns are selected on the new path only. The promise is a
byte-identical ANSWER. Golden `suggest_meal_pre_oi599.json` recorded before the first edit. The pre-2b switch still runs the
legacy handler.

**4. The asset's five tags.** `assets/data/food_database.json`: `is_vegan: false` on F0055, F0056, F0068, F0262,
F0723 (`is_veg` stays true). `SeedService._foodLibraryVersion` 11 to 12 (the twelfth routine bump: `putAll` by
id; custom foods live in another box). The app's vegan count becomes 638, the coach's number.

**5. The cloud table's five tags: a DRAFT, not a migration file.** `supabase/migrations/CLAUDE.md` forbids an
unapplied file there (Gate 14 and the ledger pairing). So this PR ships `test/sql/coach_vegan_tags_draft.sql`
(the four-tag header and the shape of migrations 205 / 210: `SET LOCAL lock_timeout`, one guarded
`UPDATE food_database SET is_vegan = false WHERE id = '<uuid>' AND is_vegan = true` per row, `GET DIAGNOSTICS`
with an exception unless exactly one row changed, the inline rollback), a local docker rehearsal
`test/sql/coach_vegan_tags_local.sh` (copied from `food_database_weight_unit_fats_oils_local.sh`), and a pin
test (copied from `test/contracts/food_database_weight_unit_migration_pin_test.dart`) that derives the five
cloud ids from the asset ids (uuid v5, namespace `5a1f0b0c-9dad-11d1-80b4-00c04fd430c8`, name
`food_database|<asset id>`) and fails if the draft names other ids. No number is minted now. On the founder's
go (the draft goes through this PR's plan reviews and B-pass): a read-only SELECT of the five ids first (only F0068 is recorded in the repo as a cloud row; the count
guard aborts everything if one is absent), then mint, copy the draft (`cmp` identical), rehearse, apply, and commit the file
with its ledger entry and hash, deleting the draft in that commit.

### Stated

- The model's `isVeg: true` narrowing and "a failed profile read shows vegan options" are the coach's own.
- Low carb: a user can now be offered a higher-carb food or a protein powder; the note tells the model.
- A pescatarian or eggetarian of the COACH keeps every row they get today and gains `bhurji` and substring fish
  names. In the APP's search three things change for an `is_veg: false` row: an egg-and-fish name is now shown
  to a pescatarian; a name with one of the added fish words is now shown to a pescatarian; a name with an egg
  or fish word AND one of the added meat words is no longer shown to an eggetarian or pescatarian. No asset
  row changes; a community or custom-library row can.
- The two-query path reads the 250 most protein-rich `is_veg = false` rows and filters by name after the limit,
  as today (196 such rows exist; the limit does not cut).

### Registry, board, docs

- `docs/architecture/coach-one-rule.md` row 70 is replaced by: one `pinned` row for the food type (App
  `searchPassesFoodType`, Port `passesFoodType`, the fixture, both tests; `suggestMeal.ts` imports the port and
  `lib/` uses the App symbol twice or more, as checks T3 / T3b / T3c need), one `pinned` row for the cap table
  (App `kKetoItemCarbCap`, Port `itemCarbCapFor`), `own:` rows (the capsule; the keto cap on one serving and
  powders, with the search's no-cap fact), and one `OI-<new>` row for the vegan name check.
- OI-599 closed. ONE new OI, blocked on the founder's go: apply the data change, then remove `veganRowAllowed`
  from the library path, and remove the new switch.
- Re-pointed docs: `supabase/functions/CLAUDE.md` rows `diet_preference_vocabulary` and `diet_strategy_targets`
  (the 25 g sentence), `lib/features/nutrition/CLAUDE.md:74` (seed version), `docs/naming_conventions.md`, SoT
  cites remapped plus one concept `coach_food_type_filter`, the diagnose doc, the context budget check.

### Tests

- The parity pair (every asset row, every list word, the hand rows, the cap table), both sides.
- Existing tests that MUST be re-pointed (found by review round 1):
  - `suggestMeal_test.ts:355-372` reads the asset's vegan rows and expects "Honey" and "Pav Bhaji" among the
    dropped: becomes `assertEquals(dropped, [])` on the corrected asset (the proof that `veganRowAllowed`
    rejects nothing the tags pass), with a positive control on literal names;
  - `suggestMeal_test.ts:568-720`, the cap tests: low carb and vegan keto have no `lte` on `carbs_std`, no
    supplements filter and the new note; keto unchanged; each old expectation kept under the new switch;
  - `suggestMeal_own_foods_test.ts` "OI-650 switch on…": its golden holds low-carb answers with the 25 g note,
    so it runs with BOTH switches on; the default-path comparison for an empty saved list is limited to the
    cases the new rule does not touch;
  - `test/contracts/food_library_v4_upgrade_behavioral_test.dart:161,199` and its test names (version 11 to 12);
  - fake rows without `is_veg` in `suggestMeal_serving_unit_test.ts` and the own-foods helpers get both tags
    (an untagged row is hidden by the app's rule).
- The legacy diet-plan generator reads every row through `passesDiet`: `food_database_tagged_test.dart`
  (vegan archetype, lines 166-190 and 249-281) is run and, if its seeded output moves with the five tags, its
  expectation is re-recorded and the move stated in the diagnose doc.
- New handler tests: a cloud row "Honey" tagged `is_vegan: true` is not offered to a vegan (the name check,
  old cloud tags) and is with the check's removal mutant; rows the query's pre-filter ADMITS and the port
  rejects (a vegan row with `is_vegan: true` and `is_veg` missing; a veg-tagged row named exactly "Chicken
  Curry") are not offered; the Fish Oil Capsule is not offered to a pescatarian and is to a non-vegetarian;
  a failed profile read gives vegan options, no cap and no strategy note; a non-PRO or switched-off caller
  gets no low-carb note; a low-carb caller's saved food with unknown carbs is offered;
  "Basa Fillet, Grilled" reaches a pescatarian and not an eggetarian; the golden under the new switch.
- Dart: a test that the five ids are `is_vegan: false`; the diet plan suites, `test/nutrition`,
  `test/features/nutrition` and the contracts folder green on the corrected asset.
- SQL: the docker rehearsal (five rows change, a second run aborts on the guard, the rollback restores).
- Mutants: the missing-tag rule dropped (port; app); the port's vegan branch ignoring `is_vegan === false`;
  each exact-name list emptied; the bird-egg rewrite dropped; the crab-meat rewrite dropped; the egg-and-fish
  rule returning none; one word removed from each pattern, on each side (red by the pattern equality); the
  cap table's balanced, low-carb and vegan-keto cells set to 6; the low-carb note shown on a failed read; the
  capsule rule applied to a non-vegetarian; the search not calling `searchPassesFoodType` (red only through
  the registry's use count: stated as registry-gated, not behavioural); eggetarian given
  fish; `itemCarbCapFor` returning 25 for low carb, 6 for vegan keto; the handler calling the port only on
  `is_veg = false` rows; the vegan name check removed; the capsule rule removed; the new switch inverted; the
  fixture generator comparing nothing; the seed version left at 11; one draft id changed.

### After round 3 (v4: these points override the text above where they differ)

Round 3 built the 1b rule and ran it against the app's rule and the coach's rule over the 196 `is_veg: false`
asset rows (0 differences), both sides' existing name corpora (1 difference, below) and about 300 further
names. The mechanism held; the findings are list content and one missed test.

- **Every ADDED word is whole-word unless it is a stem on purpose.** `basa` unanchored matched "Basanti
  Pulao" (offered to a pescatarian; denied to an eggetarian as "Egg Basanti Pulao"). The added fish entries are
  `\bbasa\b`, `seafood`, `sushi`, `sashimi`, `\bbangda\b`, `\bbass\b`. The app's existing fish alternation
  keeps its substring matching as it is today ("Fishcake", "Crabmeat"; its known false positives such as
  "Selfish Bar" exist today and are stated, not changed).
- **The claim about the coach is corrected:** for an eggetarian or pescatarian the new rule blocks every name
  the coach blocks, and allows every name the coach allows EXCEPT that a name holding a fish word only as a
  substring is now fish (so "Egg Fishcake" leaves an eggetarian); it also allows `bhurji` names.
- **The meat pattern gains** (round 3 found each of these passing all three rules today beside an egg word):
  `hamburger`, `\bspam\b`, `chorizo`, `prosciutto`, `pastrami`, `mortadella`, `wurst`, `venison`, `rabbit`,
  `kabob`, `shawarma`, `\bgyros?\b`, `\bdoner\b`, `biltong`, `bresaola`; and `hot[ -]*dog` instead of
  `hot ?dog`.
- **The fish pattern gains** (legitimate fish denied to a pescatarian by all three rules today): `\beels?\b`,
  `unagi`, `octopus`, `calamari`, `\bclams?\b`, `karimeen`, `\bkatla\b`, `bhetki`, `\bilish\b`, `chingri`,
  `kolambi`, `\brawas\b`, `bombil`.
- **Rewrites before the meat test, all global** (`replaceAll` in Dart, a `g` regex in the port's `replace`):
  other-bird eggs to `egg`; `\bcrab[\s-]*meat\b` to `crab`; `\bbombay duck\b` to `bombil` (a fish).
- A word list is a list: a meat or fish name outside it behaves as today (an unknown `is_veg: false` name
  with an egg word is an egg dish). Stated in the diagnose doc; the fixture makes any later word a one-line
  change on both sides.
- **Hand rows added**, with the verdict each must have: "Basanti Pulao" and "Egg Basanti Pulao"; "Egg
  Hot-dog"; "Egg Hamburger"; "Egg Chorizo Burrito"; "Egg Shawarma Wrap"; "Eel Fry"; "Clam Chowder"; "Bombay
  Duck Fry"; "Crab-meat Salad"; "Goat Meat (cooked)"; a row `is_veg: true` named exactly as a non-veg list
  entry (the veg branch's name check).
- **One more existing test to re-point:** `test/nutrition/diet_plan_food_search_test.dart:153`
  (`searchFamilyOf('Fish and Egg Curry')` is `isNull` today, `fish` after). The version-11 pins are at
  `food_library_v4_upgrade_behavioral_test.dart:161, 199, 219, 239, 258, 277`, `docs/sot_registry.yaml:2515`
  and `lib/features/nutrition/CLAUDE.md:74`.
- **Registry mechanics:** the Dart parity test imports BOTH app files (`diet_plan_food_search.dart` for
  `searchPassesFoodType`, `curated_diet_plan_generator.dart` for `kKetoItemCarbCap`) and names both symbols and
  the fixture; the Deno test imports `passesFoodType` and `itemCarbCapFor`; `suggestMeal.ts` imports both. The
  new OI's Surfaces line lists `tool:suggestMeal` and it stays OPEN. `animalRowAllowed` leaves the library
  path only: `ownNameAllowed` keeps calling it. Row 71's prose "the same class as OI-599" is reworded.
- **Mutants added:** `\bbasa\b` to `basa` (the "Basanti Pulao" row); the crab-meat rewrite without the hyphen;
  the bombay-duck rewrite dropped; a non-global rewrite in the port (a name with the phrase twice); `meat`
  removed from the pattern on both sides at once (the "Goat Meat" and "Egg and Meat Pie" rows).
- Cite correction: the caps are at `suggestMeal.ts:216-227`.

### After round 4 (v5: overrides everything above where it differs)

Round 4 built the final rule: 0 verdict changes on the 196 `is_veg: false` asset rows, one family change in
1,444 rows (F0775, verdict unchanged), every name of both sides' existing tests as those tests expect, and no
unsafe error the new rule introduces relative to both of today's rules. One P1 (wording), the rest P2 / P3.

- **The exact algorithm** (`searchFamilyOf`'s name part, and the port):
  1. `n` = the lower-cased name.
  2. `r` = `n` after THREE global rewrites, in this order: `\bbombay duck\b` to `bombil`;
     `\b(?:duck|quail|goose)\s+eggs?\b` to `egg`; `\b(?:crab|lobster|prawn|shrimp|fish)[\s-]*meat\b` to the
     captured animal word (`crab meat` to `crab`, `lobster meat` to `lobster`, and so on; the group is
     capturing in the real pattern).
  3. ALL THREE tests run on `r` (today's code tests egg and fish on the original name; that would leave
     "Bombay Duck Fry" with no family): meat on `r` = none; else egg and fish on `r` together = fish; else
     egg; else fish; else none.
- **Constants and fixture.** The Dart constants are the source: `kSearchEggPattern`, `kSearchFishPattern`,
  `kSearchMeatPattern` (whole regex source strings) and `kSearchNameRewrites` (an ordered list of
  `(pattern, replacement)`; the replacement for the third uses the first group). The fixture holds them as
  `patterns: {egg, fish, meat}` and `rewrites: [{pattern, replacement}]` (order kept), written from the
  constants; the port's exported constants are those strings copied verbatim and the Deno test asserts they
  equal the fixture's, so the alternation order is whatever the Dart source has. In the port, a rewrite is
  applied with a global regex built for `replace` only; the three tests use non-global regexes (a global regex
  reused for `test` keeps `lastIndex`).
- **Hand rows carry their verdicts** (eggetarian, pescatarian) for an `is_veg: false` row: Basanti Pulao (no,
  no); Egg Basanti Pulao (yes, yes); Egg Hot-dog, Egg Hamburger, Egg Chorizo Burrito, Egg Shawarma Wrap (no,
  no); Eel Fry, Clam Chowder, Fishcake, Basa Fillet Grilled (no, yes); Crab-meat Salad, Crabmeat Salad, Crab
  Meat Salad, Lobster Meat Roll (no, yes); Bombay Duck Fry (no, yes); Bombay Duck Egg Curry (no, yes); Egg
  Fishcake, Tuna Egg Salad (no, yes); Goat Meat (cooked), Egg and Meat Pie, Egg Duck Bowl, Duck Egg and Duck
  Curry (no, no); Duck Egg and Quail Egg Salad (yes, yes: the phrase twice, the proof of the global rewrite);
  Mushroom Bhurji (yes, yes). The generator computes them from the app's code; the test ALSO holds this small
  table as literals and fails when the generated verdict of a hand row differs from it, so a wrong
  implementation cannot pin itself.
- "Egg Shawarma Wrap" (and any egg dish named with an added meat word) is now denied to an eggetarian and a
  pescatarian in the app's search and by the coach; both allow it today. Deliberate (a shawarma is meat by
  default); stated in the diagnose doc with the `bhurji` gain and "a list is a list".
- The proof row for "`meat` removed from the pattern" is "Egg and Meat Pie" (not "Goat Meat", which also
  holds `goat`).
- Version 11: EVERY `11` in `food_library_v4_upgrade_behavioral_test.dart` (the test name at 159, the pins at
  161, 199, 219, 239, 258, 277, and 304, 338, 389, 397) is read and re-pointed where it means "the current
  seed version"; a `_markSeeded(hive, 11)` that means "a device seeded at 11" stays 11 and gains the upgrade
  to 12 as its expectation.
- Mutants added: the egg / fish tests on the original name; the rewrite order swapped (the "Bombay Duck Egg
  Curry" row); the third rewrite without `lobster`.

### After round 5 (CONVERGED: no P0 / P1; it rebuilt v5 and got 24 of 24 hand-row verdicts, 0 asset changes)

Build notes taken from its P2 / P3: the Dart side applies a rewrite with `replaceAllMapped` and substitutes
the stored `$1` itself (`String.replaceAll` does not expand it); the port lower-cases the name and builds its
regexes with NO `i` flag; the literal hand-row table also pins the vegan and veg characters (both "no" for an
`is_veg: false` row); the fixture spells the row "Basa Fillet, Grilled".

### As built (2026-12-18)

- The fixture also carries `pass_order` (the four food types the `pass` characters stand for) and an `asset`
  flag per row; 1,444 library rows and 107 hand rows (81 with a literal verdict in the Dart test, 26 exact-name
  list entries with opposite tags).
- Measured gate: 0 of 1,444 library rows changed verdict against the verdicts recorded from `main` before the
  first edit; then the five tags were corrected (vegan 643 to 638).
- The draft updates each of the five rows on its own in a `FOREACH` loop and names the id in the exception.
- Live, read-only, 2026-12-18: `food_database` holds 1,431 rows, none with a missing tag, 196 with
  `is_veg = false`; the five rows exist under the derived ids with `is_vegan = true`.
- The new OI is OI-699.
- B-pass fold (review `docs/reviews/65c7ef288-review.md`, 0 P0 / P1, 1 P2, 4 P3): with no cap and a ranking by
  protein alone a Low carb caller's five picks were protein shakes of 36 to 140 g carbs, so the "Stated"
  consequence above ("powders are offered again", "prefer the lower-carb ones") is REPLACED: a Low carb plan
  lists the picks known to hold at most 25 g carbs per serving first (a preference, never a filter), keeps
  protein powders out, and the note says exactly that. A handler test now pins the `isVeg` narrowing on the
  single-query path.

## PR 3b. OI-651: the Coach said Keto while the account's strategy is Low carb

Plan v3 (2026-12-18). Round 1: NOT-CONVERGED, 1 P1 and 8 P2 / P3, all taken. Round 2 on v2: CONVERGED, 2 P2 and 8 P3,
all taken in "### Round 2 folds" below. Branch `coach-one-rule-b5d`. Tier L (Edge Function text: `ai-proxy` serves the manual).
Execution mode: inline. Bundle to deploy: `ai-proxy` (the one function that serves the manual with a snapshot;
`weekly-report` bundles the manual and has no snapshot).

### Measured (read-only, 2026-12-18)

Writers of the strategy: `UserProfileNotifier.setDietStrategy` (`lib/features/profile/providers/profile_provider.dart:190`,
the Diet Plan door) and Edit Profile's save (`lib/features/profile/screens/edit_profile_screen.dart:2197`), both to
the Hive profile key `diet_strategy`; the profile push sends it to `user_profile.diet_strategy`
(`lib/core/services/sync/sync_profile.dart:240`, `dietStrategyPushEntry`, flag-gated, a blank value sends nothing).
Readers: the coach snapshot sends the EFFECTIVE strategy and its label
(`lib/features/ai_coach/services/ai_snapshot_builder.dart:171-174`: `profile.diet_strategy`,
`profile.diet_strategy_label`, from `resolveNutritionTargets`, PRO and flag gated); the chat prompt reads the
snapshot; `suggestMeal` reads the cloud column (`readStoredProfile`).

The account of the report (the one PRO account with three saved foods):
- cloud `user_profile.diet_strategy` is `low_carb`;
- its `target_history`, which the DEVICE records after every profile write with the strategy its numbers were made
  for (`TargetHistoryService.reconcile`), holds `low_carb` entries for 2026-11-26, 12-01, 12-07 (17:32 IST), 12-09,
  12-11, 12-12, 12-14, 12-16 and NO `keto` entry on any day; a strategy of Keto on 2026-12-06 would have left an
  entry dated 12-06 (a same-day change back replaces only that day's entry);
- carbs targets of 105 to 107 g on every entry (Keto would be far lower);
- `coach_memory` holds no "keto" text today (it is rewritten nightly, so this says nothing about 12-06);
- the two chats of the report (2026-12-06 and 12-07) are no longer in `ai_coach_interactions` (no reply with
  "keto" or "strategy" exists for the account), so the reply and its snapshot cannot be re-read.

What the history proves and what it does not (round 1, read from `target_history_service.dart:234-237, 336-372`):
`reconcile` writes an entry only when the EFFECTIVE targets differ from the last entry, after every profile put,
at the day rollover, after a restore and when History opens. So NO device that pushed its list ever recorded an
effective Keto with PRO known. It does not prove Keto never reached the coach: a second device (the web app, where
the report was made) holding Keto locally reaches the coach without a cloud `keto` entry if it never pushed its
list (the push follows a successful profile upsert); an entry made while PRO was unknown records Balanced; and the
12-07 chat may precede the 17:32 entry. So: no pushed record shows Keto; the two-copies explanation of the OI is
neither supported nor excluded. What remains is the model: its snapshot said `low_carb` / "Low carb", the manual's strategy passage
describes Keto at length (`captain_manual.ts:654-658`), the account's stored food preferences are keto-like (ghee,
cheese, eggs), and NO server text tells the model how to NAME the strategy (`diet_strategy_label` is sent by the app
and read by nothing: `grep -rn diet_strategy_label supabase/functions` is empty). Not reproducible: the evidence is
gone and the model is not deterministic. Stated as a plausible cause, not as proven. The reader side was re-read in
round 1 (the snapshot builder reads Hive directly, `profile` is a kept key, a flag-off build sends no key, a free or
lapsed user reads Balanced, the restore merges cloud into local, no Edge Function writes the column): none of these
turns a stored `low_carb` into "Keto".

A second way two copies can differ exists and is not this report's cause: every profile push sends the pushing
device's stored strategy with the whole profile row, so a second device holding an older value overwrites the cloud
(last writer wins, every profile field). That is the multi-device class tracked as OI-280; not changed here.

### Fix

1. ONE bullet added to the manual's "What the app sends" list (`PARITY_MANUAL_NEW.whatTheAppSends` in
   `supabase/functions/_shared/captain_manual.ts`, a pure addition whose OFF text is already empty,
   `parity_text_legacy.ts:39`, so the parity switch `DISABLE_COACH_PARITY_TEXT_RULES` removes it with the rest of
   the list and the OFF golden does not move), after the `targets_are_default` bullet:
   "- snapshot.profile.diet_strategy_label (chat snapshot): the user's diet strategy as the app shows it: Balanced,
   Low carb or Keto (snapshot.profile.diet_strategy is the same value as a key; absent = Balanced). Name the
   strategy only with this label; Low carb is not Keto, so never tell a Low carb user they are on Keto, whatever
   they eat. A vegan on Keto keeps the label Keto while the plan is a Low carb plan; snapshot.daily_targets stays the
   Keto split."
   Rule 25: the coach states the strategy the app shows, by the app's own label (`DietStrategy.label`,
   `diet_strategies.dart:19-21`), which the snapshot already carries. The list is the right home, not the strategy
   passage: the OFF golden `parity_texts_pre_3d_iii.json` holds the whole manual with the passage, so an edit of
   the passage would move it.
2. The ON golden `_shared/testdata/parity_texts_on_3d_iii.json` holds the whole list
   (`parity_text_rules_test.ts:152`): it is REGENERATED with its own script
   (`deno run --allow-all --node-modules-dir=none supabase/functions/_shared/testdata/capture_on_3d_iii_golden.ts`)
   and is part of the diff; its only change must be the one bullet (checked with `git diff --stat` and by eye).
   `PARITY_MANUAL_PAIRS.length` stays 17.
3. Deno test `_shared/captain_manual_strategy_label_test.ts`, phrases hard-coded as in
   `captain_manual_unknown_values_test.ts`: the served manual holds the bullet exactly once, directly after the
   `targets_are_default` bullet; it is STILL there with `DISABLE_DIET_STRATEGY_MANUAL_RULES` on (the passage is gone,
   the naming rule stays: stated, harmless, a label is a label) and with the food-type and supplements switches on;
   it is ABSENT with `DISABLE_COACH_PARITY_TEXT_RULES` on.
4. Dart test `test/contracts/coach_strategy_label_manual_test.dart`: reads the bullet from the TS source and
   requires each `DietStrategy.values[*].label` to appear in it and no other capitalised strategy word; and that
   the app's snapshot carries `profile.diet_strategy_label` equal to that label for each stored strategy of a PRO
   user (through `AiSnapshotBuilder`, the harness of `diet_strategy_targets_writer_to_reader_test.dart:203-204`).
   `server_text_snapshot_paths_test.dart` gains `expect(profile['diet_strategy_label'], 'Balanced')` beside its
   existing `diet_strategy` assertion (its fixture already builds with the flag on and PRO).
5. "A test that the cloud copy follows the device after a strategy change" (the OI's done-when; none exists: the
   existing ones are a source grep and a pure `dietStrategyPushEntry` test): `test/sync/diet_strategy_push_test.dart`
   on `SyncHarness` (`test/sync/sync_domain_skip_harness.dart`, the pattern of
   `test/sync/unit_preference_push_restore_test.dart:60-130`): change the strategy through
   `UserProfileNotifier.setDietStrategy`, call `SyncService.instance.pushUserProfileForSyncDomain()`, read
   `h.server.writesTo('user_profile')` and assert the row's `diet_strategy` for `low_carb`, then `keto`, then back;
   with the strategy flag off the row carries no key.
6. A capture for the next report (the two chats could not be re-read): the `ai-proxy` chat size log line gains one
   field `snapshot_strategy=<balanced|low_carb|keto|absent>`, the snapshot's `profile.diet_strategy` through
   `normalizeDietStrategy` (`absent` when the key is missing): three fixed words, no user text, no user id. A pure
   helper in `_shared/diet_strategies.ts` (`snapshotStrategyLogValue(snapshot)`) with its Deno test, and a Dart
   source pin that `ai-proxy/index.ts` calls it once in the size line. It tells a later investigator what the model
   was sent, which the database no longer does.
7. `weekly-report` also bundles the manual (`weekly-report/index.ts:426`) and has no snapshot; it states the strategy
   in its own line (`weeklyReportDietStrategyLine`). The bullet says "(chat snapshot)" so it claims nothing there.
   `weekly-report` is NOT redeployed: its live copy keeps the manual without the bullet until its next deploy for
   another reason, which is harmless (the bullet is inert without a snapshot). Deploy: `ai-proxy` only.
8. Registry (`docs/architecture/coach-one-rule.md`): one `fn:ai-proxy` row "the diet strategy's name in the manual",
   App `lib/core/constants/diet_strategies.dart` `DietStrategy`, status `test:` + the Dart test of step 4 (coach
   prose is never `pinned`). Docs: the `coach_server_text_snapshot_paths` row of `supabase/functions/CLAUDE.md`, the
   `diet_strategy_targets` row of `lib/features/nutrition/CLAUDE.md`, the SoT concept `diet_strategy_targets`
   (a reader note), `docs/naming_conventions.md` only if a new name needs it (`snapshot_strategy` log field).
9. OI-651 is NOT closed by this PR (round 2, finding 1): its done-when asks for the device value to be read and the
   disagreement explained or shown to be a one-off, and neither is possible from here (the device is the founder's,
   the chats are gone). The entry stays OPEN, rewritten: what was measured, what this PR added, and "Blocked on:
   the next report of a wrong strategy name; the `snapshot_strategy` log field then says what the model was sent.
   The founder may close it as a one-off." The commit carries no `closes-oi` trailer. Diagnose doc `b5d651` (full
   template), outcome "not reproduced; cause unproven; no pushed record shows Keto".

### Round 2 folds

- The log helper takes `unknown` and never throws (it sits on the chat path): a snapshot that is absent, a string,
  an array, a number, with no `profile`, with a non-object `profile`, or with `diet_strategy` missing, `null` or a
  non-string reads `absent`; a string value goes through `normalizeDietStrategy` (so an unknown word reads
  `balanced`, never the word). The Deno test covers each of these inputs.
- The Dart source pin strips comments and requires exactly one call of the helper INSIDE the `system_prompt_size`
  template literal (the shape of `coach_meal_ask_wiring_test.dart:45`), not a count over the file.
- `_shared/diet_strategies.ts`'s header and the `diet_strategy_targets` row of `supabase/functions/CLAUDE.md` say the
  log helper is not part of the mirror.
- The bullet's vegan sentence is extended: "... while the plan is a Low carb plan; snapshot.daily_targets stays the
  Keto split."
- The manual's "Older values" line (keto / low_carb as old `diet_preference` values meaning non_veg) is named in the
  diagnose doc as the one other place the model reads both words; it concerns the food type, and is not changed.
- The Dart label test names the vocabulary: every word of the bullet's "Balanced, Low carb or Keto" enumeration,
  parsed from the text between "shows it:" and "(", must equal `DietStrategy.values` labels in order; no check on
  "capitalised words".
- The push test seeds through the notifier while the harness is paused and unpauses only for the push, as the
  unit-preference test does. Edit Profile's write (`edit_profile_screen.dart:2197`) puts the same stored key that the
  push reads; stated, not separately tested.
- `check_context_artifact_budget.dart` is run after the `supabase/functions/CLAUDE.md` edit.

### Stated

- The cause is not proven; the fix removes the one gap found (no naming rule) and cannot promise a model never
  mislabels.
- The label is the EFFECTIVE strategy: a user whose PRO lapsed reads Balanced in the app and in the snapshot while
  the cloud column still holds the stored value; `suggestMeal` applies the stored value only to a PRO caller, so the
  two agree for every caller the tool serves.
- Multi-device last-writer-wins on the profile row: OI-280.

### Mutants

The bullet removed; the bullet moved to the end of the list; "Low carb" misspelt in the bullet; a fourth strategy
word in the bullet; the bullet naming only the key; `DietStrategy.lowCarb`'s label changed in the app (the Dart
test red); the push entry dropped from the payload (test 5); the push entry sent with the flag off; the log helper
returning the raw value (an arbitrary string must read `balanced`, never be echoed); the log helper reading
`absent` as `balanced`; `ai-proxy` not calling the helper.

### After the B-pass (2026-12-18)

The bullet was reworded by the B-pass fold (`docs/reviews/0e87c4b24-review.md` findings 2 and 3): "absent = Balanced" became "a snapshot without the key = Balanced", and two clauses were added (a tool note that says Low carb for a vegan on Keto names the plan; with no snapshot at all the prompt's own Diet strategy line names the strategy). The served text is in diagnose `b5d651`. The push test also observes the sync trigger (finding 1) and the proxy pin is anchored to the size line's own literal (finding 4).

## PR 3c. OI-699 step 2: the coach's own vegan name check leaves the library path of suggestMeal

Plan v3 (2026-12-18; round 1 NOT-CONVERGED: 1 P1, 5 P2, 2 P3, taken in "### Round 1 folds"; round 2 NOT-CONVERGED: 1 P1, 2 P2, 3 P3, taken in "### Round 2 folds", which override the lines they name). Rule 25. Execution mode: inline, one worktree (`coach-one-rule-b5e`), one PR. L-tier (the
`ai-proxy` bundle changes). Founder go for the tag correction was given 2026-12-18 and migration 212 is applied
(PR 562), which was the precondition of this step.

### What is there

`supabase/functions/_shared/tools/nutrition/suggestMeal.ts` `defaultHandler`, the branch for vegan / veg / non_veg
(the `else` of the eggetarian / pescatarian branch): the query filters `is_vegan = true` for a vegan, then with the
OI-599 path on (`appFilter`, i.e. `DISABLE_SUGGESTMEAL_APP_DIET_FILTER` not exactly "true") every row goes through
the port `passesFoodType(r, type)`, and then, switch on or off, `if (type === "vegan") rows = rows.filter((r) =>
veganRowAllowed(r.name))`. That last line is the coach's own name rule (`VEGAN_ABSOLUTE_RE` and the plant-before
rescue). The app has no such rule: its vegan verdict is the tags, the two exact-name lists and the name families
(`searchPassesFoodType`), which the port equals row for row (fixture `diet_filter_fixture.json`). Registry row
`tool:suggestMeal` "a vegan is not offered a library food whose NAME holds a dairy or honey word, whatever its
vegan tag": status `OI-699` (an open difference).

### Measured (live, read-only, 2026-12-18 after migration 212)

- 626 rows are `is_vegan`. None matches the absolute word list (a SQL `~*` of the same words with word
  boundaries: 0 rows). 24 match a rescuable word (milk, butter, cheese, curd, dahi, yogurt); all 24 have a plant
  word directly before it (Almond Butter, Coconut Milk (Canned), Soy Yogurt, Jif Peanut Butter (Creamy), ...). So
  the name check rejects NO live vegan-tagged row today: removing it changes no answer today.
- The asset: `suggestMeal_test.ts` "Unit 2b B-pass 2" already asserts the name check drops none of the asset's 638
  vegan rows.
- So the removal is a change of RULE, not of today's answers: after it a row tagged vegan whose name holds a dairy
  word (a future row, or a wrongly tagged one) is offered, as the app's search offers it. The tag is the one truth
  on both sides; a wrong tag is a data defect (OI-701 holds one found today: Ferrero Rocher).

### Change

1. `suggestMeal.ts`: the library line becomes `if (type === "vegan" && !appFilter) rows = rows.filter((r) =>
   veganRowAllowed(r.name));`. With the switch ON (`appFilter` false) the path is the pre-OI-599 one and stays
   byte-identical to the golden `testdata/suggest_meal_pre_oi599.json` (76 cases). `veganRowAllowed` itself stays
   exported and unchanged: `ownNameAllowed` (the user's saved foods, which have no tags) still calls it, and the
   kill-switch path. The header comment (around line 247) is rewritten: the name check no longer runs on the
   library path; it is the saved foods' rule and the kill-switch path's.
2. The failed-profile-read path (vegan options for everyone): it goes through the same branch with `type` vegan;
   after the change it is the tags and the port only. `suggestMeal_test.ts` "Unit 2b B-pass 3" asserts
   `veganRowAllowed(p.name)` for each pick of that path on its fixture; that assertion is replaced by the port's
   verdict (`passesFoodType`) so the test states the rule that now decides, and its fixture gains one row tagged
   vegan with a dairy word in the name that must now be offered (and is dropped with the switch on).
3. `suggestMeal_app_diet_filter_test.ts` "OI row: the vegan name check still runs after the port, for a cloud row
   whose vegan tag is wrong" is rewritten to the new rule, both directions and the switch:
   - new path: a row tagged vegetarian and vegan named "Honey Oat Bar" IS offered to a vegan (the tag decides);
     the same name tagged not vegan is not; a row with no vegan tag is not (the query's `is_vegan = true`);
   - a name on the app's exact-name lists (`EXACT_DAIRY_OR_EGG_NAMES`) tagged vegan is still hidden (the port);
   - switch on: "Honey Oat Bar" tagged vegan is hidden (the old path's name check), golden unchanged;
   - the user's SAVED food "Honey Oat Bar" is still held back for a vegan on both paths (`ownNameAllowed`).
4. `suggestMeal_test.ts` "Unit 2b B-pass 2" (the asset scan): its comment "it stays in the handler only for the
   cloud table's old tags" becomes "it is the saved foods' rule and the kill-switch path's"; assertions unchanged.
5. Registry (`docs/architecture/coach-one-rule.md`): the `OI-699` row is removed (no difference is left: the
   library verdict is the `pinned` row of OI-599). If the registry test requires every tool to keep its rows, the
   two `pinned` rows and the `own:` rows of suggestMeal remain; an `own:` row for the saved foods' name rule
   already exists. The SoT concept `coach_food_type_filter` text and `supabase/functions/CLAUDE.md` line 59 are
   updated to say the same.
6. OI-699: step 2 done; it stays OPEN for step 3 only (remove the switch `DISABLE_SUGGESTMEAL_APP_DIET_FILTER` and
   the old path after one release with no rollback; "Blocked on: one release with no rollback").
7. Diagnose: this is not a bug fix (no wrong answer exists today), so rule 22 does not bind it; it IS a change of
   rule, so the commit subject is `feat(coach-one-rule): ...` (not `refactor`), its body avoids the words the
   commit-msg hint reads as a fix, and the mutation proof goes into the PR body and the plan-review record.
8. Deploy: `ai-proxy` only (the one bundle that holds `suggestMeal.ts`), under the founder's standing direction of
   2026-12-17 (routine merges and deploys of this programme need no separate go), then records.

### Round 1 folds

- **Authority for the rule change (finding 5).** Removing the check removes a safety net for a wrongly tagged row;
  it shows a vegan what the app shows them. That is the founder's rule 25 (2026-11-30: one rule, a difference is a
  defect) and the founder choice 1a of OI-599 (2026-12-17, built as recommended and changeable: the five foods are
  corrected in the food data, not excused in the coach's rule); the step is the tracked done-when (2) of OI-699.
  It is reported to the founder in plain words with the PR, and the kill switch restores the old check in one
  secret. Wrong tags are handled as data (OI-701).
- **The live measurement (finding 5).** The SQL used Postgres word boundaries (backslash-m and backslash-M) with
  the same word list (0 absolute hits) and listed the 24 rescuable names, which were read one by one for the plant
  word before. It licenses "no vegan-tagged row of today's table is rejected", nothing about a future row.
- **Four tests go red, not two (finding 1, P1).** Besides the two named in steps 2 and 3:
  - `suggestMeal_app_diet_filter_test.ts` "switch on: every request recorded BEFORE the change ..." fails at its
    `sameRule` assertion: the golden's foods hold vegan-tagged dairy and honey rows, so a Balanced vegan request on
    the NEW path no longer equals the pre-OI-599 answer. `sameRule` is narrowed to exclude `diet === "vegan"` (the
    new path differs for a vegan by design now); the switch-ON half (`off.res == c.answer`, all 76 cases) is
    untouched and stays the golden's proof. A new assertion in the same test states the vegan difference exactly:
    for each golden case with a vegan caller on a `sameRule`-shaped strategy, every candidate of the old answer is
    still a candidate of the new one's pool (the new path only adds), and every added name is a row tagged vegan
    that `veganRowAllowed` alone rejected.
  - `suggestMeal_test.ts` "Unit 2b: handler per stored food type": its vegan block expects the tagged rows minus
    the name-denied ones; it becomes "every row tagged vegan that the port passes" (the four denied fixture names
    are now offered) plus the same block under the switch, which keeps the old count.
- **The failed-profile fixture row (finding 6):** the added row ("Honey Oat Bar", tagged vegetarian and vegan) gets
  the highest protein of the fixture so it is one of the five picks on the new path; the test asserts it is a pick
  on the new path and absent with the switch on.
- **Cites (finding 3):** `docs/sot_registry.yaml` concept `coach_food_type_filter` sentence about the name check,
  the three `suggestMeal.ts` line ranges of the registry (remapped with the cite mapper after the edit, and again
  after any fix commit), and one dated line in diagnose `b5c599` saying the check left the library path.
- **Registry (finding 7):** the `OI-699` row is removed outright (the hedge of step 5 is dropped; the registry
  test passes without the row, checked by the round 1 seat in a clone).

### Round 2 folds (round 2 on v2: NOT-CONVERGED, 1 P1, 2 P2, 3 P3; these REPLACE the matching lines above)

- **The golden test's vegan assertion (P1).** The handler returns `top_picks` (at most 5) and the number
  `total_candidates_searched`, no pool, and a new row can push an old pick out of the five (measured by the seat:
  "Plain Rice" leaves for "Honey Oats"). So the assertion written in the round 1 fold is dropped. In its place,
  for each golden case with a vegan caller that `sameRule` covered before (Balanced): (a) the new
  `total_candidates_searched` is not less than the golden's; (b) every new pick that is not a golden pick is a
  golden food tagged vegan that `veganRowAllowed` rejects (so the only way the answer moved is the removed check);
  (c) over those cases at least one answer differs from the golden (the assertion is not vacuous). `sameRule`
  itself is narrowed by `c.diet !== "vegan"` as planned; the switch-ON half is untouched.
- **"Unit 2b: handler per stored food type" (P2).** Both vegan assertions change: the count becomes the number of
  within-budget fixture rows tagged vegan (all pass the port), and the loop that asserted no pick is on the
  `denied` list is replaced by "at least one pick is on the `denied` list" (the tag decides). The same block runs
  once more with `DISABLE_SUGGESTMEAL_APP_DIET_FILTER` set to "true" in a try / finally (the pattern at
  `suggestMeal_test.ts` line 653), where the old count and the old loop hold.
- **No row is added to `FOODS` (P3).** The shared fixture already holds rows tagged vegan that the name check
  rejects (Honey, Pav Bhaji, ...), so "Unit 2b B-pass 3" is rewritten on the existing fixture: on the new path every
  pick passes `passesFoodType` for vegan and at least one pick fails `veganRowAllowed`; with the switch on every
  pick passes `veganRowAllowed`. "Honey Oat Bar" is used only in the dedicated test of step 3, with its own rows.
- **Authority, reworded (P3).** Step 2 is the tracked direction of OI-699 done-when (2) (an agent-filed entry; the
  founder's go in its title covered the data change, step 1). It follows the founder's standing rule 25. It was not
  separately approved; it is reported to the founder in plain words with the PR, changeable, and one secret
  restores the old check. OI-699's sentence "a correctly tagged cloud row is the only thing that hides a food from
  a vegan" is corrected in the OI: the port's two exact-name lists also hide rows, as in the app.
- **Docs (P3):** `docs/naming_conventions.md` needs no edit (its switch entry does not mention the vegan check).

### Mutants

The `&& !appFilter` dropped (the name check runs again on the new path): the "Honey Oat Bar is offered" test red.
The condition inverted (`&& appFilter`): the same test and the switch-on test red, and the golden test red. The
line deleted outright: the switch-on tests ("Honey Oat Bar" hidden with the switch on, the per-type handler block
under the switch) and the golden's switch-ON half red. The narrowed `sameRule` widened back: red on the vegan
cases. The failed-profile path forced through the name check: its test red. `ownNameAllowed`'s vegan line without
`veganRowAllowed`: the saved-food test red. The port bypassed for vegan: the exact-name test red.

### Stated

- Today's answers do not change (measured above); the proof that they could is the fixture row.
- The 13 foods the cloud lacks (OI-700) and the wrong tags (OI-701) are data, not this rule.

### Round 3 (on v3): CONVERGED, 0 P0 / P1, P3 only, taken

- The stale sentence of "### Change" step 2 ("its fixture gains one row") is void: no row is added to `FOODS`.
- The saved-food case of step 3 uses a library WITHOUT a "Honey Oat Bar" row (a held-back saved food is not in
  `ownKeys`, so a same-named library row tagged vegan would be offered on the new path and the test would assert
  the wrong thing).
- The exact-name case uses "Dal Makhani" tagged vegan (the query admits it, `veganRowAllowed` passes it, only the
  port hides it); a name the old check also hides would not show which rule hides it.
- The golden's one failed-profile case stays under `sameRule` only because its picks hold no vegan-tagged dairy
  row; the failed-profile path is pinned by "Unit 2b B-pass 3", not by the golden.

### After the B-pass (2026-12-18)

`docs/reviews/e0d3db5ea-review.md`: the removal was pinned on the plain Balanced request only (seven mutants that kept the name check for one strategy or one argument survived). A hand test now runs the tagged, name-denied row under every strategy and argument, on both paths; the golden block skips a pick by its own flag; a same-named held-back saved food is pinned not to hide the library row.

## PR 4. OI-610 and OI-611: a name shared by a library exercise and an approved community exercise

Plan v4 (2026-12-18; v1 to v3 reviewed NOT-CONVERGED; findings are marked [r1], [r2], [r3] by round; round 3 had
one P2 and one P3, both on the registry-test wording, and ran everything else green). Rule 25. Execution mode: inline, one worktree (`coach-one-rule-b5f`), one PR. L-tier (the
`plateau-alert` and `weekly-report` bundles change). Founder choice (2) of 2026-12-17 (asked, built as recommended,
changeable): the library exercise wins on the device and the coach follows.

### What the two issues say

- OI-610: the app's exact-name lookup (`ExerciseRepository.getByExactName`, `exercise_repository.dart:62-76`) takes
  the FIRST row of the exercise box in key order, and the box held approved community rows (keyed by a UUID, no
  `exercise_type`) beside the bundled rows. For a shared name the device could read either row. The server
  (`_shared/plateau_scan.ts` `isCompoundByExactName`, lines 368-376) therefore treats a name any approved community
  row carries as NEVER compound ("equal to the app, or quieter").
- OI-611: the same lookup could show the community row's cues (none); the coach's `getFormCues` reads the library
  only and states the bundled cues.

### Measured (2026-12-18)

- The app no longer holds such rows. OI-568 (diagnose `ac8d4a`) removed the community pull by default
  (`SyncService.syncCommunityItems` returns at `SyncFlags.communityPullRemovedEnabled`, `sync_community.dart:942`)
  and `SeedService._removePulledCommunityCopies` (`seed_service.dart:475-501`) deletes, once per device, every
  account-owned exercise-box row (`ExerciseRepository.isAccountOwnedExerciseRow`: `source == 'community'` with a
  `user_id`; the pull stored the whole cloud row, so every pulled row has one). The exercise box is the bundled
  library. So on the device the library exercise already wins: there is no other row of that name to read.
- What is left is on the server: `loadActiveLibrary` still reads `user_custom_exercises` where
  `approved_for_library` and `isCompoundByExactName` still answers false for such a name. That is the server being
  QUIETER than the app for a lift the app would call compound (plateau notice in `plateau-alert`, the plateau tone
  of `weekly-report`).
- Live (read-only SELECT): 0 approved community exercises, 872 active library rows; no name is shared today. So no
  answer changes on the day of the change.
- `getFormCues` already reads the library only: with the device holding library rows only, OI-611 has no
  difference left.

### Change (server only; no app code changes)

1. `_shared/plateau_scan.ts`:
   - `loadActiveLibrary` reads the active `exercise_library` rows only (the `user_custom_exercises` read is
     removed: one request less per run);
   - `isCompoundByExactName(name, library)` = `libraryRowByExactName` and its `exercise_types`, nothing else (the
     community clause is removed);
   - `LibraryRow.community` is removed, and with it the `r.community !== true` term of `loadPlateauScan`'s
     empty-library guard (an empty library is still `unavailable`);
   - the header comments that describe the community rule are rewritten.
2. Fixture `_shared/testdata/plateau_scan_fixture.json`: the `community` list is removed, and case F's
   expectation for "Shadow Press Z" (the library row `Z908`, compound) becomes `compound: true`. [r1] The values
   that follow, derived from the scan's rules and not from either side's output: the three flat lifts of case F
   all span 28 days, the order is span descending then code-unit name order, so `flat` is
   `["Shadow Press Z","Zercher Squat Z","chin Row Z"]` ("S" < "Z" < "c"); the existing `notices` entry (Zercher)
   stays, and one for Shadow Press Z is added (its best e1RM 66.6667 gives the text's "~66.5 kg"; the exact text
   is worked out at build from `plateauNoticeText`'s rounding rule and written by hand). The case title ("a
   community name") and the comment near line 37 of the Dart parity test are reworded. The expectation is edited by hand and must be reproduced by BOTH sides:
   `_shared/plateau_scan_test.ts` (the port) and `test/contracts/server_plateau_scan_parity_test.dart` (the app's
   own restore, scan and insight). Neither side is used to generate the other's expectation.
3. `test/contracts/server_plateau_scan_parity_test.dart`: the block that seeded the fixture's community rows into
   the exercise box is removed (the app's box does not hold them); case F asserts the new `flat`, the Shadow
   Press Z notice and the insight id `plateau_shadow press z`. [r2] WHY the box holds no such row is already
   proven by `test/contracts/community_pulled_copies_removal_behavioral_test.dart` (the delete, including a
   bundled row of the same name); no duplicate group is written. That file gains ONE test for what is new here:
   a pulled community row of a bundled COMPOUND name whose key sorts BEFORE the bundled id (a UUID starting with
   a digit) is read first by `getByExactName` before the delete (`isCompoundByExactName` false), and after
   `removePulledCommunityCopiesForTests()` the lookup returns the bundled row and `isCompoundByExactName` is
   true. [r3] The test reads through `ExerciseRepository.instance` (the constructor is private) and pre-sets the
   step-3 flag as its sibling tests do.
4. `_shared/plateau_scan_test.ts`: "a name an approved community row carries is never compound" is replaced by its
   opposite on the same rows (the library row decides, and a row list with extra non-library-shaped entries cannot
   exist: the type no longer has the field); [r1] because a type error proves nothing where tests run unchecked,
   the replacement test also passes a row cast through `unknown` that carries `community: true` beside the
   library row of the same name and asserts the verdict is the library row's (so a restored clause is red at
   RUN time); [r2] the cast row's `id` sorts AFTER the library row's (`libraryRowByExactName` takes the first
   match in `id` order: a cast row sorting first would be picked by CORRECT code and the test would be red for
   the wrong reason); the dead `fixture.community ?? []` reads (lines ~55, ~262) and the `user_custom_exercises`
   table of `caseTables` (~261) are removed; the strings `.from("exercise_library").select("id, name,
   name_aliases, exercise_types")` and `fieldContains(row.exercise_types, "compound")` in `plateau_scan.ts` stay
   verbatim (`exercise_library_types_backfill_guard_test.dart` source-greps both); "loadPlateauScan: a library with no cloud row (empty, or only community names)" keeps its empty
   case only; "loadActiveLibrary: the active cloud rows, then the approved community names; null on any failed
   read" is rewritten to the library rows alone, and its failed-read loop drops `user_custom_exercises` (a
   failed `exercise_library` read still gives null); a new test asserts `loadActiveLibrary` makes exactly ONE table read, of
   `exercise_library` (a fake db that fails on any other table).
5. Registry `docs/architecture/coach-one-rule.md`: the three rows citing OI-610 / OI-611 (`fn:plateau-alert`,
   `fn:weekly-report` "compound status of a name shared ...", `tool:getFormCues` "cues of a name shared ...") are
   removed: no difference is left, and the compound verdict is already inside the `pinned` plateau rows (fixture
   `plateau_scan_fixture.json`).
   [r1] `test/contracts/coach_one_rule_registry_test.dart` uses those rows as mutation anchors and goes red
   without them (2 of 32 tests). Both get a new anchor, in the same commit as the row removal and the board move
   (T7 reds when the rows go and the entries stay OPEN).
   [r2] The v2 anchors on OI-606 are withdrawn: T7 reads only board entries whose title holds
   "(one rule, OI-538 4f)", and after this change no OPEN entry does, so no row of the real doc can give a T7
   mutant (and a real OI is a moving anchor: this is the second time a closed OI broke these tests). Both tests
   move to a SYNTHETIC base held in memory only: the board text gains an entry
   `## OI-99990 — synthetic entry for the registry test (one rule, OI-538 4f)` (Status OPEN, Surfaces
   `fn:weekly-report`), and the doc text gains a row of `fn:weekly-report` citing OI-99990 with the app cell
   `lib/shared/repositories/exercise_repository.dart` `ExerciseRepository.getByExactName` (a real symbol on a
   code line, as T4 needs). Each test first asserts the base reports NO problem, then: (a) deleting the row gives
   `T7: OI-99990 lists \`fn:weekly-report\``; (b) the symbol-in-a-comment, CLOSED, absent, Surfaces lacking,
   prefix token, next section, IN_PROGRESS and spacing cases all run on that base (every `_red` / `_green` /
   `parseDoc` of the test takes the base doc and board, not `_doc` / `_repo`). Nothing synthetic is written to
   the real doc or board. [r3] Placement: the board entry is inserted BEFORE the first real `## OI-` heading (a
   real section must follow it, or the "next section" case reddens for the wrong reason); the doc row goes right
   after an existing `fn:weekly-report` row, with a States text no other row has. Mutation proof: `t7`'s inner
   check (`if (!cited.contains(...)) out.add`) neutered: the deleted-row test reddens. [r3] The "symbol only in a
   comment" rule is enforced TWICE in the validator (`parseDoc`'s `ref()` ~404-410 for every row with an App or
   Port cell, and `t4Oi` ~719-727), so neutering `t4Oi`'s copy alone stays green (measured in round 3; the
   redundancy predates this PR and is left as it is): the proof neuters BOTH copies together and the re-anchored
   test must redden; the record states that one copy alone does not.
6. Docs: `getFormCues.ts` lines 13-14 ("Stated: the app's box also holds approved community rows ...") are
   corrected in the same two lines (its SoT ranges do not shift); `plateau_scan.ts` header lines ~30-32 and
   ~362-366; `supabase/functions/CLAUDE.md` lines ~234 and ~239; [r2] no row of
   `lib/shared/repositories/plan_engine/CLAUDE.md` describes the rule (v1 was wrong), none is edited; the SoT
   concepts that cite `plateau_scan.ts` lines are remapped (`citemap_apply.py`), [r1] and the entry near
   `docs/sot_registry.yaml:21185` loses `approved_for_library` from `fields_read` [r2] and the
   `user_custom_exercises (...)` item from `also_reads` (~21202); diagnose `7b3e9d` (lines ~123-128, the old
   rule) gains one dated line pointing to `b5f610`, its text otherwise untouched. Stated: the closure ledgers
   `docs/audit/coach-parity-close.closure.yaml` and `coach-parity-l4f.closure.yaml` name OI-610 / OI-611 as
   `blocked_on_user`; they are records of those batches' close and are not rewritten.
7. [r1] Commit subject `fix(coach-one-rule): ...` (the server could be quieter than the app for a compound
   lift; no answer is wrong today, and the diagnose doc says so). OI-610 and OI-611 are closed (`closes-oi`) and
   both entries MOVE to `docs/audit/closed_issues.md` (appended, never rewritten) in that same commit, each with the outcome "the device holds library rows only since
   OI-568; the server's community rule is removed". Diagnose doc `b5f610` (full template; recurrence: the class is
   "a server rule written to match a device state that a later change removed").
8. [r1] Deploy: `plateau-alert` and `weekly-report` (behaviour changes: both call `loadActiveLibrary`), and
   `ai-proxy` (no behaviour change; its bundle holds `plateau_scan.ts` through the progress tools and the edited
   `getFormCues.ts` comment, and it is deployed so the most-deployed bundle equals main). Stated, not deployed:
   `pr-detection` and `i-see-you-callout` hold `plateau_scan.ts` only through `pr_value.ts` and call neither
   changed function; their live text differs from main by this file until their next deploy, with no behaviour
   difference (written on the deploy record).

### Stated

- A debug build can set `disable_community_pull_removal` and pull again; that path is a rollback of OI-568, not a
  supported state, and it re-opens the difference on that device only.
- `ExerciseRepository.isAccountOwnedExerciseRow` leaves a `source: 'community'` row with NO `user_id` in the box (a
  possible future shared feed; none exists). If such a feed is ever built, its rows must not carry a library name,
  or the lookup must prefer the bundled row. [r2] This is written in the diagnose doc and on the closed OI-610
  entry, NOT as a comment in `exercise_repository.dart` (v2 promised one: that file is account tier and seven
  SoT ranges cite it; "no app code changes" stays literally true). No app code path changes now (`getByExactName`
  is read by the plan engine; changing it for a row shape that does not exist is not worth a plan-engine
  change).

- [r1] A browser tab still running a build from before OI-568 can pull a community row into the box after the
  once-per-device delete has run (named in diagnose `ac8d4a` and `lib/core/services/CLAUDE.md`); the row then
  stays. Same standing as the debug switch: a state OI-568 already owns, on that device only, and with 0 approved
  community exercises live there is no row to pull.

### Mutants

The community clause restored in `isCompoundByExactName` (with the field back: [r1] the cast-row test is red at
run time; case F does NOT redden, because the fixture no longer carries community rows); `loadActiveLibrary` reading the community table
again (the one-read test red); the fixture's `compound: true` for Shadow Press Z set back to false (both sides
red); the seed's exercise-box delete removed (the new test in the removal file red); [r2] in that new test the
community key changed to sort AFTER the bundled id (its "before the delete" assertion red: proves the fixture
really puts the community row first); the two registry-validator mutants of step 5.

## OI-701. Eight doubtful vegan tags (founder decision 2026-12-18)

Plan v3 (2026-12-18; round 1 CONVERGED with three P3 wording notes, folded; round 2 NOT-CONVERGED on one P2, the release order stated backwards, and three P3, folded and marked [r2]). Execution mode: inline, one worktree (`oi701-vegan-tags`), two PRs (the draft, then the apply record), the
migration-212 pattern. Founder decision in chat: all six named items are not vegan (eight rows).

### Change

1. `assets/data/food_database.json`: `is_vegan` true -> false on F0591 Imarti, F0779 / F0780 / F0781 Thai Green / Red / Yellow Curry,
   F1063 Kimchi, F1189 Worcestershire Sauce, F1222 Ferrero Rocher, F1364 Winkies Fruit Cake. `is_veg` and every other field unchanged.
2. `lib/core/services/seed_service.dart`: `_foodLibraryVersion` 12 -> 13 with a dated comment (an installed food box re-seeds;
   `putAll` keyed by id overwrites the rows).
3. `supabase/functions/_shared/testdata/diet_filter_fixture.json`: re-recorded by `RECORD_DIET_FILTER_FIXTURE=1` from the app's code
   (only the eight rows' tags change).
4. Tests: `food_library_v4_upgrade_behavioral_test.dart` (every upgrade case ends at 13; a new v12 -> v13 case with the eight
   rows tagged vegan first; the MIRROR case at 13), `server_diet_filter_parity_test.dart` (the asset's vegan count 638 -> 630; a
   new test that the eight are not vegan, stay vegetarian and never pass the vegan filter).
5. Cloud: `test/sql/doubtful_vegan_tags_draft.sql` (migration 212's body with the eight cloud ids, each row guarded; inline
   rollback), `test/sql/doubtful_vegan_tags_local.sh` (212's rehearsal with eight rows: 10 checks),
   `test/contracts/doubtful_vegan_tags_draft_pin_test.dart` (212's pin test: the whole text, the ids, the rollback, the asset).
6. Docs: diagnose `d7a701`, OI-701 decision note, SoT seed-version text and the shifted `seed_service.dart` ranges, [r2] and
   the seed-version phrase in `lib/features/nutrition/CLAUDE.md` (the curated-generator row: 12 -> 13 with OI-701).
7. After review and merge: read the eight rows live, mint the number, `cp` + `cmp`, rehearse that file, apply (the founder's go
   of 2026-12-18 covers it), ledger entry, delete the draft, re-point the pin test and the rehearsal; close OI-701 in that commit
   with the stated limit (the asset's remaining 630 vegan tags were not checked row by row).

### Stated

- No Edge Function changes, so no deploy: `suggestMeal` reads the cloud table and follows the apply at once.
- [r2] Order: the CLOUD moves first for the Android app (the apply follows the merge), which changes only when a build carrying
  food library v13 is installed (the next APK, which the founder starts). [B-pass] The web app changes at its next deploy, which
  may come before the apply; then the web app hides the eight while the coach still offers them until the apply. From the apply until then the coach no
  longer offers the eight to a vegan, but the app's food search and the Diet chart's Search any food still do (days or weeks,
  not hours). The parity fixture is written from the asset and no CI job compares it with live data, so nothing reddens in
  that window.
- [r2] A diet plan a vegan already generated holds food ids, not tags: a stored plan that includes one of the eight keeps it
  until it is regenerated. None of the eight is in `kDietPlanCatalog` or a swap list, so the curated generator never offered
  them; only the legacy path or a hand search could have put one there. Saved meals and `user_custom_foods` carry no
  `is_vegan`, so no tag copy escapes.
- `is_veg` stays true, so a vegetarian is still offered fish-sauce curries and anchovy sauce; not asked, not changed.

### Mutants

Seed version left at 12 (the v12 -> v13 case red); one id, the guard, the lock timeout and a second column in the draft (pin test
red); the guard in the rehearsal (3 FAIL lines).

