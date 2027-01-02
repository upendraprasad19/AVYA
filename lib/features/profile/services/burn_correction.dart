// AS4a-3 (OI-706), plan docs/plans/athlete-state-as4a3-burn-correction-input.md,
// D3: what storing a burn correction changes. Pure: the card that offers one
// (AS4a-4) shows this function's numbers, and `UserProfileNotifier
// .setBurnCorrection` writes its patch, so the promise is what is stored.

import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart';

import 'profile_target_recompute.dart';

/// [caloriesBefore]: the stored target, null without one. [was]: the correction
/// before, null for none; a revert hands its `pct` and `basis` back. [floorHeld]:
/// the least the app plans decides [caloriesAfter], so the correction moves the
/// burn and not the target. An empty [patch]: all of it is stored already.
typedef BurnCorrectionChange = ({
  int? caloriesBefore,
  int caloriesAfter,
  BurnCorrection? was,
  bool floorHeld,
  Map<String, dynamic> patch,
});

/// What became of [UserProfileNotifier.setBurnCorrection].
enum BurnCorrectionWrite {
  written,

  /// Stored already.
  unchanged,

  /// Another correction than the caller saw is stored by now.
  changedSince,

  /// A value or a basis that is not allowed, or a profile the formula has no
  /// answer for.
  refused,

  /// The account changed.
  otherUser,
}

/// What the stored targets of [profile] are worked out from: its answers, with
/// the weight the targets stand on. A profile without that key stands on its
/// current weight.
TargetInputs? inputsOfStoredTargets(
  Map<String, dynamic> profile, {
  required DateTime now,
  required bool bodyFatCalcDisabled,
}) {
  final standsOn = profile[kTargetsBasisWeightKey];
  return targetInputsFromProfile(
    {
      ...profile,
      if (standsOn is num && standsOn.isFinite && standsOn > 0)
        'current_weight_kg': standsOn,
    },
    now: now,
    policy: ProfileTargetPolicy.derivation,
    bodyFatCalcDisabled: bodyFatCalcDisabled,
  );
}

/// How far the burn the targets of [inputs] are made for lies from the formula's
/// of today, as a share of it. 0 without a correction in force. It can differ
/// from the stored percent: the correction keeps its kcal while the formula
/// moves with the answers, up to its bound.
double burnShareInForce(TargetInputs inputs) {
  final formula = inputs.burn == null ? null : formulaTdeeFor(inputs);
  return formula == null ? 0 : targetsFor(inputs).tdee / formula - 1;
}

/// The change [pct] makes to [profile]; null when it is refused. 0 is back to
/// the formula. [basis] null: learned on today's answers. With one (a revert)
/// the pair is written word for word.
///
/// The numbers are worked out for the weight the stored targets stand on, so an
/// accept moves them by the correction and by nothing else.
BurnCorrectionChange? burnCorrectionPatch(
  Map<String, dynamic> profile,
  int pct, {
  String? basis,
  required DateTime now,
  required bool bodyFatCalcDisabled,
}) {
  TargetInputs? inputsWith(Map<String, dynamic> pair) => inputsOfStoredTargets(
      {...profile, ...pair},
      now: now, bodyFatCalcDisabled: bodyFatCalcDisabled);

  final today = inputsWith(const {});
  if (today == null || formulaTdeeFor(today) == null) return null;
  final pair = <String, dynamic>{
    kBurnCorrectionPctKey: pct,
    if (pct != 0)
      kBurnCorrectionBasisKey: basis ??
          burnCorrectionBasis(
            lifestyle: profile['lifestyle_activity'] as String?,
            activityLevel: today.activityLevel,
            katch: BmrCalculator.usableBodyFat(today.bodyFatPercent),
          ),
  };
  // Nothing is written that would not be read back.
  if (pct != 0 &&
      storedBurnCorrection(pct, pair[kBurnCorrectionBasisKey]) == null) {
    return null;
  }

  final targets = targetsFor(inputsWith(pair)!);
  final numbers = targets.toMap();
  final patch = <String, dynamic>{
    ...pair,
    for (final k in correctedTargetKeys) k: numbers[k],
  };
  final same = !burnCorrectionDiffers(profile, {...profile, ...pair}) &&
      correctedTargetKeys.every((k) => profile[k] == patch[k]);
  final stored = profile['daily_calories'];
  return (
    caloriesBefore: stored is num && stored.isFinite ? stored.round() : null,
    caloriesAfter: targets.dailyCalories,
    was: storedBurnCorrection(
        profile[kBurnCorrectionPctKey], profile[kBurnCorrectionBasisKey]),
    floorHeld: targets.floorHeld,
    patch: same ? const {} : patch,
  );
}
