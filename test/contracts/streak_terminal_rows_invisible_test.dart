// Which schedule rows the streak walk and the rank completion rate skip.
//
// Terminal `moved` / `dropped` rows (left by the coach's reschedule, diagnose
// e8f4a3) are INVISIBLE: the day's workout lives elsewhere, so the row is
// neither a miss nor a completed day.
//
// The pause feature and Travel Mode were removed on 2026-11-30 (ADR-0023,
// OI-538): streak freezes are the only protection for a missed day. A row
// that still carries one of the two old status words is an ordinary
// not-completed day. Before the removal the walk skipped it; the cases in
// the second and third groups pin that it no longer does.
//
// Writer of terminal rows: tool_dispatcher._executeRescheduleWeek.
// Readers: WorkoutRepository._calculateStreak / completionRateOverWindow via
// WorkoutScheduleReadService.isInvisibleToStreak.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/legacy_freeze_path.dart';

// The two removed status words. No product code names them any more
// (pause_travel_copy_week_removed_test.dart); a test device could still hold
// a row that does.
const String kOldPauseStatus = 'paused';
const String kOldTravelStatus = 'travel';

void main() {
  // OI-674: this file pins the on-device freeze bodies (the old path).
  setUp(useLegacyFreezePath);
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tempDir);
  });

  Future<void> seedAnchor(int daysBack) async {
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'onboarding_completed_at':
          nowWall().subtract(Duration(days: daysBack)).toIso8601String(),
    });
  }

  DateTime daysAgo(int n) => nowWall().subtract(Duration(days: n));
  String key(DateTime d) => istDateStr(d);
  Future<void> put(int daysBack, Map<String, dynamic> row) =>
      HiveService.instance.workoutBox
          .put('schedule_${key(daysAgo(daysBack))}', row);
  Future<void> seedFreezes(int n) =>
      HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': n,
        'streak_freeze_used_dates': <String>[],
      });

  group('terminal rows are invisible to the streak', () {
    test('a moved and a dropped row are skipped, not missed', () async {
      await seedAnchor(20);
      await put(0, {'type': 'PUSH', 'status': 'completed'});
      await put(1, {
        'type': 'PUSH',
        'status': 'moved',
        'moved_to': istDateStr(nowWall()),
      });
      await put(2, {'type': 'PUSH', 'status': 'dropped', 'moved_via': 'ai_coach'});
      await put(3, {'type': 'PUSH', 'status': 'completed'});

      expect(WorkoutRepository.instance.currentStreak(), 2,
          reason: 'today(+1) day-1(skip) day-2(skip) day-3(+1)');
    });

    test('a genuinely missed day with no freeze still breaks', () async {
      await seedAnchor(20);
      await put(0, {'type': 'PUSH', 'status': 'completed'});
      await put(1, {'type': 'PUSH', 'status': 'pending'});
      await put(2, {'type': 'PUSH', 'status': 'completed'});
      await seedFreezes(0);

      expect(WorkoutRepository.instance.currentStreak(), 1);
    });

    // B-pass seat A2 (2026-11-30): the deleted paused-day test also ran the
    // freeze-CONSUMING walk over a skipped day. Kept here for the rows that
    // stay invisible: no freeze is spent on a moved or a dropped day.
    test('the consuming walk spends no freeze on a moved or a dropped day',
        () async {
      await seedAnchor(20);
      await put(0, {'type': 'PUSH', 'status': 'completed'});
      await put(1, {
        'type': 'PUSH',
        'status': 'moved',
        'moved_to': istDateStr(nowWall()),
      });
      await put(2, {'type': 'PUSH', 'status': 'dropped', 'moved_via': 'ai_coach'});
      await put(3, {'type': 'PUSH', 'status': 'completed'});
      await seedFreezes(2);

      WorkoutRepository.instance.consumeMissedDayIfFreezeAvailable();

      final progress = UserRepository.instance.getProgress()!;
      expect(progress['streak_freezes_available'], 2,
          reason: 'a moved / dropped day is not a miss: nothing to cover');
      expect(progress['streak_freeze_used_dates'], isEmpty);
      expect(WorkoutRepository.instance.currentStreak(), 2);
    });

    test('the two status sets hold the same two values', () {
      expect(WorkoutScheduleReadService.invisibleScheduleStatuses,
          equals({'moved', 'dropped'}));
      expect(WorkoutScheduleReadService.terminalScheduleStatuses,
          equals(WorkoutScheduleReadService.invisibleScheduleStatuses));
    });
  });

  group('a row with a removed status is a missed day (ADR-0023)', () {
    for (final status in [kOldPauseStatus, kOldTravelStatus]) {
      test('yesterday "$status", no freeze: the chain ends there', () async {
        await seedAnchor(20);
        // Today has no row (the walk steps over it); yesterday carries the
        // old status; the day before was done.
        await put(1, {'type': 'PUSH', 'status': status});
        await put(2, {'type': 'PUSH', 'status': 'completed'});
        await seedFreezes(0);

        expect(WorkoutRepository.instance.currentStreak(), 0,
            reason: 'before the removal the row was skipped and the completed '
                'day behind it counted (streak 1)');
      });
    }

    test('yesterday with the old pause status spends a freeze like any miss',
        () async {
      await seedAnchor(20);
      await put(1, {'type': 'PUSH', 'status': kOldPauseStatus});
      await put(2, {'type': 'PUSH', 'status': 'completed'});
      await seedFreezes(1);

      final streak =
          WorkoutRepository.instance.consumeMissedDayIfFreezeAvailable();
      expect(streak, 1, reason: 'yesterday is covered by the freeze');

      final progress = UserRepository.instance.getProgress()!;
      expect((progress['streak_freezes_available'] as num?)?.toInt(), 0,
          reason: 'before the removal the freeze was never spent on this day');
      expect(progress['streak_freeze_used_dates'], contains(key(daysAgo(1))));
    });
  });

  group('completionRateOverWindow', () {
    test('a row with the old pause status counts as scheduled, not done',
        () async {
      await seedAnchor(20);
      await put(0, {'type': 'PUSH', 'status': 'completed'});
      await put(1, {'type': 'PUSH', 'status': kOldPauseStatus});

      // today (done) + yesterday (scheduled, not done) = 1/2.
      // Before the removal yesterday was skipped: 1/1 = 1.0.
      expect(WorkoutRepository.instance.completionRateOverWindow(1), 0.5);
    });

    test('moved and dropped rows stay out of both sides', () async {
      await seedAnchor(20);
      await put(0, {'type': 'PUSH', 'status': 'completed'});
      await put(1, {'type': 'PUSH', 'status': 'moved'});
      await put(2, {'type': 'PUSH', 'status': 'dropped'});
      await put(3, {'type': 'PUSH', 'status': 'pending'});

      expect(WorkoutRepository.instance.completionRateOverWindow(1), 0.5);
    });
  });
}
