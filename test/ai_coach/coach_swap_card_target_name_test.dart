// A coach swap is written only after the user taps APPLY (founder 2026-11-28: it can be
// any exercise), so the card must name the row the swap WRITES. Both cards resolve the
// target through `SwapService.targetRow`, the swap write's own lookup.
//
// GoogleFonts harness note: the first test renders the card's text styles before any
// path_provider mock exists (see test/widgets/tool_confirm_card_day_swap_test.dart).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/widgets/exercise_card.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/custom_template_diff.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/swap_exercise_diff.dart';
import 'package:icanbefitter/features/ai_coach/widgets/tool_confirm_card.dart';

import '../helpers/hive_test_setup.dart';

const _sharedId = '0f0e0d0c-1111-4222-8333-444455556666';

ToolIntent _intent(String toId) => ToolIntent(
      id: 'i1',
      type: 'swap_exercise',
      payload: {'exerciseId': 'Z8', 'newExerciseId': toId},
      confirmationClass: ConfirmationClass.reviewable,
      previewSummary: 'Swap',
      createdAt: DateTime.now(),
    );

/// [communitySource] null makes the exerciseBox row a built-in.
Future<Directory> _seed({String? communitySource = 'community'}) async {
  final dir = await setUpHiveForTests();
  await HiveService.instance.exerciseBox.put(_sharedId, <String, dynamic>{
    'id': _sharedId,
    'name': 'Copy Name',
    'source': ?communitySource,
  });
  await HiveService.instance.customBox.put('custom_exercise_77', {
    'id': _sharedId,
    'type': 'exercise',
    'name': 'Own Name',
  });
  return dir;
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
      ProviderScope(child: MaterialApp(home: Scaffold(body: child))));
  await tester.pump();
}

