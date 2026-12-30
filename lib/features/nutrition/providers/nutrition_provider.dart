import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'dart:async';
import 'dart:convert';
import 'package:icanbefitter/core/services/function_call_timeout.dart' show kFoodAiTimeoutCopy;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/water_sizes.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show customFoodLocked, customFoodServingUnit;
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/logged_amount_rules.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/saved_food_item.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/gateway_retry_plan.dart';
import 'package:icanbefitter/core/utils/meal_card_slot.dart';
import 'package:icanbefitter/core/utils/effective_macro_targets.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart';
import 'package:icanbefitter/core/utils/single_flight.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';
import '../services/meal_slot_inference.dart' show inferMealSlot;
import '../services/nutrition_history.dart' show parseDayKey, weekIndexOfDateKey;
import '../services/water_day.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show
        calendarWeekProvider,
        restoreCompletedTickProvider,
        todayStepsProvider;
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show subscriptionInfoProvider, userProfileProvider;
// OI-36 (2026-05-17) — home_provider import dropped. deleteFoodLog now
// delegates to NutritionWriteService.deleteLog which fires the canonical
// provider invalidation batch (including aiInsightProvider /
// nutritionSummaryProvider / recentFoodLogsProvider) via the
// onStateChanged hook wired in app.dart. No direct usage remains here.
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';

// ── Helpers ──────────────────────────────────────────────────────

/// The nutrition targets a screen shows, as the map this file's providers
/// use: `daily_calories`, `protein_grams`, `carb_grams`, `fat_grams`, plus
/// `'strategy_index'` when a non-Balanced diet strategy made the numbers
/// (absent = Balanced; read with `dietStrategyOfTargets`).
///
/// A thin adapter over [resolveNutritionTargets]
/// (`lib/core/utils/nutrition_targets_resolver.dart`), the ONE resolver Home,
/// the weekly cards, the History screen and the target history share: stored
/// pack, else the recompute from the profile's inputs, else the hard-coded
/// last resort; then the diet strategy (docs/plans/diet-strategy.md §3.3).
/// With [strategyEnabled] false the output is the Balanced pack.
Map<String, double> _resolveNutritionTargets(
  Map<String, dynamic>? profile, {
  bool strategyEnabled = false,
  bool pro = false,
}) =>
    nutritionTargetsMap(resolveNutritionTargets(profile,
        strategyEnabled: strategyEnabled, pro: pro));

/// [ResolvedTargets] as the provider map (see [_resolveNutritionTargets]).
Map<String, double> nutritionTargetsMap(ResolvedTargets t) => {
      'daily_calories': t.calories,
      'protein_grams': t.protein,
      'carb_grams': t.carbs,
      'fat_grams': t.fat,
      if (t.strategy != DietStrategy.balanced)
        'strategy_index': t.strategy.index.toDouble(),
    };

/// Diet plan Unit 3a: the Balanced pack the shown targets start from (the
/// stored four-pack, else the recompute from the profile's inputs), before
/// any strategy. Null when only the hard-coded defaults are left (the
/// strategy never applies to those). The Diet Plan selector's confirm dialog
/// previews from this same pack, so its OLD side equals the targets on screen.
MacroPack? resolveBaseMacroPack(Map<String, dynamic>? profile) {
  final base = resolveBaseMacroTargets(profile);
  if (base == null) return null;
  return (
    calories: base['daily_calories']!,
    protein: base['protein_grams']!,
    carbs: base['carb_grams']!,
    fat: base['fat_grams']!,
  );
}

/// @visibleForTesting alias for [_resolveNutritionTargets] — OBS-11 dual-name
/// (`carb_grams ?? carbs_grams`) contract test. Production code uses the
/// private function.
@visibleForTesting
Map<String, double> resolveNutritionTargetsForTest(
  Map<String, dynamic>? profile, {
  bool strategyEnabled = false,
  bool pro = false,
}) =>
    _resolveNutritionTargets(profile,
        strategyEnabled: strategyEnabled, pro: pro);

/// Diet plan Unit 3a (plan §3.3): the strategy inputs a targets provider
/// passes to [_resolveNutritionTargets]. ONLY when the flag is on does it
/// watch the PRO state and the restore tick, so a flag-off provider keeps
/// exactly its pre-3a dependency set.
({bool enabled, bool pro}) _watchDietStrategyInputs(Ref ref) {
  if (!DietStrategyFlags.enabled) return (enabled: false, pro: false);
  final pro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
  ref.watch(restoreCompletedTickProvider);
  return (enabled: true, pro: pro);
}


/// Estimates nutrition for a meal description when AI analysis fails.
/// Uses simple keyword matching to classify meal type.
// ignore: unused_element
AiBreakdownData _estimateMealNutrition(String text) {
  final lower = text.toLowerCase();

  int kcal;
  int protein;
  int carbs;
  int fat;

  // ── Specific food matches (checked first for accuracy) ──────────
  if (_containsAny(lower, ['whey', 'protein powder', 'protein shake', 'protein supplement'])) {
    // ~1.5 scoops = 45g whey protein powder
    final scoops = _extractNumber(lower, ['scoop', 'scoops']) ?? 1.5;
    final factor = scoops / 1.0;
    kcal = (120 * factor).round(); protein = (25 * factor).round(); carbs = (3 * factor).round(); fat = (2 * factor).round();
  } else if (_containsAny(lower, ['egg', 'eggs', 'anda'])) {
    final count = _extractNumber(lower, ['egg', 'eggs', 'anda']) ?? 2.0;
    kcal = (70 * count).round(); protein = (6 * count).round(); carbs = 0; fat = (5 * count).round();
  } else if (_containsAny(lower, ['roti', 'chapati', 'chapatti'])) {
    final count = _extractNumber(lower, ['roti', 'chapati']) ?? 2.0;
    kcal = (100 * count).round(); protein = (3 * count).round(); carbs = (18 * count).round(); fat = (2 * count).round();
  } else if (_containsAny(lower, ['paneer'])) {
    final grams = _extractNumber(lower, ['g', 'gram', 'grams']) ?? 100.0;
    final factor = grams / 100;
    kcal = (265 * factor).round(); protein = (18 * factor).round(); carbs = (4 * factor).round(); fat = (20 * factor).round();
  } else if (_containsAny(lower, ['dal', 'daal', 'lentil'])) {
    final factor = _extractNumber(lower, ['bowl', 'bowls']) ?? 1.0;
    kcal = (180 * factor).round(); protein = (12 * factor).round(); carbs = (28 * factor).round(); fat = (2 * factor).round();
  } else if (_containsAny(lower, ['rice', 'chawal'])) {
    final factor = _extractNumber(lower, ['cup', 'bowl']) ?? 1.0;
    kcal = (200 * factor).round(); protein = (4 * factor).round(); carbs = (44 * factor).round(); fat = (0);
  } else if (_containsAny(lower, ['banana', 'kela'])) {
    final count = _extractNumber(lower, ['banana', 'bananas']) ?? 1.0;
    kcal = (90 * count).round(); protein = (1 * count).round(); carbs = (23 * count).round(); fat = 0;
  } else if (_containsAny(lower, ['chicken breast', 'grilled chicken'])) {
    final grams = _extractNumber(lower, ['g', 'gram', 'grams']) ?? 150.0;
    final factor = grams / 100;
    kcal = (165 * factor).round(); protein = (31 * factor).round(); carbs = 0; fat = (4 * factor).round();
  } else if (_containsAny(lower, ['milk', 'doodh'])) {
    final ml = _extractNumber(lower, ['ml', 'glass', 'cup']) ?? 1.0;
    final factor = (lower.contains('ml') ? ml : ml * 240) / 100;
    kcal = (61 * factor).round(); protein = (3 * factor).round(); carbs = (5 * factor).round(); fat = (3 * factor).round();
  // ── Meal-type estimates ─────────────────────────────────────────
  } else if (_containsAny(lower, ['breakfast', 'morning', 'oats', 'cereal', 'paratha', 'poha', 'idli', 'dosa', 'upma', 'toast'])) {
    kcal = 400; protein = 20; carbs = 50; fat = 15;
  } else if (_containsAny(lower, ['lunch', 'afternoon', 'thali', 'sabzi'])) {
    kcal = 600; protein = 30; carbs = 70; fat = 20;
  } else if (_containsAny(lower, ['dinner', 'night', 'curry', 'fish', 'mutton'])) {
    kcal = 700; protein = 35; carbs = 80; fat = 25;
  } else {
    // Default snack estimate.
    kcal = 200; protein = 8; carbs = 25; fat = 6;
  }

  return AiBreakdownData(
    mealName: text,
    totalKcal: kcal,
    items: [
      AiFoodItem(
        name: text,
        quantity: '1 serving (estimated)',
        calories: kcal,
        protein: '${protein}g',
        carbs: '${carbs}g',
        fat: '${fat}g',
      ),
    ],
  );
}

bool _containsAny(String text, List<String> keywords) {
  for (final kw in keywords) {
    if (text.contains(kw)) return true;
  }
  return false;
}

