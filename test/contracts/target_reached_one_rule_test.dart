// OI-638 (founder 2026-12-07, "one rule: within 0.5 kg"): every place that
// says or acts on "the target weight is reached" asks ONE function,
// `targetReached` (lib/features/onboarding/target_weight_check.dart). One
// table of cases is run through the function, the real Home chart, the Weekly
// Report callout's decision, the Home "Target reached" card's rule and the
// date gate, so they cannot drift apart again.
// Plan: docs/plans/oi638-target-reached-one-rule.md.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/features/profile/services/goal_reached.dart';
import 'package:icanbefitter/shared/widgets/weight_trend_chart.dart';

typedef _Row = ({String goal, double latest, double target, bool reached});

_Row _r(String goal, double latest, double target, bool reached) =>
    (goal: goal, latest: latest, target: target, reached: reached);

const _footer = "You've reached your goal weight!";

/// Goal keys with no direction: Maintain, the legacy keys, an empty goal, and a
/// made-up key that only LOOKS like a Cut (the rule matches the exact keys).
const _noDirection = ['general_fitness', 'strength', 'recompose', '', 'lose_weight'];

final List<_Row> _rows = [
  // A Cut to 78: at or under 78.5, however far below.
  _r('lose_fat', 78.5, 78, true),
  _r('lose_fat', 78.6, 78, false),
  _r('lose_fat', 78.0, 78, true),
  _r('lose_fat', 77.5, 78, true),
  _r('lose_fat', 70.0, 78, true),
  _r('lose_fat', 90.0, 78, false),
  // 78.3 - 77.8 is not exactly 0.5 in doubles; in tenths it is 5.
  _r('lose_fat', 78.3, 77.8, true),
  _r('lose_fat', 78.4, 77.8, false),
  // A Build to 75: at or over 74.5, however far above.
  _r('build_muscle', 74.5, 75, true),
  _r('build_muscle', 74.4, 75, false),
  _r('build_muscle', 75.0, 75, true),
  _r('build_muscle', 75.5, 75, true),
  _r('build_muscle', 85.0, 75, true),
  _r('build_muscle', 60.0, 75, false),
  _r('build_muscle', 77.8, 78.3, true),
  _r('build_muscle', 77.7, 78.3, false),
  // No direction: 0.5 kg on either side, and nothing beyond it.
  for (final g in _noDirection) ...[
    _r(g, 78.5, 78, true),
    _r(g, 78.6, 78, false),
    _r(g, 77.5, 78, true),
    _r(g, 77.4, 78, false),
    _r(g, 70.0, 78, false),
  ],
  // No real target is never reached. A latest within 0.5 kg of 0 is the only
  // input that tells `target <= 0` from `target < 0`.
  _r('lose_fat', 0.3, 0, false),
  _r('build_muscle', 0.3, 0, false),
  _r('strength', 0.3, 0, false),
  _r('lose_fat', 78, -1, false),
  _r('build_muscle', 78, -1, false),
  _r('lose_fat', 78, double.nan, false),
  _r('build_muscle', 78, double.infinity, false),
  _r('', 78, double.nan, false),
  // A weigh-in that is not a number is never reached.
  _r('lose_fat', double.nan, 78, false),
  _r('build_muscle', double.infinity, 75, false),
  _r('', double.nan, 78, false),
];

String _name(_Row r) =>
    "'${r.goal}' latest ${r.latest} target ${r.target} -> ${r.reached}";

bool _directed(_Row r) => r.goal == 'lose_fat' || r.goal == 'build_muscle';

