// OI-403: the coach's injury swap reads the library's injury tags, by the rule the plan is built with
// (`InjuryVocab.isContraindicated`). It looked at muscles only: for a lower back it gave a Front Squat, which the library tags
// `lower_back`, and it left a tagged exercise in the plan when no muscle of the part was named on it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/injury_swap_planner.dart';

import '../helpers/hive_test_setup.dart';

Map<String, dynamic> _row(String id, String muscle, [List<String> tags = const []]) => {
      'id': id,
      'name': id,
      'category': 'legs',
      'primary_muscles': [muscle],
      'injury_contraindications': tags,
      'equipment_needed': ['bodyweight'],
    };

const _parts = [
  'shoulder', 'elbow', 'wrist', 'lower_back', 'upper_back', 'knee', 'ankle',
  'hip', 'neck', 'chest', 'hamstring', 'quad', 'calf',
];

void main() {
  late Directory dir;
  final today = istDateStr(DateTime.now());

  setUp(() async => dir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(dir));

  Future<void> library(List<Map<String, dynamic>> rows) => HiveService.instance.exerciseBox.putAll({for (final r in rows) r['id']: r});

  Future<void> day(List<String> names) => HiveService.instance.workoutBox.put('schedule_$today', {
        'date': today,
        'type': 'workout',
        'status': 'planned',
        'exercises': [
          for (final n in names) {'exercise_id': n, 'exercise_name': n}
        ],
      });

  Future<InjuryPlan> plan(String part) => InjurySwapPlanner.instance.plan(bodyPart: part, severity: 'mild', daysAhead: 1);

  test('a substitute the library tags unsafe for the part is skipped for the next one', () async {
    await library([
      _row('Good Morning', 'lower back'),
      _row('Front Squat', 'quads', ['lower_back']),
      _row('Leg Extension', 'quads', ['knee']),
    ]);
    await day(['Good Morning']);
    expect([for (final s in (await plan('lower_back')).swaps) s.toName], ['Leg Extension']);
  });

  test('a planned exercise the library tags unsafe leaves the plan, whatever muscles it names', () async {
    await library([
      _row('Front Squat', 'quads', ['lower_back']),
      _row('Leg Extension', 'quads'),
      _row('Leg Curl', 'hamstrings'),
    ]);
    await day(['Front Squat', 'Leg Curl']);
    final p = await plan('lower_back');
    expect([for (final s in p.swaps) (s.fromName, s.toName)], [('Front Squat', 'Leg Extension')], reason: 'the Leg Curl is safe and stays');
    expect(p.unplaced, isEmpty);
  });

  test('a part without a tag of its own takes the joint that is saved to the profile', () async {
    await library([
      _row('Bench', 'chest'),
      _row('Overhead Press', 'triceps', ['shoulder']),
      _row('Pushdown', 'triceps', ['elbow']),
    ]);
    await day(['Bench']);
    expect([for (final s in (await plan('chest')).swaps) s.toName], ['Pushdown']);
  });

  test('a substitute is safe for the injuries already in the profile too, and they swap nothing by themselves', () async {
    await HiveService.instance.userBox.put('profile', <String, dynamic>{
      'equipment_access': 'bodyweight',
      'injuries': ['Bad knee'],
    });
    await library([
      _row('Good Morning', 'lower back'),
      _row('Leg Extension', 'quads', ['knee']),
      _row('Hack Squat', 'quads', ['knee']), // stands before Leg Curl in the box
      _row('Leg Curl', 'hamstrings'),
    ]);
    await day(['Good Morning', 'Leg Extension']);
    final p = await plan('lower_back');
    expect([for (final s in p.swaps) (s.fromName, s.toName)], [('Good Morning', 'Leg Curl')]);
    expect(p.unplaced, isEmpty, reason: 'the planned Leg Extension is no matter of this injury');
  });

  test('nothing safe is left: the exercise is named, not swapped for an unsafe one', () async {
    await library([_row('Good Morning', 'lower back'), _row('Front Squat', 'quads', ['lower_back'])]);
    await day(['Good Morning']);
    final p = await plan('lower_back');
    expect(p.swaps, isEmpty);
    expect([for (final u in p.unplaced) u.exerciseName], ['Good Morning']);
  });

  test('the shipped library: for every part, what is unsafe leaves the day and nothing unsafe comes in', () async {
    final rows = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    await library(rows);
    final byId = {for (final r in rows) r['id'] as String: r};
    // Every 20th row: 44 exercises of all categories in one day.
    final planned = [for (var i = 0; i < rows.length; i += 20) rows[i]];
    await HiveService.instance.workoutBox.put('schedule_$today', {
      'date': today,
      'type': 'workout',
      'status': 'planned',
      'exercises': [
        for (final r in planned) {'exercise_id': r['id'], 'exercise_name': r['name'], 'category': r['category']}
      ],
    });
    var swapped = 0;
    for (final part in _parts) {
      final token = InjuryVocab.coachPartToken(part)!;
      bool unsafe(Map r) => (r['injury_contraindications'] as List).contains(token);
      final p = await plan(part);
      swapped += p.swaps.length;
      expect([for (final s in p.swaps) if (unsafe(byId[s.toId]!)) '$part: ${s.toName}'], isEmpty);
      final gone = {for (final s in p.swaps) s.fromName, for (final u in p.unplaced) u.exerciseName};
      expect([for (final r in planned) if (unsafe(r) && !gone.contains(r['name'])) '$part: ${r['name']}'], isEmpty, reason: 'stays in the plan unnamed');
    }
    expect(swapped, greaterThan(50), reason: 'the walk really swapped');
  });
}