/// Extracts a leading number before any of the given unit words.
/// e.g. "1.5 scoops whey" → 1.5 (when units=['scoop','scoops'])
/// Returns null if no number found near those units.
double? _extractNumber(String text, List<String> units) {
  for (final unit in units) {
    final pattern = RegExp(r'(\d+(?:\.\d+)?)\s*' + RegExp.escape(unit));
    final match = pattern.firstMatch(text);
    if (match != null && match.group(1) != null) {
      return double.tryParse(match.group(1)!);
    }
  }
  // Also look for a leading number anywhere in text
  final leadingNum = RegExp(r'^(\d+(?:\.\d+)?)').firstMatch(text.trim());
  if (leadingNum != null && leadingNum.group(1) != null) {
    return double.tryParse(leadingNum.group(1)!);
  }
  return null;
}

// ── Selected Date ────────────────────────────────────────────────

// "Today" on the Nutrition tab is read through the clock seam (`nowWall`), as
// the days before today are (`meals_by_day_provider.dart`): one screen, one
// clock (5d1e7c).
class SelectedDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => nowWall();

  void select(DateTime date) => state = date;

  void previousDay() => state = state.subtract(const Duration(days: 1));

  void nextDay() {
    final tomorrow = state.add(const Duration(days: 1));
    if (!tomorrow.isAfter(nowWall())) {
      state = tomorrow;
    }
  }
}

final selectedDateProvider =
    NotifierProvider<SelectedDateNotifier, DateTime>(SelectedDateNotifier.new);

// ── Daily Nutrition ──────────────────────────────────────────────

class DailyNutritionData {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;
  final double calorieTarget;
  final double proteinTarget;
  final double carbTarget;
  final double fatTarget;
  final double fiberTarget;
  final Map<String, List<Map<String, dynamic>>> meals;

  /// Diet plan Unit 3a: the strategy the carb/fat targets above were made
  /// for (the calorie card's `FoodTypeTag` label). Balanced unless a PRO
  /// user's non-Balanced strategy applies.
  final DietStrategy strategy;

  const DailyNutritionData({
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.fiber = 0,
    this.calorieTarget = 2400,
    this.proteinTarget = 184,
    this.carbTarget = 280,
    this.fatTarget = 80,
    this.fiberTarget = 30,
    this.meals = const {},
    this.strategy = DietStrategy.balanced,
  });

  /// Flat list of all meals for display in "Today's Meals" section.
  List<Map<String, dynamic>> get allMeals {
    final result = <Map<String, dynamic>>[];
    for (final entry in meals.entries) {
      for (final item in entry.value) {
        result.add({...item, 'meal_type_label': entry.key});
      }
    }
    return result;
  }
}

class DailyNutritionNotifier extends Notifier<DailyNutritionData> {
  @override
  DailyNutritionData build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return const DailyNutritionData();
    final selectedDate = ref.watch(selectedDateProvider);
    final dateStr = istDateStr(selectedDate);

    // F7 · Single source of truth for summed macros.
    final macros = NutritionRepository.instance.dailyMacros(selectedDate);
    final calories = (macros['calories'] as num?)?.toDouble() ?? 0.0;
    final protein = (macros['protein'] as num?)?.toDouble() ?? 0.0;
    final carbs = (macros['carbs'] as num?)?.toDouble() ?? 0.0;
    final fat = (macros['fat'] as num?)?.toDouble() ?? 0.0;
    final fiber = (macros['fiber'] as num?)?.toDouble() ?? 0.0;

    // Build meal breakdown (this provider's unique responsibility — not
    // relevant to Home). Same box, same date filter.
    final nutritionBox = HiveService.instance.nutritionBox;
    final meals = <String, List<Map<String, dynamic>>>{
      'breakfast': [],
      'lunch': [],
      'dinner': [],
      'snacks': [],
    };
    for (final raw in nutritionBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['date'] != dateStr) continue;
      if (log['is_saved_meal'] == true) continue;
      // OI-538 Landing 3b B-pass: the ONE slot rule (card, coach, here).
      final slot = mealCardSlotOf(log);
      meals[slot == 'snack' ? 'snacks' : slot]!.add(log);
    }

    final profile = UserRepository.instance.getProfile();
    final strategyInputs = _watchDietStrategyInputs(ref);
    final targets = _resolveNutritionTargets(profile,
        strategyEnabled: strategyInputs.enabled,
        pro: strategyInputs.pro);
    final calorieTarget = targets['daily_calories']!;
    final proteinTarget = targets['protein_grams']!;
    final carbTarget = targets['carb_grams']!;
    final fatTarget = targets['fat_grams']!;
    final fiberTarget = fiberTargetOf(profile);

    return DailyNutritionData(
      calories: calories,
      protein: protein,
      carbs: carbs,
      fat: fat,
      fiber: fiber,
      calorieTarget: calorieTarget,
      proteinTarget: proteinTarget,
      carbTarget: carbTarget,
      fatTarget: fatTarget,
      fiberTarget: fiberTarget,
      meals: meals,
      strategy: dietStrategyOfTargets(targets),
    );
  }
}

final dailyNutritionProvider =
    NotifierProvider<DailyNutritionNotifier, DailyNutritionData>(
        DailyNutritionNotifier.new);

// ── Macro Targets ────────────────────────────────────────────────

class MacroTargetsNotifier extends Notifier<Map<String, double>> {
  @override
  Map<String, double> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') {
      // The no-profile values (the hard-coded defaults of _resolveNutritionTargets).
      return const <String, double>{
        'bmr': 0,
        'tdee': 0,
        'calories': 2400,
        'protein': 184,
        'carbs': 280,
        'fat': 80,
      };
    }
    final profile = UserRepository.instance.getProfile();
    final strategyInputs = _watchDietStrategyInputs(ref);
    final targets = _resolveNutritionTargets(profile,
        strategyEnabled: strategyInputs.enabled, pro: strategyInputs.pro);
    final strategyIndex = targets['strategy_index'];
    return {
      'bmr': (profile?['bmr'] as num?)?.toDouble() ?? 0,
      'tdee': (profile?['tdee'] as num?)?.toDouble() ?? 0,
      'calories': targets['daily_calories']!,
      'protein': targets['protein_grams']!,
      'carbs': targets['carb_grams']!,
      'fat': targets['fat_grams']!,
      // Diet plan Unit 3a: absent = Balanced (dietStrategyOfTargets).
      'strategy_index': ?strategyIndex,
    };
  }
}

final macroTargetsProvider =
    NotifierProvider<MacroTargetsNotifier, Map<String, double>>(
        MacroTargetsNotifier.new);

// ── Water Intake (ml-based) ─────────────────────────────────────

class WaterIntakeNotifier extends Notifier<int> {
  @override
  int build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return 0;
    final healthBox = HiveService.instance.healthBox;
    // audit-2026-05-16 task E.7 — read with IST date to match the
    // canonical writer in HealthWriteService.setWaterMl.
    final todayStr = istDateStr(nowWall());
    final raw = healthBox.get('water_ml_$todayStr');
    return (raw as int?) ?? 0;
  }

  Future<void> addWater(int ml) async {
    // audit-2026-05-16 task E.7 — routes through HealthWriteService.
    // C-12 batch (audit-2026-05-11) already aligned the key to IST via
    // `istDateStr`; the service formalises that contract and centralises
    // the sync fan-out / telemetry pattern.
    state = (state + ml).clamp(0, 5000);
    await HealthWriteService.instance.setWaterMl(
      date: nowWall(),
      totalMl: state,
      source: WriteSource.manual,
    );
  }

  // OI-591: one GLASS of the app's size table (kWaterQuickSizes).
  Future<void> increment() async => addWater(waterQuickSize('glass').ml);

  Future<void> decrement() async {
    if (state <= 0) return;
    state = (state - waterQuickSize('glass').ml).clamp(0, 5000);
    await HealthWriteService.instance.setWaterMl(
      date: nowWall(),
      totalMl: state,
      source: WriteSource.manual,
    );
  }
}

final waterIntakeProvider =
    NotifierProvider<WaterIntakeNotifier, int>(WaterIntakeNotifier.new);

// ── Water Unit Toggle ───────────────────────────────────────────

class WaterUnitNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    return 'ml';
  }

  void toggle(String unit) => state = unit;
}

final waterUnitProvider =
    NotifierProvider<WaterUnitNotifier, String>(WaterUnitNotifier.new);

// ── Urine Color Selection ───────────────────────────────────────

class UrineColorNotifier extends Notifier<int> {
  static const _labels = [
    'Pale straw', 'Clear yellow', 'Yellow', 'Dark yellow',
    'Amber', 'Brown', 'Dark brown',
  ];

