// OI-538 Landing 4e-ii-b — the server's adherence port (`supabase/functions/_shared/adherence.ts`, the coach tool
// `getProgressSummary`) and the app agree on the same cases.
//
// The app side runs for real: each case's `rows` (the app's own `schedule_<date>` rows, in the shape a restore from
// the cloud leaves them: an ISO `completed_at`) are written by `WorkoutWriteService.upsertScheduled`, the `wlog_`
// rows and the profile's `onboarding_completed_at` are stored as the app stores them, and the answer is
// `WorkoutRepository.instance.getWorkoutAdherence(days:)` at 10:00 IST on the case's today. Expectations are
// hand-written in `_shared/testdata/adherence_fixture.json` (generator `capture_adherence_fixture.ts`); the Deno test
// `_shared/adherence_test.ts` holds the port to the same ones, reading `week_rows` + `cloud` for an overlay case (what
// the cloud holds when the week rows are older than the app's rows).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/adherence_fixture.json';

DateTime _date(String key) => utcDateOfIstDateStr(key)!;

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });
  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  test('the process runs in IST', () {
    expect(DateTime(2031, 6, 14, 12).timeZoneOffset,
        const Duration(hours: 5, minutes: 30),
        reason: 'run with TZ=Asia/Kolkata');
  });

  test('the fixture has overlay cases and cases on another today', () {
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases.where((c) => c['cloud'] != null).length, greaterThanOrEqualTo(6));
    expect(cases.where((c) => c['today'] != null).length, greaterThanOrEqualTo(2));
  });

  for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('app adherence equals the fixture: ${c['name']}', () async {
      final today = (c['today'] ?? fixture['today']) as String;
      setTestClockTo(_date(today).add(const Duration(hours: 4, minutes: 30)));
      final rows = (c['rows'] as Map).cast<String, dynamic>();
      for (final e in rows.entries) {
        final r = await WorkoutWriteService.instance.upsertScheduled(
            date: _date(e.key),
            entry: Map<String, dynamic>.from(e.value as Map),
            source: WriteSource.schedSwap);
        expect(r.success, isTrue, reason: 'seed ${e.key}');
      }
      for (final d in ((c['logs'] as List?) ?? const []).cast<String>()) {
        await HiveService.instance.workoutBox
            .put('wlog_$d', {'date': d, 'workout_name': 'Push'});
      }
      if (c['onboarding'] != null) {
        await HiveService.instance.userBox
            .put('profile', {'onboarding_completed_at': c['onboarding']});
      }
      final got = WorkoutRepository.instance
          .getWorkoutAdherence(days: c['days'] as int);
      final expected = Map<String, dynamic>.from(c['expected'] as Map);
      expect(
          {
            'planned': got['planned'],
            'completed': got['completed'],
            if (got.containsKey('rate_percent'))
              'rate_percent': got['rate_percent'],
          },
          expected);
    });
  }
}
