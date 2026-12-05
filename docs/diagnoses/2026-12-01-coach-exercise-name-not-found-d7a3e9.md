---
bug_id: d7a3e9
date: 2026-12-01
batch: coach-parity-l3d-ii
status: fixed
blast_radius: account
symptom: >
  Found by audit (OI-538, Landing 3d plan rounds 1-2), not reported by a
  user. The coach has no library exercise ids (no snapshot key carries one),
  so the model sends exercise NAMES. A swap onto a library exercise named by
  name failed ("not found in library or custom exercises"), and "bench press"
  did not find the user's own custom "Bench Press" (the custom match was by
  exact, case-sensitive name). createCustomTemplate stored the model's
  exerciseId string raw as exercise_id, so a name sent as the id was saved as
  a wrong id (Train's media and history look up by the id), and the OI-358
  one-name-per-day check ran on the TYPED names, so two names of one exercise
  passed it. The swap cards fell back to the typed text or to a custom-box
  row the write never finds, so a card could name a target the write refuses.
concept: >
  One exercise lookup for every coach door that takes an exercise:
  SwapService.resolveCoachExercise (= targetRow). The id steps every caller
  uses today stay first and unchanged; the name steps follow in the pickers'
  same-name order (PickerRows.arrange: own, built-in, community), each name
  and alias compared through exerciseDuplicateKey (as search() and
  PickerRows). createTemplate resolves every exercise through it before any
  write and stores the resolved row's id and name.
sot_registry_entry: >
  custom_exercises_mutations (its customBox reader entry "SwapService.ownCustomRow /
  targetRow / resolveCoachExercise / coachExerciseById / coachExerciseByName",
  line range re-measured) and workout_templates (its writer entry
  "createTemplate / resolveTemplateExercises / plannedTemplateRows"), both
  updated in this commit.
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method: "createTemplate: resolvedDays = resolveTemplateExercises(_hive, days) before plannedTemplateRows, the name check and the OI-358 check; unknown_exercise before any write", line: 1807 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "resolveTemplateExercises / _resolveTemplateExercise: exerciseId as an id, then exerciseName as a name, then exerciseId as a name; the resolved id and name replace the typed ones", line: 1695 }
  - { file: lib/core/services/swap_service.dart, method: "swapExerciseInDay: newLib = targetRow(_hive, toExerciseId) -> exercise_id / exercise_name from the resolved row", line: 770 }
readers:
  - { file: lib/core/services/swap_service.dart, method: "resolveCoachExercise / coachExerciseById / coachExerciseByName (the lookup)", line: 151 }
  - { file: lib/shared/repositories/exercise_repository.dart, method: "isCustomExerciseRow (shared with getCustomExercises) / firstExactNameWhere (two passes, name then alias)", line: 90 }
  - { file: lib/features/ai_coach/widgets/tool_confirm_card.dart, method: "_buildSummary swap_exercise: target via targetRow; null -> swapTargetLabel: 'Not in your exercise library: <typed>'", line: 319 }
  - { file: lib/features/ai_coach/widgets/diff_preview/swap_exercise_diff.dart, method: "build: target via targetRow; null -> swapTargetLabel (one label for both cards)", line: 30 }
  - { file: lib/features/ai_coach/widgets/diff_preview/swap_target_label.dart, method: "swapTargetLabel: the ONE target label of both swap cards (refused, named, or the typed value for a nameless row)", line: 6 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeCreateCustomTemplate -> createTemplate (the only production caller); CreateTemplateException message to the model", line: 1681 }
hive_key_prefix: "none new: reads exercise box keys, custom_exercise_* and typed customBox rows; writes tmpl_* (unchanged)"
hive_key_formula: "none changed"
sync_methods: none changed (the template rows sync as before, with the resolved id and name)
restore_methods: none changed
cloud_table: none written differently (workout_templates rows carry the resolved exercise_id / exercise_name)
cloud_columns: none changed
contract_test_path: test/contracts/coach_exercise_name_lookup_behavioral_test.dart
related_bugs: [c3e9a4, e6a4d9, e7c4a1]
recurrence: >
  Not a recurrence of a fixed bug. Related: c3e9a4 (a community row and a
  bundled row share a name: the lookup walks every row, not the first),
  e6a4d9 (OI-358 one name per day: the check now runs on resolved names),
  e7c4a1 (an own custom beside its community copy: the id steps keep the own
  row first). The class is "one rule, several copies" (OI-538 ruling (c)):
  the pickers already resolved names through exerciseDuplicateKey; the coach
  doors did not.
ist_handling: >
  Not applicable: no dates.
cross_account_guard: >
  Reads the signed-in user's own boxes through HiveService (the guarded
  customBox); no cross-user read.
provider_invalidations: >
  None new: createTemplate and the swap write already fire their providers.
