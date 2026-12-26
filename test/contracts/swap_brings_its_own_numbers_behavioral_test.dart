// OI-762 (diagnose e41d80, plan docs/plans/swap-by-type.md): a swap kept the slot's sets and
// reps whatever the two exercises are measured in. A plank of 45 seconds became 45 push-ups,
// ten push-ups a hold of 10 seconds, four sets of a press four runs.
//
// Writers: SwapService.swapExerciseInDay (the coach's swap, the injury swaps) and
// SwapExerciseData.inSlotOf / ActiveWorkoutNotifier.swapExercise (a running workout).
// Readers: the schedule row in workoutBox; the session's ExerciseData.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/chat_logged_exercises.dart';

import '../helpers/hive_test_setup.dart';

const _date = '2099-01-06';

void main() {
  late Directory dir;
  final library = [
    for (final e in jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List)
      Map<String, dynamic>.from(e as Map),
  ];

  setUp(() async {
    dir = await setUpHiveForTests();
    SwapService.debugOnPlanPushForTests = () {};
    for (final e in library) {
      await HiveService.instance.exerciseBox.put(e['id'], e);
    }
  });

  tearDown(() async {
    SwapService.debugOnPlanPushForTests = null;
    await tearDownHiveForTests(dir);
  });

  Future<List<Object?>> swap(String from, String? type, Object? sets, String? reps, String to) async {
    await HiveService.instance.workoutBox.put('schedule_$_date', {
      'date': _date, 'type': 'workout', 'workout_name': 'D', 'status': 'planned',
      'exercises': [
        {'exercise_id': from, 'exercise_name': from, 'logging_type': ?type, 'sets': ?sets, 'reps': ?reps, 'rest_seconds': 60},
      ],
    });
    // ignore: deprecated_member_use
    await SwapService.instance.swapExerciseInDay(date: _date, fromExerciseId: from, toExerciseId: to);
    final row = ((HiveService.instance.workoutBox.get('schedule_$_date') as Map)['exercises'] as List).single as Map;
    return [row['logging_type'], row['sets'], row['reps']];
  }

  group('a planned day', () {
    test('another measure: the new exercise brings its own sets and reps', () async {
      expect(await swap('Plank', 'timed', 2, '45', 'Push Up'), ['bodyweight_reps', 4, '15-20']);
      final run = await swap('Barbell Bench Press', 'weight_reps', 4, '8-12', 'Running (Treadmill)');
      expect(run.sublist(0, 2), ['cardio', 1], reason: 'one run, not four');
      expect(run[2], contains('min'));
      expect(await swap('Push Up', 'bodyweight_reps', 5, '10', 'Farmers Carry'), ['distance', 4, '40 meters']);
      final hold = await swap('Push Up', 'bodyweight_reps', 5, '10', 'Plank');
      expect(hold[0], 'timed');
      expect(int.parse('${hold[2]}'), greaterThan(10), reason: 'seconds as a bare number');
    });

    test('the same measure keeps the slot: a plan is a plan', () async {
      expect(await swap('Barbell Bench Press', 'weight_reps', 5, '5', 'Push Up'), ['bodyweight_reps', 5, '5']);
      expect(await swap('Plank', 'timed', 4, '75', 'Side Plank'), ['timed', 4, '75']);
    });

    test('a row without a type goes by its exercise; without numbers by the new one', () async {
      expect(await swap('Plank', null, 2, '45', 'Push Up'), ['bodyweight_reps', 4, '15-20']);
      expect(await swap('Barbell Bench Press', null, 5, '5', 'Push Up'), ['bodyweight_reps', 5, '5']);
      expect(await swap('Barbell Bench Press', 'weight_reps', null, null, 'Push Up'), ['bodyweight_reps', 4, '15-20']);
    });
  });

  test('every exercise of the library has numbers of its own measure', () {
    for (final e in library) {
      final own = SwapService.ownPrescription(e, e['logging_type'] as String);
      expect(own.sets, inInclusiveRange(1, 6), reason: '${e['name']}');
      expect(own.restSeconds, greaterThan(0), reason: '${e['name']}');
      if (e['logging_type'] == 'timed') expect(int.parse(own.reps), inInclusiveRange(5, 1800), reason: '${e['name']}');
    }
  });

  test('an own exercise without numbers gets plain ones; its seconds count', () {
    String own(String type, [Map<String, Object?> row = const {}]) {
      final o = SwapService.ownPrescription(row, type);
      return '${o.sets} x ${o.reps}, ${o.restSeconds}';
    }

    expect(own('weight_reps'), '3 x 8-12, 60');
    expect(own('timed'), '3 x 30, 60');
    expect(own('cardio'), '1 x 20, 60');
    expect(own('distance'), '3 x 40 m, 60');
    expect(own('timed', {'default_duration_seconds': 90, 'default_sets': 2, 'default_rest_secs': 30}), '2 x 90, 30');
    expect(own('cardio', {'default_duration_seconds': 610}), '1 x 11, 60');
    expect(own('cardio', {'default_duration_secs': 600, 'default_reps': '  '}), '1 x 10, 60');
    expect(own('bodyweight_reps', {'default_reps': 12, 'default_sets': '4'}), '3 x 12, 60', reason: 'a text is no number of sets');
  });

  test('what counts the same', () {
    for (final (a, b, same) in [
      ('weight_reps', 'bodyweight_reps', true), ('weighted_bodyweight', null, true), ('timed', 'timed', true),
      ('timed', 'cardio', false), ('cardio', 'distance', false), ('timed', null, false), ('distance', 'weight_reps', false),
    ]) {
      expect(SwapService.sameMeasure(a, b), same, reason: '$a $b');
      expect(SwapService.sameMeasure(b, a), same, reason: '$b $a');
    }
  });

  group('a running workout', () {
    const press = ExerciseData(name: 'Barbell Bench Press', sets: '4', reps: '5', weight: '60kg', rest: '150s', loggingType: 'weight_reps');
    SwapExerciseData picked(String name) {
      final row = library.firstWhere((e) => e['name'] == name);
      return SwapExerciseData(name: name, detail: '', id: row['id'] as String, loggingType: row['logging_type'] as String, row: row);
    }

    List<String> numbers(ExerciseData e) => [e.sets, e.reps, e.weight, e.rest];

    test('the picked exercise in the slot', () {
      expect(numbers(picked('Push Up').inSlotOf(press)), ['4', '5', '60kg', '150s']);
      final plank = library.firstWhere((e) => e['name'] == 'Plank');
      final own = SwapService.ownPrescription(plank, 'timed');
      expect(numbers(picked('Plank').inSlotOf(press)), ['${own.sets}', own.reps, '0kg', '${own.restSeconds}s']);
    });

    test('a new exercise made from inside the swap', () {
      String reps(Map<String, dynamic> created) => repsOfCreated(created, inSlotOf: press);
      expect(reps({'logging_type': 'timed', 'default_duration_seconds': 75}), '75', reason: 'just typed into the form');
      expect(reps({'logging_type': 'weight_reps', 'default_reps': '6-8'}), '6-8');
      expect(reps({'logging_type': 'bodyweight_reps'}), '5', reason: 'the slot\'s');
      expect(reps({}), '5');
      expect(reps({'logging_type': 'distance'}), '40 m');
      expect(repsOfCreated({'logging_type': 'timed', 'default_duration_seconds': 75}, inSlotOf: const ExerciseData(name: 'Plank', reps: '30', loggingType: 'timed')), '75');
    });

    test('the screen builds both rows there (presence: its sheets are private)', () {
      final src = File('lib/features/train/screens/active_workout/swap_sheets.dart').readAsStringSync();
      expect(src, contains('              swapEx.inSlotOf(currentExercise),\n'));
      expect(src, contains('          reps: repsOfCreated(newExercise, inSlotOf: original),\n'));
    });

    test('a slot re-opened from the chat hands its planned count over only for the same measure', () {
      for (final (to, sets) in [('Push Up', '4'), ('Running (Treadmill)', '1')]) {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        final n = c.read(activeWorkoutProvider.notifier);
        n.state = ActiveWorkoutData(
          exercises: [press.copyWith(sets: '1')],
          loggedInChat: {chatLoggedKey(press.name): ChatLoggedExercise(loggedName: press.name, loggingType: 'weight_reps', coachCount: 3, plannedSets: 4, sets: const [])},
          reopenedExercises: {press.name},
        );
        expect(n.swapExercise(0, picked(to).inSlotOf(n.state.exercises.single)), SessionExerciseChange.applied);
        expect(n.state.exercises.single.sets, sets, reason: to);
      }
    });
  });
}
