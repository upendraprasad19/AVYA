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
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';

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

  Future<Map> swapped(String from, String type, String to, {int rest = 60, String? group}) async {
    await HiveService.instance.workoutBox.put('schedule_$_date', {
      'date': _date, 'type': 'workout', 'workout_name': 'D', 'status': 'planned',
      'exercises': [
        {'exercise_id': from, 'exercise_name': from, 'logging_type': type, 'sets': 3, 'reps': '30', 'rest_seconds': rest, 'superset_group': ?group},
      ],
    });
    // ignore: deprecated_member_use
    await SwapService.instance.swapExerciseInDay(date: _date, fromExerciseId: from, toExerciseId: to);
    return ((HiveService.instance.workoutBox.get('schedule_$_date') as Map)['exercises'] as List).single as Map;
  }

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
    test('another measure: the new exercise brings its own reps; the sets are the plan\'s', () async {
      expect(await swap('Plank', 'timed', 2, '45', 'Push Up'), ['bodyweight_reps', 2, '15-20'], reason: 'an easy week stays one');
      final run = await swap('Barbell Bench Press', 'weight_reps', 4, '8-12', 'Running (Treadmill)');
      expect(run.sublist(0, 2), ['cardio', 1], reason: 'one run, not four');
      expect(run[2], contains('min'));
      expect(await swap('Push Up', 'bodyweight_reps', 5, '10', 'Farmers Carry'), ['distance', 5, '40 meters']);
      final hold = await swap('Push Up', 'bodyweight_reps', 5, '10', 'Plank');
      expect(hold[0], 'timed');
      expect(hold[1], 5);
      expect(int.parse('${hold[2]}'), greaterThan(10), reason: 'seconds as a bare number');
      expect(await swap('Running (Treadmill)', 'cardio', 1, '20-40 min', 'Push Up'), ['bodyweight_reps', 4, '15-20'],
          reason: 'one run is no plan for push-ups');
    });

    test('a carry is no walk; a carry for a carry keeps the plan', () async {
      final walk = library.firstWhere((e) => e['logging_type'] == 'distance' && '${e['default_reps']}'.contains('km'));
      expect(await swap('Farmers Carry', 'distance', 4, '40 meters', walk['name'] as String),
          ['distance', 1, walk['default_reps']], reason: 'one walk of 2 km, not four');
      expect(await swap(walk['name'] as String, 'distance', 1, '2 km', 'Farmers Carry'), ['distance', 4, '40 meters']);
      expect(await swap('Farmers Carry', 'distance', 3, '40 meters', 'Yoke Walk'), ['distance', 3, '40 meters']);
      expect((await swapped('Farmers Carry', 'distance', 'Yoke Walk', rest: 7))['rest_seconds'], 7);
      expect(await swap(walk['name'] as String, 'distance', 1, '3 km', walk['name'] as String), ['distance', 1, '3 km']);
    });

    test('the row\'s own type speaks for its numbers, not what the exercise is now', () async {
      expect(await swap('Plank', 'weight_reps', 3, '12', 'Push Up'), ['bodyweight_reps', 3, '12']);
      expect(await swap('Push Up', 'timed', 3, '45', 'Barbell Bench Press'),
          ['weight_reps', 3, library.firstWhere((e) => e['name'] == 'Barbell Bench Press')['default_reps']]);
    });

    test('one set of a timed exercise planned as one: five minutes of jogging, not twenty', () async {
      for (final name in ['Spot Jogging', 'Dead Hang']) {
        final row = await swap('Barbell Bench Press', 'weight_reps', 4, '5', name);
        expect(row.sublist(0, 2), ['timed', 1], reason: name);
      }
      expect((await swap('Dead Hang', 'timed', 1, '30', 'Push Up'))[1], 4, reason: 'one hang is no plan for push-ups');
      expect((await swap('Plank', 'timed', 3, '45', 'Spot Jogging')).sublist(1), [1, '300']);
      expect((await swap('Jump Rope', 'timed', 3, '3 min rounds', 'Plank')).sublist(1), [3, '45']);
    });

    test('the same measure keeps the slot: a plan is a plan', () async {
      expect((await swap('Running (Treadmill)', 'cardio', 3, '10', 'Running (Treadmill)')), ['cardio', 3, '10'], reason: 'three runs of ten minutes');
      expect(await swap('Barbell Bench Press', 'weight_reps', 5, '5', 'Push Up'), ['bodyweight_reps', 5, '5']);
      expect(await swap('Plank', 'timed', 4, '75', 'Side Plank'), ['timed', 4, '75']);
    });

    test('a row without a type goes by its exercise; without numbers by the new one', () async {
      expect(await swap('Plank', null, 2, '45', 'Push Up'), ['bodyweight_reps', 2, '15-20']);
      expect(await swap('Barbell Bench Press', null, 5, '5', 'Push Up'), ['bodyweight_reps', 5, '5']);
      expect(await swap('Barbell Bench Press', 'weight_reps', null, null, 'Push Up'), ['bodyweight_reps', 4, '15-20']);
    });

    test('the rest too: a carry after a run has one', () async {
      Object? restOf(String name) => library.firstWhere((e) => e['name'] == name)['default_rest_secs'];
      expect(restOf('Farmers Carry'), greaterThan(60));
      for (final (from, type, to) in [
        ('Running (Treadmill)', 'cardio', 'Farmers Carry'), ('Running (Treadmill)', 'cardio', 'Plank'),
        ('Plank', 'timed', 'Farmers Carry'), ('Farmers Carry', 'distance', 'Plank'), ('Plank', 'timed', 'Jump Rope'),
      ]) {
        expect((await swapped(from, type, to, rest: 7))['rest_seconds'], restOf(to), reason: '$from to $to');
      }
      expect((await swapped('Plank', 'timed', 'Side Plank', rest: 7))['rest_seconds'], 7, reason: 'a hold for a hold');
    });

    test('a superset stays one; rounds in minutes keep their minutes', () async {
      expect((await swapped('Plank', 'timed', 'Push Up', group: 'A'))['superset_group'], 'A');
      final rope = await swapped('Push Up', 'bodyweight_reps', 'Jump Rope');
      expect(rope['reps'], '3 min rounds');
      expect(parseTimedDurationSecs(Map<String, dynamic>.from(rope)), 180);
      expect(SessionBudget.longEffortWorkSeconds(loggingType: 'timed', reps: rope['reps'] as String), 180);
    });
  });

  test('every exercise of the library has numbers of its own measure', () {
    for (final e in library) {
      final own = SwapService.ownPrescription(e, e['logging_type'] as String, slotType: null, slotSets: null, slotReps: null);
      expect(own.sets, inInclusiveRange(1, 6), reason: '${e['name']}');
      expect(own.restSeconds, e['default_rest_secs'], reason: '${e['name']}: a rest of 0 is one');
      if (e['logging_type'] == 'timed') expect(int.parse(own.reps), inInclusiveRange(5, 1800), reason: '${e['name']}');
    }
  });

  test('an own exercise without numbers gets plain ones; its seconds count', () {
    String own(String type, [Map<String, Object?> row = const {}, String? slotType, Object? slotSets, Object? slotReps]) {
      final o = SwapService.ownPrescription(row, type, slotType: slotType, slotSets: slotSets, slotReps: slotReps);
      return '${o.sets} x ${o.reps}, ${o.restSeconds}';
    }

    expect(own('weight_reps'), '3 x 8-12, 60');
    expect(own('timed'), '3 x 30, 60');
    expect(own('cardio'), '1 x 20 min, 60');
    expect(own('distance'), '3 x 40 m, 60');
    expect(own('timed', {'default_duration_seconds': 90, 'default_sets': 2, 'default_rest_secs': 30}), '2 x 90, 30');
    expect(own('cardio', {'default_duration_seconds': 610}), '1 x 11 min, 60');
    expect(own('cardio', {'default_duration_secs': 600, 'default_reps': '  '}), '1 x 10 min, 60');
    expect(own('bodyweight_reps', {'default_reps': 12, 'default_sets': '4'}), '3 x 12, 60', reason: 'a text is no number of sets');
    // The slot's sets, but for a run on either side.
    expect(own('cardio', {'default_sets': 3}, 'weight_reps', 4), '1 x 20 min, 60', reason: 'the form writes 3 for a run too');
    expect(own('weight_reps', {'default_sets': 4}, 'timed', '2'), '2 x 8-12, 60');
    expect(own('weight_reps', {'default_sets': 4}, 'cardio', 1), '4 x 8-12, 60');
    expect(own('weight_reps', {'default_sets': 4}, 'timed', 0), '4 x 8-12, 60');
    expect(own('timed', {'default_rest_secs': 0}, 'weight_reps', 3), '3 x 30, 0');
    // A distance is a run in km only, however it is written.
    for (final km in ['5km', '5 KM', '1.5 km']) {
      expect(own('distance', {'default_reps': km}, 'weight_reps', 4), '1 x $km, 60');
      expect(own('weight_reps', {'default_sets': 4}, 'distance', 1, km), '4 x 8-12, 60');
    }
    expect(own('weight_reps', {'default_sets': 4}, 'distance', 1, '40 m'), '1 x 8-12, 60', reason: 'the plan asked for one carry');
    // One set and no rest is the library's word for "once"; one set with a rest is not.
    expect(own('timed', {'default_sets': 1, 'default_rest_secs': 0}, 'weight_reps', 4), '1 x 30, 0');
    expect(own('timed', {'default_sets': 1, 'default_rest_secs': 30}, 'weight_reps', 4), '4 x 30, 30');
    expect(own('timed', {'default_sets': 2, 'default_rest_secs': 0}, 'weight_reps', 4), '4 x 30, 0');
    expect(own('bodyweight_reps', {'default_sets': 1, 'default_rest_secs': 0}, 'timed', 4), '4 x 8-12, 0');
  });

  test('what counts the same', () {
    for (final (a, aReps, b, bReps, same) in [
      ('weight_reps', '5', 'bodyweight_reps', '15-20', true), ('weighted_bodyweight', '8', null, null, true),
      ('timed', '45', 'timed', '30-60 sec', true), ('timed', '45', 'cardio', '20 min', false),
      ('cardio', '20 min', 'cardio', '45', true), ('cardio', '20 min', 'distance', '2 km', false),
      ('timed', '45', null, '8', false), ('distance', '40 m', 'weight_reps', '8', false),
      ('distance', '40 meters', 'distance', '20-30 m', true), ('distance', '2 km', 'distance', '5km', true),
      ('distance', '40 meters', 'distance', '2 km', false),
      // Rounds of minutes are no plank, as a text or as Train's seconds.
      ('timed', '3 min rounds', 'timed', '30', false), ('timed', '180', 'timed', '45', false),
      ('timed', '120', 'timed', '30', true), ('timed', '180', 'timed', '300s', true),
    ]) {
      expect(SwapService.sameMeasure(a, aReps, b, bReps), same, reason: '$a $aReps, $b $bReps');
      expect(SwapService.sameMeasure(b, bReps, a, aReps), same, reason: '$b $bReps, $a $aReps');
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
      final own = SwapService.ownPrescription(plank, 'timed', slotType: null, slotSets: null, slotReps: null);
      expect(numbers(picked('Plank').inSlotOf(press)), ['4', own.reps, '0kg', '${own.restSeconds}s']);
      expect(picked('Running (Treadmill)').inSlotOf(press).sets, '1');
      const rope = ExerciseData(name: 'Jump Rope', sets: '3', reps: '180', rest: '60s', loggingType: 'timed');
      expect(picked('Plank').inSlotOf(rope).reps, own.reps, reason: 'no plank of three minutes');
      const carry = ExerciseData(name: 'Farmers Carry', sets: '4', reps: '30 meters', weight: '24kg', rest: '120s', loggingType: 'distance');
      expect(numbers(picked('Yoke Walk').inSlotOf(carry)), ['4', '30 meters', '24kg', '120s']);
      const run = ExerciseData(name: 'Run', sets: '1', reps: '20 min', rest: '0s', loggingType: 'cardio');
      expect(numbers(picked('Push Up').inSlotOf(run)), ['4', '15-20', '0kg', '60s']);
      final untyped = SwapExerciseData(name: 'X', detail: '', row: const {'default_reps': '6-8'}).inSlotOf(run);
      expect([untyped.sets, untyped.reps, untyped.loggingType], ['3', '6-8', ''], reason: 'a row without a type is a weight row');
    });

    test('a new exercise made from inside the swap', () {
      List<String> made(Map<String, dynamic> created, [ExerciseData slot = press]) =>
          numbers(createdInSlotOf({'name': 'Mine', 'default_sets': 3, ...created}, slot));
      const hold = ExerciseData(name: 'Plank', sets: '2', reps: '30', rest: '45s', loggingType: 'timed');
      expect(made({'logging_type': 'timed', 'default_duration_seconds': 75}), ['3', '75', '0kg', '60s'], reason: 'just typed into the form');
      expect(made({'logging_type': 'timed', 'default_duration_seconds': 75}, hold), ['3', '75', '0kg', '45s']);
      expect(made({'logging_type': 'weight_reps', 'default_reps': '6-8'}), ['3', '6-8', '60kg', '150s']);
      expect(made({'logging_type': 'bodyweight_reps'}), ['3', '5', '60kg', '150s'], reason: 'the slot\'s reps');
      expect(made({'default_sets': null}), ['4', '5', '60kg', '150s']);
      expect(made({'logging_type': 'distance'}), ['3', '40 m', '0kg', '60s']);
      expect(made({'logging_type': 'cardio'}), ['1', '20 min', '0kg', '60s']);
      expect(made({'default_rest_secs': 30}), ['3', '5', '60kg', '30s']);
      const run = ExerciseData(name: 'Run', sets: '1', reps: '20 min', rest: '0s', loggingType: 'cardio');
      expect(made({'default_sets': null}, run), ['3', '8-12', '0kg', '60s'], reason: 'not the one of a run');
      final own = createdInSlotOf({'name': 'Mine', 'id': 'O9', 'category': 'core', 'logging_type': 'timed', 'equipment_needed': ['Mat']}, press);
      expect([own.name, own.exerciseId, own.category, own.loggingType, own.equipmentNeeded], ['Mine', 'O9', 'core', 'timed', ['Mat']]);
    });

    test('the screen builds both rows there, and its UNDO puts the old one back (presence: its sheets are private)', () {
      final src = File('lib/features/train/screens/active_workout/swap_sheets.dart').readAsStringSync();
      expect(src, contains('              swapEx.inSlotOf(currentExercise),\n'));
      expect(src, contains('        final replacement = createdInSlotOf(newExercise, original);\n'));
      expect(src, contains('.swapExercise(slot, original);'));
    });

    test('a slot re-opened from the chat hands its planned count over, but not to a run', () {
      for (final (to, sets) in [('Push Up', '4'), ('Plank', '4'), ('Running (Treadmill)', '1'), ('Walking on Incline Treadmill (Distance)', '1')]) {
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

    test('a re-opened walk hands a press no one set', () {
      const walk = ExerciseData(name: 'Walk', sets: '1', reps: '2 km', rest: '0s', loggingType: 'distance');
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(activeWorkoutProvider.notifier);
      n.state = ActiveWorkoutData(
        exercises: [walk],
        loggedInChat: {chatLoggedKey('Walk'): ChatLoggedExercise(loggedName: 'Walk', loggingType: 'distance', coachCount: 1, plannedSets: 1, sets: const [])},
        reopenedExercises: {'Walk'},
      );
      n.swapExercise(0, picked('Push Up').inSlotOf(walk));
      expect(n.state.exercises.single.sets, '4');
    });
  });
}
