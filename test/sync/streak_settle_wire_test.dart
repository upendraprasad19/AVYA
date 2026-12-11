// OI-674 on the wire (real SDK client against the stub server): what a device
// in server mode sends for its streak freezes, and what it no longer sends.
// The rule itself: test/sql/streak_settle_local.sh; the device logic:
// test/contracts/streak_settle_behavioral_test.dart.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/sync/sched_unpushed_swaps.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/legacy_freeze_path.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

class _FakeTimer implements Timer {
  @override
  void cancel() {}
  @override
  bool get isActive => true;
  @override
  int get tick => 0;
}

void main() {
  final h = SyncHarness();
  final settle = StreakSettle.instance;

  List<StubRequest> rpc(String name) =>
      h.server.requests.where((r) => r.rpcName == name).toList();
  List<StubRequest> progressWrites() => h.server.requests
      .where((r) => r.table == 'user_progress' && r.isWrite)
      .toList();
  Map<String, dynamic> prog() => UserRepository.instance.getProgress()!;

  Future<void> sched(String date, String status, {String type = 'PUSH'}) =>
      HiveService.instance.workoutBox
          .put('schedule_$date', {'type': type, 'status': status});

  Map<String, dynamic> okAnswer({
    required int available,
    List<String> used = const [],
    Map<String, String> verdicts = const {},
    List<String> spent = const [],
  }) =>
      {
        'status': 'ok',
        'server_ist_date': '2026-12-11',
        'row': {
          'available': available,
          'used_dates': used,
          'last_refill': '2026-12-07',
          'grant_done': true,
          'version': 60,
          'last_gap_reset': null,
        },
        'verdicts': [
          for (final e in verdicts.entries) {'d': e.key, 'verdict': e.value},
        ],
        'spent_now': spent,
        'refunded_now': <String>[],
        'completions': <Map<String, dynamic>>[],
      };

  setUp(() async {
    await h.setUp();
    h.server.clear();
    settle.resetForTests();
    settle.timerForTests = (_, __) => _FakeTimer();
    settle.planPushForTests = () async {};
    SyncService.pausedForSimulation = false;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    setTestClockTo(DateTime(2026, 12, 11, 10));
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'onboarding_completed_at': '2026-11-01T10:00:00',
    });
    await sched('2026-12-08', 'completed');
    await sched('2026-12-09', 'completed');
    await sched('2026-12-10', 'pending');
    await sched('2026-12-11', 'pending');
    await HiveService.instance.userBox.put('progress', {
      'streak_freezes_available': 1,
      'streak_freeze_used_dates': <String>[],
      'streak_freezes_last_refill': '2026-12-07',
      'streak_freezes_first_pro_grant_done': true,
      'streak_progress_version': 57,
    });
  });

  tearDown(() async {
    await settle.idle;
    settle.resetForTests();
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    resetTestClock();
    await h.tearDown();
  });

  test('W1 the reckon sends ONE settle_streak_freezes call with the date, the candidates and the gap; the answer is the cache',
      () async {
    h.server.rpcResponders['settle_streak_freezes'] = (r) => StubRpcReply(
        200,
        okAnswer(
            available: 0,
            used: ['2026-12-10'],
            verdicts: {'2026-12-10': 'spent'},
            spent: ['2026-12-10']));
    WorkoutRepository.instance.reckonStreakDecayAndPersist();
    await settle.idle;

    final calls = rpc('settle_streak_freezes');
    expect(calls, hasLength(1));
    expect(calls.single.body, {
      'p_client_ist_date': '2026-12-11',
      'p_candidates': [
        {'d': '2026-12-10', 'local_newer': false}
      ],
      'p_gap_start': null,
      'p_history_ready': true,
    });
    expect(prog()['streak_freezes_available'], 0);
    expect(prog()['streak_freeze_used_dates'], ['2026-12-10']);
    expect(prog()['streak_progress_version'], 60);
    expect(rpc('update_streak_progress'), isEmpty);
  });

  test('W2 no device freeze push in server mode: syncFreezes and every freeze body send no old RPC and no flag upsert',
      () async {
    h.server.rpcResponders['settle_streak_freezes'] =
        (r) => StubRpcReply(200, okAnswer(available: 1));
    final svc = StreakProgressService.instance;
    await SyncService.instance.syncFreezes();
    svc.refillIfNewWeek();
    svc.commitRefill(maxFreezes: 3, thisMondayStr: '2026-12-07');
    svc.commitConsume(
        freezesAvailableAfterConsume: 0, usedDatesAfterConsume: ['2026-12-10']);
    svc.resetToFreeCapOnLapse();
    await SyncService.instance.syncFreezes();
    await settle.idle;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(rpc('update_streak_progress'), isEmpty);
    expect(
        progressWrites().where((r) =>
            '${r.body}'.contains('streak_freezes_first_pro_grant_done')),
        isEmpty,
        reason: 'the grant flag upsert is the old push too');
    expect(rpc('settle_streak_freezes'), isNotEmpty);
  });

  test('W2b the same calls on the old path DO push (the mutation of W2 is observable)', () async {
    await engageDeviceFreezeSwitch();
    h.server.rpcResponders['update_streak_progress'] =
        (r) => const StubRpcReply(200, 58);
    await SyncService.instance.syncFreezes();
    expect(rpc('update_streak_progress'), hasLength(1));
    expect(rpc('settle_streak_freezes'), isEmpty);
    await releaseDeviceFreezeSwitch();
  });

  test('W3 a missing function (PGRST202) or a 503: ONE request, nothing changes, the run stays owed', () async {
    h.server.rpcResponders['settle_streak_freezes'] = (r) => const StubRpcReply(
        404, {'code': 'PGRST202', 'message': 'Could not find the function'});
    WorkoutRepository.instance.reckonStreakDecayAndPersist();
    await settle.idle;
    expect(rpc('settle_streak_freezes'), hasLength(1));
    expect(prog()['streak_freezes_available'], 1);
    expect(settle.lastOutcome, SettleOutcome.failed);
    expect(StreakSettle.serverMode, true,
        reason: 'a missing function is a failure, never a fallback to local spending');

    h.server.clear();
    h.server.rpcResponders['settle_streak_freezes'] =
        (r) => const StubRpcReply(503, {'code': 'PGRST002', 'message': 'x'});
    settle.request('retry');
    await settle.idle;
    expect(rpc('settle_streak_freezes'), hasLength(1),
        reason: 'the SDK retry is off: a spend decision is never sent four times');
    expect(prog()['streak_freezes_available'], 1);
  });

  test('W4 a server-mode restore replaces the cache and pushes nothing back', () async {
    await HiveService.instance.userBox.put('progress', {
      'streak_freezes_available': 0,
      'streak_freeze_used_dates': ['2026-12-10'],
      'streak_freezes_last_refill': '2026-12-14', // local "newer": the old merge pushes
      'streak_freezes_first_pro_grant_done': true,
      'streak_progress_version': 57,
    });
    await SyncService.instance.restoreFreezesForTest(kTestUserId, preFetched: {
      'streak_freezes_available': 1,
      'streak_freezes_used_dates': ['2026-12-10', 'refund:2026-12-10'],
      'streak_freezes_last_refill': '2026-12-07',
      'streak_freezes_first_pro_grant_done': true,
      'streak_progress_version': 58,
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(prog()['streak_freezes_available'], 1);
    expect(prog()['streak_freezes_last_refill'], '2026-12-07');
    expect(rpc('update_streak_progress'), isEmpty);
  });

  test('W1b an unpushed swap goes out on the wire as local_newer: true', () async {
    await SchedUnpushedSwaps.markAll(
        HiveService.instance.workoutBox, ['2026-12-10']);
    addTearDown(SchedUnpushedSwaps.resetForUser);
    h.server.rpcResponders['settle_streak_freezes'] = (r) => StubRpcReply(
        200, okAnswer(available: 1, verdicts: {'2026-12-10': 'unknown'}));
    WorkoutRepository.instance.reckonStreakDecayAndPersist();
    await settle.idle;

    final calls = rpc('settle_streak_freezes');
    expect(calls, hasLength(1));
    expect(
        calls.single.body,
        containsPair('p_candidates', [
          {'d': '2026-12-10', 'local_newer': true}
        ]));
  });

  test('W2c positive control: the grant-flag upsert W2 looks for IS recorded on the old path', () async {
    await engageDeviceFreezeSwitch();
    h.server.rpcResponders['update_streak_progress'] =
        (r) => const StubRpcReply(200, 58);
    await SyncService.instance.syncFreezes();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(
        progressWrites().where((r) =>
            '${r.body}'.contains('streak_freezes_first_pro_grant_done')),
        hasLength(1),
        reason: 'the stub does record this write, so W2\'s empty result means something');
    await releaseDeviceFreezeSwitch();
  });

  test('W5 the week push and settleCandidates fingerprint the same rows (K06)', () async {
    final wb = HiveService.instance.workoutBox;
    await wb.put('current_plan', {'phase': 1});
    await MigratedKey.write('plan_start_date', '2026-12-07');
    await MigratedKey.write('plan_end_date', '2026-12-13');
    expect(WorkoutRepository.instance.settleCandidates().single.localNewer, false,
        reason: 'control: no confirmed week yet is not newer');

    await SyncService.instance.pushWorkoutPlanForSyncDomain();
    expect(h.server.writesTo('user_schedule_weeks'), hasLength(1),
        reason: 'the real push sent the week');

    final after = WorkoutRepository.instance.settleCandidates();
    expect(after.map((c) => c.date), ['2026-12-10']);
    expect(after.single.localNewer, false,
        reason: 'the week the push confirmed is the week the walk compares');

    // One local row of the confirmed week changes.
    await wb.put('schedule_2026-12-09',
        {'type': 'PUSH', 'status': 'completed', 'x': 1});
    expect(WorkoutRepository.instance.settleCandidates().single.localNewer, true);
  });
}
