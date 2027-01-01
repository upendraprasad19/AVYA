// What a past day shows under TODAY'S MEALS (docs/plans/meal-history-by-day.md).
//
// Pure: stored rows in, view out; no Hive, no Riverpod. The day's totals and
// status come from the History screen's own builder and rule, the slots from
// the rule today's card uses, so a past day here never disagrees with either.
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/utils/meal_card_slot.dart';

import 'nutrition_history.dart';

const _slots = ['breakfast', 'lunch', 'dinner', 'snack'];
const _weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
const _months = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

/// One food of a past meal.
class PastFood {
  const PastFood({
    required this.name,
    required this.kcal,
    this.amount,
    this.protein,
  });

  final String name;

  /// The AI's own words ("2 rotis"), else the grams; null when the app knows
  /// neither ([foodAmountText]).
  final String? amount;

  /// Grams; null when the user never entered it (a blank own-food value).
  final int? protein;
  final int kcal;
}

/// One meal slot of a past day, every entry of it together.
class PastSlot {
  const PastSlot({
    required this.slot,
    this.foods = const [],
    this.kcal = 0,
    this.protein = 0,
    this.firstLoggedAt,
    this.totalDiffers = false,
    this.relogKeys = const [],
  });

  /// `breakfast`, `lunch`, `dinner` or `snack` ([mealCardSlotOf]).
  final String slot;
  final List<PastFood> foods;

  /// The STORED totals (a hand edit included), rounded once.
  final int kcal, protein;
  final DateTime? firstLoggedAt;

  /// The stored calories are not what the foods add up to.
  final bool totalDiffers;

  /// The keys of every entry, to log the slot again; empty when one of them
  /// cannot be copied ([canRelog]): half a meal is never offered.
  final List<String> relogKeys;
}

class PastDay {
  const PastDay({
    required this.dayKey,
    required this.slots,
    this.kcal = 0,
    this.protein = 0,
    this.targetKcal,
    this.targetProtein,
  });

  final String dayKey;

  /// Always four, in the order of the card.
  final List<PastSlot> slots;
  final int kcal, protein;

  /// Both null when the day is not compared with a target.
  final int? targetKcal, targetProtein;

  bool get isEmpty => slots.every((s) => s.foods.isEmpty);
}

/// The first day with a meal and all days with one, up to today.
typedef MealDays = ({String? firstDay, Set<String> logged});

/// Whole grams, or null when the app does not know the amount: 100 g is the
/// placeholder the AI tab, the scan and the coach store.
String? foodAmountText(double quantityG) =>
    quantityG.isFinite && quantityG > 0 && quantityG != 100
        ? '${quantityG.round()} g'
        : null;

/// `TODAY'S MEALS`, `YESTERDAY'S MEALS` or `MEALS · TUE 22 DEC`.
String mealsDayTitle(String dayKey, String todayKey) {
  final day = parseDayKey(dayKey);
  final today = parseDayKey(todayKey);
  if (day == null || today == null || dayKey == todayKey) {
    return "TODAY'S MEALS";
  }
  if (today.difference(day).inDays == 1) return "YESTERDAY'S MEALS";
  return 'MEALS · ${_weekdays[day.weekday - 1]} ${day.day} '
      '${_months[day.month - 1]}';
}

/// Days up to [maxDays] back are looked at: one garbled old row must not
/// stretch the calendar over decades.
MealDays mealDaysOf(List<Object?> rows, String todayKey,
    {required int maxDays}) {
  final today = parseDayKey(todayKey);
  // Not `firstMealDay`: it skips a row with no meal type, which this section
  // shows under snacks.
  String? from;
  for (final raw in rows) {
    final row = countedRow(raw);
    if (row == null) continue;
    final day = rowDay(row);
    if (from == null || day.compareTo(from) < 0) from = day;
  }
  if (today == null || from == null) return (firstDay: null, logged: const {});
  final floor = dayKeyOf(today.subtract(Duration(days: maxDays - 1)));
  if (from.compareTo(floor) < 0) from = floor;
  final logged = {
    for (final d in buildNutritionDays(rows, const {},
        fromDay: from, toDay: todayKey))
      if (d.logged) d.date,
  };
  return (firstDay: logged.isEmpty ? null : logged.first, logged: logged);
}

