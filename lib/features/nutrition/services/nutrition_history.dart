// Nutrition History: the since-day-one daily series and everything the
// History screen derives from it (plan docs/plans/nutrition-history.md).
//
// Pure: no Hive, no Riverpod. Day totals use the SAME row predicate as
// `NutritionReadService.totalMacrosForDate`, so a day here always equals the
// day the rest of the app shows. All calendar maths runs on IST date KEYS
// parsed as UTC calendar dates, never on a device-local `DateTime`.

// `parseDayKey` lives in lib/core/utils/day_key.dart since OI-538 4e-ii-a2-i (the
// weight-change rule in lib/core needs it); re-exported so callers are unchanged.
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';

export 'package:icanbefitter/core/utils/day_key.dart' show parseDayKey, dayKeyOf;

// `dayKeyOf` moved unchanged to lib/core/utils/day_key.dart (AS1b, OI-703: the
// weight trend in lib/core needs it) and is re-exported above, so its callers
// here and in nutrition_history_provider.dart are unchanged. These four lines
// keep the rest of this file on its old line numbers.

/// The Monday (as a day key) of the week holding [dayKey].
String mondayOfDayKey(String dayKey) {
  final d = parseDayKey(dayKey)!;
  return dayKeyOf(d.subtract(Duration(days: d.weekday - 1)));
}

/// 0 (Monday) .. 6 (Sunday) when [dateKey] is in the week of [todayKey], else
/// null. Calendar-day difference between two keys (diagnose d7b3f1: a
/// difference taken from a `DateTime` that kept its time of day put every day
/// after Monday one bar early).
int? weekIndexOfDateKey(String dateKey, String todayKey) {
  final date = parseDayKey(dateKey);
  final today = parseDayKey(todayKey);
  if (date == null || today == null) return null;
  final monday = today.subtract(Duration(days: today.weekday - 1));
  final idx = date.difference(monday).inDays;
  if (idx < 0 || idx > 6) return null;
  return idx;
}

// ── Daily series ─────────────────────────────────────────────────

const kMealSlots = <String>['breakfast', 'lunch', 'dinner', 'snacks'];

/// The slot a `meal_type` belongs to: breakfast / lunch / dinner, everything
/// else (incl. `snack` and a missing value) is snacks.
String mealSlotOf(Object? mealType) {
  final s = mealType is String ? mealType.toLowerCase() : '';
  if (s == 'breakfast' || s == 'lunch' || s == 'dinner') return s;
  return 'snacks';
}

/// The slot of a counted row that is a MEAL ROW (its `meal_type` is a String),
/// else null: a row with no meal type is in no slot. The one place this file
/// reads the field (AS1b4, OI-712): the day builder's `logged` and
/// [NutritionDay.mealSlots], [firstMealDay] and [topFoods] all ask it, so the
/// good-logging-day rule and the per-meal favourites cannot disagree.
String? mealRowSlot(Map<dynamic, dynamic> countedRow) {
  final type = countedRow['meal_type'];
  return type is String ? mealSlotOf(type) : null;
}

class NutritionDay {
  /// IST `yyyy-MM-dd`.
  final String date;

  /// At least one meal row (a counted row with a `meal_type`), or calories.
  final bool logged;
  final double calories, protein, carbs, fat, fiber;

  /// 0 = none logged.
  final int waterMl;

  /// Calories per slot of [kMealSlots]; sums to [calories].
  final Map<String, double> caloriesBySlot;

  /// Protein per slot of [kMealSlots]; sums to [protein].
  final Map<String, double> proteinBySlot;

  /// The slots of [kMealSlots] that hold at least one meal row ([mealRowSlot]).
  /// Filled by [buildNutritionDays]; a day built by hand has none unless it
  /// passes them. NOT the keys of [caloriesBySlot]: a row with no meal type is
  /// summed under `snacks` there (the sums must equal the day's totals) and is
  /// in no slot here.
  final Set<String> mealSlots;

  const NutritionDay({
    required this.date,
    this.logged = false,
    this.calories = 0,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.fiber = 0,
    this.waterMl = 0,
    this.caloriesBySlot = const {},
    this.proteinBySlot = const {},
    this.mealSlots = const {},
  });
}

/// [raw] as a counted row, or null: the same predicate as
/// `totalMacrosForDate` (a Map whose `date` is a day key, not a saved meal;
/// that reader matches a day key by equality, so no other shape can count). Read
/// its day with [rowDay].
Map<dynamic, dynamic>? countedRow(Object? raw) {
  if (raw is! Map) return null;
  if (raw['is_saved_meal'] == true) return null;
  final date = raw['date'];
  return date is String && parseDayKey(date) != null ? raw : null;
}

String rowDay(Map<dynamic, dynamic> countedRow) => countedRow['date'] as String;

double _n(Object? v) => v is num ? v.toDouble() : 0.0;

class _Acc {
  double cal = 0, pro = 0, carb = 0, fat = 0, fib = 0;
  bool meal = false;
  final slots = <String, double>{};
  final pslots = <String, double>{};
  final mealSlots = <String>{};
}

/// The first day with a meal row in [nutritionRows], or null.
String? firstMealDay(Iterable<Object?> nutritionRows) {
  String? first;
  for (final raw in nutritionRows) {
    final row = countedRow(raw);
    if (row == null) continue;
    final day = rowDay(row);
    if (mealRowSlot(row) == null) continue;
    if (first == null || day.compareTo(first) < 0) first = day;
  }
  return first;
}

