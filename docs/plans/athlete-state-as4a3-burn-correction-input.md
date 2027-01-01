# AS4a-3: a calorie change the user accepted is stored, used and synced (plan v4, converged)

Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §5 AS4a (its points 1, 2, 3, 5, 9, 11), §2 principle 6, §8 criterion 5. Founder, 2026-12-23: "ok" to AS4a in four parts. Built on 4a-1 and 4a-2. Execution mode: inline, own worktree and branch `as4a3-burn-correction-input`. Tier: platform (the profile push and a migration). **One migration (two columns on `user_profile`), applied only with the founder's own go, before the merge.** No deploy.

**One sentence.** The profile can hold how far this user's burn lies from the formula, and the answers that was learned on; every calorie target is worked out with it, on every device, as long as those answers stand; and nothing sets it yet: the card that does is 4a-4.

## What is there today (verified at `738e098d7`)

- The formula has one caller in `lib/`: `targetsFor(TargetInputs)` (`lib/core/utils/target_inputs.dart:50`). `tdee = bmr * multiplier - 100`, then the pace delta, then the floor (1,500 / 1,200) and the cap 5,000 (`bmr_calculator.dart:200-221`).
- `TargetInputs` is built in four places: the stored-profile adapter under two policies (`_derivationInputs`, `_screenFallbackInputs`), the onboarding preview (`plan_screen.dart:709`) and its commit (`onboarding_provider.dart:480`). Everything that starts from a stored profile goes through the first two: `recomputeDerivedTargets` (Edit Profile's strategy preview, `recalculateTargets`, the weigh-in refresh, the coach's goal switch, the legacy goal healer, the first-sign-in merge, the restore) and the screen fallback.
- `derivedTargetInputKeys` (`profile_target_recompute.dart:20`) is what the restore's gate and Edit Profile's impact line watch; `athlete_state_registry_test.dart` holds it equal to the literal keys `_derivationInputs` reads, and lets it hand the map to nothing.
- The push (`sync_profile.dart:197-300`) names every column; a column the server lacks refuses the whole row. The restore lets a cloud value that is not null win, per key, and recomputes only when a watched key changed.
- The server writes one of the inputs by itself: the coach's extraction puts `lifestyle_activity` into the cloud row (`daily-snapshot/index.ts:499,553`).
- Live (read-only, 2026-12-23): `user_profile` has 50 rows, table-wide grants (a new column needs none), one trigger (`enforce_onboarding_required_fields`). `restore_bundle()` (migration 219) takes the row with `SELECT *`.
- No server code computes a calorie target or a TDEE; the server reads the stored ones.

## D1. What is stored

| Key and column | Value |
|---|---|
| `burn_correction_pct` | a whole number, -20 to 20: percent of the formula's `tdee` after its offset of -100. Absent or 0: the formula alone |
| `burn_correction_basis` | text, `<job answer>\|<activity level>\|<base>`, for example `desk_job\|light\|mifflin`: what the formula was given when the number was learned (`base`: `katch` when a body fat value was used, else `mifflin`) |

New pure file `lib/core/utils/burn_correction_rule.dart` (tier platform: the sync engine imports it), values in, values out:

- `storedBurnCorrection(Object? pct, Object? basis)`: the pair, or null for none: `pct` a finite number that rounds to -20..20 and not to 0; `basis` three parts: any text without `|`, empty for a profile without a job answer (it is compared, never looked up); a key of `BmrCalculator.activityMultipliers`; `katch` or `mifflin`. Anything else is none: a damaged value must not stop the whole derivation. The writer asks this same function and writes nothing it would not read back (a stored level `heavy`, which the formula does not know, gives no accept).
- `burnCorrectionInForce(stored, {required String? lifestyle})`: the pair while the job answer is the one it was learned on; else null. No body fat and no switch in it.
- `burnCorrectionPushEntries(Map p)`.

## D2. How the targets use it

