import 'package:intl/intl.dart';

/// The next planned session: its day (midnight) and its name.
typedef NextSession = ({DateTime date, String name});

int _daysTo(DateTime today, DateTime date) =>
    DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;

/// "tomorrow", "on Monday", or from a week on "on Monday, 11 January".
String whenWords(DateTime today, DateTime date) => switch (_daysTo(today, date)) {
      1 => 'tomorrow',
      < 7 => 'on ${DateFormat('EEEE').format(date)}',
      _ => 'on ${DateFormat('EEEE, d MMMM').format(date)}',
    };

/// What Home says on a day without a session. Somebody who has not trained yet has earned no rest: they hear when it
/// starts. [planned]: the plan holds a rest day for today, not a gap.
String restDayLine({
  required DateTime today,
  required bool hasTrained,
  required bool planned,
  required NextSession? next,
}) {
  final when = next == null ? null : whenWords(today, next.date);
  if (!hasTrained) {
    return next == null
        ? 'No workout planned for today.'
        : 'Your first workout is $when: ${next.name}.';
  }
  final rest = planned
      ? 'Rest day! You have earned it! 🎉'
      : 'No workout scheduled for today. A good day for active recovery!';
  return next == null ? rest : '$rest Next: ${next.name}, $when.';
}

/// The line under RECOVERY on Home's card: "NEXT · MON · FULL BODY A".
String? nextSessionLabel(DateTime today, NextSession? next) {
  if (next == null) return null;
  final days = _daysTo(today, next.date);
  final day = days == 1 ? 'TOMORROW' : DateFormat(days < 7 ? 'EEE' : 'EEE d MMM').format(next.date).toUpperCase();
  return 'NEXT · $day · ${next.name.toUpperCase()}';
}
