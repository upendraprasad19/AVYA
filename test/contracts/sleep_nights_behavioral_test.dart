// OI-695 (diagnose 7b3e90): a night synced while asleep kept its short hours.
// Plan docs/plans/athlete-state-as2d3-sleep.md. The plugin is a function here;
// the healthBox, the writer, the reader and the session are the real ones.
//
// The rule works on the phone's clock. The pass tests need a phone in India;
// the last one sets the phone's offset itself (debugPhoneUtcOffset).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sleep_nights.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';

/// [day] December 2026, [hour]:[minute] on this machine's clock.
DateTime l(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 12, day, hour, minute);
SleepSession s(DateTime from, DateTime to) => (from: from, to: to);

void main() {
  final inIndia =
      l(21, 12).timeZoneOffset == const Duration(hours: 5, minutes: 30);
  final india = inIndia ? false : 'needs TZ=Asia/Kolkata';

  group('the rule: a sleep belongs whole to the day of its middle', () {
    double? of(List<SleepSession> list) => sleptHoursOfNight(list, l(21, 18));

    test('the nights of the plan', () {
      expect(of([s(l(20, 23), l(21, 7))]), 8);
      // Began before 18:00 the day before: whole, not cut.
      expect(of([s(l(20, 17), l(21, 1))]), 8);
      // Tonight's early sleep is tomorrow's.
      expect(of([s(l(20, 23), l(21, 7)), s(l(21, 21), l(21, 23, 30))]), 8);
      // Night workers.
      expect(of([s(l(21, 9), l(21, 17))]), 8);
      expect(of([s(l(21, 14), l(21, 22))]), 8);
      // A nap is part of the day; yesterday's is not.
      expect(of([s(l(20, 23), l(21, 5)), s(l(21, 14), l(21, 15))]), 7);
      expect(of([s(l(20, 14), l(20, 15))]), isNull);
    });

    test('both sides of 18:00', () {
      expect(of([s(l(21, 17), l(21, 19))]), 2);
      expect(of([s(l(21, 17), l(21, 19, 2))]), isNull);
      expect(of([s(l(20, 17), l(20, 19))]), isNull);
      expect(of([s(l(20, 17), l(20, 19, 2))]), closeTo(2.03, 0.01));
    });

    test('overlapping sessions count once', () {
      final a = s(l(20, 23), l(21, 5));
      expect(of([a, s(l(21, 3), l(21, 7))]), 8);
      expect(of([s(l(21, 3), l(21, 7)), a]), 8);
      expect(of([a, s(l(21, 1), l(21, 2))]), 6);
      expect(of([a, s(l(21, 5), l(21, 6))]), 7);
      expect(of([a, a]), 6);
      expect(of([a, s(l(21, 6), l(21, 7))]), 7, reason: 'the gap is not sleep');
    });

    test('no length, back to front, nothing', () {
      expect(of([s(l(21, 3), l(21, 3)), s(l(21, 6), l(21, 2))]), isNull);
      expect(of([]), isNull);
    });
  });

  group('the pass', () {
    late Directory tmp;
    late List<({DateTime from, DateTime to})> asked;
    late List<SleepSession>? answer;
    late List<String> told;

    Box<dynamic> box() => HiveService.instance.healthBox;
    Map<dynamic, dynamic>? row(int day) =>
        box().get('sleep_log_2026-12-$day') as Map?;
    Future<void> put(int day, double hours, String? source) =>
        box().put('sleep_log_2026-12-$day', {
          'date': '2026-12-$day',
          'sleep_hours': hours,
          'duration_hrs': hours,
          'source': ?source,
        });
    Future<List<SleepSession>?> read(DateTime from, DateTime to) async {
      asked.add((from: from, to: to));
      return answer;
    }

    setUp(() async {
      tmp = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      asked = [];
      answer = null;
      told = [];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => told.add(reason);
      setTestClockTo(l(21, 8));
    });

    tearDown(() async {
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
      resetTestClock();
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tmp);
    });

    test('03:00 stores a short night, 08:00 the full one', () async {
      setTestClockTo(l(21, 3));
      answer = [s(l(20, 23), l(21, 3))];
      expect(await syncSleepNights(read), isTrue);
      expect(HealthReadService.instance.sleepHoursForDate(nowWall()), 4);

      setTestClockTo(l(21, 8));
      answer = [s(l(20, 23), l(21, 6))];
      expect(await syncSleepNights(read), isTrue);
      expect(HealthReadService.instance.sleepHoursForDate(nowWall()), 7);
      final r = row(21)!;
      expect(r['duration_hrs'], 7);
      expect(r['date'], '2026-12-21');
      expect(r['source'], 'health_connect');
      expect(r['quality'], 'auto');

      answer = [s(l(20, 23), l(21, 5))];
      expect(await syncSleepNights(read), isFalse);
      expect(row(21)!['sleep_hours'], 7);
      // One read a pass: from 06:00 two days ago, to now.
      expect(asked, hasLength(3));
      expect(asked.last, (from: l(19, 6), to: l(21, 8)));
      expect(told, isEmpty);
    }, skip: india);

    test('any other row stays', () async {
      answer = [s(l(20, 23), l(21, 7))];
      for (final source in ['manual', 'ai_coach', 'cloud_restore', null]) {
        await put(21, 5, source);
        expect(await syncSleepNights(read), isFalse, reason: '$source');
        expect(row(21)!['sleep_hours'], 5, reason: '$source');
      }
    }, skip: india);

    test("yesterday's short night is raised, a missing one stays missing",
        () async {
      answer = [s(l(19, 23), l(20, 6)), s(l(20, 23), l(21, 7))];
      await syncSleepNights(read);
      expect(row(20), isNull);
      expect(row(21)!['sleep_hours'], 8);

      await put(20, 4, 'health_connect');
      expect(await syncSleepNights(read), isFalse, reason: 'today is stored');
      expect(row(20)!['sleep_hours'], 7);

      await put(20, 4, 'manual');
      await syncSleepNights(read);
      expect(row(20)!['sleep_hours'], 4);
    }, skip: india);

    test('no open session: nothing is read or told', () async {
      await HiveUserSession.closeAll();
      expect(await syncSleepNights(read), isFalse);
      expect(asked, isEmpty);
      expect(told, isEmpty);
    });

    test('no answer writes nothing', () async {
      for (final a in <List<SleepSession>?>[null, []]) {
        answer = a;
        expect(await syncSleepNights(read), isFalse);
      }
      expect(box().keys.where((k) => '$k'.startsWith('sleep_log_')), isEmpty);
    });

    test('an entry saved by hand during the read stays', () async {
      expect(
          await syncSleepNights((from, to) async {
            await HealthWriteService.instance.logSleep(
                date: nowWall(),
                hours: 5,
                quality: 'ok',
                source: WriteSource.manual);
            return [s(l(20, 23), l(21, 7))];
          }),
          isFalse);
      expect(row(21)!['sleep_hours'], 5);
    }, skip: india);

    test('another account during the read: nothing is written', () async {
      expect(
          await syncSleepNights((from, to) async {
            await HiveUserSession.openForUser(_otherUser);
            return [s(l(20, 23), l(21, 7))];
          }),
          isFalse);
      expect(row(21), isNull);
    }, skip: india);

    test('two passes at once: the fuller night stays, in either order',
        () async {
      for (final order in [
        [7, 5],
        [5, 7],
      ]) {
        await box().delete('sleep_log_2026-12-21');
        await Future.wait([
          for (final h in order)
            syncSleepNights((from, to) async => [s(l(21, 0), l(21, h))]),
        ]);
        expect(row(21)!['sleep_hours'], 7, reason: '$order');
      }
    }, skip: india);

    test('the writer: hours outside a day, and a box that is closed', () async {
      Future<bool> keep(double hours) => HealthWriteService.instance
          .keepFullerSleep(
              dayKey: '2026-12-21',
              hours: hours,
              owner: HiveUserSession.currentOwnerFullId!,
              onlyRaise: false);
      expect(await keep(0), isFalse);
      expect(await keep(24.5), isFalse);
      expect(row(21), isNull);
      expect(await keep(24), isTrue);
      await box().close();
      expect(await keep(8), isFalse);
      expect(told, ['health_write_service_keep_fuller_sleep']);
    });

    test('abroad: this morning by the phone, and yesterday left alone',
        () async {
      // A phone in New York (UTC-5), on any machine (code review of PR 594:
      // this ran only under TZ=America/New_York, which CI never sets).
      debugPhoneUtcOffset = const Duration(hours: -5);
      addTearDown(() => debugPhoneUtcOffset = null);
      DateTime ny(int day, int hour) =>
          DateTime.utc(2026, 12, day, hour).add(const Duration(hours: 5));
      // 20:00 in New York on the 21st is 06:30 IST on the 22nd.
      setTestClockTo(ny(21, 20));
      await put(21, 4, 'health_connect');
      answer = [s(ny(19, 23), ny(20, 9)), s(ny(20, 23), ny(21, 7))];
      expect(await syncSleepNights(read), isTrue);
      expect(row(22)!['sleep_hours'], 8);
      expect(row(21)!['sleep_hours'], 4,
          reason: "the phone's day is not the row's: yesterday stays");
      // The same pass at home raises yesterday's short night.
      debugPhoneUtcOffset = const Duration(hours: 5, minutes: 30);
      setTestClockTo(DateTime.utc(2026, 12, 22, 2, 30)); // 08:00 IST
      await put(21, 4, 'health_connect');
      answer = [
        s(DateTime.utc(2026, 12, 20, 17, 30), DateTime.utc(2026, 12, 21, 1, 30)),
        s(DateTime.utc(2026, 12, 21, 17, 30), DateTime.utc(2026, 12, 22, 2, 30)),
      ];
      expect(await syncSleepNights(read), isTrue);
      expect(row(21)!['sleep_hours'], 8);
      expect(row(22)!['sleep_hours'], 9);
    });
  });
}
