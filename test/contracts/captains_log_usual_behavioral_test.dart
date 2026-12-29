// AS2d4: usual sleep and usual steps, from the real writers through the real
// healthBox to `captainsLogProvider`. Expected values are written by hand.
// Plan docs/plans/athlete-state-as2d4-bonus-entries.md, D1 to D3.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';
const _sleep = CaptainsLogKind.usualSleep;
const _steps = CaptainsLogKind.usualSteps;

void main() {
  late Directory tmp;
  final writer = HealthWriteService.instance;

  /// Noon IST, [ago] days before today.
  DateTime noon(int ago) => parseDayKey(istTodayStr())!
      .subtract(Duration(days: ago))
      .add(const Duration(hours: 6, minutes: 30));
  String day(int ago) => istDateStr(noon(ago));

  setUp(() async {
    tmp = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    debugResetCaptainsLogReports();
  });

  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tmp);
  });

  ProviderContainer container({bool brokenFood = false}) {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith(
          (ref) => HiveUserSession.currentOwnerFullId ?? '<anon>'),
      if (brokenFood)
        nutritionHistoryProvider
            .overrideWith((ref) => throw StateError('food')),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  CaptainsLogEntry? entry(CaptainsLogKind kind, [ProviderContainer? c]) =>
      (c ?? container())
          .read(captainsLogProvider)!
          .entries
          .where((e) => e.kind == kind)
          .firstOrNull;
  List<String> lines(CaptainsLogKind kind) =>
      captainsLogTextOf(entry(kind)!).lines;

  Future<void> night(int ago, double hours) => writer.logSleep(
      date: noon(ago),
      hours: hours,
      quality: 'ok',
      source: WriteSource.manual);
  Future<void> walked(int ago, int steps) => writer.raisePastSteps(
      dayKey: day(ago), steps: steps, owner: HiveUserSession.currentOwnerFullId!);
  Future<void> checked(int ago) => writer.markStepsReread(
      dayKey: day(ago), owner: HiveUserSession.currentOwnerFullId!);

  test('nights by hand, from the phone and restored: one middle', () async {
    expect(entry(_sleep), isNull);
    await night(0, 5);
    expect(entry(_sleep)!.state, CaptainsLogState.needsMore);
    expect(captainsLogTextOf(entry(_sleep)!).early,
        'So far about 5h a night, from 1 night.');
    for (var ago = 1; ago <= 6; ago++) {
      await night(ago, 5);
    }
    await writer.keepFullerSleep(
        dayKey: day(7),
        hours: 6.5,
        owner: HiveUserSession.currentOwnerFullId!,
        onlyRaise: false);
    for (var ago = 8; ago <= 13; ago++) {
      // As `_restoreSleepLogs` stores it: no `sleep_hours`.
      await HiveService.instance.healthBox.put('sleep_log_${day(ago)}',
          {'date': day(ago), 'duration_hrs': 8, 'source': 'cloud_restore'});
    }
    // 7 nights of 5 h, one of 6.5, six of 8: the middle of 14 is 5.75 h.
    final e = entry(_sleep)!;
    expect(e.state, CaptainsLogState.known);
    final r = e.reading! as UsualSleepReading;
    expect((r.minutes, r.nights), (350, 14)); // 345 to the nearest ten
    expect(lines(_sleep), ['About 5h 50m']);
  });

  test('steps need the marker of a whole pass, and end the day before it',
      () async {
    expect(entry(_steps), isNull);
    for (var ago = 1; ago <= 11; ago++) {
      await walked(ago, ago == 1 ? 90000 : 7000 + ago);
    }
    expect(entry(_steps)!.state, CaptainsLogState.needsMore);
    // Not checked by a phone yet (the web app never is): the middle so far.
    expect(captainsLogTextOf(entry(_steps)!).early,
        'So far about 7,000 a day, from 11 days.');
    await checked(1);
    // Yesterday was not a whole day at that pass: ten days, 7,002 to 7,011.
    final r = entry(_steps)!.reading! as UsualStepsReading;
    expect((r.steps, r.days), (7000, 10));
    await checked(0);
    expect((entry(_steps)!.reading! as UsualStepsReading).days, 11);
    expect(lines(_steps), ['About 7,000 a day']);
  });

  test('rows that are no count are skipped', () async {
    final box = HiveService.instance.healthBox;
    await box.putAll({
      'step_${day(1)}': {'type': 'step_log', 'steps': 0},
      'step_${day(2)}': {'type': 'step_log', 'steps': 'many'},
      'step_${day(3)}': {'steps': 5000},
      'step_${day(4)}': 5000,
      'step_2026-13-45': {'type': 'step_log', 'steps': 5000},
      'steps_today': 5000,
    });
    expect(HealthReadService.instance.stepsByDay(), isEmpty);
    expect(entry(_steps), isNull);
    await walked(5, 1);
    expect(HealthReadService.instance.stepsByDay(), {day(5): 1.0});
  });

  test('a food history that cannot be read does not touch the two', () async {
    final told = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => told.add(reason);
    await night(0, 7);
    await walked(1, 100);
    final c = container(brokenFood: true);
    expect(entry(_sleep, c)!.state, CaptainsLogState.needsMore);
    expect(entry(_steps, c)!.state, CaptainsLogState.needsMore);
    expect(told, isNot(contains('captains_log_usualSleep')));
    expect(told, contains('captains_log_loggingDays'));
  });

  test('another account has its own', () async {
    for (var ago = 0; ago < 14; ago++) {
      await night(ago, 7);
      await walked(ago + 1, 5000);
    }
    await checked(0);
    expect(entry(_sleep)!.state, CaptainsLogState.known);
    expect(entry(_steps)!.confidence.usable, isTrue);
    await HiveUserSession.openForUser(_otherUser);
    expect(entry(_sleep), isNull);
    expect(entry(_steps), isNull);
  });
}
