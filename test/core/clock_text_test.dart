// OI-737: a stored time of day as text.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';

void main() {
  test('each shape the profile holds', () {
    for (final (stored, clock) in [
      ('07:29', '07:29'),
      ('07:00:00', '07:00'),
      ('23:59:59', '23:59'),
      (' 06:30 ', '06:30'),
      ('00:00', '00:00'),
    ]) {
      expect(clockOf(stored), clock, reason: '"$stored"');
    }
  });

  test('anything else is no time', () {
    for (final stored in [
      null, 7, '', ' ', '7:00', '24:00', '12:60', '12:00:60', '12', '12:3',
      '07:00:00.5', '07:00 AM', '\t07:00', '07:00\n', 'morning', //
    ]) {
      expect(clockOf(stored), isNull, reason: '"$stored"');
    }
  });

  test('its minute of the day', () {
    expect(minuteOfClock('00:00'), 0);
    expect(minuteOfClock('07:29'), 449);
    expect(minuteOfClock('23:59'), 1439);
  });
}
