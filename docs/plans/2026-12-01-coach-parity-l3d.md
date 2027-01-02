# Coach/app one rule, Landing 3d: what the server tells the coach matches what the app sends (OI-538)

Status: DRAFT v11 (2026-12-01). Round 10 (`review10_report.md`, 3d-v only): 3d-v CONVERGED, no P0/P1; its four P2s and the P3s are folded [R10-..] (plan text and pin lists, no design change). (v10 was for round 10.) Round 9 (`review9_report.md`): 3d-iii CONVERGED once its two statement P2s are folded (done, [R9-..]); 3d-v had two P1s and five P2s, folded [R9-..]. (v9 was for round 9.) Round 8 (`review8_report.md`) found a NEW P1 in the chat-suffix part of 3d-iii, so by CLAUDE.md 4.12.1 3d-iii is SPLIT [R8-split]: **3d-iii** keeps the server texts (D1-D3); the chat-suffix wiring (D4) is its own piece **3d-v**, built after 3d-iii. 3d-ii CONVERGED at rounds 7 and 8 (built). (v8 was for round 8.) Round 7 (`review7_report.md`): 3d-ii CONVERGED (its P2s folded below as [R7-..]); 3d-iii no P0/P1, P2s folded. (v7 was for round 7.) 3d-iv CONVERGED at round 6 (P3s folded below) and is built from this text. Round 6 folds are marked [R6-..] (`review6_report.md`). (v6 was for round 6: 3d-ii, 3d-iii, 3d-iv.) 3d-i CONVERGED (rounds 3 and 4), BUILT, B-passed, PR 378. Round 4 folds are marked [R4-..], round 5 folds [R5-..] (`review5_report.md`). Round 5 found no P0/P1; D5 (the null rule) is split out of 3d-iii as its own piece **3d-iv** (not text, no 3d-ii dependency, its own P2s) [R5-P3]. Round 1 (v1) and round 2 (v2) each found P0/P1 issues, so by
CLAUDE.md 4.12.1 the unit is SPLIT into three pieces, built and merged in order, each with its own record:
- **3d-i Dates** (server only, smallest; its design was verified by both rounds).
- **3d-ii The app accepts exercise names** (client only).
- **3d-iii The server texts** (server only; needs 3d-ii merged first).
Folds are marked [R1-n] / [R2-n] / [R3-..] (`review1_findings.md`, `review2_findings.md`, `review3_findings.md`). Measured on 97a6fa2a; branches start
from main after 3b and 3c merge, so every line number is re-measured at build.

Out of scope for all three: the rank text and every rank number (Landing 4, rulings (e), (f)); cron jobs that read the
STORED daily snapshot (`snapshot_json.*` in `protein-gap-alert`, `rolling-context`, `future-prediction`,
`daily-snapshot`: Landing 4); OI-403.

---

## 3d-i Dates

**Defect.** Nine tool date fields check the shape only (`/^\d{4}-\d{2}-\d{2}$/`), so `2026-02-30` passes and the client
drops or mis-reads it: `progress/getPRTimeline.ts` `from`, `to`; `nutrition/getNutritionHistory.ts` `date_from`,
`date_to`; `workout/shortenWorkout.ts` `date`; `workout/rescheduleWeek.ts` `weekStart`; `generateHotelWorkout.ts`
`startDate`; `plan/switchGoal.ts` `startDate`; `plan/regeneratePlanBlock.ts` `startDate` [R2 verified the list and the
paths]. `logMealByText`, `scheduleTemplate`, `swapWorkoutDays` already refine.

**Fix.** Each becomes `z.string().regex(ISO_DATE, <its existing message, else "must be YYYY-MM-DD">).refine(isRealCalendarDate,
{message: REAL_DATE_MESSAGE})` with the `.refine` BEFORE `.optional()` and `.describe(...)` [R1-8] (a refine after
`.optional()` runs on `undefined` and refuses every omitted date). Zod 3 runs a refinement on a value that already
failed the regex (a dirty, non-fatal issue), so a malformed string gets TWO issues; the `invalid_args` text the model
sees (the first three `{path, message}` issues, `tool-loop.ts:533-541`) is pinned for a malformed date, an impossible
date and both range fields bad at once (four issues, three kept, order pinned) [R2-P3, R3-P3]. A bare `.regex()` would
say only "Invalid", hence the message. No switch (a real-day check cannot do harm).

**Tests (Deno).** Per field: `2026-02-30` and `2026-13-01` refused with the pinned text, a real day accepted, an
optional field omitted accepted; `getNutritionHistory` keeps its own regex message as the first issue. Declarations:
`toolToFunctionDeclaration` output of the nine tools byte-identical to a golden captured from main BEFORE the edit
(`_shared/testdata/tool_declarations_pre_3d_i.json`): `zodToGemini.ts:44-52` unwraps `ZodEffects` and keeps the
description, and `ZodEffects` is not `ZodOptional`, so `required` is unchanged [R2 verified]. Mutants: refine after
`.optional()` (the omitted-date case red), refine dropped (impossible date accepted, red), message changed (red).

**Records.** Diagnose doc, closure, plan-review record, SoT note on `_shared/tools/iso_date.ts`. Deploy: `ai-proxy`
only (the only importer of the tools, `runToolLoop` at `ai-proxy/index.ts:1267`).

---

## 3d-ii The app accepts exercise names

**Defect.** [R1-4, R2-P2] The coach has no library ids (no snapshot key carries one), so the model sends names.
- `swapExercise`'s replacement goes through `SwapService.targetRow` (`swap_service.dart:143-151`): library row by
  KEY, else `ownCustomRow` (id, key, or the EXACT case-sensitive name, `:124-138`), else the community row by key. A
  LIBRARY exercise named by name is not found; "bench press" does not find the user's custom "Bench Press" [R3-P2].
- `createCustomTemplate` stores `exerciseId` raw as `exercise_id` (`workout_repository.dart` `plannedTemplateRows`); a
  name sent as the id is a wrong id (Train's media lookup keys on the id). The OI-358 duplicate check runs on the typed
  `exerciseName` (`:1768-1791`), so two aliases of one exercise pass it. Its only production caller is
  `tool_dispatcher.dart:1700` (the Template Builder saves through `TemplatesNotifier.saveTemplate`) [R3 verified].
- Already fine: `logSet` (name fallback; `exercise_id` null; history by name) and `swapExercise`'s CURRENT exercise
  for an EXACT-case name (`tool_dispatcher.dart:343-345`, `swap_service.dart:700-701` compare `exercise_name ==`); a
  re-cased name gives the "no longer in today's workout" failure, accepted because the texts say to copy names exactly
  [R4-P3].

**One lookup.** `SwapService.resolveCoachExercise(hive, idOrName)`. The three existing steps run first and unchanged,
so every id any caller passes today resolves exactly as before (strictly additive) [R2-P2, R3 verified]; the new NAME
steps follow, in the app's own same-name order (`PickerRows.arrange`, `picker_rows.dart:49-90`: own, built-in,
community), every name compared through `exerciseDuplicateKey` (`lib/core/utils/exercise_name_identity.dart:22`, as
`isNameTaken`) [R3-P2]:
1. a library row by KEY; 2. `ownCustomRow` (unchanged; `InjurySwapPlanner` also uses it, `injury_swap_planner.dart:286`);
3. the community row by key;
4. NEW: the user's own custom by name: a pass over the custom box with `getCustomExercises`' row filter
   (`type == 'exercise'` OR a `custom_exercise_` key, `exercise_repository.dart:474-496`: the rows the picker and the
   snapshot show) comparing `exerciseDuplicateKey(name)`; a hit gets `ownCustomRow`'s `id = key` fix-up when its `id`
   is empty, or the write would fall back to `?? toExerciseId` (`swap_service.dart:771-772`) and store the typed NAME
   [R6-P3]. The row filter is ONE shared static (`ExerciseRepository.isCustomExerciseRow(key, row)`), extracted from
   `getCustomExercises` and used by both, not a copy [R7-P3]; the fix-up covers an `id` that is null OR `''` (as
   `ownCustomRow` does; `getCustomExercises` keeps its null-only fix-up), both tested [R7-P3];
5. NEW: a library row by name, then by alias: `firstExactNameWhere(box, name, test)` (new, a static over the box the
   lookup is given, `hive.exerciseBox`, so `resolveCoachExercise(hive, ...)` has one box owner [R5-P3]). TWO passes,
   exact name first and alias second, as `getByExactName` orders them (an earlier row's alias never beats a later row's
   name; the shipped library has no collision, 872 rows, measured R5) [R5-P3]. It walks every row
   (a community row and a bundled row can share a name, c3e9a4) and compares `exerciseDuplicateKey` of the name and of
   EACH alias, as `search()` does (`exercise_repository.dart:122-134`) and `PickerRows._nameKey` (`picker_rows.dart:207`),
   NOT the `trim().toLowerCase()` of `hasExactNameWhere` / `getByExactName` (`:50-90`), which stay as they are (their
   readers see the resolved canonical name that `createTemplate` now stores) [R4-P2];
6. NEW: the FIRST community row of that name, then of that alias (TWO passes, as step 5 [R7-P3]; community rows; `PickerRows` picks a group's
   capability-matching community row, a negligible difference, stated) [R4-P3].
