// The ONE way into the calorie formula (AS1a, OI-702; registry
// docs/architecture/athlete-state.md).
//
// `BmrCalculator.calculateTargets` has exactly one caller in lib/: [targetsFor]
// below. Every site that derives targets builds a [TargetInputs] and calls it,
// so an input the formula gains later (the learned burn correction of the
// athlete-state programme) enters in one place.
//
// [targetInputsFromProfile] is the adapter for the two sites that start from a
// stored profile map. The two sites do NOT follow the same rules, and this
// file does not make them agree: each policy is the site's own statements,
// moved here word for word (same casts, same order, same lazy reads), so each
// returns null and throws exactly where it did before. The differences are
// listed in docs/architecture/athlete-state.md and owned by their own OI.
// test/contracts/target_inputs_characterisation_test.dart pins both policies
// cell by cell; do not "tidy" one policy toward the other without it.
//
// Pure: no Hive, no Riverpod, no clock (the caller passes `now`).

import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';

/// The nine arguments of the calorie formula, and the user's own correction of
/// its burn while that is in force (AS4a-3).
class TargetInputs {
  const TargetInputs({
    required this.weightKg,
    required this.heightCm,
    required this.age,
    required this.gender,
    required this.activityLevel,
    required this.goal,
    required this.pacePreference,
    this.targetWeightKg,
    this.bodyFatPercent,
    this.burn,
  });

  final double weightKg;
  final double heightCm;
  final int age;
  final String gender;
  final String activityLevel;
  final String goal;
  final String pacePreference;
  final double? targetWeightKg;
  final double? bodyFatPercent;
  final BurnCorrection? burn;
}

/// The targets for [i]. The only caller of the formula in lib/
/// (test/contracts/athlete_state_registry_test.dart).
NutritionTargets targetsFor(TargetInputs i) {
  return BmrCalculator.calculateTargets(
    weightKg: i.weightKg,
    heightCm: i.heightCm,
    age: i.age,
    gender: i.gender,
    activityLevel: i.activityLevel,
    goal: i.goal,
    pacePreference: i.pacePreference,
    targetWeightKg: i.targetWeightKg,
    bodyFatPercent: i.bodyFatPercent,
    tdeeKcal: _correctedTdee(i),
  );
}

/// What the formula alone says [i] burns, unrounded; null where it has no
/// answer. The number a burn learned from the logs is compared with.
double? formulaTdeeFor(TargetInputs i) => BmrCalculator.formulaTdee(
      weightKg: i.weightKg,
      heightCm: i.heightCm,
      age: i.age,
      gender: i.gender,
      activityLevel: i.activityLevel,
      bodyFatPercent: i.bodyFatPercent,
    );

/// The burn [i]'s correction asks for, or null for the formula's own.
///
/// What was learned is this user's burn, not an error of one formula. So the
/// percent stands on the activity level and the base it was learned on: an
/// extra training day or a first body fat value does not move it by a whole
/// step of the formula. It never leaves today's formula by more than the cap.
double? _correctedTdee(TargetInputs i) {
  final burn = i.burn;
  if (burn == null) return null;
  final formula = formulaTdeeFor(i);
  final basis = BmrCalculator.formulaTdee(
    weightKg: i.weightKg,
    heightCm: i.heightCm,
    age: i.age,
    gender: i.gender,
    activityLevel: burn.activityLevel,
    // Without a body fat value the formula can use this is Mifflin's number.
    bodyFatPercent: burn.katch ? i.bodyFatPercent : null,
  );
  if (formula == null || basis == null) return null;
  const cap = kBurnCorrectionMaxPct / 100;
  return (basis * (1 + burn.pct / 100))
      .clamp(formula * (1 - cap), formula * (1 + cap));
}

/// Which site's rules [targetInputsFromProfile] applies.
enum ProfileTargetPolicy {
  /// `recomputeDerivedTargets`: the edit, weigh-in, goal-change and restore
  /// paths. Needs weight, height, date of birth, gender and goal; no usable
  /// age gives no result; activity is resolved from lifestyle + days; body fat
  /// honours the `disable_bodyfat_calc` switch.
  derivation,

  /// `resolveBaseMacroTargets`, only when the stored four-pack is missing.
  /// Needs weight and height above zero and a gender; the goal defaults; the
  /// stored activity level is used as it is; no usable age means 25; body fat
  /// and target weight are passed raw.
  screenFallback,
}

/// The formula's inputs read from a stored [profile] under [policy], or null
/// where that site gives no result. Throws where that site throws (a
/// wrong-typed stored value fails its `as` cast; two callers catch and record
/// it). [bodyFatCalcDisabled] is read by [ProfileTargetPolicy.derivation] only.
TargetInputs? targetInputsFromProfile(
  Map<String, dynamic> profile, {
  required DateTime now,
  required ProfileTargetPolicy policy,
  bool bodyFatCalcDisabled = false,
}) {
  switch (policy) {
    case ProfileTargetPolicy.derivation:
      return _derivationInputs(profile, now, bodyFatCalcDisabled);
    case ProfileTargetPolicy.screenFallback:
      return _screenFallbackInputs(profile, now);
  }
}

