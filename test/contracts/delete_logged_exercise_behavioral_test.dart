// O7 of the web check: a logged exercise can be deleted in the edit sheet
// (`WorkoutWriteService.deleteLog` had no caller). From the tap to the box, the
// queue for the cloud and the readers. Plan docs/plans/web-check-coach-food-home.md, B.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_exlog_deletes.dart';
import 'package:icanbefitter/core/services/sync/exlog_restore_rules.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/widgets/edit_workout_log_sheet.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';

import 'package:icanbefitter/features/train/providers/train_provider.dart'
    show ActiveWorkoutData, ActiveWorkoutNotifier, activeWorkoutProvider;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import '../features/train/log_exercise/card_harness.dart';
import '../helpers/hive_test_setup.dart';

int _prBuilds = 0;

int _told = 0;

/// A running workout: is it told that a log went?
class _Running extends ActiveWorkoutNotifier {
  @override
  ActiveWorkoutData build() => const ActiveWorkoutData();
  @override
  void dropDeletedChatLogs() => _told++;
}

class _CountingPRs extends AllExercisePRsNotifier {
  @override
  List<ExercisePR> build() {
    _prBuilds++;
    return const [];
  }
}

final _day = DateTime(2026, 10, 20, 9);
const _key = '2026-10-20';
String _log(String name) => WorkoutWriteService.exlogKey(_day, name);
Finder _bin(String name) => find.byKey(ValueKey('delete_log_${_log(name)}'));

