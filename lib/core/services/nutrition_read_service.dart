import 'package:icanbefitter/core/utils/ist_date.dart';

import 'hive_service.dart';
import 'sync/nutrition_slot_engine.dart' show nslotIsMealRow, nslotIsUuidMealRow;

/// Canonical READ service for nutrition-domain Hive surfaces.
///
/// Mirrors `NutritionWriteService` on the writer side. The per-item
/// Atwater fallback semantic (`kcal > 0 ? kcal : 4P+4C+9F`) used to
/// be re-implemented inline at every consumer that summed `items[]`.
/// Centralising the sum here prevents drift — when the writer's fallback
/// rule changes, only this file needs to update.
///
/// closes-OI: OI-02 (architecture-gap — no symmetric ReadServices)
///
/// Hive field-name contract (READ side — must agree with the writer
/// contract documented in docs/architecture/sync.md "Hive field-name contract"):
///
/// `nlog_*` rows (canonical, from `NutritionWriteService.logMeal`):
///   - `date`               : String (IST `YYYY-MM-DD`)
///   - `meal_type`          : String ∈ {breakfast,lunch,dinner,snacks}
///   - `total_calories`     : num
///   - `total_protein`      : num
///   - `total_carbs`        : num
///   - `total_fat`          : num
///   - `total_fiber`        : num
///   - `items[]`            : List<Map> — per-item rows
///     - `name`             : String
///     - `quantity_g`       : num
///     - `calories`         : num
///     - `protein`          : num
///     - `carbs`            : num
///     - `fat`              : num
///     - `fiber`            : num
///   - `is_saved_meal`      : bool (exclude from daily totals)
class NutritionReadService {
  NutritionReadService._();
  static final NutritionReadService instance = NutritionReadService._();

  // ─────────────────────────────────────────────────────────────
  //  Display-name derivation (shared SoT — Obs 2 2026-06-05)
  // ─────────────────────────────────────────────────────────────

  /// Last-resort meal-name sentinel. Distinct from 'Unknown' (the pre-12.6
  /// silent-failure tell) so telemetry can detect new shape regressions.
  static const String kFallbackMealName = 'Logged meal';

  /// Canonical display name for a nutrition log [meal] map. The writer
  /// (`NutritionWriteService.logMeal`) stores names ONLY inside `items[].name`
  /// (+ a `meal_type`), never a top-level `food_name`. Resolution order:
  ///   1. `items[].name` joined by ` · ` (most informative)
  ///   2. capitalized `meal_type` (e.g. "Breakfast")
  ///   3. capitalized [slot] label, when provided
  ///   4. [kFallbackMealName] — caller should emit `food_log_unknown_name`.
  /// BOTH the nutrition Today's-Meals card AND the home recent-logs provider
  /// MUST call this (not a private copy) so the displayed name can't drift —
  /// Obs 2: the home reader read `food_name`/`meal_name` the writer never wrote
  /// → every row rendered "Unknown".
  static String deriveMealDisplayName(Map<String, dynamic> meal,
      {String slot = ''}) {
    final itemsArr = meal['items'];
    if (itemsArr is List && itemsArr.isNotEmpty) {
      final names = itemsArr
          .whereType<Map>()
          .map((m) => (m['name'] as String?)?.trim())
          .whereType<String>()
          .where((n) => n.isNotEmpty)
          .toList();
      if (names.isNotEmpty) return names.join(' · ');
    }
    final mealType = (meal['meal_type'] as String?)?.trim();
    if (mealType != null && mealType.isNotEmpty) {
      return '${mealType[0].toUpperCase()}${mealType.substring(1)}';
    }
    if (slot.isNotEmpty) {
      return '${slot[0].toUpperCase()}${slot.substring(1)}';
    }
    return kFallbackMealName;
  }

  /// [deriveMealDisplayName] cut to at most [maxRunes] runes (OI-493), for the
  /// places a long multi-item name would be costly: the coach snapshot (rule 18
  /// budget), the `recent_deletes` entry and a template's default name.
  static String shortMealDisplayName(Map<String, dynamic> meal,
          {String slot = '', int maxRunes = 80}) =>
      cutToRunes(deriveMealDisplayName(meal, slot: slot), maxRunes);

  /// [text] cut to at most [maxRunes] runes. Counting runes, not UTF-16 units,
  /// never leaves a lone surrogate, which a jsonb column rejects.
  static String cutToRunes(String text, int maxRunes) {
    final runes = text.runes;
    if (runes.length <= maxRunes) return text;
    return String.fromCharCodes(runes.take(maxRunes));
  }