/// One pass over [nutritionRows]; a continuous list from [fromDay] to [toDay]
/// (IST keys, inclusive). A day with no row has `logged == false` and zeros.
List<NutritionDay> buildNutritionDays(
  Iterable<Object?> nutritionRows,
  Map<String, int> waterByDay, {
  required String fromDay,
  required String toDay,
}) {
  final from = parseDayKey(fromDay);
  final to = parseDayKey(toDay);
  if (from == null || to == null || to.isBefore(from)) return const [];

  final acc = <String, _Acc>{};
  for (final raw in nutritionRows) {
    final row = countedRow(raw);
    if (row == null) continue;
    final day = rowDay(row);
    if (day.compareTo(fromDay) < 0 || day.compareTo(toDay) > 0) continue;
    final a = acc[day] ??= _Acc();
    final kcal = _n(row['total_calories']);
    a.cal += kcal;
    final pro = _n(row['total_protein']);
    a.pro += pro;
    a.carb += _n(row['total_carbs']);
    a.fat += _n(row['total_fat']);
    a.fib += _n(row['total_fiber']);
    final mealSlot = mealRowSlot(row);
    if (mealSlot != null) {
      a.meal = true;
      a.mealSlots.add(mealSlot);
    }
    // Every counted row is summed, a row with no meal type under the slot of
    // a missing type, so the slot sums equal the day's totals.
    final slot = mealSlot ?? mealSlotOf(null);
    a.slots[slot] = (a.slots[slot] ?? 0) + kcal;
    a.pslots[slot] = (a.pslots[slot] ?? 0) + pro;
  }

  final out = <NutritionDay>[];
  for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) {
    final key = dayKeyOf(d);
    final a = acc[key];
    final water = waterByDay[key] ?? 0;
    if (a == null) {
      out.add(NutritionDay(date: key, waterMl: water));
      continue;
    }
    out.add(NutritionDay(
      date: key,
      logged: a.meal || a.cal > 0,
      calories: a.cal,
      protein: a.pro,
      carbs: a.carb,
      fat: a.fat,
      fiber: a.fib,
      waterMl: water,
      caloriesBySlot: Map.unmodifiable(a.slots),
      proteinBySlot: Map.unmodifiable(a.pslots),
      mealSlots: Set.unmodifiable(a.mealSlots),
    ));
  }
  return out;
}

// ── Day status ───────────────────────────────────────────────────

/// The target in force on a day. [assumed] = the day precedes the first
/// recorded target, so the earliest known one is used.
typedef DayTarget = ({
  double calories,
  double protein,
  double carbs,
  double fat,
  bool assumed,
});

typedef DayTargetOf = DayTarget? Function(String day);

enum DayStatus {
  notLogged,

  /// Today with at least one meal: never judged.
  inProgress,

  /// Logged, but under [kPartialDayShare] of the target: never judged.
  partial,

  /// A complete day with no known target.
  logged,
  onTarget,

  /// Calories inside the band, protein under its share.
  lowProtein,
  under,
  over;

  /// A full day of eating: the only days averages, hit-rates, runs, patterns
  /// and insights use.
  bool get isComplete =>
      this == logged ||
      this == onTarget ||
      this == lowProtein ||
      this == under ||
      this == over;
}

const double kPartialDayShare = 0.25;

/// Partial-day floor when no target is known.
const double kPartialDayFloorKcal = 300;
const double kOnTargetCalorieBand = 0.10;
const double kOnTargetProteinShare = 0.90;

/// On target = calories within 10 % of the target AND protein at least 90 %
/// of its target (founder rule 2026-11-25). Calories in the band with protein
/// short is [DayStatus.lowProtein], never "under" (that word is about calories).
DayStatus dayStatusOf(NutritionDay day, DayTarget? target, String todayKey) {
  if (!day.logged) return DayStatus.notLogged;
  if (day.date == todayKey) return DayStatus.inProgress;
  final floor = target == null
      ? kPartialDayFloorKcal
      : target.calories * kPartialDayShare;
  if (day.calories < floor) return DayStatus.partial;
  if (target == null) return DayStatus.logged;
  final band = target.calories * kOnTargetCalorieBand;
  final diff = day.calories - target.calories;
  if (diff > band) return DayStatus.over;
  if (diff < -band) return DayStatus.under;
  if (day.protein >= target.protein * kOnTargetProteinShare) {
    return DayStatus.onTarget;
  }
  return DayStatus.lowProtein;
}

// ── Good logging days (AS1b4, OI-712) ────────────────────────────

/// Slots a day needs to be a good logging day.
const int kGoodLoggingDaySlots = 2;

/// A good logging day: meals logged in [kGoodLoggingDaySlots] or more slots
/// ([NutritionDay.mealSlots]). It reads the day alone. NOT a complete day
/// ([DayStatus.isComplete]): two slots can total a few hundred kcal.
bool isGoodLoggingDay(NutritionDay day) =>
    day.mealSlots.length >= kGoodLoggingDaySlots;

/// The days before today that [loggingConsistency] looks at.
const int kLoggingWindowDays = 28;

/// Good logging days a week the app asks for.
const int kGoodLoggingDaysAskPerWeek = 3;