  @override
  int build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return -1;
    // c8e4f1: the colour is today's: read again on a new day (the rollover
    // refreshes the week; only its day is watched, as a rebuild between a tap
    // and its write would drop the tap) and, once a start, after a restore.
    ref.watch(calendarWeekProvider
        .select((w) => w.where((d) => d.isToday).firstOrNull?.date));
    ref.watch(restoreCompletedTickProvider);
    // audit-2026-05-16 task E.7 — IST-anchored read to match the
    // HealthWriteService.logUrine writer.
    final todayStr = istDateStr(nowWall());
    final saved = HiveService.instance.healthBox.get('urine_color_$todayStr');
    if (saved is Map) {
      return (saved['index'] as int?) ?? -1;
    }
    return -1; // -1 means none selected
  }

  void select(int index) {
    state = index;
    // audit-2026-05-16 task E.7 — routes through HealthWriteService so
    // the urine_color_<istDate> key is IST-anchored (pre-fix used
    // device-local now.year-now.month-now.day) and the sync fan-out is
    // identical to every other health mutation.
    final label =
        index >= 0 && index < _labels.length ? _labels[index] : 'unknown';
    unawaited(HealthWriteService.instance.logUrine(
      date: nowWall(),
      color: label,
      source: WriteSource.manual,
      colorIndex: index,
    ));
  }
}

final urineColorProvider =
    NotifierProvider<UrineColorNotifier, int>(UrineColorNotifier.new);

// ── Hydration Save State ────────────────────────────────────────

class HydrationSaveNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  Future<void> save() async {
    final waterMl = ref.read(waterIntakeProvider);
    final urineIdx = ref.read(urineColorProvider);

    // audit-2026-05-16 task E.7 — routes through HealthWriteService.
    // Hydration score is left at 0 since the prior snapshot never
    // captured one; callers can pass a real score once the scoring rule
    // lives somewhere canonical.
    await HealthWriteService.instance.logHydration(
      date: nowWall(),
      totalMl: waterMl,
      hydrationScore: 0,
      source: WriteSource.manual,
      urineColorIndex: urineIdx,
    );

    state = true;
    await Future.delayed(const Duration(milliseconds: 2500));
    state = false;
  }
}

final hydrationSaveProvider =
    NotifierProvider<HydrationSaveNotifier, bool>(HydrationSaveNotifier.new);

// ── Food Search ──────────────────────────────────────────────────

class FoodSearchNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() => [];

  void search(String query) {
    if (query.trim().isEmpty) {
      state = [];
      return;
    }
    state = FoodRepository.instance.search(query, limit: 30);
  }

  void clear() => state = [];
}

final foodSearchProvider =
    NotifierProvider<FoodSearchNotifier, List<Map<String, dynamic>>>(
        FoodSearchNotifier.new);

// ── AI Analysis State ───────────────────────────────────────────

class AiBreakdownData {
  final String mealName;
  final int totalKcal;
  final List<AiFoodItem> items;
  final String? error;

  const AiBreakdownData({
    required this.mealName,
    required this.totalKcal,
    required this.items,
    this.error,
  });

  AiBreakdownData copyWith({
    String? mealName,
    int? totalKcal,
    List<AiFoodItem>? items,
    String? error,
  }) {
    return AiBreakdownData(
      mealName: mealName ?? this.mealName,
      totalKcal: totalKcal ?? this.totalKcal,
      items: items ?? this.items,
      error: error ?? this.error,
    );
  }
}

class AiFoodItem {
  final String name;
  final String quantity;
  final int calories;
  final String protein;
  final String carbs;
  final String fat;
  final int fiber;

  /// Programme step 7: set ONLY for an item the server resolved against one of
  /// the user's saved foods (`savedFoodExtrasOf`): the grams (ml) it stands for
  /// (null = the 100.0 sentinel `_saveMealOnce` always wrote) and the macros the
  /// saved food has no value for (counted as 0, remembered as unknown).
  final double? quantityG;
  final List<String> unknown;

  const AiFoodItem({
    required this.name,
    required this.quantity,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber = 0,
    this.quantityG,
    this.unknown = const [],
  });

  AiFoodItem copyWith({
    String? name,
    String? quantity,
    int? calories,
    String? protein,
    String? carbs,
    String? fat,
    int? fiber,
    double? quantityG,
    List<String>? unknown,
  }) {
    return AiFoodItem(
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      fiber: fiber ?? this.fiber,
      quantityG: quantityG ?? this.quantityG,
      unknown: unknown ?? this.unknown,
    );
  }
}

class AiBreakdownNotifier extends Notifier<AiBreakdownData?> {
  @override
  AiBreakdownData? build() => null;

  /// APK Test #16.1 / Agent B (closes-diagnose: a17bc3) — front-of-chat
  /// retry circuit breaker. In-memory only (NOT Hive persisted) so app
  /// restart clears the block; counter auto-resets after 5 minutes of
  /// inactivity for the same text.
  ///
  /// State machine:
  ///   - Any service error (502/503/504, "AI temporarily unavailable")
  ///     increments the per-text counter and stamps `lastFailAt`.
  ///   - On the 4th attempt for the same text, if counter >= 3 and
  ///     `lastFailAt` is within 5 minutes, the call is blocked
  ///     client-side without contacting `ai-proxy`. State is set with
  ///     an "AI overloaded — try again in 5 minutes" error.
  ///   - A successful analyse for that text clears the counter.
  ///   - [clear] clears the counter for any in-flight text.
  ///   - 5 minutes after the last fail the counter is treated as 0
  ///     even without an explicit clear.
  ///
  /// Exposed `@visibleForTesting` so circuit_breaker_test.dart can
  /// reset state between cases.
  @visibleForTesting
  static final Map<String, int> serviceFailCounts = <String, int>{};
  @visibleForTesting
  static final Map<String, DateTime> serviceFailLastAt = <String, DateTime>{};
  @visibleForTesting
  static const int circuitBreakerThreshold = 3;
  @visibleForTesting
  static const Duration circuitBreakerCooldown = Duration(minutes: 5);

  @visibleForTesting
  static void resetCircuitBreakerForTests() {
    serviceFailCounts.clear();
    serviceFailLastAt.clear();
  }

  /// Returns true if the circuit breaker is currently open for [text].
  /// Exposed `@visibleForTesting`.
  @visibleForTesting
  static bool isCircuitBreakerOpen(String text) {
    final count = serviceFailCounts[text] ?? 0;
    if (count < circuitBreakerThreshold) return false;
    final lastAt = serviceFailLastAt[text];
    if (lastAt == null) return false;
    final age = DateTime.now().difference(lastAt);
    if (age >= circuitBreakerCooldown) {
      // Auto-reset stale counter.
      serviceFailCounts.remove(text);
      serviceFailLastAt.remove(text);
      return false;
    }
    return true;
  }

