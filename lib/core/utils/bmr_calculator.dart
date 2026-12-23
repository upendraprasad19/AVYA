import 'dart:math' as math;

import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/fitness_goals.dart';

/// Hybrid BMR calculator: Katch-McArdle when body fat % is available,
/// Mifflin-St Jeor otherwise.
///
/// Katch-McArdle: BMR = 370 + (21.6 x lean_mass_kg)
///   where lean_mass = weight_kg x (1 - body_fat_pct / 100)
///
/// Mifflin-St Jeor:
///   Male:   BMR = (10 x weight_kg) + (6.25 x height_cm) - (5 x age) + 5
///   Female: BMR = (10 x weight_kg) + (6.25 x height_cm) - (5 x age) - 161
///
/// TDEE = BMR x activity multiplier
class BmrCalculator {
  BmrCalculator._();

  /// Universal calibration offsets applied to all users.
  ///
  /// The Mifflin-St Jeor formula tends to overestimate for the app's target
  /// demographic (young Indian professionals with predominantly sedentary
  /// lifestyles). These flat deductions correct for that bias app-wide.
  /// Change only here — both [calculateBmr] and [calculateTdee] apply them.
  static const int _bmrOffset = -50;
  static const int _tdeeOffset = -100;

  /// Bug #24 — Pace preference → weekly body-weight change rate.
  /// Applied in both directions (deficit for lose_fat, surplus for build_muscle).
  /// Clamped to 1% BW/week max regardless of pace (medical upper bound).
  static const Map<String, double> _paceRates = {
    'slow': 0.0025,       // 0.25% BW/week
    'balanced': 0.005,    // 0.5% BW/week — evidence-based sweet spot
    'aggressive': 0.0075, // 0.75% BW/week — near upper safe limit
  };
  static const double _paceMaxRate = 0.01; // 1% BW/week hard clamp

  /// What a kilogram of body weight holds (Atwater, conservative). The one home
  /// of the number: the pace's deficit here, the daily burn from the logs
  /// (`daily_burn.dart`).
  static const double kcalPerKgBodyWeight = 7700;

  /// The least the app ever plans a day: 1,500 for a man, 1,200 for anyone else.
  static double calorieFloorOf(String? gender) =>
      gender?.toLowerCase() == 'male' ? 1500 : 1200;

  /// Resolves a TDEE activity level from lifestyle + weekly training frequency.
  ///
  /// More accurate than mapping training days alone. A desk-job engineer who
  /// trains 4x/week is "moderate", but a construction worker training 4x/week
  /// is "very_active". This function combines both signals.
  ///
  /// - [lifestyle]: "desk_job" | "lightly_active" | "very_active_job"
  /// - [daysPerWeek]: 3 | 4 | 5 | 6
  static String resolveActivityLevel(String lifestyle, int daysPerWeek) {
    switch (lifestyle) {
      case 'very_active_job':
        // Physical job already saturates the ceiling regardless of training.
        return 'very_active';
      case 'lightly_active':
        if (daysPerWeek <= 3) return 'moderate';
        if (daysPerWeek <= 5) return 'active';
        return 'very_active';
      case 'desk_job':
      default:
        if (daysPerWeek <= 3) return 'light';
        if (daysPerWeek <= 5) return 'moderate';
        return 'active';
    }
  }

  /// Maps the stats-screen `activity_level` (4 pills: sedentary/light/moderate/
  /// heavy) to the plan-engine `lifestyle_activity` bucket (desk_job/
  /// lightly_active/very_active_job). SINGLE SOURCE for this 1:1 mapping —
  /// onboarding's PREVIEW (plan_screen._computeTargets) AND COMMIT
  /// (_onReportForDuty → completeOnboarding) both call it, so the preview
  /// calories cannot drift from the saved daily_calories. Obs#6 / f1b6d4 (the
  /// Hermes E-pass caught the preview reading a never-written `lifestyle_activity`
  /// key while the commit derived the value here).
  static String lifestyleFromActivityLevel(String activityLevel) {
    switch (activityLevel) {
      case 'sedentary':
      case 'light':
        return 'desk_job';
      case 'moderate':
        return 'lightly_active';
      case 'heavy':
        return 'very_active_job';
      default:
        return 'desk_job';
    }
  }