telemetry_op_types: >
  None new. unknown_exercise reaches the model as the tool failure (the
  existing tool_dispatch_create_custom_template_validation_failed event).
forbidden_patterns_checked: >
  No kill switch: strictly additive for ids (the id steps run first,
  unchanged; a test table of every id form the callers use). The one id
  change is deliberate: blank input is null (an id-less custom read its id
  as '' in ownCustomRow and matched ''). A name the lookup cannot resolve now
  refuses createTemplate (it used to be saved under a wrong id) and is shown
  as refused on the swap cards (it used to show the typed text). The template
  card (CustomTemplateDiff, pure) still shows the typed names; the write
  stores the resolved ones (a preview lookup would go stale in a
  create-then-template chain). getByExactName / hasExactNameWhere keep their
  trim().toLowerCase() compare (their readers see resolved names now).
proposed_fix: >
  SwapService.resolveCoachExercise / coachExerciseById / coachExerciseByName;
  ExerciseRepository.isCustomExerciseRow (extracted from getCustomExercises)
  and firstExactNameWhere (a static over the box it is given);
  cachedExerciseDuplicateKey for createTemplate's many lookups;
  WorkoutRepository.resolveTemplateExercises before every createTemplate
  check; the two swap cards show the refusal.
regression_test_planned: >
  test/contracts/coach_exercise_name_lookup_behavioral_test.dart (new, 28
  tests, real Hive): the id table unchanged; a name equal to another row's
  id never beats the id; each name step (other case, curly apostrophe on the
  typed AND the stored side, alias, community, own over built-in, built-in
  over a community row listed first, built-in alias over community name,
  name pass before alias pass); box key as id (null and empty ids); the
  custom row filter; blank input at every step; the given box; cached keys;
  swapExerciseInDay onto a name and an alias; createTemplate (library name,
  wrong id right name, id = another exercise's name, a custom named like
  the id, right id wrong name, id-less custom, two names of one exercise
  refused naming the resolved name and the day after a skipped day, one
  typed name on two exercises allowed, unknown refuses with nothing
  written, input unchanged). test/ai_coach/coach_swap_card_target_name_test.dart:
  three new card cases. Fixtures seeded (assertions unedited) in
  coach_template_one_rule_behavioral_test.dart,
  exercise_name_unique_in_day_behavioral_test.dart, templates_order_test.dart,
  and coach_recent_actions_writer_to_reader_test.dart (a Landing 3c test that
  arrived with the main merge; red on CI run 46609234260 with
  unknown_exercise "Solo Press", seeded).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the lookup, createTemplate and the two cards; flutter analyze 0 warnings/errors; every test file reaching the changed paths run (list in the mutation section)" }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "tmpl_* rows written by createTemplate carry the resolved exercise_id / exercise_name (real-Hive tests); schedule rows written by swapExerciseInDay likewise" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No new write path; the template sync sends the same columns." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "Client only; no Edge Function change (the server texts that tell the model to send names are 3d-iii)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The intent payload keys are unchanged (swap_exercise newExerciseId, create_custom_template days[].exercises[].exerciseId/exerciseName); the app now accepts a name in either field." }