  /// Calls Edge Function for AI text analysis.
  /// Falls back to mock data if Edge Function is unreachable.
  Future<void> analyse(String text) async {
    final owner = HiveUserSession.currentOwnerFullId;
    // Layer 4 circuit-breaker gate — block the 4th+ retry for the same
    // text within the cooldown window. Returns immediately without
    // contacting ai-proxy.
    if (isCircuitBreakerOpen(text)) {
      unawaited(ErrorTelemetry.logEvent(
        'nutrition_ai_text_circuit_breaker_block',
        message: 'text_len=${text.length}',
      ));
      state = AiBreakdownData(
        mealName: text,
        totalKcal: 0,
        items: [],
        error: 'AI overloaded — try again in 5 minutes.',
      );
      return;
    }

    // Theme I (diagnose <id>) — stopwatch must be declared BEFORE the try
    // block because the catch block references it for the
    // food_ai_call_failed ms field. Variables declared inside try{} are
    // not in scope inside catch{} in Dart.
    final stopwatch = Stopwatch()..start();
    try {
      // F11 — refresh subscription cache to avoid stale-PRO/free state after restore.
      // Cheap (~50ms hit if cache miss); resolves the most-likely cause of
      // rate-limit trigger firing on a user who's actually under their daily cap.
      try {
        // A7 / B5 D9-D10 — canonical provider path.
        await ref.read(subscriptionServiceProvider).verifyFromServer();
      } catch (_) {
        // Non-fatal — continue with cached state. Server-side trigger is the
        // authoritative gate.
      }

      // Theme I (diagnose <id>) — instrument the food-AI call. Pre-fix
      // founder hit a silent "AI is temporarily unavailable" toast 2026-
      // 05-21 and we had ZERO per-call telemetry to tell us whether it
      // was a cold-start 502/503/504 (retried + still failed), a 500
      // (no retry budget), a Gemini timeout, or something else. Three
      // events cover the lifecycle:
      //   - food_ai_call_initiated (BEFORE call, with text length)
      //   - food_ai_call_succeeded (on 2xx, with ms latency)
      //   - food_ai_call_failed    (on throw, with status + error_class + ms)
      unawaited(ErrorTelemetry.logEvent('food_ai_call_initiated',
          message: 'fn=food_text_analysis text_len=${text.length}'));

      // OI-428: one id for this tap and the one-re-send cap (null with the
      // local switch set = the old four sends).
      final retryPlan = GatewayRetryPlan.forTap();
      final response = await SupabaseService.instance.callFunction(
        AppConstants.aiProxyFunction,
        body: {
          'type': 'food_text_analysis',
          'text': text,
          // Programme step 7: ONLY this call asks the server to look the typed
          // text up among the user's saved foods. The custom food sheet's
          // estimate call (CustomFoodEstimator) sends no such key.
          'use_saved_foods': true,
          ...retryPlan.bodyEntry,
        },
        maxColdStartRetries: retryPlan.maxColdStartRetries,
        // Theme I — opt into 500-retry. ai-proxy returns 500 on transient
        // Gemini upstream timeouts; retry budget [2000, 6000, 12000] ms
        // catches those without changing global retry behavior for other
        // Edge Functions where a 500 is a caller bug.
        retryOn500: true,
      );

      if (response.status == 200 && response.data != null) {
        unawaited(ErrorTelemetry.logEvent('food_ai_call_succeeded',
            message:
                'fn=food_text_analysis ms=${stopwatch.elapsedMilliseconds} status=${response.status}'));
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;

        final items = (data['items'] as List<dynamic>?)
                ?.map((raw) {
                  final item = raw as Map<String, dynamic>;
                  // Step 7: the grams and the unknown marker are read only when
                  // the server says the item IS a saved food.
                  final extras = savedFoodExtrasOf(item);
                  return AiFoodItem(
                    name: item['name'] as String? ?? 'Unknown',
                    // A number or a list here used to throw, and a usable
                    // answer read "Could not analyse" (6b8e2d).
                    quantity: switch (item['quantity']) {
                      final String text => text,
                      final other => amountTextOf(other) ?? '1 serving',
                    },
                    calories: (item['calories'] as num?)?.toInt() ?? 0,
                    protein: '${(item['protein'] as num?)?.toInt() ?? 0}g',
                    carbs: '${(item['carbs'] as num?)?.toInt() ?? 0}g',
                    fat: '${(item['fat'] as num?)?.toInt() ?? 0}g',
                    fiber: (item['fiber'] as num?)?.toInt() ?? 0,
                    quantityG: extras.quantityG,
                    unknown: extras.unknown,
                  );
                })
                .toList() ??
            [];

        final totalKcal =
            items.fold<int>(0, (sum, item) => sum + item.calories);

        // Success — clear circuit breaker for this text.
        serviceFailCounts.remove(text);
        serviceFailLastAt.remove(text);
        state = AiBreakdownData(
          mealName: data['meal_name'] as String? ?? text,
          totalKcal: totalKcal,
          items: items,
        );
        return;
      }
    } catch (e, stack) {
      if (noteFreeAiEnded(e, owner)) {
        state = AiBreakdownData(
            mealName: text,
            totalKcal: 0,
            items: [],
            error: PurchaseCopy.freeAiEnded);
        return;
      }
      // F11 — detailed instrumentation for food analysis failures
      if (kDebugMode) {
        debugPrint('[F11 food_analysis] error: $e');
        debugPrint('[F11 food_analysis] stack: $stack');
      }
      final errStrFull = e.toString();
      final clippedFull =
          errStrFull.length > 500 ? errStrFull.substring(0, 500) : errStrFull;
      unawaited(ErrorTelemetry.logEvent('nutrition_ai_text_analyse_failed',
          message: clippedFull));

      // Theme I (diagnose <id>) — extract HTTP status for typed telemetry
      // + better user-facing toast. FunctionException carries .status.
      final int? httpStatus = e is FunctionException ? e.status as int? : null;
      unawaited(ErrorTelemetry.logEvent('food_ai_call_failed',
          message:
              'fn=food_text_analysis ms=${stopwatch.elapsedMilliseconds} '
              'status=${httpStatus ?? 'n/a'} error_class=${e.runtimeType}'));

      final msg = e.toString().toLowerCase();
      final isAuthError = msg.contains('401') || msg.contains('token') ||
                          msg.contains('unauthorized') || msg.contains('jwt') ||
                          msg.contains('no active session') || msg.contains('session expired');
      // Theme I — include 500 in the service-error set (matches the new
      // retryOn500=true behavior; if all retries exhausted, surface as
      // service error rather than caller bug).
      final isServiceError = msg.contains('503') || msg.contains('502') ||
                             msg.contains('504') || msg.contains('500') ||
                             msg.contains('unavailable') || msg.contains('non-2xx') ||
                             msg.contains('food ai') || msg.contains('food analysis failed');
      // Layer 4 — increment circuit breaker counter on service errors
      // (502/503/504). Other error classes (auth, rate-limit, message-
      // too-long) do NOT increment — those are user-actionable and
      // re-trying immediately is the correct UX.
      if (isServiceError) {
        serviceFailCounts[text] = (serviceFailCounts[text] ?? 0) + 1;
        serviceFailLastAt[text] = DateTime.now();
      }
      final isRateLimitError = msg.contains('food_text_daily_limit_reached') ||
                               msg.contains('daily food analysis limit') ||
                               msg.contains('429') || msg.contains('rate limit');
      final isMessageTooLong = msg.contains('message too long') ||
                               msg.contains('exceeds maximum');
      final isSnapshotTooLarge = msg.contains('snapshot too large') ||
                                 msg.contains('context too large');

      // Auto-refresh session on auth error (same pattern as AI Coach).
      // User can tap "Analyse & Log" again without signing out.
      if (isAuthError) {
        try {
          await SupabaseService.instance.client.auth.refreshSession();
          debugPrint('[NutritionProvider] Session refreshed — user can retry.');
        } catch (refreshErr) {
          debugPrint('[NutritionProvider] Session refresh failed: $refreshErr');
        }
      }

      // Duplicate telemetry adjacent to apology copy so Gate 15's 30-line
      // lookback finds a marker next to the user-facing message. Primary
      // telemetry already fired at the top of this catch.
      unawaited(ErrorTelemetry.logEvent(
          'nutrition_ai_text_analyse_apology_shown',
          message: clippedFull));
      // Theme I (diagnose <id>) — surface the underlying HTTP status in the
      // service-error toast so the user can distinguish "Gemini upstream
      // hiccup, retry will probably work" from "regional outage, take a
      // break". Falls back to the generic "temporarily unavailable" copy
      // when no status was captured (e.g. network DNS failure).
      final serviceErrorMsg = httpStatus != null
          ? 'The AI is offline ($httpStatus). Please try again in a minute.'
          : 'The AI is temporarily unavailable. Please try again in a minute.';
      // OI-428: the server's "request not available" answer (HTTP 409).
      final replayCode = requestReplayCodeOf(e);
      final errorMsg = isRateLimitError
          ? PurchaseCopy.foodAnalysisLimit(
              purchaseUi: showsUpgradeAffordance())
          : e is TimeoutException
              ? kFoodAiTimeoutCopy
          : replayCode != null
              ? requestReplayCopy(replayCode)
          : isAuthError
              ? 'Session refreshed. Please tap Analyse again.'
              : isMessageTooLong
                  ? 'That description is too long (max 5000 chars). Please shorten it.'
                  : isSnapshotTooLarge
                      ? 'Your nutrition data is unusually large. Please try a shorter question.'
                      : isServiceError
                          ? serviceErrorMsg
                          : 'Could not analyse that. Please try a clearer description.';
      state = AiBreakdownData(
        mealName: text,
        totalKcal: 0,
        items: [],
        error: errorMsg,
      );
      return;
    }

    // Edge Function returned non-200 — show error
    unawaited(ErrorTelemetry.logEvent(
        'nutrition_ai_text_analyse_non_200_no_data',
        message: 'food_text_analysis returned non-200 with no exception'));
    state = AiBreakdownData(
      mealName: text,
      totalKcal: 0,
      items: [],
      error: 'Could not analyse this meal. Please try again.',
    );
  }

  /// Update a single item's macros (called from the edit icon in the breakdown card).
  ///
  /// [stated] (step 7): the macros (`protein` / `carbs` / `fat`) the user TYPED a
  /// number into; each one leaves the item's unknown marker. An untouched Save
  /// passes none and the marker stays.
  void updateItem(int index, {required int calories, required int protein, required int carbs, required int fat, int? fiber, Set<String> stated = const {}}) {
    final data = state;
    if (data == null || index < 0 || index >= data.items.length) return;
    final newItems = List<AiFoodItem>.from(data.items);
    newItems[index] = newItems[index].copyWith(
      calories: calories,
      protein: '${protein}g',
      carbs: '${carbs}g',
      fat: '${fat}g',
      fiber: fiber,
      unknown: unknownAfterStated(newItems[index].unknown, stated),
    );
    final newTotalKcal = newItems.fold<int>(0, (sum, item) => sum + item.calories);
    state = data.copyWith(items: newItems, totalKcal: newTotalKcal);
  }

  void clear() {
    // Reset circuit breaker on explicit clear — user dismissing the
    // breakdown card means they're starting fresh.
    serviceFailCounts.clear();
    serviceFailLastAt.clear();
    state = null;
  }

