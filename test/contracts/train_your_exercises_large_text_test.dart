// OI-715: the YOUR EXERCISES chip strip of the REAL Train screen with large
// system text on a 320-wide phone: the strip grows with the text, so the second
// line of a chip (DRAFT / PENDING / APPROVED) is never cut. The strip is a
// method of the screen's state, so only the screen draws it.
//
// ORDER LOAD-BEARING (root CLAUDE.md 4.9): the first test renders the fonts
// before any Hive set-up mocks path_provider. Other rows of this screen may
// overflow at this width in the test font (the PR card's empty line, OI-716):
// only the reports of the strip's own files are asserted.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/screens/train/screen.dart';

import '../features/train/log_exercise/card_harness.dart';
import '../helpers/large_text.dart';

Future<void> _seed(WidgetTester tester) async {
  await ensureHive(tester);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 12);
  final monday = today.subtract(Duration(days: today.weekday - 1));
  await tester.runAsync(() async {
    final wb = HiveService.instance.workoutBox;
    await wb.clear();
    await HiveService.instance.customBox.clear();
    await HiveService.instance.customBox.put('custom_exercise_1700000000000', {
      'name': 'Cable Crunch',
      'submitted_to_library': false,
      'approved_for_library': false,
    });
    await HiveService.instance.userBox
        .put('plan_start_date', istDateStr(monday));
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

void main() {
  testWidgets('fonts first', (tester) async {
    await renderFontsFirst(tester);
  });

  tearDownAll(closeHive);

  testWidgets(
      'large text on a 320-wide phone: a YOUR EXERCISES chip is whole inside its strip (scale 1.3)',
      (tester) async {
    await _seed(tester);
    useLargeTextPhone(tester, textScale: 1.3);
    final router = GoRouter(
      initialLocation: '/train',
      routes: [GoRoute(path: '/train', builder: (_, _) => const TrainScreen())],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [authUserIdTokenProvider.overrideWithValue('u')],
    );
    addTearDown(container.dispose);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pump();
      await tester.pump();
    });
    final more = await collectOverflows(() async {
      try {
        await tester.scrollUntilVisible(find.text('Cable Crunch'), 300,
            scrollable: find.byType(Scrollable).first, maxScrolls: 80);
      } finally {
        await tester.pump();
      }
    });
    final mine = reportsIn([...reports, ...more],
        ['collapsible_section.dart', 'your_exercises_section.dart']);
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    expect(mine, isEmpty, reason: mine.join('\n'));
    final name = find.text('Cable Crunch');
    final status = find.text('DRAFT');
    expect(name, findsOneWidget, reason: 'the exercise is still there');
    expect(status, findsOneWidget, reason: 'its status is still there');
    final strip = tester.getRect(find
        .ancestor(of: name, matching: find.byType(ListView))
        .first);
    expect(tester.getBottomRight(status).dy,
        lessThanOrEqualTo(strip.bottom + 0.5),
        reason: 'the second line of the chip is not cut by the strip');
    expect(tester.getBottomRight(name).dx, lessThanOrEqualTo(320));
    await tester.pumpWidget(const SizedBox());
  });
}
