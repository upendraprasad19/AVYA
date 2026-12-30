// The founder's web check of 2026-12-30: one test per screen fix (docs/plans/web-check-screens.md).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/onboarding/screens/plan_screen.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/widgets/captains_log/captains_log_entry_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/home/widgets/day_detail_sheet.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_safety.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_sheet.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

Map<String, dynamic> _profile(String? goal, int kcal, {num? tdee = 2688}) => {
      'primary_goal': goal,
      'tdee': tdee,
      'daily_calories': kcal,
      'protein_grams': 140,
      'carb_grams': 200,
      'fat_grams': 60,
    };

void main() {
  late Directory dir;
  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));

  group('the burn card names the target, and a reason only when it is true', () {
    PlannedTarget? of(String? goal, int kcal, {num? tdee = 2688}) =>
        plannedTargetOf(_profile(goal, kcal, tdee: tdee));

    test('by goal', () {
      expect(of('lose_fat', 2091), (kcal: 2091, direction: -1));
      expect(of('build_muscle', 3000), (kcal: 3000, direction: 1));
      expect(of('strength', 2900), (kcal: 2900, direction: 1));
      expect(of('general_fitness', 2688), (kcal: 2688, direction: 0));
      expect(of('recompose', 2500), (kcal: 2500, direction: 0));
      expect(of('nonsense', 2500), (kcal: 2500, direction: 0));
      expect(of(null, 2500), (kcal: 2500, direction: 0));
    });

    test('a floor above the burn claims no reason', () {
      expect(of('lose_fat', 1500, tdee: 1280)!.direction, 0);
      // under the burn, but not under the rounded number on screen
      expect(of('lose_fat', 1500, tdee: 1540)!.direction, 0);
      expect(of('lose_fat', 1500, tdee: null)!.direction, 0);
    });

    test('nothing readable, no target', () {
      expect(plannedTargetOf({'primary_goal': 'lose_fat'}), isNull);
    });

    test('the sentence', () {
      expect(
          CaptainsLogCopy.burnPlanned(2700, target: 2091, direction: -1),
          'For now the app plans with about 2,700 kcal a day (an estimate). '
          'Your target is 2,091, lower so that you lose weight.');
      expect(CaptainsLogCopy.burnPlanned(2700, target: 2700),
          endsWith('Your target is 2,700.'));
    });
  });

  group('a day before joining is no rest day', () {
    final row = {
      'date': '2031-03-10',
      'type': 'rest',
      'status': 'rest',
      'reason': 'pre_onboarding',
      'workout_name': 'Joined later',
    };

    test('named so wherever a day title is read', () {
      expect(DaySwapCopy.titleOf(row), 'Joined later');
      expect(DaySwapCopy.titleOf({...row, 'reason': null}), DaySwapCopy.restDay);
      expect(DaySwapCopy.isJoinedLater({...row, 'status': 'completed'}), isFalse);
    });

    test('the Workout list is told', () {
      final day = workoutDayDataFromScheduleRow(row,
          w: 1, finisherContext: const FinisherShowContext({}));
      expect(day.joinedLater, isTrue);
      expect(day.isRest, isTrue);
    });
  });

  testWidgets('a set without weight carries no stray times sign', (tester) async {
    for (final type in ['weight_reps', 'bodyweight_reps', 'weighted_bodyweight']) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: WardSetChips(
                  loggingType: type,
                  perSetBreakdown: const [WardSetChip(reps: 15)]))));
      expect(find.text('15 reps'), findsOneWidget, reason: type);
    }
  });

  testWidgets('Home\'s day sheet says joined later', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DayDetailSheet(date: DateTime(2031, 3, 10), schedule: const {
      'type': 'rest',
      'status': 'rest',
      'reason': 'pre_onboarding',
    }))));
    expect(find.text('JOINED LATER'), findsOneWidget);
    expect(find.text(DaySwapCopy.joinedLaterWhy), findsOneWidget);
    expect(find.text('Rest & Recovery'), findsNothing);
  });

  testWidgets('the workout card actions stand on a solid panel', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: WorkoutReceiptSheet(
                receiptData: WorkoutReceiptData(
                    date: DateTime(2031, 3, 10),
                    workoutName: 'LEGS',
                    exercises: const [],
                    totalVolumeKg: 0,
                    totalSets: 0,
                    tagline: '')))));
    for (final label in ['AMEND LOG', 'DISMISS']) {
      final panel = find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).color == AppColors.bgRaise));
      expect(panel, findsOneWidget, reason: label);
    }
    expect(tester.getSize(find.ancestor(of: find.text('DISMISS'), matching: find.byType(GestureDetector)).first).height,
        greaterThanOrEqualTo(48));
  });

  testWidgets('the card actions fit a short narrow phone at large text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reports = await collectOverflows(() => tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(3)),
            child: child!),
        home: Scaffold(
            body: WorkoutReceiptSheet(
                receiptData: WorkoutReceiptData(
                    date: DateTime(2031, 3, 10),
                    workoutName: 'LEGS',
                    exercises: const [],
                    totalVolumeKg: 0,
                    totalSets: 0,
                    tagline: ''))))));
    expect(reportsIn(reports, ['workout_receipt_sheet']), isEmpty);
    expect(tester.getSize(find.ancestor(of: find.text('DISMISS'), matching: find.byType(GestureDetector)).first).width,
        greaterThan(250));
  });

  testWidgets('the plan screen says what is free and what is PRO',
      (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: PlanScreen(data: {'days_per_week': 6}))));
    await tester.pump();
    expect(find.text('FREE'), findsOneWidget);
    expect(find.text('PRO'), findsNWidgets(3));
    expect(find.text(WardroomCopy.planLongHaulTitle), findsOneWidget);
    expect(find.text(WardroomCopy.planWhatIsFree), findsOneWidget);
    // the step rule takes the width: READY ends at the content's right edge (800 - 22)
    expect(tester.getTopRight(find.text('READY')).dx, closeTo(778, 1));
    expect(tester.getTopLeft(find.text('START')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('FOUNDATION')).dy));
  });

  testWidgets('no phase name is cut on a narrow phone at large text',
      (tester) async {
    // All three of the app's families: the test font is wider than any of them.
    await tester.runAsync(() async {
      for (final (family, file) in [
        (AppTypography.fraunces, 'Fraunces'),
        (AppTypography.dmSans, 'DMSans'),
        (AppTypography.jetBrainsMono, 'JetBrainsMono'),
      ]) {
        final loader = FontLoader(family);
        for (final face in Directory('assets/fonts')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.contains('$file-') && f.path.endsWith('.ttf'))) {
          loader.addFont(face.readAsBytes().then(ByteData.sublistView));
        }
        await loader.load();
      }
    });
    for (final scale in [1.3, 2.0]) {
      useLargeTextPhone(tester, textScale: scale, height: 3000);
      await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          child: const MaterialApp(home: PlanScreen(data: {'days_per_week': 6}))));
      await tester.pump();
      for (final name in ['FOUNDATION', 'CAPACITY', 'CONVERGE', WardroomCopy.planLongHaulTitle]) {
        expect(
            tester.renderObject<RenderParagraph>(find.descendant(
                of: find.text(name), matching: find.byType(RichText))).didExceedMaxLines,
            isFalse,
            reason: '$name at $scale');
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the coming burn bar says what it counts towards', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CaptainsLogEntryCard(
                entry: dailyBurnEntry(_burnSoFar, floorKcal: 1200)!))));
    expect(find.text(CaptainsLogCopy.burnBarHeading), findsOneWidget);
  });
}

const DailyBurn _burnSoFar = (
  state: DailyBurnState.needsMore,
  confidence: FactConfidence.notEnoughData,
  kcal: null,
  errorKcal: null,
  kcalAsLogged: null,
  kgPerWeek: null,
  foodDays: 13,
  weighInDays: 8,
  windowDays: 56,
  asOfKey: '2031-03-10',
  lowDaysWiden: false,
  weekendsThin: false,
  missing: DailyBurnGap.foodDays,
);