**Guards [R6-P2, R6-P3, R7-P2].** An input whose `exerciseDuplicateKey` is `''` (empty or whitespace only) returns
null at the TOP of `resolveCoachExercise`, before step 1. Today `targetRow(hive, '')` is NOT always null:
`ownCustomRow` reads a missing `id` as `''` and compares `id == idOrName` (`swap_service.dart:130-132`), so an id-less
custom (every restored one, `exercise_repository.dart:487-489`) matches `''` [R7-P2, verified]. The guard closes that
for all three callers (a stated change: an empty target was a wrong hit and is now `exercise_not_found`;
`PickerRows._nameKey` returns null for an empty key too, `picker_rows.dart:207`). (v7's "a row name or alias whose key
is empty never matches" is dropped: a non-empty typed key never equals `''`, so no mutant could see it [R7-P2].)
Steps 5 and 6 use the box KEY as the id of a row with no `id` (every shipped and restored row has one; insurance,
tested with a fixture row without `id` [R7-P3]).
**Cost [R7-P3].** `exerciseDuplicateKey` runs two regexes per string over an 872-row walk; `createTemplate` resolves up
to 105 exercises. The name keys of the box rows are computed ONCE per `createTemplate` call (a `Map<boxKey,
List<String>>` of name then alias keys, passed to the walks); the walks still iterate the box in its order and take
the first hit, they only read the cached keys (no index, no change of order); `swapExercise` builds it for its one
call. Test: the cached and uncached walks agree over the whole lookup table.
A library row found by ALIAS (step 5) beats a community row found by NAME (step 6), stated.
**One string or two.** `swapExercise` sends one string: all six steps on it. `createTemplate` has two
(`exerciseId`, `exerciseName`): steps 1-3 on `exerciseId`, then steps 4-6 on `exerciseName`, then steps 4-6 on
`exerciseId`, so `{exerciseId: "Squat", exerciseName: "Goblet Squat"}` resolves to Goblet Squat when "Squat" is a
LIBRARY name: the typed name wins over a library name put in the id field, and a real id always wins [R4-P2]. Stated
exception [R5-P2]: step 2 is `ownCustomRow`, which also matches a custom's EXACT-case name, so a user custom named
exactly "Squat" wins as an id hit (as it does for every `targetRow` caller today); kept, because step 2 stays the
shared `ownCustomRow` (no second copy of the own-custom rule), and pinned by a test.
`targetRow` becomes this lookup. Its three callers: the write (`swap_service.dart:712`, stores the resolved row's
`id`), `tool_confirm_card.dart:317`, `swap_exercise_diff.dart:28`. The two cards fall back to the typed name today;
when the lookup returns null they now say so, so the user sees the refusal before APPLY [R3-P3, R4-P3]:
`ToolConfirmCard`'s one-line summary (`tool_confirm_card.dart:314-322`, `'$fromName -> $toName'`) becomes
`'$fromName -> <typed> (not in your exercise library)'`; `SwapExerciseDiff` (`swap_exercise_diff.dart:28-31`) shows the
target line "Not in your exercise library: <typed>". On the `to` side both cards show the refusal WHENEVER the lookup
is null; `_resolveExerciseName(toId)` is no longer consulted there (it also reads `customBox.get(id)` and inner ids,
`:404-413`, so a card could name a target the write refuses) [R6-P3]. Pinned in
`test/ai_coach/coach_swap_card_target_name_test.dart` (which does not pin the fallback today), with a fixture: a custom
stored under a key WITHOUT the `custom_exercise_` prefix and no matching name -> the refusal line.

**createTemplate.** For each exercise it resolves `exerciseId` first, then `exerciseName`; a miss on both refuses the
whole call with `CreateTemplateException('unknown_exercise', '"<exerciseName>" is not in your exercise library. Create
it first, then ask again.')` BEFORE anything is written [R3-P2]. A hit stores `exercise_id` AND `exercise_name` from
the resolved row (the user's custom keeps its own id and name). The OI-358 duplicate check runs on the RESOLVED names
and its message names the resolved name. `plannedTemplateRows` stays pure: `createTemplate` resolves and passes the
resolved days in [R2-P2]. **Skip rule, kept as today [R5-P2]:** a row is skipped when EITHER string is empty
(`workout_repository.dart:1651-1657`; `exercise_name_unique_in_day_behavioral_test.dart:769-777` pins it and stays
unedited; the tool schema requires both strings, `.min(1)`). The OI-358 duplicate check, which today re-implements
the skip over the raw `days` (`:1767-1791`), walks the SAME resolved `days` list the write walks (one list), keeping
`templateDayName(days, i)` indexed on `days`, not on the planned rows, so the day name in `duplicate_exercise` does
not shift after a skipped day [R5-P3].
Behaviour change, stated: a name that resolves to nothing now refuses (it used to be saved under a wrong id); a "create
a custom exercise, then a template with it" chain refuses until the first card is applied, and the refusal names the
exercise; the template card (`CustomTemplateDiff`, pure) shows the TYPED names while the write stores the resolved
ones (accepted: a preview lookup would go stale in that chain) [R5-P3]. `CustomTemplateDiff` stays pure (no Hive, `custom_template_diff.dart:10-14`); its refusal is the APPLY-time
message (a preview-time lookup would go stale in that chain) [R2-P2].

**Existing tests whose fixtures use ids not in Hive** (they would go red under the refusal; each FIXTURE gets real
`exerciseBox` / `customBox` rows seeded before the call; the ASSERTIONS stay unedited, never loosened) [R3-P2, R6-P2]:
`test/contracts/coach_template_one_rule_behavioral_test.dart` (`'E_$name'`, `'E1'`, `'E2'`),
`test/contracts/workout_templates_writer_to_reader_test.dart`,
`test/contracts/exercise_name_unique_in_day_behavioral_test.dart`,
`test/contracts/coach_recent_actions_writer_to_reader_test.dart`, `test/train/templates_order_test.dart`; the build
re-greps `test/` for `createTemplate(`, `create_custom_template`, `_executeCreateCustomTemplate` and
`plannedTemplateRows` (`test/ai_coach/coach_unique_exercise_names_test.dart:141` reaches it through the dispatcher and is
already seeded) [R5-P2]. In `exercise_name_unique_in_day_behavioral_test.dart` the `E1`-`E4` ids are seeded, and `E3` /
`E4` with the lower-case name `row`, because its message check (`:749-757`) is `contains('row')` [R6-P2]. Three more
hits (`goal_target_weight_two_doors_behavioral_test.dart`, `oi189_plan_end_bound_behavioral_test.dart`,
`tool_dispatcher_telemetry_gaps_test.dart`) only slice the dispatcher's source: they need no seed, and
`_executeCreateCustomTemplate` stays unedited [R6-P2].

**Tests (Dart, real Hive).** `resolveCoachExercise`: a table of every id form the three callers use today (unchanged);
each name step; own custom found by a different case and by a curly apostrophe; a LIBRARY row and a COMMUNITY row each
found by a curly-apostrophe name and by a curly-apostrophe alias (steps 5 and 6) [R4-P2]; a custom with a library's name
(own wins); a community row sharing a bundled name and listed FIRST in the box (bundled found); an alias; a
community-only name (found); unknown -> null. `swapExercise` onto a library NAME swaps, stores the library id, and both cards name it;
an unknown name shows the "Not in your exercise library" line. Empty-key cases at EVERY step, the guard dropped
reddening each [R7-P2]: an id-less custom (`targetRow(hive, '')` hits it today), whitespace only, an empty typed name
with a nameless library row; a NAME-vs-ID collision fixture (library key `L1` and a custom NAMED `L1`: step 1
returns the library row; the mutant "name steps before the existing steps" returns the custom) [R7-P2]. `createTemplate`: a library name stores the library id
and name; `exerciseId` wrong but `exerciseName` right resolves; `exerciseId` = ANOTHER exercise's name with
`exerciseName` right resolves to `exerciseName`'s row [R4-P2]; a user custom named exactly like the `exerciseId`
string wins (the stated step-2 exception) [R5-P2]; a row with an empty string is skipped and the duplicate check skips
it too, the skipped day placed BEFORE the duplicate day so the day name in the refusal is the duplicate day's [R5-P3,
R6]; one typed name on two exercises with DIFFERENT real ids (different resolved names) does NOT refuse (the mirror of
the two-aliases case) [R6-P3]; an empty typed name and a nameless library row -> unresolved [R6-P2]; a custom row with an
empty `id` -> the key is stored [R6-P3]; a community row named X and a library row with alias X -> the library row
[R6-P3]; an earlier library row whose ALIAS equals a later row's
NAME does not win (fixture rows) [R5-P3]; two aliases in one day refused as duplicates naming the resolved name; an
unknown name refuses and writes nothing; an id still works. Mutants: name steps before the existing
steps (the unchanged-id table red), `getByExactName` instead of the library-filtered walk (red), `trim().toLowerCase()`
instead of `exerciseDuplicateKey` in `firstExactNameWhere` (the curly library / community tests red) and in the own
pass (red), aliases compared without the key (red), `ownCustomRow` for the name pass (case test red), the duplicate
check on typed names (red), the duplicate check over the raw days instead of the resolved list (red), one walk for
name and alias (the alias-before-name fixture red), the singleton repository box instead of the injected one (red with
a second box: observable ONLY on the static `firstExactNameWhere(box, ...)`, tested against a second real Hive box;
`HiveService` has a private constructor and no test double exists, so the claim is not made for
`resolveCoachExercise`) [R6-P2], the empty-key guard dropped (red), the `id = key` fix-up dropped (red), the refusal
after the
first write (red), `exerciseName` tried before the id steps (red with a right-id, wrong-name fixture), the name steps
on `exerciseId` before `exerciseName` (red with the id-is-another-name fixture) [R4-P2].

**Records.** SoT (the swap target concept gains the lookup; `createTemplate`'s row), train + ai_coach CLAUDE.md,
diagnose doc, closure, record. Client only: no deploy; reaches users with the next APK.

---

## 3d-iii The server texts

Branch from main after 3d-ii merges.

### Defects (complete list for this piece; each re-measured at build) [R3: complete for the input set]
D1 **Snapshot fields the app does not send** [R1-1, R1-3, R2-P2, R3-P1]:
- exercise ids: `workout/logSet.ts:6`, `workout/swapExercise.ts:6,9,25`, `plan/createCustomTemplate.ts:6,88` (`88` names
  `snapshot.today_workout.exercises[].exercise_id`), `workout/createCustomExercise.ts:61` [R4-P3] ("their snapshot's
  exercise list": there is none); `plan/createCustomTemplate.ts:9` `exerciseName` "must match the exerciseId's actual
  name" (becomes "the exercise's exact name") [R4-P3] (the suffix's `captain_manual.ts:577` is 3d-v's [R9-P2]). Also the SOURCE they name is wrong: `today_workout.exercises[]` lists
  only exercises ALREADY LOGGED today (`ai_snapshot_builder.dart:1127-1172`, built from `exercise_log_index_<date>`); the
  PLANNED exercises are `current_plan_summary.weekly_sessions[].exercises[]`, today's being the entry whose `dates`
  include today [R3-P1];
- `nutrition/suggestMeal.ts:8` `today_nutrition.remaining_calories`;
- `progress/getExerciseHistory.ts:10,89`, `progress/getPRTimeline.ts:112`: "`personal_records` keys" (a List since 3b);
  `getExerciseHistory.ts:10,89` also point at `today_workout.exercises[].name` (logged so far only): the new text names
  `weekly_sessions[].exercises[].name` for planned exercises, as the manual's exercise-name rule [R8-P3]; two of these
  are handler RESULT notes, not declaration text (`getPRTimeline.ts:112`, `getExerciseHistory.ts:89`): they are edited
  ON-only, the text switch does not cover them, and OFF byte-identity is claimed for the manual, the anti-fabrication
  text and the declarations only [R9-P2];
- `captain_manual.ts:124` `snapshot.usage`;
- `captain_manual.ts:282`, `:482` (`FOOD_TYPE_MANUAL_RULES_NEW[0]`), `:486` (`_LEGACY[0]`):
  `nutrition_trend_7d.protein_avg` (a list of days);
- `captain_manual.ts:418` "infer from the current snapshot (cadence, weight_trend, ...)": `weight_trend` exists only
  after `enrichContextForQuery` saw a historical weight question (`ai_snapshot_builder.dart:434-545`); `latest_weight`
  is always sent [R3-P2];
- `captain_manual.ts:462-470` and `nutrition/getNutritionHistory.ts` description and its `selectionHints` copy (measured
  `:111` and `:113` at 97a6fa2a [R4-P3]; one string after `toolToFunctionDeclaration`, so the two table entries use
  DISTINCT `old` anchors):
  `calories_consumed_today`, `protein_today`, `carbs_today`, `fat_today` (the app sends `today_nutrition.calories_logged /
  protein_g / carbs_g / fat_g`) [R3-P3];
- `ai-proxy/index.ts:1210` anti-fabrication rule: `"recent_logs"` (not built; every chat turn) [R2-P2]; the same
  wrong claim in `lib/features/ai_coach/CLAUDE.md` (`ai_snapshot_building` row) and the code comment
  `workout_write_service.dart:1063` is corrected in the same commit.
D2 **Facts the app does not state:** ₹349 / ₹2,999 for every build (`:111`, `:130`); "Make the call when you're ready.
I'm not selling." (`:126` [R7-P3]) in a build that sells nothing [R2-P3]; "Voice notes to coach" as a PRO unlock (`:119`).
D3 **Silent on 3a-3b keys:** `targets_are_default`; `today_workout.name` / `yesterday_workout.name` /
`today_workout_name` (titles; null for a moved or dropped day, `:1168-1171`) vs `type` (any stored type; a rest day is
`rest`, `REST` in `week_lookahead` for a day with no row); `progress.week_label`; `personal_records[]`;
`this_week_workouts`; `streak_freezes_available` / `_max`; `saved_templates[].days_count`; `today_workout.exercises[]`
= logged so far vs `weekly_sessions` = planned [R3-P1].
D4 (moved to piece 3d-v [R8-split]) **The chat suffix never reaches the model** [R2-P1, verified twice]. `captainPrompt("chat")` (b601ad7a, founder
observation 1, 2026-09-18; spec `docs/superpowers/specs/2026-09-18-ai-coach-ux-tool-integrity-design.md`) assumed
ai-proxy builds its prompt with `captainPrompt`; it never did (`ai-proxy/index.ts:1106` and `weekly-report/index.ts:473`
call `captainManual()`; no production caller). Recurrence: the "write target with no reader" class
(`feedback_verify_plan_write_target_has_a_reader.md`, "claimed fixed, not landed").

D5 moved to piece 3d-iv (below) [R5-P3]; every "OFF = byte-identical" claim in this piece is about TEXTS only.

### Design
**Texts.** The NEW text is the source (the constants and tool files are edited) and the switch maps it back to the old
bytes, so the tests that compare `captainManual()` with `CAPTAIN_MANUAL` (`captain_manual_food_type_test.ts:38-41,70`,
`captain_manual_diet_supplements_test.ts:49,87,124`, `captain_manual_diet_strategy_test.ts:32-38,86`) hold under ON
unedited; `captain_manual_chat_test.ts:29-33` pins the SUFFIX line "Resolve names to IDs yourself", which is 3d-v's:
3d-iii leaves the suffix and that test as they are, and the old suffix literal stays in the forcing test's input set
until 3d-v replaces it [R9-P2]. `FOOD_TYPE_MANUAL_RULES_NEW[0]` and the manual's own copy (`:282`) are edited identically, pinned by a test
[R3-P2]; `_LEGACY[0]` (`:486`) gets the same protein edit under ON.
- Exercise names: "Use exercise names exactly as the snapshot shows them: PLANNED exercises are in
  `current_plan_summary.weekly_sessions[].exercises[].name` (today's session is the entry whose `dates` include today);
  `today_workout.exercises[]` lists only what is already logged today; a custom exercise is `custom_exercises[].name`
  (or its `id`); a library exercise the user names may be passed by name." The id field texts say "the exercise's exact
  name, or a custom exercise's id". The rule lives in the manual (WHAT THE APP SENDS) and the tool texts (3d-v makes
  the suffix repeat it) [R9-P2].
- suggestMeal: "the budget is `daily_targets.calories` minus `today_nutrition.calories_logged`; when
  `targets_are_default` is true there is no target: ask, or use the user's own number".
- `personal_records[]` entry's `exercise`; `usage` -> "judged from what their snapshot shows they log"; `protein_avg`
  (three copies) -> "the average of `nutrition_trend_7d[].protein_g` over the days with food logged (an unlogged day is
  0, and today is partial) vs `daily_targets.protein`; when `targets_are_default` is true there is no target: say so"
  [R6-P3]; `:418` -> "(cadence,
  latest_weight, today_workout, nutrition_trend_7d, and weight_trend when present)"; today's nutrition ->
  `today_nutrition.*` and `meals_today`; `recent_logs` -> "`today_workout`, `yesterday_workout`".
- Price (SECTION 3): `razorpay` -> `subscription.list_price_inr.monthly` / `.yearly`; `play_billing` -> "the price on the
  upgrade screen", never a figure; `none`, or no `purchase_mode` in your data (weekly-report has no snapshot) -> no
  price, no "buy" / "upgrade" instruction, and not the "Make the call when you're ready" line; you may say what PRO
  adds, as the app's own free-limit copy does (`coach_replies.dart:63-71`). Voice removed from the PRO list.
- WHAT THE APP SENDS (one passage, end of SECTION 5): the D3 keys.
**Chat suffix (D4): piece 3d-v** [R8-split]. Everything about wiring `captainPrompt("chat")`'s suffix, the
`createCustomTemplate` description that must agree with it, and the photo-reply length is in 3d-v. 3d-iii changes no
suffix sentence and adds no switch for it. 3d-iii and 3d-v both edit `createCustomTemplate.ts`, with disjoint anchors
(3d-iii: the exercise id/name field texts; 3d-v: the description's ask sentences) [R10-seam].
**A seam for the anti-fabrication text [R6-P1, R8-split].** `ai-proxy/index.ts` has no handler seam
(`serve(async (req) => ...)` at `:308`; `completion_tile_routing_test.ts:126` says so) and the anti-fabrication string
(`:1204-1215`) is a handler local. Commit 1 of this piece is a PURE MOVE: new `_shared/ai_proxy_prompt_parts.ts` with
`antiFabricationRule()` (today's literal; it interpolates nothing; commit 2 adds the switch argument), ai-proxy calling it
once. (The manual part, `promptParts[0] = captainManual()` at `:1106`, needs no seam here: its text is tested through
`captainManual()`; `chatPromptHead` belongs to 3d-v.) Source pins repointed in commit 1:
`test/contracts/ai_proxy_day_injection_test.dart:28-36` ("Do NOT invent statistics") reads the new file, plus a pin that
ai-proxy calls `antiFabricationRule(` once; R7/R8 verified these are NOT hit: `completion_tile_routing_test.ts:135`,
`write_claim_prompt_test.ts:443-455`, `chat_dedup_test.ts`, `prompt_sites_sanitized.test.ts`,
`coach_write_claim_wiring_test.dart:42-45` (the `promptParts` line is unchanged in 3d-iii). The `ai-proxy/index.ts` line
ranges in `docs/sot_registry.yaml` (15 entries) are recomputed from their anchors in the same commit [R7-P3].
**Golden provenance [R7-P2].** The OFF goldens come from the BASE commit's source: the golden script runs
`git show <base>:supabase/functions/ai-proxy/index.ts` and slices the anti-fabrication literal byte for byte (no `${}`,
starts and ends with `\n`, LF file; R8 verified), and calls `captainManual()` (not moved) at the base. Commit 1 proves the
move: `antiFabricationRule()` equals that golden byte for byte (a test, not only the word-diff). Commit 2 makes the text
edits behind the switch.
**Where the OLD text lives [R8-P2].** Every OFF string (each manual pair's `old`, each tool-table entry's `old`, the
OFF anti-fabrication literal) lives in ONE module, `_shared/parity_text_legacy.ts`, which is NOT in the forcing test's
input set; a test asserts its only importers are `captain_manual.ts`, `ai_proxy_prompt_parts.ts` and the parity
declarations module (3d-v adds its own importers to that list in its own commit) [R10-seam]. So the forcing test reads only ON text, and its mutants target ON strings ("`recent_logs` put back
into the ON anti-fabrication text in `ai_proxy_prompt_parts.ts`").
**Switch read sites [R8-P3].** The ONE reader of the env var is `isParityTextRulesDisabled()`, exported from
`_shared/parity_text_legacy.ts` (3d-v's suffix builder uses it too) [R9-P3]; ai-proxy reads it once per request next to the existing
reads (`recentActionsOff`, `ai-proxy/index.ts:855`), logs `parity_text_rules=`, and passes it to `antiFabricationRule`
and `runToolLoop`. `ToolLoopOptions.parityTextRules` DEFAULTS to `true` (ON: the edited tool texts, no rewrite), so every
existing `runToolLoop` test sees the shipped text; OFF is reached only with an explicit `false` [R8-P2].
**3d-i's declarations golden [R8-P2].** `date_fields_real_day_test.ts` compares `toolToFunctionDeclaration` of nine tools
with `_shared/testdata/tool_declarations_pre_3d_i.json`; every one of the nine tools whose declaration text 3d-iii edits
(`getNutritionHistory` at least; the list measured at build) is affected, so that comparison is repointed [R9-P3] to `applyParityDeclarations(decls, false)` (OFF must still equal the golden byte for byte), and a second
assertion that ON differs only in description strings (structure equal).
**Text switch.** `DISABLE_COACH_PARITY_TEXT_RULES` (exactly `"true"`):
- manual: read inside `captainManual()` per call, composed after the three existing switches (as `:494`, `:537`,
  `:541`). `PARITY_MANUAL_PAIRS` lists `{new, old}` per edit, with the variant it applies to (the food-type OFF variant
  holds `_LEGACY[0]`, not `NEW[0]`); OFF replaces EVERY occurrence (split / join, never a first-only `.replace`) and
  asserts each pair's `new` present only in the variant being served [R3-P2]. Two more rules [R4-P2]:
  `CAPTAIN_MANUAL_LEGACY_FOOD` is built at module load by a FIRST-match `.replace(NEW[0], LEGACY[0])`
  (`captain_manual.ts:489-491`) on the edited manual, so a test asserts the legacy variant CONTAINS the edited
  `LEGACY[0]` text and NOT `NEW[0]` (an edit to one copy only would make the replace a silent no-op); the pairs are
  applied AFTER the three switches' `.replace(DIET_STRATEGY_MANUAL_PASSAGE, "")` / supplements removals, and a test
  asserts no pair's `new` lies inside either removed passage. A pure addition (the price rule, WHAT THE APP SENDS) is a
  pair whose `old` is `""` and whose `new` carries its own delimiting newlines; OFF splits on `new` (never empty,
  asserted, and present exactly once per served variant), so `$` in the text is inert; the 8-combination golden
  proves the bytes [R5-P3];
- `ai-proxy/index.ts` anti-fabrication string: the same flag, read once per request;
- tool texts [R2-P1, R3-P2]: `applyParityDeclarations(decls, on)` acts on the OUTPUT of `toolToFunctionDeclaration`
  (`{name, description (the hint appended after "\n\nWHEN TO USE: "), parameters: {properties, required}}`,
  `zodToGemini.ts:113-135`). Table entries are `{tool, path, old, new}`; `path` is `description` or a dotted property
  path with an implicit `items` hop for arrays (`days.exercises.exerciseId` = `parameters.properties.days.items.
  properties.exercises.items.properties.exerciseId.description`). A test asserts every entry matches exactly once under
  ON and OFF. Called in `runToolLoop` after `.map(toolToFunctionDeclaration)` with `ToolLoopOptions.parityTextRules`
  (read once per request in ai-proxy, logged `parity_text_rules=`). No entry names `logMealByText` or
  `scheduleTemplate` (the two `applyWriteClaimDescriptions` rewrites, before the map); asserted.
**Goldens** (captured from main BEFORE the first edit by a Deno script that sets the env and writes JSON; one full text
plus SHA-256 per variant): `captainManual()` under the 8 combinations of the three existing switches; the ai-proxy
system prompt's first part (manual) and the anti-fabrication string; `allTools(isPro, caps)` declarations for isPro
true/false and capabilities all/none, after `applyWriteClaimDescriptions` in both of its states. OFF: every variant
byte-identical. ON: declarations STRUCTURALLY identical (types, enums, required, nullable, property names).

### Forcing test `test/contracts/server_text_snapshot_paths_test.dart` [R1-2, R1-7, R2-P2, R3-P2]
Input set (stated): the string literals of `_shared/captain_manual.ts`, `_shared/completion_tile_routing.ts`,
`_shared/write_claim_prompt.ts`, `_shared/day_swap_routing.ts`, `_shared/ai_proxy_prompt_parts.ts` (the moved
anti-fabrication literal) [R7-P2], `_shared/tools/**` (tests excluded), and the template
literals that build the system prompt in `ai-proxy/index.ts`, `ai-media-proxy/index.ts`, `weekly-report/index.ts`. A small
TS string lexer (backtick templates with `${...}`, escaped backticks, quotes, comments skipped) has its own unit and
mutation tests.
- (a) `snapshot.<path>`; (b) bare paths from a top-level key: each segment resolves in the built snapshot; a `[]`
  segment needs a seeded element holding the key, or the key declared in a named source file (`'<key>':` literal) for
  an optional field such as `top_set_weight_kg`;
- (c) snake_case words (179 [R2 measured]): a key at any depth of the built snapshot, or an entry of
  `_shared/testdata/server_text_words.json` with a category; `tool_field` (an object key or schema field in that tool's
  code, string literals STRIPPED before the check) and `db` (in a `.from/.select/.eq("...")` argument) verified
  mechanically; other categories need a reason. A real key at the wrong depth is caught by (a) / (b) only, stated.
**The built snapshot** = `buildAiContext()` PLUS `enrichContextForQuery(String message, Map context)` (message FIRST;
it mutates `context` in place and re-trims to 9,500, `ai_snapshot_builder.dart:434`, `:559-560`) called ONCE PER BRANCH
on a FRESH copy of the base map, reading the RETURNED map. The coverage list is DERIVED from the source: every
`context['<key>'] =` literal in that method (measured R5/R6: `exercise_history`, `nutrition_trend` from two branches,
`weight_trend`, `step_history_7d`, `sleep_7d`, `water_7d`, `workout_adherence`, `seven_day_nutrition`), and the test
asserts the union of returned keys covers every derived literal (a new branch cannot be missed) [R5-P2]. The calls are a
HAND TABLE of {literal -> message + seeded data} [R6-P2]: the historical branches need a historical word; `workout_adherence`
and the second `nutrition_trend` need only a progress phrase ("how am I doing", `:512-526`); `seven_day_nutrition` is
unconditional (`:528-543`); `exercise_history` needs a detected exercise name AND PR history seeded for it; `weight_trend`
and the three 7-day keys need rows. The 9,500 re-trim (`:393-420`) halves or drops non-kept keys, so the assertion
message for a missing key says whether the result was trimmed (fixture too big) or the branch did not run;
each result asserted under 9,500 and the base under 8,500, and the KEY SETS unioned for the path check, so
query-time keys such as `weight_trend` count and no branch's keys are halved by another's (`custom_exercises`,
`saved_templates` and the trend keys are not in `trimKeepKeys`, `:339-364`) [R3-P2, R4-P2]; on real Hive seeded through the app's writers; clock pinned
(`setTestClockTo`); `disable_snapshot_trim` set (it guards only `_proactiveTrimLowSignalSeries`, `:320`) AND the
fixture asserts the built map's JSON is under the 8,500-char budget of `trimSnapshotToBudget` (`:305`, `:393-420`), so
no key is halved or dropped; an over-budget fixture fails naming its size [R3-P2]. Conditional-key flags SET by the
test (lapse gap policy, diet strategy + PRO, diet supplements + PRO + adult + switch, purchase mode razorpay); every
conditional key asserted present in the RETURNED map first. Keys real writers cannot reach in the fixture (seeded where a
writer exists; today's estimate: `hold`, `plan_status`, `active_workout` need workout rows and are seeded;
`coach_notices`, `urine_status`, `committed_at` / `why_now`, `phase_transitions`, `recent_meal_deletes`,
`streak_freezes_refill_date` are listed if no writer can be driven) each carry a reason and a declaration check in a
named file: the builder, or the file that builds the block (`hold.*` comes from
`workout_schedule_read_service.dart:1318-1342`) [R3-P2].
Mutants: an old path back in a tool text; `calories_consumed_today` back; `recent_logs` back in `antiFabricationRule` (`_shared/ai_proxy_prompt_parts.ts`)
[R7-P2]; a planned-
exercise sentence pointing at `today_workout.exercises[]` (caught by the text test, not the path test, stated); a
conditional flag off; an allow-list entry without a reason; a `tool_field` word only inside a string; the lexer
mis-reading `${`.

### Tests (Deno)
Each manual edit ON / OFF (OFF = golden, 8 combinations, food-type OFF variant included); `NEW[0]` equals the manual's
copy; price text per mode, no `₹` figure outside the razorpay rule, no "Make the call" line for `none`; voice line absent
ON; `antiFabricationRule(on)` / `(off)` against the golden (function-level; no test imports ai-proxy); every
`applyParityDeclarations` entry matches once ON and OFF; the 3d-i golden through `applyParityDeclarations(decls, false)`;
`parity_text_legacy.ts`'s importers; goldens; disjointness; ai-proxy wiring pins for the flag (one read, the log, the two
call sites). (The chat suffix tests are 3d-v's.)

### Deploy order [R2-P2, R3-P2, R4-P2]
After 3d-iii merges: `ai-proxy` and `weekly-report` (the manual), plus `ai-media-proxy` only if a file it imports changed
in code, not only in comments (from the merge diff and imports). The new texts point at keys that only builds with 3a / 3b send
(`weekly_sessions[].exercises[].name`, `today_nutrition.calories_logged`, `targets_are_default`,
`subscription.purchase_mode`, `personal_records[]`) and at the name lookup of 3d-ii. On an older build, stated and
ACCEPTED pre-launch (every account is a testing account, CLAUDE.md section 1; the store launch has not happened):
- the price rule reads a missing `purchase_mode` as "no price": the coach names no price on such a build (it named a
  possibly wrong one before);
- texts name keys that build does not send (the D1 class, for that build only);
- a library exercise sent by name still fails a swap, and `createTemplate` saves a name as `exercise_id` MORE OFTEN than
  today (the texts now tell the model to send names).
The web app is built by Vercel from this repo (`vercel.json`): before the deploy, a read-only Vercel deployment list
confirms production web is on a `main` that contains 3a, 3b and 3d-ii; if it is not, the deploy waits for it (no
founder action: Vercel builds on push). The founder's next APK carries all of them; device checks 3-7 run on it.

Also in this piece: the stale comment in `write_claim_prompt.ts` saying `weekly-report` imports it (it does not) is
corrected [R5]; a comment-only change needs no `ai-media-proxy` deploy (it does not use the manual), so the live
`ai-media-proxy` bundle differs from git by that comment until its next deploy, stated [R7-P3].
`custom_exercises` is not in `trimKeepKeys` (`ai_snapshot_builder.dart:338-363`), so on a large snapshot the key the
new text points to can be halved or dropped; the model then sends the user's typed name, which 3d-ii's lookup resolves
(accepted, stated) [R7-P3].

### OI
None new: D4 is fixed in 3d-v.

---

## 3d-v The chat suffix reaches the model (server; split out of 3d-iii in v9)

Branch from main after 3d-iii merges. Defect D4 (above): `captainPrompt("chat")`'s suffix (founder observation 1,
2026-09-18, b601ad7a) never reaches the model; no production code calls `captainPrompt`. Rounds 3-8 reviewed this text as
part of 3d-iii; round 8's P1 is decided below.

**The wiring, each conflict decided now** [R3-P1]. `ai-proxy` appends `captainPrompt("chat")`'s suffix to
`promptParts[0]` (the manual's part, `ai-proxy/index.ts:1106`), so every later block keeps its place [R3 verified],
behind its own switch `DISABLE_COACH_CHAT_SUFFIX` (exactly `"true"`, read once per request, logged `chat_suffix=`; OFF =
byte-identical to today). Its ONE reader is `isChatSuffixDisabled()`, exported from `_shared/parity_text_legacy.ts`
beside `isParityTextRulesDisabled()` [R10-P3]. The suffix's sentences, edited where they conflict (the founder's obs-1 intent kept: short
replies, no checklists, no tool names):
- "Default reply: 100 words or fewer..." KEPT as written ("Default" already allows a longer answer the user asked for,
  such as a plan or a diet explanation).
- "If the user's turn included a photo: 60 words..." REMOVED from `captainPrompt("chat")` ITSELF (its only caller
  becomes ai-proxy's chat channel; photo turns go through ai-media-proxy, which never calls the manual, so the sentence
  could not apply); `captain_manual_chat_test.ts:19-24` ("60 words or fewer") is updated to assert its ABSENCE, and
  the suffix tests assert on the SUFFIX ONLY, `captainPrompt("chat").slice(captainManual().length)` (the manual itself
  carries the exercise-name sentence under ON, so a whole-prompt check is blind) [R6-P2]: `:29-33` asserts the
  suffix's own exercise-name line (worded differently from the manual's, a suffix-only marker), and the third test
  (`:38`) asserts that line is absent from the `morning` suffix slice [R5-P2, R6-P2]; mutants: the line deleted from
  the chat suffix only (red), moved into the morning suffix (red);
  `captainPrompt`'s docstring "chat: no suffix" (`captain_manual.ts:559`) is corrected; no new prompt site is made (the
  one gated site, `:1192`, is already `asAuthoredPrompt(promptParts.join(...))`), and a pin keeps the COUNTS of
  `let systemPrompt` and of `asAuthoredPrompt(` in ai-proxy at their measured values (ai-proxy reassigns
  `systemPrompt` at `:1205` and after; the gate sees declarations only) [R5-P3, R6-P3, R7-P3]; photo replies: below.
- "Required input genuinely missing: ask ONE short question..." becomes "Required input genuinely missing: ask ONE
  short question, never a checklist of demands." (the banned example phrase dropped: see the checklist decision
  below). `createCustomTemplate`'s description changes from "Use AFTER gathering requirements through multi-turn
  dialog. ... ALWAYS ask the user about (a)...(d) BEFORE calling" (the `old` anchor covers both sentences,
  `createCustomTemplate.ts:88`) [R10-P2] to
  "Before calling, confirm the equipment, session length, focus and days per week in ONE short question that states
  what the snapshot shows (for example 'Gym, 4 days a week, about an hour?'); never a list of separate questions", so
  the two agree, the manual's NEVER "ask the user data the app already knows" (`captain_manual.ts:58`) holds (the coach
  proposes, the user confirms), and a default (`cadence.plan_target` is `days_per_week ?? 4`, `profile.equipment_access`
  has a fallback) is never silently taken as the user's choice [R6-P3, R9-P2]. A tool-text pair under the text switch.
