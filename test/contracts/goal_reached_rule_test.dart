// Weight photo timeline, slice 3b (docs/plans/weight-photo-goal-reached.md):
// when the "target reached" card shows. Pure.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/goal_reached.dart';

const _today = '2026-12-10';

/// Weigh-ins on consecutive days ENDING at [last] (default: today).
List<(String, double)> _ins(List<double> kgs, {String last = _today}) {
  final end = DateTime.parse('${last}T00:00:00Z');
  return [
    for (var i = 0; i < kgs.length; i++)
      (
        end
            .subtract(Duration(days: kgs.length - 1 - i))
            .toIso8601String()
            .substring(0, 10),
        kgs[i]
      ),
  ];
}

GoalReached? _cut(List<double> kgs,
        {double target = 78, String today = _today, String last = _today}) =>
    goalReachedFor(
        goal: 'lose_fat', target: target, ins: _ins(kgs, last: last), todayKey: today);

GoalReached? _build(List<double> kgs, {double target = 75}) => goalReachedFor(
    goal: 'build_muscle', target: target, ins: _ins(kgs), todayKey: _today);

void main() {
  group('a Cut', () {
    test('reached below the target: start, now, the day, the marker', () {
      final r = _cut([86.4, 82, 79, 77.9])!;
      expect(r.goal, 'lose_fat');
      expect(r.startKg, 86.4);
      expect(r.startDayKey, '2026-12-07');
      expect(r.nowKg, 77.9);
      expect(r.reachedDayKey, '2026-12-10');
      expect(r.marker, 'lose_fat:780');
    });

    // OI-638 (founder 2026-12-07): reached = within 0.5 kg short of the
    // target or anywhere past it, the app's one rule (`targetReached`).
    test('0.5 kg above the target counts; 0.6 above does not', () {
      expect(_cut([80, 78.0])?.nowKg, 78.0);
      expect(_cut([80, 78.5])?.nowKg, 78.5);
      expect(_cut([80, 78.54])?.nowKg, 78.5, reason: 'tenths: 78.54 is 78.5');
      expect(_cut([80, 78.6]), isNull);
    });

    test('two weigh-ins are enough; one is not', () {
      expect(_cut([80, 77.9]), isNotNull);
      expect(_cut([77.9]), isNull);
      expect(_cut(const []), isNull);
    });

    test('a history that begins at or past the target: no approach, no card',
        () {
      expect(_cut([78.0, 77.0]), isNull);
      expect(_cut([77.5, 77.0, 76.5]), isNull);
    });

    test('a start just outside the window still shows; one inside it is no '
        'approach', () {
      final r = _cut([78.6, 77.9])!;
      expect(r.startKg, 78.6);
      expect(r.nowKg, 77.9);
      expect(_cut([78.1, 77.9]), isNull, reason: 'every weigh-in is reached');
      expect(_cut([78.5, 77.9]), isNull);
    });

    test('the latest back outside the window hides the card', () {
      expect(_cut([80, 77.9, 78.6]), isNull);
      expect(_cut([80, 77.9, 78.1]), isNotNull, reason: 'still inside it');
    });
  });

  group('a Build (mirrored)', () {
    test('reached at or above the target', () {
      final r = _build([70, 72, 74, 75.0])!;
      expect(r.goal, 'build_muscle');
      expect(r.startKg, 70);
      expect(r.nowKg, 75.0);
      expect(r.marker, 'build_muscle:750');
      expect(_build([70, 74.5])?.nowKg, 74.5, reason: '0.5 kg short counts');
      expect(_build([70, 74.4]), isNull);
      expect(_build([75, 76]), isNull, reason: 'begins past the target');
    });
  });

  group('the start is the far point of the approach', () {
    test('a Build to 90 followed by a Cut to 70: from the top', () {
      final r = _cut([80, 85, 90, 84, 76, 69], target: 70)!;
      expect(r.startKg, 90);
      expect(r.startDayKey, '2026-12-07');
      expect(r.nowKg, 69);
    });

    test('a Cut 90 to 70 followed by a Build to 75: from the bottom', () {
      // 90 and 80 are already "past" 75 for a Build; the approach is 74..72.
      final r = _build([90, 80, 74, 70, 72, 76])!;
      expect(r.startKg, 70);
      expect(r.nowKg, 76);
    });

    test('a bounce: from the top of the bounce, and a new reached day', () {
      final r = _cut([90, 77, 78.5, 79, 77.5])!;
      expect(r.startKg, 79);
      expect(r.reachedDayKey, '2026-12-10');
    });

    test('a tie for the far point: the latest of them', () {
      final r = _cut([85, 82, 85, 77])!;
      expect(r.startKg, 85);
      expect(r.startDayKey, '2026-12-09');
    });

    test('a first weigh-in far below a Build target is a true start', () {
      final r = _build([60, 65, 70, 76])!;
      expect(r.startKg, 60);
    });
  });

  group('the 7-day window is on the day the target was reached', () {
    test('reached today, 6 days ago (shows), 7 days ago (does not)', () {
      expect(_cut([80, 77], last: '2026-12-10'), isNotNull);
      expect(_cut([80, 77], last: '2026-12-04'), isNotNull);
      expect(_cut([80, 77], last: '2026-12-03'), isNull);
    });

    test('reached 10 days ago and still logging every day: no card', () {
      // 12 daily weigh-ins ending today; past the target since day 2.
      final kgs = [80.0, for (var i = 0; i < 11; i++) 77.0];
      expect(_cut(kgs), isNull);
      // The run began 6 days ago: shows.
      expect(_cut([80, 80, 80, 80, 80, 77, 77, 77, 77, 77, 77, 77]),
          isNotNull);
    });

    test('a bounce yesterday opens a new window', () {
      // 78.6: outside the 0.5 kg window, so the run really breaks.
      final kgs = [80.0, for (var i = 0; i < 9; i++) 77.0, 78.6, 77.5];
      final r = _cut(kgs)!;
      expect(r.reachedDayKey, '2026-12-10');
      expect(r.startKg, 78.6);
    });

    test('a reached day after today: no card', () {
      expect(_cut([80, 77], last: '2026-12-11'), isNull);
    });

    test('days are calendar dates across a month end', () {
      expect(_cut([80, 77], last: '2026-11-30', today: '2026-12-06'),
          isNotNull);
      expect(_cut([80, 77], last: '2026-11-30', today: '2026-12-07'), isNull);
    });

    test('an unreadable day key: no card', () {
      expect(
          goalReachedFor(
              goal: 'lose_fat',
              target: 78,
              ins: const [('2026-12-09', 80), ('2026-12-10', 77)],
              todayKey: 'today'),
          isNull);
      expect(
          goalReachedFor(
              goal: 'lose_fat',
              target: 78,
              ins: const [('2026-12-09', 80), ('12/10/2026', 77)],
              todayKey: _today),
          isNull);
    });
  });

  group('never a card', () {
    test('Maintain, an unknown goal', () {
      for (final g in ['general_fitness', 'Not set', '']) {
        expect(
            goalReachedFor(
                goal: g, target: 78, ins: _ins([80, 77]), todayKey: _today),
            isNull,
            reason: g);
      }
    });

    test('a target of 0, negative, NaN or infinite', () {
      for (final t in [0.0, -5.0, double.nan, double.infinity]) {
        expect(_cut([80, 77], target: t), isNull, reason: '$t');
      }
    });
  });

  group('the marker and the printed weights', () {
    test('the marker changes with the target and the goal', () {
      expect(_cut([80, 77], target: 78)!.marker, 'lose_fat:780');
      expect(_cut([80, 77], target: 78.5)!.marker, 'lose_fat:785');
      expect(_build([70, 80], target: 78)!.marker, 'build_muscle:780');
    });

    test('an int-like target and raw weights are rounded to one decimal', () {
      final r = _cut([86.35, 78.04], target: 79)!;
      expect(r.startKg, 86.4);
      expect(r.nowKg, 78.0);
    });
  });
}