void main() {
  tearDownAll(closeHive);
  tearDown(() => EditWorkoutLogSheet.debugSaveGate = null);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  Future<void> log(String name, {double kg = 40}) async {
    final run = name == 'Run';
    final r = await WorkoutWriteService.instance.logExercise(
        date: _day,
        exerciseName: name,
        loggingTypeHint: run ? 'cardio' : null,
        sets: [
          run
              ? const ExerciseSet(weightKg: 0, reps: 0, durationSec: 1200)
              : ExerciseSet(weightKg: kg, reps: 8),
        ],
        source: WriteSource.aiCoach);
    expect(r.success, isTrue, reason: r.errorMessage);
  }

  Future<void> open(WidgetTester tester, List<String> names,
      {double scale = 1}) async {
    await ensureHive(tester);
    await tester.runAsync(() async {
      await HiveService.instance.workoutBox.clear();
      await HiveService.instance.userBox.delete('pending_exlog_deletes');
      await HiveService.instance.workoutBox.put('schedule_$_key', {
        'date': _key,
        'type': 'workout',
        'status': 'completed',
        'exercises': const [],
      });
      for (final n in names) {
        await log(n);
        // As after its first push: the cloud holds this row.
        final row = Map<String, dynamic>.from(
            HiveService.instance.workoutBox.get(_log(n)) as Map)
          ..remove(kExlogCloudUnread);
        await HiveService.instance.workoutBox.put(_log(n), row);
      }
    });
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
      activeWorkoutProvider.overrideWith(_Running.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    c.read(activeWorkoutProvider);
    _told = 0;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: EditWorkoutLogSheet(date: _day)),
      ),
    ));
    await tester.pump();
  }

  /// Both taps in the real zone: the delete goes on where its own tap began,
  /// and its disk work needs real time.
  Future<void> confirm(WidgetTester tester, String name) async {
    await tester.runAsync(() async => tester.tap(_bin(name)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('delete_log_confirm')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await pumpUntilRealIoDone(
        tester,
        () =>
            _bin(name).evaluate().isEmpty ||
            tester.widget<IconButton>(_bin(name)).onPressed != null,
        what: 'the delete of $name');
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('delete: gone here, queued for the cloud, the others and what '
      'was typed there stay', (tester) async {
    await open(tester, ['Bench Press', 'Barbell Bent Over Row']);
    await tester.enterText(find.byType(TextField).last, '12');
    final builds = _prBuilds;
    await confirm(tester, 'Bench Press');

    final box = HiveService.instance.workoutBox;
    expect(box.get(_log('Bench Press')), isNull);
    expect(box.get('exercise_log_index_$_key'), [_log('Barbell Bent Over Row')]);
    expect(box.keys.where((k) => '$k'.startsWith('undo_')), isEmpty);
    expect([for (final d in PendingExlogDeletes.read()) d['exercise_id']],
        ['Bench Press']);
    expect((box.get('schedule_$_key') as Map)['status'], 'completed');
    expect(find.text('Bench Press'), findsNothing);
    expect(find.text('Barbell Bent Over Row'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(_prBuilds, greaterThan(builds));
    expect(_told, 1);
    expect(tester.takeException(), isNull);
  });

  // Diagnose f07d3b: the box holds minutes and its column said seconds.
  testWidgets('a run: the box holds minutes and says so', (tester) async {
    await open(tester, ['Run']);
    expect(find.text('20'), findsOneWidget);
    expect(find.text('MINUTES'), findsOneWidget);
    expect(find.text('DIST (KM)'), findsOneWidget);
  });

  testWidgets('"Keep it" keeps it', (tester) async {
    await open(tester, ['Bench Press', 'Plank']);
    await tester.tap(_bin('Bench Press'));
    await tester.pumpAndSettle();
    expect(find.text('All its sets are removed from this day.'), findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(HiveService.instance.workoutBox.get(_log('Bench Press')), isNotNull);
    expect(PendingExlogDeletes.read(), isEmpty);
    expect(tester.widget<IconButton>(_bin('Bench Press')).onPressed, isNotNull);
  });

  testWidgets('the last exercise: said before, and an empty day is read by '
      'the receipt; logged again it is there', (tester) async {
    await open(tester, ['Bench Press']);
    await tester.tap(_bin('Bench Press'));
    await tester.pumpAndSettle();
    expect(find.textContaining('a day marked as done stays done'),
        findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    await confirm(tester, 'Bench Press');
    expect(find.text('No exercise logs for this day'), findsOneWidget);
    expect(WorkoutRepository.instance.getExerciseLogsForDate(_day), isEmpty);
    expect(
        () => WorkoutReceiptData.fromExerciseLogs(_day),
        returnsNormally);
    await tester.runAsync(() => log('Bench Press', kg: 60));
    final again = HiveService.instance.workoutBox.get(_log('Bench Press')) as Map;
    expect((again['sets'] as List).length, 1, reason: 'the old set is gone');
  });

  testWidgets('no delete while SAVE runs', (tester) async {
    await open(tester, ['Bench Press', 'Plank']);
    final gate = Completer<void>();
    EditWorkoutLogSheet.debugSaveGate = gate;
    await tester.runAsync(() async => tester.tap(find.text('SAVE CHANGES')));
    await tester.pump();
    expect(tester.widget<IconButton>(_bin('Bench Press')).onPressed, isNull);
    await tester.runAsync(() async {
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
  });

  // Code review F3: the key of a log is the same for every account.
  testWidgets('another account by the time of the answer: its log stays',
      (tester) async {
    await open(tester, ['Bench Press']);
    await tester.runAsync(() async => tester.tap(_bin('Bench Press')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await HiveUserSession.openForUser('7a1b2c3d-1111-2222-3333-444444444444');
      await log('Bench Press');
      await tester.tap(find.byKey(const Key('delete_log_confirm')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump(const Duration(seconds: 1));
    expect(HiveService.instance.workoutBox.get(_log('Bench Press')), isNotNull);
    await tester.runAsync(() => HiveUserSession.openForUser(kTestUserId));
  });

  testWidgets('no SAVE while a delete runs', (tester) async {
    await open(tester, ['Bench Press']);
    await tester.tap(_bin('Bench Press'));
    await tester.pumpAndSettle();
    final save = find.ancestor(
        of: find.text('SAVE CHANGES'), matching: find.byType(WardButton));
    expect(tester.widget<WardButton>(save).onPressed, isNull);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
  });

  testWidgets('a log that is gone already: said, and the row stays',
      (tester) async {
    await open(tester, ['Bench Press', 'Plank']);
    await tester.runAsync(
        () => HiveService.instance.workoutBox.delete(_log('Bench Press')));
    await confirm(tester, 'Bench Press');
    expect(find.text('Could not delete Bench Press. Please try again.'),
        findsOneWidget);
    expect(find.text('Bench Press'), findsOneWidget);
  });

  testWidgets('large text: nothing spills over, and the button is 48 wide',
      (tester) async {
    await open(tester, ['Barbell Bent Over Row', 'Plank'], scale: 2);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(_bin('Plank')).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(_bin('Plank'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