  /// APK +43 obs 1 — test-only fault injection. When non-null, `saveMeal`
  /// throws this object immediately before calling
  /// `NutritionWriteService.instance.logMeal`. `NutritionWriteService` is a
  /// hard singleton with no DI seam, and every throw site inside its
  /// `logMeal` is already wrapped by its own internal try/catch (Hive put,
  /// provider invalidate, sync fan-out) — so nothing in normal operation is
  /// known to organically escape to this method's own catch block. This
  /// seam lets a test exercise the REAL catch block + REAL
  /// `ErrorTelemetry.recordNonFatal` call end-to-end regardless. Mirrors
  /// the existing `serviceFailCounts` / `resetCircuitBreakerForTests` test
  /// seams above. Null in production; reset in `setUp`/`tearDown`.
  @visibleForTesting
  static Object? throwBeforeLogMealForTest;

  /// Save the analysed meal to nutrition log via NutritionWriteService.
  /// (Plan C-10: routes through service to ensure per-item rows reach
  /// nutrition_log_items + the aiText counter increments via the
  /// service's source-based counter wiring.)
  ///
  /// Returns a [WriteResult] so the UI layer can show a snackbar on success
  /// or failure. A `success: false, errorMessage: 'no_state'` result is
  /// returned on double-tap (state already cleared by a prior successful
  /// save) rather than failing silently.
  ///
  /// OI-493 Landing B (B7): one save at a time (`SingleFlight` key `aitext`,
  /// held here so it survives a card remount, where the card's own `_saving`
  /// starts fresh); a second call while one runs returns
  /// [WriteResult.inFlight] and writes nothing.
  Future<WriteResult> saveMeal({String mealType = 'snacks'}) async {
    return await SingleFlight.run<WriteResult>(
            'aitext', () => _saveMealOnce(mealType: mealType)) ??
        WriteResult.inFlight();
  }

  Future<WriteResult> _saveMealOnce({required String mealType}) async {
    final data = state;
    if (data == null) {
      return WriteResult.noState();
    }

    final items = data.items.map((item) {
      final protein =
          double.tryParse(item.protein.replaceAll('g', '')) ?? 0.0;
      final carbs = double.tryParse(item.carbs.replaceAll('g', '')) ?? 0.0;
      final fat = double.tryParse(item.fat.replaceAll('g', '')) ?? 0.0;
      return FoodItem(
        name: item.name,
        // Test #11 M4: AI text breakdown doesn't carry per-item grams —
        // the AI parses free text and pre-computes macros directly.
        // Use 100.0 (canonical "per 100g" sentinel) instead of 0 so
        // cloud nutrition_log_items.quantity_g is meaningful for analytics.
        //
        // Step 7: an item the server resolved against a saved food carries its
        // real grams (ml) and its unknown marker; every other item keeps the
        // sentinel and no marker (pinned by coach_vs_screen_meal_log_parity_test).
        quantityG: item.quantityG ?? 100.0,
        calories: item.calories.toDouble(),
        protein: protein,
        carbs: carbs,
        fat: fat,
        fiber: item.fiber.toDouble(),
        unknown: item.unknown,
        amountText: item.quantity,
      );
    }).toList();

    if (items.isEmpty) {
      state = null;
      return WriteResult.noState();
    }

    try {
      if (throwBeforeLogMealForTest != null) {
        throw throwBeforeLogMealForTest!;
      }
      final result = await NutritionWriteService.instance.logMeal(
        date: nowWall(),
        mealType: mealType.toLowerCase(),
        items: items,
        overrideTotalCals: data.totalKcal,
        source: NutritionWriteSource.aiText,
      );
      if (result.success) {
        state = null;
      }
      return result;
    } catch (e, st) {
      // APK +43 obs 1 — this catch previously swallowed the exception with
      // only a debugPrint, making a founder-reported "Could not save"
      // invisible to client_errors. Every save attempted breakfast/lunch/
      // dinner successfully then failed repeatedly on snack, and there was
      // no way to tell whether the Hive put itself threw or something
      // upstream of it did (it was neither — see diagnose doc). Every other
      // catch block in this file/NutritionWriteService reports via
      // ErrorTelemetry; this one didn't.
      debugPrint('[AiBreakdownNotifier.saveMeal] error: $e\n$st');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'ai_breakdown_notifier_save_meal'));
      return WriteResult.fail(e.toString());
    }
  }
}

final aiBreakdownProvider =
    NotifierProvider<AiBreakdownNotifier, AiBreakdownData?>(
        AiBreakdownNotifier.new);

// ── AI Analysing Loader ─────────────────────────────────────────

class AiAnalysingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool val) => state = val;
}

final aiAnalysingProvider =
    NotifierProvider<AiAnalysingNotifier, bool>(AiAnalysingNotifier.new);

// ── Log Food ─────────────────────────────────────────────────────

class FoodLogNotifier extends Notifier<void> {
  @override
  void build() {}

  Future<({bool success, String? error, String? logKey})> logFood({
    required Map<String, dynamic> food,
    required String mealType,
    required double quantityG,
  }) async {
    final foodName = (food['name'] ?? 'Food').toString();

    // Food map may carry per-100g keys (from the bundled food database) OR
    // plain absolute keys (from AI-estimated fallback maps). Scale per-100g
    // values by quantityG/100 to get absolute macros for this serving.
    final ratio = quantityG / 100.0;
    final cal = (food['calories_per_100g'] as num? ??
            food['calories'] as num? ??
            0)
        .toDouble() *
        ratio;
    final pro = (food['protein_per_100g'] as num? ??
            food['protein'] as num? ??
            0)
        .toDouble() *
        ratio;
    final carb = (food['carbs_per_100g'] as num? ??
            food['carbs'] as num? ??
            0)
        .toDouble() *
        ratio;
    final fat = (food['fat_per_100g'] as num? ?? food['fat'] as num? ?? 0)
            .toDouble() *
        ratio;
    final fiber = (food['fiber_per_100g'] as num? ??
            food['fiber'] as num? ??
            0)
        .toDouble() *
        ratio;

    // OI-494 (diagnose 4f9b2e): pass the WALL instant. logMeal applies
    // istDateStr itself; istNow() is already shifted (and UTC-flagged), so it
    // was shifted twice and a log from 18:30 IST on landed on tomorrow.
    final result = await NutritionWriteService.instance.logMeal(
      date: nowWall(),
      mealType: mealType.toLowerCase(),
      items: [
        FoodItem(
          name: foodName,
          quantityG: quantityG,
          calories: cal,
          protein: pro,
          carbs: carb,
          fat: fat,
          fiber: fiber,
          // Programme step 6d-i: an OWN food's blank protein, carbs or fat is
          // counted as 0 above and REMEMBERED here (one rule: 6a's
          // `customFoodUnknownFields`); any other food has none.
          unknown: FoodRepository.isOwnFoodResult(food)
              ? unknownOfCustomFoodRow(food)
              : const [],
          // A logged item keeps no unit, so a drink says it in words.
          amountText: customFoodServingUnit(food) == 'ml'
              ? '${amountNumber(quantityG)} ml'
              : null,
        ),
      ],
      source: NutritionWriteSource.manualSearch,
    );

    // NutritionWriteService invalidates the core provider batch and fires
    // sync internally. Invalidate the weekly provider + run badge checks
    // that the service doesn't own.
    if (result.success) {
      // ref.mounted guard: logMeal awaits NutritionWriteService, which can
      // still be settling after the caller (e.g. a bottom sheet) has been
      // popped and this notifier's ProviderContainer disposed — invalidating
      // an unmounted ref throws UnmountedRefException.
      if (ref.mounted) {
        ref.invalidate(weeklyNutritionProvider);
      }
      BadgeService.instance.checkAll();
    }

    return (
      success: result.success,
      error: result.errorMessage,
      logKey: result.logKey,
    );
  }

  Future<void> deleteFoodLog(String logId) async {
    // OI-36 (audit-2026-05-17 Hermes C1) — delegate to NutritionWriteService
    // canonical writer. Pre-fix this method directly wrote `recent_deletes`
    // audit + called `box.delete(logId)` bypassing the WriteService entirely.
    // The audit-log behavior now lives inside `NutritionWriteService.deleteLog`
    // so all consumers get it uniformly. `allowUndo: false` because this
    // entry point doesn't surface an UNDO snackbar (separate from the food
    // search sheet's delete-with-undo path); set to true if the call-site
    // wants `restoreLastDeleted(expectedKey:)` to work.
    final result = await NutritionWriteService.instance.deleteLog(
      logKey: logId,
      allowUndo: false,
    );
    if (!result.success) {
      debugPrint('[NutritionProvider] deleteFoodLog failed: ${result.errorMessage}');
    }
    // WriteService invalidates the canonical batch internally. Invalidate
    // the weekly provider that the service doesn't own (mirrors the
    // restoreFoodLog pattern + the editFoodLog wrapper below).
    // ref.mounted guard: same shape as logFood above (b7f3e2) -- the
    // caller's widget tree can be disposed while deleteLog is in flight.
    if (ref.mounted) {
      ref.invalidate(weeklyNutritionProvider);
    }
  }

