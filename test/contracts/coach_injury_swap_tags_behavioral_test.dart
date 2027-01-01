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

  test('the best one of several: what the plan may give this level, then the same movement, then the curated list', () async {
    await HiveService.instance.userBox.put('profile', <String, dynamic>{'equipment_access': 'full_gym', 'fitness_experience': 'beginner'});
    Map<String, dynamic> push(String name, {List<String>? levels, String pattern = 'horizontal_push', String discipline = 'strength'}) => {
          ..._row(name, 'triceps'),
          'category': 'push',
          'movement_pattern': [pattern],
          'core_levels': levels ?? ['beginner'],
          'logging_type': 'weight_reps',
          'discipline': discipline,
        };
    Future<String?> pick(List<Map<String, dynamic>> rows) async {
      await HiveService.instance.exerciseBox.clear();
      await library([
        {...push('Bench'), 'injury_contraindications': ['shoulder']},
        ...rows,
      ]);
      await day(['Bench']);
      return (await plan('shoulder')).swaps.singleOrNull?.toName;
    }

    final curated = push('Floor Press'); // the fourth name in the order of the box
    final other = push('Close Push');
    final elsewhere = push('Arm Move', pattern: 'elbow_extension');
    final tooHard = push('Advanced Push', levels: ['advanced']);
    expect(await pick([curated, other, elsewhere, tooHard]), 'Floor Press');
    expect(await pick([other, elsewhere, tooHard]), 'Close Push');
    expect(await pick([elsewhere, tooHard]), 'Arm Move');
    expect(await pick([tooHard]), 'Advanced Push', reason: 'a last resort, not refused');
    final band = push('A Band Pull', discipline: 'prehab');
    expect(await pick([band, elsewhere]), 'Arm Move', reason: 'strength for strength, before the movement');
    expect(await pick([band]), 'A Band Pull');
    expect(await pick([{...other, 'logging_type': 'timed', 'name': 'A Hold', 'id': 'A Hold'}, {...other, 'logging_type': 'weight_reps'}]), 'Close Push',
        reason: 'counted in the unit of the one that leaves');
    expect(await pick([push('A Drill', discipline: 'conditioning'), {...push('A Hop'), 'high_impact': true}]), isNull);
    expect(await pick([{...push('A Leg Move'), 'category': 'legs'}]), isNull);

    // The level is read from the key the profile holds (`fitness_experience`).
    await HiveService.instance.userBox.put('profile', <String, dynamic>{'equipment_access': 'full_gym', 'fitness_experience': 'advanced'});
    expect(await pick([tooHard, elsewhere]), 'Advanced Push', reason: 'right for an advanced user, and the same movement');
    expect(File('lib/features/profile/screens/edit_profile_screen.dart').readAsStringSync(), contains("'fitness_experience':"));
    expect(await pick([push('A Clean', discipline: 'olympic'), push('A Lever', discipline: 'calisthenics_skill'), push('A Jump', discipline: 'plyometric')]), isNull);
  });

  test('the order of preference, step by step', () async {
    Map<String, dynamic> row(String name, Map<String, dynamic> with_) => {
          ..._row(name, 'triceps'),
          'category': 'push',
          'movement_pattern': ['horizontal_push'],
          'exercise_type': ['compound'],
          'core_levels': ['beginner'],
          'logging_type': 'weight_reps',
          'discipline': 'strength',
          'cns_demand': 3,
          ...with_,
        };
    Future<String?> pick(List<Map<String, dynamic>> rows, {String? experience, int phase = 1, Map<String, dynamic> leaves = const {}}) async {
      await HiveService.instance.userBox.put('profile', <String, dynamic>{'equipment_access': 'full_gym', 'fitness_experience': ?experience});
      await HiveService.instance.exerciseBox.clear();
      await library([row('Bench', {'injury_contraindications': ['shoulder'], ...leaves}), ...rows]);
      await HiveService.instance.workoutBox.put('schedule_$today', {
        'date': today,
        'type': 'workout',
        'status': 'planned',
        'phase': phase,
        'exercises': [{'exercise_id': 'Bench', 'exercise_name': 'Bench'}],
      });
      return (await plan('shoulder')).swaps.singleOrNull?.toName;
    }

    // The box walks its keys in the order of the alphabet: the name that starts with A stands first and wins a tie.
    const elsewhere = {'movement_pattern': ['elbow_extension']};
    const otherMuscle = {'primary_muscles': ['forearms']};

    // Kind before level: a drill for a drill, although no core list holds one.
    for (final discipline in ['yoga', 'mobility', 'prehab', 'cardio']) {
      expect(await pick([row('A Press', {}), row('B Drill', {'discipline': discipline, 'core_levels': <String>[], ...elsewhere})], leaves: {'discipline': discipline}), 'B Drill',
          reason: discipline);
    }
    expect(await pick([row('A Press', {}), row('B Flow', {'discipline': 'yoga', ...elsewhere})], leaves: {'discipline': 'mobility'}), 'B Flow', reason: 'yoga is mobility');
    expect(await pick([row('A Press', {'category': 'cardio'}), row('B Bike', {'category': 'cardio', 'discipline': 'cardio'})], leaves: {'category': 'cardio', 'discipline': 'cardio'}), 'A Press',
        reason: 'the category cardio is cardio too, so the box decides');

    expect(await pick([row('A Drill', {'discipline': 'yoga', 'core_levels': <String>[]}), row('B Press', {'core_levels': <String>[], ...elsewhere, ...otherMuscle})]), 'B Press',
        reason: 'a lift off the lists before a drill');

    expect(await pick([row('A Drill', {'discipline': 'mobility', ...elsewhere}), row('B Drill', {'discipline': 'mobility', 'core_levels': <String>[]})], leaves: {'discipline': 'mobility'}), 'B Drill',
        reason: 'a drill is not asked for the lists: the movement decides');

    // Level: a core list of an easier level counts; the level rises with the phases as the plan's does; no profile means a beginner.
    expect(await pick([row('A Press', {'core_levels': <String>[]}), row('B Press', {})], experience: 'advanced'), 'B Press');
    final hard = [row('A Hard Press', {'core_levels': ['intermediate']}), row('B Press', elsewhere)];
    expect(await pick(hard, experience: 'beginner', phase: 2), 'B Press');
    expect(await pick(hard, experience: 'beginner', phase: 3), 'A Hard Press');
    expect(await pick(hard), 'B Press');

    // Movement, then muscle, then no heavy lift for a lighter one, then the curated list.
    expect(await pick([row('A Press', elsewhere), row('B Press', otherMuscle)]), 'B Press');
    expect(await pick([row('A Press', {...elsewhere, ...otherMuscle}), row('B Press', elsewhere)]), 'B Press');
    expect(await pick([row('A Lift', {'cns_demand': 5}), row('B Press', {})]), 'B Press');
    expect(await pick([row('A Lift', {'cns_demand': 5}), row('B Press', {})], leaves: {'cns_demand': 5}), 'A Lift', reason: 'heavy for heavy');
    expect(await pick([row('A Press', {'cns_demand': 3}), row('B Press', {'cns_demand': 1})], leaves: {'cns_demand': 1}), 'A Press', reason: 'a little more is no matter');
    expect(await pick([row('Floor Press', {'cns_demand': 5}), row('Press', {})]), 'Press', reason: 'before the curated list');

    // The curated list is an order; compound for compound decides only after it.
    expect(await pick([row('Chest Squeeze Press', {}), row('Floor Press', {'exercise_type': ['isolation']})]), 'Floor Press');
    expect(await pick([row('A Press', {'exercise_type': ['isolation']}), row('B Press', {'logging_type': 'timed'})]), 'B Press');
    expect(await pick([row('A Press', {'logging_type': 'timed'}), row('B Press', {})]), 'B Press');
  });

  test('a planned exercise whose id the library no longer has is judged by the row of its name', () async {
    await library([
      {..._row('E500', 'quads', ['lower_back']), 'name': 'Front Squat', 'name_aliases': ['Squat (Front)']},
      _row('Leg Extension', 'quads'),
    ]);
    await HiveService.instance.workoutBox.put('schedule_$today', {
      'date': today,
      'type': 'workout',
      'status': 'planned',
      'exercises': [{'exercise_id': 'E001_old', 'exercise_name': 'Front Squat', 'category': 'legs'}],
    });
    expect([for (final s in (await plan('lower_back')).swaps) s.toName], ['Leg Extension']);
    for (final old in ['front squat', 'Squat (Front)']) {
      await day([old]);
      expect([for (final s in (await plan('lower_back')).swaps) (s.fromName, s.toName)], [(old, 'Leg Extension')], reason: 'in other letters, or the name it had before');
    }

    // A community copy of that name says nothing about safety.
    await day(['Front Squat']);
    await HiveService.instance.exerciseBox.put('E500', {..._row('E500', 'quads', ['lower_back']), 'name': 'Front Squat', 'source': 'community'});
    final p = await plan('lower_back');
    expect(p.swaps, isEmpty);
    expect(p.unplaced, isEmpty);
  });

  test('the shipped library: what a trainer would not hand out', () async {
    final rows = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
    await library(rows);
    final byName = {for (final r in rows) r['name'] as String: r};
    Future<Map<String, dynamic>?> given(String planned, String part, String equipment) async {
      await HiveService.instance.userBox.put('profile', <String, dynamic>{'equipment_access': equipment, 'fitness_experience': 'beginner'});
      final row = byName[planned]!;
      await HiveService.instance.workoutBox.put('schedule_$today', {
        'date': today,
        'type': 'workout',
        'status': 'planned',
        'exercises': [{'exercise_id': row['id'], 'exercise_name': planned, 'category': row['category']}],
      });
      return byName[(await plan(part)).swaps.singleOrNull?.toName];
    }

    for (final equipment in ['full_gym', 'bodyweight']) {
      for (final part in ['knee', 'ankle', 'hip']) {
        for (final planned in ['Running (Treadmill)', 'Burpee', 'Jump Rope']) {
          expect((await given(planned, part, equipment))?['name'], isNot('Mountain Climber'), reason: '$planned, $part, $equipment');
        }
      }
      for (final planned in ['Hip Circles', 'Jumping Jacks']) {
        expect((await given(planned, 'hip', equipment))?['discipline'], 'mobility', reason: '$planned: no jogging for a hip');
      }
    }
    for (final (planned, part) in [('Deadlift', 'elbow'), ('Lat Pulldown', 'elbow'), ('Kettlebell Swing', 'knee'), ('Barbell Bent Over Row', 'elbow')]) {
      final got = await given(planned, part, 'full_gym');
      expect(got == null || got['discipline'] == 'strength', isTrue, reason: '$planned, $part: ${got?['name']}');
    }
    for (final (planned, part, sub) in [
      ('Lat Pulldown', 'shoulder', 'Dumbbell Curl'), // a Deadlift before
      ('Machine Seated Leg Curl', 'ankle', 'Sliding Leg Curl'), // a Barbell Back Squat before
      ('Barbell Back Squat', 'lower_back', 'Goblet Squat'),
      ('Barbell Bench Press', 'elbow', 'Dumbbell Fly'),
    ]) {
      expect((await given(planned, part, 'full_gym'))?['name'], sub, reason: '$planned, $part');
    }
  });

  test('a tag counts however it is written', () {
    expect(InjuryVocab.isContraindicated({'injury_contraindications': ['Lower_Back']}, ['lower_back']), isTrue);
    expect(InjuryVocab.isContraindicated({'injury_contraindications': ['lower_back']}, ['LOWER_BACK']), isTrue);
    expect(InjuryVocab.isContraindicated({'injury_contraindications': 'knee'}, ['knee']), isFalse, reason: 'not a list');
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
      expect([for (final s in p.swaps) if (const {'olympic', 'calisthenics_skill', 'plyometric'}.contains(byId[s.toId]!['discipline'])) s.toName], isEmpty);
      final gone = {for (final s in p.swaps) s.fromName, for (final u in p.unplaced) u.exerciseName};
      expect([for (final r in planned) if (unsafe(r) && !gone.contains(r['name'])) '$part: ${r['name']}'], isEmpty, reason: 'stays in the plan unnamed');
    }
    expect(swapped, greaterThan(50), reason: 'the walk really swapped');
  });
}
