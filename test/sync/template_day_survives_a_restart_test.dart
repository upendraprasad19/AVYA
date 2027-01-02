// OI-771 (diagnose 6d2f94): the restore of every start replaced a template day's
// exercises by the cloud's copy of the template, which holds four things of an
// exercise: name, sets, reps, type. The rest fell from the library's 90 seconds
// to the default 60, a swap made on that day was undone, a superset was gone.
// The REAL restore over real boxes; the cloud's rows are handed in.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/delayed_push.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/template_exercise_rows.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_identity.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';

import '../helpers/hive_test_setup.dart';

const _cloudId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
const _date = '2032-07-10';
final _key = templateKeyFor(_cloudId);

/// A row of `template_exercises` as the cloud has it (no rest, no id).
Map<String, dynamic> _cloudExercise(String name, int order, {int sets = 4, String reps = '8-12', String type = 'weight_reps'}) => {
      'template_id': _cloudId,
      'exercise_name': name,
      'order_index': order,
      'prescribed_sets': sets,
      'prescribed_reps': reps,
      'logging_type': type,
    };

Map<String, dynamic> _template(List<Map<String, dynamic>> exercises, {String name = 'Saturday quick'}) => {
      'id': _cloudId,
      'name': name,
      'workout_type': 'strength',
      'created_at': '2032-07-01T00:00:00Z',
      'last_used_at': null,
      'deleted_at': null,
      'template_exercises': exercises,
    };

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    await HiveService.instance.exerciseBox.putAll({
      'E1': {'id': 'E1', 'name': 'Dumbbell Bench Press', 'category': 'push', 'exercise_type': ['compound'], 'equipment_needed': ['dumbbells'], 'default_rest_secs': 90, 'logging_type': 'weight_reps'},
      'E2': {'id': 'E2', 'name': 'Lateral Raise', 'category': 'push', 'exercise_type': ['isolation'], 'default_rest_secs': 45, 'logging_type': 'weight_reps'},
    });
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  Map day() => HiveService.instance.workoutBox.get('schedule_$_date') as Map;
  List<Map> exercisesOf(Map row) => (row['exercises'] as List).cast<Map>();

  /// One start of the app: the templates, then the days.
  Future<void> start(List<Map<String, dynamic>> exercises, {String name = 'Saturday quick'}) async {
    await SyncService.instance.restoreWorkoutTemplatesForTest(kTestUserId, preFetched: [_template([for (final e in exercises) {...e}], name: name)]);
    await SyncService.instance.restoreScheduledWorkoutsForTest(kTestUserId, preFetched: [
      {'scheduled_date': _date, 'status': 'planned', 'completed_at': null, 'week_number': 1, 'day_of_week': 5, 'template_id': _cloudId, 'template': _template([for (final e in exercises) {...e}], name: name)},
    ]);
  }

  Future<void> plannedHere(List<Map<String, dynamic>> exercises) => HiveService.instance.workoutBox.put('schedule_$_date', {
        'date': _date,
        'type': 'custom_template',
        'template_id': _key,
        'workout_name': 'Saturday quick',
        'status': 'planned',
        'exercises': exercises,
      });

  Map<String, dynamic> bench({int rest = 90}) => {'exercise_name': 'Dumbbell Bench Press', 'sets': 4, 'reps': '8-12', 'rest_seconds': rest, 'logging_type': 'weight_reps', 'category': 'push'};

  group('the review\'s cases', () {
    final box = HiveService.instance;

    test('type and equipment come back too, for the warm-up and the minutes', () async {
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      final e = exercisesOf(day()).single;
      expect([e['exercise_type'], e['equipment_needed']], [['compound'], ['dumbbells']]);
    });

    test('another rep range on another phone reaches the day', () async {
      await plannedHere([bench()]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0, reps: '5')]);
      expect(exercisesOf(day()).single['reps'], '5');
    });

    test('a name written another way is the same exercise', () async {
      await plannedHere([bench(rest: 120)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      await start([_cloudExercise(' dumbbell bench press', 0, sets: 5)]);
      expect((exercisesOf(day()).single['sets'], exercisesOf(day()).single['rest_seconds']), (5, 120));
    });

    test('a day whose list is empty takes the template', () async {
      await plannedHere([]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      expect(exercisesOf(day()).single['rest_seconds'], 90);
    });

    test('a template that another phone is just sending has no exercises yet: nothing is emptied', () async {
      await plannedHere([bench(rest: 120)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      final mark = day()['template_mark'];
      await start([]);
      expect(exercisesOf(day()).single['rest_seconds'], 120);
      expect(day()['template_mark'], mark);
      expect(exercisesOf(box.workoutBox.get(_key) as Map).single['exercise_name'], 'Dumbbell Bench Press');
      await start([_cloudExercise('Dumbbell Bench Press', 0, sets: 5)]);
      expect(exercisesOf(day()).single['sets'], 5);
    });

    test('another way of logging on another phone reaches the day', () async {
      await plannedHere([bench()]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0, type: 'timed')]);
      expect(exercisesOf(day()).single['logging_type'], 'timed');
    });

    test('a day that still names the template by the cloud\'s own id keeps its rest', () async {
      await plannedHere([bench(rest: 120)]);
      await box.workoutBox.put('schedule_$_date', {...day(), 'template_id': _cloudId});
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      expect(exercisesOf(day()).single['rest_seconds'], 120);
    });

    test('a row that has its rest still gets what else it lacks', () async {
      await plannedHere([{...bench(rest: 120), 'category': null}]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      final e = exercisesOf(day()).single;
      expect([e['rest_seconds'], e['category'], e['equipment_needed']], [120, 'push', ['dumbbells']]);
    });

    test('the push names a swapped-in exercise by what the day shows', () {
      expect(templateExerciseToCloud({'exercise_name': 'Cable Fly', 'name': 'Lateral Raise'})['exercise_name'], 'Cable Fly');
    });

    test('a template deleted elsewhere is taken off after the last row, so a change beside it lands in the same start', () async {
      const goneId = 'ffffffff-bbbb-cccc-dddd-eeeeeeeeeeee';
      final gone = DateTime.now().add(const Duration(days: 1));
      final goneDate = formatDateKey(gone);
      await plannedHere([bench(rest: 120)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      Future<void> planGone() => box.workoutBox.put('schedule_$goneDate', {
            'date': goneDate, 'type': 'custom_template', 'template_id': templateKeyFor(goneId), 'workout_name': 'Gone', 'status': 'planned', 'exercises': [bench()],
            'phase': 2, 'week': 3, 'week_character': 'hold', 'is_hold': true, 'hold_ordinal': 1,
          });
      await planGone();
      Map<String, dynamic> planned(String date, String id, Map<String, dynamic> template) =>
          {'scheduled_date': date, 'status': 'planned', 'completed_at': null, 'week_number': 1, 'day_of_week': 5, 'template_id': id, 'template': template};
      final tombstone = {..._template([]), 'id': goneId, 'deleted_at': '2032-07-05T00:00:00Z'};
      // As in the app: a write counts as not sent until its push is done.
      SyncService.pausedForSimulation = false;
      final before = UnsentPushes.lastWriteOf(UnsentKind.workout);
      await SyncService.instance.restoreScheduledWorkoutsForTest(kTestUserId, preFetched: [
        planned(goneDate, goneId, tombstone),
        planned(_date, _cloudId, _template([_cloudExercise('Dumbbell Bench Press', 0, sets: 5)])),
      ]);
      final off = box.workoutBox.get('schedule_$goneDate') as Map;
      expect([off['type'], off['phase'], off['week'], off['week_character'], off['is_hold'], off['hold_ordinal']], ['rest', 2, 3, 'hold', true, 1]);
      expect(exercisesOf(day()).single['sets'], 5);
      expect(UnsentPushes.lastWriteOf(UnsentKind.workout), isNot(before), reason: 'the rest day is still to be sent');

      // The same in the restore of the templates.
      await UnsentPushes.confirm(UnsentKind.workout, UnsentPushes.lastWriteOf(UnsentKind.workout));
      await planGone();
      await SyncService.instance.restoreWorkoutTemplatesForTest(kTestUserId, preFetched: [
        tombstone,
        _template([_cloudExercise('Dumbbell Bench Press', 0, sets: 6)]),
      ]);
      expect((box.workoutBox.get('schedule_$goneDate') as Map)['type'], 'rest');
      expect(exercisesOf(box.workoutBox.get(_key) as Map).single['sets'], 6);
    });

    test('two rows of one name: the first one is what the phone holds', () async {
      await plannedHere([bench(rest: 120), bench(rest: 30)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0)]);
      await start([_cloudExercise('Dumbbell Bench Press', 0, sets: 5)]);
      expect(exercisesOf(day()).single['rest_seconds'], 120);
    });

    test('the own exercise goes before the library\'s, that before one of the community', () async {
      await box.exerciseBox.put('C1', {'id': 'C1', 'name': 'Shared Row', 'source': 'community', 'default_rest_secs': 20});
      await box.exerciseBox.put('L1', {'id': 'L1', 'name': 'Shared Row', 'default_rest_secs': 100});
      expect(ExerciseLookup().named('shared row')!['default_rest_secs'], 100);
      await box.customBox.put('custom_exercise_1', {'type': 'exercise', 'name': 'Shared Row', 'default_rest_secs': 75});
      await box.customBox.put('custom_exercise_2', {'type': 'exercise', 'default_rest_secs': 5});
      expect(ExerciseLookup().named('shared row')!['default_rest_secs'], 75);
      expect(ExerciseLookup().named(' '), isNull, reason: 'an own exercise without a name is nobody\'s');
      expect(ExerciseLookup().named('Dumbbell Bench Press')!['default_rest_secs'], 90);
    });

    test('an exercise is looked for once in a start, however many days have it', () async {
      final searched = <String>[];
      debugOnSearchForTests = searched.add;
      addTearDown(() => debugOnSearchForTests = null);
      await box.customBox.put('custom_exercise_1', {'type': 'exercise', 'name': 'My Own Press'});
      await SyncService.instance.restoreScheduledWorkoutsForTest(kTestUserId, preFetched: [
        for (var d = 10; d < 20; d++)
          {'scheduled_date': '2032-07-$d', 'status': 'planned', 'completed_at': null, 'week_number': 1, 'day_of_week': 5, 'template_id': _cloudId, 'template': _template([_cloudExercise('My Own Press', 0)])},
      ]);
      expect(searched, ['my own press']);
    });

    /// A template of this phone, put on the day as the Builder, Train and the coach do.
    Future<void> assigned(List<Map<String, dynamic>> exercises) async {
      await box.workoutBox.put(_key, {'id': _key, 'type': 'template', 'name': 'Saturday quick', 'exercises': exercises});
      expect(await TemplateService.instance.assignTemplateToDate(_key, DateTime(2032, 7, 10)), isA<AssignTemplateOk>());
    }

    /// What the cloud holds once [exercises] were sent.
    List<Map<String, dynamic>> sent(List<Map<String, dynamic>> exercises) => [
          for (var i = 0; i < exercises.length; i++)
            {'prescribed_sets': null, 'prescribed_reps': null, 'template_id': _cloudId, 'order_index': i, ...templateExerciseToCloud(exercises[i])},
        ];

    // As the Builder keeps them: a library row, whole; one with sets and reps; an own exercise.
    final builder = <Map<String, dynamic>>[
      {'id': 'E1', 'name': 'Dumbbell Bench Press', 'default_sets': 4, 'default_reps': '8-12', 'default_rest_secs': 90, 'logging_type': 'weight_reps'},
      {'exercise_id': 'E2', 'exercise_name': 'Lateral Raise', 'sets': 3, 'reps': 15},
      {'name': 'My Own Press', 'logging_type': 'bodyweight_reps'},
    ];

    test('a day planned here a moment ago takes the change another phone made before the next start', () async {
      await assigned(builder);
      final changed = sent(builder);
      changed[1]['prescribed_sets'] = 6;
      await start(changed);
      expect([for (final e in exercisesOf(day())) e['sets']], [4, 6, 3]);
    });

    test('and keeps its own swap when nobody changed the template', () async {
      await assigned(builder);
      final mine = [for (final e in exercisesOf(day())) {...e}];
      mine[1] = {...mine[1], 'exercise_name': 'Cable Fly', 'swapped_from': 'Lateral Raise'};
      await box.workoutBox.put('schedule_$_date', {...day(), 'exercises': mine});
      await start(sent(builder));
      expect(exercisesOf(day())[1]['exercise_name'], 'Cable Fly');
    });

    test('a name written another way in the cloud is no change: the day keeps its swap', () async {
      await assigned(builder);
      final mine = [for (final e in exercisesOf(day())) {...e}];
      mine[1] = {...mine[1], 'exercise_name': 'Cable Fly', 'swapped_from': 'Lateral Raise'};
      await box.workoutBox.put('schedule_$_date', {...day(), 'exercises': mine});
      final cloud = sent(builder);
      cloud[1]['exercise_name'] = ' LATERAL raise';
      await start(cloud);
      expect(exercisesOf(day())[1]['exercise_name'], 'Cable Fly');
    });

    test('a day taken off the calendar is a rest day, which the cloud hears of; the template does not come back', () async {
      await assigned(builder);
      expect(await TemplateService.instance.unscheduleTemplateFromDate(DateTime(2032, 7, 10)), isTrue);
      expect([day()['type'], day()['status'], day()['template_id'], day()['exercises']], ['rest', 'rest', null, isEmpty]);
      expect(day()['day_of_week'], 5, reason: '10 July 2032 is a Saturday, and Monday is 0');
      // What the push then wrote, read at the next start.
      await SyncService.instance.restoreScheduledWorkoutsForTest(kTestUserId, preFetched: [
        {'scheduled_date': _date, 'status': 'rest', 'completed_at': null, 'week_number': 1, 'day_of_week': 5, 'template_id': null, 'template': null},
      ]);
      expect((day()['type'], day()['template_id']), ('rest', null));
    });
  });

  test('a phone without the day: what the cloud does not hold comes from the library', () async {
    await start([_cloudExercise('Dumbbell Bench Press', 0), _cloudExercise('Lateral Raise', 1), _cloudExercise('My Own Press', 2)]);
    expect([for (final e in exercisesOf(day())) (e['exercise_name'], e['sets'], e['reps'], e['rest_seconds'], e['category'])], [
      ('Dumbbell Bench Press', 4, '8-12', 90, 'push'),
      ('Lateral Raise', 4, '8-12', 45, 'push'),
      ('My Own Press', 4, '8-12', null, null),
    ]);
    final template = HiveService.instance.workoutBox.get(_key) as Map;
    expect([for (final e in exercisesOf(template)) e['rest_seconds']], [90, 45, null]);
  });

  test('a day that stands on the phone keeps its rest, its swap and its superset through every start', () async {
    await plannedHere([
      {...bench(rest: 120), 'superset_group': 1},
      {'exercise_id': 'E2', 'exercise_name': 'Lateral Raise', 'sets': 3, 'reps': '12', 'rest_seconds': 45, 'logging_type': 'weight_reps', 'swapped_from': 'Cable Fly', 'swapped_via': 'ai_coach', 'superset_group': 1},
    ]);
    final before = [for (final e in exercisesOf(day())) {...e}];
    for (var i = 0; i < 2; i++) {
      await start([_cloudExercise('Dumbbell Bench Press', 0), _cloudExercise('Cable Fly', 1)]);
      final after = exercisesOf(day());
      expect([for (var n = 0; n < after.length; n++) {for (final k in before[n].keys) k: after[n][k]}], before, reason: 'start ${i + 1}');
    }
  });

  test('a rest that was lost before comes back at the next start', () async {
    await plannedHere([{...bench(), 'rest_seconds': null, 'category': null}]);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    expect((exercisesOf(day()).single['rest_seconds'], exercisesOf(day()).single['category']), (90, 'push'));
  });

  test('an own exercise brings its own rest', () async {
    await HiveService.instance.customBox.put('custom_exercise_1', {'type': 'exercise', 'name': 'My Own Press', 'default_rest_secs': 75});
    await start([_cloudExercise('My Own Press', 0)]);
    expect(exercisesOf(day()).single['rest_seconds'], 75);
  });

  test('a template changed on another phone reaches the day; what is the same keeps its rest', () async {
    await plannedHere([bench(rest: 120)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0, sets: 5), _cloudExercise('Lateral Raise', 1)], name: 'Saturday long');
    expect([for (final e in exercisesOf(day())) (e['exercise_name'], e['sets'], e['rest_seconds'])], [('Dumbbell Bench Press', 5, 120), ('Lateral Raise', 4, 45)]);
    expect(day()['workout_name'], 'Saturday long');
    final template = HiveService.instance.workoutBox.get(_key) as Map;
    expect((template['name'], template['exercise_count'], exercisesOf(template).length), ('Saturday long', 2, 2));
  });

  test('more sets on another phone reach the day', () async {
    await plannedHere([bench(rest: 120)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0, sets: 5)]);
    expect((exercisesOf(day()).single['sets'], exercisesOf(day()).single['rest_seconds']), (5, 120));
  });

  test('a day that is done stays as it was done', () async {
    await plannedHere([bench(rest: 120)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    await HiveService.instance.workoutBox.put('schedule_$_date', {...day(), 'status': 'completed', 'completed_at': '2032-07-10T06:00:00Z'});
    await start([_cloudExercise('Lateral Raise', 0)]);
    expect([for (final e in exercisesOf(day())) e['exercise_name']], ['Dumbbell Bench Press']);
  });

  test('a change that is not sent yet stays, and is not marked as the cloud\'s', () async {
    await plannedHere([bench(rest: 120)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    final marked = day()['template_mark'];
    await plannedHere([{...bench(), 'sets': 6}]);
    UnsentPushes.note(UnsentKind.workout);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    expect((exercisesOf(day()).single['sets'], day()['template_mark']), (6, null));
    // A day with a mark: the template changed on both phones, the change here is not sent.
    await HiveService.instance.workoutBox.put('schedule_$_date', {...day(), 'template_mark': marked});
    await start([_cloudExercise('Dumbbell Bench Press', 0, sets: 5)]);
    expect(exercisesOf(day()).single['sets'], 6);
    expect(marked, isNotNull);
  });

  test('a change sent while the reload was on its way stays', () async {
    await plannedHere([bench(rest: 120)]);
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    // The reload read the cloud at this point; the change came and went after.
    final mark = UnsentPushes.fetchMark();
    await HiveService.instance.workoutBox.put('schedule_$_date', {...day(), 'exercises': [{...bench(), 'sets': 6}]});
    UnsentPushes.note(UnsentKind.workout);
    await UnsentPushes.confirm(UnsentKind.workout, UnsentPushes.lastWriteOf(UnsentKind.workout));
    await SyncService.instance.restoreScheduledWorkoutsForTest(kTestUserId, mark: mark, preFetched: [
      {'scheduled_date': _date, 'status': 'planned', 'completed_at': null, 'week_number': 1, 'day_of_week': 5, 'template_id': _cloudId, 'template': _template([_cloudExercise('Dumbbell Bench Press', 0, sets: 5)])},
    ]);
    expect(exercisesOf(day()).single['sets'], 6);
  });

  test('a day that held another workout takes the template', () async {
    await HiveService.instance.workoutBox.put('schedule_$_date', {
      'date': _date,
      'type': 'workout',
      'workout_name': 'Full Body A',
      'status': 'planned',
      'exercises': [bench(rest: 120)],
    });
    await start([_cloudExercise('Lateral Raise', 0)]);
    expect([for (final e in exercisesOf(day())) e['exercise_name']], ['Lateral Raise']);
  });

  test('the template keeps its days of the week', () async {
    await HiveService.instance.workoutBox.put(_key, {
      'id': _key,
      'type': 'template',
      'name': 'Saturday quick',
      'exercises': [bench(rest: 120)],
      'assigned_days': [6],
    });
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    final template = HiveService.instance.workoutBox.get(_key) as Map;
    expect(template['assigned_days'], [6]);
    expect(exercisesOf(template).single['rest_seconds'], 120);
  });

  test('switched off: the cloud\'s four fields, as before', () async {
    await HiveService.instance.configBox.put('disable_template_keeps_held', true);
    await plannedHere([{...bench(rest: 120), 'superset_group': 1}]);
    await HiveService.instance.workoutBox.put(_key, {'id': _key, 'type': 'template', 'name': 'Saturday quick', 'exercises': [bench(rest: 120)], 'assigned_days': [6]});
    await start([_cloudExercise('Dumbbell Bench Press', 0)]);
    final template = HiveService.instance.workoutBox.get(_key) as Map;
    expect((template.containsKey('assigned_days'), exercisesOf(template).single['rest_seconds']), (false, null));
    expect(exercisesOf(day()).single, {
      'exercise_name': 'Dumbbell Bench Press',
      'name': 'Dumbbell Bench Press',
      'exercise_id': null,
      'id': null,
      'logging_type': 'weight_reps',
      'sets': 4,
      'reps': '8-12',
      'weight_kg': null,
      'rest_seconds': null,
      'rest_secs': null,
      'notes': null,
    });
    expect(day().containsKey('template_mark'), isFalse);
  });
}