/// One 7-day block of the logging window. [fromDay] is the block's nominal
/// start (also when the user's history starts inside it); [days] = its days
/// inside the history, 1 to 7; [weekendGoodDay] = a good logging day on a
/// Saturday or Sunday (data for a reader's own bar, not part of the ask).
typedef LoggingWeek = ({
  String fromDay,
  int days,
  int goodDays,
  bool weekendGoodDay,
});

/// Good logging days over the last [kLoggingWindowDays] days before today.
/// [fromDay] / [toDay]: the window's first and last day, null when it is
/// empty. [perWeek] is a mean (null under 7 window days), never the ask.
/// [weeks]: the window's 7-day blocks, oldest first. [confidence] follows
/// [windowDays] alone: `high` is a full window of history, and 0 good days in
/// it is a confident "0 a week".
typedef LoggingConsistency = ({
  String? fromDay,
  String? toDay,
  int goodDays,
  int windowDays,
  double? perWeek,
  List<LoggingWeek> weeks,
  FactConfidence confidence,
});

/// The learned fact "good logging days per week" (athlete state, AS1b4).
///
/// [days] must be the ONE History series: [buildNutritionDays] from the
/// earlier of the onboarding day and the first meal day (a reader that holds
/// `List<JudgedDay>` passes each `.day`); another start gives another rate.
/// The window runs on day keys alone: its last day is the day before
/// [todayKey] (today is still being logged), its first the later of
/// [todayKey] minus [kLoggingWindowDays] days and the earliest day key in
/// [days]. Any list is defined: an entry whose date is not a day key or lies
/// outside the window is ignored, order does not matter, a key that occurs
/// twice counts once and its last entry decides, and a day missing from the
/// list is a day with no meal. It ends one day before the weight trend's
/// window, which includes today.
LoggingConsistency loggingConsistency(List<NutritionDay> days, String todayKey) {
  const empty = (
    fromDay: null,
    toDay: null,
    goodDays: 0,
    windowDays: 0,
    perWeek: null,
    weeks: <LoggingWeek>[],
    confidence: FactConfidence.notEnoughData,
  );
  final today = parseDayKey(todayKey);
  if (today == null) return empty;
  final nominal = today.subtract(const Duration(days: kLoggingWindowDays));
  final last = today.subtract(const Duration(days: 1));

  DateTime? earliest;
  final good = <String, bool>{};
  for (final d in days) {
    final date = parseDayKey(d.date);
    if (date == null) continue;
    if (earliest == null || date.isBefore(earliest)) earliest = date;
    if (date.isBefore(nominal) || date.isAfter(last)) continue;
    good[d.date] = isGoodLoggingDay(d);
  }
  if (earliest == null) return empty;
  final first = earliest.isAfter(nominal) ? earliest : nominal;
  if (first.isAfter(last)) return empty;

  final windowDays = last.difference(first).inDays + 1;
  final weeks = <LoggingWeek>[];
  var goodDays = 0;
  for (var i = 0; i < kLoggingWindowDays ~/ 7; i++) {
    final blockStart = nominal.add(Duration(days: 7 * i));
    var inHistory = 0, goodInBlock = 0, weekend = false;
    for (var k = 0; k < 7; k++) {
      final date = blockStart.add(Duration(days: k));
      if (date.isBefore(first)) continue;
      inHistory++;
      final key = dayKeyOf(date);
      if (good[key] != true) continue;
      goodInBlock++;
      if (isWeekendDayKey(key)) weekend = true;
    }
    if (inHistory == 0) continue;
    goodDays += goodInBlock;
    weeks.add((
      fromDay: dayKeyOf(blockStart),
      days: inHistory,
      goodDays: goodInBlock,
      weekendGoodDay: weekend,
    ));
  }
  return (
    fromDay: dayKeyOf(first),
    toDay: dayKeyOf(last),
    goodDays: goodDays,
    windowDays: windowDays,
    perWeek: windowDays < 7 ? null : goodDays * 7 / windowDays,
    weeks: weeks,
    confidence: windowDays < 7
        ? FactConfidence.notEnoughData
        : windowDays < 14
            ? FactConfidence.low
            : windowDays < kLoggingWindowDays
                ? FactConfidence.medium
                : FactConfidence.high,
  );
}

/// The ask: a whole week with [kGoodLoggingDaysAskPerWeek] or more good
/// logging days. Nothing about weekends: a reader with a stricter bar (the
/// burn fact) reads [LoggingWeek.weekendGoodDay] itself.
bool meetsLoggingAsk(LoggingWeek week) =>
    week.days == 7 && week.goodDays >= kGoodLoggingDaysAskPerWeek;

/// A day with its target and status.
class JudgedDay {
  final NutritionDay day;
  final DayTarget? target;
  final DayStatus status;

  /// The water target of the day; 0 where the reader asked for none.
  final int waterTargetMl;
  const JudgedDay(this.day, this.target, this.status, {this.waterTargetMl = 0});

  String get date => day.date;
  bool get isComplete => status.isComplete;
}

List<JudgedDay> judgeDays(
  List<NutritionDay> days,
  DayTargetOf targetOf,
  String todayKey, {
  int Function(String day)? waterTargetOf,
}) =>
    [
      for (final d in days)
        () {
          final t = targetOf(d.date);
          return JudgedDay(d, t, dayStatusOf(d, t, todayKey),
              waterTargetMl: waterTargetOf?.call(d.date) ?? 0);
        }(),
    ];

