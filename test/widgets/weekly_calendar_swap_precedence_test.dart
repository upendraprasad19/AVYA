// Spec §13 #3 / plan deviation D8 — DONE must win over the swapped-day glyph
// on the Home weekly-calendar strip. Behavioral (not source-grep): pumps the
// real widget over a seeded schedule row, so it fails if the precedence
// regresses even when the source still contains both branches in some order.
//
// HARNESS NOTE (GoogleFonts pitfall, root CLAUDE.md §4.9 "A widget test that
// mocks path_provider makes GoogleFonts fail LOUDLY"): the FIRST test below
// is a typography warmup that runs BEFORE setUpHiveForTests ever installs
// the path_provider mock (that mock is scoped to the group below, which has
// its own local setUp/tearDown). GoogleFonts caches per family+weight, so
// the warmup renders every family WeeklyCalendar's _buildIndicator uses
// (AppTypography.body — DM Sans w400 — and AppTypography.monoXs — mono w600).
//
// @Timeout + library (root CLAUDE.md §4.9 "carries a file-level annotation,
// no per-test override" class): the Hive seed below is real disk I/O escaped
// via tester.runAsync — if that ever regresses to a direct fake-async await,
// this bounds the hang to a failure instead of stalling the whole suite.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/widgets/weekly_calendar.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  testWidgets('typography warmup — GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('a', style: AppTypography.body),
          Text('b', style: AppTypography.monoXs),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    // Quiet-degrade expected — no exception escapes (path_provider mock is
    // NOT installed in this test).
    expect(find.text('a'), findsOneWidget);
  });

  group('WeeklyCalendar swap precedence (D8)', () {
    late Directory dir;

    setUp(() async {
      dir = await setUpHiveForTests();
    });

    tearDown(() async {
      await tearDownHiveForTests(dir);
    });

    testWidgets(
        'a completed AND swapped day shows the check AND the swap mark',
        (tester) async {
      final today = DateTime.now();
      final todayKey = istDateStr(today);
      await tester.runAsync(() => HiveService.instance.workoutBox.put(
            'schedule_$todayKey',
            {
              'date': todayKey,
              'type': 'workout',
              'workout_name': 'Pull + Core',
              'status': 'completed',
              'is_swapped': true,
              'original_date': todayKey,
              'exercises': <Map<String, dynamic>>[],
            },
          ));

      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: WeeklyCalendar())),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.byKey(ValueKey('swap_mark_$todayKey')), findsOneWidget);
      expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
      expect(find.text('\u{1F504}'), findsNothing);
    });

    // Founder 2026-12-08 (diagnose 7eebe2): the swap is a gold corner mark and
    // the day keeps its own symbol; the system emoji is gone.
    testWidgets(
        'a planned swapped day keeps its dumbbell and gets the gold corner mark',
        (tester) async {
      final today = DateTime.now();
      final todayKey = istDateStr(today);
      await tester.runAsync(() => HiveService.instance.workoutBox.put(
            'schedule_$todayKey',
            {
              'date': todayKey,
              'type': 'workout',
              'workout_name': 'Legs + Core',
              'status': 'planned',
              'is_swapped': true,
              'original_date': todayKey,
              'exercises': <Map<String, dynamic>>[],
            },
          ));

      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: WeeklyCalendar())),
      ));
      await tester.pumpAndSettle();

      final mark = find.byKey(ValueKey('swap_mark_$todayKey'));
      expect(mark, findsOneWidget);
      final icon = tester.widget<Icon>(mark);
      expect(icon.icon, Icons.swap_horiz);
      expect(icon.color, AppColors.accent);
      expect(find.text('\u{1F504}'), findsNothing);
      // The day's own symbol is still drawn, in the same cell as the mark.
      final cell = find.ancestor(of: mark, matching: find.byType(Expanded));
      expect(
          find.descendant(of: cell, matching: find.byIcon(Icons.fitness_center)),
          findsOneWidget);
      // The mark sits in the cell's top-right corner, right of the day number.
      final number = find.descendant(of: cell, matching: find.text('${today.day}'));
      expect(tester.getCenter(mark).dx, greaterThan(tester.getCenter(number).dx));
      expect(tester.getCenter(mark).dy, lessThan(tester.getCenter(number).dy));
    });

    testWidgets('a swapped rest day keeps its dash and gets the mark',
        (tester) async {
      final today = DateTime.now();
      final todayKey = istDateStr(today);
      await tester.runAsync(() => HiveService.instance.workoutBox.put(
            'schedule_$todayKey',
            {
              'date': todayKey,
              'type': 'rest',
              'workout_name': 'Rest Day',
              'status': 'planned',
              'is_swapped': true,
              'original_date': todayKey,
            },
          ));

      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: Scaffold(body: WeeklyCalendar())),
      ));
      await tester.pumpAndSettle();

      final mark = find.byKey(ValueKey('swap_mark_$todayKey'));
      expect(mark, findsOneWidget);
      final cell = find.ancestor(of: mark, matching: find.byType(Expanded));
      expect(find.descendant(of: cell, matching: find.text('\u2014')),
          findsOneWidget);
    });

    testWidgets('the mark does not move the day number off the cell centre',
        (tester) async {
      final today = DateTime.now();
      final todayKey = istDateStr(today);
      Future<double> numberCentre(bool swapped) async {
        await tester.runAsync(() => HiveService.instance.workoutBox.put(
              'schedule_$todayKey',
              {
                'date': todayKey,
                'type': 'workout',
                'workout_name': 'Legs',
                'status': 'planned',
                if (swapped) 'is_swapped': true,
                if (swapped) 'original_date': todayKey,
                'exercises': <Map<String, dynamic>>[],
              },
            ));
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          child: const MaterialApp(home: Scaffold(body: WeeklyCalendar())),
        ));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.swap_horiz),
            swapped ? findsOneWidget : findsNothing);
        final cell = find.byType(Expanded).at(today.weekday - 1);
        final number =
            find.descendant(of: cell, matching: find.text('${today.day}'));
        final rect = tester.getRect(cell);
        expect(tester.getCenter(number).dx, closeTo(rect.center.dx, 2.5));
        return tester.getCenter(number).dx;
      }

      final plain = await numberCentre(false);
      final moved = await numberCentre(true);
      expect(moved, plain);
    });
  });
}