PastDay buildPastDay({
  required String dayKey,
  required String todayKey,
  required List<Map<String, dynamic>> rows,
  required DayTarget? target,
}) {
  final bySlot = {for (final s in _slots) s: <Map<String, dynamic>>[]};
  for (final row in rows) {
    bySlot[mealCardSlotOf(row)]!.add(row);
  }
  final built = buildNutritionDays(rows, const {},
      fromDay: dayKey, toDay: dayKey);
  final day = built.isEmpty ? NutritionDay(date: dayKey) : built.single;
  final status = dayStatusOf(day, target, todayKey);
  final compared = target != null &&
      !target.assumed &&
      status != DayStatus.partial &&
      status != DayStatus.notLogged;
  return PastDay(
    dayKey: dayKey,
    slots: [for (final s in _slots) _slotOf(s, bySlot[s]!)],
    kcal: day.calories.round(),
    protein: day.protein.round(),
    targetKcal: compared ? target.calories.round() : null,
    targetProtein: compared ? target.protein.round() : null,
  );
}

double _total(Map<String, dynamic> row, String key) {
  final v = row[key];
  return v is num && v.isFinite ? v.toDouble() : 0;
}

DateTime? _loggedAt(Map<String, dynamic> row) {
  final v = row['created_at'];
  return v is String ? DateTime.tryParse(v)?.toUtc() : null;
}

/// The stored name of an entry whose foods cannot be read. Never throws.
String _entryName(Map<String, dynamic> row, String slot) {
  try {
    return NutritionReadService.deriveMealDisplayName(row, slot: slot);
  } catch (_) {
    return NutritionReadService.kFallbackMealName;
  }
}

PastSlot _slotOf(String slot, List<Map<String, dynamic>> unordered) {
  if (unordered.isEmpty) return PastSlot(slot: slot);
  // By time; entries without one stay last, in their stored order.
  final entries = [for (final (i, r) in unordered.indexed) (i, _loggedAt(r), r)]
    ..sort((a, b) {
      final (ai, at, _) = a;
      final (bi, bt, _) = b;
      if (at == null || bt == null) {
        if (at == bt) return ai.compareTo(bi);
        return at == null ? 1 : -1;
      }
      final c = at.compareTo(bt);
      return c != 0 ? c : ai.compareTo(bi);
    });

  final foods = <PastFood>[];
  final keys = <String>[];
  var kcal = 0.0, protein = 0.0, foodKcal = 0.0;
  var copyable = true;
  for (final (_, _, row) in entries) {
    final stored = _total(row, 'total_calories');
    final storedProtein = _total(row, 'total_protein');
    kcal += stored;
    protein += storedProtein;

    final items = row['items'];
    final readable = [
      if (items is List)
        for (final raw in items) ?readFoodItem(raw),
    ];
    for (final f in readable) {
      foodKcal += f.kcalWithFallback;
      foods.add(PastFood(
        name: f.name.trim().isEmpty ? 'Food' : f.name.trim(),
        amount: f.amountText ?? foodAmountText(f.quantityG),
        protein: f.unknown.contains('protein')
            ? null
            : f.protein.round(),
        kcal: f.kcalWithFallback.round(),
      ));
    }
    if (readable.isEmpty) {
      foodKcal += stored;
      foods.add(PastFood(
        name: _entryName(row, slot),
        protein: storedProtein.round(),
        kcal: stored.round(),
      ));
    }

    final key = row['id'] ?? row['log_key'];
    if (key is String && key.isNotEmpty && canRelog(row)) {
      keys.add(key);
    } else {
      copyable = false;
    }
  }
  return PastSlot(
    slot: slot,
    foods: foods,
    kcal: kcal.round(),
    protein: protein.round(),
    firstLoggedAt: entries.first.$2,
    totalDiffers: (kcal - foodKcal).abs() > entries.length,
    relogKeys: copyable ? keys : const [],
  );
}