// ── Metrics ──────────────────────────────────────────────────────

enum NutritionMetric { calories, protein, carbs, fat, fiber, water }

double metricValue(NutritionDay d, NutritionMetric m) {
  switch (m) {
    case NutritionMetric.calories:
      return d.calories;
    case NutritionMetric.protein:
      return d.protein;
    case NutritionMetric.carbs:
      return d.carbs;
    case NutritionMetric.fat:
      return d.fat;
    case NutritionMetric.fiber:
      return d.fiber;
    case NutritionMetric.water:
      return d.waterMl.toDouble();
  }
}

/// The target of [m] on a day; null for fibre (no target), water (its own,
/// [JudgedDay.waterTargetMl]) and an unknown target.
double? metricTarget(DayTarget? t, NutritionMetric m) {
  if (t == null) return null;
  switch (m) {
    case NutritionMetric.calories:
      return t.calories;
    case NutritionMetric.protein:
      return t.protein;
    case NutritionMetric.carbs:
      return t.carbs;
    case NutritionMetric.fat:
      return t.fat;
    case NutritionMetric.fiber:
    case NutritionMetric.water:
      return null;
  }
}

/// Whether [j] enters the aggregates of [m]: a complete day for food
/// metrics; for water a past day with any water logged.
bool countsFor(JudgedDay j, NutritionMetric m, String todayKey) {
  if (m == NutritionMetric.water) {
    return j.day.waterMl > 0 && j.date != todayKey;
  }
  return j.isComplete;
}

/// Per day, the average of [m] over the counting days among it and the
/// [window] - 1 days before it; null where no day in the window counts.
List<double?> rollingAverage(
  List<JudgedDay> days,
  NutritionMetric m,
  String todayKey, {
  int window = 7,
}) {
  final out = List<double?>.filled(days.length, null);
  for (var i = 0; i < days.length; i++) {
    var sum = 0.0;
    var n = 0;
    for (var k = i; k >= 0 && k > i - window; k--) {
      if (!countsFor(days[k], m, todayKey)) continue;
      sum += metricValue(days[k].day, m);
      n++;
    }
    if (n > 0) out[i] = sum / n;
  }
  return out;
}

double? _avg(Iterable<double> xs) {
  var sum = 0.0;
  var n = 0;
  for (final x in xs) {
    sum += x;
    n++;
  }
  return n == 0 ? null : sum / n;
}

/// Average of [m] over the counting days of [days], with the sample size.
({double? avg, int n}) averageOf(
  List<JudgedDay> days,
  NutritionMetric m,
  String todayKey,
) {
  final xs = [
    for (final j in days)
      if (countsFor(j, m, todayKey)) metricValue(j.day, m),
  ];
  return (avg: _avg(xs), n: xs.length);
}

/// [averageOf] calories or protein beside the average of the targets that were
/// in force on the SAME days (OI-793): a target can change inside [days]. Days
/// without one are in neither number, unless no counting day has one: then
/// [target] is null and [avg] is [averageOf]'s.
({double? avg, double? target, int n}) averageWithTarget(
  List<JudgedDay> days,
  NutritionMetric m,
  String todayKey,
) {
  assert(m == NutritionMetric.calories || m == NutritionMetric.protein);
  final counted = [
    for (final j in days)
      if (j.target != null && countsFor(j, m, todayKey)) j,
  ];
  if (counted.isEmpty) {
    final (:avg, :n) = averageOf(days, m, todayKey);
    return (avg: avg, target: null, n: n);
  }
  return (
    avg: averageOf(counted, m, todayKey).avg,
    target: _avg([
      for (final j in counted)
        m == NutritionMetric.calories
            ? j.target!.calories
            : j.target!.protein,
    ]),
    n: counted.length,
  );
}

// ── Weekly buckets (IST Monday weeks, complete days only) ────────

class WeekBucket {
  final String monday;

  /// Complete days in the week (the sample behind every average here).
  final int completeDays;
  final double avgCalories, avgProtein, avgCarbs, avgFat;

  /// Share of macro calories (protein 4, carbs 4, fat 9 kcal/g); they sum to
  /// 1, or are all 0 when the week has no macro grams.
  final double proteinShare, carbShare, fatShare;

  const WeekBucket({
    required this.monday,
    required this.completeDays,
    required this.avgCalories,
    required this.avgProtein,
    required this.avgCarbs,
    required this.avgFat,
    required this.proteinShare,
    required this.carbShare,
    required this.fatShare,
  });
}

