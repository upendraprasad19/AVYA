// The photo lane's pure rules (OI-648, docs/plans/weight-photo-lane.md
// sections 3.1, 7 and 8): which photo days share a chip, where a chip is
// centred, what a tap on a chip reports, and the dashed line under the lane.
library;

import 'dart:math';
import 'dart:ui' show Offset;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_photo_markers.dart';

List<List<int>> _spans(List<WeightTrendLaneChip> chips) =>
    [for (final c in chips) [c.from, c.to]];

WeightTrendMarker _m(double x, List<String> ids, {int? dayIndex}) =>
    WeightTrendMarker(x: x, y: 80 - x, dayIndex: dayIndex, photoIds: ids);

void main() {
  group('weightTrendLaneChips', () {
    test('no marker, no chip; one marker, one chip at its centre', () {
      expect(weightTrendLaneChips(const []), isEmpty);
      final one = weightTrendLaneChips(const [120]);
      expect(_spans(one), [
        [0, 0]
      ]);
      expect(one.single.centre, 120);
    });

    test('exactly the minimum gap apart: two chips; a hair nearer: one chip '
        'on the LATER marker', () {
      expect(kWeightTrendLaneChipMinGapPx, 22);
      final apart = weightTrendLaneChips(const [100, 122]);
      expect(_spans(apart), [
        [0, 0],
        [1, 1]
      ]);
      final near = weightTrendLaneChips(const [100, 121.9]);
      expect(_spans(near), [
        [0, 1]
      ]);
      expect(near.single.centre, 121.9);
    });

    test('a chain 10 px apart: each chip is anchored on its latest marker and '
        'takes the markers under 22 px left of THAT anchor', () {
      // Centres 0, 10, 20, 30, 40. From the right: anchor 40 takes 30 and 20
      // (20 px away), not 10 (30 px). Anchor 10 takes 0.
      final chips = weightTrendLaneChips(const [0, 10, 20, 30, 40]);
      expect(_spans(chips), [
        [0, 1],
        [2, 4]
      ]);
      expect([for (final c in chips) c.centre], [10, 40]);
    });

    test('sweep: every marker is in exactly one chip, chips are sorted and '
        'never nearer than the minimum gap, the latest marker anchors one',
        () {
      final rnd = Random(648);
      for (var round = 0; round < 200; round++) {
        final n = 1 + rnd.nextInt(60);
        final centres = [for (var i = 0; i < n; i++) rnd.nextDouble() * 280]
          ..sort();
        final chips = weightTrendLaneChips(centres);
        var next = 0;
        for (var i = 0; i < chips.length; i++) {
          expect(chips[i].from, next, reason: 'no marker skipped or shared');
          expect(chips[i].to, greaterThanOrEqualTo(chips[i].from));
          expect(chips[i].centre, centres[chips[i].to]);
          if (i > 0) {
            expect(chips[i].centre - chips[i - 1].centre,
                greaterThanOrEqualTo(kWeightTrendLaneChipMinGapPx));
          }
          next = chips[i].to + 1;
        }
        expect(next, n);
        expect(chips.last.to, n - 1);
      }
    });
  });

  group('weightTrendLaneChipCentre', () {
    test('inside the lane it is the marker\'s own x', () {
      expect(weightTrendLaneChipCentre(100, 288), 100);
      expect(weightTrendLaneChipCentre(8, 288), 8);
      expect(weightTrendLaneChipCentre(280, 288), 280);
    });

    test('at the lane\'s right edge the whole chip is pulled inside', () {
      expect(kWeightTrendLaneChipWidth, 16);
      expect(weightTrendLaneChipCentre(288, 288), 280);
      expect(weightTrendLaneChipCentre(281, 288), 280);
      expect(weightTrendLaneChipCentre(3, 288), 8);
    });

    test('merging runs on the pulled-in centres: a marker 20 px left of the '
        'right edge shares the edge marker\'s chip (12 px after the pull)',
        () {
      const lane = 288.0;
      final centres = [
        weightTrendLaneChipCentre(268, lane),
        weightTrendLaneChipCentre(288, lane),
      ];
      expect(centres, [268, 280]);
      expect(_spans(weightTrendLaneChips(centres)), [
        [0, 1]
      ]);
    });
  });

  group('weightTrendLaneMarker', () {
    final markers = [
      _m(3, ['a'], dayIndex: 1),
      _m(10, ['b', 'c'], dayIndex: 4),
      _m(11, ['d']),
    ];

    test('a chip of one marker reports that very marker', () {
      const chip = WeightTrendLaneChip(from: 1, to: 1, centre: 50);
      expect(identical(weightTrendLaneMarker(markers, chip), markers[1]),
          isTrue);
    });

    test('a merged chip: the latest day\'s place, every id oldest first', () {
      const chip = WeightTrendLaneChip(from: 0, to: 2, centre: 50);
      final m = weightTrendLaneMarker(markers, chip);
      expect(m.x, 11);
      expect(m.y, markers[2].y);
      expect(m.dayIndex, isNull);
      expect(m.photoIds, ['a', 'b', 'c', 'd']);
      expect(m.photoIds.last, 'd');

      const firstTwo = WeightTrendLaneChip(from: 0, to: 1, centre: 50);
      final n = weightTrendLaneMarker(markers, firstTwo);
      expect(n.x, 10);
      expect(n.dayIndex, 4);
      expect(n.photoIds, ['a', 'b', 'c']);
    });
  });

  group('weightTrendLaneDropLine', () {
    test('from the plot\'s top to 6 px above the dot, at the dot\'s x', () {
      final line = weightTrendLaneDropLine(const Offset(40, 50))!;
      expect(line.from, const Offset(40, 0));
      expect(line.to, const Offset(40, 44));
    });

    test('a dot 6 px or less from the top gets no line', () {
      expect(weightTrendLaneDropLine(const Offset(40, 6)), isNull);
      expect(weightTrendLaneDropLine(const Offset(40, 0)), isNull);
      expect(weightTrendLaneDropLine(const Offset(40, 6.5))!.to,
          const Offset(40, 0.5));
    });
  });

  test('what a screen reader says for a chip', () {
    expect(weightTrendLaneChipLabel(1, '7 Dec 2026'),
        'Progress photo, 7 Dec 2026');
    expect(weightTrendLaneChipLabel(3, '7 Dec 2026'),
        '3 progress photos, latest 7 Dec 2026');
  });
}
