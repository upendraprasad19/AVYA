// OI-538 Landing 4c — the server's rank completion port (`supabase/functions/_shared/schedule_completion.ts`)
// and the app agree on the same rows.
//
// The app side runs for real: each case's rows are written by `WorkoutWriteService.upsertScheduled` and the rate is
// `WorkoutRepository.instance.completionRateOverWindow(window_weeks)` at the fixture's IST today, with the lapse-gap
// switch (`kDisableLapseGapPolicyKey`) off and on. Expectations are hand-written in
// `_shared/testdata/completion_fixture.json`; the Deno test `_shared/schedule_completion_test.ts` checks the port
// against the same ones.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/gap_policy.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/completion_fixture.json';

DateTime _date(String key) => utcDateOfIstDateStr(key)!;

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final today = fixture['today'] as String;
  final windowWeeks = fixture['window_weeks'] as int;
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });
  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  double rate(List<dynamic> cs) {
    final c = cs[0] as int, s = cs[1] as int;
    return s == 0 ? 0.0 : c / s;
  }

  test('the process runs in IST', () {
    expect(DateTime(2026, 12, 1, 12).timeZoneOffset,
        const Duration(hours: 5, minutes: 30),
        reason: 'run with TZ=Asia/Kolkata');
  });

  for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('app completion rate equals the fixture: ${c['name']}', () async {
      setTestClockTo(_date(today).add(const Duration(hours: 4, minutes: 30)));
      final rows = (c['rows'] as Map).cast<String, dynamic>();
      for (final e in rows.entries) {
        final r = await WorkoutWriteService.instance.upsertScheduled(
            date: _date(e.key),
            entry: Map<String, dynamic>.from(e.value as Map),
            source: WriteSource.schedSwap);
        expect(r.success, isTrue, reason: 'seed ${e.key}');
      }
      final repo = WorkoutRepository.instance;

      await HiveService.instance.configBox.put(kDisableLapseGapPolicyKey, false);
      expect(lapseGapPolicyEnabled, isTrue);
      expect(repo.completionRateOverWindow(windowWeeks),
          closeTo(rate(c['lapse_on'] as List), 1e-12),
          reason: 'lapse gap on');

      await HiveService.instance.configBox.put(kDisableLapseGapPolicyKey, true);
      expect(lapseGapPolicyEnabled, isFalse);
      expect(repo.completionRateOverWindow(windowWeeks),
          closeTo(rate(c['lapse_off'] as List), 1e-12),
          reason: 'lapse gap off');
    });
  }
}
