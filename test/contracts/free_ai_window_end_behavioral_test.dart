// The server's end date of free AI and the app's first plan are one calendar: the date is the day after `plan_end`.
// test/fixtures/free_ai_window_ends.txt is read here and by test/sql/free_ai_window_local.sh. And the start day the
// server counts from is the one the user chose, not the day of sending (diagnose 5c1e9a).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await setUpHiveForTests();
    final rows = jsonDecode(
        File('assets/data/exercise_library.json').readAsStringSync()) as List;
    await HiveService.instance.exerciseBox.putAll({
      for (final r in rows.whereType<Map>())
        '${r['id'] ?? r['name']}': Map<String, dynamic>.from(r),
    });
  });
  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  test('free AI ends the day after the first plan', () async {
    final rows = File('test/fixtures/free_ai_window_ends.txt')
        .readAsLinesSync()
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .map((l) => l.split('|'))
        .toList();
    expect(rows.length, greaterThanOrEqualTo(5));
    for (final [start, end] in rows) {
      setTestClockTo(DateTime.parse('$start 11:00'));
      await WorkoutScheduleService.instance.generateAndSchedule(
        goal: 'lose_fat',
        equipment: 'basic_gym',
        daysPerWeek: 3,
        startDate: DateTime.parse(start),
        joinedOn: istMidnight(nowWall()),
      );
      final last = WorkoutScheduleReadService.instance.getPlanEndDate()!;
      expect(DateTime(last.year, last.month, last.day + 1),
          DateTime.parse(end), reason: start);
    }
  });

  test('the start the user chose is what the server gets', () async {
    setTestClockTo(DateTime(2026, 12, 30, 22)); // a Wednesday evening
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final onboarding = c.read(onboardingProvider.notifier);
    for (final (choice, day) in [
      ('start_today', '2026-12-30'),
      ('this_monday', '2026-12-28'),
      ('next_monday', '2027-01-04'),
    ]) {
      final start = onboarding.resolveStartDate(
          {'start_date': choice, 'days_per_week': '3'});
      await UserRepository.instance
          .saveProgress({'phase_started_at': start.toIso8601String()});
      final sent = onboardingProgressData(
          {}, UserRepository.instance.getPhaseStartedAtIso());
      // No zone: the database reads it as UTC, 05:30 in India the same day.
      expect(istDateStr(DateTime.parse('${sent['phase_started_at']}Z')), day,
          reason: choice);
    }
    expect(onboardingProgressData({}, null).containsKey('phase_started_at'),
        isFalse);
  });

  test('onboarding sends the stored start', () {
    final src = File('lib/features/onboarding/providers/onboarding_provider.dart')
        .readAsStringSync();
    expect(
        src,
        contains('onboardingProgressData(profile, '
            '_userRepo.getPhaseStartedAtIso()),'));
  });
}
