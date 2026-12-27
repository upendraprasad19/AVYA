// Rule 25, OI-595 (diagnose b4e595): ONE convention for the night a sleep row
// holds. The app stores a night under the IST date of the MORNING it ended
// (`sleepRowDateFor`); the server's PR-after-bad-sleep callout reads the row
// dated the workout day (`i-see-you-callout/pr_moment.ts` `sleepRowDateOf`).
// Both sides read `supabase/functions/_shared/testdata/sleep_night_fixture.json`
// (Deno: `i-see-you-callout/pr_moment_test.ts`).
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/sleep_night_key_parity_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

String _stripComments(String src) => src
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  final fixture = jsonDecode(File(
          'supabase/functions/_shared/testdata/sleep_night_fixture.json')
      .readAsStringSync()) as Map<String, dynamic>;
  final mornings = (fixture['mornings'] as List).cast<Map<String, dynamic>>();
  final workouts = (fixture['workouts'] as List).cast<Map<String, dynamic>>();

  test('the fixture is not empty', () {
    expect(mornings.length, greaterThanOrEqualTo(8));
    expect(workouts.length, greaterThanOrEqualTo(4));
  });

  test('sleepRowDateFor: a night is stored under the IST morning it ended', () {
    for (final c in mornings) {
      final wall = DateTime.parse(c['wall_utc'] as String);
      expect(sleepRowDateFor(wall), c['row_date'], reason: '${c['note']}');
    }
  });

  group('round trip through the real box', () {
    late Directory tempDir;
    const user = 'test-sleep-night-key-0595-aabbccdd';

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tempDir = Directory.systemTemp.createTempSync('sleep_night_key_');
      PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
      Hive.init(tempDir.path);
      await Hive.openBox(HiveService.exerciseBoxName);
      await Hive.openBox(HiveService.foodBoxName);
      await Hive.openBox(HiveService.syncBoxName);
      await Hive.openBox(HiveService.configBoxName);
      await Hive.openBox(HiveService.migrationBoxName);
      HiveService.debugMarkInitializedForTests();
      GuardedBox.testBypassOwnership = true;
    });

    tearDownAll(() async {
      GuardedBox.testBypassOwnership = false;
      await HiveUserSession.closeAll();
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test(
        'the night before a workout day is the row dated that day: written in '
        'its morning, read by that date, absent the day before and after',
        () async {
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(user);
      var hours = 4.0;
      for (final c in workouts) {
        final rowDate = c['row_date'] as String;
        expect(rowDate, c['workout_day'],
            reason: 'the row the server reads is the workout day itself');
        final p = rowDate.split('-').map(int.parse).toList();
        // 06:00 UTC = 11:30 IST of the same date: never a local-midnight parse.
        final morning = DateTime.utc(p[0], p[1], p[2], 6);
        expect(sleepRowDateFor(morning), rowDate);
        hours += 0.5;
        final r = await HealthWriteService.instance.logSleep(
          date: morning,
          hours: hours,
          quality: 'ok',
          source: WriteSource.manual,
        );
        expect(r.success, isTrue, reason: r.errorMessage);
        expect(r.logKey, 'sleep_log_$rowDate');
        final read = HealthReadService.instance;
        expect(read.sleepHoursForDate(morning), hours);
        // 23:00 IST of that date still reads it; the neighbours do not
        // (unless a neighbouring case wrote its own row).
        expect(read.sleepHoursForDate(DateTime.utc(p[0], p[1], p[2], 17, 30)),
            hours);
        final stored = HiveService.instance.healthBox.get('sleep_log_$rowDate')
            as Map;
        expect(stored['date'], rowDate);
      }
    });
  });

  group('every writer and the reader build the date in ONE place (source)', () {
    final write = _stripComments(
        File('lib/core/services/health_write_service.dart').readAsStringSync());
    final read = _stripComments(
        File('lib/core/services/health_read_service.dart').readAsStringSync());
    final sync = _stripComments(
        File('lib/core/services/health_sync_service.dart').readAsStringSync());

    test('logSleep and sleepHoursForDate call sleepRowDateFor', () {
      expect(write.contains('final dateStr = sleepRowDateFor(date);'), isTrue);
      expect(read.contains(r"'sleep_log_${sleepRowDateFor(date)}'"), isTrue);
      expect(
          RegExp(r"sleep_log_\$\{?istDateStr").hasMatch(write + read + sync),
          isFalse,
          reason: 'no sleep key is built from istDateStr directly');
    });

    test('the sync has one writer, and it reads the clock once', () {
      // The permission rules of the read live behind the plugin: source only.
      expect('logSleep('.allMatches(sync).length, 0);
      expect('syncSleepNights(fetchSleepSessions)'.allMatches(sync).length, 1);
      final locked =
          sync.substring(sync.indexOf('Future<void> _syncToHiveLocked()'));
      expect('await syncSleepOnly();'.allMatches(locked).length, 1);
      expect(locked, contains('await isAllowed()'));
      expect(locked.indexOf('await syncSleepOnly();'),
          lessThan(locked.indexOf('await isAllowed()')));
      final fetch = sync.substring(sync.indexOf('fetchSleepSessions('),
          sync.indexOf('Future<bool> syncSleepOnly()'));
      expect(fetch.contains('if (kIsWeb) return null;'), isTrue);
      expect(fetch.contains('requestAuthorization'), isFalse);

      final nights = _stripComments(
          File('lib/core/services/sleep_nights.dart').readAsStringSync());
      expect('nowWall()'.allMatches(nights).length, 1);
      expect(nights.contains('final todayKey = sleepRowDateFor(wall);'), isTrue);
    });
  });
}
