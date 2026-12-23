// AS5b-3 (plan docs/plans/athlete-state-as5b3-session-length.md, D1): the
// promise behind the card, on real plans with the app's own time model. Who has
// 45 minutes for a 60-minute plan is asked and leaves less undone afterwards;
// who has the time, or skips sets here and there, is never asked. The full
// measurement is in athlete-state-as5b3-measure.dart.txt.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/train/services/session_length.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpHiveForTests();
    await HiveService.instance.exerciseBox.putAll({
      for (final r
          in (jsonDecode(
                    File('assets/data/exercise_library.json').readAsStringSync(),
                  )
                  as List)
              .whereType<Map>())
        r['id'] as String: Map<String, dynamic>.from(r),
    });
  });

  tearDownAll(() => tearDownHiveForTests(tmp));

  test('asked when the time is short, not otherwise; less is left undone', () {
    final random = Random(7);

    /// The stored session of a user who trains [minutes] (a day varies by five)
    /// and passes over [skips] of the sets.
    Map<String, dynamic> trained(WorkoutDay day, int minutes, double skips) {
      final lifts = [for (final e in day.exercises) e.toMap()];
      double secondsOf(List<Map> x) =>
          budgetedDaySeconds({...day.toMap(), 'exercises': x}, finisher: const []) ?? 0;
      final done = List.filled(lifts.length, 0);
      final today = (minutes + random.nextInt(11) - 5) * 60;
      final soFar = <Map>[];
      var used = 0.0, before = 0.0;
      outer:
      for (final (i, e) in lifts.indexed) {
        // Each lift takes this user up to 30% more or less than the app thinks.
        final own = 0.7 + 0.6 * random.nextDouble();
        soFar.add({...e, 'sets': 0});
        for (var s = 1; s <= (e['sets'] as int); s++) {
          soFar.last['sets'] = s;
          final total = secondsOf(soFar), cost = (total - before) * own;
          before = total;
          if (random.nextDouble() < skips) continue;
          if (used + cost > today) break outer;
          used += cost;
          done[i]++;
        }
      }
      return {
        'readiness': null,
        'planned': [
          for (final (i, e) in lifts.indexed) {'slot': i, 'sets': e['sets']},
        ],
        'final': [
          for (final (i, e) in lifts.indexed)
            {
              'slot': i,
              'sets': e['sets'],
              'checked': done[i],
              'warmups': 0,
              'write_failed': false,
              'chat': 'none',
            },
        ],
      };
    }

    final asked = <String, int>{};
    var plans = 0, leftBefore = 0.0, leftAfter = 0.0, changed = 0;
    for (final (level, tier, days, phase) in [
      for (final level in ['beginner', 'intermediate', 'advanced'])
        for (final tier in ['home_dumbbells', 'full_gym'])
          for (final days in [3, 4, 6])
            for (final phase in [1, 2]) (level, tier, days, phase),
    ]) {
      plans++;
      final built = <int, Phase>{};
      List<SessionSets> phaseOf(int plan, int minutes, double skips) => [
        for (final w
            in (built[plan] ??= PlanGenerator.instance.generateV4(
              goal: 'build_muscle',
              equipment: tier,
              daysPerWeek: days,
              phase: phase,
              experienceLevel: level,
              injuries: const [],
              sessionDuration: plan,
            )).weekPlans)
          for (final d in w.workoutDays) ?sessionSetsOf(trained(d, minutes, skips)),
      ];
      double left(List<SessionSets> s) =>
          1 -
          s.fold(0, (a, e) => a + e.done) / s.fold(0, (a, e) => a + e.planned);
      for (final (name, plan, minutes, skips) in [
        ('45 for a plan of 60', 60, 45, .03),
        ('45 for a plan of 45', 45, 45, .03),
        ('60 for a plan of 60', 60, 60, .03),
        ('all the time, a quarter skipped', 60, 300, .25),
      ]) {
        final phase = phaseOf(plan, minutes, skips);
        final offer = shorterPlan(phase, minutes: plan)?.offer;
        asked[name] = (asked[name] ?? 0) + (offer == null ? 0 : 1);
        if (offer == null) continue;
        changed++;
        leftBefore += left(phase);
        leftAfter += left(phaseOf(offer, minutes, skips));
      }
    }
    // ignore: avoid_print
    print('SHARE of $plans plans: $asked; left undone '
        '${(100 * leftBefore / changed).round()}% to ${(100 * leftAfter / changed).round()}%');
    expect(plans, 36);
    expect(asked['45 for a plan of 60'], greaterThanOrEqualTo(29), reason: '80%');
    expect(asked['45 for a plan of 45'], 0);
    expect(asked['60 for a plan of 60'], 0);
    expect(asked['all the time, a quarter skipped'], 0);
    expect(leftAfter / changed, lessThan(0.6 * leftBefore / changed));
  });
}
