// Weight photo timeline, slice 2b-ii PR C (docs/plans/weight-photo-viewer-graph.md,
// sections 5.1, 5.3 and 10): the stats line under a photo. Pure.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_stats.dart';

DateTime _d(int m, int d) => DateTime.utc(2026, m, d);

String? _line(String goal, double target, List<(String, double)> ins,
        DateTime day) =>
    photoTimelineStatsLine(goal: goal, target: target, ins: ins, day: day);

void main() {
  // Cut: 90 on 12 Oct, target 82.
  const cut = [
    ('2026-10-12', 90.0),
    ('2026-10-20', 88.5),
    ('2026-11-12', 86.8),
    ('2026-12-01', 80.0),
  ];

  group('X of Y kg done', () {
    test('Cut 90 -> 82 at 86.8', () {
      expect(_line('lose_fat', 82, cut, _d(11, 12)), '3.2 of 8.0 kg done');
      // The numbers are the app's rounding of the real floats.
      expect(roundChange(90.0 - 86.8), 3.2);
    });

    test('a day between two weigh-ins uses the earlier one', () {
      expect(_line('lose_fat', 82, cut, _d(11, 30)), '3.2 of 8.0 kg done');
      expect(_line('lose_fat', 82, cut, _d(11, 11)), '1.5 of 8.0 kg done');
    });

    test('past the target: capped at the total', () {
      expect(_line('lose_fat', 82, cut, _d(12, 1)), '8.0 of 8.0 kg done');
      expect(_line('lose_fat', 82, cut, _d(12, 25)), '8.0 of 8.0 kg done');
    });

    test('Build 60 -> 65 at 62.04', () {
      const ins = [('2026-10-12', 60.0), ('2026-11-12', 62.04)];
      expect(_line('build_muscle', 65, ins, _d(11, 12)), '2.0 of 5.0 kg done');
    });
  });

  group('the change since the first weigh-in', () {
    test('Cut, the wrong way and exactly level: the change line', () {
      const up = [('2026-10-12', 90.0), ('2026-11-12', 91.0)];
      expect(_line('lose_fat', 82, up, _d(11, 12)), '+1.0 kg since 12 Oct 2026');
      const level = [('2026-10-12', 90.0), ('2026-11-12', 90.0)];
      expect(
          _line('lose_fat', 82, level, _d(11, 12)), '0.0 kg since 12 Oct 2026');
    });

    test('a goal and target that disagree: the change line', () {
      // Cut with the target above the start; Build with it below.
      expect(_line('lose_fat', 95, cut, _d(11, 12)),
          '−3.2 kg since 12 Oct 2026');
      const ins = [('2026-10-12', 60.0), ('2026-11-12', 62.0)];
      expect(_line('build_muscle', 55, ins, _d(11, 12)),
          '+2.0 kg since 12 Oct 2026');
    });

    test('no loss or gain goal, or no target (D11)', () {
      for (final goal in ['general_fitness', 'recomp', 'strength', 'Not set', '']) {
        expect(_line(goal, 82, cut, _d(11, 12)),
            '−3.2 kg since 12 Oct 2026', reason: goal);
      }
      expect(
          _line('lose_fat', 0, cut, _d(11, 12)), '−3.2 kg since 12 Oct 2026');
      // The start IS the target: nothing to count towards.
      expect(_line('lose_fat', 90, cut, _d(11, 12)),
          '−3.2 kg since 12 Oct 2026');
    });
  });

  group('no line', () {
    test('the first weigh-in\'s day, an earlier day, no weigh-ins', () {
      expect(_line('lose_fat', 82, cut, _d(10, 12)), isNull);
      expect(_line('lose_fat', 82, cut, _d(10, 19)), isNull,
          reason: 'only one weigh-in on or before it');
      expect(_line('lose_fat', 82, cut, _d(9, 1)), isNull);
      expect(_line('lose_fat', 82, const [], _d(11, 12)), isNull);
      expect(_line('lose_fat', 82, const [('2026-10-12', 90.0)], _d(11, 12)),
          isNull);
    });
  });

  group('the weigh-ins', () {
    test('one per day (the last row wins); the start is the first REAL '
        'weigh-in, not a weekly mean', () {
      final ins = photoTimelineWeighIns(const [
        WeightEntryData(date: '2026-10-05', weight: 90.0),
        WeightEntryData(date: '2026-10-07', weight: 89.0), // same week
        WeightEntryData(date: '2026-11-12', weight: 87.0),
        WeightEntryData(date: '2026-11-12', weight: 86.8),
      ]);
      expect(ins, [
        ('2026-10-05', 90.0),
        ('2026-10-07', 89.0),
        ('2026-11-12', 86.8),
      ]);
      // Counted from 90.0, not from the first week's mean of 89.5.
      expect(_line('lose_fat', 82, ins, _d(11, 12)), '3.2 of 8.0 kg done');
    });

    test('the weigh-in on or before a day', () {
      expect(photoTimelineWeighInAt(cut, _d(11, 12)),
          (dayKey: '2026-11-12', weight: 86.8));
      expect(photoTimelineWeighInAt(cut, _d(11, 11)),
          (dayKey: '2026-10-20', weight: 88.5));
      expect(photoTimelineWeighInAt(cut, _d(10, 11)), isNull);
      expect(photoTimelineWeighInAt(const [], _d(10, 11)), isNull);
    });

    test('the day key of a UTC day', () {
      expect(photoTimelineDayKey(_d(1, 5)), '2026-01-05');
      expect(photoTimelineDayKey(DateTime.utc(2026, 12, 31)), '2026-12-31');
    });
  });
}
