// OI-538 Landing 3d-ii: the app accepts exercise NAMES from the coach.
//
// The coach has no library ids (no snapshot key carries one), so it sends
// names. Before this landing a library exercise named by name was not found by
// a swap, and createTemplate stored the typed name as `exercise_id`. One lookup,
// `SwapService.resolveCoachExercise`: the three id steps unchanged, then the
// name steps in the pickers' same-name order (own, built-in, community), every
// name compared through `exerciseDuplicateKey`. Real Hive on disk; real
// SwapService.swapExerciseInDay and WorkoutRepository.createTemplate.
// Plan docs/plans/2026-12-01-coach-parity-l3d.md (section 3d-ii); diagnose d7a3e9.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';

import '../helpers/hive_test_setup.dart';

HiveService get hive => HiveService.instance;

Future<void> lib(String key, String? name,
        {List<String>? aliases, bool withId = true, bool community = false}) =>
    hive.exerciseBox.put(key, <String, dynamic>{
      if (withId) 'id': key,
      'name': ?name,
      'name_aliases': ?aliases,
      if (community) 'source': 'community',
    });

Future<void> custom(String key, Map<String, dynamic> row) =>
    hive.customBox.put(key, row);

String? idOf(String typed) =>
    SwapService.resolveCoachExercise(hive, typed)?['id']?.toString();

Map<String, dynamic> toolRow(String id, String name) =>
    {'exerciseId': id, 'exerciseName': name, 'sets': 3, 'reps': '10'};

Map<String, dynamic> toolDay(String name, List<Map<String, dynamic>> rows) =>
    {'dayName': name, 'exercises': rows};

List<Map> templateExercises() => [
      for (final t in hive.workoutBox.values.whereType<Map>())
        if (t['type'] == 'template')
          for (final e in (t['exercises'] as List)) e as Map,
    ];

Future<void> seedLibrary() async {
  await lib('L_bench', 'Barbell Bench Press', aliases: ['Bench Press']);
  await lib('L_ohp', 'Overhead Press');
  await lib('L_squat', 'Squat');
  await lib('L_goblet', 'Goblet Squat');
  await lib('L_farmer', "Farmer's Walk", aliases: ["Farmer's Carry"]);
  await lib('CM_jeff', "Jefferson's Curl",
      aliases: ["Jeff's Curl"], community: true);
  // A community row and a built-in share a name; the community key sorts first.
  await lib('A_comm_shared', 'Shared Name', community: true);
  await lib('Z_lib_shared', 'Shared Name');
  // A community row NAMED X and a built-in whose ALIAS is X.
  await lib('CM_hip', 'Hip Thrust Bar', community: true);
  await lib('L_hip', 'Barbell Hip Thrust', aliases: ['Hip Thrust Bar']);
  // An earlier row's ALIAS equals a later row's NAME.
  await lib('A_alias_row', 'Row A', aliases: ['Seal Row']);
  await lib('B_name_row', 'Seal Row');
  // A built-in with no `id` value.
  await lib('L_noid', 'No Id Lib', withId: false);
  // A nameless built-in.
  await lib('L_nameless', null);
}

