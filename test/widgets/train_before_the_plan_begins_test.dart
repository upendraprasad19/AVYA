// OI-769: on the weekend before the first plan begins Train says when it does, and opens no rest sheet; on a rest day of
// the running plan the card is the one of before.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/screens/train/screen.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  // Before Hive: the font loader asks for a folder once, and complains when it is there.
  testWidgets('the fonts first', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Column(children: [
      for (final s in [
        AppTypography.h1, AppTypography.h2, AppTypography.h3, AppTypography.mono, AppTypography.monoXs,
        AppTypography.bodySm, AppTypography.body, AppTypography.numeric,
      ])
        Text('a', style: s),
    ])));
  });

  Directory? dir;
  tearDownAll(() async {
    resetTestClock();
    if (dir != null) await tearDownHiveForTests(dir!);
  });

  Future<void> show(WidgetTester tester, DateTime now) async {
    setTestClockTo(now);
    dir ??= await tester.runAsync(() async {
      final d = await setUpHiveForTests();
      final rows = jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List;
      await HiveService.instance.exerciseBox.putAll({
        for (final r in rows.whereType<Map>()) '${r['id'] ?? r['name']}': Map<String, dynamic>.from(r),
      });
      await WorkoutScheduleService.instance.generateAndSchedule(
          goal: 'lose_fat', equipment: 'basic_gym', daysPerWeek: 3, startDate: DateTime(2032, 7, 12), joinedOn: DateTime(2032, 7, 10));
      return d;
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1024, 2400);
    addTearDown(tester.view.reset);
    final c = ProviderContainer(overrides: [authUserIdTokenProvider.overrideWithValue('u')]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: TrainScreen())));
    await tester.pump();
    await tester.pump();
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  final next = find.textContaining('NEXT \u00B7 MON \u00B7 ', findRichText: true);
  final rest = find.textContaining('Recovery & mobility', findRichText: true);

  testWidgets('Saturday before it: the card names Monday, offers no START, and a tap opens nothing', (tester) async {
    await show(tester, DateTime(2032, 7, 10, 11));
    expect(next, findsOneWidget);
    expect(rest, findsNothing);
    expect(find.text('START'), findsNothing);
    await tester.tap(next, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BottomSheet), findsNothing);
    await leave(tester);
  });

  testWidgets('a rest day of the running plan: the card of before, and its sheet', (tester) async {
    await show(tester, DateTime(2032, 7, 13, 11));
    expect(next, findsNothing);
    expect(rest, findsWidgets);
    await tester.tap(rest.first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BottomSheet), findsOneWidget);
    await leave(tester);
  });
}