/// One bucket per week that has at least one complete day, oldest first.
List<WeekBucket> weeklyBuckets(List<JudgedDay> days) {
  final byWeek = <String, List<NutritionDay>>{};
  for (final j in days) {
    if (!j.isComplete) continue;
    (byWeek[mondayOfDayKey(j.date)] ??= []).add(j.day);
  }
  final mondays = byWeek.keys.toList()..sort();
  return [
    for (final monday in mondays)
      () {
        final ds = byWeek[monday]!;
        final n = ds.length;
        final p = ds.fold(0.0, (s, d) => s + d.protein) / n;
        final c = ds.fold(0.0, (s, d) => s + d.carbs) / n;
        final f = ds.fold(0.0, (s, d) => s + d.fat) / n;
        final macroKcal = p * 4 + c * 4 + f * 9;
        return WeekBucket(
          monday: monday,
          completeDays: n,
          avgCalories: ds.fold(0.0, (s, d) => s + d.calories) / n,
          avgProtein: p,
          avgCarbs: c,
          avgFat: f,
          proteinShare: macroKcal > 0 ? p * 4 / macroKcal : 0,
          carbShare: macroKcal > 0 ? c * 4 / macroKcal : 0,
          fatShare: macroKcal > 0 ? f * 9 / macroKcal : 0,
        );
      }(),
  ];
}

// ── Hit-rates and runs ───────────────────────────────────────────

enum HitKind { calories, protein, water }

/// Whether [j] is a hit, a miss, or does not count (null) for [kind].
/// Calories: within 10 % of the target. Protein: at least 90 %. Water: at
/// least the day's [JudgedDay.waterTargetMl].
bool? hitOf(JudgedDay j, HitKind kind, String todayKey) {
  switch (kind) {
    case HitKind.calories:
      final t = j.target;
      if (!j.isComplete || t == null) return null;
      return (j.day.calories - t.calories).abs() <=
          t.calories * kOnTargetCalorieBand;
    case HitKind.protein:
      final t = j.target;
      if (!j.isComplete || t == null) return null;
      return j.day.protein >= t.protein * kOnTargetProteinShare;
    case HitKind.water:
      if (j.date == todayKey || j.day.waterMl <= 0 || j.waterTargetMl <= 0) {
        return null;
      }
      return j.day.waterMl >= j.waterTargetMl;
  }
}

class HitStats {
  /// Days that counted, and how many of them hit.
  final int counted, hits;

  /// Longest run of hits in a row. For calories and protein the run counts
  /// full days only: a day that is not a full day is skipped, never a break
  /// (diagnose 60dc46). For water a day with no water logged breaks it.
  final int bestRun;

  /// The run ending on the last counted day; 0 when that day is more than
  /// [kRunStaleDays] before today (a stale run is not current). Today never
  /// breaks it.
  final int currentRun;

  const HitStats({
    this.counted = 0,
    this.hits = 0,
    this.bestRun = 0,
    this.currentRun = 0,
  });

  double? get rate => counted == 0 ? null : hits / counted;
}

/// A current run whose last counted day is more than this many days before
/// today is not current (it shows 0).
const int kRunStaleDays = 7;

/// [days] must be continuous and oldest first (as [buildNutritionDays]
/// returns them). Today is neither a hit nor a break. [skipUnjudged] (default:
/// calories and protein yes, water no) skips a day that does not count
/// instead of breaking the run on it.
HitStats hitStats(
  List<JudgedDay> days,
  HitKind kind,
  String todayKey, {
  bool? skipUnjudged,
}) {
  final skip = skipUnjudged ?? kind != HitKind.water;
  var counted = 0, hits = 0, best = 0, run = 0;
  String? lastCounted;
  for (final j in days) {
    if (j.date == todayKey) continue; // in progress: neither hit nor break
    final hit = hitOf(j, kind, todayKey);
    if (hit != null) {
      counted++;
      lastCounted = j.date;
      if (hit) hits++;
    }
    if (hit == null && skip) continue;
    if (hit == true) {
      run++;
      if (run > best) best = run;
    } else {
      run = 0;
    }
  }
  var current = run;
  final today = parseDayKey(todayKey);
  final last = lastCounted == null ? null : parseDayKey(lastCounted);
  if (skip && today != null && last != null &&
      today.difference(last).inDays > kRunStaleDays) {
    current = 0;
  }
  return HitStats(
      counted: counted, hits: hits, bestRun: best, currentRun: current);
}

// ── Patterns ─────────────────────────────────────────────────────

bool isWeekendDayKey(String dayKey) {
  final wd = parseDayKey(dayKey)!.weekday;
  return wd == DateTime.saturday || wd == DateTime.sunday;
}

typedef SplitAverage = ({double? a, int aDays, double? b, int bDays});

/// A split is shown with at least this many days on BOTH sides.
const int kPatternMinDays = 3;

/// a = weekdays, b = weekend; average calories over complete days.
SplitAverage weekdayWeekend(List<JudgedDay> days) {
  final wk = <double>[], we = <double>[];
  for (final j in days) {
    if (!j.isComplete) continue;
    (isWeekendDayKey(j.date) ? we : wk).add(j.day.calories);
  }
  return (a: _avg(wk), aDays: wk.length, b: _avg(we), bDays: we.length);
}

/// a = training days, b = rest days; average calories over complete days.
SplitAverage trainingVsRest(List<JudgedDay> days, Set<String> trainingDays) {
  final tr = <double>[], rest = <double>[];
  for (final j in days) {
    if (!j.isComplete) continue;
    (trainingDays.contains(j.date) ? tr : rest).add(j.day.calories);
  }
  return (a: _avg(tr), aDays: tr.length, b: _avg(rest), bDays: rest.length);
}