- "If the ask needs structured input (a full workout, a swap), ... point them to the Compass tools (/LOG, /SWAP)"
  stays NARROW [R9-P1] and keeps today's condition [R10-P2]: "When the user wants to log a whole workout or swap ONE
  exercise but has not given the details (the sets, or which exercise for which), ask for them in one line or point
  them to /LOG or /SWAP; when the details are given, use the tool. When a block below gives an exact reply line or an
  order, use it as written." (a pasted workout with sets, or "swap X for Y" by name, gets the tool call, never a
  redirect; device checks 3, 5 and 9). (`/SWAP` is "Swap exercise", `compass_tools_sheet.dart:47`, not a day swap; the FREE and OLD_APP day-swap
  blocks, `day_swap_routing.ts`, give their own exact line, which v9's widened "If no tool can do it here" would have
  overridden.) The "exact reply line or an order" clause is general [R10-P2]: the day-swap lines, the completion-tile
  lines (`completion_tile_routing.ts:85-95`, including "Nothing logged yet. Send the sets and I'll queue it.") and the
  write-claim block's "queued lines FIRST" (`write_claim_prompt.ts:229`, which the suffix's "Numbers first",
  `captain_manual.ts:573`, would otherwise contradict) each win in their own case. Test: the assembled prompt for a
  FREE and an OLD_APP caller, and for a caller with the tile capability, contains every one of those exact lines
  (list grepped at build), and the suffix sentence names "swap ONE exercise" and "has not given the details"
  (mutants: v9's widened sentence; today's generic "a swap"; the "has not given the details" condition dropped).
