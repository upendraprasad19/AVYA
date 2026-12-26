import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart';

/// The weight (kg) the stored calorie / protein targets were last built from (goal-change-targets
/// B2). Local only: never pushed (the push whitelist is explicit) and not a derivation input.
const String kTargetsBasisWeightKey = 'targets_basis_weight_kg';

/// The profile keys the derivation READS. Exposed so callers can ask the one
/// question that decides whether a recompute is warranted at all: did anything
/// this calculation depends on actually change?
///
/// ⚠ This list is the recompute's own input contract. The reads themselves
/// live in `_derivationInputs` (`lib/core/utils/target_inputs.dart`, the
/// `ProfileTargetPolicy.derivation` rules; moved there by OI-702). Adding a
/// `profile[...]` read THERE without adding the key here makes the restore
/// gate blind to it, and the derived set silently stops tracking that input.
/// Pinned both ways: `profile_target_recompute_test.dart` (each key here moves
/// the gate) and `athlete_state_registry_test.dart` (the derivation reads
/// exactly these keys, by literal key only).
const List<String> derivedTargetInputKeys = <String>[
  'current_weight_kg',
  'height_cm',
  'date_of_birth',
  'gender',
  'primary_goal',
  'lifestyle_activity',
  'days_per_week',
  'pace_preference',
  'target_weight_kg',
  'body_fat_percent',
  'activity_level',
  kBurnCorrectionPctKey,
  kBurnCorrectionBasisKey,
];

/// The calorie numbers a burn correction moves. Not the BMR, the activity level
/// or the water, which do not depend on it.
const List<String> correctedTargetKeys = <String>[
  'tdee',
  'daily_calories',
  'protein_grams',
  'carb_grams',
  'carbs_grams',
  'fat_grams',
];

/// True when [after] differs from [before] on any key the derivation reads.
///
/// This is what keeps the restore recompute NARROW, and it is load-bearing for
/// a founder-locked decision, not merely an optimisation.
/// `body_fat_default_healer.dart:28` states: *"NO `daily_calories` recompute
/// (founder-locked: no silent backfill)"* — the healer deliberately nulls a
/// fabricated `body_fat_percent` and leaves the calorie target alone, because
/// silently moving someone's daily calorie goal with no action on their part is
/// worse than leaving a slightly-wrong number in place.
///
/// A blanket recompute-on-every-restore would have overridden that decision
/// through a different door. It does not, because the healer clears the CLOUD
/// column first and then the local one — so by the next restore both sides are
/// null, the merge changes nothing, and no recompute fires. The lock is
/// honoured structurally rather than by a special case for body fat.
bool derivedTargetInputsChanged(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  for (final k in derivedTargetInputKeys) {
    if (_burnKeys.contains(k)) continue;
    if (before[k] != after[k]) return true;
  }
  // One question for the two: absent and 0 are the same correction, so a phone
  // without the key that reads a cloud 0 has no reason to recompute.
  return burnCorrectionDiffers(before, after);
}

const Set<String> _burnKeys = {kBurnCorrectionPctKey, kBurnCorrectionBasisKey};

/// AS4a-3: what a merge of the cloud row must put back when it changed NO input
/// ([derivedTargetInputsChanged] or its dialog twin said so) and a correction
/// is in force: the phone's own calorie numbers. They already are the
/// derivation of those very inputs, on the weight they stand on
/// ([kTargetsBasisWeightKey], which never leaves the phone). The cloud's can be
/// older, or a device's that does not know the correction, and would undo what
/// the user accepted. Empty for everybody without a correction.
Map<String, dynamic> keepCorrectedTargets(
  Map<String, dynamic> before,
  Map<String, dynamic> merged,
) {
  final burn = burnCorrectionInForce(
    storedBurnCorrection(
        merged[kBurnCorrectionPctKey], merged[kBurnCorrectionBasisKey]),
    lifestyle: merged['lifestyle_activity'],
  );
  if (burn == null) return const {};
  return {
    for (final k in correctedTargetKeys)
      if (before[k] != null) k: before[k],
  };
}

/// Recomputes the DERIVED half of the profile map from its INPUT half (OI-150).
///
/// The profile splits cleanly into inputs the user supplies (weight, height,
/// date of birth, gender, goal, lifestyle, days/week) and values COMPUTED from
/// them (`bmr`, `tdee`, `daily_calories`, `protein_grams`, `carbs_grams`,
/// `fat_grams`, `activity_level`, `water_target_ml`).
///
/// `_restoreUserProfile` merges cloud over local per key with no guard of any
/// kind, so it can take cloud's weight while keeping the phone's calorie
/// target — leaving a target computed from a weight that is no longer in the
/// map. Rather than versioning the profile (it has no client-written version
/// stamp; `updated_at` is server-set and absent from the 34-field client
/// payload), merge the inputs and RECOMPUTE the outputs. Nothing is left to
/// keep consistent because consistency is regenerated.
///
/// `ProfileProvider.recalculateTargets` delegates here rather than repeating
/// the derivation — it previously lived in the provider AND was mirrored again
/// in `profile_edit_recompute_consistency_test.dart`, and a third copy on the
/// restore path is the drift class this repo tracks (debugging skill §2.53).
///
/// The INPUT rules of this site (which keys are required, the age rule, the
/// activity rule, the body-fat switch) live in
/// `lib/core/utils/target_inputs.dart` as `ProfileTargetPolicy.derivation`,
/// and the formula is reached through `targetsFor`, its only caller in lib/
/// (AS1a, OI-702). The screen fallback and onboarding's preview/commit pair
/// reach the formula the same way under their own input rules; the
/// differences between the sites are listed in
/// `docs/architecture/athlete-state.md`. This one is canonical for the EDIT
/// and RESTORE paths.
///
/// Returns `null` when the inputs are incomplete. Callers must then leave the
/// map untouched rather than writing partial or invented values.
///
/// ⚠ `bodyFatPercent` is passed through NULLABLE and is NEVER defaulted.
/// Diagnose `c3f2d8`: a `?? 18.0` here fed a fabricated body-fat into every
/// skip-user's Katch-McArdle calculation, and `body_fat_default_healer.dart`
/// exists to undo it.
Map<String, dynamic>? recomputeDerivedTargets(
  Map<String, dynamic> profile, {
  required DateTime now,
  bool bodyFatCalcDisabled = false,
}) {
  final inputs = targetInputsFromProfile(
    profile,
    now: now,
    policy: ProfileTargetPolicy.derivation,
    bodyFatCalcDisabled: bodyFatCalcDisabled,
  );
  if (inputs == null) return null;

  final targets = targetsFor(inputs);

  return <String, dynamic>{
    ...targets.toMap(),
    'activity_level': inputs.activityLevel,
    // B2: the weight these targets were computed from, in the SAME write as the targets.
    kTargetsBasisWeightKey: inputs.weightKg,
    // N3 (review round 2): `water_target_ml` is the EIGHTH derived field —
    // computed from weight / gender / lifestyle_activity (a rest day's number),
    // all of which are inputs above — and the per-key merge could leave it beside a
    // weight it was not computed from, exactly like the macros.
    //
    // Local impact is nil because `WaterTargetService.numbers()`
    // recomputes at read time and never reads the stored value; what goes
    // stale is the CLOUD mirror (nothing reads it today). A
    // user-set override lives under a separate key and is unaffected.
    'water_target_ml': WaterTargetService.computeFromProfile(profile),
  };
}