/// Average calories per slot over complete days (every slot of [kMealSlots]
/// present; they sum to the average day). Empty when no day is complete.
Map<String, double> slotAverages(List<JudgedDay> days) {
  final complete = [
    for (final j in days)
      if (j.isComplete) j.day,
  ];
  if (complete.isEmpty) return const {};
  return {
    for (final slot in kMealSlots)
      slot: complete.fold(0.0, (s, d) => s + (d.caloriesBySlot[slot] ?? 0)) /
          complete.length,
  };
}

// ── Top foods ────────────────────────────────────────────────────

class FoodStat {
  /// The family name ("Whey") for a family row, else the most frequent
  /// original spelling.
  final String name;
  final int count;

  /// Sums of the logged ITEMS (not day totals).
  final double protein, calories;

  /// Distinct names folded into a family row (trailing-s normalised); 1 for
  /// any other row. Shown as "N kinds" only on a family row with N >= 2.
  final int kinds;
  final bool isFamily;

  /// Share of all ITEMISED protein in range (0..1).
  final double proteinShare;

  /// Distinct days, in range and in scope, the food was logged on. [count]
  /// counts items: two entries in one meal are a count of 2 and one day.
  final int days;

  const FoodStat({
    required this.name,
    required this.count,
    required this.protein,
    required this.calories,
    this.kinds = 1,
    this.isFamily = false,
    this.proteinShare = 0,
    this.days = 0,
  });
}

class TopFoods {
  final List<FoodStat> mostLogged;
  final List<FoodStat> topProtein;

  /// Meal rows in range that carry no item detail (older logs).
  final int mealsWithoutItems;

  /// "N foods give X% of the protein in your itemised meals", or null when
  /// the sample is too small or the foods are spread out.
  final ({int foods, double share})? concentration;

  /// Distinct days, in range and in scope, on which at least one food was
  /// counted. A meal row whose items hold no usable food adds none.
  final int itemisedDays;

  /// The favourite foods: logged on [kFavouriteMinDays] or more distinct days,
  /// from the FULL list (not the shown rows), most days first, then count,
  /// then name; cut to the limit.
  final List<FoodStat> favourites;

  const TopFoods({
    this.mostLogged = const [],
    this.topProtein = const [],
    this.mealsWithoutItems = 0,
    this.concentration,
    this.itemisedDays = 0,
    this.favourites = const [],
  });
}

/// Distinct days a food must be logged on to be a favourite.
const int kFavouriteMinDays = 3;
const int kFavouriteMediumDays = 7;
const int kFavouriteHighDays = 14;

/// How much food logging stands behind [foods] (all slots, or one slot), by
/// its itemised days. About the sample, not the list: many itemised days with
/// no favourite is a confident "no usual food at this meal".
FactConfidence favouriteFoodsConfidence(TopFoods foods) {
  final days = foods.itemisedDays;
  if (days < kFavouriteMinDays) return FactConfidence.notEnoughData;
  if (days < kFavouriteMediumDays) return FactConfidence.low;
  if (days < kFavouriteHighDays) return FactConfidence.medium;
  return FactConfidence.high;
}

// ── Food families (diagnose 3cfcc6) ──────────────────────────────

/// Ordered: the first family whose pattern matches wins. Multi-token patterns
/// come first ("chana dal" needs none: Dal precedes Chana below); a family of null means "no family" (coconut milk is not milk).
/// Such an entry stands right before the family its name would fall into:
/// "chicken with soy sauce" stays Chicken; "chana with soy sauce", which was
/// Soya, has none.
const List<(String?, List<String>)> kFoodFamilies = [
  ('Peanut', ['peanut butter']),
  ('Almond', ['almond milk']),
  ('Soya', ['soya milk', 'soy milk']),
  ('Oats', ['oat milk']),
  (null, ['coconut milk']),
  ('Egg', ['egg white', 'egg whites']),
  ('Whey', ['whey']),
  ('Casein', ['casein']),
  ('Chicken', ['chicken']),
  (null, ['fish oil']),
  ('Fish', ['fish']),
  ('Mutton', ['mutton']),
  ('Prawn', ['prawn', 'prawns']),
  ('Paneer', ['paneer', 'cottage cheese']),
  ('Egg', ['egg', 'eggs', 'anda']),
  ('Tofu', ['tofu']),
  (null, ['soy sauce', 'soya sauce']),
  ('Soya', ['soya', 'soy']),
  (null, ['dal moth']),
  ('Dal', ['dal', 'daal', 'dhal']),
  ('Rajma', ['rajma']),
  ('Chana', ['chana', 'chole']),
  ('Curd', ['curd', 'dahi', 'yogurt', 'yoghurt']),
  ('Oats', ['oats']),
  (null, ['milk tea', 'dairy milk', 'milk cake']),
  ('Milk', ['milk']),
  ('Cheese', ['cheese']),
  ('Peanut', ['peanut', 'peanuts']),
  ('Almond', ['almond', 'almonds']),
];

final _nonLetters = RegExp(r'[^a-z]+');

/// Lower-case letter tokens of [name].
List<String> foodTokens(String name) => [
      for (final t in name.toLowerCase().split(_nonLetters))
        if (t.isNotEmpty) t,
    ];

