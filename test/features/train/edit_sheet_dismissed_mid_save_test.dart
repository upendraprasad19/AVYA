// OI-538 Landing 4e-i-b2a-i (plan "4e-i-b2a-i" v5 C, round 4 P1): an edit
// sheet dismissed while its save runs still refreshes the PR list (and the
// device PR rule that watches it). The sheet's `ref` throws once the State is
// disposed (`_assertNotDisposed`, release builds too), so `_save` invalidates
// through the container it captured before its first await.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/widgets/edit_workout_log_sheet.dart';

import '../../helpers/hive_test_setup.dart';
import 'log_exercise/card_harness.dart';

int _prBuilds = 0;

class _CountingPRs extends AllExercisePRsNotifier {
  @override
  List<ExercisePR> build() {
    _prBuilds++;
    return const [];
  }
}

int _todayBuilds = 0;

/// Counts rebuilds of Home's today card (the dismissed save refreshes it
/// through the captured container too; B-pass N45).
class _CountingToday extends TodayWorkoutNotifier {
  @override
  Map<String, dynamic>? build() {
    _todayBuilds++;
    return null;
  }
}

final _day = DateTime(2026, 10, 20, 9);

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('dismissed mid-save: the save lands, nothing throws, and the PR '
      'list is invalidated', (tester) async {
    await ensureHive(tester);
    await tester.runAsync(() async {
      await HiveService.instance.workoutBox.clear();
      final r = await WorkoutWriteService.instance.logExercise(
          date: _day,
          exerciseName: 'Bench Press',
          sets: const [ExerciseSet(weightKg: 60, reps: 5)],
          source: WriteSource.activeWorkout);
      expect(r.success, isTrue, reason: r.errorMessage);
    });

    _prBuilds = 0;
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
      todayWorkoutProvider.overrideWith(_CountingToday.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    c.listen(todayWorkoutProvider, (_, _) {});
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
    ));
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
              body:
                  SingleChildScrollView(child: EditWorkoutLogSheet(date: _day)),
            ))));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final buildsBefore = _prBuilds;
    final todayBefore = _todayBuilds;

    final gate = Completer<void>();
    EditWorkoutLogSheet.debugSaveGate = gate;
    addTearDown(() => EditWorkoutLogSheet.debugSaveGate = null);

    // The tap runs in the real zone (the save's Hive I/O needs it); `_save`
    // then waits on the gate.
    await tester.runAsync(() async {
      await tester.tap(find.text('SAVE CHANGES'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    // The user swipes the sheet away while the save waits.
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EditWorkoutLogSheet), findsNothing,
        reason: 'the sheet State is disposed');

    await tester.runAsync(() async => gate.complete());
    await pumpUntilRealIoDone(tester, () {
      c.read(allExercisePRsProvider);
      return _prBuilds > buildsBefore;
    }, what: 'the PR list invalidated after the dismissed save');

    c.read(todayWorkoutProvider);
    expect(_todayBuilds, greaterThan(todayBefore),
        reason: 'Home\'s today card refreshed after the dismissed save');
    expect(tester.takeException(), isNull,
        reason: 'no "ref after unmount" StateError');
    final row = HiveService.instance.workoutBox
        .get(WorkoutWriteService.exlogKey(_day, 'Bench Press')) as Map;
    expect(row['edited_at'], isNotNull, reason: 'the save itself landed');
  });
}
