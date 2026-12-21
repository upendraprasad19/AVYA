// AS2b1 (OI-299): the Captain's Log, assembled from the RESULTS of the learned
// facts. Pure: values in, values out, no clock, no Hive, no widget. It computes
// no fact of its own (design decision 25; docs/architecture/athlete-state.md).
// Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D1, D2, D5.

import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';

/// The entries, in the order they are shown.
enum CaptainsLogKind { trainingDays, loggingDays, proteinMeal, favouriteFoods }

enum CaptainsLogState {
  /// There is a reading to show.
  known,

  /// Enough data, and nothing has settled.
  noPattern,

  /// Under the bar.
  needsMore,

  /// The entry could not be computed.
  failed,
}

/// What an entry says. One subclass a kind.
sealed class CaptainsLogReading {
  const CaptainsLogReading();
}

class TrainingDaysReading extends CaptainsLogReading {
  const TrainingDaysReading({required this.weekdays, required this.hour});

  /// ISO weekdays, ascending.
  final List<int> weekdays;

  /// The usual hour (IST) of a stored completion; null without one.
  final int? hour;
}

class LoggingDaysReading extends CaptainsLogReading {
  const LoggingDaysReading({required this.goodDays, required this.windowDays});

  final int goodDays;

  /// The days counted; the last one is yesterday.
  final int windowDays;
}

class ProteinMealReading extends CaptainsLogReading {
  const ProteinMealReading({required this.sentence});

  /// The History screen's sentence about the short meal; null: none is short.
  final String? sentence;
}

class FavouriteFoodsReading extends CaptainsLogReading {
  const FavouriteFoodsReading({required this.meals, required this.windowDays});

  /// Slot and food names, in the order of [kMealSlots].
  final List<({String slot, List<String> foods})> meals;
  final int windowDays;
}

class CaptainsLogEntry {
  const CaptainsLogEntry({
    required this.kind,
    required this.state,
    this.confidence = FactConfidence.notEnoughData,
    this.reading,
    this.idle = false,
  });

  const CaptainsLogEntry.failed(this.kind)
      : state = CaptainsLogState.failed,
        confidence = FactConfidence.notEnoughData,
        reading = null,
        idle = false;

  final CaptainsLogKind kind;
  final CaptainsLogState state;
  final FactConfidence confidence;

  /// Set for [CaptainsLogState.known], and for a `noPattern` whose text
  /// carries a number.
  final CaptainsLogReading? reading;

  /// Training days only: enough sessions, but none lately.
  final bool idle;
}

class CaptainsLog {
  const CaptainsLog(this.entries);

  final List<CaptainsLogEntry> entries;

  bool get hasKnown =>
      entries.any((e) => e.state == CaptainsLogState.known);
  bool get hasFailed =>
      entries.any((e) => e.state == CaptainsLogState.failed);
}

/// At most this many foods a meal.
const int kCaptainsLogFoodsPerMeal = 3;

/// Every kind once, in order. [build] makes one entry and may throw: the entry
/// is then `failed`, [onError] hears it and the others are still built.
CaptainsLog captainsLogOf(
  CaptainsLogEntry Function(CaptainsLogKind kind) build, {
  required void Function(CaptainsLogKind kind, Object error, StackTrace stack)
      onError,
}) {
  final entries = <CaptainsLogEntry>[];
  for (final kind in CaptainsLogKind.values) {
    try {
      entries.add(build(kind));
    } catch (e, st) {
      onError(kind, e, st);
      entries.add(CaptainsLogEntry.failed(kind));
    }
  }
  return CaptainsLog(List.unmodifiable(entries));
}

CaptainsLogEntry trainingDaysEntry(TrainingPattern pattern, int? usualHour) {
  const kind = CaptainsLogKind.trainingDays;
  if (!pattern.confidence.usable) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.needsMore,
      confidence: pattern.confidence,
      // At the bar and still not usable: only the recency cap does that.
      idle: pattern.sessions >= kPatternUsableSessions &&
          pattern.spanDays >= kPatternUsableSpanDays,
    );
  }
  if (pattern.usualWeekdays.isEmpty) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.noPattern,
      confidence: pattern.confidence,
    );
  }
  return CaptainsLogEntry(
    kind: kind,
    state: CaptainsLogState.known,
    confidence: pattern.confidence,
    reading:
        TrainingDaysReading(weekdays: pattern.usualWeekdays, hour: usualHour),
  );
}

CaptainsLogEntry loggingDaysEntry(LoggingConsistency logging) {
  const kind = CaptainsLogKind.loggingDays;
  if (!logging.confidence.usable) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.needsMore,
      confidence: logging.confidence,
    );
  }
  return CaptainsLogEntry(
    kind: kind,
    state: logging.goodDays == 0
        ? CaptainsLogState.noPattern
        : CaptainsLogState.known,
    confidence: logging.confidence,
    reading: LoggingDaysReading(
      goodDays: logging.goodDays,
      windowDays: logging.windowDays,
    ),
  );
}

/// [sentence] is `slotProteinLine` of the same days.
CaptainsLogEntry proteinMealEntry(ProteinShortFact fact, String? sentence) {
  const kind = CaptainsLogKind.proteinMeal;
  if (!fact.confidence.usable) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.needsMore,
      confidence: fact.confidence,
    );
  }
  return CaptainsLogEntry(
    kind: kind,
    state: CaptainsLogState.known,
    confidence: fact.confidence,
    reading: ProteinMealReading(sentence: sentence),
  );
}

/// [bySlot] is `topFoods(slot:)` for each meal, over the [windowDays] days of
/// the logging fact.
CaptainsLogEntry favouriteFoodsEntry(
  Map<String, TopFoods> bySlot, {
  required int windowDays,
}) {
  const kind = CaptainsLogKind.favouriteFoods;
  final meals = <({String slot, List<String> foods})>[];
  FactConfidence? lowest;
  FactConfidence? best;
  for (final slot in kMealSlots) {
    final foods = bySlot[slot];
    if (foods == null) continue;
    final confidence = favouriteFoodsConfidence(foods);
    if (best == null || confidence.index > best.index) best = confidence;
    if (!confidence.usable || foods.favourites.isEmpty) continue;
    if (lowest == null || confidence.index < lowest.index) lowest = confidence;
    meals.add((
      slot: slot,
      foods: [
        for (final f in foods.favourites.take(kCaptainsLogFoodsPerMeal)) f.name,
      ],
    ));
  }
  if (lowest != null) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.known,
      confidence: lowest,
      reading: FavouriteFoodsReading(meals: meals, windowDays: windowDays),
    );
  }
  final sample = best ?? FactConfidence.notEnoughData;
  return CaptainsLogEntry(
    kind: kind,
    state:
        sample.usable ? CaptainsLogState.noPattern : CaptainsLogState.needsMore,
    confidence: sample,
  );
}