/// The family of [name]: the first entry of [kFoodFamilies] with a pattern
/// whose tokens appear consecutively in the name, not followed by "free" or
/// "less" (a rejected match moves on to the next entry). Returns
/// `(matched, family)`; `matched == false` means no family applies.
(bool, String?) foodFamilyOf(String name) {
  final tokens = foodTokens(name);
  for (final (family, patterns) in kFoodFamilies) {
    for (final pattern in patterns) {
      final pt = pattern.split(' ');
      for (var i = 0; i + pt.length <= tokens.length; i++) {
        var ok = true;
        for (var k = 0; k < pt.length; k++) {
          if (tokens[i + k] != pt[k]) {
            ok = false;
            break;
          }
        }
        if (!ok) continue;
        final next = i + pt.length;
        if (next < tokens.length &&
            (tokens[next] == 'free' || tokens[next] == 'less')) {
          continue;
        }
        return (true, family);
      }
    }
  }
  return (false, null);
}

String _kindKey(String key) =>
    key.length >= 3 && key.endsWith('s') ? key.substring(0, key.length - 1) : key;

/// Smallest number of top protein rows reaching 60 % of itemised protein.
const double kConcentrationShare = 0.60;
const int kConcentrationMaxFoods = 5;
const int kConcentrationMinItems = 10;

final _trailingParen = RegExp(r'\s*\([^)]*\)\s*$');
final _trailingTimes = RegExp(r'\s+x\s*\d+\s*$');
final _spaces = RegExp(r'\s+');

/// Grouping key of a food name: lower-case, trimmed, inner spaces collapsed,
/// a trailing parenthetical and a trailing ` x<n>` removed. A leading number
/// is kept ("7 up", "5 star").
String foodNameKey(String name) {
  var s = name.toLowerCase().trim();
  s = s.replaceAll(_trailingParen, '');
  s = s.replaceAll(_trailingTimes, '');
  return s.replaceAll(_spaces, ' ').trim();
}

class _FoodAcc {
  int count = 0;
  double protein = 0, calories = 0;
  final spellings = <String, int>{};
  final kinds = <String>{};
  final days = <String>{};
  String? family;
}

/// The foods of the meal rows in [fromDay]..[toDay]. With [slot] (an element
/// of [kMealSlots]) only the meal rows of that slot ([mealRowSlot]) enter and
/// every field is about that slot alone; null, the default, is every slot.
/// Any other value matches no row and gives `const TopFoods()`: it is not
/// normalised, so `'snack'` or a typo never reads as the snack list.
TopFoods topFoods(
  Iterable<Object?> nutritionRows, {
  required String fromDay,
  required String toDay,
  int limit = 8,
  String? slot,
}) {
  final acc = <String, _FoodAcc>{};
  final itemisedDays = <String>{};
  var withoutItems = 0;
  var items = 0;
  var dayProtein = 0.0;
  for (final raw in nutritionRows) {
    final row = countedRow(raw);
    if (row == null) continue;
    final day = rowDay(row);
    if (day.compareTo(fromDay) < 0 || day.compareTo(toDay) > 0) continue;
    final rowSlot = mealRowSlot(row);
    if (rowSlot == null) continue;
    if (slot != null && rowSlot != slot) continue;
    dayProtein += _n(row['total_protein']);
    final rowItems = row['items'];
    if (rowItems is! List || rowItems.isEmpty) {
      withoutItems++;
      continue;
    }
    for (final it in rowItems) {
      if (it is! Map) continue;
      final name = it['name'];
      if (name is! String) continue;
      final key = foodNameKey(name);
      if (key.isEmpty) continue;
      final (matched, family) = foodFamilyOf(name);
      final accKey = matched && family != null ? 'family:$family' : key;
      final a = acc[accKey] ??= _FoodAcc();
      if (matched && family != null) a.family = family;
      a.count++;
      items++;
      a.days.add(day);
      itemisedDays.add(day);
      a.protein += _n(it['protein']);
      a.calories += _n(it['calories']);
      a.kinds.add(_kindKey(key));
      final shown = name.trim();
      a.spellings[shown] = (a.spellings[shown] ?? 0) + 1;
    }
  }

  // Fold a plural into its singular when both occur ("eggs" -> "egg");
  // family rows are already folded.
  for (final key in acc.keys.toList()) {
    if (key.startsWith('family:')) continue;
    if (!key.endsWith('s') || key.length < 3) continue;
    final singular = acc[key.substring(0, key.length - 1)];
    if (singular == null) continue;
    final plural = acc.remove(key)!;
    singular.count += plural.count;
    singular.protein += plural.protein;
    singular.calories += plural.calories;
    singular.kinds.addAll(plural.kinds);
    singular.days.addAll(plural.days);
    plural.spellings.forEach(
        (s, n) => singular.spellings[s] = (singular.spellings[s] ?? 0) + n);
  }

  String display(_FoodAcc a) {
    if (a.family != null) return a.family!;
    final entries = a.spellings.entries.toList()
      ..sort((x, y) {
        final byCount = y.value.compareTo(x.value);
        return byCount != 0 ? byCount : x.key.compareTo(y.key);
      });
    return entries.first.key;
  }

  final itemProtein = acc.values.fold(0.0, (s, a) => s + a.protein);
  final stats = [
    for (final a in acc.values)
      FoodStat(
        name: display(a),
        count: a.count,
        protein: a.protein,
        calories: a.calories,
        kinds: a.family != null ? a.kinds.length : 1,
        isFamily: a.family != null,
        proteinShare: itemProtein > 0 ? a.protein / itemProtein : 0,
        days: a.days.length,
      ),
  ];
  int byName(FoodStat x, FoodStat y) => x.name.compareTo(y.name);
  final most = [...stats]..sort((x, y) {
      final c = y.count.compareTo(x.count);
      return c != 0 ? c : byName(x, y);
    });
  final protein = [
    for (final s in stats)
      if (s.protein > 0) s,
  ]..sort((x, y) {
      final c = y.protein.compareTo(x.protein);
      return c != 0 ? c : byName(x, y);
    });

  // Concentration over the FULL sorted list (not the shown rows).
  ({int foods, double share})? concentration;
  if (items >= kConcentrationMinItems &&
      itemProtein > 0 &&
      dayProtein > 0 &&
      itemProtein >= dayProtein * 0.5) {
    var sum = 0.0;
    for (var i = 0; i < protein.length; i++) {
      sum += protein[i].proteinShare;
      if (sum >= kConcentrationShare) {
        if (i + 1 <= kConcentrationMaxFoods) {
          concentration = (foods: i + 1, share: sum);
        }
        break;
      }
    }
  }
  final favourites = [
    for (final s in stats)
      if (s.days >= kFavouriteMinDays) s,
  ]..sort((x, y) {
      final d = y.days.compareTo(x.days);
      if (d != 0) return d;
      final c = y.count.compareTo(x.count);
      return c != 0 ? c : byName(x, y);
    });
  return TopFoods(
    mostLogged: most.take(limit).toList(),
    topProtein: protein.take(limit).toList(),
    mealsWithoutItems: withoutItems,
    concentration: concentration,
    itemisedDays: itemisedDays.length,
    favourites: favourites.take(limit).toList(),
  );
}

