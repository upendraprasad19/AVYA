// R1, D1: the time of day the user usually starts at. Plan
// docs/plans/athlete-state-r1-usual-start.md. Numbers by hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/usual_start.dart';

int _at(int hour, [int minute = 0]) => hour * 60 + minute;

void main() {
  test('minutes the shorter way round the clock', () {
    expect(clockMinutesBetween(_at(23, 50), _at(0, 10)), 20);
    expect(clockMinutesBetween(_at(0, 10), _at(23, 50)), -20);
    expect(clockMinutesBetween(_at(8), _at(20)), 720);
    expect(clockMinutesBetween(_at(20), _at(8)), 720);
    expect(clockMinutesBetween(_at(8), _at(20, 1)), -719);
    expect(clockMinutesBetween(_at(6), _at(6)), 0);
  });

  test('five starts at least, and the newest ten', () {
    expect(usualStartMinute(List.filled(4, _at(18, 45))), isNull);
    expect(usualStartMinute(List.filled(5, _at(18, 45))), _at(18, 45));
    expect(usualStartMinute(const []), isNull);
    expect(
        usualStartMinute(
            [...List.filled(10, _at(7)), ...List.filled(30, _at(19))]),
        _at(7));
  });

  test('seven in ten of them, or none', () {
    int? of(int near, int far) => usualStartMinute(
        [...List.filled(near, _at(18)), ...List.filled(far, _at(6))]);
    expect(of(4, 1), _at(18));
    expect(of(4, 2), isNull);
    expect(of(5, 2), _at(18));
    expect(of(5, 3), isNull);
    expect(of(6, 2), _at(18));
    expect(of(6, 3), isNull);
    expect(of(7, 3), _at(18));
    expect(of(6, 4), isNull);
    expect(of(5, 5), isNull, reason: 'two habits, half and half');
  });

  test('an hour apart is one habit, a minute more is not', () {
    // Three at 18:00 and two an hour later: 4 of 5 are needed around one.
    int? of(int minutes) => usualStartMinute(
        [for (final m in [0, 0, 0, minutes, minutes]) _at(18) + m]);
    expect(of(60), _at(18));
    expect(of(61), isNull);
  });

  test('of two starts with as many around them, the newer decides', () {
    // 17:45 has all but 19:05 within the hour, 18:10 all but 17:00: four each.
    final a = _at(17, 45), b = _at(18, 10);
    final others = [_at(17), _at(17, 50), _at(19, 5)];
    // The middle of 17:00, 17:45, 17:50, 18:10 and of 17:45, 17:50, 18:10, 19:05.
    expect(usualStartMinute([a, ...others, b]), _at(17, 45));
    expect(usualStartMinute([b, ...others, a]), _at(18));
  });

  test('the middle one; of an even count the mean of the middle two', () {
    expect(
        usualStartMinute([
          for (final m in [0, 10, 14, 50, 55]) _at(18) + m,
        ]),
        _at(18, 15));
    // 18:14 and 18:32: 18:23, and the quarter is 18:30.
    expect(
        usualStartMinute([
          for (final m in [0, 10, 14, 32, 50, 55]) _at(18) + m,
        ]),
        _at(18, 30));
  });

  test('to the quarter hour, half up', () {
    expect(usualStartMinute(List.filled(5, _at(18, 7))), _at(18));
    expect(usualStartMinute(List.filled(5, _at(18, 8))), _at(18, 15));
    // 18:07 and 18:08: 18:07:30.
    expect(
        usualStartMinute([
          for (var i = 0; i < 3; i++) ...[_at(18, 7), _at(18, 8)],
        ]),
        _at(18, 15));
  });

  test('around midnight', () {
    expect(
        usualStartMinute(
            [_at(23, 55), _at(0, 10), _at(23, 40), _at(0, 5), _at(23, 50)]),
        _at(0));
    expect(
        usualStartMinute(
            [_at(0, 5), _at(23, 40), _at(23, 35), _at(23, 50), _at(0, 1)]),
        _at(23, 45));
    expect(usualStartMinute(List.filled(5, _at(23, 53))), _at(0));
  });
}
