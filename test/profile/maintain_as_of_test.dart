// OI-518 (founder 2026-11-19): a Maintain line says "as of <date>" when the last
// weigh-in is more than 7 days old. The rule itself, and what the goal forecast
// does with it on the clock of the app.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/services/maintain_as_of.dart';

const _dot = '·';

/// 11:30 on 2026-11-19 in IST.
final _freshNow = DateTime.utc(2026, 11, 19, 6);

void main() {
  group('parseDateKeyUtc / maintainAsOfSuffix (pure)', () {
    test('a valid key is that UTC calendar date', () {
      expect(parseDateKeyUtc('2026-11-18'), DateTime.utc(2026, 11, 18));
      expect(parseDateKeyUtc('2028-02-29'), DateTime.utc(2028, 2, 29));
    });

    test('anything that is not exactly a real YYYY-MM-DD is null', () {
      for (final bad in [
        '',
        '20261118',
        '2026-11-18T10:00:00',
        '2026-11-18x',
        ' 2026-11-18',
        '2026-11-18 ',
        '12026-11-18',
        '2026-12-32',
        '2026-13-01',
        '2026-00-10',
        '2026-04-31',
        '2026-02-31',
        '2027-02-29',
        '2026-1-5',
        '2026-11-1',
        '2026-1-05',
        '026-11-18',
      ]) {
        expect(parseDateKeyUtc(bad), isNull, reason: bad);
      }
    });

    test('the suffix is empty up to 7 days, set from 8', () {
      expect(maintainAsOfSuffix(lastDateKey: '2026-11-12', now: _freshNow), '');
      expect(maintainAsOfSuffix(lastDateKey: '2026-11-11', now: _freshNow),
          ' $_dot as of 11 Nov');
      expect(kMaintainStaleAfterDays, 7);
    });

    test('a very old key still prints, with its year', () {
      expect(maintainAsOfSuffix(lastDateKey: '2014-03-05', now: _freshNow),
          ' $_dot as of 5 Mar 2014');
    });

    test('an unreadable or future key is empty', () {
      expect(maintainAsOfSuffix(lastDateKey: '', now: _freshNow), '');
      expect(maintainAsOfSuffix(lastDateKey: 'not-a-date', now: _freshNow), '');
      expect(maintainAsOfSuffix(lastDateKey: '2026-12-31', now: _freshNow), '');
    });

    test('the day count is calendar days: a DST week does not move it', () {
      // 2026-03-01 to 2026-03-09 is 8 days across the US spring-forward on the 8th.
      expect(
          maintainAsOfSuffix(lastDateKey: '2026-03-01', now: DateTime.utc(2026, 3, 9, 12)),
          ' $_dot as of 1 Mar');
      expect(
          maintainAsOfSuffix(lastDateKey: '2026-03-02', now: DateTime.utc(2026, 3, 9, 12)),
          '');
    });
  });

  group('the Maintain sentence of the forecast', () {
    String? says(DateTime now, List<(String, double)> ins) => goalForecastViewOf(
          profile: const {
            'primary_goal': 'general_fitness',
            'target_weight_kg': 75,
          },
          ins: ins,
          now: now,
        ).sentence;
    const on = 'Holding the line $_dot 1.0 kg from your 75 kg target';
    const off =
        '4.0 kg above your 75 kg target $_dot adjust your nutrition to hold the line';

    test('today is the IST day, worked out once: the suffix comes at midnight IST',
        () {
      String? at(int hour, [int minute = 0]) => says(
          DateTime.utc(2026, 11, 25, hour, minute), const [('2026-11-18', 74.0)]);
      // 14:00 UTC is 19:30 IST; a second shift would already read the 26th.
      expect(at(14), on);
      expect(at(18, 29), on, reason: '23:59 IST, 7 days');
      expect(at(18, 30), '$on $_dot as of 18 Nov', reason: '00:00 IST, 8 days');
      expect(at(19), '$on $_dot as of 18 Nov');
    });

    test('the LAST weigh-in decides the gap, the date and the suffix', () {
      List<(String, double)> ins(double last) =>
          [('2026-11-04', 76.0), ('2026-11-10', 75.0), ('2026-11-18', last)];
      final now = DateTime.utc(2026, 11, 26, 6);
      expect(says(now, ins(74)), '$on $_dot as of 18 Nov');
      expect(says(now, ins(79)), '$off $_dot as of 18 Nov');
    });

    test('a weigh-in dated after today is not read', () {
      expect(
          says(_freshNow, const [('2026-11-18', 74.0), ('2026-12-05', 90.0)]), on);
    });

    test('the edge of the band is counted in tenths: 3.0 is on target, 3.1 is not',
        () {
      String? gap(double kg, double target) => goalForecastViewOf(
            profile: {
              'primary_goal': 'general_fitness',
              'target_weight_kg': target,
            },
            ins: [('2026-11-18', kg)],
            now: _freshNow,
          ).sentence;
      expect(gap(78.3, 75.3), startsWith('Holding the line $_dot 3.0 kg'));
      expect(gap(78.4, 75.3), startsWith('3.1 kg above'));
      // (70.0 - 66.9) * 10 = 30.999999999999943.
      expect(gap(66.9, 70.0), startsWith('3.1 kg below'));
    });
  });
}