- "NEVER ask the user for exercise IDs..." -> the exercise-name sentence above.
- PLAIN WORDS rules KEPT.
- **Its own decision line [R4-P2].** This is the one change in 3d-iii that is not "make a text true": a reply-length
  and plain-words rule on every chat turn, default ON. The decision is the founder's (observation 1, 2026-09-18, the
  spec above); what was missing is the wiring. It has its OWN switch and is rolled back alone by setting
  `DISABLE_COACH_CHAT_SUFFIX=true` (no redeploy), separate from the text switch; the append is guarded by
  `isChatChannel` as well as sitting after the non-chat early returns (`ai-proxy/index.ts:1017-1022`).
**The seam.** 3d-iii's `_shared/ai_proxy_prompt_parts.ts` gains `chatPromptHead(off) = off ? captainManual() :
captainPrompt("chat")`; ai-proxy builds `promptParts[0]` from it. `promptParts[0]` is built at `ai-proxy/index.ts:1106`,
BEFORE `if (isChatChannel)` (`:1107`; `isChatChannel` is defined at `:1022`), so the channel goes into the argument:
ai-proxy calls exactly `chatPromptHead(chatSuffixOff || !isChatChannel)` (source-pinned, once). Today every non-chat type
returns before `:1106`, so `!isChatChannel` is unreachable and the pin is its only protection, stated [R8-P3].
`chatSuffixOff` is read once per request next to `recentActionsOff` (`:855`) and logged `chat_suffix=` [R8-P3]. Pins
repointed: `test/contracts/coach_write_claim_wiring_test.dart:42-45` (the exact `const promptParts: string[] =
[captainManual(), icbfLogInstructions(ruleOn, { mealItems: mealOn })];` line, now `chatPromptHead(...)`) [R7-P2], and
`captain_manual_food_type_test.ts:75-82` (ai-proxy must call `chatPromptHead(`; `captainManual()` is then called in the
seam file); ai-proxy's `captainManual` import is removed when unused.
**The suffix is built from lines, not edited by split/join [R8-P2].** `captainPrompt("chat")`'s suffix becomes
`chatSuffixLines(parityTextOn).join("")`: ON = the edited list (the photo line absent, the exercise-name, checklist and
Compass lines edited); OFF = today's lines verbatim. A pure removal (the photo line) is then structural, with no
empty-`new` pair. These lines are the suffix's ONLY copy (the manual's own exercise-name rule is worded differently, and
"Compass tools" appears only in the suffix, `captain_manual.ts:580`; R8 verified), so nothing in the manual changes
[R8-P2]. The OFF lines live in `_shared/parity_text_legacy.ts` (outside the forcing test's input set, as every OFF string)
[R9-P2]; the ON/OFF choice reads `isParityTextRulesDisabled()`. Four cells pinned (text switch x suffix switch): (ON, ON) = new manual + new suffix, the suffix pinned as an exact literal in the test [R10-P3]; (ON, OFF) = new manual, no
suffix; (OFF, ON) = today's manual + today's `captainPrompt("chat")` suffix byte for byte (golden
`_shared/testdata/captain_prompt_chat_pre_3d_v.json`, captured at the base WITH the text switch OFF) [R8-P2, R9-P3]; (OFF, OFF) = today's bytes.
**Round 8's P1, decided: the checklist line vs the workout-log rule [R9-P2].** `write_claim_prompt.ts:125` (ai-proxy's
ICBF block, `promptParts[1]`) and `:165` (the media copy) say "If user says they finished a workout WITHOUT exercise
details, ask them to describe exercises, sets, reps, weights." That ask IS the checklist the founder's observation 1
complained about, and today's suffix bans it (`captain_manual.ts:579`) [R10-P3]. Decision: both sides change, under the suffix
switch: the suffix line drops its banned example ("ask ONE short question, never a checklist of demands"), and the two
ICBF sentences become "If user says they finished a workout WITHOUT exercise details, ask in one short question what
they did, or point them to /LOG. No tag yet." (a `.replace` of an exported exact substring, asserted present, as the
write-claim pieces do; `write_claim_prompt.ts` is imported by `ai-media-proxy`, which this piece deploys anyway). The
swap is a NEW builder option `workoutAsk` (`opts`, beside `mealItems`, `write_claim_prompt.ts:44-69`) whose DEFAULT is
the OLD sentence, so `write_claim_prompt_test.ts:97-100,211-220` and the two `icbf_blocks_pre_*.json` goldens stay
green unedited; ai-proxy passes `workoutAsk: !chatSuffixOff` at its `icbfLogInstructions(` call (`:1106`) and
ai-media-proxy at its `mediaIcbfLogInstructions(` call (`:761`). Those call texts are pinned, so both repoints are
listed [R10-P2]: `coach_write_claim_wiring_test.dart:45` (ai-proxy, already repointed for `chatPromptHead`) and `:122`
(ai-media-proxy's call). Switches per sentence [R10-P3]: the suffix LINES follow the text switch
(`isParityTextRulesDisabled()`); whether the suffix is appended, the two ICBF sentences and the media lead follow the
suffix switch. The (text OFF, suffix ON) cell brings back today's contradiction (the new ICBF sentence beside the old
"ALWAYS ask" description); it is an accepted rollback cell, stated, not a target. Where
the suffix's "report the result in one line" meets the write-claim block's result report ("name the days left out",
"give the error", `write_claim_prompt.ts:229`), the write-claim block wins: the suffix sentence says "in one line unless
a block below asks for more" [R9-P3]. Test on the ASSEMBLED chat prompt (`chatPromptHead(false)` +
`icbfLogInstructions(...)` + the routing blocks as ai-proxy orders them): no suffix sentence bans an ask another block
makes, and every ask sentence of `write_claim_prompt.ts`, `day_swap_routing.ts` and `completion_tile_routing.ts`
(grepped at build) is still present (a positive pin) [R9-P3]; mutants: today's checklist line back under ON; the old
ICBF sentence back under ON.
**Photo replies [R8-P2, R9-P1, R9-P2].** The founder's 60-word rule for a photo turn (observation 1) could never apply in
the chat suffix (photo turns go through `ai-media-proxy`, which never calls the manual; verified). It is applied where
photo replies are made, WITHOUT moving the prompt: `ai-media-proxy/index.ts`'s concatenation stays where it is (so
`coach_write_claim_wiring_test.dart:116-126` and `write_claim_prompt_test.ts:457-465`, which find
`mediaIcbfLogInstructions(...) + writeClaimSuffix(...)`, `recentActionsAddendum(`, `hasRecentActions(snapshot_json)` and
`if (snapshot_json) {` by index in that file, keep passing unedited, asserted), and only its FIRST literal, the persona
sentence pair (`:749-752`, "You are ICANBEFITTER PRO AI Coach ... deep, personalised coaching with detailed analysis.
... Be thorough and insightful."), becomes a call `mediaReplyLead(!mediaSuffixOff)` to a new pure helper
`_shared/media_reply_lead.ts`. ON: "You are ICANBEFITTER PRO AI Coach for young professionals in India. Reply in 60
words or fewer, then at most ONE question: lead with the one or two things that matter most in the photo or video (for a meal,
calories and protein; for form or physique, the main correction). Use metric units (kg, cm). Reference Indian foods and
cultural context when relevant." (the whole pair is replaced, so no "detailed analysis" demand is left beside the cap;
the IMAGE ANALYSIS bullets stay as the list of what to look at; ai-media-proxy also serves PRO video [R10-P3]). OFF: the
base literal, sliced byte for byte from `git show <base>` (golden); the OFF literal lives in `parity_text_legacy.ts` with
every other OFF string, and `media_reply_lead.ts` and `ai-media-proxy` join that file's importer list [R10-P3]. Same switch `DISABLE_COACH_CHAT_SUFFIX`, read once per request in ai-media-proxy, logged. Tests:
the helper ON / OFF (function level), a once-only source pin of the call. `_shared/media_reply_lead.ts` joins the
forcing test's input set [R9-P2]. Deploy adds `ai-media-proxy`.
**Tests (Deno).** The four cells; the suffix-only tests on `captainPrompt("chat").slice(captainManual().length)`
(`captain_manual_chat_test.ts:19-24` asserts the photo line ABSENT under ON, `:29-33` the suffix's own exercise-name line,
`:38` that line absent from the `morning` suffix); the assembled-prompt no-contradiction test; `createCustomTemplate`'s new
description (a 3d-iii-style tool-text pair under the text switch); the media length line ON/OFF; ai-proxy and
ai-media-proxy wiring pins. Mutants: the exercise-name line deleted from the chat suffix only, moved into the morning
suffix, today's checklist line back, `chatPromptHead(chatSuffixOff)` without the channel term, the media line under OFF.
**SoT registry.** The `ai-proxy` line ranges in `docs/sot_registry.yaml` are recomputed from their anchors in the 3d-v
commit; the `ai-media-proxy` entries use `1-9999` and need none [R10-P3].
**Deploy.** `ai-proxy` and `ai-media-proxy` after 3d-v merges. `weekly-report` imports `captain_manual.ts` but its output
does not change (it never reads the chat suffix; checked at build by grep and the 3d-iii manual golden), so it is not
redeployed for 3d-v [R10-P3]. Device checks 6, 8, 9 and 10 run on it.

---

## 3d-iv A `null` the declaration allows is not refused (server, from the 3d-i build; split out in v6)

**Defect** [found building 3d-i; R4-P3, R5 measured]. `zodToGemini.ts:30-34` declares every `ZodOptional` field
`nullable: true` (and a `ZodDefault` field non-nullable, non-required, `:38-41`); the tool loop validates `call.args`
as sent (`tool-loop.ts`, the `safeParse` call: 522 at 97a6fa2a, re-measured at build); `.optional()` refuses `null`,
so the model's `null` for any optional field of any tool is an `invalid_args` turn. Known-good fix for one field:
d5de6421 (OI-493 B-pass) made `logMealByText.date` `.nullish()` after the model sent `null`.
**Fix.** `nullAsAbsent(schema, args)` (new, `_shared/tools/null_as_absent.ts`), called in `runToolLoop` right before
`safeParse`, returns a NEW object (`call.args` is never mutated: it is also logged in `toolCallsLog` on `invalid_args`
and sits in the model turn) [R5-P2]: for each object key whose value is `null` and whose field schema is OPTIONAL OR
DEFAULTED and NOT nullable, the key is left out; it recurses through objects, arrays of objects and the
`ZodOptional` / `ZodNullable` / `ZodEffects` / `ZodDefault` wrappers (the `zodToGemini` unwrap). A `.nullable()` /
`.nullish()` field keeps its `null`. The walk is wrapped in try/catch and FALLS BACK TO THE ORIGINAL ARGS on any throw
(`isOptional()` / `isNullable()` run `safeParse`, which runs refinements; one throw must not break every tool call),
logging one line [R5-P2]. Measured over every tool schema (R5): the only `.default` is `getNutritionHistory.aggregation`
(a `null` there now gives `"per_day"`, stated and tested) and the only `.nullish` is `logMealByText.date`; no
`preprocess`, `transform`, `union` or `coerce`; handlers treat absent and `?? null` alike. Declarations untouched (a
runtime pre-parse; golden). No switch: it only turns a refusal into the omitted case the tool already handles.
The walk unwraps the real shape: `createCustomTemplate.days` is `ZodEffects` (superRefine) over `ZodArray` over
`ZodObject`, so `ZodEffects._def.schema`, then the array's `_def.type`, then `_def.shape()` [R6-P3]. A removed key is
OMITTED (deleted from the copy), never set to `undefined` (zod keeps an `undefined`-valued key present, and Deno's
`assertEquals` tells `{a: undefined}` from `{}`) [R6-P3]. Anything that is not a plain object (an array, a string,
`null`) is returned unchanged [R6-P3].
**Tests (Deno).** Unit: a null optional removed (asserted `!("k" in out)`), a null `.nullish()` field KEPT
(`parsed.data.field === null` vs `undefined`) [R5-P2], a null defaulted field gives the default, a null REQUIRED field
still `invalid_args` with the same text, nested `createCustomTemplate.days[0].exercises[0].restSeconds: null` removed,
the input object unchanged (deep-equal to a copy), non-object args returned as given, a field
`z.any().refine(() => { throw ... })` (it accepts `undefined`, so `isOptional()` reaches the refine and throws) -> the
original args [R6-P3]. Loop level [R5-P2]: `runToolLoop`
with `createCustomTemplate` and `restSeconds: null` reaches `intentBuilder` with the key absent, not `invalid_args`.
Mutants: the nullable guard dropped (the `.nullish()` case red), recursion into arrays dropped (red), called after
`safeParse` (the loop-level case red), the input mutated in place (red), the try/catch removed (the throwing-schema case
red), defaulted fields not treated as optional (red), `undefined` set instead of the key omitted (red) [R6-P3].
**Records.** Diagnose doc, closure, record; deploy `ai-proxy` after its merge (independent of 3d-ii / 3d-iii).

---

## Execution (all five)
Inline, one worktree per piece (`coach-parity-l3d-i`, `-ii`, `-iii`, `-iv`, `-v`): 3d-i, then 3d-iv and 3d-ii
(independent), then 3d-iii (needs 3d-ii merged), then 3d-v (needs 3d-iii); each: goldens first (where any), build, gate
loop, CI, B-pass, merge, deploy (i, iii, iv, v).

## Device checks (founder, after the APK)
1. A build with no purchase UI: "how much is PRO?" -> no price, no "upgrade" or "buy".
2. A profile with no targets: "what's my target?" -> asks to finish the profile; no 2400.
3. "Log 3x10 at 60 on [today's first planned exercise]" by name -> one card, that exercise.
4. "Make me a push day with bench press and overhead press" -> the template's exercises show their images and history.
5. "Swap [planned exercise] for dumbbell bench press" -> swapped; the card names it.
6. A long question -> a reply of about 100 words or fewer (the chat suffix).
7. "Build me a 3-day split" -> the coach proposes equipment and days from the profile in ONE short question to confirm (never a list of questions), then builds it [R9-P2].
8. A meal or form photo (PRO) -> a reply of 60 words or fewer, the main point first, at most one question [R10-P3].
9. A pasted full workout with sets ("bench 3x8 at 60, rows 3x10 at 40") -> the log card, not a /LOG redirect [R10-P2].
10. "I finished my workout" with nothing logged -> one short question (or /LOG), never a list of exercises, sets, reps and weights [R10-P3].

---

## Appendix: plan review findings, rounds 1-3 (as folded; round 4 and later are recorded with 3d-ii, 3d-iii and 3d-iv)

Rounds 4-10 are folded into the text above, marked [R4-..] to [R10-..]; the per-piece outcome of each round is in the piece's plan-review record (`docs/plan-reviews/coach-parity-l3d-{i,ii,iii,iv,v}.md`).

### Round 1

```text
# 3d plan review round 1 (Sonnet, context-blind, on 97a6fa2a) — NOT converged. Folds for v2:

1 P0 D1 incomplete: captain_manual.ts:124 "snapshot.usage stats" (no `usage` key); :282, :482, :486 `snapshot.nutrition_trend_7d.protein_avg` (it is a LIST of 7 {date, calories, protein_g, carbs_g, fat_g, fiber_g}; no protein_avg; old `avg_protein` is context['nutrition_trend'] :462,:521,:539). :482/:486 inside FOOD_TYPE_MANUAL_RULES_NEW and _LEGACY: edit NEW + keep golden for switch bytes. Fix: "the average of nutrition_trend_7d[].protein_g".
2 P0 extractor: use [a-z0-9_]+ (cadence.workouts_per_week_4w, nutrition_trend_7d); bare refs without `snapshot.` (completion_tile_routing.ts:84-85: today_workout.status/type/today_workout_completion.all_logged/exercises) -> also scan `(today_workout|yesterday_workout|week_lookahead|current_plan_summary|hold|plan_status|subscription|...)\.`; captain_manual :394-395, :87 bare key families OK; exclude snapshot_json.* in server jobs (protein-gap-alert:17,164, rolling-context:474, future-prediction:269, daily-snapshot:212 = STORED daily snapshot) and say why; ai-media-proxy has no captainManual/snapshot. use -> drop from extractor, switch, deploy.
3 P1 planned exercises: week_lookahead has NO exercises (builder :1290-1305); only current_plan_summary.weekly_sessions[].exercises {name, sets, reps} (:1428-1432), today's found by dates[]. custom_exercises[] keys: verify id/name (_readCustomExercises :234).
4 P1 ids: logSet name fallback confirmed (stores exercise_id null :431). swapExercise current: id or name OK (:343-345). REPLACEMENT: SwapService.targetRow (swap_service.dart:143) = exerciseBox.get(idOrName) then ownCustomRow; does NOT match a name -> plan claim false. Decide: resolve names via getByExactName first, or keep id. createCustomTemplate zod requires exerciseId min(1) AND exerciseName; createTemplate drops empty id/name (workout_repository.dart:1636-1655); say what goes in exerciseId (:6, :88). Helper: ExerciseRepository.getByExactName (exercise_repository.dart:50; exact, case-insensitive, name then name_aliases; library only); customs via customNamesLower/getCustomExercises; NOT isNameTaken (:505). Duplicate names: bundled wins (as targetRow). Resolve in the PLANNER/preview path too, not only _executeCreateCustomTemplate (:1674), so refusal is before Apply.
5 P1 switch: captainManual() reads env itself per call (captain_manual.ts :494, :537, :541, :546-552); weekly-report imports off-functions. Tool descriptions only via runToolLoop (tool-loop.ts:345-350 -> applyWriteClaimDescriptions write_claim_prompt.ts:269-310 -> toolToFunctionDeclaration). captainManual reaches ai-proxy + weekly-report only. Extend ToolLoopOptions or table of old/new strings. weekly-report has no snapshot: say how it reads the price passage / WHAT THE APP SENDS block.
6 P1 prices: manual uses ₹349 / ₹2,999 (:111, :130 example reply with ₹349: remove price from example). PurchaseMode: razorpay shows Razorpay price; none = no price/button; play_billing = every upgrade affordance, never a Razorpay price (showsPlayBilling). Grep other upgrade/PRO CTA lines for `none` builds (cap-hit text after :124; :111 "dedicated coaching and higher limits").
7 P1 test 2.1 fixture rots/passes when flag off: plan_status needs lapseGapPolicyEnabled; diet_strategy/diet_supplements flags (:149, :162); hold `?holdBlock`; recent_actions `?_getRecentActions()`. Design: (a) unconditional keys: minimal real seed + path exists; (b) conditional keys: a named list with reasons, asserted declared in builder source ('hold':, 'plan_status':, ...), each with its own behavioural test elsewhere. Mutants: old path red, missing key red, a path inside an EMPTY array element must fail loudly.
8 P1 dates: 10 fields right; logMealByText already refuses non-today -> drop (9 fields) or note no-op. zodToGemini (zodToGemini.ts:43-55) unwraps ZodEffects; .describe on effects layer read. Put .refine BEFORE .optional().describe(); refine after optional runs on undefined -> isRealCalendarDate(undefined) false -> every omitted optional date refused. Test: omitted from/to/startDate/weekStart/date still parse. getNutritionHistory: keep regex message + REAL_DATE_MESSAGE second issue; pin both. Golden: toolToFunctionDeclaration before/after (zodToGemini_test.ts home).
9 P2 D3: today_workout.type = schedule['type'] ?? workout_name ?? 'UNKNOWN' (:1160-1161), any stored type. week_lookahead[].type 'REST' uppercase for no row (:1292), status 'rest'; real rest row type 'rest' lowercase (workout_schedule_write_service.dart:252); completion_tile_routing.ts:84 "type is not rest" -> state case in passage (3d). days_count wording right (:740-748). today_workout_name top level (:199) add to passage. current_rank/next_rank = Landing 4.
10 P2 voice free confirmed (subscription_service.dart:112-116; input_bar.dart no gate).
11 P2 deploy ai-proxy + weekly-report only; Deno test covers weekly-report prompt (imports :6).
12 nit Rs -> ₹; golden file name in testdata/ convention.
Verified: logSet fallback, swapExercise current-name, suggestMeal remaining_calories absent (daily_targets has calories/protein/carbs :215-216, targets_are_default :219), personal_records list (:950-953), createCustomTemplate raw id, iso_date exports, purchase_mode/list_price_inr, days_count.
```

### Round 2

```text
# 3d plan review round 2 (Sonnet, context-blind, on plan_v2 / 97a6fa2a) — NOT CONVERGED
P1 captainPrompt has no non-test caller (ai-proxy:1106 + weekly-report:473 use captainManual()); :577 chat suffix (REPLY LENGTH / ASKING FOR DATA / PLAIN WORDS) never reaches prod. Put the name rule in manual/tool texts; edit :577 for consistency; separate OI for the dead suffix.
P1 field .describe edits change the declaration -> "schema byte-identical" false under ON; field descriptions live in zod built at import; apply parity table to toolToFunctionDeclaration OUTPUT (properties[k].description, description, selectionHints); golden structural (type/enum/required/nullable) + full text OFF; capture allTools(isPro t/f, caps all/none).
P2 D1 misses: ai-proxy/index.ts:1210 anti-fabrication names "recent_logs" (not built); captain_manual.ts:418 weight_trend (-> latest_weight); createCustomTemplate.ts:88 tool description exercise_id path; swapExercise.ts:25 "real exercise IDs from snapshot"; createCustomExercise.ts:61 "snapshot's exercise list". Include proxies' index.ts prompt strings in input set.
P2 resolve order: PickerRows.arrange (picker_rows.dart:49-90) own row > built-in > community. Order: library key, ownCustomRow, library by name/alias, community key (additive for existing callers: swap_service.dart:712, tool_confirm_card.dart:317, swap_exercise_diff.dart:28). getByExactName returns FIRST row no library filter (community can share name c3e9a4) -> add firstExactNameWhere(name,test); use exerciseDuplicateKey (curly apostrophes) like isNameTaken.
P2 createTemplate: OI-358 duplicate check runs on typed exerciseName (workout_repository.dart:1768-1790): set exercise_id AND exercise_name from resolved row; dup check on resolved names; plannedTemplateRows is pure/@visibleForTesting -> resolve in createTemplate and pass in; behaviour change: unresolved refuses whole call (was silently skipped); create-exercise-then-template chain refuses until first APPLY.
P2 CustomTemplateDiff pure (no Hive, :10-14): normalise payload once where client builds ToolIntent; preview + write share.
P2 check (c) input set: all _shared ~409 words; tools/** + 4 prompt files 179 -> state narrow set. (a) [] in EVERY element fails optional keys (top_set_weight_kg etc. :1232) -> at least one element + declared in builder source. (c) any-depth passes wrong depth (only a/b catch). TS literal lexer (template ${}, \` escapes) mutation-tested. tool_field check must strip literals. Fixture: trim (_proactiveTrimLowSignalSeries, trimSnapshotToBudget :306-330) -> set disable_snapshot_trim; assert on returned map; pin clock. Hard keys: hold, urine_status, committed_at/why_now, recent_meal_deletes, phase_transitions, coach_notices, active_workout, streak_freezes_refill_date.
P2 .replace composition breaks tests startsWith(CAPTAIN_MANUAL): captain_manual_food_type_test.ts:38-41,70; captain_manual_diet_supplements_test.ts:49,87,124; captain_manual_diet_strategy_test.ts:32-38,86. Decide: edit const + reverse replace for OFF, or keep const + update tests. Golden capture via Deno script on main, hashes + one full text.
P2 deploy order: old builds (pre 3a-3d) send weekly_sessions names null and lack name lookup -> server name rule breaks name-based swap/template on older builds. Pre-launch: state it, or APK first, or gate on client_capabilities.
P3 name null for moved/dropped (:1168-1171) say in passage; "Make the call when you're ready. I'm not selling." (:125) purchase prompt in none build; rescheduleWeek is tools/workout/; refine on dirty value -> two issues; one-line test targetRow unchanged for existing ids.
Verified: callers, runToolLoop only ai-proxy:1267, nine date fields exact, refine-before-optional, zodToGemini unwraps, per-call env consistent, applyParity before applyWriteClaim safe (disjoint: assert), purchase_mode wording, deploy set shape, goldens-first order, no L4 scope.
```

### Round 3

```text
# 3d plan review round 3 (Sonnet, context-blind, plan_v3 on review-l3d @97a6fa2a)
VERDICTS: 3d-i CONVERGED; 3d-ii NOT (4 P2 spec decisions); 3d-iii NOT (2 P1).
3d-i P3: bare .regex(ISO_DATE) message is "Invalid" -> give regex a message ("must be YYYY-MM-DD"); model sees first 3 issues {path,message} (tool-loop.ts:533-541); two bad range fields -> 4 issues, 3 kept, pin order; cite zodToGemini.ts:44-52.
3d-ii P2: ownCustomRow name match case-sensitive exact (swap_service.dart:124-138) -> own name pass with exerciseDuplicateKey before library-by-name (do not change ownCustomRow; InjurySwapPlanner:286 uses it). P2 community-by-name pass after library (PickerRows offers community). P2 createTemplate: resolve exerciseId first then exerciseName, refuse when both miss; OI-358 message text (workout_repository.dart:1786-1791) typed vs resolved. P2 five tests go red (ids not in Hive): coach_template_one_rule_behavioral_test ('E_$name','E1','E2'), workout_templates_writer_to_reader_test, exercise_name_unique_in_day_behavioral_test, coach_recent_actions_writer_to_reader_test, test/train/templates_order_test -> seed real rows; table "an id still works". P3 swap cards (swap_exercise_diff.dart:28-31, tool_confirm_card.dart:317-320) show typed name for unknown -> show "unknown exercise" line.
Verified 3d-ii: additive for existing ids; library rows carry id (872, no name/alias collisions); swap write stores newLib['id']; 3 targetRow callers; createTemplate only caller tool_dispatcher.dart:1700 (Template Builder via TemplatesNotifier.saveTemplate); exerciseDuplicateKey lib/core/utils/exercise_name_identity.dart:22.
3d-iii P1: today_workout.exercises[] = logged only (:1127-1172, :772) -> planned = weekly_sessions entry whose dates include today; say exercises[] lists only logged. P1 suffix conflicts: createCustomTemplate.ts:~87 ALWAYS ask (a)-(d) vs ONE short question; suffix points swap/log to Compass /LOG /SWAP but coach has swapExercise/swapWorkoutDays + daySwapRoutingBlock (ai-proxy:1112); 100-word cap on every turn incl diet/PRO explanations -> decide each, edit sentences. P2 disable_snapshot_trim guards only _proactiveTrimLowSignalSeries (:320); trimSnapshotToBudget(:305, 8500) still runs (:393-420) -> assert seeded size < 8500 or call with large budget. P2 enrichContextForQuery keys (:434-545: weight_trend, nutrition_trend, exercise_history, workout_adherence, seven_day_nutrition) -> weight_trend IS a conditional key; call enrich in fixture or list; reword D1 weight_trend. P2 hold sub-keys from workout_schedule_read_service.dart:1318-1342 -> search builder + called files, or seed hold. P2 PARITY_MANUAL_PAIRS per variant (legacy food variant lacks NEW[0]); .replace first-only -> split/join; assert presence per served variant; pin NEW[0]==manual's :282 copy. P2 captain_manual_chat_test.ts:29-33 pins "Resolve names to IDs yourself" -> update. P2 applyParityDeclarations path syntax: createCustomTemplate exerciseId nested days.items.properties.exercises.items.properties.exerciseId -> define path form with items hop; each entry matches once; description contains "\n\nWHEN TO USE: " hint (zodToGemini.ts:113-135). P3 assembly ok (promptParts[0]); ai-media-proxy never calls captainManual -> photo 60-word clause still never reaches photo turns: say so. P3 getNutritionHistory.ts:113 and :115 (selectionHints copy). Deploy P2: gate 3d-iii deploy on 3d-ii APK in use on founder test devices, or keep texts behind switch until then; P3 pre-3d-ii createTemplate saves a name as exercise_id silently.
```
