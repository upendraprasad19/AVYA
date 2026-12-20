// The zone probe of the usual training weekdays (AS1c pattern, OI-719), run
// as a plain `dart` child by
// test/contracts/training_pattern_zone_probe_test.dart under several TZ
// values. It prints two items:
//   offset=<minutes>   the child's own zone, so a child that ignored TZ is seen
//   pattern=<text>     the rule's answer for one fixed history
// With `--base` the answer comes from the same rule written on LOCAL dates
// (`DateTime(y, m, d)` and day steps of 24 hours), the slip the rule file's
// source pin forbids: across a daylight-saving change a local day is 23 or 25
// hours long, so a 24-hour step lands on the wrong day.
// ignore_for_file: avoid_print
import 'package:icanbefitter/features/train/services/training_pattern.dart';

const today = '2026-11-20'; // a Friday; the window starts 2026-09-26

/// On the edges local arithmetic gets wrong: the day before the window and
/// its first day, both sides of the New Zealand change (2026-09-27) and of
/// the US change (2026-11-01), today, and Sundays trained on exactly half of
/// their occurrences (4 of 8: the tie).
const history = <String>[
  '2026-09-25', // today - 56: out
  '2026-09-26', // today - 55: in, a Saturday
  '2026-09-27', // a Sunday (the New Zealand change)
  '2026-10-04', // a Sunday
  '2026-10-11', // a Sunday
  '2026-11-01', // a Sunday (the US change)
  '2026-11-02', // a Monday
  '2026-11-09', // a Monday
  '2026-11-14', // a Saturday
  '2026-11-20', // today
];

String show(
  String? from,
  String? last,
  int span,
  int sessions,
  Map<int, int> by,
  List<int> usual,
  String confidence,
) {
  final weekdays = [
    for (var w = 1; w <= 7; w++)
      if (by[w] != null) '$w:${by[w]}',
  ].join(' ');
  return '$from..$last span $span sessions $sessions by [$weekdays] '
      'usual $usual $confidence';
}

/// The rule on local dates. Same steps as `trainingPattern`; only the date
/// type and the day step differ.
String basePattern() {
  DateTime local(String k) => DateTime(int.parse(k.substring(0, 4)),
      int.parse(k.substring(5, 7)), int.parse(k.substring(8, 10)));
  String keyOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}'
      '-${d.day.toString().padLeft(2, '0')}';
  final t = local(today);
  final first = t.subtract(const Duration(days: 55));
  final kept = <String>{};
  for (final k in history) {
    final d = local(k);
    if (d.isBefore(first) || d.isAfter(t)) continue;
    kept.add(k);
  }
  final days = kept.toList()..sort();
  final from = local(days.first);
  final last = local(days.last);
  final span = last.difference(from).inDays + 1;
  final by = <int, int>{};
  for (final k in days) {
    by[local(k).weekday] = (by[local(k).weekday] ?? 0) + 1;
  }
  final counted = days.last == today ? t : t.subtract(const Duration(days: 1));
  final occurrences = <int, int>{};
  for (var d = from;
      !d.isAfter(counted);
      d = d.add(const Duration(days: 1))) {
    occurrences[d.weekday] = (occurrences[d.weekday] ?? 0) + 1;
  }
  final usual = [
    for (var w = 1; w <= 7; w++)
      if ((by[w] ?? 0) >= 2 && 2 * (by[w] ?? 0) >= (occurrences[w] ?? 0)) w,
  ];
  final confidence = days.length < 3
      ? 'notEnoughData'
      : days.length >= 12 && span >= 42
          ? 'high'
          : days.length >= 6 && span >= 21
              ? 'medium'
              : 'low';
  return show(keyOf(from), keyOf(last), span, days.length, by, usual,
      confidence);
}

void main(List<String> args) {
  print('offset=${DateTime(2026, 12, 1, 12).timeZoneOffset.inMinutes}');
  if (args.contains('--base')) {
    print('pattern=${basePattern()}');
    return;
  }
  final p = trainingPattern(history, today);
  print('pattern=${show(p.fromDay, p.lastDay, p.spanDays, p.sessions, p.byWeekday, p.usualWeekdays, p.confidence.name)}');
}