  /// Unit 4 (d-bf) — the body-fat value to feed [calculateTargets], honoring
  /// the `disable_bodyfat_calc` kill-switch. Returns null (→ Mifflin-St Jeor)
  /// when [disabled] is true OR [bodyFatPercent] is null. SINGLE SOURCE for the
  /// onboarding PREVIEW (`plan_screen._computeTargets`) AND COMMIT
  /// (`onboarding_provider.completeOnboarding`) — both call this, so the
  /// preview calories cannot drift from the saved daily_calories. Pure (no Hive
  /// dependency: the caller reads the flag and passes [disabled]) so the
  /// flag-gating is behaviorally testable. Caller computes
  /// `disabled = configBox.get('disable_bodyfat_calc') == true`.
  static double? bodyFatForCalc(double? bodyFatPercent, {required bool disabled}) {
    if (disabled) return null;
    return bodyFatPercent;
  }

  /// Whether the formula can use [bodyFatPercent]: Katch-McArdle when it can,
  /// Mifflin-St Jeor when it cannot.
  static bool usableBodyFat(double? bodyFatPercent) =>
      bodyFatPercent != null && bodyFatPercent > 0 && bodyFatPercent < 70;

  /// Activity level multipliers.
  static const Map<String, double> activityMultipliers = {
    'sedentary': 1.2,
    'light': 1.375,
    'moderate': 1.55,
    'active': 1.725,
    'very_active': 1.9,
  };

  /// Calculates Basal Metabolic Rate.
  ///
  /// When [bodyFatPercent] is provided (and valid 1-69%), uses Katch-McArdle
  /// formula based on lean body mass (gender-neutral, more accurate).
  /// Otherwise falls back to Mifflin-St Jeor.
  ///
  /// The [_bmrOffset] (-50 kcal) is applied in both formulas.
  ///
  /// Returns BMR in kcal/day (rounded to nearest integer).
  static double calculateBmr({
    required double weightKg,
    required double heightCm,
    required int age,
    required String gender,
    double? bodyFatPercent,
  }) {
    // Guard against unrealistic inputs that would produce invalid BMR.
    if (weightKg <= 0 || weightKg > 500 ||
        heightCm <= 0 || heightCm > 300 ||
        age <= 0 || age > 120) {
      return 0;
    }

    double raw;
    if (usableBodyFat(bodyFatPercent)) {
      // Katch-McArdle: gender-neutral, based on lean mass.
      final leanMass = weightKg * (1 - bodyFatPercent! / 100);
      raw = 370 + (21.6 * leanMass);
    } else {
      // Mifflin-St Jeor: uses gender, height, age.
      final base = (10 * weightKg) + (6.25 * heightCm) - (5 * age);
      raw = gender.toLowerCase() == 'male' ? base + 5 : base - 161;
    }

    return (raw + _bmrOffset).roundToDouble();
  }

  /// Calculates Total Daily Energy Expenditure.
  ///
  /// TDEE = BMR x activity multiplier.
  ///
  /// - [activityLevel]: One of "sedentary", "light", "moderate",
  ///   "active", "very_active".
  ///
  /// Returns TDEE in kcal/day (rounded to nearest integer).
  static double calculateTdee({
    required double weightKg,
    required double heightCm,
    required int age,
    required String gender,
    required String activityLevel,
    double? bodyFatPercent,
  }) {
    return _tdeeOf(
      calculateBmr(
        weightKg: weightKg,
        heightCm: heightCm,
        age: age,
        gender: gender,
        bodyFatPercent: bodyFatPercent,
      ),
      activityLevel,
    ).roundToDouble();
  }

  static double _tdeeOf(double bmr, String activityLevel) =>
      bmr * (activityMultipliers[activityLevel] ?? 1.2) + _tdeeOffset;

  /// The burn [calculateTargets] plans with, unrounded; null where the formula
  /// has no BMR for these numbers.
  static double? formulaTdee({
    required double weightKg,
    required double heightCm,
    required int age,
    required String gender,
    required String activityLevel,
    double? bodyFatPercent,
  }) {
    final bmr = calculateBmr(
      weightKg: weightKg,
      heightCm: heightCm,
      age: age,
      gender: gender,
      bodyFatPercent: bodyFatPercent,
    );
    final tdee = _tdeeOf(bmr, activityLevel);
    return bmr > 0 && tdee > 0 ? tdee : null;
  }

