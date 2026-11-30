// Landing 2a (diagnose 7c2e91): `SwapService.swapExerciseInDay` and
// `shortenDay` dropped `upsertScheduled`'s result (a failed write came back as
// a swap / a shortened day) and edited a `moved` / `dropped` row, which is an
// audit record of a workout that lives on another day. Both now throw:
// `write_failed`, `workout_moved`. The coach's injury loop turns those into
// `not_applied` entries; its swap and shorten handlers into a sentence.
// ignore_for_file: invalid_use_of_visible_for_testing_member, deprecated_member_use
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/injury_swap_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';

import '../helpers/hive_test_setup.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  late Directory tempDir;
  late List<DateTime> writesSeen;

  final today = nowWall();
  String day(int offset) => istDateStr(today.add(Duration(days: offset)));

  Map<String, dynamic> ex(String id, String name) => <String, dynamic>{
        'exercise_id': id,
        'exercise_name': name,
        'logging_type': 'weight_reps',
        'sets': 4,
        'reps': '8-10',
        'rest_seconds': 120,
      };

  Future<void> seedDay(String date,
      {String status = 'planned', int exercises = 1}) {
    const names = ['Alpha Press', 'Delta Squat', 'Epsilon Row', 'Zeta Pull',
        'Eta Lunge', 'Theta Dip'];
    return HiveService.instance.workoutBox.put('schedule_$date', {
      'date': date,
      'type': 'workout',
      'workout_name': 'Push A',
      'status': status,
      if (status == 'moved') 'moved_to': day(6),
      if (status == 'dropped') 'dropped_via': 'ai_coach',
      'exercises': [
        for (var i = 0; i < exercises; i++) ex('ex_$i', names[i]),
      ],
    });
  }

  String stored(String date) =>
      jsonEncode(HiveService.instance.workoutBox.get('schedule_$date'));

  void failWritesOn(Set<String> dates) {
    WorkoutWriteService.debugUpsertScheduledResultForTests = (date, source) {
      writesSeen.add(date);
      return dates.contains(istDateStr(date))
          ? WriteResult.fail('forced write failure')
          : null;
    };
  }

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    SwapService.debugOnPlanPushForTests = () {};
    ToolDispatcher.lockFields = (fields) async {};
    writesSeen = <DateTime>[];
    final lib = HiveService.instance.exerciseBox;
    await lib.put('ex_0', {'id': 'ex_0', 'name': 'Alpha Press'});
    await lib.put('ex_new', {'id': 'ex_new', 'name': 'Beta Row'});
  });

  tearDown(() async {
    WorkoutWriteService.debugUpsertScheduledResultForTests = null;
    SwapService.debugOnPlanPushForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  Future<Object?> thrownBy(Future<Object?> Function() body) async {
    try {
      await body();
    } catch (e) {
      return e;
    }
    return null;
  }

  group('swapExerciseInDay', () {
    Future<Object?> swap(String date) => thrownBy(() =>
        SwapService.instance.swapExerciseInDay(
            date: date, fromExerciseId: 'ex_0', toExerciseId: 'ex_new'));

    test('a clean swap still swaps, and writes at UTC midnight of the day',
        () async {
      await seedDay(day(1));
      failWritesOn(const <String>{});
      expect(await swap(day(1)), isNull);
      final row = HiveService.instance.workoutBox.get('schedule_${day(1)}') as Map;
      expect(((row['exercises'] as List).single as Map)['exercise_name'],
          'Beta Row');
      expect(writesSeen.single.isUtc, isTrue,
          reason: 'DateTime.parse is device-local midnight: the previous IST '
              'day on a device east of IST');
      expect(istDateStr(writesSeen.single), day(1));
      expect(writesSeen.single.hour, 0);
    });

    test('a failed write throws write_failed; the row is unchanged', () async {
      await seedDay(day(1));
      final before = stored(day(1));
      failWritesOn({day(1)});
      final e = await swap(day(1));
      expect(e, isA<SwapExerciseException>(),
          reason: 'pre-fix the result was dropped and a SwapExerciseResult '
              'returned');
      expect((e! as SwapExerciseException).code, 'write_failed');
      expect(stored(day(1)), before);
    });

    // B-pass B1: BOTH terminal statuses, each on its own row.
    for (final status in ['moved', 'dropped']) {
      test('a $status row throws workout_moved and is byte-identical',
          () async {
        await seedDay(day(1), status: status);
        final before = stored(day(1));
        final e = await swap(day(1));
        expect(e, isA<SwapExerciseException>(),
            reason: 'pre-fix the audit row was edited');
        expect((e! as SwapExerciseException).code, 'workout_moved');
        expect(stored(day(1)), before);
      });
    }
  });

  group('shortenDay', () {
    Future<Object?> shorten(String date) => thrownBy(() =>
        SwapService.instance.shortenDay(date: date, targetMinutes: 30));

    test('the fixture really shortens, and writes at UTC midnight of the day',
        () async {
      await seedDay(day(1), exercises: 6);
      failWritesOn(const <String>{});
      final r = await SwapService.instance
          .shortenDay(date: day(1), targetMinutes: 30);
      expect(r.trimmedExerciseCount, lessThan(r.originalExerciseCount));
      // B-pass B2: the IST-safe instant (the swap test pinned only its own).
      expect(writesSeen.single.isUtc, isTrue,
          reason: 'DateTime.parse is device-local midnight');
      expect(istDateStr(writesSeen.single), day(1));
      expect(writesSeen.single.hour, 0);
    });

    test('a failed write throws write_failed; the row is unchanged', () async {
      await seedDay(day(1), exercises: 6);
      final before = stored(day(1));
      failWritesOn({day(1)});
      final e = await shorten(day(1));
      expect(e, isA<ShortenDayException>(),
          reason: 'pre-fix a ShortenDayResult was returned for a row that was '
              'never written');
      expect((e! as ShortenDayException).code, 'write_failed');
      expect(stored(day(1)), before);
    });

    for (final status in ['moved', 'dropped']) {
      test('a $status row throws workout_moved and is byte-identical',
          () async {
        await seedDay(day(1), status: status, exercises: 6);
        final before = stored(day(1));
        final e = await shorten(day(1));
        expect(e, isA<ShortenDayException>());
        expect((e! as ShortenDayException).code, 'workout_moved');
        expect(stored(day(1)), before);
      });
    }
  });

  group('the coach handlers say it in a sentence', () {
    ToolIntent intent(String type, Map<String, dynamic> payload) => ToolIntent(
          id: 'ss_${type}_${payload.hashCode}',
          type: type,
          payload: payload,
          confirmationClass: ConfirmationClass.reviewable,
          previewSummary: 'preview',
          createdAt: DateTime.now(),
        );

    Future<ToolExecutionResult> dispatch(ToolIntent i) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return ToolDispatcher.instance.execute(container.read(_refProvider), i);
    }

    // B-pass B6: one sentence that is true for a moved AND a dropped day.
    for (final status in ['moved', 'dropped']) {
      test('shorten on a $status day', () async {
        await seedDay(day(1), status: status, exercises: 6);
        final r = await dispatch(
            intent('shorten_workout', {'minutes': 30, 'date': day(1)}));
        expect(r.success, isFalse);
        expect(r.errorMessage, 'That workout is no longer on that day.');
      });
    }

    // B-pass delta F2: the swap handler's own terminal-row guard answers a
    // moved / dropped day before the service runs, so `workout_moved` reaches
    // the swap mapper only when the row changes between the two reads. The
    // mapper is pinned directly: the same sentence the shorten path shows.
    test('swap exercise: workout_moved maps to the same sentence', () {
      expect(
        ToolDispatcher.swapExerciseErrorMessage(const SwapExerciseException(
            'workout_moved', 'The workout on 2026-12-01 was moved or dropped')),
        'That workout is no longer on that day.',
      );
    });

    for (final status in ['moved', 'dropped']) {
      test('swap exercise on a $status day changes nothing and says so',
          () async {
        await seedDay(day(0), status: status);
        final before = stored(day(0));
        final r = await dispatch(intent('swap_exercise',
            {'exerciseId': 'ex_0', 'newExerciseId': 'ex_new'}));
        expect(r.success, isFalse);
        expect(r.errorMessage, contains('rescheduled'));
        expect(stored(day(0)), before);
      });
    }

    test('shorten whose write fails', () async {
      await seedDay(day(1), exercises: 6);
      failWritesOn({day(1)});
      final r = await dispatch(
          intent('shorten_workout', {'minutes': 30, 'date': day(1)}));
      expect(r.success, isFalse, reason: 'pre-fix: "Workout shortened"');
      expect(r.errorMessage, "Couldn't save that change. Try again.");
    });

    test('swap exercise whose write fails', () async {
      await seedDay(day(0));
      failWritesOn({day(0)});
      final r = await dispatch(intent(
          'swap_exercise', {'exerciseId': 'ex_0', 'newExerciseId': 'ex_new'}));
      expect(r.success, isFalse, reason: 'pre-fix: "Swapped"');
      expect(r.errorMessage, "Couldn't save that change. Try again.");
    });

    test(
        'injury: a day moved since the preview and a day whose write fails are '
        'listed with their own reasons; the day that worked is done', () async {
      await seedDay(day(1));
      await seedDay(day(2), status: 'moved');
      await seedDay(day(3));
      failWritesOn({day(3)});
      final i = intent(
          'modify_workout_for_injury', {'bodyPart': 'knee', 'severity': 'mild'});
      InjurySwapPlanner.instance.cacheSwaps(i.id, [
        for (final d in [day(1), day(2), day(3)])
          InjurySwap(
            date: d,
            fromId: 'ex_0',
            fromName: 'Alpha Press',
            toId: 'ex_new',
            toName: 'Beta Row',
          ),
      ]);

      final r = await dispatch(i);

      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final data = r.data! as Map;
      expect([for (final s in data['swaps'] as List) (s as Map)['date']],
          [day(1)]);
      expect(data['not_applied'], [
        {'date': day(2), 'reason': NotAppliedReason.rescheduledElsewhere},
        {'date': day(3), 'reason': NotAppliedReason.writeFailed},
      ], reason: 'pre-fix: the failed write was listed as a swap, and the '
          'moved audit row was edited');
      expect((data['partial_errors'] as List).length, 2);
    });

    // B-pass A3: a swap that throws something that is not a
    // SwapExerciseException is still listed, as an error.
    test('injury: a day that THROWS is listed as an error', () async {
      await seedDay(day(1));
      await seedDay(day(2));
      ToolDispatcher.debugBeforeApplyDayForTests = (type, date) {
        if (type == 'modify_workout_for_injury' && date == day(2)) {
          throw StateError('forced throw');
        }
      };
      addTearDown(() => ToolDispatcher.debugBeforeApplyDayForTests = null);
      final i = intent(
          'modify_workout_for_injury', {'bodyPart': 'knee', 'severity': 'mild'});
      InjurySwapPlanner.instance.cacheSwaps(i.id, [
        for (final d in [day(1), day(2)])
          InjurySwap(
            date: d,
            fromId: 'ex_0',
            fromName: 'Alpha Press',
            toId: 'ex_new',
            toName: 'Beta Row',
          ),
      ]);

      final r = await dispatch(i);

      expect(r.success, isTrue, reason: '${r.errorMessage}');
      final data = r.data! as Map;
      expect([for (final s in data['swaps'] as List) (s as Map)['date']],
          [day(1)]);
      expect(data['not_applied'], [
        {'date': day(2), 'reason': NotAppliedReason.error},
      ]);
    });
  });
}
