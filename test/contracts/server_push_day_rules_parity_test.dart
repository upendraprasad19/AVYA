// OI-538 Landing 4a: the server pushes use the app's day rules.
//
// The 8 pm `streak-guardian` and 9 pm `workout-window-closing` pushes decide a day with the server ports
// `_shared/strip_day.ts` (Home's week strip) and `_shared/streak_fresh.ts` (is the stored streak the one the walk
// returns today). This file runs the APP's own code on the SAME fixtures the Deno tests read:
//
// - strip: rows written by `WorkoutWriteService.upsertScheduled`, read by `WorkoutScheduleService.getScheduleForDate`
//   and drawn by `stripWeek` / `calendarDayStatusOf`; the parse list is Dart `DateTime.tryParse` + `istDateStr`.
// - streak: rows written by `upsertScheduled`, the workout finished on the last workout day through the real
//   bookkeeping, the clock moved to today, then the walk (`currentStreak`): where the fixture says `fresh`, the walk
//   equals the stored `current_streak_days`.
//
// Run with TZ=Asia/Kolkata (CI pins IST): an offset-less `completed_at` is device-local time in the app.
//
// Diagnose: docs/diagnoses/2026-12-01-server-pushes-follow-the-week-strip-85e99f.md
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/workout_completion_bookkeeping.dart';

import '../helpers/hive_test_setup.dart';

Map<String, dynamic> _fixture(String name) => jsonDecode(
        File('supabase/functions/_shared/testdata/$name').readAsStringSync())
    as Map<String, dynamic>;

DateTime _date(String key) => utcDateOfIstDateStr(key)!;

/// [key] at [hour] o'clock IST, as a device-local value (the process runs in IST).
DateTime _localAt(String key, int hour) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2], hour);
}