`TargetInputs` gains `BurnCorrection? burn` (null by default). `_derivationInputs` and `_screenFallbackInputs` read the two literal keys and hand the VALUES to the rule. With `burn` there, `targetsFor` works out

    f     = the formula's tdee for today's answers            (what an uncorrected user gets)
    b     = the formula's tdee on the basis: its activity level, and its base
    tdee  = b * (1 + pct / 100), held inside f * 0.8 .. f * 1.2

and hands it to `calculateTargets(..., double? tdeeKcal)`, which uses it in place of its own; without it not a line runs differently. All three are unrounded, as inside `calculateTargets` today: `bmr` is rounded there and stays so; `calculateTdee` rounds, has no caller in `lib/` and keeps its rounded answer for its tests; both go through one unrounded function private to the file, so a number worked out by hand agrees. Where the formula has no usable `bmr` (a weight, height or age outside its guards gives 0, so `f` is under 0) the correction is left out: a clamp between two bounds the wrong way round would throw. The pace delta is not scaled; the floor and the cap of 5,000 come last; `bmr` stays the formula's. Stored and shown as `tdee` is the corrected number.

- **The cap holds against today's formula**, not only on the day of the accept (seat C, F1). Without it a man learned at 3 training days who goes to 6 would stand 22% under the formula with a correction of 1%, and could not accept a new one, since that would need more than 20. It is continuous: no step at any change of days.
- **A `katch` basis without a body fat the formula can use** (removed, 0, 75, or the `disable_bodyfat_calc` switch): the same percent on the Mifflin tdee of the basis level. The correction is not dropped, so a switch moves a corrected user by what it moves everybody else. `usableBodyFat` (above 0, under 70) becomes one function in `bmr_calculator.dart`, asked by the formula, the writer and the reader.
- `formulaTdeeFor(TargetInputs)` (`f`) and `floorHeld` on `NutritionTargets` (true when the floor raised the calories, never for the cap of 5,000; not in `toMap()`, so nothing stored changes) are public: 4a-4 needs both, and neither may be a second copy.

**Why the basis, and no rule that resets the number.** What was learned is this user's burn, not an error of one formula. v1 put the number back to 0 at every write that changed the activity, and the reviews found four doors where that fails (a restore is such a write; the server changes the answer without the app; the write service's hook sleeps behind a flag; Edit Profile's preview runs before the write). Now the derivation decides, each time, from what is stored:

| The user | Result | Seat B's measure |
|---|---|---|
| changes the job answer | the formula for the new answer; the stored pair waits, and counts again if the old answer comes back | the best of keep, reset, rescale for a real change and for a corrected mistake |
| goes from 3 to 4 training days | the burn stays, unless that leaves the cap (a man of 70 kg, 175 cm, 26, at -10%: +14 kcal; a reset would add 496, one more session is worth about 50) | rescale, the best of the three |
| goes from 3 to 6 training days | the burn follows to the edge of the cap (the same man: 1,914 to 2,154; the formula says 2,693) | not measured by B |
| measures body fat for the first time | the burn stays (the formula alone would jump by -7% to +15%) | the same |
| loses weight, has a birthday | the burn follows in percent | right within 2% after 15 kg |

A new accept is always learned against the answers of that day, and stores them.

## D3. Setting it

- `burnCorrectionPatch(Map profile, int pct, {String? basis, required DateTime now, required bool bodyFatCalcDisabled})` in new `lib/features/profile/services/burn_correction.dart`, pure. It returns `({int? caloriesBefore, int caloriesAfter, BurnCorrection? was, bool floorHeld, Map<String, dynamic> patch})?`.
  - The patch holds the pair and `tdee`, `daily_calories`, `protein_grams`, `carb_grams`, `carbs_grams`, `fat_grams`, worked out for the weight the stored targets stand on (`targets_basis_weight_kg`; a profile without that key: the current weight, and then the accept also takes in what the weight has done since). The basis weight and the water number are left alone.
  - `basis` null stamps today's answers. A revert hands in the pair of the decision record word for word, so it brings back the earlier number and not a new one learned today; it goes through the same check.
  - Null for a value outside -20..20 (refused, not clamped: the card's own caps are smaller, and a clamp would hide a fault), for a basis the reader would refuse (longer than the column's 60 characters too: the job answer in it can be any text), and for a profile the derivation has no answer for. An EMPTY patch when the pair and all six numbers would stay as they are. A target the floor holds keeps its calories while the pair changes: that is a change and is written.
  - 4a-4's card previews with this function, so it promises what is written.
