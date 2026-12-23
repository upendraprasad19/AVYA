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
    for (final minute in [0, 9, 449, 600, 1439]) {
      expect(minuteOfClock(clockOfMinute(minute)), minute);
    }
    expect(clockOfMinute(449), '07:29');
  });

  test('as the app shows it', () {
    for (final (clock, words) in [
      ('00:00', '12:00 AM'),
      ('00:45', '12:45 AM'),
      ('07:05', '7:05 AM'),
      ('11:59', '11:59 AM'),
      ('12:00', '12:00 PM'),
      ('18:45', '6:45 PM'),
      ('23:30', '11:30 PM'),
    ]) {
      expect(clockWords(clock), words);
    }
  });
}