  /// Returns a full breakdown: BMR, TDEE, and macros based on goal.
  ///
  /// - [goal]: "build_muscle" | "lose_fat" | "general_fitness" | "strength"
  /// - [targetWeightKg]: When provided and the goal is "lose_fat" with a target
  ///   below the current weight, the protein base is the HIGHER of the target
  ///   weight and 90 % of the current weight (a Cut keeps lean mass, so a far
  ///   target must not starve it; goal-change-targets B1). Other goals ignore it.
  /// - [tdeeKcal]: the burn to plan with in place of the formula's (AS4a-3: the
  ///   user's own correction, `targetsFor`). The BMR stays the formula's.
  static NutritionTargets calculateTargets({
    required double weightKg,
    required double heightCm,
    required int age,
    required String gender,
    required String activityLevel,
    required String goal,
    required String pacePreference, // Bug #24 — new required arg
    double? targetWeightKg,
    double? bodyFatPercent,
    double? tdeeKcal,
  }) {
    final bmr = calculateBmr(
      weightKg: weightKg,
      heightCm: heightCm,
      age: age,
      gender: gender,
      bodyFatPercent: bodyFatPercent,
    );

    final tdee = tdeeKcal ?? _tdeeOf(bmr, activityLevel);

    // Bug #24 — Back-compute daily kcal delta from pace-based weekly rate.
    // weekly_kg_delta = current_weight × pace_rate (clamped to 1% BW max)
    // daily_kcal_delta = weekly_kg_delta × 7700 / 7
    final rawPaceRate = _paceRates[pacePreference] ?? _paceRates['balanced']!;
    final paceRate = rawPaceRate.clamp(0.0, _paceMaxRate);
    final weeklyKgDelta = weightKg * paceRate;
    final dailyKcalDelta = (weeklyKgDelta * kcalPerKgBodyWeight) / 7;

    // Goal-specific targets come from the canonical FitnessGoals SoT — no
    // `default` fallthrough (the F19 bug: 'recompose' silently hit maintenance
    // calories + 1.6 protein here). dailyCalories = tdee + deltaMult × pace delta.
    final goalSpec = FitnessGoals.of(goal);
    double dailyCalories = tdee + (goalSpec.deltaMult * dailyKcalDelta);
    final double proteinPerKg = goalSpec.proteinPerKg;
    final double fatPercentage = goalSpec.fatPercentage;

    final floor = calorieFloorOf(gender);
    final floorHeld = dailyCalories < floor;
    dailyCalories = dailyCalories.clamp(floor, 5000);

    // For lose_fat with a target below the current weight the base is the
    // higher of the target and 90 % of the current weight: an overweight user
    // is not given an inflated figure, and a user far from the target is not
    // given less than a Cut needs to keep lean mass (goal-change-targets B1).
    final proteinBaseKg = (goal == 'lose_fat' &&
            targetWeightKg != null &&
            targetWeightKg > 0 &&
            targetWeightKg < weightKg)
        ? math.max(targetWeightKg, weightKg * 0.9)
        : weightKg;

    // Cap protein so it never exceeds 40% of daily calories.
    // This prevents impossible macro splits when BMR inputs were out of range
    // (e.g. extremely high weight against a calories-clamped minimum).
    final rawProteinGrams = (proteinBaseKg * proteinPerKg).round();
    final maxProteinGrams = (dailyCalories * 0.40 / 4).round().clamp(50, 9999);
    final proteinGrams = rawProteinGrams.clamp(50, maxProteinGrams);

    final fatGrams = (dailyCalories * fatPercentage / 9).round();
    final proteinCalories = proteinGrams * 4;
    final fatCalories = fatGrams * 9;
    final carbCalories = dailyCalories - proteinCalories - fatCalories;
    final carbGrams = (carbCalories / 4).round();

    return NutritionTargets(
      bmr: bmr.round(),
      tdee: tdee.round(),
      dailyCalories: dailyCalories.round(),
      proteinGrams: proteinGrams,
      carbGrams: carbGrams.clamp(50, 800),
      fatGrams: fatGrams,
      floorHeld: floorHeld,
    );
  }