- `0` is "back to the formula": stored as 0, never removed (a removed key would come back from the cloud). The old basis may stay; without a number it says nothing.
- `UserProfileNotifier.setBurnCorrection(int pct, {String? basis, int? expected, required bool Function() stillOwner})`: `updateProfileIf` with that patch, built from the profile as it is under the lock; `expected` (the number the caller saw as STORED, `was`, not as in force) refuses when another one is stored by now; compared through `storedBurnCorrection`, so 0 stands for absent and damaged too, and a pair a changed job answer has put to rest is still that pair. It answers `({BurnCorrectionWrite outcome, …record})` with `written`, `unchanged` (all as it is already), `changedSince` (`expected`), `refused` (a value or basis that is not allowed, a profile without an answer) or `otherUser`: 4a-4 must tell a card that is done from one that failed. The notifier's state is then the stored profile; the caller drops the derived surfaces with `invalidateProfileDerivedSurfaces`, as the weigh-in and the goal switch do. No caller until 4a-4.
- What follows by itself, and is tested: the target history gets that day's entry (an accept and its revert on one day leave one entry, the last), and a diet plan made for the old calories shows its existing notice.

## D4. Cloud

Migration (222, applied 2026-12-24 02:58 IST with the founder's go; drafted under `supabase/local/drafts/`, number from `scripts/mint_migration.sh`): `burn_correction_pct integer CHECK (burn_correction_pct BETWEEN -20 AND 20)`, `burn_correction_basis text CHECK (char_length(burn_correction_basis) <= 60)`, both nullable, with comments. Order: the pull request with everything, its live-schema check red; the founder's go; apply; then ledger, `backups/live_schema_columns.json` and the file under its number in one commit; merge. `restore_bundle()` does not change (it takes the whole row; its check and seed run in CI over every column).

- **Push**: a number that rounds into the range goes as a whole number, 0 included, and the basis with it when the number is not 0. Absent stays absent.
- **Both merges of a cloud row** (`_restoreUserProfile`, on every start; `mergeCloudProfileWithTargets`, the first sign-in on a phone that holds a profile): both keys join `derivedTargetInputKeys`. The two comparisons that walk that list (`derivedTargetInputsChanged`, `derivationInputsChangedForDialog`) ask one helper for these keys: do the two maps hold the same `storedBurnCorrection`? So absent, 0 and a damaged value are one, and the basis of a 0 does not count: a phone without the key that reads a 0 recomputes nothing (the founder's "no silent backfill" stands). It does write the profile once more, to hold the 0.
- **A pair that does not fit.** A device that does not know the correction, or a push that has not landed yet, leaves the old calories beside the pair in the cloud. So where a merge changed no input and a correction is in force, the phone keeps its own six numbers: they are already the derivation of those very inputs, on the weight they stand on. No recompute, no clock. One function, `keepCorrectedTargets(before, merged)` in `profile_target_recompute.dart`, called at both merges in the branch where the gate says "nothing changed", behind the same kill switch as the recompute, before the restore's "is anything different" check. It copies `tdee`, `daily_calories`, `protein_grams`, `carb_grams`, `carbs_grams` and `fat_grams`, each only where the phone has it; "in force" is asked of the merged map. The next profile write of the phone brings the cloud right. It touches users with a correction only.
- **No switch on the reading side.** A switch on one phone must not decide a number that syncs (principle 6). Until 4a-4 nothing writes the keys; its cards arrive behind a switch of their own. With the keys absent, push, restore and every target are what they are today (tests).

## D5. Who reads the stored numbers

Every reader of `tdee` takes the corrected one and is right with it: `nutrition_provider.dart:384` (Nutrition tab, Diet Plan, My Targets), `nutrition_targets.dart:58`, the coach's snapshot (`ai_snapshot_builder.dart:190`), the weekly report (`index.ts:499`). They show a label and no sentence about where it comes from. The coach's manual has none either.

One is wrong today and would be wrong more often: `_goalDrift` (`pattern_detector.dart:332-360`) counts days above `tdee` and tells the user they went over their calorie target. When the floor holds the target above the burn (a small woman on a Cut), someone who eats exactly the target is told so. Fixed here in its own commit (`fix`, its own diagnose doc and test): a day counts when it is above both. The rule runs for `lose_fat` alone and the server has no twin. Without a stored `daily_calories` above 0 it is `tdee` alone, as today.

## D6. ADR-0012

An amendment: the calorie target stays derived. The correction is an input the USER sets by accepting a card whose number the app worked out from their own logs; the coach's model cannot set it and is not told of it (a test: the snapshot does not hold the keys, no tool writes them). What it can do, as today for every calorie target, is change the job answer from the user's own words; that puts the correction to rest until the old answer is back.

## Left to 4a-4, and why the storage will not change for it

The cards and their caps; the words for a target the floor holds; the state line ("your calories follow your logs") that also says when a changed job answer has put the correction to rest; the decision record, which carries the pair from before (`was`) and after so that a revert hands it back word for word, and refuses when `expected` no longer fits.

## Limits, stated

- A second phone that has not restored since an accept pushes its old pair with its next profile write, as every profile field does today (weight, goal, pace). An accept made offline survives the next start while the cloud holds no pair (null does not wipe, and the phone keeps its own numbers); where the cloud holds an older pair or a 0, that one wins, and the card comes again while the evidence holds.
- A row without a job answer has an empty first part; the first Save in Edit Profile writes a default job, and the correction rests from then on.
- Older builds keep the keys and work out the formula's calories; only testers have such a build. After its update such a phone holds the pair beside the formula's numbers, and `keepCorrectedTargets` takes those for its own until a weigh-in past the band or a Save (code review, F4). A phone with its own numbers keeps them; an empty phone takes the cloud's calories as they are until its next weigh-in or Save, as the first sign-in does for everybody.
- Two phones of one user can show calories a few kcal apart, each worked out on the weight its own targets stand on, until a weigh-in moves both. An uncorrected user's phones agree at the next start instead.
- A revert brings back the earlier pair, not a photograph of the numbers: what the user changed since (days, weight, goal) stays changed.
- The screen fallback reads the raw body fat (as today), the derivation the one after the switch; the fallback runs only when a stored number is missing.
- With a number stored, more training days move the target only at the edge of the cap. The next correction is learned on the new days.

## Tests (each red before the code)

- `test/core/burn_correction_rule_test.dart`: every odd value (null, text, NaN, 7.6, 20.4, 20.6, -300, a bool, a basis with two parts, with an unknown level, with an empty job); in force over every job answer, none, and one the server made up; the push entries.
- `test/profile/burn_correction_patch_test.dart`: +8, -8, 20, -20 by hand; at the floor (`floorHeld`, the pair stored) and at 5,000; fat and carbs move, protein only through its 40% cap; the table 3 / 4 / 6 days for -1, -10, +20 against the cap, and a new accept possible in every cell; first body fat, body fat removed, 0 and 75, the body-fat switch, a job change and back; a revert with the old pair: days change, accept, revert gives the old six numbers; accept, days change, revert gives the old pair worked out for the new days; the weight basis stays, and a profile without one; a level `heavy`; refused values; nothing to do.
- `target_inputs_characterisation_test.dart` and its 511 pinned cells unchanged; the two keys under both policies in the patch test; `profile_target_recompute_test.dart` (its loop at 160 sets every watched key to `__CHANGED__`: for these two it sets a real pair; the helper is not loosened); the dialog's comparison in the same file; `bootstrapper_profile_merge_recompute_test.dart`; `weigh_in_target_refresh_test.dart` (a weigh-in keeps the pair); `athlete_state_registry_test.dart` (the two keys in both lists, one reader of them).
- `test/contracts/burn_correction_writer_to_reader_test.dart` (Hive): set → pair and targets in one write and in the notifier's state → the push's payload → a restore into an empty box gives the same targets → 0 → the payload holds 0 → a restore over it stays 0; a cloud row with the same pair and the formula's calories (the phone's numbers stay, at both merges, and not with the kill switch); an accept made offline against a cloud with null, 0 and an older pair; a cloud 0 on a phone without the key recomputes nothing and is stored; the target history after an accept and its revert; a job answer changed by the server; the coach's goal switch, a weigh-in and Edit Profile keep it; `expected` that no longer fits; an owner change in between; two calls in one stretch.
- `test/contracts/goal_drift_floor_behavioral_test.dart`; the push payload pins through the pure function (the stub server's schema check knows the columns only after the apply); `blast_radius_sync_engine_platform_test.dart` (the new rule file); `burn_correction_migration_pin_test.dart` (the two CHECKs are the client's two bounds).

## Docs in the same commit

`athlete-state.md` (targets row, a row for the correction), `docs/sot_registry.yaml` (concept `burn_correction`), naming (burn correction, basis), blast radius (rule file platform, `burn_correction.dart` account), profile and services CLAUDE.md, `docs/architecture/sync.md`, `docs/reference/database-schema.md`, ADR-0012, functionality flow, the design's AS4a, OI-706, the diagnose doc of the goal drift, the plan-review record.

## Review log

**Seat A (code), v1: changes needed**, 0 P0, 4 P1, 5 P2, 3 P3. **Seat B (the numbers and the user), v1: changes needed**, 0 P0, 0 P1, 5 P2, 5 P3. Both broke the reset of v1's D3 (A4, B2, B3: a restore is such a write, the server changes the answer alone, the preview runs first, and for training days it is the worst choice). v2: the basis is stored and the derivation decides, so no write needs a rule. Also taken: the rule file at platform tier (F1), values and not the map (F2), an integer column (F3), absent and 0 are one (F5), the write through the notifier (F6), the stored weight basis (F7), the draft process (F8), the pair that does not fit (P3-8), the goal-drift sentence (P2-3), before, after and `expected` (B7), the false claims of v1's list (F11, P3-7).

**Seat C (fresh, round 2, v2): changes needed**, 0 P0, 1 P1, 4 P2, 7 P3; every claim checked against the code before it was taken. v3: the cap holds against today's formula (F1); a `katch` basis without a usable body fat keeps its percent, one predicate for body fat (F2); the tests that go red are named and a damaged value has a rule (F3); both merges, and in place of a third recompute the phone keeps its own numbers, because `targets_basis_weight_kg` never leaves the phone and a recompute would move an accepted number by up to 31 kcal (F4); a revert with the old pair, `was`, `floorHeld`, `formulaTdeeFor` (F5); unrounded throughout (F6); writer and reader accept the same (F7); the goal-drift cases and its own commit (F8, F12); the job answer from the chat in the ADR and the limits (F9); the wording of the patch (F10); the order of the tests (F11). F11's choice, the migration only with 4a-4: not taken, the push names the columns and the schema gate wants them live before the merge.
**Confirming pass by seat C on v3: converged after seven mechanical fixes** (no P0, P1, P2), all folded here: the clamp with an unusable `bmr`; what stays rounded; the spec of `keepCorrectedTargets`; the outcome of the setter and what `expected` compares; the revert's two orders; two phones a few kcal apart; what `floorHeld` means.