Future<void> seedCustoms() async {
  await custom('custom_exercise_c1',
      {'id': 'C1', 'type': 'exercise', 'name': 'My Move'});
  await custom('custom_exercise_pose',
      {'id': 'C2', 'type': 'exercise', 'name': "Child's Pose"});
  // A STORED name with a curly apostrophe and two spaces: only
  // exerciseDuplicateKey on the stored side matches a straight typed name.
  await custom('custom_exercise_curly',
      {'id': 'C4', 'type': 'exercise', 'name': 'Thread\u2019s  Needle'});
  // A custom whose name is blank: ownCustomRow matches it by exact name.
  await custom('custom_exercise_blank', {'id': 'CB', 'type': 'exercise', 'name': ' '});
  // A custom with a built-in's name.
  await custom('custom_exercise_goblet',
      {'id': 'C3', 'type': 'exercise', 'name': 'Goblet Squat'});
  // No id (every restored custom), an empty id, a non-prefixed key.
  await custom('custom_exercise_noid', {'type': 'exercise', 'name': 'No Id Move'});
  await custom('custom_exercise_emptyid',
      {'id': '', 'type': 'exercise', 'name': 'Empty Id Move'});
  await custom('keyed_move', {'id': 'K1', 'type': 'exercise', 'name': 'Keyed Move'});
  // Not an exercise row: no `type`, no custom_exercise_ prefix.
  await custom('note_1', {'id': 'N1', 'name': 'Note Move'});
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SwapService.debugOnPlanPushForTests = () {};
    SyncService.pausedForSimulation = true;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await seedLibrary();
    await seedCustoms();
  });

  tearDown(() async {
    SwapService.debugOnPlanPushForTests = null;
    SyncService.pausedForSimulation = false;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await tearDownHiveForTests(dir);
  });

  group('B-pass folds: rows the first draft did not reach', () {
    // Seat A F1: a RESTORED own custom has no `type`; only its
    // custom_exercise_ key makes it the user's own (isCustomExerciseRow).
    test('a restored own custom (no type, no id) resolves by name, key as id',
        () async {
      await custom('custom_exercise_restored', {'name': 'Restored Move'});
      expect(idOf('restored MOVE'), 'custom_exercise_restored');
    });

    // Seat A F2: the box-key fix-up is for a row with NO id; a row with its
    // own id keeps it.
    test('a library row whose id differs from its box key keeps its own id',
        () async {
      await hive.exerciseBox.put('lib_box_key', <String, dynamic>{
        'id': 'real_lib_id',
        'name': 'Pallof Press',
      });
      expect(idOf('pallof press'), 'real_lib_id');
    });
  });

  group('resolveCoachExercise: the id steps, unchanged', () {
    test('every id form the callers use today resolves as before', () {
      expect(idOf('L_bench'), 'L_bench', reason: 'a built-in by key');
      expect(idOf('C1'), 'C1', reason: 'own custom by id');
      expect(idOf('custom_exercise_c1'), 'C1', reason: 'own custom by key');
      expect(idOf('My Move'), 'C1', reason: 'own custom by its exact name');
      expect(idOf('CM_jeff'), 'CM_jeff', reason: 'a community row by key');
      expect(idOf('custom_exercise_noid'), 'custom_exercise_noid',
          reason: 'an id-less custom by key gets its key as the id');
    });

    test('a NAME equal to another row\'s ID never beats the id (L1 collision)',
        () async {
      await lib('L1', 'Alpha');
      await custom('custom_exercise_l1', {'id': 'CL1', 'type': 'exercise', 'name': 'l1'});
      expect(idOf('L1'), 'L1',
          reason: 'step 1 returns the built-in keyed L1; name steps first '
              'would return the custom NAMED l1');
    });
  });

  group('resolveCoachExercise: the name steps', () {
    test('own custom by another case and by a curly apostrophe', () {
      expect(idOf('my move'), 'C1');
      expect(idOf('Child’s  pose'), 'C2');
      expect(idOf("thread's needle"), 'C4',
          reason: 'the stored name is curly and double-spaced');
    });

    test('a built-in by a curly-apostrophe name and a curly-apostrophe alias',
        () {
      expect(idOf('farmer’s walk'), 'L_farmer');
      expect(idOf('Farmer’s  Carry'), 'L_farmer');
      expect(idOf('bench press'), 'L_bench', reason: 'an alias');
    });

    test('a community-only exercise by a curly name and a curly alias', () {
      expect(idOf('jefferson’s curl'), 'CM_jeff');
      expect(idOf('JEFF’S CURL'), 'CM_jeff');
    });

    test('a custom with a built-in\'s name: the user\'s own wins', () {
      expect(idOf('goblet squat'), 'C3');
    });

    test('a community row sharing a built-in\'s name, listed first: the built-in',
        () {
      expect(hive.exerciseBox.keys.toList().indexOf('A_comm_shared'),
          lessThan(hive.exerciseBox.keys.toList().indexOf('Z_lib_shared')));
      expect(idOf('shared name'), 'Z_lib_shared');
    });

    test('a built-in found by ALIAS beats a community row found by NAME', () {
      expect(idOf('hip thrust bar'), 'L_hip');
    });

    test('an earlier row\'s alias does not beat a later row\'s name', () {
      expect(idOf('seal row'), 'B_name_row');
    });

    test('a row without an id gets its box key; null and empty custom ids too',
        () {
      expect(idOf('no id lib'), 'L_noid');
      expect(idOf('no id move'), 'custom_exercise_noid');
      expect(idOf('empty id move'), 'custom_exercise_emptyid');
    });

    test('the custom row filter: a typed row under any key, never a non-exercise',
        () {
      expect(idOf('keyed move'), 'K1');
      expect(idOf('note move'), isNull);
    });

    test('an unknown name is null', () {
      expect(idOf('Underwater Basket Weaving'), isNull);
    });
  });

  group('empty or blank input is null at every step', () {
    test('an id-less custom no longer matches the empty string', () {
      expect(SwapService.ownCustomRow(hive, '')?['name'], isNotNull,
          reason: 'fixture: ownCustomRow reads a missing id as "" and matches');
      expect(SwapService.resolveCoachExercise(hive, ''), isNull);
      expect(SwapService.targetRow(hive, '   '), isNull);
      expect(SwapService.ownCustomRow(hive, ' ')?['id'], 'CB',
          reason: 'fixture: a blank-named custom matches " " by exact name');
      expect(SwapService.resolveCoachExercise(hive, ' '), isNull);
      expect(SwapService.coachExerciseById(hive, ''), isNull);
    });

    test('the name steps: a nameless custom and a nameless built-in never match',
        () async {
      await custom('custom_exercise_nameless', {'id': 'CN', 'type': 'exercise'});
      await lib('CM_nameless', null, community: true);
      expect(SwapService.coachExerciseByName(hive, ''), isNull);
      expect(SwapService.coachExerciseByName(hive, '   '), isNull);
      expect(
          ExerciseRepository.firstExactNameWhere(
              hive.exerciseBox, '', (_) => true),
          isNull);
    });
  });

  test('firstExactNameWhere reads the box it is given, not the app\'s', () async {
    final other = await Hive.openBox('coach_lookup_second_box');
    addTearDown(() => other.deleteFromDisk());
    await other.put('X1', {'id': 'X1', 'name': 'Only Here'});
    expect(
        ExerciseRepository.firstExactNameWhere(
            other, exerciseDuplicateKey('only here'), (_) => true)?['id'],
        'X1');
    expect(idOf('only here'), isNull);
  });

  test('the cached keys and the plain keys agree over the whole table', () {
    const typed = [
      'L_bench', 'C1', 'custom_exercise_c1', 'My Move', 'CM_jeff', 'my move',
      'Child’s  pose', 'farmer’s walk', 'Farmer’s  Carry',
      'jefferson’s curl', 'goblet squat', 'shared name', 'hip thrust bar',
      'seal row', 'no id lib', 'no id move', 'empty id move', 'keyed move',
      'note move', 'nothing at all', '', '  ',
    ];
    final keyOf = cachedExerciseDuplicateKey();
    for (final t in typed) {
      expect(SwapService.resolveCoachExercise(hive, t, keyOf: keyOf)?['id'],
          SwapService.resolveCoachExercise(hive, t)?['id'],
          reason: t);
    }
  });

  group('swapExerciseInDay onto a NAME', () {
    const date = '2099-01-06';
    Future<void> putDay() => hive.workoutBox.put('schedule_$date', {
          'date': date,
          'type': 'workout',
          'workout_name': 'D',
          'status': 'planned',
          'exercises': [
            {
              'exercise_id': 'Z8',
              'exercise_name': 'Row',
              'sets': 3,
              'reps': '8',
              'rest_seconds': 90,
              'logging_type': 'weight_reps',
            },
          ],
        });

    test('a built-in named by name is swapped in under its library id', () async {
      await putDay();
      await SwapService.instance.swapExerciseInDay(
          date: date, fromExerciseId: 'Z8', toExerciseId: 'goblet SQUAT ');
      final ex = ((hive.workoutBox.get('schedule_$date') as Map)['exercises']
          as List)
          .single as Map;
      // The user's own "Goblet Squat" wins over the built-in of that name.
      expect(ex['exercise_id'], 'C3');
      expect(ex['exercise_name'], 'Goblet Squat');
    });

    test('a built-in alias is swapped in under the built-in\'s id and name',
        () async {
      await putDay();
      await SwapService.instance.swapExerciseInDay(
          date: date, fromExerciseId: 'Z8', toExerciseId: 'bench press');
      final ex = ((hive.workoutBox.get('schedule_$date') as Map)['exercises']
          as List)
          .single as Map;
      expect(ex['exercise_id'], 'L_bench');
      expect(ex['exercise_name'], 'Barbell Bench Press');
    });
  });

  group('createTemplate resolves every exercise before writing', () {
    final repo = WorkoutRepository.instance;

    Future<void> create(List<Map<String, dynamic>> days) =>
        repo.createTemplate(name: 'Coach Split', days: days);

    test('a built-in name stores the library id and name', () async {
      await create([
        toolDay('Push', [toolRow('barbell bench press', 'Barbell Bench Press')]),
      ]);
      final ex = templateExercises().single;
      expect(ex['exercise_id'], 'L_bench');
      expect(ex['exercise_name'], 'Barbell Bench Press');
    });

    test('a wrong exerciseId with the right exerciseName resolves', () async {
      await create([toolDay('Push', [toolRow('zzz', 'overhead press')])]);
      expect(templateExercises().single['exercise_id'], 'L_ohp');
    });

    test('exerciseId = ANOTHER exercise\'s name: exerciseName wins', () async {
      await custom('custom_exercise_goblet',
          {'id': 'C3', 'type': 'exercise', 'name': 'Goblet Squat Own'});
      await create([toolDay('Legs', [toolRow('Squat', 'Goblet Squat')])]);
      final ex = templateExercises().single;
      expect(ex['exercise_id'], 'L_goblet');
      expect(ex['exercise_name'], 'Goblet Squat');
    });

    test('a user custom named exactly like the exerciseId wins (step 2)',
        () async {
      await custom('custom_exercise_sq', {'id': 'CSQ', 'type': 'exercise', 'name': 'Squat'});
      await create([toolDay('Legs', [toolRow('Squat', 'Overhead Press')])]);
      expect(templateExercises().single['exercise_id'], 'CSQ');
    });

    test('a right id with a wrong name keeps the id', () async {
      await create([toolDay('Push', [toolRow('L_bench', 'Goblet Squat')])]);
      final ex = templateExercises().single;
      expect(ex['exercise_id'], 'L_bench');
      expect(ex['exercise_name'], 'Barbell Bench Press');
    });

    test('an id-less custom stores its key as the id', () async {
      await create([toolDay('Mob', [toolRow('x', 'empty id move')])]);
      expect(templateExercises().single['exercise_id'], 'custom_exercise_emptyid');
    });

    test('two names of one exercise in a day are refused, naming the exercise '
        'and the day (a skipped day first keeps the day name)', () async {
      await expectLater(
        create([
          toolDay('Warm', [toolRow('', 'Barbell Bench Press')]),
          toolDay('', [
            toolRow('a', 'Barbell Bench Press'),
            toolRow('b', 'bench press'),
          ]),
        ]),
        throwsA(isA<CreateTemplateException>()
            .having((e) => e.code, 'code', 'duplicate_exercise')
            .having((e) => e.message, 'message',
                '"Barbell Bench Press" is listed twice in Day 2.')),
      );
      expect(templateExercises(), isEmpty);
    });

    test('one typed name on two DIFFERENT exercises is not a duplicate',
        () async {
      await create([
        toolDay('Push', [
          toolRow('L_bench', 'Press'),
          toolRow('L_ohp', 'Press'),
        ]),
      ]);
      expect(templateExercises().map((e) => e['exercise_name']),
          ['Barbell Bench Press', 'Overhead Press']);
    });

    test('an unknown exercise refuses the whole call before any write', () async {
      await expectLater(
        create([
          toolDay('Push', [toolRow('L_bench', 'Barbell Bench Press')]),
          toolDay('Pull', [toolRow('Zottman', 'Zottman Curl')]),
        ]),
        throwsA(isA<CreateTemplateException>()
            .having((e) => e.code, 'code', 'unknown_exercise')
            .having((e) => e.message, 'message',
                '"Zottman Curl" is not in your exercise library. Did you mean '
                    'Jefferson\'s Curl? If not, create it first, then ask again.')),
      );
      expect(templateExercises(), isEmpty);
    });

    // B-pass seat B F1: the third step, exerciseId read as a NAME after
    // exerciseName names nothing.
    test('exerciseName names nothing, exerciseId is a library name: step 3 '
        'resolves it', () async {
      await create([toolDay('Push', [toolRow('Overhead Press', 'nonsense name')])]);
      final ex = templateExercises().single;
      expect(ex['exercise_id'], 'L_ohp');
      expect(ex['exercise_name'], 'Overhead Press');
    });

    // B-pass seat B F3: the refusal quotes the model's text on one line, at
    // most 60 characters.
    test('the refusal quotes a long, multi-line typed name clipped to one line',
        () async {
      final typed = 'Zottman\n${List.filled(80, 'x').join()}';
      await expectLater(
        create([toolDay('Push', [toolRow('Zottman', typed)])]),
        throwsA(isA<CreateTemplateException>().having(
            (e) => e.message,
            'message',
            '"Zottman ${List.filled(52, 'x').join()}\u2026" is not in your '
                'exercise library. Create it first, then ask again.')),
      );
      expect(templateExercises(), isEmpty);
    });

    // B-pass delta seat F1: the 60 bound, the run collapse and the trim are
    // each pinned; F3: a whitespace-only name quotes the typed id.
    Future<void> expectRefusalQuotes(String id, String typed, String quoted,
            {String? hint}) =>
        expectLater(
          create([toolDay('Push', [toolRow(id, typed)])]),
          throwsA(isA<CreateTemplateException>().having(
              (e) => e.message,
              'message',
              '"$quoted" is not in your exercise library. '
                  '${hint ?? 'Create it first, then ask again.'}')),
        );

    test('the refusal keeps a name of exactly 60 characters whole', () async {
      final sixty = List.filled(60, 'q').join();
      await expectRefusalQuotes('Zottman', sixty, sixty);
    });

    test('the refusal clips a name of 61 characters to 60 and an ellipsis',
        () async {
      await expectRefusalQuotes('Zottman', List.filled(61, 'q').join(),
          '${List.filled(60, 'q').join()}\u2026');
    });

    test('the refusal collapses a whitespace run to one space and trims the ends',
        () async {
      await expectRefusalQuotes('Zottman', '  Zottman   \n\t Curl  ', 'Zottman Curl',
          hint: "Did you mean Jefferson's Curl? If not, create it first, "
              'then ask again.');
    });

    test('a whitespace-only name: the refusal quotes the typed id', () async {
      await expectRefusalQuotes('Zottman  Curl', '   ', 'Zottman Curl');
      expect(templateExercises(), isEmpty);
    });

    test('the input days are not changed', () async {
      final days = [
        toolDay('Push', [toolRow('x', 'overhead press')]),
      ];
      await create(days);
      expect(((days.single['exercises'] as List).single as Map)['exerciseId'], 'x');
    });
  });
}
