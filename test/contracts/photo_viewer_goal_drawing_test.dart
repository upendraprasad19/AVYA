// The photo viewer's taller graph and its goal drawing (OI-659,
// docs/plans/weight-photo-lane.md sections 4, 7 and 8): the height rule, what
// the graph says about the goal (and that it agrees with the stats line), and
// the pure geometry of the filled progress and the "to go" bracket.
library;

import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_stats.dart';
import 'package:icanbefitter/features/profile/services/photo_timeline_view.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_axis.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_graph.dart';

String _key(int day) =>
    '2026-${(1 + day ~/ 28).toString().padLeft(2, '0')}-'
    '${(1 + day % 28).toString().padLeft(2, '0')}';

List<(String, double)> _ins(List<double> kgs) =>
    [for (var i = 0; i < kgs.length; i++) (_key(i), kgs[i])];

bool _inside(List<Offset> outline, Offset p) =>
    (Path()..addPolygon(outline, true)).contains(p);

void main() {
  group('photoTimelineGraphHeight', () {
    test('the table: 40% of the body, the photo keeps 200 px, never under the '
        'plot plus the lane, never over 340; the sentence takes its height from '
        'the graph', () {
      // No sentence, then one, two and three lines of it (13 px each).
      for (final (body, heights) in [
        (520.0, [146, 146, 146, 146]),
        (543.0, [159, 146, 146, 146]),
        (600.0, [216, 203, 190, 177]),
        (660.0, [264, 263, 250, 237]),
        (696.0, [278, 278, 278, 273]),
        (800.0, [320, 320, 320, 320]),
        (2000.0, [340, 340, 340, 340]),
      ]) {
        for (var lines = 0; lines < 4; lines++) {
          expect(photoTimelineGraphHeight(body, sentenceHeight: lines * 13.0),
              heights[lines],
              reason: '$body px, $lines lines');
        }
      }
    });

    test('it never shrinks as the body grows, nor grows with the sentence', () {
      for (final lines in [0.0, 13.0, 39.0, 129.0]) {
        var last = 0.0;
        for (var h = 520.0; h <= 2000; h += 1) {
          final g = photoTimelineGraphHeight(h, sentenceHeight: lines);
          expect(g, greaterThanOrEqualTo(last));
          expect(g,
              lessThanOrEqualTo(photoTimelineGraphHeight(h, sentenceHeight: 0)));
          last = g;
        }
      }
    });
  });

  test('the graph is drawn from 520 px on, and later the more lines the '
      'sentence has', () {
    for (final (sentence, from) in [
      (0.0, 520.0),
      (13.0, 520.0),
      (26.0, 533.0),
      (39.0, 546.0),
      (129.0, 636.0),
    ]) {
      expect(photoTimelineShowsGraph(from, sentenceHeight: sentence), isTrue,
          reason: '$sentence');
      expect(
          photoTimelineShowsGraph(from - 0.5, sentenceHeight: sentence), isFalse,
          reason: '$sentence');
    }
  });

  group('photoTimelineProgress', () {
    test('a Cut on its way: the goal is below, to go = total minus done', () {
      final p = photoTimelineProgress(
          goal: 'lose_fat', target: 76, ins: _ins([84.6, 80, 78.7]))!;
      expect(p.lose, isTrue);
      // 8.6 in all, 5.9 done.
      expect(p.toGoKg, 2.7);
    });

    test('a Build mirrors it', () {
      final p = photoTimelineProgress(
          goal: 'build_muscle', target: 65, ins: _ins([60, 61, 62]))!;
      expect(p.lose, isFalse);
      expect(p.toGoKg, 3.0);
    });

    test('reached by the app\'s one rule (within 0.5 kg): a drawing, no "to '
        'go"; 0.6 kg away still has one', () {
      final at = photoTimelineProgress(
          goal: 'lose_fat', target: 76, ins: _ins([84.6, 76.5]))!;
      expect(at.toGoKg, isNull);
      final near = photoTimelineProgress(
          goal: 'lose_fat', target: 76, ins: _ins([84.6, 76.6]))!;
      expect(near.toGoKg, 0.6);
    });

    test('no drawing: Maintain, no goal, no target, a target on the wrong '
        'side, no weigh-in', () {
      final ins = _ins([84.6, 80]);
      expect(
          photoTimelineProgress(goal: 'general_fitness', target: 76, ins: ins),
          isNull);
      expect(photoTimelineProgress(goal: 'Not set', target: 76, ins: ins),
          isNull);
      expect(photoTimelineProgress(goal: 'lose_fat', target: 0, ins: ins),
          isNull);
      expect(photoTimelineProgress(goal: 'lose_fat', target: 90, ins: ins),
          isNull);
      expect(photoTimelineProgress(goal: 'lose_fat', target: 76, ins: const []),
          isNull);
    });

    test('one weigh-in, or a regain past the start: the whole total is to go',
        () {
      expect(
          photoTimelineProgress(
                  goal: 'lose_fat', target: 76, ins: _ins([84.6]))!
              .toGoKg,
          8.6);
      expect(
          photoTimelineProgress(
                  goal: 'lose_fat', target: 76, ins: _ins([84.6, 86]))!
              .toGoKg,
          8.6);
    });

    test('it is about the LATEST weigh-in whatever came before', () {
      final a = photoTimelineProgress(
          goal: 'lose_fat', target: 76, ins: _ins([84.6, 77, 80]))!;
      expect(a.toGoKg, 4.0);
    });

    test('sweep: on the latest weigh-in\'s day the stats line\'s done part and '
        'the graph\'s to-go add up to the total', () {
      final rnd = Random(659);
      var paired = 0;
      for (var round = 0; round < 300; round++) {
        final lose = rnd.nextBool();
        final start = 60 + rnd.nextInt(400) / 10;
        final total = 1 + rnd.nextInt(150) / 10;
        final target = lose ? start - total : start + total;
        final kgs = [start];
        for (var i = 0; i < 1 + rnd.nextInt(8); i++) {
          kgs.add(start + (lose ? -1 : 1) * rnd.nextInt(180) / 10 - 0.5);
        }
        final ins = _ins(kgs);
        final goal = lose ? 'lose_fat' : 'build_muscle';
        final p = photoTimelineProgress(goal: goal, target: target, ins: ins);
        final line = photoTimelineStatsLine(
            goal: goal,
            target: target,
            ins: ins,
            day: DateTime.parse('${ins.last.$1}T00:00:00Z'));
        final m = RegExp(r'^([\d.]+) of ([\d.]+) kg done$').firstMatch(line!);
        if (p == null || p.toGoKg == null || m == null) continue;
        final done = (double.parse(m.group(1)!) * 10).round();
        final all = (double.parse(m.group(2)!) * 10).round();
        expect(done + (p.toGoKg! * 10).round(), all, reason: '$kgs -> $target');
        paired++;
      }
      expect(paired, greaterThan(60), reason: 'the sweep must reach the case');
    });
  });

  group('weightTrendProgressFill', () {
    // Start level y = 20. The line dips to y 60 (goal side for a Cut), rises
    // to y 10 (a regain past the start), dips to y 80.
    const line = [Offset(0, 20), Offset(50, 60), Offset(100, 10), Offset(150, 80)];

    test('a Cut: filled between the start level and the line, below the '
        'start only', () {
      final fill = weightTrendProgressFill(line, 20, lose: true);
      expect(_inside(fill, const Offset(50, 40)), isTrue);
      expect(_inside(fill, const Offset(140, 40)), isTrue);
      expect(_inside(fill, const Offset(50, 70)), isFalse,
          reason: 'beyond the line');
      expect(_inside(fill, const Offset(100, 15)), isFalse,
          reason: 'a regain past the start is not progress');
      // The line crosses the start level at x = 90: just right of it, just
      // under the start level, nothing is filled.
      expect(_inside(fill, const Offset(95, 22)), isFalse);
      expect(_inside(fill, const Offset(85, 22)), isTrue);
      for (final p in fill) {
        expect(p.dy, greaterThanOrEqualTo(20));
      }
    });

    test('a Build: the mirror, above the start only', () {
      final up = [for (final p in line) Offset(p.dx, 40 - p.dy)];
      final fill = weightTrendProgressFill(up, 20, lose: false);
      expect(_inside(fill, const Offset(50, 0)), isTrue);
      expect(_inside(fill, const Offset(50, -30)), isFalse);
      expect(_inside(fill, const Offset(100, 25)), isFalse);
      expect(_inside(fill, const Offset(95, 18)), isFalse);
      for (final p in fill) {
        expect(p.dy, lessThanOrEqualTo(20));
      }
    });

    test('fewer than two points: nothing', () {
      expect(weightTrendProgressFill(const [Offset(0, 20)], 20, lose: true),
          isEmpty);
    });
  });

  group('the "to go" bracket and its text', () {
    test('24 px or more between the latest point and the goal: a bracket 7 px '
        'clear of the point; under 24: none', () {
      expect(kWeightTrendToGoMinSpanPx, 24);
      final cut = weightTrendToGoBracket(100, 124)!;
      expect(cut.from, 107);
      expect(cut.to, 124);
      expect(weightTrendToGoBracket(100, 123.9), isNull);
      final build = weightTrendToGoBracket(100, 76)!;
      expect(build.from, 93);
      expect(build.to, 76);
      expect(weightTrendToGoBracket(100, 76.1), isNull);
    });

    test('with a bracket the text sits directly left of it at mid height', () {
      const p = WeightTrendUnderlayPainter(
          plotSize: Size(300, 200),
          lines: [],
          toGoText: 'x',
          toGoBracket: (from: 47, to: 147),
          goalY: 147,
          latestY: 40);
      expect(p.toGoTextOrigin(const Size(70, 12)), const Offset(216, 91));
    });

    test('without a bracket: on the far side of the goal line, when it fits', () {
      WeightTrendUnderlayPainter painter(double latestY, double goalY) =>
          WeightTrendUnderlayPainter(
              plotSize: const Size(300, 200),
              lines: const [],
              toGoText: 'x',
              goalY: goalY,
              latestY: latestY);
      // A Cut near its goal: below the goal line.
      expect(painter(140, 150).toGoTextOrigin(const Size(70, 12)),
          const Offset(226, 154));
      // No room under a goal line at the plot's floor.
      expect(painter(185, 195).toGoTextOrigin(const Size(70, 12)), isNull);
      // A Build near its goal: above the goal line; none at the ceiling.
      expect(painter(60, 50).toGoTextOrigin(const Size(70, 12)),
          const Offset(226, 34));
      expect(painter(12, 6).toGoTextOrigin(const Size(70, 12)), isNull);
    });

    test('the labels', () {
      expect(weightTrendToGoText(2.7), '2.7 KG TO GO');
      expect(weightTrendToGoText(4), '4.0 KG TO GO');
      expect(weightTrendStartLabel(84.6), 'START 84.6');
      expect(weightTrendGoalLabel(76, withTenths: true), 'Goal: 76kg');
      expect(weightTrendGoalLabel(75.5, withTenths: true), 'Goal: 75.5kg');
      expect(weightTrendGoalLabel(75.5, withTenths: false), 'Goal: 76kg');
      expect(weightTrendGoalLabel(75.04, withTenths: true), 'Goal: 75kg');
    });
  });
}