// ⚠ Every `profile['key']` read below must be listed in
// `derivedTargetInputKeys` (profile_target_recompute.dart): that list is what
// the restore path's `derivedTargetInputsChanged` gate watches, so a key read
// here and missing there is an input whose change never triggers a recompute.
// test/contracts/athlete_state_registry_test.dart holds the two sets equal.
TargetInputs? _derivationInputs(
  Map<String, dynamic> profile,
  DateTime now,
  bool bodyFatCalcDisabled,
) {
  final weight = (profile['current_weight_kg'] as num?)?.toDouble();
  final height = (profile['height_cm'] as num?)?.toDouble();
  final dob = profile['date_of_birth'] as String?;
  final gender = profile['gender'] as String?;
  final goal = profile['primary_goal'] as String?;

  if (weight == null ||
      height == null ||
      dob == null ||
      gender == null ||
      goal == null) {
    return null;
  }

  // CALENDAR age, the app's one age rule (OI-692, age_years.dart): the same
  // number onboarding and every target site computes. No usable age (an
  // unreadable date, under one year, implausibly old) skips the recompute.
  final age = ageYearsOn(dob, now);
  if (age == null || age <= 0) return null;

  // Prefer resolving from lifestyle + days (the current system) over the older
  // stored `activity_level` string, which the user picked directly.
  final lifestyle = profile['lifestyle_activity'] as String?;
  final days = (profile['days_per_week'] as num?)?.toInt() ?? 4;
  final resolvedActivity = lifestyle != null
      ? BmrCalculator.resolveActivityLevel(lifestyle, days)
      : (profile['activity_level'] as String? ?? 'moderate');

  final targetWeight = (profile['target_weight_kg'] as num?)?.toDouble();
  // Routed through the SHARED selector so the `disable_bodyfat_calc`
  // kill-switch reaches this path too. Without it the switch was
  // half-effective: Mifflin at onboarding, Katch-McArdle here, on the same
  // device — the exact preview-vs-saved drift that selector exists to prevent.
  //
  // ⚠ Body fat is passed through NULLABLE and is NEVER defaulted. Diagnose
  // `c3f2d8`: a `?? 18.0` here fed a fabricated body-fat into every skip-user's
  // Katch-McArdle calculation, and `body_fat_default_healer.dart` exists to
  // undo it.
  final bodyFat = BmrCalculator.bodyFatForCalc(
    (profile['body_fat_percent'] as num?)?.toDouble(),
    disabled: bodyFatCalcDisabled,
  );

  return TargetInputs(
    weightKg: weight,
    heightCm: height,
    age: age,
    gender: gender,
    activityLevel: resolvedActivity,
    goal: goal,
    pacePreference: (profile['pace_preference'] as String?) ?? 'balanced',
    targetWeightKg:
        targetWeight != null && targetWeight > 0 ? targetWeight : null,
    bodyFatPercent: bodyFat,
    burn: burnCorrectionInForce(
      storedBurnCorrection(
          profile['burn_correction_pct'], profile['burn_correction_basis']),
      lifestyle: lifestyle,
    ),
  );
}

TargetInputs? _screenFallbackInputs(Map<String, dynamic> profile, DateTime now) {
  final weightKg = (profile['current_weight_kg'] as num?)?.toDouble();
  final heightCm = (profile['height_cm'] as num?)?.toDouble();
  final gender = profile['gender'] as String?;
  if (weightKg != null &&
      weightKg > 0 &&
      heightCm != null &&
      heightCm > 0 &&
      gender != null) {
    final goal = profile['primary_goal'] as String? ?? 'general_fitness';
    final activityLevel = profile['activity_level'] as String? ?? 'moderate';
    final dob = profile['date_of_birth'] as String?;
    // OI-692: the app's one age rule; no usable age keeps the fallback 25.
    int age = 25;
    final ruleAge = ageYearsOn(dob, now);
    if (ruleAge != null && ruleAge > 0) age = ruleAge;
    final bodyFat = (profile['body_fat_percent'] as num?)?.toDouble();
    return TargetInputs(
      weightKg: weightKg,
      heightCm: heightCm,
      age: age,
      gender: gender,
      activityLevel: activityLevel,
      goal: goal,
      pacePreference: (profile['pace_preference'] as String?) ?? 'balanced',
      bodyFatPercent: bodyFat,
      targetWeightKg: (profile['target_weight_kg'] as num?)?.toDouble(),
      burn: burnCorrectionInForce(
        storedBurnCorrection(
            profile['burn_correction_pct'], profile['burn_correction_basis']),
        lifestyle: profile['lifestyle_activity'],
      ),
    );
  }
  return null;
}

/// The burn the stored targets of [profile] were made with, to the nearest
/// hundred, or null.
({int kcal, bool learned})? plannedBurnOf(Map<dynamic, dynamic> profile) {
  final tdee = profile['tdee'];
  if (tdee is! num || !tdee.isFinite || tdee <= 0) return null;
  final correction = storedBurnCorrection(
      profile['burn_correction_pct'], profile['burn_correction_basis']);
  return (
    kcal: (tdee / 100).round() * 100,
    learned: burnCorrectionInForce(correction,
            lifestyle: profile['lifestyle_activity']) !=
        null,
  );
}