Future<void> _seed(String dateKey, Map<String, dynamic>? row) async {
  if (row == null) {
    await HiveService.instance.workoutBox.delete('schedule_$dateKey');
    return;
  }
  final r = await WorkoutWriteService.instance.upsertScheduled(
      date: _date(dateKey),
      entry: Map<String, dynamic>.from(row),
      source: WriteSource.schedSwap);
  expect(r.success, isTrue, reason: 'seed $dateKey');
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  test('the process runs in IST (offset-less text is device-local in the app)', () {
    expect(DateTime(2026, 12, 1, 12).timeZoneOffset,
        const Duration(hours: 5, minutes: 30),
        reason: 'run with TZ=Asia/Kolkata');
  });

  test('strip fixture: the app draws every case as the port does', () async {
    final fx = _fixture('strip_day_fixture.json');
    final today = fx['today'] as String;
    setTestClockTo(_date(today).add(const Duration(hours: 4, minutes: 30)));
    final cases = (fx['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThanOrEqualTo(40));
    for (final c in cases) {
      final dateKey = c['date'] as String;
      await _seed(dateKey, (c['row'] as Map?)?.cast<String, dynamic>());
      final shown =
          WorkoutScheduleService.instance.getScheduleForDate(_date(dateKey));
      final shownStatus =
          shown == null ? null : (shown['status'] as String? ?? '(absent)');
      expect(shownStatus, c['shown_status'], reason: '${c['name']} (shown row)');
      final day = stripWeek(WorkoutScheduleService.instance.getScheduleForDate,
              nowWall())
          .singleWhere((d) => istDateStr(d.date) == dateKey);
      expect(day.status.name, c['status'], reason: c['name'] as String);
    }
  });

  test('strip fixture: DateTime.tryParse + istDateStr, every text', () {
    final fx = _fixture('strip_day_fixture.json');
    final parses = (fx['parses'] as List).cast<Map<String, dynamic>>();
    expect(parses.length, greaterThanOrEqualTo(25));
    for (final p in parses) {
      final parsed = DateTime.tryParse(p['text'] as String);
      expect(parsed == null ? null : istDateStr(parsed), p['ist_date'],
          reason: jsonEncode(p['text']));
    }
  });

  group('streak fixture: fresh => the walk today equals the stored streak', () {
    final fx = _fixture('streak_fresh_fixture.json');
    final cases = (fx['cases'] as List).cast<Map<String, dynamic>>();

    test('the fixture holds bookkeeping-run cases with both answers', () {
      final run = cases.where((c) => c['dart'] == true).toList();
      expect(run.length, greaterThanOrEqualTo(12));
      expect(run.where((c) => c['fresh'] == true).length, greaterThanOrEqualTo(4));
      for (final c in cases.where((c) => c['dart'] != true)) {
        expect(c['dart_skip_reason'], isA<String>(), reason: c['name'] as String);
      }
    });

    for (final c in cases.where((c) => c['dart'] == true)) {
      test(c['name'] as String, () async {
        final last = c['last_workout_date'] as String;
        final today = c['today'] as String;
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        WorkoutCompletionBookkeeping.debugReset();
        addTearDown(() {
          WorkoutCompletionBookkeeping.debugReset();
          SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
          HiveUserSession.debugCurrentUidResolverForTests = null;
        });
        await MigratedKey.write(
            'plan_start_date', DateTime(2026, 6, 1).toIso8601String());
        await MigratedKey.write(
            'plan_end_date', DateTime(2026, 6, 28).toIso8601String());
        await HiveService.instance.userBox.put('profile', {
          'id': kTestUserId,
          'onboarding_completed_at': DateTime(2026, 5, 20).toIso8601String(),
        });
        await HiveService.instance.userBox.put('progress', {
          'total_workouts_done': 0,
          'streak_freezes_available': c['freezes'] as int,
          'streak_freeze_used_dates': <String>[],
        });
        final rows = (c['rows'] as Map).cast<String, dynamic>();
        expect(rows.containsKey(last), isTrue,
            reason: 'the bookkeeping completes the last workout day');
        for (final e in rows.entries) {
          final row = Map<String, dynamic>.from(e.value as Map);
          if (e.key == last) {
            row['status'] = 'planned';
            row.remove('completed_at');
          }
          row['workout_name'] ??= 'Upper Body';
          await _seed(e.key, row);
        }

        // The last workout, finished through the real door on its own day, or on `completed_on` (an earlier day:
        // a completed-early row, 4a B-pass seat B F1).
        setTestClockTo(_localAt((c['completed_on'] as String?) ?? last, 19));
        final owner = HiveUserSession.currentOwnerFullId;
        final r = await WorkoutWriteService.instance.markCompleted(
            date: _localAt(last, 0), workoutName: 'Upper Body', durationSec: 1800);
        expect(r.success, isTrue);
        await WorkoutCompletionBookkeeping.instance.afterCompletion(
          workoutDate: _localAt(last, 0),
          newlyCompleted: r.newlyCompleted,
          expectedOwner: owner,
          mintProgressIfMissing: false,
          door: CompletionDoor.chatCard,
        );
        final progress = Map<String, dynamic>.from(
            HiveService.instance.userBox.get('progress') as Map);
        expect(progress['last_workout_date'], last);
        final stored = progress['current_streak_days'] as int?;
        expect(stored, isNotNull, reason: 'the restore is settled');

        // The rows as the server reads them on `today` (the last day now completed).
        for (final e in rows.entries) {
          final shown = HiveService.instance.workoutBox.get('schedule_${e.key}') as Map;
          expect(shown['status'], (e.value as Map)['status'],
              reason: '${e.key} as the server reads it');
        }

        setTestClockTo(_localAt(today, 20));
        final walk = WorkoutRepository.instance.currentStreak();
        if (c['fresh'] == true) {
          expect(walk, stored,
              reason: 'fresh: the walk today must equal the stored streak');
        }
        if (c['walk_differs'] == true) {
          expect(c['fresh'], isFalse);
          expect(walk, isNot(stored),
              reason: 'the case the guard exists for: the walk today and the stored streak disagree');
        }
      });
    }
  });
}
