// First month, piece 1a (plan docs/plans/2026-12-28-first-month-1a-share-card.md):
// the share card lists records RAISED (never a first-ever lift), never prints
// zero kilos for bodyweight work, and keeps the share button in view.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../sync/sync_domain_skip_harness.dart';

final _day1 = DateTime.utc(2031, 3, 3);
final _day2 = DateTime.utc(2031, 3, 5);

Future<String> _log(DateTime date, double kg) async {
  final res = await WorkoutWriteService.instance.logExercise(
    date: date,
    exerciseName: 'Deadlift',
    sets: [ExerciseSet(weightKg: kg, reps: 5)],
    source: WriteSource.activeWorkout,
  );
  expect(res.success, isTrue);
  // A row written in the provider's build millisecond is not decided yet.
  await Future<void>.delayed(const Duration(milliseconds: 5));
  return res.logKey!;
}

({DevicePrFlags flags, List<String> prs}) _receipt(DateTime date) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.invalidate(allExercisePRsProvider);
  final flags = c.read(devicePrFlagsProvider);
  final data = WorkoutReceiptData.fromExerciseLogs(date, prFlags: flags)!;
  return (flags: flags, prs: data.prs);
}

WorkoutReceiptData _data(List<ReceiptExercise> exercises, {double kg = 0}) =>
    WorkoutReceiptData(
      date: _day1,
      workoutName: 'Push Day',
      exercises: exercises,
      totalVolumeKg: kg,
      totalSets: 3,
      tagline: 'x',
    );

ReceiptExercise _ex(String type, {int reps = 0, int seconds = 0, double km = 0}) =>
    ReceiptExercise(
      name: type,
      loggingType: type,
      sets: 3,
      totalReps: reps,
      totalDurationSeconds: seconds,
      totalDistanceKm: km,
    );

void main() {
  group('records on the card', () {
    final h = SyncHarness();
    setUp(() async {
      await h.setUp();
      h.server.clear();
    });
    tearDown(() => h.tearDown());

    test('a first-ever lift is not listed; raising it later is', () async {
      final first = await _log(_day1, 100);
      final a = _receipt(_day1);
      expect(a.flags.byKey[first]!.isPr, isTrue,
          reason: 'still a PR by the app rule, only not on the card');
      expect(a.prs, isEmpty);

      await _log(_day2, 110);
      expect(_receipt(_day2).prs, ['Deadlift — 110 kg']);
    });

    test('a dated row that only ties an undated best is not listed', () async {
      final box = HiveService.instance.workoutBox;
      await box.put('exlog_undated_deadlift', {
        'exercise_name': 'Deadlift',
        'logging_type': 'weight_reps',
        'weight_kg': 100.0,
        'reps_completed': 5,
        'updated_at_ms': 1,
        'sets': [
          {'weight_kg': 100.0, 'reps': 5},
        ],
      });
      final key = await _log(_day2, 100);
      final r = _receipt(_day2);
      expect(r.flags.byKey[key]!.isPr, isTrue);
      expect(r.flags.byKey[key]!.beaten, isFalse);
      expect(r.prs, isEmpty);
    });
  });

  group('the first summary box', () {
    ({String value, String label})? stat(List<ReceiptExercise> e,
            {double kg = 0}) =>
        _data(e, kg: kg).headlineStat;

    test('kilos, else reps, else time, else nothing', () {
      expect(stat([_ex('weight_reps', reps: 10)], kg: 800),
          (value: '800 kg', label: 'VOLUME'));
      expect(stat([_ex('bodyweight_reps', reps: 36)]),
          (value: '36', label: 'REPS'));
      expect(stat([_ex('timed', seconds: 90)]), (value: '1m 30s', label: 'TIME'));
      expect(
          stat([_ex('timed', seconds: 60), _ex('cardio', seconds: 600)]),
          (value: '11m', label: 'TIME'));
      expect(stat([_ex('distance', reps: 40, seconds: 45)]),
          (value: '45s', label: 'TIME'));
      expect(stat([_ex('distance', km: 0.04, reps: 40)]), isNull);
    });
  });

  group('no zero kilos', () {
    testWidgets('set chips with no weight', (tester) async {
      for (final type in ['weight_reps', 'weighted_bodyweight']) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: WardSetChips(
              loggingType: type,
              perSetBreakdown: const [WardSetChip(reps: 12)],
            ),
          ),
        ));
        expect(find.text('× 12 reps'), findsOneWidget, reason: type);
        expect(find.textContaining('0 kg'), findsNothing, reason: type);
      }
    });

    test('the one-line detail of a weighted bodyweight move', () {
      expect(
          WorkoutReceiptCard.exerciseDetail(
              _ex('weighted_bodyweight', reps: 24)),
          '3 sets · 24 reps');
    });

    testWidgets('a bodyweight card shows total reps', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WorkoutReceiptCard(
              repaintKey: GlobalKey(),
              data: _data([_ex('bodyweight_reps', reps: 36)]),
            ),
          ),
        ),
      ));
      expect(find.text('36'), findsOneWidget);
      expect(find.text('REPS'), findsOneWidget);
      expect(find.text('VOLUME'), findsNothing);
      expect(find.textContaining('0 kg'), findsNothing);
    });

    testWidgets("Home's done card prints no kilo line at zero", (tester) async {
      Future<void> pump(double kg) => tester.pumpWidget(MaterialApp(
            home: Scaffold(
              body: TodayWorkoutCard(
                workoutName: 'PUSH',
                isDone: true,
                totalVolumeKg: kg,
                onStart: () {},
              ),
            ),
          ));
      await pump(0);
      expect(find.textContaining('kg vol'), findsNothing);
      await pump(820);
      expect(find.text('820 kg vol'), findsOneWidget);
    });
  });

  testWidgets('a long workout keeps the share button in view', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final data = _data([
      for (var i = 0; i < 12; i++)
        ReceiptExercise(
            name: 'Move $i',
            loggingType: 'weight_reps',
            sets: 3,
            totalReps: 30,
            maxWeightKg: 40),
    ], kg: 1200);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => WorkoutReceiptSheet.show(context, data),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('DISPATCH TO INSTAGRAM / WHATSAPP').hitTestable(),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