  /// Bug #20 — Restores a previously-deleted food log from an undo snackbar.
  /// Writes back at the original Hive key carried on `log['id']` so the
  /// restored row lands exactly where the delete removed it from — preserving
  /// the Supabase sync linkage. Fires sync + snapshot so the AI coach sees
  /// the correction.
  Future<void> restoreFoodLog(Map<String, dynamic> log) async {
    // C-12 (audit-2026-05-11) — route through NutritionWriteService
    // so the restore inherits the canonical provider invalidation
    // batch + sync fan-out (matches the SoT contract per CLAUDE.md
    // §15). Service handles the no-op when log['id'] is null/empty.
    await NutritionWriteService.instance.restoreFoodLog(log);
  }

  /// Plan C-16 — Edit Macros sheet's Save button now routes through
  /// [NutritionWriteService.editLog] instead of rewriting the Hive map
  /// in place. The service recomputes totals (when items[] are passed),
  /// fires the canonical provider invalidation batch, and triggers the
  /// both-tables cloud projection.
  ///
  /// This wrapper edits TOTALS only (no items[]) — the service's
  /// `m.addAll(updates)` path applies the macro overrides verbatim.
  ///
  /// Edit Macros save, plain route. Programme step 6d-i: a null [protein],
  /// [carbs] or [fat] LEAVES the stored total untouched (an unknown field the
  /// user did not type: rewriting it from its rounded prefill would change a
  /// stored 20.4 to 20); [statedFields] are the fields the user typed, which the
  /// entry stops remembering as unknown.
  Future<void> updateFoodLog({
    required String logId,
    required double calories,
    double? protein,
    double? carbs,
    double? fat,
    double fiber = 0,
    Set<String> statedFields = const {},
  }) async {
    await NutritionWriteService.instance.editLog(
      logKey: logId,
      updates: <String, dynamic>{
        'total_calories': calories.round(),
        if (protein != null) 'total_protein': protein.round(),
        if (carbs != null) 'total_carbs': carbs.round(),
        if (fat != null) 'total_fat': fat.round(),
        'total_fiber': fiber.round(),
      },
      statedFields: statedFields,
    );
  }
}

final foodLogProvider =
    NotifierProvider<FoodLogNotifier, void>(FoodLogNotifier.new);

// ── Saved Meals ──────────────────────────────────────────────────

class SavedMealsNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return <Map<String, dynamic>>[];
    final nutritionBox = HiveService.instance.nutritionBox;
    final results = <Map<String, dynamic>>[];

    // Plan C-15: Surface BOTH legacy `is_saved_meal=true` saved meal
    // presets AND new `meal_*` keyed templates with `is_template=true`
    // (written by NutritionWriteService.saveMealAsTemplate). Templates
    // missing the legacy `id` field get one synthesised from the Hive
    // key so SavedMealsSection's RE-LOG flow still works.
    for (final entry in nutritionBox.toMap().entries) {
      final raw = entry.value;
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final isLegacy = item['is_saved_meal'] == true;
      final isTemplate = item['is_template'] == true &&
          entry.key.toString().startsWith('meal_');
      if (!isLegacy && !isTemplate) continue;
      if (isTemplate && item['id'] == null) {
        item['id'] = entry.key.toString();
      }
      results.add(item);
    }

    results.sort((a, b) {
      final aUsed = (a['times_used'] as int?) ?? 0;
      final bUsed = (b['times_used'] as int?) ?? 0;
      return bUsed.compareTo(aUsed);
    });

    return results;
  }

  /// Save the current AI breakdown as a reusable saved meal.
  Future<void> saveMealPreset({
    required String name,
    required int totalCalories,
    required int totalProtein,
    required int totalCarbs,
    required int totalFat,
    required List<Map<String, dynamic>> items,
  }) async {
    // C-12 (audit-2026-05-11) — route through NutritionWriteService.
    // Service handles Hive write + provider invalidation + sync fan-out.
    await NutritionWriteService.instance.saveMealPreset(
      name: name,
      totalCalories: totalCalories,
      totalProtein: totalProtein,
      totalCarbs: totalCarbs,
      totalFat: totalFat,
      items: items,
    );
    // Service invalidates dailyNutritionProvider et al. via its
    // _invalidateNutritionProviders helper; this notifier still needs
    // an explicit invalidateSelf so SavedMealsSection rebuilds with
    // the new row.
    // ref.mounted guard: same shape as FoodLogNotifier.logFood (b7f3e2).
    if (ref.mounted) {
      ref.invalidateSelf();
    }
  }

  /// Re-log a saved meal.
  ///
  /// C-12 (audit-2026-05-11) — routed through
  /// `NutritionWriteService.relogSavedMeal`. The service performs the
  /// canonical `logMeal` write (with proper `items[]`, IST date,
  /// per-source counter increment) instead of the legacy flat-totals
  /// shape this notifier used to write. Also drops the
  /// `NutritionRepository.syncLogToSupabase` double-write at the old
  /// line 1050 — WriteService.logMeal handles the projection.
  Future<void> relogSavedMeal(Map<String, dynamic> savedMeal,
      {String mealType = 'snacks'}) async {
    final savedId = savedMeal['id'] as String?;
    if (savedId == null) return;

    final result = await NutritionWriteService.instance.relogSavedMeal(
      savedMealKey: savedId,
      date: nowWall(),
      mealType: mealType.toLowerCase(),
    );
    if (!result.success) {
      debugPrint('[SavedMealsNotifier.relogSavedMeal] WriteService failed: '
          '${result.errorMessage}');
      return;
    }

    // The times_used bump + its sync are owned by
    // NutritionWriteService.relogSavedMeal (diagnose a8e3f1) so both
    // saved-meal formats count. This notifier only rebuilds to show it.
    // ref.mounted guard: same shape as FoodLogNotifier.logFood (b7f3e2).
    if (ref.mounted) {
      ref.invalidateSelf();
    }
  }

  /// Delete a saved meal preset.
  Future<void> deleteSavedMeal(String id) async {
    // C-12 (audit-2026-05-11) — route through NutritionWriteService.
    await NutritionWriteService.instance.deleteSavedMeal(id);
    // ref.mounted guard: same shape as FoodLogNotifier.logFood (b7f3e2).
    if (ref.mounted) {
      ref.invalidateSelf();
    }
  }
}

final savedMealsProvider =
    NotifierProvider<SavedMealsNotifier, List<Map<String, dynamic>>>(
        SavedMealsNotifier.new);

// ── Custom Food ──────────────────────────────────────────────────

class CustomFoodNotifier extends Notifier<void> {
  @override
  void build() {}

  /// Add a custom food (customBox + background sync) through the ONE writer,
  /// `NutritionWriteService.upsertCustomFood`: this notifier never touches Hive
  /// (CLAUDE.md 4.4 rule 4; programme step 4a, plan
  /// `docs/plans/custom-food-manage.md`). The result carries `duplicate_name`
  /// when another food of the user's already has the name.
  Future<WriteResult> addCustomFood({
    required String name,
    required double caloriesPer100g,
    required double? proteinPer100g,
    required double? carbsPer100g,
    required double? fatPer100g,
    double? fiberPer100g = 0,
    String? servingDesc,
    double? servingG,
    bool submittedToDb = false,
    String? servingUnit,
  }) =>
      NutritionWriteService.instance.upsertCustomFood(
        name: name,
        caloriesPer100g: caloriesPer100g,
        proteinPer100g: proteinPer100g,
        carbsPer100g: carbsPer100g,
        fatPer100g: fatPer100g,
        fiberPer100g: fiberPer100g,
        servingDesc: servingDesc,
        servingG: servingG,
        submittedToDb: submittedToDb,
        servingUnit: servingUnit,
      );

  /// Edit the custom food [id] (the id as `FoodRepository.getCustomFoods`
  /// shows it) through the same writer.
  Future<WriteResult> editCustomFood({
    required String id,
    required String name,
    required double caloriesPer100g,
    required double? proteinPer100g,
    required double? carbsPer100g,
    required double? fatPer100g,
    double? fiberPer100g = 0,
    String? servingDesc,
    double? servingG,
    bool submittedToDb = false,
    String? servingUnit,
  }) =>
      NutritionWriteService.instance.upsertCustomFood(
        id: id,
        name: name,
        caloriesPer100g: caloriesPer100g,
        proteinPer100g: proteinPer100g,
        carbsPer100g: carbsPer100g,
        fatPer100g: fatPer100g,
        fiberPer100g: fiberPer100g,
        servingDesc: servingDesc,
        servingG: servingG,
        submittedToDb: submittedToDb,
        servingUnit: servingUnit,
      );

  /// Delete the custom food [id] (programme step 4b, OI-577) through the same
  /// writer's lock: local keys go, the cloud DELETE is queued and drained by
  /// the sync engine. `not_found` when no key holds the id any more.
  Future<WriteResult> deleteCustomFood(String id) =>
      NutritionWriteService.instance.deleteCustomFood(id);

  /// Whether the edit sheet offers "Delete food" (the step 4b switch
  /// `disable_custom_food_delete`, OI-583).
  bool get canDeleteCustomFood => SyncFlags.customFoodDeleteEnabled;

