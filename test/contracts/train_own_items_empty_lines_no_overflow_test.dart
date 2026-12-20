// OI-714 (diagnose 4d9a2f): the Train tab's two empty helper lines, on the
// REAL `TrainScreen`:
//   under YOUR EXERCISES  "No custom exercises yet — tap + CREATE to add one."
//   under MY TEMPLATES    "No templates yet — tap + CREATE to build one."
// Each was a `Row` of three `Text`s, which cannot wrap. Both sections are
// methods on the screen's state, so they can only be drawn by the screen.
//
// THE CELLS are the ones MEASURED on the commit before the fix (419fd866c),
// where these lines overflow and nothing else on the screen does (test font:
// every glyph a square of the font size; the sentences are 50 and 45 glyphs;
// the line has the width minus 44 px):
//   560 px x1.0   exercises 84 px over, templates 24 px over
//   700 px x1.3   exercises 124 px over, templates 46 px over
//   800 px x1.3   exercises 24 px over
//
// WHAT A GREEN RUN DOES NOT SAY. These cells are wider than a phone because
// the test font is about twice as wide as DM Sans. At 412 px and 320 px a
// third row of this screen overflows in the test font, the PR card's empty
// line (OI-716), so this file is not a claim that the Train screen has no
// overflow at a phone's width.
//
// The screen runs under a small GoRouter because the templates action
// navigates (`context.go('/train/template-builder')`).
//
// ORDER LOAD-BEARING (root CLAUDE.md 4.9): the first test renders the fonts
// before any Hive set-up mocks path_provider.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/screens/train/screen.dart';
import 'package:icanbefitter/features/train/widgets/create_custom_exercise_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../features/train/log_exercise/card_harness.dart';
import '../helpers/paragraph_line.dart';

const _exercises = 'No custom exercises yet — tap + CREATE to add one.';
const _templates = 'No templates yet — tap + CREATE to build one.';
const _action = '+ CREATE';
const _marker = 'TEMPLATE BUILDER (test marker)';

Future<void> _seedPlan(WidgetTester tester) async {
  await ensureHive(tester);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 12);
  final monday = today.subtract(Duration(days: today.weekday - 1));
  await tester.runAsync(() async {
    final wb = HiveService.instance.workoutBox;
    await wb.clear();
    // No exercise and no template of the user's own.
    await HiveService.instance.customBox.clear();
    await HiveService.instance.userBox.put(
      'plan_start_date',
      istDateStr(monday),
    );
    await HiveService.instance.userBox.put('profile', {
      'primary_goal': 'lose_fat',
      'injuries': ['none'],
    });
    await wb.put('current_plan', {'focus': 'Test focus', 'name': 'Foundation'});
    for (var i = 0; i < 7; i++) {
      final d = monday.add(Duration(days: i));
      final isToday = istDateStr(d) == istDateStr(today);
      await wb.put('schedule_${istDateStr(d)}', {
        'date': istDateStr(d),
        'week': 1,
        'day_of_week': i,
        'type': isToday ? 'workout' : 'rest',
        'workout_name': isToday ? 'Upper' : 'Rest Day',
        'workout_focus': 'Push',
        'status': 'planned',
        'exercises': isToday
            ? [
                {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8'},
              ]
            : <Map<String, dynamic>>[],
      });
    }
  });
}