void main() {
  testWidgets('typography warmup before any Hive mock', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('a', style: AppTypography.body),
          Text('b', style: AppTypography.bodyM),
          Text('c', style: AppTypography.titleS),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the template builder\'s card: seconds, minutes, reps', (tester) async {
    for (final (type, reps, line) in [
      ('timed', '45', '3 sets x 45 sec'), ('cardio', '10', '3 sets x 10 min'), ('timed', '30-60 sec', '3 sets x 30-60 sec'), ('weight_reps', '8-12', '3 sets x 8-12 reps'),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ExerciseCard(name: 'X', loggingType: type, reps: reps, restSeconds: 60))));
      expect(find.text('$line · 60s rest'), findsOneWidget);
    }
  });

  testWidgets('both cards name the own row the swap writes, not its community copy',
      (tester) async {
    final dir = (await tester.runAsync(_seed))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent(_sharedId)));
    expect(find.text('Own Name'), findsOneWidget);
    expect(find.text('Copy Name'), findsNothing);

    await _pump(tester, ToolConfirmCard(intent: _intent(_sharedId)));
    expect(find.textContaining('Own Name'), findsOneWidget);
    expect(find.textContaining('Copy Name'), findsNothing);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  // OI-538 Landing 3d-ii: the coach sends exercise NAMES. A name the swap can
  // resolve is named on both cards; one it cannot is shown as refused BEFORE
  // APPLY (the card used to fall back to the typed text, or to a custom-box row
  // the write never finds).
  testWidgets('a built-in named by NAME is named on both cards', (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await _seed();
      await HiveService.instance.exerciseBox.put('L_goblet',
          <String, dynamic>{'id': 'L_goblet', 'name': 'Goblet Squat'});
      return d;
    }))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent('goblet squat')));
    expect(find.text('Goblet Squat'), findsOneWidget);

    await _pump(tester, ToolConfirmCard(intent: _intent('goblet squat')));
    expect(find.textContaining('\u2192 Goblet Squat'), findsOneWidget);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  testWidgets('an unknown name is shown as not in the library on both cards',
      (tester) async {
    final dir = (await tester.runAsync(_seed))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent('Zottman Curl')));
    expect(find.text('Not in your exercise library: Zottman Curl'),
        findsOneWidget);

    await _pump(tester, ToolConfirmCard(intent: _intent('Zottman Curl')));
    // One label for both cards (swapTargetLabel; B-pass seat C F5).
    expect(
        find.textContaining(
            '\u2192 Not in your exercise library: Zottman Curl'),
        findsOneWidget);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  testWidgets('a custom under a key the write never reads is refused, not named',
      (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await _seed();
      // Not a custom_exercise_ key, no type: the old card fallback
      // (customBox.get(id)) named it, but the swap write refuses it.
      await HiveService.instance.customBox
          .put('loose_row_9', {'name': 'Loose Row'});
      return d;
    }))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent('loose_row_9')));
    expect(find.text('Not in your exercise library: loose_row_9'),
        findsOneWidget);
    expect(find.text('Loose Row'), findsNothing);

    await _pump(tester, ToolConfirmCard(intent: _intent('loose_row_9')));
    expect(find.textContaining('Loose Row'), findsNothing);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  testWidgets('mirror: a built-in with that id keeps its own name on both cards',
      (tester) async {
    final dir =
        (await tester.runAsync(() => _seed(communitySource: null)))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent(_sharedId)));
    expect(find.text('Copy Name'), findsOneWidget);
    expect(find.text('Own Name'), findsNothing);

    await _pump(tester, ToolConfirmCard(intent: _intent(_sharedId)));
    expect(find.textContaining('Copy Name'), findsOneWidget);
    expect(find.textContaining('Own Name'), findsNothing);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  // OI-538 3d-ii B-pass seat C F1: the cards hand the typed value to the
  // write's own lookup VERBATIM, as the write does. A key in capitals resolves
  // only as typed; a padded one is refused by the write, so the card says so.
  testWidgets('the cards look the target up exactly as typed', (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await _seed();
      await HiveService.instance.exerciseBox.put('L_OHP',
          <String, dynamic>{'id': 'L_OHP', 'name': 'Overhead Press'});
      return d;
    }))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent('L_OHP')));
    expect(find.text('Overhead Press'), findsOneWidget);
    await _pump(tester, ToolConfirmCard(intent: _intent('L_OHP')));
    expect(find.textContaining('\u2192 Overhead Press'), findsOneWidget);

    await _pump(tester, SwapExerciseDiff(intent: _intent(' L_OHP ')));
    expect(find.text('Not in your exercise library:  L_OHP '), findsOneWidget);
    await _pump(tester, ToolConfirmCard(intent: _intent(' L_OHP ')));
    expect(find.textContaining('Not in your exercise library:  L_OHP '),
        findsOneWidget);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  // Seat C F2: a found row with no name shows the typed value (what the write
  // stores as the name then).
  testWidgets('a nameless target row shows the typed value on both cards',
      (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await _seed();
      await HiveService.instance.exerciseBox
          .put('L_nameless', <String, dynamic>{'id': 'L_nameless'});
      return d;
    }))!;

    await _pump(tester, SwapExerciseDiff(intent: _intent('L_nameless')));
    expect(find.text('L_nameless'), findsOneWidget);
    expect(find.textContaining('Not in your exercise library'), findsNothing);
    await _pump(tester, ToolConfirmCard(intent: _intent('L_nameless')));
    expect(find.textContaining('\u2192 L_nameless'), findsOneWidget);
    expect(find.textContaining('Not in your exercise library'), findsNothing);

    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  test('the plan and hotel cards say a set by the same rule (presence: their '
      'rows come from the plan generator)', () {
    for (final f in ['hotel_workout', 'regenerate_plan']) {
      expect(
          File('lib/features/ai_coach/services/${f}_planner.dart')
              .readAsStringSync(),
          contains(': plannedRepsText(ex.loggingType, ex.reps);'),
          reason: f);
    }
  });

  // OI-759: the card says what will be stored: seconds of a hold, minutes of a
  // cardio exercise, reps for the rest even when seconds came with them.
  testWidgets('the template card shows the time a hold is planned for', (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await _seed();
      for (final (id, name, type) in [('L_p', 'Plank', 'timed'), ('L_r', 'Rowing Machine', 'cardio'), ('L_c', 'Curl', 'weight_reps'), ('L_d', 'Sled Drag', 'distance'), ('L_y', 'Yoke Walk', 'distance'), ('L_h', 'Hollow Hold', 'timed')]) {
        await HiveService.instance.exerciseBox.put(id, <String, dynamic>{'id': id, 'name': name, 'logging_type': type});
      }
      return d;
    }))!;
    Map<String, dynamic> ex(String name, {String? reps, int? secs}) =>
        {'exerciseId': name, 'exerciseName': name, 'sets': 3, 'reps': ?reps, 'durationSeconds': ?secs};
    await _pump(
        tester,
        CustomTemplateDiff(
            intent: ToolIntent(
          id: 'tpl',
          type: 'create_custom_template',
          payload: {
            'name': 'Mix',
            'days': [
              {
                'dayName': 'A',
                'exercises': [
                  ex('Plank', reps: '10', secs: 45), ex('Rowing Machine', secs: 90), ex('Curl', reps: '12', secs: 40),
                  ex('Nobody Knows', secs: 20), ex('Curl'), ex('Sled Drag', reps: '2 km'), ex('Yoke Walk', reps: '15'), ex('Hollow Hold', reps: '25'),
                ],
              },
            ],
          },
          confirmationClass: ConfirmationClass.destructive,
          previewSummary: 'Mix',
          createdAt: DateTime.now(),
        )));
    for (final line in ['3 \u00d7 45s', '3 \u00d7 2 min', '3 \u00d7 12', '3 \u00d7 20s', '3 sets', '3 \u00d7 2000 m', '3 \u00d7 15 m', '3 \u00d7 25 sec']) {
      expect(find.textContaining(line, findRichText: true), findsOneWidget, reason: line);
    }
    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  testWidgets('a hold or run named another way: the card has the type the save will take, also after a new intent', (tester) async {
    final dir = (await tester.runAsync(() async {
      final d = await _seed();
      for (final (id, name, type) in [('L_p', 'Plank', 'timed'), ('L_r', 'Rowing Machine', 'cardio')]) {
        await HiveService.instance.exerciseBox.put(id, <String, dynamic>{'id': id, 'name': name, 'logging_type': type});
      }
      return d;
    }))!;
    ToolIntent intent(String id, int secs) => ToolIntent(
          id: 'tpl$secs',
          type: 'create_custom_template',
          payload: {
            'name': 'Mix',
            'days': [
              {'dayName': 'A', 'exercises': [{'exerciseId': id, 'exerciseName': 'My warm-up', 'sets': 3, 'durationSeconds': secs}]},
            ],
          },
          confirmationClass: ConfirmationClass.destructive,
          previewSummary: 'Mix',
          createdAt: DateTime.now(),
        );
    await _pump(tester, CustomTemplateDiff(intent: intent('L_p', 50)));
    expect(find.textContaining('My warm-up', findRichText: true), findsOneWidget);
    expect(find.textContaining('3 \u00d7 50s', findRichText: true), findsOneWidget);
    // A run after a hold: with the answers of the first card it would show 100 seconds.
    await _pump(tester, CustomTemplateDiff(intent: intent('L_r', 100)));
    expect(find.textContaining('3 \u00d7 2 min', findRichText: true), findsOneWidget);
    // One name, two exercises: each has its own type.
    final both = intent('L_p', 40);
    (((both.payload['days'] as List).first as Map)['exercises'] as List).add({'exerciseId': 'L_r', 'exerciseName': 'My warm-up', 'sets': 3, 'durationSeconds': 480});
    await _pump(tester, CustomTemplateDiff(intent: both));
    expect(find.textContaining('3 \u00d7 40s', findRichText: true), findsOneWidget);
    expect(find.textContaining('3 \u00d7 8 min', findRichText: true), findsOneWidget);
    await tester.runAsync(() => tearDownHiveForTests(dir));
  });

  // Seat C F3 (decision D-B kept): the template card shows the typed names;
  // the write stores the matched exercise, and the card says so.
  testWidgets('the template card says names are matched to the library on save',
      (tester) async {
    final dir = (await tester.runAsync(_seed))!;
    await _pump(
        tester,
        CustomTemplateDiff(
            intent: ToolIntent(
          id: 'tpl',
          type: 'create_custom_template',
          payload: {
            'name': 'Arms',
            'days': [
              {
                'dayName': 'A',
                'exercises': [
                  {'exerciseId': 'x', 'exerciseName': 'Press-up', 'sets': 3, 'reps': '10'},
                ],
              },
            ],
          },
          confirmationClass: ConfirmationClass.destructive,
          previewSummary: 'Arms',
          createdAt: DateTime.now(),
        )));
    expect(
        find.textContaining(
            'Each exercise is matched to your library when it is saved.'),
        findsOneWidget);
    await tester.runAsync(() => tearDownHiveForTests(dir));
  });
}
