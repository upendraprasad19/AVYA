// OI-759 / OI-266: what type an exercise is has ONE answer,
// `WorkoutWriteService.loggingTypeOf`: the library's, else the type its owner
// gave an own exercise. A template's row asked the library by name in a box
// keyed by id, found nothing and guessed from the name: "Cable Crunch" holds
// "run", so Train asked it for minutes and km (wrong for 399 of the 872
// exercises). A log never asked the own exercise at all.
//
// Writers: `WorkoutRepository.createTemplate` (the coach's template),
// `TemplateService.assignTemplateToDate` (the day's row),
// `WorkoutWriteService.logExercise` (the log).
// Readers: the day's row in Train (`parseTimedDurationSecs` for a hold), the
// coach's doors (`knownLoggingTypeOf`).
//
// The real bundled library, real Hive, the real services.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_exercise_rules.dart' show kCustomExerciseDefaultType;
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart' show parseTimedDurationSecs;
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart' show plannedRepsText, plannedTypeAndReps;

import '../helpers/hive_test_setup.dart';

void main() {
  final library = (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await HiveService.instance.exerciseBox.putAll({for (final e in library) e['id'] as String: e});
  });
  tearDown(() async {
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  final day = nowWall();
  Future<void> own(String name, String type, {String key = 'custom_exercise_1', String? rowType = 'exercise'}) =>
      HiveService.instance.customBox.put(key, {'id': 'u-$key', 'name': name, 'logging_type': type, 'type': ?rowType});

  /// Puts a template with [exercises] on the day and returns the day's rows.
  Future<List<Map>> scheduled(List<Map<String, dynamic>> exercises, {String id = 'tmpl_1'}) async {
    if (exercises.isNotEmpty) {
      await HiveService.instance.workoutBox.put(id, {'name': 'T', 'type': 'workout_template', 'exercises': exercises});
    }
    final done = await TemplateService.instance.assignTemplateToDate(id, day);
    expect(done, isNot(isA<AssignTemplateRejected>()));
    final row = HiveService.instance.workoutBox.get('schedule_${istDateStr(day)}') as Map;
    return (row['exercises'] as List).cast<Map>();
  }

  Future<Map> logged(String name, ExerciseSet set, {String? hint, WriteSource source = WriteSource.activeWorkout}) async {
    final res = await WorkoutWriteService.instance
        .logExercise(date: day, exerciseName: name, sets: [set], source: source, loggingTypeHint: hint);
    expect(res.success, isTrue);
    return HiveService.instance.workoutBox.get(res.logKey) as Map;
  }

  test('minutes are rounded up; the type of an own exercise without one is a weight', () {
    expect(plannedTypeAndReps(type: 'cardio', reps: '', seconds: 70).reps, '2');
    expect(kCustomExerciseDefaultType, 'weight_reps');
  });

  test('a planned time says its unit, once', () {
    expect(plannedRepsText('timed', '45'), '45 sec');
    expect(plannedRepsText('cardio', '10'), '10 min');
    expect(plannedRepsText('cardio', '20-30'), '20-30 min');
    for (final (type, reps) in [
      ('timed', '30-60 sec'), ('cardio', '20-40 min'), ('timed', ''), ('weight_reps', '10'), ('distance', '40 meters'), (null, '45'),
    ]) {
      expect(plannedRepsText(type, reps), reps);
    }
  });

  group('a day\'s row from a template', () {
    test('every exercise of the library has the library\'s type, with none in the template', () async {
      final rows = await scheduled([
        for (final e in library) {'exercise_name': e['name'], 'sets': 3, 'reps': '10'},
      ]);
      expect(rows, hasLength(library.length));
      expect({for (final r in rows) r['exercise_name']: r['logging_type']}, {for (final e in library) e['name']: e['logging_type']});
    });

    test('the type of the exercise beats the one the cloud\'s copy of a template fills in', () async {
      await own('Zottman Walk', 'bodyweight_reps');
      final rows = await scheduled([
        {'exercise_name': 'plank ', 'logging_type': 'weight_reps'},
        {'exercise_name': 'Zottman Walk', 'logging_type': 'weight_reps'},
      ]);
      expect([for (final r in rows) r['logging_type']], ['timed', 'bodyweight_reps']);
    });

    test('a name nobody knows: what the row says, else a weight, never a guess', () async {
      final rows = await scheduled([
        {'exercise_name': 'Gone Row', 'logging_type': 'cardio'},
        {'exercise_name': 'Gone Run'},
        {'exercise_name': 'Gone Hold', 'logging_type': ''},
        {'exercise_name': 'Gone Plank', 'logging_type': 7},
      ]);
      expect([for (final r in rows) r['logging_type']], ['cardio', 'weight_reps', 'weight_reps', 'weight_reps']);
    });
  });

  test('no type is guessed from a name anywhere (presence: the sync\'s repair is private)', () {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      expect(f.readAsStringSync(), isNot(matches(RegExp(r"contains\('(run|row|plank|hold)'\)"))), reason: f.path);
    }
    expect(File('lib/core/services/sync/sync_community.dart').readAsStringSync(), contains("map['logging_type'] = kCustomExerciseDefaultType;"));
  });

  test('a template of the coach carries the types, and a time as the bare number every reader has', () async {
    await own('Zottman Run', 'weighted_bodyweight');
    await own('Desert Walk', 'cardio', key: 'custom_exercise_2');
    // An own exercise without a type: only the seconds tell.
    await HiveService.instance.customBox.put('custom_exercise_3', {'id': 'u3', 'name': 'Old Hold', 'type': 'exercise'});
    await HiveService.instance.customBox.put('custom_exercise_4', {'id': 'u4', 'name': 'Old Lift', 'type': 'exercise'});
    Map<String, dynamic> ex(String name, {int? secs}) =>
        {'exerciseId': name, 'exerciseName': name, 'sets': 3, 'reps': '10', 'durationSeconds': ?secs};
    final made = await WorkoutRepository.instance.createTemplate(name: 'Coach', days: [
      {
        'dayName': 'Day 1',
        'exercises': [
          ex('Cable Crunch'), ex('Push Up'), ex('Plank', secs: 45), ex('Running (Treadmill)', secs: 600),
          ex('Rowing Machine', secs: 90), ex('Farmers Carry', secs: 60), ex('Barbell Bench Press', secs: 40), ex('Zottman Run'), ex('Desert Walk'), ex('Old Hold', secs: 20), ex('Old Lift'), ex('Dead Bug'), ex('Cycling (Stationary)'),
        ],
      },
    ]);
    final stored = ((HiveService.instance.workoutBox.get(made.single.id) as Map)['exercises'] as List).cast<Map>();
    expect({
      for (final r in stored) r['exercise_name']: (r['logging_type'], r['reps'])
    }, {
      'Cable Crunch': ('weight_reps', '10'),
      'Push Up': ('bodyweight_reps', '10'),
      'Plank': ('timed', '45'),
      'Running (Treadmill)': ('cardio', '10'),
      'Rowing Machine': ('cardio', '2'),
      'Farmers Carry': ('distance', '10'),
      'Barbell Bench Press': ('weight_reps', '10'),
      'Zottman Run': ('weighted_bodyweight', '10'),
      'Desert Walk': ('cardio', '10'),
      'Old Hold': ('timed', '20'),
      'Old Lift': (null, '10'),
      // No seconds: what was planned stays.
      'Dead Bug': ('timed', '10'),
      'Cycling (Stationary)': ('cardio', '10'),
    });

    expect([for (final r in stored) if (r.containsKey('time_secs')) r], isEmpty, reason: 'nobody reads it');

    final rows = await scheduled(const [], id: made.single.id);
    expect([for (final r in rows) r['logging_type']], [for (final r in stored) r['logging_type'] ?? 'weight_reps']);
    final plank = rows.singleWhere((r) => r['exercise_name'] == 'Plank');
    expect(parseTimedDurationSecs(Map<String, dynamic>.from(plank)), 45, reason: 'Train shows the seconds the coach planned');
  });

  group('a log of an own exercise', () {
    test('has the type its owner gave it, whatever the set looks like or the coach says', () async {
      await own('Ring Dip Plus', 'weighted_bodyweight');
      expect((await logged(' ring dip plus', ExerciseSet(weightKg: 10, reps: 8)))['logging_type'], 'weighted_bodyweight');
      await own('Battle Ropes X', 'cardio');
      final row = await logged('Battle Ropes X', ExerciseSet(weightKg: 0, reps: 0, durationSec: 300));
      expect(row['logging_type'], 'cardio');
      expect(((row['sets'] as List).single as Map)['duration_sec'], 300);
      await own('Front Lever X', 'bodyweight_reps');
      final lever = await logged('Front Lever X', ExerciseSet(weightKg: 0, reps: 8, durationSec: 8), hint: 'cardio', source: WriteSource.aiCoach);
      expect(lever['logging_type'], 'bodyweight_reps');
      expect(lever['reps_completed'], 8, reason: 'a leaked duration does not turn reps into a hold');
    });

    test('in a session the boxes that were filled decide: a type changed since the day was planned clears nothing', () async {
      await own('Sled Hold', 'timed');
      final lift = await logged('Sled Hold', ExerciseSet(weightKg: 40, reps: 8), hint: 'weight_reps');
      expect((lift['logging_type'], lift['weight_kg'], lift['reps_completed']), ('weight_reps', 40, 8));
      await own('Hill Climb', 'weight_reps');
      final climb = await logged('Hill Climb', ExerciseSet(weightKg: 0, reps: 0, durationSec: 600, distanceKm: 2), hint: 'cardio');
      final set = (climb['sets'] as List).single as Map;
      expect((climb['logging_type'], set['duration_sec'], set['distance_km']), ('cardio', 600, 2));
      // A slot without a type says nothing.
      expect((await logged('Hill Climb Two', ExerciseSet(weightKg: 0, reps: 5), hint: ''))['logging_type'], 'bodyweight_reps');
      await own('Hill Climb Three', 'weighted_bodyweight');
      expect((await logged('Hill Climb Three', ExerciseSet(weightKg: 5, reps: 5), hint: ''))['logging_type'], 'weighted_bodyweight');
      // The library's word stands above the slot's.
      expect((await logged('Plank', ExerciseSet(weightKg: 0, reps: 0, durationSec: 30), hint: 'weight_reps'))['logging_type'], 'timed');
    });

    test('a set that stands from earlier that day keeps its numbers when the owner has changed the type', () async {
      await own('Rope Hold', 'weight_reps');
      await logged('Rope Hold', ExerciseSet(weightKg: 20, reps: 12));
      await own('Rope Hold', 'timed');
      final row = await logged('Rope Hold', ExerciseSet(weightKg: 0, reps: 0, durationSec: 30), source: WriteSource.aiCoach);
      expect(row['logging_type'], 'timed');
      expect([for (final s in (row['sets'] as List).cast<Map>()) (s['weight_kg'], s['reps'], s['duration_sec'])], [(20, 12, null), (0, 0, 30)]);
      // The library's word does re-shape a stored set, as before.
      await HiveService.instance.customBox.clear();
      final key = WorkoutWriteService.exlogKey(day, 'Plank');
      await HiveService.instance.workoutBox.put(key, {...row, 'exercise_name': 'Plank', 'logging_type': 'weight_reps'});
      final plank = await logged('Plank', ExerciseSet(weightKg: 0, reps: 0, durationSec: 45), source: WriteSource.aiCoach);
      expect((plank['sets'] as List).cast<Map>().first['weight_kg'], 0);
    });

    test('a stored row without a type, or of a name nobody knows, is cleaned as before', () async {
      final key = WorkoutWriteService.exlogKey(day, 'Rope Pull');
      Future<Map> second() async {
        await HiveService.instance.workoutBox.put(key, {
          'type': 'exercise_log', 'exercise_name': 'Rope Pull', 'date': istDateStr(day),
          'sets': [{'weight_kg': 0, 'reps': 9, 'duration_sec': 9}],
        });
        return logged('Rope Pull', ExerciseSet(weightKg: 0, reps: 7), source: WriteSource.aiCoach);
      }

      await own('Rope Pull', 'bodyweight_reps');
      final row = await second();
      expect(row['logging_type'], 'bodyweight_reps');
      expect([for (final s in (row['sets'] as List).cast<Map>()) (s['reps'], s['duration_sec'] ?? 0)], [(9, 0), (7, 0)]);
      await HiveService.instance.customBox.clear();
      await logged('Nobody Lift', ExerciseSet(weightKg: 20, reps: 5));
      final other = HiveService.instance.workoutBox.get(WorkoutWriteService.exlogKey(day, 'Nobody Lift')) as Map;
      expect((other['logging_type'], ((other['sets'] as List).single as Map)['weight_kg']), ('weight_reps', 20));
    });

    test('the library first; a row that is no own exercise, or has no type, does not count', () async {
      await own('Plank', 'weight_reps');
      expect(WorkoutWriteService.loggingTypeOf('Plank'), 'timed');
      await own('Oats', 'cardio', key: 'custom_food_1', rowType: 'food');
      expect(WorkoutWriteService.loggingTypeOf('Oats'), isNull);
      // As a restore from the cloud writes it: known by its key alone.
      await own('Cloud Row', 'cardio', key: 'custom_exercise_7', rowType: null);
      expect(WorkoutWriteService.loggingTypeOf('Cloud Row'), 'cardio');
      await own('Old Hold', '', key: 'custom_exercise_5');
      await own('Old Hold', 'timed', key: 'custom_exercise_6');
      expect(WorkoutWriteService.loggingTypeOf('old hold'), 'timed');
      expect(WorkoutWriteService.loggingTypeOf('Nobody'), isNull);
    });

    test('the coach\'s doors ask the same: the own type before the day\'s row', () async {
      expect((await logged('Side Lever', ExerciseSet(weightKg: 0, reps: 0, durationSec: 20)))['logging_type'], 'timed', reason: 'nobody knows it yet: the shape');
      expect(WorkoutWriteService.knownLoggingTypeOf('Side Lever', day), 'timed');
      await own('Side Lever', 'bodyweight_reps');
      expect(WorkoutWriteService.knownLoggingTypeOf('Side Lever', day), 'bodyweight_reps');
    });
  });
}