  // ─────────────────────────────────────────────────────────────
  //  Macro summation primitives
  // ─────────────────────────────────────────────────────────────

  /// The rows a day's totals count: every map dated the IST day of [date]
  /// that is not a saved meal. [totalMacrosForDate] sums exactly these, and
  /// the coach snapshot's `meals_today` groups exactly these (OI-538 Landing
  /// 3b), so a meal is in the day's total if and only if it is in the list.
  List<Map<String, dynamic>> loggedRowsForDate(DateTime date) =>
      loggedRowsForDayKey(istDateStr(date));

  /// [loggedRowsForDate] for a day already named by its IST key: a past day
  /// must not go through a `DateTime` (diagnose 5b2d71).
  List<Map<String, dynamic>> loggedRowsForDayKey(String dayKey) {
    final rows = <Map<String, dynamic>>[];
    for (final raw in HiveService.instance.nutritionBox.values) {
      if (raw is! Map) continue;
      final log = Map<String, dynamic>.from(raw);
      if (log['date'] != dayKey) continue;
      if (log['is_saved_meal'] == true) continue;
      rows.add(log);
    }
    return rows;
  }

  /// Was a meal ever logged on this account? The rows of [loggedRowsForDayKey],
  /// of any day.
  bool hasAnyLoggedRow() {
    final box = HiveService.instance.nutritionBox;
    return box.keys.any((key) {
      final raw = box.get(key);
      return nslotIsUuidMealRow(key, raw) ||
          (nslotIsMealRow(key, raw) && (raw as Map)['is_saved_meal'] != true);
    });
  }

  /// Sums every `nlog_*` row whose stamped `date` matches the IST
  /// calendar date of [date]. Excludes `is_saved_meal: true` rows
  /// (those are templates, not actual logs).
  ///
  /// Returns a 5-key map: `calories`, `protein`, `carbs`, `fat`, `fiber`.
  /// All values are `num`; callers cast as needed.
  ///
  /// Date-key formula mirrors `NutritionWriteService.logMeal` exactly:
  /// the writer stamps `'date': istDateStr(date)`, so the reader MUST
  /// also derive the query key via `istDateStr(date)` to match the IST
  /// `YYYY-MM-DD` value documented in the field-name contract above.
  /// (The prior device-local `${date.year}-…` formula silently missed
  /// the row for any device whose local date differed from IST.)
  Map<String, num> totalMacrosForDate(DateTime date) {
    num calories = 0;
    num protein = 0;
    num carbs = 0;
    num fat = 0;
    num fiber = 0;

    for (final log in loggedRowsForDate(date)) {
      calories += (log['total_calories'] as num?) ?? 0;
      protein += (log['total_protein'] as num?) ?? 0;
      carbs += (log['total_carbs'] as num?) ?? 0;
      fat += (log['total_fat'] as num?) ?? 0;
      fiber += (log['total_fiber'] as num?) ?? 0;
    }

    return {
      'calories': calories,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'fiber': fiber,
    };
  }

  /// Sums macros across a per-item list (the `items[]` array on an
  /// `nlog_*` row, or a fresh list being prepared for a write).
  ///
  /// Applies Atwater fallback per item: when `calories <= 0`, computes
  /// `4*protein + 4*carbs + 9*fat`. This mirrors `FoodItem.kcalWithFallback`
  /// in `nutrition_write_source.dart` so writer + reader can never drift.
  ///
  /// Returns the same 5-key shape as [totalMacrosForDate]. Pass-through
  /// `0` totals when `items` is empty.
  static Map<String, num> totalMacrosFromItems(List<dynamic> items) {
    num calories = 0;
    num protein = 0;
    num carbs = 0;
    num fat = 0;
    num fiber = 0;

    for (final raw in items) {
      if (raw is! Map) continue;
      final p = (raw['protein'] as num?) ?? 0;
      final c = (raw['carbs'] as num?) ?? 0;
      final f = (raw['fat'] as num?) ?? 0;
      final fib = (raw['fiber'] as num?) ?? 0;
      final rawCals = (raw['calories'] as num?) ?? 0;
      final cals = rawCals > 0 ? rawCals : (4 * p) + (4 * c) + (9 * f);

      calories += cals;
      protein += p;
      carbs += c;
      fat += f;
      fiber += fib;
    }

    return {
      'calories': calories,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'fiber': fiber,
    };
  }
}
