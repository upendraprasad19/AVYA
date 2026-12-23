// AS5c-2 (plan docs/plans/athlete-state-as5c2-volume-step.md, D1): of the cards
// the room rule lets through, how many change the next plan once accepted. No
// training history, so every accept asks for one set less. The share is the
// promise behind the card; a room rule that lets hopeless ones through fails.
@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/features/train/services/volume_step_accepts.dart';
import 'package:icanbefitter/features/train/services/volume_step_reader.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  final all = Platform.environment['RECORD_VOLUME_STEP_SHARE'] == '1';

  setUpAll(() async {
    tmp = await setUpHiveForTests();
    setTestClockTo(DateTime.utc(2027, 1, 4, 6, 30));
    await HiveService.instance.exerciseBox.putAll({
      for (final r in (jsonDecode(File('assets/data/exercise_library.json')
              .readAsStringSync()) as List)
          .whereType<Map>())
        r['id'] as String: Map<String, dynamic>.from(r),
    });
    await CaptainsLogFlag.debugSet(true);
    await ProposalsFlag.debugSet(true);
    await PlanEngineFlags.debugSetLearnedVolumeStep(true);
  });

  tearDownAll(() async {
    resetTestClock();
    await tearDownHiveForTests(tmp);
  });

  Future<void> accepted(String? group) =>
      HiveService.instance.userBox.put('proposal_decisions', {
        'v': 1,
        'pulled': true,
        'events': [
          if (group != null)
            {
              'id': '3f2b8c1e-0a4d-4e6f-9b7a-000000000001',
              'code': 't3',
              'proposal_key': volumeStepKeyOf(group),
              'kind': 'accepted',
              'variant': 'full',
              'ist_day': '2027-01-04',
              'seq': 1,
              'payload': {
                'value': [group],
                'step': -1,
              },
            },
        ],
      });

  test('an accept that the room rule let through changes the next plan', () async {
    final repo = ExerciseRepository.instance;
    final totals = <String, List<int>>{};
    void count(String key, bool changed) {
      final t = totals[key] ??= [0, 0];
      t[0]++;
      if (changed) t[1]++;
    }

    for (final goal in ['build_muscle', 'lose_fat', 'general_fitness']) {
      for (final level in ['beginner', 'intermediate', 'advanced']) {
        for (final tier in ['bodyweight', 'home_dumbbells', 'basic_gym', 'full_gym']) {
          for (final days in all ? [3, 4, 5, 6] : [4]) {
            for (final phase in all ? [1, 2, 5, 6] : [1, 2]) {
              Phase plan(int phase) => PlanGenerator.instance.generateV4(
                    goal: goal,
                    equipment: tier,
                    daysPerWeek: days,
                    phase: phase,
                    experienceLevel: level,
                    injuries: const [],
                    sessionDuration: 60,
                    applyVolumeTitration: phase > 1,
                  );
              List<Map<String, dynamic>> rows(Phase p) => [
                    for (final w in p.weekPlans)
                      for (final d in w.workoutDays)
                        {
                          'week': w.weekNumber,
                          'week_character': w.weekCharacter,
                          'exercises': [for (final e in d.exercises) e.toMap()],
                        },
                  ];
              // The sets of [group] each week, and every exercise name.
              List<int> sets(Phase p, String group) => [
                    for (final w in p.weekPlans)
                      [
                        for (final d in w.workoutDays)
                          for (final e in d.exercises)
                            if (budgetGroupsOf(repo.getByExactName(e.exerciseName))
                                .contains(group))
                              e.sets,
                      ].fold(0, (a, b) => a + b),
                  ];
              List<String> names(Phase p) => [
                    for (final w in p.weekPlans)
                      for (final d in w.workoutDays)
                        for (final e in d.exercises) e.exerciseName,
                  ];

              await accepted(null);
              final room = groupsWithRoom(
                rows(plan(phase)),
                SessionBudget.weeklyBand(FitnessGoals.of(goal).planGoal,
                        PlanGenerator.effectiveLevel(level, phase + 1))
                    .bottom,
                (l) => budgetGroupsOf(repo.getByExactName(l.name)),
              );
              final before = plan(phase + 1);
              for (final group in room) {
                await accepted(group);
                final after = plan(phase + 1);
                expect(names(after), names(before));
                final a = sets(before, group), b = sets(after, group);
                for (var w = 0; w < a.length; w++) {
                  expect(a[w] - b[w], anyOf(0, 1),
                      reason: '$goal $level $tier $days $phase $group week $w');
                }
                final changed = a.toString() != b.toString();
                for (final k in ['all', goal, level, tier, 'days $days', 'phase $phase', group]) {
                  count(k, changed);
                }
              }
            }
          }
        }
      }
    }
    final report = [
      for (final MapEntry(key: k, value: v) in totals.entries)
        '$k: ${v[1]} of ${v[0]} (${(100 * v[1] / v[0]).round()}%)',
    ];
    if (all) {
      File('build/volume_step_share.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync(report.join('\n'));
    }
    final [n, changed] = totals['all']!;
    expect(n, greaterThan(50), reason: 'the rule lets some through');
    expect(changed / n, greaterThanOrEqualTo(0.85), reason: report.join('\n'));
  });
}
