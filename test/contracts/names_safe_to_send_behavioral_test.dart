// BEHAVIORAL TEST, OI-751 (plan docs/plans/names-safe-to-send.md, diagnose e7a4d1).
//
// A name with an invisible zero character or half an emoji in it is refused by
// the database, at every sync, for ever: the exercise, the template or the whole
// profile was never backed up. So every door through which a text comes in
// stores one the database takes, under the key of that text.
//
// Writers: WorkoutWriteService, NutritionWriteService, ProfileWriteService,
//          WorkoutRepository's two creates, the sign-up's send (UserRepository).
// Reader:  the push of each row, which sends the stored text as it is.
//
// Every test here is red without its door's cleaning (docs/diagnoses).
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_names.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

final _nul = String.fromCharCode(0);
final _half = String.fromCharCode(0xD83E);

/// [s] as it comes out of a bad paste: one zero character, half an emoji.
String _broken(String s) => '${s[0]}$_nul${s.substring(1)}$_half';

/// A clean name that must pass through every door unit for unit.
const _hindi = 'पुश अप 💪🏽';

void main() {
  late Directory tempDir;
  final day = DateTime.utc(2036, 3, 4, 6);
  final hive = HiveService.instance;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    await hive.exerciseBox.clear();
    await hive.exerciseBox.put('E1', {
      'id': 'E1',
      'name': 'Barbell Bench Press',
      'category': 'Push',
      'logging_type': 'weight_reps',
    });
  });
  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  void expectSafe(Object? row, {String? reason}) {
    expect(row, isNotNull, reason: reason);
    expect(identical(pgSafeJson(row), row), isTrue, reason: '${reason ?? ''} $row');
  }

  final sets = [const ExerciseSet(weightKg: 40, reps: 8)];
  final w = WorkoutWriteService.instance;

  group('workouts', () {
    test('a logged exercise: one row for the broken and the clean name', () async {
      final key = WorkoutWriteService.exlogKey(day, 'Sled Push');
      expect((await w.logExercise(date: day, exerciseName: _broken('Sled Push'), sets: sets, notes: _broken('easy'), source: WriteSource.manual)).success, isTrue);
      final row = hive.workoutBox.get(key) as Map;
      expectSafe(row);
      expect([row['exercise_name'], row['notes']], ['Sled Push', 'easy']);
      await w.logExercise(date: day, exerciseName: 'Sled Push', sets: [const ExerciseSet(weightKg: 45, reps: 6)], source: WriteSource.manual);
      expect(hive.workoutBox.keys.where((k) => '$k'.startsWith('exlog_') && !'$k'.contains('index')).toList(), [key]);
      expect((hive.workoutBox.get(key) as Map)['sets'], hasLength(2));
    });

    test('an own exercise from before, kept with a broken name: its log takes the clean spelling', () async {
      await hive.customBox.put('custom_exercise_1', {'id': 'x', 'name': _broken('SLED Push'), 'category': 'Push', 'logging_type': 'weight_reps'});
      await w.logExercise(date: day, exerciseName: 'sled push', sets: sets, source: WriteSource.manual);
      final row = hive.workoutBox.get(WorkoutWriteService.exlogKey(day, 'Sled Push')) as Map;
      expectSafe(row);
      expect(row['exercise_name'], 'SLED Push');
    });

    test('a name of which nothing is left is no name', () async {
      expect((await w.logExercise(date: day, exerciseName: _nul, sets: sets, source: WriteSource.manual)).success, isFalse);
      expect((await w.markCompleted(date: day, workoutName: _half, durationSec: 60)).success, isFalse);
      expect((await NutritionWriteService.instance.upsertCustomFood(name: '$_nul ', caloriesPer100g: 1, proteinPer100g: 1, carbsPer100g: 1, fatPer100g: 1)).code, 'name_required');
    });

    test('a clean name in any script is stored as it is', () async {
      await w.logExercise(date: day, exerciseName: _hindi, sets: sets, source: WriteSource.manual);
      expect((hive.workoutBox.get(WorkoutWriteService.exlogKey(day, _hindi)) as Map)['exercise_name'], _hindi);
    });

    test('the finished workout: the day and its log', () async {
      await w.markCompleted(date: day, workoutName: _broken('Push Day'), durationSec: 1800);
      final sched = hive.workoutBox.get(WorkoutWriteService.scheduleKey(day)) as Map;
      final log = hive.workoutBox.get(WorkoutWriteService.wlogKey(day)) as Map;
      expectSafe(sched);
      expectSafe(log);
      expect([sched['workout_name'], log['workout_name']], ['Push Day', 'Push Day']);
    });

    test('a planned day and a planned week, with their exercises', () async {
      final clean = <Map<String, dynamic>>[{'exercise_name': _hindi, 'sets': 3}];
      Map<String, dynamic> planned(Object exercises) => {'type': 'workout', 'status': 'planned', 'workout_name': _broken('Push Day'), 'exercises': exercises};
      await w.upsertScheduled(date: day, entry: planned([{'exercise_name': _broken('Sled Push'), 'sets': 3}]), source: WriteSource.manual);
      var row = hive.workoutBox.get(WorkoutWriteService.scheduleKey(day)) as Map;
      expectSafe(row);
      expect(((row['exercises'] as List).single as Map)['exercise_name'], 'Sled Push');

      await w.upsertScheduled(date: day, entry: planned(clean), source: WriteSource.manual);
      row = hive.workoutBox.get(WorkoutWriteService.scheduleKey(day)) as Map;
      expect(identical(row['exercises'], clean), isTrue, reason: 'what is clean is not copied');

      final next = day.add(const Duration(days: 1));
      await w.regenerateWeek(fromDate: next, params: {'workouts': [planned([{'exercise_name': _broken('Sled Push')}])]}, source: WriteSource.manual);
      expectSafe(hive.workoutBox.get(WorkoutWriteService.scheduleKey(next)));
    });

    test('an edited log', () async {
      await w.logExercise(date: day, exerciseName: 'Sled Push', sets: sets, source: WriteSource.manual);
      final key = WorkoutWriteService.exlogKey(day, 'Sled Push');
      expect((await w.editLog(logKey: key, updates: {'notes': _broken('slow')}, source: WriteSource.editSheet)).success, isTrue);
      expectSafe(hive.workoutBox.get(key));
      expect((hive.workoutBox.get(key) as Map)['notes'], 'slow');
    });

    test('a template and an own exercise, written over the service', () async {
      await w.upsertTemplate(templateId: 'tmpl_x', template: {'name': _broken('Legs'), 'exercises': [{'name': _broken('Squat')}]}, source: WriteSource.manual);
      expectSafe(hive.workoutBox.get('tmpl_x'));
      expect((hive.workoutBox.get('tmpl_x') as Map)['name'], 'Legs');
      await w.upsertCustomExercise(key: 'custom_exercise_1', exercise: {'id': 'x', 'name': _broken('Sled'), 'primary_muscles': [_broken('quads')]}, source: WriteSource.manual);
      expectSafe(hive.customBox.get('custom_exercise_1'));
      expect((hive.customBox.get('custom_exercise_1') as Map)['name'], 'Sled');
    });
  });

  group('creates: the check, the id and the row ask the same text', () {
    final repo = WorkoutRepository.instance;
    Future<String> create(String name) => repo.createCustomExercise(name: name, category: 'Push', loggingType: 'weight_reps');
    Matcher refused(String code) => throwsA(isA<CreateCustomExerciseException>().having((e) => e.code, 'code', code));

    test('own exercise: the id of the clean name, and no second one', () async {
      final id = await create(_broken('Sled Push'));
      expectSafe(hive.customBox.values.single);
      expect((hive.customBox.values.single as Map)['name'], 'Sled Push');
      await expectLater(create('Sled Push'), refused('duplicate_name'));
      await hive.customBox.clear();
      expect(await create('Sled Push'), id);
    });

    test('a name of the exercise list with a zero character in it is taken', () async {
      await expectLater(create(_broken('Barbell Bench Press')), refused('duplicate_name'));
      await expectLater(create(_nul), refused('invalid_input'));
      expect(hive.customBox.isEmpty, isTrue);
    });

    test('a template of the coach: name, day names, and no second one', () async {
      Future<List<({String id, String name})>> make(String Function(String) typed) => repo.createTemplate(name: typed('Split'), days: [
            for (final day in ['Push', 'Pull'])
              {'dayName': typed(day), 'exercises': [{'exerciseId': 'E1', 'exerciseName': typed('Barbell Bench Press'), 'sets': 3, 'reps': '8'}]},
          ]);
      final made = await make(_broken);
      expect(made.map((m) => m.name), ['Split - Push', 'Split - Pull']);
      for (final m in made) {
        expectSafe(hive.workoutBox.get(m.id));
        expect((hive.workoutBox.get(m.id) as Map)['name'], m.name);
      }
      final again = throwsA(isA<CreateTemplateException>().having((e) => e.code, 'code', 'duplicate_name'));
      await expectLater(make((s) => s), again);
      await expectLater(make(_broken), again);
    });

    test('the doors that only ask "is it taken": an edited exercise, the template builder', () async {
      await create('Sled Push');
      expect(ExerciseRepository.instance.isNameTaken(_broken('Sled Push')), isTrue);
      await w.upsertTemplate(templateId: 'tmpl_x', template: {'name': 'Legs', 'exercises': <Object>[]}, source: WriteSource.manual);
      expect(TemplateNames.takenBy(_broken('Legs')), 'tmpl_x');
    });
  });

  group('food', () {
    final n = NutritionWriteService.instance;
    test('a saved meal: name and foods', () async {
      final r = await n.saveMealPreset(name: _broken('Dal Rice'), totalCalories: 400, totalProtein: 12, totalCarbs: 70, totalFat: 6, items: [{'name': _broken('Dal'), 'quantity_g': 200}]);
      expect(r.success, isTrue);
      final row = hive.nutritionBox.get(NutritionWriteService.savedMealKey('Dal Rice')) as Map;
      expectSafe(row);
      expect(row['name'], 'Dal Rice');
    });

    test('a logged meal kept as a template: with its own name and with the food\'s', () async {
      await hive.nutritionBox.put('nlog_x', {'items': [{'name': _broken('Dal'), 'quantity_g': 200}], 'total_calories': 200});
      await n.saveMealAsTemplate(sourceLogKey: 'nlog_x');
      Map template() => hive.nutritionBox.get(hive.nutritionBox.keys.singleWhere((k) => '$k'.startsWith('meal_'))) as Map;
      expectSafe(template());
      expect(template()['name'], 'Dal');
      await n.saveMealAsTemplate(sourceLogKey: 'nlog_x', customName: _broken('Lunch'));
      expectSafe(template());
      expect(template()['name'], 'Lunch');
      await n.saveMealAsTemplate(sourceLogKey: 'nlog_x', customName: '$_nul $_half');
      expect(template()['name'], 'Dal', reason: 'a name of which nothing is left is no name');
      await hive.nutritionBox.put('nlog_y', {'items': [{'name': '$_nul $_half', 'quantity_g': 1}]});
      await hive.nutritionBox.deleteAll(hive.nutritionBox.keys.where((k) => '$k'.startsWith('meal_')).toList());
      await n.saveMealAsTemplate(sourceLogKey: 'nlog_y');
      expect(template()['name'], 'Saved Meal', reason: 'the food has no name left either');
    });

    test('an own food: name and serving, and no second one', () async {
      Future<WriteResult> food(String name) => n.upsertCustomFood(name: name, caloriesPer100g: 100, proteinPer100g: 5, carbsPer100g: 10, fatPer100g: 2, servingDesc: _broken('1 bowl'));
      expect((await food(_broken('Dal'))).success, isTrue);
      final row = hive.customBox.values.single as Map;
      expectSafe(row);
      expect([row['name'], row['standard_serving_desc']], ['Dal', '1 bowl']);
      expect((await food('Dal')).code, 'duplicate_name');
      expect((await food(_broken('Dal'))).code, 'duplicate_name');
    });
  });

  test('cleaned first, trimmed after: no space is left where a character stood', () async {
    String bad(String s) => '$_nul $s $_half';
    await WorkoutRepository.instance.createCustomExercise(name: bad('Sled Push'), category: 'Push', loggingType: 'weight_reps');
    expect((hive.customBox.values.single as Map)['name'], 'Sled Push');
    await hive.customBox.clear();
    final n = NutritionWriteService.instance;
    await n.upsertCustomFood(name: bad('Dal'), caloriesPer100g: 100, proteinPer100g: 5, carbsPer100g: 10, fatPer100g: 2);
    expect((hive.customBox.values.single as Map)['name'], 'Dal');
    await n.saveMealPreset(name: bad('Dal Rice'), totalCalories: 400, totalProtein: 12, totalCarbs: 70, totalFat: 6, items: const []);
    expect((hive.nutritionBox.get(NutritionWriteService.savedMealKey('Dal Rice')) as Map?)?['name'], 'Dal Rice');
    final made = await WorkoutRepository.instance.createTemplate(name: bad('Split'), days: [
      {'dayName': 'Push', 'exercises': [{'exerciseId': 'E1', 'exerciseName': 'Barbell Bench Press', 'sets': 3, 'reps': '8'}]},
    ]);
    expect((hive.workoutBox.get(made.single.id) as Map)['name'], made.single.name);
    expect(made.single.name, startsWith('Split'));
  });

  test('the profile: the three ways to write it', () async {
    final p = ProfileWriteService.instance;
    Map profile() => hive.userBox.get('profile') as Map;
    await p.updateProfile({'full_name': _broken('Asha'), 'injuries': [_broken('left knee')]});
    expectSafe(profile());
    expect([profile()['full_name'], profile()['injuries']], ['Asha', ['left knee']]);
    await p.patchProfile({'city': _broken('Pune')});
    expectSafe(profile());
    await p.patchProfileWith((_) => {'city': _broken('Goa')}, stillOwner: () => true);
    expectSafe(profile());
    expect(profile()['city'], 'Goa');
  });

  test('the sign-up: its send to the cloud, a text of which nothing is left', () {
    final sent = UserRepository.sanitizeForCloud({'full_name': _broken('Asha'), 'city': '$_nul $_half', 'injuries': [_broken('knee')], 'bmr': 1500.4});
    expect(sent, {'full_name': 'Asha', 'injuries': ['knee'], 'bmr': 1500});
  });

  group('who asks with the text as it was typed finds what is stored', () {
    test('the keys of an exercise and of an own food', () {
      expect(WorkoutWriteService.exlogKey(day, _broken('Sled Push')), WorkoutWriteService.exlogKey(day, 'Sled Push'));
      expect(exerciseNameKey(_broken(' Sled Push')), 'sled push');
      expect(customFoodNameKey(_broken(' Dal')), 'dal');
      // Cleaned first, trimmed after: a character at the edge leaves a space.
      String edge(String s) => '$_nul $s $_half';
      expect(WorkoutWriteService.exlogKey(day, edge('Sled Push')), WorkoutWriteService.exlogKey(day, 'Sled Push'));
      expect(exerciseNameKey(edge('Sled Push')), 'sled push');
      expect(customFoodNameKey(edge('Dal')), 'dal');
      expect(NutritionWriteService.savedMealKey(edge('Dal')), NutritionWriteService.savedMealKey('Dal'));
      // Taken out between two spaces, the character leaves two of them.
      expect(exerciseDuplicateKey('Sled $_nul Push'), exerciseDuplicateKey('Sled Push'));
      // A name with nothing to take out keeps the key it always had.
      expect(exerciseNameKey(' $_hindi '), _hindi);
      expect(customFoodNameKey(' $_hindi '), _hindi);
    });

    test('how an exercise is counted: the list, and a name logged before', () async {
      expect(WorkoutWriteService.libraryLoggingTypeOf(_broken('Barbell Bench Press')), 'weight_reps');
      await w.logExercise(date: day, exerciseName: 'Sled Push', sets: sets, loggingTypeHint: 'timed', source: WriteSource.manual);
      final known = WorkoutWriteService.knownLoggingTypeOf('Sled Push', day);
      expect(known, isNotNull);
      expect(WorkoutWriteService.knownLoggingTypeOf(_broken('Sled Push'), day), known);
    });
  });
}