  /// Programme step 4c (OI-588): whether the sheet opens [row] read-only (a
  /// community-approved food; the lock switch `disable_custom_food_lock` is
  /// read HERE, never in a widget). A query: it mutates nothing.
  bool isCustomFoodLocked(Map row) => customFoodLocked(row,
      enabled: SyncFlags.customFoodLockEnabled);
}

final customFoodProvider =
    NotifierProvider<CustomFoodNotifier, void>(CustomFoodNotifier.new);

// ── Meal Type Selector ──────────────────────────────────────────

class MealTypeNotifier extends Notifier<String> {
  @override
  String build() => inferMealSlot(DateTime.now());

  /// Sets the current meal slot. Normalizes `'snack'` (the display-only
  /// singular used by `TodaysMealsCard._slotOrder`) to the canonical
  /// `'snacks'` write vocabulary `NutritionWriteService.isAllowedMealType`
  /// requires — obs 1 follow-up, diagnose
  /// `2026-09-20-meal-slot-vocabulary-and-reactivity-e1c5b8`.
  /// Without this, every write routed through a slot tapped from
  /// `TodaysMealsCard`'s Snack card silently failed `isAllowedMealType` and
  /// was dropped with no user-visible error.
  void select(String mealType) =>
      state = mealType == 'snack' ? 'snacks' : mealType;
}

final mealTypeProvider =
    NotifierProvider<MealTypeNotifier, String>(MealTypeNotifier.new);

// ── Scan Meal State ─────────────────────────────────────────────

class ScanMealNotifier extends Notifier<ScanMealState> {
  // Test seam for injecting failures in unit tests
  @visibleForTesting
  static Object? throwBeforeScanForTest;

  @override
  ScanMealState build() => const ScanMealState();

  /// Process a meal image via Edge Function.
  Future<void> scanImage(List<int> imageBytes) async {
    final owner = HiveUserSession.currentOwnerFullId;
    state = state.copyWith(isScanning: true, error: null);

    try {
      if (throwBeforeScanForTest != null) {
        throw throwBeforeScanForTest!;
      }

      final base64Image = base64Encode(imageBytes);

      final retryPlan = GatewayRetryPlan.forTap();
      final response = await SupabaseService.instance.callFunction(
        AppConstants.aiProxyFunction,
        body: {
          'type': 'scan_meal',
          'image': base64Image,
          ...retryPlan.bodyEntry,
        },
        maxColdStartRetries: retryPlan.maxColdStartRetries,
      );

      if (response.status == 200 && response.data != null) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;

        state = state.copyWith(
          isScanning: false,
          result: data,
        );
        // Test #11 M1: increment counter HERE — at the API-call site.
        // The Edge Function call already fired and consumed server quota;
        // the user may dismiss without saving but quota was spent. Client
        // counter must stay in sync with the server's abuse cap so the
        // "X remaining" UI is accurate regardless of save behaviour.
        // A7 / B5 D9-D10 — canonical provider path.
        unawaited(ref.read(usageCounterServiceProvider).increment(
          AppConstants.featureScanMealPro,
          ref.read(subscriptionServiceProvider).isPro(),
        ));
        // Refresh the "remaining today" chip immediately — the remaining
        // provider is otherwise invalidated only at midnight, so the chip
        // would stay stale until tomorrow.
        // ref.mounted guard: same shape as FoodLogNotifier.logFood (b7f3e2).
        if (ref.mounted) {
          ref.invalidate(scanMealRemainingProvider);
        }
        return;
      }

      // Round-2 plan review finding, 2026-09-20: this exit (a non-200 or
      // null-data response — a real ai-proxy failure, just not a thrown
      // exception) had no telemetry, unlike the catch block below it,
      // which Task 1 of this same batch instrumented. Same failure class,
      // same fix.
      unawaited(ErrorTelemetry.logEvent(
        'scan_meal_notifier_non_200_response',
        message: 'status=${response.status}',
      ));
      state = state.copyWith(
        isScanning: false,
        error: 'Could not analyse the image. Please try again.',
      );
    } catch (e, st) {
      // OI-428: an expected answer of the replay design, not a bug.
      final replayCode = requestReplayCodeOf(e);
      if (replayCode != null) {
        state = state.copyWith(
            isScanning: false, error: requestReplayCopy(replayCode));
        return;
      }
      if (noteFreeAiEnded(e, owner)) {
        state = state.copyWith(
            isScanning: false, error: PurchaseCopy.freeAiEnded);
        return;
      }
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'scan_meal_notifier_scan_image'));
      state = state.copyWith(
        isScanning: false,
        error: 'Scan failed. Check your connection and try again.',
      );
    }
  }

  void clear() => state = const ScanMealState();
}

class ScanMealState {
  final bool isScanning;
  final Map<String, dynamic>? result;
  final String? error;

  const ScanMealState({
    this.isScanning = false,
    this.result,
    this.error,
  });

  ScanMealState copyWith({
    bool? isScanning,
    Map<String, dynamic>? result,
    String? error,
  }) {
    return ScanMealState(
      isScanning: isScanning ?? this.isScanning,
      result: result ?? this.result,
      error: error,
    );
  }
}

final scanMealProvider =
    NotifierProvider<ScanMealNotifier, ScanMealState>(ScanMealNotifier.new);

// ── Cart Auditor State ──────────────────────────────────────────

class CartAuditorNotifier extends Notifier<CartAuditorState> {
  // Test seam for injecting failures in unit tests — mirrors
  // ScanMealNotifier.throwBeforeScanForTest above (A5/OI-226, f7a2c9).
  @visibleForTesting
  static Object? throwBeforeAnalyseForTest;

  @override
  CartAuditorState build() => const CartAuditorState();

  /// Process a grocery cart screenshot via Edge Function.
  Future<void> analyseCart(List<int> imageBytes) async {
    final owner = HiveUserSession.currentOwnerFullId;
    state = state.copyWith(isAnalysing: true, error: null);

    try {
      if (throwBeforeAnalyseForTest != null) {
        throw throwBeforeAnalyseForTest!;
      }
      final base64Image = base64Encode(imageBytes);

      final retryPlan = GatewayRetryPlan.forTap();
      final response = await SupabaseService.instance.callFunction(
        AppConstants.aiProxyFunction,
        body: {
          'type': 'cart_auditor',
          'image': base64Image,
          ...retryPlan.bodyEntry,
        },
        maxColdStartRetries: retryPlan.maxColdStartRetries,
      );

      if (response.status == 200 && response.data != null) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;

        state = state.copyWith(
          isAnalysing: false,
          result: data,
        );
        // Increment quota only on actual success — not on failure/error
        // A7 / B5 D9-D10 — canonical provider path.
        await ref.read(usageCounterServiceProvider).increment(
              AppConstants.featureCartAuditorPro,
              ref.read(subscriptionServiceProvider).isPro(),
            );
        // Refresh the "remaining today" chip immediately — the remaining
        // provider is otherwise invalidated only at midnight, so the chip
        // would stay stale until tomorrow.
        // ref.mounted guard: same shape as FoodLogNotifier.logFood (b7f3e2).
        if (ref.mounted) {
          ref.invalidate(cartAuditorRemainingProvider);
        }
        return;
      }

      // A5/OI-226 (f7a2c9, 2026-09-21): mirrors scanImage's own non-200
      // branch fix (round-2 plan review, 2026-09-20) — this is a real
      // ai-proxy failure, just not a thrown exception, and had zero
      // telemetry, the identical gap on this method's sibling one class up.
      unawaited(ErrorTelemetry.logEvent(
        'cart_auditor_notifier_non_200_response',
        message: 'status=${response.status}',
      ));
      state = state.copyWith(
        isAnalysing: false,
        error: 'Could not analyse the cart. Please try again.',
      );
    } catch (e, st) {
      // OI-428: an expected answer of the replay design, not a bug.
      final replayCode = requestReplayCodeOf(e);
      if (replayCode != null) {
        state = state.copyWith(
            isAnalysing: false, error: requestReplayCopy(replayCode));
        return;
      }
      if (noteFreeAiEnded(e, owner)) {
        state = state.copyWith(
            isAnalysing: false, error: PurchaseCopy.freeAiEnded);
        return;
      }
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'cart_auditor_notifier_analyse_cart'));
      state = state.copyWith(
        isAnalysing: false,
        error: 'Analysis failed. Check your connection and try again.',
      );
    }
  }

  void clear() => state = const CartAuditorState();
}

class CartAuditorState {
  final bool isAnalysing;
  final Map<String, dynamic>? result;
  final String? error;

  const CartAuditorState({
    this.isAnalysing = false,
    this.result,
    this.error,
  });

  CartAuditorState copyWith({
    bool? isAnalysing,
    Map<String, dynamic>? result,
    String? error,
  }) {
    return CartAuditorState(
      isAnalysing: isAnalysing ?? this.isAnalysing,
      result: result ?? this.result,
      error: error,
    );
  }
}