impact_analysis: >
  Account tier (client, the user's own templates and schedule). What a user
  can meet: "swap X for goblet squat" and "make me a push day with bench
  press" now land on the library or own exercise of that name, with its id,
  images and history; an exercise the app does not have is refused with its
  name before anything is written or swapped, and the swap card says so
  before APPLY. Reaches users with the next APK / web build.
---

# The coach's exercise names were not found, or stored as ids

Plan: `docs/plans/2026-12-01-coach-parity-l3d.md` (section 3d-ii, plan rounds 1-8); record
`docs/plan-reviews/coach-parity-l3d-ii.md`.

## What was measured

- Before: `targetRow` = a library row by KEY, else `ownCustomRow` (id, key, or the EXACT case-sensitive name), else the
  community row by key; `createTemplate` copied `exerciseId` into `exercise_id` unchanged; the OI-358 check used the
  typed `exerciseName`.
- `ownCustomRow` reads a missing id as `''` and compares `id == idOrName`, so `targetRow(hive, '')` returned an id-less
  custom (the test asserts the fixture state).
- The 27 existing tests that used ids not in Hive (three files) went red under the refusal, as the plan predicted; their
  fixtures were seeded, no assertion changed. A fourth file, `coach_recent_actions_writer_to_reader_test.dart`
  (Landing 3c, merged into this branch from main), went red on CI for the same reason and was seeded the same way. `coach_template_one_rule_behavioral_test.dart`'s two-call test got its
  own ids for its second call (E3 "Row", E4 "row") because its first call needs E2 = "Curl".

## Mutations (rule 21)

Each mutant applied as one exact-substring replacement (anchor count checked), the named test files run with
`TZ=Asia/Kolkata flutter test`, the source restored (`git status` identical after).

| # | Mutant | Tests red |
|---|---|---|
| N1 | name steps before the id steps | 1 (the L1 collision) |
| N2 | trim/lowercase instead of `exerciseDuplicateKey` in the name steps | 4 |
| N3 | the own pass compares the stored name by trim/lowercase | 1, after the fixture fold (a custom STORED with a curly apostrophe and two spaces); 0 on the first draft |
| N4 | aliases compared without the key | 5 |
| N5 | `ownCustomRow` for the own name pass | 6 |
| N6 | one walk for name and alias | 1 |
| N7 | the app's exercise box instead of the one given | 1 |
| N8 | the blank-input guard dropped from the id steps | 1 |
| N8b | the guard on the raw string (a blank string passes) | 1, after the fixture fold (a custom whose name is " "); 0 on the first draft |
| N8c | the name-step guard dropped | 1 |
| N8d | `firstExactNameWhere`'s guard dropped | 1 |
| N9 | the own-pass id fix-up dropped | 2 |
| N9b | the own-pass fix-up for a null id only | 2 |
| N10 | the library-walk id fix-up dropped | 1 |
| N11 | the custom row filter accepts any row | 1 |
| N12 | the OI-358 check on the typed days | 2 |
| N13 | `exerciseName` tried before the id steps | 2 |
| N14 | `exerciseId` as a name before `exerciseName` | 1 |
| N15 | the unknown-exercise refusal dropped | 1 |
| N16 | the diff card falls back to the custom-box name | 1 |
| N16b | the confirm card falls back to the custom-box name | 1 |
| N17 | "the input days changed in place" as `final ex = ex0` | 0: EQUIVALENT as written (the caller already copies each exercise map and the resolver returns a new map); the input-unchanged test pins the behaviour |

The cached-keys test compares the cached and the plain lookups over the whole table; it is not a mutant pin (a cache
returning wrong keys would redden the name tests themselves), stated.

## B-pass folds (three context-blind seats on `87746978`)

Review `docs/reviews/coach-parity-l3d-ii-bpass.md`; closure `docs/audit/coach-parity-l3d-ii-bpass.closure.yaml`. No P0/P1.
Record corrections (seat C): the table above has 22 rows, 21 red and 1 equivalent (the record said "21 mutants, 20 red");
the confirm card's lookup is at `tool_confirm_card.dart:319` and the dispatcher handler at `tool_dispatcher.dart:1681`
(the old cites were a comment and a doc comment).

Changes: `swap_target_label.dart` (one label for both cards: refused, named, or the typed value for a nameless row);
`_refusalName` (the refusal quotes the model's text on one line, at most 60 characters); the template card's footer
says each exercise is matched to the library by name when saved (decision D-B kept: the card still shows the typed
names). Decision D-E, recorded: across tiers the D-D order wins (own, built-in, community), so a built-in whose ALIAS is
X beats a community row NAMED X; inside a tier, box order. `getCustomExercises` (the pickers' read) still injects the key
only for a null id: no picker behaviour moves in this landing.

| # | Mutant (each seat survivor re-applied, plus the fold's own code) | Tests red |
|---|---|---|
| F1 | `isCustomExerciseRow` without its `custom_exercise_` key clause | 1 |
| F2 | `firstExactNameWhere`'s id fix-up applied to every row | 1 |
| F3 | the third template step (`exerciseId` as a name) removed | 1 |
| F4 | the dispatcher replaces the `unknown_exercise` message | 1 |
| F5a | the diff card looks up `toId.trim().toLowerCase()` | 2 |
| F5b | the confirm card looks up `toId.trim()` | 1 |
| F6 | a nameless row labelled as refused | 1 |
| F7 | the refusal quotes the raw text | 3 |
| F8 | the template card's footer line removed | 1 |

Test files run: `coach_exercise_name_lookup_behavioral_test.dart` (32), `coach_template_one_rule_behavioral_test.dart`,
`coach_swap_card_target_name_test.dart` (9).

## Delta seat folds (on `93d10307`)

The refusal clip's three clauses were unpinned (D1); the footer now says "matched to your library when it is saved" (an id
is matched by id first, D2); a whitespace-only `exerciseName` makes the refusal quote the typed `exerciseId` (D3).
Lookup test file now 36 tests (three files 72).

| # | Mutant | Tests red |
|---|---|---|
| D1 | `runes.length <= 60` -> `< 60` | 1 |
| D2 | the run collapse `\s+` -> `\s` | 1 |
| D3 | `.trim()` dropped | 2 |
| D4 | the id fallback dropped | 1 |
| D5 | the fallback reads the name again | 1 |
| D6 | the footer says "by name" again | 1 |