Future<void> _pumpTrain(WidgetTester tester, double width, double scale) async {
  await _seedPlan(tester);
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 2400);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/train',
    routes: [
      GoRoute(
        path: '/train',
        builder: (_, _) => const TrainScreen(),
        routes: [
          GoRoute(
            path: 'template-builder',
            builder: (_, _) => const Scaffold(body: Text(_marker)),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer(
    overrides: [authUserIdTokenProvider.overrideWithValue('u')],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

ParagraphLine _line(WidgetTester tester, String sentence) =>
    ParagraphLine.of(tester, find.byType(TrainScreen), sentence);

void main() {
  testWidgets('fonts first', (tester) async {
    await renderFontsFirst(tester);
  });

  tearDownAll(closeHive);

  for (final (width, scale) in const [
    (560.0, 1.0),
    (700.0, 1.3),
    (800.0, 1.3),
  ]) {
    testWidgets('at $width px, text size x$scale nothing on the Train screen '
        'overflows and both helper lines are whole, inside the screen\'s '
        'padding', (tester) async {
      await _pumpTrain(tester, width, scale);
      expect(
        tester.takeException(),
        isNull,
        reason: 'before the fix these lines overflowed here, and only they',
      );
      const left = AppSpacing.screenPadding;
      final right = width - AppSpacing.screenPadding;
      for (final sentence in const [_exercises, _templates]) {
        final line = _line(tester, sentence);
        expect(line.rect.left, closeTo(left, 0.01), reason: sentence);
        expect(
          line.rect.right,
          lessThanOrEqualTo(right + 0.01),
          reason: sentence,
        );
        for (final b in line.inkBoxes(sentence)) {
          expect(b.left, greaterThanOrEqualTo(left - 0.01), reason: sentence);
          expect(b.right, lessThanOrEqualTo(right + 0.01), reason: sentence);
        }
        expect(line.lines(_action), 1, reason: sentence);
      }
      // Two header pills and no other widget with the action's words: the
      // words in the two lines are spans, not widgets.
      expect(find.text(_action), findsNWidgets(2));
      // Each section under its own title.
      expect(find.text('MY TEMPLATES'), findsOneWidget);
      expect(find.text('YOUR EXERCISES'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('MY TEMPLATES')).dy,
        lessThan(_line(tester, _templates).rect.top),
      );
      expect(
        _line(tester, _templates).rect.bottom,
        lessThan(tester.getTopLeft(find.text('YOUR EXERCISES')).dy),
      );
      expect(
        tester.getTopLeft(find.text('YOUR EXERCISES')).dy,
        lessThan(_line(tester, _exercises).rect.top),
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the words "+ CREATE" in the exercises line open the '
      'create-exercise sheet', (tester) async {
    await _pumpTrain(tester, 560, 1.0);
    await tester.tapAt(_line(tester, _exercises).box(_action).center);
    await tester.pumpAndSettle();
    expect(find.byType(CreateCustomExerciseSheet), findsOneWidget);
    expect(find.text(_marker), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the words "+ CREATE" in the templates line go to the template '
      'builder', (tester) async {
    await _pumpTrain(tester, 560, 1.0);
    expect(find.text(_marker), findsNothing);
    await tester.tapAt(_line(tester, _templates).box(_action).center);
    await tester.pumpAndSettle();
    expect(find.text(_marker), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the dim words of either line do nothing', (tester) async {
    await _pumpTrain(tester, 560, 1.0);
    for (final (sentence, lead) in const [
      (_exercises, 'No custom exercises yet — tap '),
      (_templates, 'No templates yet — tap '),
    ]) {
      await tester.tapAt(_line(tester, sentence).boxes(lead).first.center);
      await tester.pumpAndSettle();
    }
    expect(find.text(_marker), findsNothing);
    expect(find.byType(CreateCustomExerciseSheet), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('each header pill does what its line\'s action does', (
    tester,
  ) async {
    // Tree order: MY TEMPLATES is above YOUR EXERCISES.
    await _pumpTrain(tester, 560, 1.0);
    expect(
      find.byWidgetPredicate((w) => w is WardChip && w.label == _action),
      findsNWidgets(2),
    );
    await tester.tap(
      find.byWidgetPredicate((w) => w is WardChip && w.label == _action).last,
    );
    await tester.pumpAndSettle();
    expect(find.byType(CreateCustomExerciseSheet), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await _pumpTrain(tester, 560, 1.0);
    await tester.tap(
      find.byWidgetPredicate((w) => w is WardChip && w.label == _action).first,
    );
    await tester.pumpAndSettle();
    expect(find.text(_marker), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
