// The coach sends the words the user typed (web check O6 + O8): "running" is the
// library's treadmill run in a log, a swap (both sides) and a template; a name
// nobody knows is answered with the closest ones; and a log on a day that is done
// says so, before the tap and after. Real Hive, real dispatcher and writers.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/common_exercise_names.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_exercise_name.dart';
import 'package:icanbefitter/features/ai_coach/services/executed_message.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/swap_exercise_diff.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart';

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);
HiveService get hive => HiveService.instance;
String get today => istTodayStr();

const _library = {
  'L_run': ('Running (Treadmill)', 'cardio'),
  'L_plank': ('Plank', 'timed'),
  'L_bench': ('Barbell Bench Press', 'weight_reps'),
  'L_chest': ('Machine Chest Press', 'weight_reps'),
};

Future<void> seed() async {
  for (final MapEntry(:key, value: (name, type)) in _library.entries) {
    await hive.exerciseBox
        .put(key, {'id': key, 'name': name, 'logging_type': type});
  }
}

Future<void> planToday(List<String> ids, {String status = 'scheduled'}) =>
    hive.workoutBox.put('schedule_$today', {
      'type': 'workout',
      'date': today,
      'status': status,
      'exercises': [
        for (final id in ids)
          {
            'exercise_id': id,
            'exercise_name': _library[id]!.$1,
            'sets': 3,
            'reps': '10',
          },
      ],
    });

ToolIntent intentOf(String type, Map<String, dynamic> payload) => ToolIntent(
      id: '${type}_${payload.hashCode}',
      type: type,
      payload: payload,
      confirmationClass: ConfirmationClass.reviewable,
      previewSummary: 'p',
      createdAt: DateTime.now(),
    );

ToolIntent logOf(String name, {int? seconds, int? reps, num kg = 0}) =>
    intentOf('log_set', {
      'exerciseId': name,
      'weightKg': kg,
      'reps': reps ?? 0,
      'sets': 1,
      'durationSeconds': ?seconds,
      'date': today,
    });

Future<ToolExecutionResult> run(ToolIntent intent) async {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return ToolDispatcher.instance.execute(c.read(_refProvider), intent);
}

List<Map> logs() => [
      for (final k in hive.workoutBox.keys)
        if ('$k'.startsWith('exlog_')) hive.workoutBox.get(k) as Map,
    ];

List<String> plannedNames() => [
      for (final e in (hive.workoutBox.get('schedule_$today') as Map)['exercises']
          as List)
        '${(e as Map)['exercise_name']}',
    ];

