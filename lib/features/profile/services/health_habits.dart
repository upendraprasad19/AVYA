// AS2d4: usual sleep and usual steps, two learned facts of the Captain's Log.
// Pure: values in, values out, no clock, no Hive, no widget. Plan
// docs/plans/athlete-state-as2d4-bonus-entries.md, D2.

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';

/// The bars, proposed to the founder (OQ-AS2): half of the days for medium,
/// three quarters or more for high.
const int kUsualSleepDays = 28;
const int kUsualSleepMedium = 14;
const int kUsualSleepHigh = 21;

/// The days one pass of `StepsReread` checks (`StepsReread.kDays`, pinned).
const int kUsualStepsDays = 14;
const int kUsualStepsMedium = 10;
const int kUsualStepsHigh = 12;

/// The newest day may be this many days before today; past
/// [kUsualForgetDays] the entry goes away.
const int kUsualFreshDays = 7;
const int kUsualForgetDays = 28;

/// The middle of [count] days' values, and how much stands behind it.
typedef UsualFact = ({int count, double middle, FactConfidence confidence});

/// [hoursByDay]: the nights with hours, by the IST day they ended on. Null
/// without any in the last [kUsualSleepDays] days, last night included.
UsualFact? usualSleep(Map<String, double> hoursByDay, String todayKey) {
  final today = _today(todayKey);
  return _usualOf(hoursByDay, today,
      last: today,
      days: kUsualSleepDays,
      medium: kUsualSleepMedium,
      high: kUsualSleepHigh);
}

/// [stepsByDay]: the days with steps. [checkedOn] is the stored
/// `StepsReread.markerKey`: a pass on that day has read the
/// [kUsualStepsDays] days before it again, and no later day is known to hold
/// its full count. Without a usable marker nothing is stated.
UsualFact? usualSteps(Map<String, double> stepsByDay, String todayKey,
    {required Object? checkedOn}) {
  final today = _today(todayKey);
  final marker = checkedOn is String ? parseDayKey(checkedOn) : null;
  final checked = marker != null && !marker.isAfter(today);
  final fact = _usualOf(stepsByDay, today,
      last: _back(checked ? marker : today, 1),
      days: kUsualStepsDays,
      medium: kUsualStepsMedium,
      high: kUsualStepsHigh);
  if (fact == null || checked) return fact;
  return (
    count: fact.count,
    middle: fact.middle,
    confidence: FactConfidence.notEnoughData,
  );
}

DateTime _today(String key) =>
    parseDayKey(key) ?? (throw StateError('usual: no day "$key"'));

DateTime _back(DateTime day, int days) => day.subtract(Duration(days: days));

/// The [days] days that end on [last], both ends counted.
UsualFact? _usualOf(
  Map<String, double> byDay,
  DateTime today, {
  required DateTime last,
  required int days,
  required int medium,
  required int high,
}) {
  final first = _back(last, days - 1);
  DateTime? newest;
  final values = <double>[];
  for (final MapEntry(:key, :value) in byDay.entries) {
    final day = parseDayKey(key);
    if (day == null || day.isBefore(first) || day.isAfter(last)) continue;
    values.add(value);
    if (newest == null || day.isAfter(newest)) newest = day;
  }
  if (newest == null || newest.isBefore(_back(today, kUsualForgetDays))) {
    return null;
  }
  values.sort();
  final half = values.length ~/ 2;
  return (
    count: values.length,
    middle: values.length.isOdd
        ? values[half]
        : (values[half - 1] + values[half]) / 2,
    confidence: switch (values.length) {
      _ when newest.isBefore(_back(today, kUsualFreshDays)) =>
        FactConfidence.notEnoughData,
      final n when n >= high => FactConfidence.high,
      final n when n >= medium => FactConfidence.medium,
      _ => FactConfidence.notEnoughData,
    },
  );
}