// ── Insight lines (computed on the phone; no AI call) ────────────

const int kInsightMinWeekendDays = 4;
const int kInsightMinWeekdayDays = 8;
const double kInsightMinKcalGap = 150;
const int kInsightMinProteinDays = 14;
const double kInsightMinProteinGap = 10;
const int kInsightMinSplitDays = 5;
const int kInsightMinLoggingGapPoints = 10;
const int kInsightMinProteinRun = 5;
const int kMaxInsights = 4;

/// At most [kMaxInsights] plain sentences. Each appears only above its own
/// minimum sample and minimum effect.
List<String> nutritionInsights(
  List<JudgedDay> days,
  Set<String> trainingDays,
  String todayKey,
) {
  final out = <String>[];
  String kcal(double v) => v.round().toString();

  // 1. Weekend vs weekday calories.
  final ww = weekdayWeekend(days);
  if (ww.a != null &&
      ww.b != null &&
      ww.bDays >= kInsightMinWeekendDays &&
      ww.aDays >= kInsightMinWeekdayDays) {
    final gap = ww.b! - ww.a!;
    if (gap.abs() >= kInsightMinKcalGap) {
      out.add(gap > 0
          ? 'You eat about ${kcal(gap)} kcal more on weekends.'
          : 'You eat about ${kcal(-gap)} kcal less on weekends.');
    }
  }

  // 2. Protein now (last 30 days) vs the first 30 days.
  if (days.length >= 60) {
    List<double> proteinOf(Iterable<JudgedDay> ds) => [
          for (final j in ds)
            if (j.isComplete) j.day.protein,
        ];
    final first = proteinOf(days.take(30));
    final last = proteinOf(days.skip(days.length - 30));
    if (first.length >= kInsightMinProteinDays &&
        last.length >= kInsightMinProteinDays) {
      final gap = _avg(last)! - _avg(first)!;
      if (gap.abs() >= kInsightMinProteinGap) {
        out.add(gap > 0
            ? 'Your protein is up about ${gap.round()} g a day since your first month.'
            : 'Your protein is down about ${(-gap).round()} g a day since your first month.');
      }
    }
  }

  // 3. Training vs rest day calories.
  final tr = trainingVsRest(days, trainingDays);
  if (tr.a != null &&
      tr.b != null &&
      tr.aDays >= kInsightMinSplitDays &&
      tr.bDays >= kInsightMinSplitDays) {
    final gap = tr.a! - tr.b!;
    if (gap.abs() >= kInsightMinKcalGap) {
      out.add(gap > 0
          ? 'You eat about ${kcal(gap)} kcal more on training days.'
          : 'You eat about ${kcal(-gap)} kcal less on training days.');
    }
  }

  // 4. Logging consistency: the last 30 past days vs the 30 before them.
  final past = [
    for (final j in days)
      if (j.date != todayKey) j,
  ];
  if (past.length >= 60) {
    int pct(Iterable<JudgedDay> ds) =>
        (ds.where((j) => j.day.logged).length * 100 / 30).round();
    final recent = pct(past.skip(past.length - 30));
    final before = pct(past.skip(past.length - 60).take(30));
    final gap = recent - before;
    if (gap.abs() >= kInsightMinLoggingGapPoints) {
      out.add(gap > 0
          ? 'You logged $recent% of the last 30 days, up from $before%.'
          : 'You logged $recent% of the last 30 days, down from $before%.');
    }
  }

  // 5. Best protein run.
  final run = hitStats(days, HitKind.protein, todayKey).bestRun;
  if (run >= kInsightMinProteinRun) {
    out.add('Your best protein run is $run full days in a row.');
  }

  return out.take(kMaxInsights).toList();
}