void main() {
  late Directory dir;
  Future<void> open() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    SwapService.debugOnPlanPushForTests = () {};
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await seed();
  }

  Future<void> close() async {
    SyncService.pausedForSimulation = false;
    SwapService.debugOnPlanPushForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await tearDownHiveForTests(dir);
  }

  group('names', () {
    setUp(open);
    tearDown(close);

    test('a log of "running" is stored as the library exercise, by its own id',
        () async {
      final r = await run(logOf('running', seconds: 1200));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect(logs().single['exercise_name'], 'Running (Treadmill)');
      expect(logs().single['exercise_id'], 'L_run');
      expect(logs().single['logging_type'], 'cardio');
    });

    test('a name nobody knows is still stored as it was typed, with no id',
        () async {
      final r = await run(logOf('Zorbing', seconds: 600));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect(logs().single['exercise_name'], 'Zorbing');
      expect(logs().single['exercise_id'], isNull);
    });

    // Code review, P1: the draft card logged under the typed words, the tool
    // under the library's name: one run, two rows.
    test('a draft and a tool of one reply: one exercise, asked about once',
        () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      Map<String, dynamic> draft(String name) => {
            'action': 'confirm_workout_log',
            'data': {
              'exercises': [
                {'name': name, 'logging_type': 'cardio', 'duration_mins': 20},
              ],
            },
          };
      final actions = c.read(pendingLogActionsProvider.notifier);
      actions.addActions([draft('Jogging')], c.read(_refProvider),
          coverage: typedLogCoverage([logOf('running', seconds: 1200)]));
      expect(c.read(workoutDraftProvider), isNull);
      actions.addActions([draft('Jogging')], c.read(_refProvider));
      expect(c.read(workoutDraftProvider)!.exercises.single.name,
          'Running (Treadmill)');
      expect(coachLogExercise('Jogging'),
          (id: 'L_run', name: 'Running (Treadmill)', known: true, type: 'cardio'));
      expect(coachLogExercise('Zorbing'), (id: null, name: 'Zorbing', known: false, type: null));
    });

    test('every everyday name finds its exercise in the real library, and a '
        'plural the exercise of that name', () async {
      final json = jsonDecode(
          File('assets/data/exercise_library.json').readAsStringSync());
      final rows = ((json is List ? json : (json as Map)['exercises']) as List)
          .cast<Map<String, dynamic>>();
      await hive.exerciseBox.clear();
      await hive.exerciseBox
          .putAll({for (final r in rows) r['id'] as String: r});
      String? found(String said) =>
          SwapService.resolveCoachExercise(hive, said)?['name'] as String?;
      for (final MapEntry(key: target, value: said)
          in kCommonExerciseNames.entries) {
        for (final s in said) {
          expect(found(s), target, reason: s);
        }
      }
      expect(found('tricep dips'), 'Tricep Dip');
      expect(found('dumbbell lunges'), 'Dumbbell Lunge');
      expect(found('bench press'), isNotNull);
      expect(found('incline push ups'), found('incline push up'));
      expect(found('incline push up'), isNotNull);
      expect(found('overhead presses'), found('overhead press'));
      expect(found('hip flexor stretches'), found('hip flexor stretch'));
      expect(found('hip flexor stretch'), isNotNull);
      expect(found('leg pres'), isNull);
    });

    test('the user\'s own exercise of that name wins', () async {
      await hive.customBox.put('custom_exercise_1', {
        'id': 'C1',
        'type': 'exercise',
        'name': 'Running',
        'logging_type': 'cardio',
      });
      await run(logOf('running', seconds: 1200));
      expect(logs().single['exercise_name'], 'Running');
      expect(logs().single['exercise_id'], 'C1');
    });

    // Code review F1: the day counts an exercise by the plan's name for it.
    test('the plan has another spelling than the library: each way to say it '
        'logs that exercise, and the day is done', () async {
      await hive.exerciseBox.put('L_bench', {
        'id': 'L_bench',
        'name': 'Barbell Bench Press',
        'name_aliases': ['Bench Press (old)'],
        'logging_type': 'weight_reps',
      });
      for (final said in [
        'L_bench', 'Bench Press (old)', 'barbell bench press', //
      ]) {
        await hive.workoutBox.clear();
        await hive.workoutBox.put('schedule_$today', {
          'type': 'workout',
          'date': today,
          'status': 'scheduled',
          'exercises': [
            {
              'exercise_id': 'L_bench',
              'exercise_name': 'Bench Press (old)',
              'sets': 3,
              'reps': '10',
            },
          ],
        });
        final r = await run(logOf(said, reps: 8, kg: 60));
        expect(r.success, isTrue, reason: '${r.errorMessage}');
        expect(logs().single['exercise_name'], 'Bench Press (old)',
            reason: said);
        expect(logs().single['exercise_id'], 'L_bench', reason: said);
        expect((hive.workoutBox.get('schedule_$today') as Map)['status'],
            'completed', reason: said);
      }
    });

    // Code review, second look (D1, D2).
    Future<void> oldNames() async {
      for (final (id, name, old, type) in [
        ('L_run', 'Running (Treadmill)', 'Treadmill Run (old)', 'cardio'),
        ('L_bench', 'Barbell Bench Press', 'Bench Press (old)', 'weight_reps'),
      ]) {
        await hive.exerciseBox.put(id, {
          'id': id,
          'name': name,
          'name_aliases': [old],
          'logging_type': type,
        });
      }
    }

    Future<void> planRow(String day, Map<String, dynamic> ex) =>
        hive.workoutBox.put('schedule_$day', {
          'type': 'workout',
          'date': day,
          'status': 'scheduled',
          'exercises': [
            {'sets': 3, 'reps': '10', ...ex},
          ],
        });

    test('a run under an older name of the plan is still a run', () async {
      await oldNames();
      await planRow(today, {
        'exercise_id': 'L_run',
        'exercise_name': 'Treadmill Run (old)',
      });
      await run(logOf('running', seconds: 1200));
      expect(logs().single['exercise_name'], 'Treadmill Run (old)');
      expect(logs().single['logging_type'], 'cardio');
      expect(((logs().single['sets'] as List).single as Map)['duration_sec'],
          1200);
    });

    test('an exercise swapped out of the day, and a plan row without an id: '
        'the day counts it under the name it has there', () async {
      await oldNames();
      for (final ex in [
        {
          'exercise_id': 'L_plank',
          'exercise_name': 'Plank',
          'swapped_from': 'Bench Press (old)',
        },
        {'exercise_name': 'Bench Press (old)'},
      ]) {
        for (final said in ['Bench Press (old)', 'Barbell Bench Press']) {
          await hive.workoutBox.clear();
          await planRow(today, ex);
          await run(logOf(said, reps: 8, kg: 60));
          expect(logs().single['exercise_name'], 'Bench Press (old)',
              reason: '$ex $said');
          expect(logs().single['exercise_id'], 'L_bench');
          expect((hive.workoutBox.get('schedule_$today') as Map)['status'],
              'completed');
        }
      }
    });

    test('a log of another day goes by the plan of that day; so do its card '
        'and the double-log check', () async {
      await oldNames();
      final yesterday = istDateStr(
          DateTime.parse('${today}T00:00:00Z').subtract(const Duration(days: 1)));
      await planRow(yesterday, {
        'exercise_id': 'L_bench',
        'exercise_name': 'Bench Press (old)',
      });
      final intent = intentOf('log_set', {
        'exerciseId': 'Barbell Bench Press',
        'weightKg': 60,
        'reps': 8,
        'sets': 1,
        'date': yesterday,
      });
      expect(typedLogCoverage([intent]).workoutExerciseNames,
          {'bench press (old)'});
      await run(intent);
      expect(logs().single['exercise_name'], 'Bench Press (old)');
      expect(typedLogCoverage([logOf('Barbell Bench Press')]).workoutExerciseNames,
          {'barbell bench press'});
    });

    test('a row of the day is found by its id alone and by its name alone', () {
      int slot(Map row, String said) =>
          SwapService.slotOfCoachExercise(hive, [row], said);
      expect(slot({'exercise_id': 'L_run', 'exercise_name': 'Old'}, 'running'), 0);
      expect(slot({'exercise_name': 'Running (Treadmill)'}, 'running'), 0);
      expect(slot({'exercise_id': 'x', 'exercise_name': 'Old'}, 'running'), -1);
    });

    test('the line of a card outlives a later change of its status', () {
      final ran = logOf('Plank').copyWith(
          status: ToolIntentStatus.executed, executedLine: 'Logged. X.');
      expect(ran.copyWith(status: ToolIntentStatus.executed).executedLine,
          'Logged. X.');
    });

    test('a swap: both sides by an everyday name', () async {
      await planToday(['L_run', 'L_bench']);
      final r = await run(intentOf('swap_exercise',
          {'date': today, 'exerciseId': 'treadmill', 'newExerciseId': 'planks'}));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      expect(plannedNames(), ['Plank', 'Barbell Bench Press']);
    });

    test('a swap from an exercise that is not in the day stays refused',
        () async {
      await planToday(['L_bench']);
      final r = await run(intentOf('swap_exercise',
          {'date': today, 'exerciseId': 'running', 'newExerciseId': 'Plank'}));
      expect(r.success, isFalse);
      expect(plannedNames(), ['Barbell Bench Press']);
    });

    test('a swap to a name nobody knows: the closest one is offered', () async {
      await planToday(['L_bench']);
      final r = await run(intentOf('swap_exercise', {
        'date': today,
        'exerciseId': 'L_bench',
        'newExerciseId': 'chest thing',
      }));
      expect(r.success, isFalse);
      expect(r.errorMessage, endsWith(' Did you mean Machine Chest Press?'));
      expect(plannedNames(), ['Barbell Bench Press']);
    });

    test('a saved template whose name shares a word is never offered', () async {
      await hive.customBox.put('note_1', {'id': 'N1', 'name': 'Chest Notes'});
      expect(SwapService.didYouMeanExercise(hive, 'chest thing'),
          'Did you mean Machine Chest Press?');
    });

    test('a template of everyday names holds the library exercises', () async {
      final r = await run(intentOf('create_custom_template', {
        'name': 'Cardio',
        'days': [
          {
            'dayName': 'A',
            'exercises': [
              {'exerciseId': 'running', 'exerciseName': 'Running', 'sets': 1, 'reps': '20'},
            ],
          },
        ],
      }));
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final rows = [
        for (final t in hive.workoutBox.values.whereType<Map>())
          if (t['type'] == 'template') ...(t['exercises'] as List),
      ];
      expect((rows.single as Map)['exercise_id'], 'L_run');
      expect((rows.single as Map)['exercise_name'], 'Running (Treadmill)');
    });
  });

  group('a day that is done', () {
    setUp(open);
    tearDown(close);

    Future<String> logged(ToolIntent intent) async {
      final r = await run(intent);
      expect(r.success, isTrue, reason: '${r.errorMessage}');
      return executedMessageFor(intent, r.data);
    }

    test('the set is saved, the line says both things, the day stays done',
        () async {
      await planToday(['L_plank'], status: 'completed');
      final before = Map.of(hive.workoutBox.get('schedule_$today') as Map);
      expect(await logged(logOf('Plank', seconds: 45)),
          'Logged. This day was already complete.');
      expect(await logged(logOf('Plank', seconds: 50)),
          'Logged. Plank had 1 set on this day, now 2. This day was already complete.');
      expect(logs().single['sets'], hasLength(2));
      expect(hive.workoutBox.get('schedule_$today'), before);
    });

    test('a day that is open: "Logged", and the sets when there were some',
        () async {
      await planToday(['L_plank', 'L_bench']);
      expect(await logged(logOf('Plank', seconds: 45)), 'Logged');
      expect(await logged(logOf('planks', seconds: 45)),
          'Already logged a moment ago. Nothing was added.');
      expect(await logged(logOf('planks', seconds: 50)),
          'Logged. Plank had 1 set on this day, now 2.');
    });

    test('the log that completes the day does not say it was complete before',
        () async {
      await planToday(['L_plank']);
      expect(await logged(logOf('Plank', seconds: 45)), 'Logged');
      expect((hive.workoutBox.get('schedule_$today') as Map)['status'],
          'completed');
    });
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
        ProviderScope(child: MaterialApp(home: Scaffold(body: child))));
    await tester.pump();
  }

  testWidgets('the log card says it before the tap, by the name it will store',
      (tester) async {
    await tester.runAsync(() async {
      await open();
      await run(logOf('Plank', seconds: 45));
      await planToday(['L_plank'], status: 'completed');
    });
    await show(tester, ToolConfirmCard(intent: logOf('planks', seconds: 50)));
    expect(find.textContaining('This day is already complete.'), findsOneWidget);
    expect(
        find.textContaining(
            'Plank already has 1 set on this day. A new set is added to it.'),
        findsOneWidget);
    await tester.runAsync(() => planToday(['L_bench']));
    await show(tester, ToolConfirmCard(intent: logOf('running', seconds: 600)));
    expect(find.textContaining('Running (Treadmill)'), findsOneWidget);
    expect(find.textContaining('already'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(close);
  });

  // Diagnose a97e24: the chat list rebuilds the card, so what the action said
  // must not live in the card.
  testWidgets('the line of a card that ran stays when the card is built anew',
      (tester) async {
    final intent = logOf('Plank', seconds: 45);
    late ProviderContainer c;
    await tester.runAsync(() async {
      await open();
      await planToday(['L_plank'], status: 'completed');
      c = ProviderContainer();
      final cards = c.read(pendingToolIntentsProvider.notifier);
      cards.addIntents([intent]);
      expect((await cards.confirm(intent.id)).success, isTrue);
    });
    await show(tester,
        ToolConfirmCard(intent: c.read(pendingToolIntentsProvider).single));
    expect(find.text('Logged. This day was already complete.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      c.dispose();
      await close();
    });
  });

  testWidgets('the swap card names both exercises as the library does',
      (tester) async {
    await tester.runAsync(open);
    await show(
        tester,
        SwapExerciseDiff(
            intent: intentOf('swap_exercise', {
          'date': today,
          'exerciseId': 'running',
          'newExerciseId': 'planks',
        })));
    expect(find.text('Running (Treadmill)'), findsOneWidget);
    expect(find.text('Plank'), findsOneWidget);
    await show(
        tester,
        SwapExerciseDiff(
            intent: intentOf('swap_exercise', {
          'date': today,
          'exerciseId': 'running',
          'newExerciseId': 'chest thing',
        })));
    expect(
        find.text('Not in your exercise library: chest thing. '
            'Did you mean Machine Chest Press?'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(close);
  });
}