String _stripComments(String src) => src
    .split('\n')
    .map((l) {
      final i = l.indexOf('//');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n');

String _src(String path) => _stripComments(File(path).readAsStringSync());

/// The body of a top-level function of the rule file, from its signature to
/// the next top-level declaration named by [next].
String _slice(String src, String from, String next) {
  final start = src.indexOf(from);
  expect(start, greaterThanOrEqualTo(0), reason: 'missing: $from');
  final end = src.indexOf(next, start + from.length);
  expect(end, greaterThan(start), reason: 'missing after $from: $next');
  return src.substring(start, end);
}

void main() {
  test('the table has both answers for every kind of goal', () {
    for (final g in ['lose_fat', 'build_muscle', ..._noDirection]) {
      expect(_rows.where((r) => r.goal == g && r.reached), isNotEmpty,
          reason: g);
      expect(_rows.where((r) => r.goal == g && !r.reached), isNotEmpty,
          reason: g);
    }
    expect(kTargetReachedWindowKg, 0.5);
  });

  group('1. the rule', () {
    for (final r in _rows) {
      test(_name(r), () {
        expect(
            targetReached(goal: r.goal, latest: r.latest, target: r.target),
            r.reached);
      });
    }
  });

  group('2. the Home chart footer', () {
    for (final r in _rows) {
      if (!r.latest.isFinite || !r.target.isFinite) continue;
      testWidgets(_name(r), (tester) async {
        // Wide: the footer line is wider than a phone in the test font.
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WeightTrendChart(
                entries: [
                  // An earlier weigh-in that would give the other answer if
                  // the footer read it instead of the latest: far on the
                  // not-reached side (below a Build's target, above any
                  // other), or at the target itself.
                  WeightTrendPoint(
                      date: '2026-12-01',
                      weight: !r.reached
                          ? r.target
                          : r.goal == 'build_muscle'
                              ? r.target - 40
                              : r.latest + 40),
                  WeightTrendPoint(date: '2026-12-05', weight: r.latest),
                ],
                targetWeight: r.target,
                goal: r.goal,
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(_footer),
            r.reached ? findsOneWidget : findsNothing);
      });
    }

    testWidgets('no goal given: the no-direction arm', (tester) async {
      // Wide: the footer line is wider than a phone in the test font.
        tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Future<void> pump(double latest) async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WeightTrendChart(
                entries: [
                  const WeightTrendPoint(date: '2026-12-01', weight: 90),
                  WeightTrendPoint(date: '2026-12-05', weight: latest),
                ],
                targetWeight: 78,
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
      }

      await pump(77.5);
      expect(find.text(_footer), findsOneWidget);
      await pump(70);
      expect(find.text(_footer), findsNothing);
    });
  });

  group('3. the Weekly Report callout decides reached by the same rule', () {
    for (final r in _rows) {
      if (r.goal == 'general_fitness') continue; // Maintain: onTarget / offTarget
      test(_name(r), () {
        // Both directions of travel: reached is asked before the trend.
        for (final first in [r.latest + 1, r.latest - 1]) {
          final kind = projectionCalloutKind(
              goal: r.goal,
              firstW: first,
              lastW: r.latest,
              weeksDiff: 2,
              target: r.target);
          expect(kind == ProjectionCalloutKind.reached, r.reached,
              reason: 'first $first gave $kind');
        }
      });
    }

    test('no real target, a last weigh-in near 0: none, never reached', () {
      expect(
          projectionCalloutKind(
              goal: 'lose_fat', firstW: 0.5, lastW: 0.3, weeksDiff: 2, target: 0),
          ProjectionCalloutKind.none);
    });
  });

  group('4. the Home "Target reached" card', () {
    for (final r in _rows.where(_directed)) {
      test(_name(r), () {
        final cut = r.goal == 'lose_fat';
        final base = r.target.isFinite && r.target > 0 ? r.target : 100.0;
        // An approach weigh-in well outside the window, the day before.
        final approach = cut ? base + 5 : base - 5;
        final card = goalReachedFor(
          goal: r.goal,
          target: r.target,
          ins: [('2026-12-09', approach), ('2026-12-10', r.latest)],
          todayKey: '2026-12-10',
        );
        expect(card != null, r.reached);
      });
    }
  });

  group('5. no date to a target that is reached', () {
    for (final r in _rows.where((r) => _directed(r) && r.reached)) {
      test(_name(r), () {
        expect(
            canProjectGoalDate(
                goal: r.goal, current: r.latest, target: r.target),
            isFalse);
      });
    }

    test('0.6 kg short still gets its date', () {
      expect(canProjectGoalDate(goal: 'lose_fat', current: 78.6, target: 78),
          isTrue);
      expect(
          canProjectGoalDate(goal: 'build_muscle', current: 74.4, target: 75),
          isTrue);
    });
  });

  group('every surface asks the one rule (source, comments stripped)', () {
    const rulePath = 'lib/features/onboarding/target_weight_check.dart';

    test('the chart and the card call it and keep no window of their own', () {
      final chart = _src('lib/shared/widgets/weight_trend_chart.dart');
      final card = _src('lib/features/profile/services/goal_reached.dart');
      expect(chart, contains('targetReached('));
      expect(card, contains('targetReached('));
      // The shapes the two files used before OI-638.
      expect(RegExp(r'target\s*\)\s*\.abs\(\)').hasMatch(chart), isFalse);
      expect(RegExp(r'latest\s*[<>]=?\s*target').hasMatch(chart), isFalse);
      expect(card.contains('weightGapTenths('), isFalse);
      expect(RegExp(r'gap\s*[<>]=?\s*0').hasMatch(card), isFalse);
    });

    test('the callout asks it BEFORE the trend, and has no reached line of its own',
        () {
      final body = _slice(_src(rulePath),
          'ProjectionCalloutKind projectionCalloutKind(', 'bool journeyEtaAllowed(');
      final ask = body.indexOf('targetReached(');
      final adjust = body.indexOf('ProjectionCalloutKind.adjust');
      final rate = body.indexOf('final weeklyRate');
      expect(ask, greaterThanOrEqualTo(0));
      expect(adjust, greaterThanOrEqualTo(0));
      expect(rate, greaterThanOrEqualTo(0));
      expect(ask, lessThan(rate));
      expect(ask, lessThan(adjust));
      expect('ProjectionCalloutKind.reached'.allMatches(body).length, 1);
      expect(RegExp(r'abs\(\)\s*<=?\s*0\.5').hasMatch(body), isFalse);
    });

    test('the date gate asks it', () {
      final body = _slice(
          _src(rulePath), 'bool canProjectGoalDate(', 'enum ProjectionCalloutKind');
      expect(body, contains('targetReached('));
    });

    test('the Home card hands the profile goal to the chart', () {
      final home = _src('lib/features/home/widgets/home_weight_trend_card.dart');
      expect(home, contains("p['primary_goal']"));
      expect(RegExp(r'goal:\s*rawGoal is String \? rawGoal').hasMatch(home),
          isTrue);
    });
  });
}