  /// Diet plan Unit 3a (docs/plans/diet-strategy.md §3.2): the carb and fat
  /// split for a non-Balanced diet strategy. Calories and protein are inputs
  /// and never change; fat is the remainder after protein and the capped
  /// carbs.
  ///
  /// - Low carb: carbs `clamp(round(0.20 * kcal / 4), 75, 150)`.
  /// - Keto: carbs `clamp(round(0.05 * kcal / 4), 20, 50)`.
  /// - Both: carbs never exceed [balancedCarbs] (Low carb's floor of 75 g sits
  ///   above Balanced's own floor of 50 g); fat
  ///   `max(0, round((kcal - 4P - 4C) / 9))`.
  ///
  /// Balanced is NOT computed here: the stored targets already are Balanced
  /// and are shown unchanged, so a Balanced call is a programming error.
  static ({int carbGrams, int fatGrams}) macroSplit({
    required double dailyCalories,
    required double proteinGrams,
    required double balancedCarbs,
    required DietStrategy strategy,
  }) {
    final int strategyCarbs;
    switch (strategy) {
      case DietStrategy.balanced:
        throw ArgumentError.value(
          strategy,
          'strategy',
          'Balanced targets are the stored targets; macroSplit is for '
              'low_carb and keto only',
        );
      case DietStrategy.lowCarb:
        strategyCarbs = (0.20 * dailyCalories / 4).round().clamp(75, 150);
      case DietStrategy.keto:
        strategyCarbs = (0.05 * dailyCalories / 4).round().clamp(20, 50);
    }
    final balancedCap = balancedCarbs.round();
    final carbGrams =
        strategyCarbs < balancedCap ? strategyCarbs : balancedCap;
    final fatRaw =
        ((dailyCalories - 4 * proteinGrams - 4 * carbGrams) / 9).round();
    return (carbGrams: carbGrams, fatGrams: fatRaw < 0 ? 0 : fatRaw);
  }

  /// Bug #24 — Project when the user will reach `targetKg` at their current
  /// `pacePreference`. Returns weeks + projected date.
  ///
  /// Edge cases:
  /// - the chosen pace applies at every distance (goal-change-targets B1: the
  ///   old forced-slow rule within 2 kg made the projection disagree with the
  ///   calorie target); the result is never under one week.
  /// - current == target → 0 weeks (caller should hide projection).
  /// - weeks > 104 (2 years) → caller renders as ">2 years".
  static ({double weeks, DateTime date}) projectGoalDate({
    required double currentKg,
    required double targetKg,
    required String pacePreference,
  }) {
    final gap = (currentKg - targetKg).abs();
    if (gap == 0) {
      return (weeks: 0.0, date: DateTime.now());
    }

    final rate = (_paceRates[pacePreference] ?? _paceRates['balanced']!)
        .clamp(0.0, _paceMaxRate);
    final weeklyKg = currentKg * rate;
    final weeks = math.max(1.0, gap / weeklyKg);
    return (
      weeks: weeks,
      date: DateTime.now().add(Duration(days: (weeks * 7).round())),
    );
  }
}

/// Holds calculated nutrition targets.
class NutritionTargets {
  final int bmr;
  final int tdee;
  final int dailyCalories;
  final int proteinGrams;
  final int carbGrams;
  final int fatGrams;

  /// True when the least the app plans raised [dailyCalories]: the goal's own
  /// pace asks for less. Not part of [toMap]: nothing stores it.
  final bool floorHeld;

  const NutritionTargets({
    required this.bmr,
    required this.tdee,
    required this.dailyCalories,
    required this.proteinGrams,
    required this.carbGrams,
    required this.fatGrams,
    this.floorHeld = false,
  });

  Map<String, dynamic> toMap() => {
        'bmr': bmr,
        'tdee': tdee,
        'daily_calories': dailyCalories,
        'protein_grams': proteinGrams,
        // OBS-11 dual-name: emit BOTH the singular (legacy Hive readers) and
        // the plural `carbs_grams` (Supabase column + restore writer) so a
        // write-back never re-creates the single-spelling drift.
        'carb_grams': carbGrams,
        'carbs_grams': carbGrams,
        'fat_grams': fatGrams,
      };

  @override
  String toString() =>
      'NutritionTargets(bmr: $bmr, tdee: $tdee, calories: $dailyCalories, '
      'protein: ${proteinGrams}g, carbs: ${carbGrams}g, fat: ${fatGrams}g)';
}
