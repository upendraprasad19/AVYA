# AS1a (OI-702): one caller of the calorie formula, one profile-to-inputs function

Landing AS1a of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` (§5; founder decisions 25 and 29). Branch / worktree `as1a-target-inputs` (base `main` `38b79e7b2`). Execution mode: **inline**, one PR, two commits (the pin first, then the refactor). Version: **v3.1** (post plan reviews #1, #2 and the confirmation round; dispositions in the review log at the end).

## Why

`BmrCalculator.calculateTargets` is called from five places in `lib/`, each gathering its inputs its own way (design row G1). AS4a will add one more input (the burn correction); it must enter in exactly one place. This landing makes that place, and changes no number, no null and no thrown error.

## Inventory (read 2026-12-19 at `38b79e7b2`)

| Site | Where | Source of inputs | Its own rules |
|---|---|---|---|
| A shared recompute | `lib/features/profile/services/profile_target_recompute.dart:93` `recomputeDerivedTargets` (call at `:136`); 7 callers | profile map | needs weight, height, date of birth, gender, goal non-null (no `> 0` check); age = `ageYearsOn`, null or ≤ 0 returns null; activity = `resolveActivityLevel(lifestyle, days ?? 4)` when `lifestyle_activity` is set, else stored `activity_level ?? 'moderate'`; pace `?? 'balanced'`; target passed only when `> 0`; body fat through `BmrCalculator.bodyFatForCalc(…, disabled:)`. Returns `targets.toMap()` + `activity_level` + `targets_basis_weight_kg` + `water_target_ml`. |
| B screen fallback | `lib/core/utils/nutrition_targets_resolver.dart:40` `resolveBaseMacroTargets` (call at `:85`) | profile map, only when the stored four-pack is missing | needs weight `> 0`, height `> 0`, gender non-null; goal `?? 'general_fitness'`; activity = stored `activity_level ?? 'moderate'` (never resolved); age = 25 unless `ageYearsOn` gives a value `> 0`; body fat raw (ignores `disable_bodyfat_calc`); target raw. Returns the four macro keys. |
| C dead | `lib/shared/repositories/user_repository.dart:1170` `ensureComputedTargets` (call at `:1208`) | profile map | B's rules, then writes. No production caller. |
| D onboarding preview | `lib/features/onboarding/screens/plan_screen.dart:653` `_computeTargets` (call at `:708`) | route `widget.data` | defaults 75 kg / 175 cm / male; goal through `_mapGoal`; activity = `resolveActivityLevel(lifestyleFromActivityLevel(activity_level ?? 'moderate'), days ?? 4)`; `days as int?` (a double throws); age 30, else `ageYearsOn`, else `data['age']`; `bodyFatForCalc`; target only when `> 0`. |
| E onboarding save | `lib/features/onboarding/providers/onboarding_provider.dart:479` in `completeOnboarding` | answers map | `_parseDouble` (0 on absent); gender default male; goal `?? 'general_fitness'`; activity = `resolveActivityLevel(lifestyle_activity ?? 'desk_job', days)`; age `ageYearsOn ?? 25`; `bodyFatForCalc` over a nullable parse; target only when `> 0`. |

### Cast order and thrown errors (review #1, F1)

The two profile sites cast in different orders, and two callers observe the throw (`profile_cloud_merge.dart:35` and `sync_profile.dart:989` catch it and record telemetry).

| Step | A (`profile_target_recompute.dart:98-144`) | B (`nutrition_targets_resolver.dart:67-93`) |
|---|---|---|
| 1 | casts weight `as num?`, height `as num?`, dob `as String?`, gender `as String?`, goal `as String?`, all five **before** any null check | (stored-pack branch first; it wins before any input cast) casts weight `as num?`, height `as num?`, gender `as String?` |
| 2 | null check of the five; null returns null | guard: weight `> 0`, height `> 0`, gender non-null; otherwise null |
| 3 | `ageYearsOn(dob, now)`; null or ≤ 0 returns null | casts goal, `activity_level` (**always**), dob `as String?` |
| 4 | casts `lifestyle_activity`, `days_per_week`; casts `activity_level` **only when lifestyle is null** | `ageYearsOn`, age 25 fallback |
| 5 | casts target, body fat, then pace (inside the call) | casts body fat, then pace, then target (inside the call) |

Consequences that must survive: a non-String dob with a null weight throws in A and returns null in B; a wrong-typed `activity_level` with `lifestyle_activity` set throws in B and not in A; a wrong-typed `lifestyle_activity` with an unreadable dob returns null in A.

Facts that shape the design:
- `targetWeightKg` is read by the formula only inside the protein base, itself guarded `> 0` (`bmr_calculator.dart:226-229`), so B's missing guard changes no number today. The pin proves it rather than assuming it.
- Live (read-only SQL, 2026-12-19): 50 profiles; 1 has no stored four-pack and it lacks the inputs B needs, so **0 of 50** would reach B's recompute; 1 has no date of birth; 1 has no `lifestyle_activity`.
- `recomputeDerivedTargets`, `resolveBaseMacroTargets`, `ageYearsOn`, `resolveActivityLevel`, `bodyFatForCalc` and `WaterTargetService.computeFromProfile` are pure (no Hive, no clock beyond the `now` argument), so a recorded fixture is deterministic.
- D and E are private code inside a widget state and a notifier; no pure test can call them. Their parity is pinned today by source only (`plan_screen_targets_match_completeOnboarding_test.dart`, which compares the SET of named-argument labels).
- `plan_screen.dart` is 796 lines; `check_god_screen_max_lines.dart` fails above 800.
- Tier: **platform**, because `user_repository.dart` is a platform path (`blast_radius_sync_engine_platform_test.dart:137`). A new `lib/core/utils` file falls to the `lib/core/**` account catch-all, the same tier the recompute and the resolver hold today (both are declined at account in that test, `:401` and `:198`).
- A corrupt number is the real production throw: `goal_change_patch.dart:204-212` and `profile_cloud_merge.dart:35` exist for a NaN weight or a non-numeric height. A with a NaN weight throws (an `UnsupportedError` from a `.round()` inside the formula); B returns null (`weightKg > 0` is false).

## Change

### New file `lib/core/utils/target_inputs.dart` (pure Dart: imports `bmr_calculator.dart`, `age_years.dart` only)

1. `class TargetInputs` (immutable): `weightKg`, `heightCm`, `age`, `gender`, `activityLevel`, `goal`, `pacePreference`, `targetWeightKg?`, `bodyFatPercent?`. The nine arguments of the formula, nothing else. The seven non-nullable ones are `required`; `pacePreference` is required too (each site passes it today).
2. `NutritionTargets targetsFor(TargetInputs i)`: forwards the nine fields to `BmrCalculator.calculateTargets`. **The only caller of the formula in `lib/`.**
3. `enum ProfileTargetPolicy { derivation, screenFallback }` and `TargetInputs? targetInputsFromProfile(Map<String, dynamic> profile, {required DateTime now, required ProfileTargetPolicy policy, bool bodyFatCalcDisabled = false})`. It dispatches to two private functions, `_derivationInputs` and `_screenFallbackInputs`. **Each is the site's own statements moved verbatim**: the same `as` casts (never replaced by `is` checks), in the same order, with the same lazy reads as the table above. The function returns null exactly where the site returns null or falls through today and throws exactly where the site throws today. `bodyFatCalcDisabled` is read only by `derivation` (B ignores the switch today; that stays). Sharing statements between the two policies is **not** done here: any shared cast order would change which input throws.

### Sites

4. A: `recomputeDerivedTargets` calls `targetInputsFromProfile(profile, now: now, policy: derivation, bodyFatCalcDisabled: bodyFatCalcDisabled)`, returns null when that is null, calls `targetsFor`, and builds the same overlay in the same order (`...targets.toMap()`, `activity_level` from `inputs.activityLevel`, the basis weight from `inputs.weightKg`, `water_target_ml` from `WaterTargetService.computeFromProfile(profile)`, still evaluated after the formula). Its doc comment is rewritten: the stale line cites (`plan_screen.dart:653`, `onboarding_provider.dart:421`), the "two others exist" note and the mention of `ensureComputedTargets` are replaced by a pointer to `target_inputs.dart`. Its imports of `age_years.dart` (line 1) and `bmr_calculator.dart` (line 3) become unused and are removed; `target_inputs.dart` is imported.
5. B: the recompute branch of `resolveBaseMacroTargets` becomes `if (profile != null) { final inputs = targetInputsFromProfile(profile, now: now ?? DateTime.now(), policy: screenFallback); if (inputs != null) { … targetsFor(inputs) … } }`; the stored-pack branch above it (the dual-name read) is untouched and still runs first. Its imports of `age_years.dart` (line 8) and `bmr_calculator.dart` (line 10) become unused and are removed. (Unused imports are analyzer warnings and pre-push fails on one; the whole-project analyze of the gate loop is the check.)
6. C: `ensureComputedTargets` is deleted, and with it the two imports of `user_repository.dart` that only it used (`age_years.dart` line 1, `bmr_calculator.dart` line 13; grep shows no other use in that file). Tests that cite it:
   - `nutrition_target_carb_dualname_test.dart`: the case at `:79` is removed (its subject no longer exists; the resolver's dual-name case stays).
   - `diet_strategy_raw_target_reader_pin_test.dart:42-43`: the allow-list entry for `user_repository.dart` is **removed** (the file's only raw carb / fat read is at `:1180-1181`, inside the deleted function; the test's own "still reads the keys" check would redden otherwise).
   - `age_years_one_rule_test.dart:102-107`: the `repo` line and its three assertions are removed.
   - `blast_radius_sync_engine_platform_test.dart:321-324`: the `_declined` entry for `lib/core/utils/bmr_calculator.dart` is deleted with its reason text. `user_repository.dart` was the only engine file importing it (the reason text names exactly that call), and the test "every declined entry … is still reached" fails for an entry no engine file reaches. No engine file imports `target_inputs.dart`, so no new entry is owed.
7. D and E: the call expression changes from `BmrCalculator.calculateTargets(<nine named args>)` to `targetsFor(TargetInputs(<the same nine named args, same expressions>))`, the closing `);` becomes `));` on the same line, so the only line added to each file is the import. `plan_screen.dart` goes 796 → 797 (limit 800). Both files keep their `bmr_calculator.dart` import (`bodyFatForCalc`, `resolveActivityLevel` stay). The input gathering above each call is not touched: their sources are onboarding answers, not a profile.

### Docs and registry

8. `docs/architecture/athlete-state.md` (new): the registry of the athlete-state programme, with its first rule row: *calorie targets*: formula `BmrCalculator.calculateTargets`; sole caller `targetsFor` (`lib/core/utils/target_inputs.dart`); profile adapter `targetInputsFromProfile` with its two policies; readers: sites A, B, D, E; and the list of the differences between the sites (below), with the OI that owns them.
9. `docs/sot_registry.yaml`: no line range changes (the entries at `:12850`, `:23662` use `method:`; the resolver entries carry no range to recompute). Concept `profile_derived_target_recompute` (`:12828`) gains a writer entry for `lib/core/utils/target_inputs.dart` (`method: targetInputsFromProfile`) and the sibling key `behavioral_test_path_characterisation: test/contracts/target_inputs_characterisation_test.dart` (the existing `behavioral_test_path:` is a scalar and stays; Gate 42 accepts `behavioral_test_path_<suffix>:` keys, `check_sot_behavioral_test_paths.dart:189-192`, and resolves each path on disk).
10. Prose that names a moved call is repointed: `lib/features/onboarding/CLAUDE.md:44` and `:159`, `lib/features/profile/CLAUDE.md:78`, `docs/architecture/functionality-flow.md:79` (ONB-08) and the code comment at `lib/features/profile/screens/profile/profile_content.dart:51` say the sites reach the formula through `targetsFor`. Historical records (diagnose docs, old plans and reviews that mention `ensureComputedTargets`) are left as written.
11. `docs/naming_conventions.md`: "athlete state", "target inputs", `TargetInputs`, `targetsFor`, `targetInputsFromProfile`, `ProfileTargetPolicy` appended.
12. `docs/blast_radius.yaml`: **no new rule** (v2 proposed a platform rule; review #2 showed its reason was false). The new file takes the account catch-all, exactly the tier of the two files whose statements it receives; a platform rule would grade moved code above its callers. The `scripts/` edit of commit 1 (the env strip list) is classified by the gate loop on the real paths; the branch is platform either way.
13. No rule-25 row: `supabase/functions/` holds no port of the calorie formula (the one grep hit is a comment). No CQRS ledger change: `ensureComputedTargets` has no entry in `scripts/` or the audit YAMLs (grep, 2026-12-19).
14. §5 row: the nested `CLAUDE.md` edits and the new doc are tracked context artifacts; `dart run scripts/check_context_artifact_budget.dart` is run after commit 2 and re-baselined with `--record` if a file moved band.

### Scope move, recorded (review #1, F8)

The shared confidence type named in the umbrella's AS1a scope moves to AS1b with its first reader (`weightTrend`); an enum nothing reads would be dead code here. So that closing OI-702 drops nothing silently, the same commit edits three texts: the umbrella's AS1a Scope line (the type removed) and AS1b Scope line (the type added), with a line in its §8 beside the §4.6 deviation; OI-702's Fix line (the type removed); OI-703's Fix line (the type added).

**Second narrowing, recorded the same way (review #2, P2-8).** The umbrella's item (2) and OI-702's Fix text say the matrix pins "all five sites". It pins A and B by behaviour. C is deleted. D and E cannot be called from a pure test (a widget state and a notifier), and their change is proven by composition instead: the nine argument expressions are pinned as text before and after (T4a), and `targetsFor(TargetInputs(x))` is proven equal to `BmrCalculator.calculateTargets(x)` (T2). The umbrella's item (2) and OI-702's Fix line are amended to say exactly that.

### The differences between the sites (none is changed here)

A against B: (1) activity source (resolved from lifestyle + days, against the stored string); (2) age when unknown (no result, against 25); (3) goal (required, against default `general_fitness`); (4) body fat (the `disable_bodyfat_calc` switch, against raw); (5) target weight (`> 0` guard, against raw; no number differs, see the facts above); (6) weight and height (non-null, against `> 0`); (7) date of birth (required, against optional).
D and E against A: D defaults 75 kg, 175 cm, male, age 30 and casts days `as int?`; E turns an absent number into 0 through `_parseDouble`, defaults gender to male and age to 25.

These are one defect of the "one rule" kind. It is filed as its own OI in commit 2 (minted with `scripts/mint_oi.sh`), carrying this list, the live count (0 of 50 profiles reach B's recompute), the choice it needs (align B with A, or remove B's recompute branch), and `reopen_when: store launch` in "Blocked on" (pre-launch, every account is a testing account, so no existing-user path is put to the founder now).

### No runtime flag (umbrella AS1a, recorded deviation from §4.6)

A per-device flag on a path that pushes targets (`sync_profile.dart:989` pushes the overlay) would let two devices of one account disagree, and the change is proven output-identical cell by cell.

## Tests

### Commit 1 (before any product edit)

**T1** `test/contracts/target_inputs_characterisation_test.dart` + fixture `test/fixtures/target_inputs_characterisation.json`.

- The fixture is a list of cells. Each cell stores its **input profile** and three outcomes: `a` (`recomputeDerivedTargets`, switch off), `a_bf_off` (switch on), `b` (`resolveBaseMacroTargets`), all at one fixed `now`. An outcome is `{"map": …}`, `{"null": true}` or `{"throws": "<category>"}`, the category being `TypeError`, `AssertionError`, `UnsupportedError` or `other:<runtimeType>`, decided by `is` checks (a private VM name such as `_TypeError` is never stored). The test reads the inputs **from the fixture** (never regenerates them; `Random(seed)` is used only by the recorder), decodes, runs the three calls, and compares with its own typed deep equality: every leaf must match in value **and** in `is int` / `is double` (plain `equals` accepts `78 == 78.0` on the VM), with a positive control in the test that an int-for-double swap fails. Values JSON cannot hold are stored tagged and decoded by the test: `{"$dt": "…"}` for a DateTime, `{"$num": "NaN" | "Infinity" | "-Infinity"}` for a non-finite number. `now` is stored as year, month, day fields and built as a local DateTime (never `toUtc()`).
- To keep the file small each cell stores its input as a base name plus an override map (`{"$absent": true}` removes a key), and an outcome equal to column `a` is stored as `"=a"`, equality being decided by the same typed comparator the test uses (never Dart `==`, which would hide an int-for-double difference). Target size under 300 KB; the recorder prints the real byte size and it goes in the commit message.
- Recorded from the **unmodified code** with `RECORD_TARGET_INPUTS_FIXTURE=1` (added in commit 1 to both lists that must agree: the strip list in `scripts/regression_catalog_lib.dart:109-119` and the hand list in `spawn_env_manifest_test.dart:58-63`), committed, green on commit 1. The fixture proves "unchanged" for the cells it holds and for nothing else; the cell list is therefore the design:
  - **Two bases**: one complete profile with **no stored four-pack** (so B takes its recompute branch) and with `body_fat_percent` set (so the switch changes A's number); the same profile **with** a stored pack.
  - **Stored pack**: each of the four keys absent in turn; `carb_grams` only, `carbs_grams` only, both; a pack plus a wrong-typed dob (the pack wins before any cast).
  - **Per input key, on the no-pack base**: absent, `0`, negative (numeric keys), `''` (String keys), and wrong types (an int for a String key, a String for a numeric key, a bool, `4.5` and `4.0` for `days_per_week`, a DateTime for dob); `current_weight_kg` as the int `78` (pins the double type of the basis weight).
  - **Tokens**: every valid gender, goal, lifestyle, activity level and pace token, taken from the code's own lists, plus one unknown token for each, and gender `'Male'`, `'MALE'`, `'other'`. An unknown goal trips the debug `assert` of `FitnessGoals.of` (`fitness_goals.dart:146`) and is recorded as a throw; the release path (the default goal) is exercised by no test today and by none after.
  - **Date of birth**: `YYYY-MM-DD`; ISO with a time part; garbage; a future date; under one year; 120 years or more; a birthday on `now`'s day; the day after it; 29 February.
  - **Interaction grids**: lifestyle (absent, each token, unknown) × `days_per_week` (absent, 1, 3, 4, 5, 6, 7) × `activity_level` (absent, each token); target weight (absent, 0, negative, below, above current) × goal; body fat (absent, 0, a valid value, an implausible value) × gender.
  - **Throw-order cells of F1**: non-String dob with null weight; wrong-typed `activity_level` with lifestyle set; wrong-typed `lifestyle_activity` with a garbage dob.
  - **Late-cast cells** (review #2, P1-4): each of `lifestyle_activity`, `days_per_week`, `target_weight_kg`, `body_fat_percent`, `pace_preference` set to a wrong type, three times: on the plain no-pack base (A throws, B throws for the three it reads), with a garbage dob (A null, B throws for pace / target / body fat), and with a null weight (A null, B null).
  - **Non-finite and huge numbers** (review #2, P1-3): NaN, Infinity and -Infinity for weight, height, target weight, body fat and `days_per_week`; weight `1e308`.
  - **Unrelated keys**: `diet_strategy`, `full_name`, and a stale `daily_calories` without the rest of the pack, to prove they are neither read nor copied.
  - **100 seeded random combinations** over the values above.
- The recorder prints the cell count and, per outcome kind, how many cells are maps, nulls and throws for each of the three calls; the plan-review record and the commit message carry those counts, so an all-null column cannot pass unseen.

**T4a** (also commit 1, on today's code): `plan_screen_targets_match_completeOnboarding_test.dart` gains a pin of the comment-stripped, whitespace-normalised **text of each of the nine argument expressions** at D and at E, recorded from today's source. The extractor finds the call by either opening (`calculateTargets(` or `targetsFor(TargetInputs(`), so commit 2 changes no line of this pin, and it splits the argument list at nesting depth 0 (tracking `(`, `[`, `{` and string literals) on the nine known labels (a plain `(\w+):` split would also cut at `disabled:` inside `bodyFatForCalc(...)`). The set-of-labels comparison cannot see a swapped expression, and D and E have no behavioural test; this pin is what lets commit 2 prove their arguments did not change. D and E remain source-pinned only; that limit is stated in the registry row.

**T5** (commit 1): `test/contracts/target_recompute_call_site_gating_test.dart`, comment-stripped source pins of the gating the refactor must not move: `lib/` holds exactly seven `recomputeDerivedTargets(` calls outside its own file (`profile_provider.dart`, `edit_profile_screen.dart`, `profile_cloud_merge.dart`, `legacy_goal_healer.dart`, `sync_profile.dart`, `weigh_in_target_refresh.dart`, `goal_change_patch.dart`) and each call expression passes `bodyFatCalcDisabled:`; D and E each read `configBox.get('disable_bodyfat_calc') == true` and pass it to `bodyFatForCalc`; `resolveBaseMacroTargets` takes no such argument. The restore path's `derivedTargetInputsChanged` gate, its ordering and its kill switch are already pinned by `profile_target_recompute_test.dart:217-245` (cited, not duplicated).

### Commit 2

- T1, T4a and T5 unchanged and green: every cell and every pinned expression identical.
- **T2** `test/core/target_inputs_test.dart`: `targetsFor(TargetInputs(x))` equals `BmrCalculator.calculateTargets(x)` field by field over a matrix that varies each of the nine arguments; direct cases of `targetInputsFromProfile` for each null rule and each throw rule of both policies.
- **T3** `test/contracts/athlete_state_registry_test.dart`: comment-stripped scan of `lib/`: `BmrCalculator.calculateTargets(` occurs exactly once, in `lib/core/utils/target_inputs.dart`; raw scan: `ensureComputedTargets` occurs nowhere in `lib/` or `test/` (the test builds the name from two parts so its own source does not match); the registry row of step 8 names that file and both functions.
- **T4b** repointed, never loosened:
  - `plan_screen_targets_match_completeOnboarding_test.dart`: the `_argNames` regex moves from `calculateTargets\(` to `targetsFor\(TargetInputs\(` (after the rewrite neither file contains `calculateTargets(`, so the old regex would yield two empty sets and fail its own `isNotEmpty`); the expression pins of T4a stay byte for byte.
  - `age_years_one_rule_test.dart`: the recompute strings (`:112-113`: `final age = ageYearsOn(dob, now);`, `if (age == null || age <= 0) return null;`) are asserted verbatim on `target_inputs.dart`. The resolver strings cannot move verbatim, because the adapter takes a non-null `now`: on `target_inputs.dart` the test asserts `int age = 25;` followed by `final ruleAge = ageYearsOn(dob, now);` and `if (ruleAge != null && ruleAge > 0) age = ruleAge;`, and on the resolver it asserts `now: now ?? DateTime.now()` (the default clock stays where it was). The D and E assertions and the behavioural group stay.
  - `blast_radius_sync_engine_platform_test.dart`: the `_declined` deletion of step 6; nothing else in it changes.
  - `profile_edit_recompute_consistency_test.dart:88`: asserts the recompute file contains `targetsFor(`; `:85` (`targets.toMap()`) stays.
  - `onboarding_bodyfat_calc_test.dart`: unchanged, expected green (its source assertions are `BmrCalculator.bodyFatForCalc` and `_parseDoubleOrNull`, which stay).
  - Every test under `test/` that reads any of the five touched files as source is run locally: the list is derived by grep (every file under `test/` whose text names one of the five touched files or the new one; 57 of them sit outside `test/contracts/`), not hand-picked; CI's full suite is the gate for everything else; a red one is repointed to the new location of the same fact.
- Existing behavioural suites stay green untouched: `profile_target_recompute_test`, `weigh_in_target_refresh*_test`, `goal_change_patch_test`, `legacy_goal_healer*`, `cut_protein_base_test`, `bmr_calculator*_test`.

### Mutation proof (rule 21; each applied, confirmed with `grep -c`, run, reverted; the count of reddened tests recorded)

| # | Mutation | Must redden |
|---|---|---|
| M1 | `screenFallback` resolves activity from lifestyle | T1, column `b`, the lifestyle × days grid on the no-pack base |
| M2 | `derivation` falls back to age 25 instead of returning null | T1, column `a`, the garbage / future / under-one-year dob cells; T2 |
| M3 | `derivation` passes raw body fat (drops `bodyFatForCalc`) | T1, column `a_bf_off`, every cell with body fat set |
| M4 | `screenFallback` requires a date of birth | T1, column `b`, the dob-absent cell on the no-pack base |
| M5 | `targetsFor` drops `targetWeightKg`, then `bodyFatPercent` | T2 |
| M6 | a second `BmrCalculator.calculateTargets(` call added to a site | T3 |
| M7 | site E passes `weightKg: heightCm` (compiles) | T4a expression pin |
| M8 | `derivation` age guard `<= 0` becomes `< 0` | T1, column `a`, the under-one-year cell |
| M9 | `derivation` drops the target `> 0` guard | T2 (the inputs' `targetWeightKg` for a 0 / negative target); T1 is expected NOT to redden (no number depends on it) and that is recorded |
| M10 | `derivation` ignores `bodyFatCalcDisabled` | T1, column `a_bf_off` |
| M11 | `screenFallback` gains the `disable_bodyfat_calc` behaviour (drops body fat) | T1, column `b`, cells with body fat set |
| M12 | `derivation` casts `activity_level` eagerly | T1, column `a`, the throw-order cell (wrong-typed `activity_level`, lifestyle set) |
| M13 | one `recomputeDerivedTargets(` caller loses `bodyFatCalcDisabled:` | T5 |
| M14 | `derivation` casts `pace_preference` eagerly (with the first five), then the same for `target_weight_kg`, `body_fat_percent`, `days_per_week`, `lifestyle_activity` | T1, column `a`, the late-cast cells with a garbage dob (null becomes a throw) |
| M15 | `screenFallback` guard `weightKg > 0` becomes `weightKg != null` only | T1, column `b`, the weight 0, negative and NaN cells |

A mutation that reddens nothing where the table says it must is a hole in the fixture: the cell is added on the unmodified code (commit 1 amended before the push) and the mutation re-run.

## Tier, reviews, landing

Platform tier: this plan ×2 (context-blind reviewers, the second on the post-#1 plan), record `docs/plan-reviews/as1a-target-inputs.md` written by the review seat; full gate loop (`flutter analyze --no-fatal-infos` on the whole project, the pre-commit loop) and CI through `land_pr.sh --ci-only` before the B-pass; `/code-review` B-pass before the merge; merge through `land_pr.sh`. Commit type `refactor` (no behaviour change, so no diagnose doc); `closes-oi: OI-702` with the board entry moved to `closed_issues.md` in the same commit. No migration, no Edge Function, no APK-visible change.

## Rollback

Revert the merge commit: the refactor adds one product file and no stored data, key or schema.

## Review log

**Plan review #1 (2026-12-19, context-blind, lenses L1 L25 L26 L37 L39 L45): needs-changes, 10 findings, all verified against the code and accepted.**

| Finding | Disposition |
|---|---|
| F1 cast order and throws differ per site; "returns null exactly" ignored exceptions | Accepted. New cast-order table; step 3 moves each site's statements verbatim into a private function per policy; throw-order cells and M12 added. |
| F2 matrix never produced a wrong type, an unknown token or the dob shapes | Accepted. Cell list rewritten (wrong types, unknown tokens, dob shapes, interaction grids); outcomes include throws. |
| F3 a base with a stored pack short-circuits every B cell; inputs regenerated at test time | Accepted. Two bases; inputs stored in the fixture; pack-key cells; int weight; unrelated keys; per-column outcome counts reported. |
| F4 M7 would be a compile error; the parity test sees labels only | Accepted. M7 is now a compiling swap caught by the new expression pin T4a; M8 to M13 added, each naming the cells it must redden. |
| F5 three source pins would redden unlisted (`age_years_one_rule_test` repo lines, `profile_edit_recompute_consistency_test:88`, the `_argNames` regex); the raw-reader entry is not conditional; the body-fat test needs no change | Accepted. Each named in step 6 and T4b. |
| F6 `plan_screen.dart` is 796 of 800 lines; two imports of `user_repository.dart` become unused | Accepted. Step 7 keeps the line count (+1 import); step 6 deletes both imports. |
| F7 the umbrella's "pin the call-site gating" was missing | Accepted. T5 added; the existing restore-wiring test cited. |
| F8 moving the confidence type without amending OI-702 and the umbrella drops a scoped item | Accepted. "Scope move, recorded" section: three texts edited in the same commit. |
| F9 the difference list was incomplete (seven A-vs-B, plus D and E) | Accepted. Full list in the plan, the registry and the new OI; `reopen_when: store launch`. |
| F10 registry, nested docs, tier reason, CQRS and naming | Accepted. Steps 9 to 13. CQRS: grep found no entry for the function. |

**Plan review #2 (2026-12-19, context-blind, same lenses, run on v2): needs-changes; no finding changes a user's number; the adapter design, the cast-order table, the seven callers and the mapping of M1 to M13 were confirmed. 4 P1 and 10 P2, all verified against the code and accepted.**

| Finding | Disposition |
|---|---|
| P1-1 deleting the `bmr_calculator.dart` import of `user_repository.dart` orphans that file's `_declined` entry in `blast_radius_sync_engine_platform_test.dart` | Accepted (entry at `:321`, reason text names the deleted call). Step 6 and T4b. |
| P1-2 a `RECORD_*` switch lives in two lists that must agree | Accepted. Both files named in T1. |
| P1-3 no NaN / Infinity cells, and JSON cannot hold them; a NaN weight is the documented production throw | Accepted. Tagged numbers; non-finite and huge cells; fact added. |
| P1-4 one cell guarded the whole lazy-cast rule | Accepted. Late-cast cells for five keys in three settings; M14. |
| P2-1 VM equality accepts `78 == 78.0` | Accepted. Typed leaf comparator with a positive control. |
| P2-2 `_TypeError` is a private name | Accepted. Categories by `is` checks. |
| P2-3 fixture about 0.6 to 0.8 MB | Accepted. Base + overrides, `"=a"` outcomes, 100 random cells, size printed. |
| P2-4 label split cuts at `disabled:`; commit 2 should not edit the pin; resolver age strings cannot move verbatim | Accepted. Depth-0 split on nine labels; extractor accepts both openings; new strings stated. |
| P2-5 four imports become unused | Accepted. Steps 4 and 5. |
| P2-6 `behavioral_test_path` is a scalar | Accepted. Sibling key with a suffix. |
| P2-7 the platform rule's reason was false | Accepted. Rule dropped (step 12). |
| P2-8 "all five sites" narrowed without a record | Accepted. Second narrowing recorded; umbrella and OI-702 amended. |
| P2-9 T3 would match its own source | Accepted. Name built from parts. |
| P2-10 stale comment at `profile_content.dart:51`; context-artifact re-baseline | Accepted. Steps 10 and 14. |

Added by the author while folding #2: M15 (B's `> 0` guard), since the new NaN and zero cells make it checkable.

**Confirmation round (2026-12-19, context-blind, run on v3): converged, no P0 or P1.** All 24 earlier dispositions were found in the plan body and checked against the code; every stated cell outcome matches today's code; commit 1 needs nothing from commit 2. The reviewer wrote `docs/plan-reviews/as1a-target-inputs.md`. Four P2 wording points, all folded here (v3.1): the `"=a"` equality uses the typed comparator; the local run list is derived by grep and CI gates the rest; the NaN throw comes from a `.round()` inside the formula (not `bmr.round()`); the T4a splitter tracks brackets, braces and string literals.