final cartAuditorProvider =
    NotifierProvider<CartAuditorNotifier, CartAuditorState>(
        CartAuditorNotifier.new);

// ── Usage Counter Providers ─────────────────────────────────────

/// Returns remaining AI text log count for display.
final aiTextLogRemainingProvider = Provider<int>((ref) {
  ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // A7 / B5 D9-D10 — canonical provider path.
  // OI-44 Unit 6 — PURE read: this is a Provider build body.
  final isPro = ref.read(subscriptionServiceProvider).proStateSnapshot();
  return ref
      .read(usageCounterServiceProvider)
      .remaining(AppConstants.featureAiTextLogPro, isPro);
});

/// Returns remaining scan meal count for display.
final scanMealRemainingProvider = Provider<int>((ref) {
  ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // A7 / B5 D9-D10 — canonical provider path.
  // OI-44 Unit 6 — PURE read: this is a Provider build body.
  final isPro = ref.read(subscriptionServiceProvider).proStateSnapshot();
  return ref
      .read(usageCounterServiceProvider)
      .remaining(AppConstants.featureScanMealPro, isPro);
});

/// Returns remaining cart auditor count for display.
final cartAuditorRemainingProvider = Provider<int>((ref) {
  ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // A7 / B5 D9-D10 — canonical provider path.
  // OI-44 Unit 6 — PURE read: this is a Provider build body.
  final isPro = ref.read(subscriptionServiceProvider).proStateSnapshot();
  return ref
      .read(usageCounterServiceProvider)
      .remaining(AppConstants.featureCartAuditorPro, isPro);
});

// ── Weekly Nutrition Data (real from Hive) ───────────────────────

class WeeklyNutritionData {
  final List<double> calories;
  final List<double> protein;
  final double avgCalories;
  final double avgProtein;
  final double calorieTarget;
  final double proteinTarget;
  /// True if the current week is incomplete (today is not Sunday).
  final bool isPartialWeek;

  const WeeklyNutritionData({
    this.calories = const [0, 0, 0, 0, 0, 0, 0],
    this.protein = const [0, 0, 0, 0, 0, 0, 0],
    this.avgCalories = 0,
    this.avgProtein = 0,
    this.calorieTarget = 2400,
    this.proteinTarget = 184,
    this.isPartialWeek = true,
  });
}

class WeeklyNutritionNotifier extends Notifier<WeeklyNutritionData> {
  @override
  WeeklyNutritionData build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return const WeeklyNutritionData();
    final nutritionBox = HiveService.instance.nutritionBox;
    final profile = UserRepository.instance.getProfile();
    final targets = _resolveNutritionTargets(profile);
    final calorieTarget = targets['daily_calories']!;
    final proteinTarget = targets['protein_grams']!;

    // The IST week of today, by date KEY (diagnose d7b3f1: a Monday taken
    // from `now` kept the time of day and put every later day one bar early).
    final todayKey = istDateStr(nowWall());

    final weekCalories = <double>[0, 0, 0, 0, 0, 0, 0];
    final weekProtein = <double>[0, 0, 0, 0, 0, 0, 0];

    for (final raw in nutritionBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['is_saved_meal'] == true) continue;
      final dateStr = log['date'] as String?;
      if (dateStr == null) continue;

      final dayIdx = weekIndexOfDateKey(dateStr, todayKey);
      if (dayIdx == null) continue;

      weekCalories[dayIdx] +=
          (log['total_calories'] as num?)?.toDouble() ?? 0;
      weekProtein[dayIdx] +=
          (log['total_protein'] as num?)?.toDouble() ?? 0;
    }

    int daysWithData = 0;
    double totalCals = 0;
    double totalProt = 0;
    for (int i = 0; i < 7; i++) {
      if (weekCalories[i] > 0) {
        daysWithData++;
        totalCals += weekCalories[i];
        totalProt += weekProtein[i];
      }
    }

    final avgCals = daysWithData > 0 ? totalCals / daysWithData : 0.0;
    final avgProt = daysWithData > 0 ? totalProt / daysWithData : 0.0;

    return WeeklyNutritionData(
      calories: weekCalories,
      protein: weekProtein,
      avgCalories: avgCals,
      avgProtein: avgProt,
      calorieTarget: calorieTarget,
      proteinTarget: proteinTarget,
      isPartialWeek: parseDayKey(todayKey)!.weekday != DateTime.sunday,
    );
  }
}

final weeklyNutritionProvider =
    NotifierProvider<WeeklyNutritionNotifier, WeeklyNutritionData>(
        WeeklyNutritionNotifier.new);

// ── Delete Nutrition Log ────────────────────────────────────────

class DeleteNutritionLogNotifier extends Notifier<void> {
  @override
  void build() {}

  /// Delegates to [NutritionWriteService.deleteLog] so legacy direct-Hive
  /// callers also pick up the per-table cloud delete + undo stash
  /// (Plan C-14).
  Future<void> delete(String logId) async {
    final result = await NutritionWriteService.instance
        .deleteLog(logKey: logId, allowUndo: true);
    if (!result.success) {
      // Fall through to a no-op; provider state stays at AsyncData(null).
      // Caller (UI) shows the snackbar based on its own context.
      return;
    }
  }
}

final deleteNutritionLogProvider =
    NotifierProvider<DeleteNutritionLogNotifier, void>(
        DeleteNutritionLogNotifier.new);

// ── Water Target Provider ─────────────────────────────────────────
//
// The user's daily water target (WaterTargetService holds the rule). Every
// water-target comparison watches [waterTargetProvider], through
// [waterGoalMetProvider] when it only needs "done" (2026-12-01, d2f7b8: the
// Profile daily-goals dot still compared against a hard-coded 3000 ml; the
// 11bcfb fix listed four sites and missed it).

/// A rest day's number and the user's own target. Call
/// `ref.invalidate(waterNumbersProvider)` after
/// [WaterTargetService.setUserOverride].
final waterNumbersProvider = Provider<WaterNumbers>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
  // A raw box read throws there; serve the empty value, and the token
  // flipping back re-runs this with the real data.
  if (token == '<anon>') {
    return (
      restMl: WaterTargetService.floorMl,
      ownMl: null,
      stepsFrom: WaterTargetService.stepsFromFor(null),
    );
  }
  // c8e4f1: the fields the rule reads (WaterTargetService.computeFromProfile),
  // and a restore, which does not touch the profile provider.
  ref.watch(userProfileProvider.select((p) => (
        p['current_weight_kg'],
        p['gender'],
        p['lifestyle_activity'],
      )));
  ref.watch(restoreCompletedTickProvider);
  return WaterTargetService.instance.numbers();
});

/// [planTrainsOn] over the strip's own rows, for one build of a provider: a
/// row that cannot be read is no training day, and is reported once.
bool? Function(String day) planDaysReader(Ref ref) {
  final rowFor =
      ref.read(workoutScheduleServiceProvider).getScheduleForDate;
  final now = nowWall();
  var reported = false;
  return (day) {
    try {
      return planTrainsOn(day, rowFor, now);
    } catch (e, st) {
      debugPrint('[planDaysReader] $day: $e');
      if (!reported) {
        reported = true;
        unawaited(ErrorTelemetry.recordNonFatal(e, st,
            reason: 'water_target_plan_day'));
      }
      return null;
    }
  };
}

/// What today's steps add to the target, in ml (AS8a); 0 with the user's own
/// target. It changes at a border only, not with every step.
final waterStepsProvider = Provider<int>((ref) {
  final numbers = ref.watch(waterNumbersProvider);
  if (numbers.ownMl != null) return 0;
  return ref.watch(
      todayStepsProvider.select((s) => waterStepsMl(s, numbers.stepsFrom)));
});

/// Today's target, and whether today is a training day of the plan: null when
/// it is neither that nor a rest day of it, or when the target is the user's
/// own, the same on every day. `stepsMl` is what the steps put on top of it,
/// less than [waterStepsProvider] says where the ceiling holds.
final waterTodayProvider =
    Provider<({int ml, bool? training, int stepsMl})>((ref) {
  final numbers = ref.watch(waterNumbersProvider);
  if (ref.watch(authUserIdTokenProvider) == '<anon>' || numbers.ownMl != null) {
    return (ml: waterOn(numbers, null, moreMl: 0), training: null, stepsMl: 0);
  }
  // Every workout write, plan change and midnight makes a new week.
  ref.watch(calendarWeekProvider);
  final training = planDaysReader(ref)(istTodayStr());
  final ml = waterOn(numbers, training, moreMl: ref.watch(waterStepsProvider));
  return (
    ml: ml,
    training: training,
    stepsMl: ml - waterOn(numbers, training, moreMl: 0),
  );
});

final waterTargetProvider =
    Provider<int>((ref) => ref.watch(waterTodayProvider).ml);

/// Whether today's water meets the user's own target: the ONE rule the Home
/// quick action and the Profile daily-goals dot both show (d2f7b8).
final waterGoalMetProvider = Provider<bool>(
    (ref) => ref.watch(waterIntakeProvider) >= ref.watch(waterTargetProvider));
