// OI-674 (plan docs/plans/streak-freeze-spend-integrity.md 6.2): the server
// decides every streak-freeze spend, credit and refund; a device asks
// (`StreakSettle`) and caches the answer.
//
// Behavioral: real Hive, the real streak walk, the real freeze service; the
// ONE network call is a stub that records what was sent and answers what the
// test queued (the function itself is proven in test/sql/streak_settle_local.sh).
//
// Calendar (IST): Mon 2026-12-07 .. Fri 12-11. "Today" is Fri 2026-12-11 unless
// a case says otherwise; this week's Monday is 2026-12-07.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/sync/sched_unpushed_swaps.dart';
import 'package:icanbefitter/core/services/sync/sched_week_rows.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/legacy_freeze_path.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.wait, this.fire);
  final Duration wait;
  final void Function() fire;
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled;
  @override
  int get tick => 0;
}

void main() {
  late Directory tempDir;
  final settle = StreakSettle.instance;
  final sent = <Map<String, dynamic>>[];
  final answers = <Object? Function(Map<String, dynamic>)>[];
  final timers = <_FakeTimer>[];
  var planPushes = 0;
  var clockMs = 0;

  Map<String, dynamic> prog() => UserRepository.instance.getProgress()!;
  int stock() => prog()['streak_freezes_available'] as int;
  List<String> used() =>
      (prog()['streak_freeze_used_dates'] as List).map((e) => '$e').toList();
  Map<String, dynamic> state() {
    final raw = HiveService.instance.userBox.get(StreakSettle.stateKey);
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  List<String> sentDates(int i) => [
        for (final c in sent[i]['p_candidates'] as List)
          '${(c as Map)['d']}${c['local_newer'] == true ? '!' : ''}',
      ];

  Future<void> sched(String date, String status, {String type = 'PUSH'}) =>
      HiveService.instance.workoutBox
          .put('schedule_$date', {'type': type, 'status': status});

  Future<void> progress({
    required int stock,
    String? stamp = '2026-12-07',
    List<String> used = const [],
    bool grant = false,
    int version = 3,
  }) =>
      HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': stock,
        'streak_freeze_used_dates': used,
        if (stamp != null) 'streak_freezes_last_refill': stamp,
        'streak_freezes_first_pro_grant_done': grant,
        'streak_progress_version': version,
      });

  /// Mon..Wed completed, Thu 12-10 planned (the founder's day), Fri = today.
  Future<void> founderWeek() async {
    await sched('2026-12-07', 'completed');
    await sched('2026-12-08', 'completed');
    await sched('2026-12-09', 'completed');
    await sched('2026-12-10', 'pending');
    await sched('2026-12-11', 'pending');
  }

  Map<String, dynamic> ok({
    required int available,
    List<String> usedDates = const [],
    String? stamp = '2026-12-07',
    bool grant = false,
    int version = 4,
    String? gap,
    Map<String, String> verdicts = const {},
    List<String> spent = const [],
    List<String> refunded = const [],
    List<Map<String, dynamic>> completions = const [],
  }) =>
      {
        'status': 'ok',
        'server_ist_date': '2026-12-11',
        'row': {
          'available': available,
          'used_dates': usedDates,
          'last_refill': stamp,
          'grant_done': grant,
          'version': version,
          'last_gap_reset': gap,
        },
        'verdicts': [
          for (final e in verdicts.entries) {'d': e.key, 'verdict': e.value},
        ],
        'spent_now': spent,
        'refunded_now': refunded,
        'credited': false,
        'granted': false,
        'clamped': false,
        'gap_reset': false,
        'completions': completions,
      };

  Future<void> ask(String trigger) async {
    settle.request(trigger);
    await settle.idle;
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.instance.restoreCompletedTick.value = 0;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    SyncService.pausedForSimulation = false;
    setTestClockTo(DateTime(2026, 12, 11, 10));
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'onboarding_completed_at': '2026-11-01T10:00:00',
    });
    sent.clear();
    answers.clear();
    timers.clear();
    planPushes = 0;
    clockMs = DateTime(2026, 12, 11, 10).millisecondsSinceEpoch;
    settle.resetForTests();
    settle.nowMs = () => clockMs;
    settle.rpcForTests = (params) async {
      sent.add(Map<String, dynamic>.from(params));
      if (answers.isEmpty) throw StateError('no answer queued');
      return answers.removeAt(0)(params);
    };
    settle.timerForTests = (wait, fire) {
      final t = _FakeTimer(wait, fire);
      timers.add(t);
      return t;
    };
    settle.planPushForTests = () async => planPushes++;
    settle.visibleForTests = () => true;
  });

  tearDown(() async {
    await settle.idle;
    settle.resetForTests();
    resetTestClock();
    SyncService.pausedForSimulation = false;
    SyncService.instance.restoreCompletedTick.value = 0;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SchedUnpushedSwaps.resetForUser();
    await tearDownHiveForTests(tempDir);
  });

  group('the founder case and the verdicts', () {
    test('D1 a day completed on another device: nothing is debited, the row turns completed, the cache is the answer',
        () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(
            available: 1,
            verdicts: {'2026-12-10': 'completed'},
            completions: [
              {
                'scheduled_date': '2026-12-10',
                'completed_at': '2026-12-10T04:28:55.000Z',
                'duration_seconds': 3000,
                'workout_name': 'Push + Core',
              }
            ],
          ));
      // The reckon is the trigger the stale tab fired at midnight.
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settle.idle;
      await Future<void>.delayed(Duration.zero);

      expect(sent, hasLength(1));
      expect(sent.single['p_client_ist_date'], '2026-12-11');
      expect(sentDates(0), ['2026-12-10']);
      expect(stock(), 1, reason: 'no local debit');
      expect(used(), isEmpty);
      expect(prog()['streak_freeze_just_used'], isNot(true));
      final row = HiveService.instance.workoutBox.get('schedule_2026-12-10') as Map;
      expect(row['status'], 'completed');
      expect(WorkoutRepository.instance.currentStreak(), 4);
      expect(settle.lastOutcome, SettleOutcome.ok);
      expect(SyncService.instance.restoreCompletedTick.value, 1,
          reason: 'completion rows were written: the screens follow');
    });

    test('D1b the reckon itself never spends in server mode, whatever the answer', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => throw const SocketException('offline'));
      final shown = WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settle.idle;
      expect(stock(), 1);
      expect(used(), isEmpty);
      expect(shown, 3, reason: 'the shown streak still simulates the cover');
    });

    test('D2 / D18 / D24 not_workout hides the day only while the local row is unchanged', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'not_workout'}));
      await ask('reckon');
      expect(sent, hasLength(1));
      expect(stock(), 1);
      expect(settle.notWorkoutDates().keys, ['2026-12-10']);
      expect(WorkoutRepository.instance.settleCandidates(), isEmpty,
          reason: 'a hidden day is not sent again');
      // Hidden means: not a miss, so the simulated stock is not used for it.
      await progress(stock: 0);
      expect(WorkoutRepository.instance.currentStreak(), 3,
          reason: 'the chain passes the hidden day with no stock');

      // D24: the old path does not read the memory.
      await engageDeviceFreezeSwitch();
      expect(WorkoutRepository.instance.currentStreak(), 0);
      await releaseDeviceFreezeSwitch();
      settle.nowMs = () => clockMs;

      // D18: the row changes (swapped back): the entry stops applying.
      await HiveService.instance.workoutBox.put('schedule_2026-12-10',
          {'type': 'PUSH', 'status': 'pending', 'arranged_at_ms': 5});
      expect(WorkoutRepository.instance.currentStreak(), 0);
      expect(
          WorkoutRepository.instance.settleCandidates().map((c) => c.date),
          ['2026-12-10']);

      // Sent again, the server now calls it a miss: the memory forgets the day,
      // so a row that later returns to its old shape is not hidden again.
      answers.add((_) => ok(available: 0, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(sentDates(1), ['2026-12-10']);
      expect(settle.notWorkoutDates(), isEmpty);
      await sched('2026-12-10', 'pending');
      expect(WorkoutRepository.instance.currentStreak(), 0);
    });

    test('D3 spent: the cache follows, the notice counts it; a refund lowers the notice', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(
            available: 0,
            usedDates: ['2026-12-10'],
            verdicts: {'2026-12-10': 'spent'},
            spent: ['2026-12-10'],
          ));
      final before = StreakProgressService.instance.freezeCacheTick.value;
      await ask('reckon');
      expect(stock(), 0);
      expect(used(), ['2026-12-10']);
      expect(prog()['streak_freeze_just_used'], true);
      expect(prog()['streak_freeze_just_used_count'], 1);
      expect(StreakProgressService.instance.freezeCacheTick.value,
          greaterThan(before));
      expect(WorkoutRepository.instance.currentStreak(), 3);

      // Ten minutes later another device's completion makes the server refund.
      clockMs += 11 * 60 * 1000;
      answers.add((_) => ok(
            available: 1,
            usedDates: ['2026-12-10', 'refund:2026-12-10'],
            version: 5,
            refunded: ['2026-12-10'],
          ));
      await ask('tick');
      expect(sent, hasLength(2));
      expect(stock(), 1);
      expect(used(), ['2026-12-10', 'refund:2026-12-10']);
      expect(prog()['streak_freeze_just_used'], false);
      expect(prog()['streak_freeze_just_used_count'], 0);
    });
  });

  group('failures', () {
    test('D4 an error changes nothing, stays owed and retries on the ladder', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => throw const SocketException('down'));
      await ask('reckon');
      expect(stock(), 1);
      expect(used(), isEmpty);
      expect(state()['owed'], true);
      expect(settle.lastOutcome, SettleOutcome.failed);
      expect(timers.single.wait, const Duration(seconds: 20));

      // A plain trigger while the retry waits does not call again.
      await ask('reckon');
      expect(sent, hasLength(1));

      // The retry fires; it fails again: the next step of the ladder.
      answers.add((_) => 'not a map');
      timers.last.fire();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(timers.last.wait, const Duration(minutes: 1));

      // A resume does not wait for the timer.
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'completed'}));
      await ask('resume');
      expect(sent, hasLength(3));
      expect(state()['owed'], false);
      expect(timers.last.cancelled, true);
    });

    test('D5 clock mismatch: nothing adopted, then ok', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => {'status': 'clock_mismatch', 'server_ist_date': '2026-12-12'});
      await ask('reckon');
      expect(settle.lastOutcome, SettleOutcome.clockMismatch);
      expect(stock(), 1);
      expect(state()['owed'], true);
      answers.add((_) => ok(available: 0, usedDates: ['2026-12-10'], spent: ['2026-12-10']));
      timers.last.fire();
      await settle.idle;
      expect(stock(), 0);
      expect(settle.lastOutcome, SettleOutcome.ok);
    });

    test('D7 the owner changes before the answer: the answer is dropped', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 0, usedDates: ['2026-12-10'], spent: ['2026-12-10']);
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      gate.complete();
      await settle.idle;
      expect(stock(), 1);
      expect(used(), isEmpty);
      expect(settle.lastOutcome, SettleOutcome.dropped);
    });

    test('D7b the completions writer puts nothing for a changed owner', () async {
      await founderWeek();
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      final wrote = await SyncService.instance.applySettledCompletions(kTestUserId, [
        {'scheduled_date': '2026-12-10', 'completed_at': '2026-12-10T04:28:55.000Z'},
      ]);
      expect(wrote, false);
      expect((HiveService.instance.workoutBox.get('schedule_2026-12-10') as Map)['status'], 'pending');
    });

    test('D13 a disabled server: the old bodies own the freezes for the session', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => {'status': 'disabled'});
      await ask('reckon');
      await Future<void>.delayed(Duration.zero);
      expect(StreakSettle.serverMode, false);
      expect(settle.lastOutcome, SettleOutcome.disabled);
      // The old reckon ran once (restore settled): it spends locally.
      expect(stock(), 0);
      expect(used(), ['2026-12-10']);
      expect(sent, hasLength(1), reason: 'no further settle call');
      // A user change forgets the answer.
      settle.resetForUser();
      expect(StreakSettle.serverMode, true);
    });
  });

  group('when a run happens', () {
    test('D6 one run at a time; a request during a run makes one more check follow', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 1, verdicts: {'2026-12-10': 'completed'}, completions: [
          {'scheduled_date': '2026-12-10', 'completed_at': '2026-12-10T04:28:55.000Z'},
        ]);
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      settle.request('refill_check');
      settle.request('sync_freezes');
      expect(sent, hasLength(1), reason: 'no second call while one is in flight');
      // Something new to ask appears while the first call is out.
      await sched('2026-12-04', 'pending');
      await sched('2026-12-05', 'completed');
      await sched('2026-12-06', 'rest', type: 'rest');
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-04': 'unfundable'}));
      gate.complete();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(sentDates(1), ['2026-12-04']);
    });

    test('D6b a request that arrives during a run is not lost: its change is asked right after', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 1, verdicts: {'2026-12-10': 'no_stock'});
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      // A gap reset is decided while the call is out (no new candidate: only
      // the request made during the run can carry it).
      StreakProgressService.instance.resetFreezesAfterGap(gapDays: 9);
      expect(sent, hasLength(1));
      expect(sent.single['p_gap_start'], isNull);
      answers.add((_) => ok(available: 0, gap: '2026-12-11', verdicts: {'2026-12-10': 'no_stock'}));
      gate.complete();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(sent[1]['p_gap_start'], '2026-12-11');
      expect(stock(), 0);
    });

    test('D6c a server-side cause that arrives during a run runs right after it', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 1, verdicts: {'2026-12-10': 'no_stock'});
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      StreakProgressService.instance.grantFirstProFreezes(); // PRO was just bought
      expect(sent, hasLength(1));
      answers.add((_) => ok(available: 3, grant: true, version: 5));
      gate.complete();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(stock(), 3);
    });

    test('D8 nothing owed: no call inside 10 minutes, one after; a new missed day asks at once', () async {
      await founderWeek();
      await sched('2026-12-04', 'pending'); // an old broken streak, before the stamp
      await progress(stock: 0);
      answers.add((_) => ok(available: 0, verdicts: {
            '2026-12-10': 'no_stock',
          }));
      await ask('reckon');
      expect(sent, hasLength(1));
      expect(state()['owed'], false);
      expect(timers, isEmpty, reason: 'a broken streak is not a failure: no retry timer');

      for (final t in ['reckon', 'refill_check', 'sync_freezes', 'tick', 'resume']) {
        await ask(t);
      }
      expect(sent, hasLength(1), reason: 'an unfunded miss costs no further call');

      clockMs += 10 * 60 * 1000;
      answers.add((_) => ok(available: 0, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('tick');
      expect(sent, hasLength(2), reason: 'stale after 10 minutes');

      // The local picture changes: asked at once.
      await HiveService.instance.workoutBox.put('schedule_2026-12-10',
          {'type': 'rest', 'status': 'rest'});
      await sched('2026-12-09', 'pending');
      answers.add((_) => ok(available: 0, verdicts: {'2026-12-09': 'no_stock'}));
      await ask('reckon');
      expect(sent, hasLength(3));
      expect(sentDates(2), ['2026-12-09']);
    });

    test('D8b a new IST day asks again', () async {
      await founderWeek();
      await progress(stock: 0);
      answers.add((_) => ok(available: 0, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      setTestClockTo(DateTime(2026, 12, 12, 0, 1));
      clockMs += 60 * 1000;
      answers.add((_) => ok(available: 0));
      await ask('reckon');
      expect(sent, hasLength(2));
      expect(sent[1]['p_client_ist_date'], '2026-12-12');
    });

    test('D8c a server-side cause (PRO grant, lapse) asks even on a fresh answer; a granted flag asks nothing', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'completed'}));
      await ask('reckon');
      expect(sent, hasLength(1));

      answers.add((_) => ok(available: 3, grant: true, version: 5));
      StreakProgressService.instance.grantFirstProFreezes();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(stock(), 3);
      expect(prog()['streak_freezes_first_pro_grant_done'], true);

      StreakProgressService.instance.grantFirstProFreezes();
      await settle.idle;
      expect(sent, hasLength(2), reason: 'flag cached true: every PRO boot is silent');

      answers.add((_) => ok(available: 1, grant: true, version: 6));
      StreakProgressService.instance.resetToFreeCapOnLapse();
      await settle.idle;
      expect(sent, hasLength(3));
      expect(stock(), 1);
      StreakProgressService.instance.resetToFreeCapOnLapse();
      await settle.idle;
      expect(sent, hasLength(3), reason: 'nothing above the free cap: no forced call');
    });

    test('D21 the tick asks only while the app is visible', () async {
      await founderWeek();
      await progress(stock: 1);
      settle.visibleForTests = () => false;
      settle.tick();
      await settle.idle;
      expect(sent, isEmpty);
      settle.visibleForTests = () => true;
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'completed'}));
      settle.tick();
      await settle.idle;
      expect(sent, hasLength(1));
    });

    test('guards: no call with the device switch, in a simulation, or for another live user', () async {
      await founderWeek();
      await progress(stock: 1);
      SyncService.pausedForSimulation = true;
      await ask('reckon');
      SyncService.pausedForSimulation = false;
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      await ask('reckon');
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      await engageDeviceFreezeSwitch();
      settle.rpcForTests = (p) async {
        sent.add(p);
        return ok(available: 1);
      };
      await ask('reckon');
      expect(sent, isEmpty);
    });

    test('the adopted stock lets the walk reach an older miss: one more run, at once', () async {
      await sched('2026-12-07', 'completed');
      await sched('2026-12-08', 'pending');
      await sched('2026-12-09', 'completed');
      await sched('2026-12-10', 'pending');
      await sched('2026-12-11', 'pending');
      await progress(stock: 0); // the walk stops at 12-10: 12-08 is not visited
      expect(WorkoutRepository.instance.settleCandidates().map((c) => c.date), ['2026-12-10']);
      answers.add((_) => ok(
            available: 0,
            usedDates: ['2026-12-10'],
            verdicts: {'2026-12-10': 'spent'},
            spent: ['2026-12-10'],
            stamp: '2026-12-07',
          ));
      answers.add((_) => ok(
            available: 0,
            usedDates: ['2026-12-10'],
            verdicts: {'2026-12-08': 'no_stock'},
          ));
      await ask('reckon');
      expect(sent, hasLength(2));
      expect(sentDates(1), ['2026-12-08']);
      expect(state()['owed'], false);
    });
  });

  group('candidates', () {
    test('D9 / D20 the candidates are the fresh misses of the real walk; the collector changes nothing', () async {
      // newest first: 12-10 miss, 12-09 covered (ledger), 12-08 rest, 12-07 moved,
      // 12-04 miss, 12-03 completed, 12-02 miss (stock gone: the walk stops).
      await sched('2026-12-11', 'pending');
      await sched('2026-12-10', 'pending');
      await sched('2026-12-09', 'pending');
      await sched('2026-12-08', 'rest', type: 'rest');
      await sched('2026-12-07', 'moved');
      await sched('2026-12-06', 'rest', type: 'rest');
      await sched('2026-12-05', 'rest', type: 'rest');
      await sched('2026-12-04', 'pending');
      await sched('2026-12-03', 'completed');
      await sched('2026-12-02', 'pending');
      await sched('2026-12-01', 'pending');
      await progress(stock: 2, stamp: '2026-11-30', used: ['2026-12-09']);
      final streakBefore = WorkoutRepository.instance.currentStreak();
      final c = WorkoutRepository.instance.settleCandidates();
      // Credit due (stamp before this Monday): 12-10 waits (CUTOFF) and is still
      // a candidate; 12-04 and 12-02 take the two freezes; 12-01 has none: the
      // walk stops there, and it is the last candidate.
      expect(c.map((e) => e.date), ['2026-12-10', '2026-12-04', '2026-12-02', '2026-12-01']);
      expect(c.every((e) => !e.localNewer), true);
      expect(WorkoutRepository.instance.currentStreak(), streakBefore);
      expect(stock(), 2, reason: 'collecting is read-only');
      expect(used(), ['2026-12-09']);
    });

    test('D9b the walk stops where it stops today: nothing beyond the HORIZON is collected', () async {
      await sched('2026-12-11', 'pending');
      await sched('2026-12-10', 'pending');
      for (final d in ['2026-12-09', '2026-12-08', '2026-12-07', '2026-12-06', '2026-12-05']) {
        await sched(d, 'rest', type: 'rest');
      }
      await sched('2026-12-04', 'pending'); // before the stamped Monday: unfundable, stop
      await sched('2026-12-03', 'pending');
      await progress(stock: 3);
      expect(WorkoutRepository.instance.settleCandidates().map((e) => e.date),
          ['2026-12-10', '2026-12-04']);
    });

    test('D9c / D19 / D23 local_newer: an unpushed swap, or a confirmed week that differs; never an absent entry',
        () async {
      await founderWeek();
      await progress(stock: 1);
      final box = HiveService.instance.workoutBox;
      // D23: no index entry, no swap marker.
      expect(WorkoutRepository.instance.settleCandidates().single.localNewer, false);

      // The week was confirmed with exactly these rows: not newer.
      final fp = SchedWeekRows.weekFingerprint(box, '2026-12-07')!;
      await box.put(SyncSkipDomain.schedWeek.indexKey, {'2026-12-07': fp});
      expect(WorkoutRepository.instance.settleCandidates().single.localNewer, false);

      // D19: the week changes locally after the confirm (regenerate, assign).
      await box.put('schedule_2026-12-09', {'type': 'PUSH', 'status': 'completed', 'x': 1});
      expect(WorkoutRepository.instance.settleCandidates().single.localNewer, true);

      // Confirmed again: false again.
      await box.put(SyncSkipDomain.schedWeek.indexKey,
          {'2026-12-07': SchedWeekRows.weekFingerprint(box, '2026-12-07')!});
      expect(WorkoutRepository.instance.settleCandidates().single.localNewer, false);

      // A swap of that day that the push has not confirmed.
      await SchedUnpushedSwaps.markAll(box, ['2026-12-10']);
      expect(WorkoutRepository.instance.settleCandidates().single.localNewer, true);
      expect(settle.digestOf(WorkoutRepository.instance.settleCandidates()),
          contains('2026-12-10!'));
    });

    test('D8d the push and the helper fingerprint the same rows', () async {
      await founderWeek();
      final box = HiveService.instance.workoutBox;
      final grouped = SchedWeekRows.groupByWeek(
          SchedWeekRows.collectSchedules(box.keys, box.get));
      expect(SchedWeekRows.weekFingerprint(box, '2026-12-07'),
          SchedWeekRows.fingerprintOfWeek(grouped.byWeek['2026-12-07']!));
      expect(SchedWeekRows.weekFingerprint(box, '2026-11-30'), isNull);
    });

    test('the list is bounded by the walk itself: it stops at the first unfunded miss', () async {
      final day = DateTime(2026, 12, 11);
      for (var i = 0; i < 80; i++) {
        final d = day.subtract(Duration(days: i));
        await sched(
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
            'pending');
      }
      await HiveService.instance.userBox.put('profile', {
        'id': 'A',
        'onboarding_completed_at': '2026-01-01T10:00:00',
      });
      await progress(stock: 3, stamp: null);
      // A null stamp has no horizon and no cutoff: three covered, the fourth
      // stops the walk. (`maxCandidates` = 60 is the function's own limit and is
      // kept as a guard; no walk can reach it.)
      expect(WorkoutRepository.instance.settleCandidates(), hasLength(4));
      expect(4, lessThanOrEqualTo(StreakSettle.maxCandidates));
    });
  });

  group('unknown, gap and rescue', () {
    test('D16 unknown: ONE plan push per digest, owed, nothing spent; ok once the cloud has the week', () async {
      await founderWeek();
      await progress(stock: 1);
      await SchedUnpushedSwaps.markAll(HiveService.instance.workoutBox, ['2026-12-10']);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'unknown'}));
      await ask('reckon');
      expect(sentDates(0), ['2026-12-10!']);
      expect(planPushes, 1);
      expect(stock(), 1);
      expect(state()['owed'], true);
      expect(settle.lastOutcome, SettleOutcome.unknown);
      expect(timers.last.wait, StreakSettle.unknownRetry);

      // Bursts of triggers while the push is on its way: no call, no second push.
      for (final t in ['reckon', 'refill_check', 'tick']) {
        await ask(t);
      }
      expect(sent, hasLength(1));
      expect(planPushes, 1);

      // The 15-minute retry asks again with the same picture: still unknown,
      // and the plan is NOT pushed a second time for it.
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'unknown'}));
      timers.last.fire();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(planPushes, 1);

      // The push is confirmed: the flag turns false, the digest changes, asked at once.
      SchedUnpushedSwaps.resetForUser();
      await HiveService.instance.workoutBox.delete(kSchedSwapUnpushedKey);
      answers.add((_) => ok(
            available: 0,
            usedDates: ['2026-12-10'],
            verdicts: {'2026-12-10': 'spent'},
            spent: ['2026-12-10'],
          ));
      await ask('reckon');
      expect(sent, hasLength(3));
      expect(sentDates(2), ['2026-12-10']);
      expect(stock(), 0);
      expect(state()['owed'], false);
    });

    test('D14 / D22 the gap date is sent until the server acknowledges it; a restore leaves it alone', () async {
      await founderWeek();
      await progress(stock: 2);
      answers.add((_) => throw const SocketException('down'));
      StreakProgressService.instance.resetFreezesAfterGap(gapDays: 9);
      await settle.idle;
      expect(stock(), 2, reason: 'the device zeroes nothing itself');
      expect(sent.single['p_gap_start'], '2026-12-11');
      expect(settle.gapOwed, '2026-12-11');

      // D22: a server-mode restore replaces the five freeze keys only.
      await SyncService.instance.restoreFreezesForTest(kTestUserId, preFetched: {
        'streak_freezes_available': 2,
        'streak_freezes_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 9,
      });
      expect(settle.gapOwed, '2026-12-11');

      // An answer that does not carry the date yet: still owed in the next call.
      answers.add((_) => ok(available: 2, gap: '2026-12-01', version: 10));
      timers.last.fire();
      await settle.idle;
      expect(settle.gapOwed, '2026-12-11');

      clockMs += 11 * 60 * 1000;
      answers.add((_) => ok(available: 0, gap: '2026-12-11', version: 11));
      await ask('tick');
      expect(sent.last['p_gap_start'], '2026-12-11');
      expect(stock(), 0);
      expect(settle.gapOwed, isNull);

      clockMs += 11 * 60 * 1000;
      answers.add((_) => ok(available: 0, gap: '2026-12-11', version: 11));
      await ask('tick');
      expect(sent.last['p_gap_start'], isNull);
    });

    test('a rescued day: the device asks, refunds nothing itself, and keeps asking until the refund comes', () async {
      // Tue 12-08 was missed and paid; today (Fri) it was rescued into Wed 12-09.
      await sched('2026-12-07', 'completed');
      await HiveService.instance.workoutBox.put('schedule_2026-12-08',
          {'type': 'rest', 'status': 'rest', 'rescued_into': '2026-12-09'});
      await sched('2026-12-09', 'completed');
      await sched('2026-12-10', 'completed');
      await sched('2026-12-11', 'pending');
      await progress(stock: 0, used: ['2026-12-08']);
      // The cloud does not hold the rescued row yet.
      answers.add((_) => ok(available: 0, usedDates: ['2026-12-08']));
      final given = StreakProgressService.instance.settleRescueRefunds(isPro: false);
      await settle.idle;
      expect(given, 0);
      expect(stock(), 0);
      expect(used(), ['2026-12-08']);
      expect(sent, hasLength(1));
      expect(state()['owed'], true);
      expect(timers.last.wait, const Duration(seconds: 20));

      answers.add((_) => ok(
            available: 1,
            usedDates: ['2026-12-08', 'refund:2026-12-08'],
            refunded: ['2026-12-08'],
            version: 5,
          ));
      timers.last.fire();
      await settle.idle;
      expect(stock(), 1);
      expect(state()['owed'], false);
    });
  });

  group('no device path writes the freezes in server mode', () {
    Future<Map<String, dynamic>> freezeKeys() async => {
          for (final k in StreakProgressService.freezeCacheKeys) k: prog()[k],
        };

    test('D10 consume, refill, grant, lapse, gap, rescue, clamp and syncFreezes leave the five keys alone', () async {
      await founderWeek();
      await sched('2026-12-04', 'pending');
      await progress(stock: 3, stamp: '2026-11-30', used: ['2026-12-01']);
      final before = await freezeKeys();
      settle.rpcForTests = (p) async {
        sent.add(p);
        throw const SocketException('down');
      };
      final svc = StreakProgressService.instance;
      WorkoutRepository.instance.consumeMissedDayIfFreezeAvailable();
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      expect(svc.refillIfNewWeek(), isNull);
      svc.commitRefill(maxFreezes: 3, thisMondayStr: '2026-12-07');
      svc.commitConsume(
          freezesAvailableAfterConsume: 0, usedDatesAfterConsume: ['2026-12-10']);
      svc.grantFirstProFreezes();
      svc.resetToFreeCapOnLapse();
      svc.resetFreezesAfterGap(gapDays: 9);
      svc.settleRescueRefunds(isPro: true);
      await SyncService.instance.syncFreezes();
      await settle.idle;
      expect(await freezeKeys(), before);
      expect(prog()['streak_freeze_just_used'], isNot(true));
    });

    test('D12 the device switch and a simulation select the old bodies', () async {
      await founderWeek();
      await progress(stock: 1);
      await engageDeviceFreezeSwitch();
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      expect(stock(), 0);
      expect(used(), ['2026-12-10']);
      expect(sent, isEmpty);

      await releaseDeviceFreezeSwitch();
      await progress(stock: 1);
      SyncService.pausedForSimulation = true;
      expect(StreakSettle.serverMode, false);
      StreakProgressService.instance.grantFirstProFreezes();
      expect(stock(), 3);
    });

    test('D15 the reckon stores the read-only count', () async {
      await founderWeek();
      await progress(stock: 1);
      settle.rpcForTests = (p) async => throw const SocketException('down');
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settle.idle;
      await Future<void>.delayed(Duration.zero);
      expect(prog()['current_streak_days'], 3);
    });
  });

  group('the ONE replace rule', () {
    final cloud = {
      'streak_freezes_available': 2,
      'streak_freezes_used_dates': ['2026-12-01', 'refund:2026-12-01'],
      'streak_freezes_last_refill': '2026-11-30',
      'streak_freezes_first_pro_grant_done': false,
      'streak_progress_version': 9,
    };

    test('pure: the cloud values exactly, the version the higher one', () {
      final local = {
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': ['2026-12-01', '2026-12-10'],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': true,
        'streak_progress_version': 12,
        'current_phase': 4,
      };
      final next = StreakProgressService.replaceFreezeKeysFromCloud(local, cloud);
      expect(next, {
        'streak_freezes_available': 2,
        'streak_freeze_used_dates': ['2026-12-01', 'refund:2026-12-01'],
        'streak_freezes_last_refill': '2026-11-30',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 12,
      });
      expect(
          StreakProgressService.replaceFreezeKeysFromCloud(
              {'streak_progress_version': 3}, cloud)['streak_progress_version'],
          9);
      // A half-read row never blanks the cache; a null stamp is a value.
      expect(StreakProgressService.replaceFreezeKeysFromCloud(local, {'x': 1}), isEmpty);
      expect(
          StreakProgressService.replaceFreezeKeysFromCloud(
              local, {'streak_freezes_last_refill': null}),
          {'streak_freezes_last_refill': null});
      expect(
          StreakProgressService.replaceFreezeKeysFromCloud(
              local, {'streak_freezes_available': 8})['streak_freezes_available'],
          3);
    });

    test('D11a the freeze restore replaces (a lower-wins merge would keep 0 and the union)', () async {
      await progress(stock: 0, used: ['2026-12-01', '2026-12-10'], stamp: '2026-11-30', version: 4);
      final before = StreakProgressService.instance.freezeCacheTick.value;
      await SyncService.instance.restoreFreezesForTest(kTestUserId, preFetched: cloud);
      expect(stock(), 2);
      expect(used(), ['2026-12-01', 'refund:2026-12-01']);
      expect(prog()['streak_progress_version'], 9);
      expect(StreakProgressService.instance.freezeCacheTick.value, before + 1);
      // Unchanged row: no write, no tick.
      await SyncService.instance.restoreFreezesForTest(kTestUserId, preFetched: cloud);
      expect(StreakProgressService.instance.freezeCacheTick.value, before + 1);
    });

    test('D11b the progress merge replaces the freeze family and asks for no push', () async {
      final local = <String, dynamic>{
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': ['2026-12-01', '2026-12-10'],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': true,
        'streak_progress_version': 4,
        'current_phase': 2,
      };
      final r = UserRepository.mergeCloudProgress(
          local: local, cloud: {...cloud, 'current_phase': 2}, istToday: '2026-12-11');
      expect(r.merged['streak_freezes_available'], 2);
      expect(r.merged['streak_freeze_used_dates'], ['2026-12-01', 'refund:2026-12-01']);
      expect(r.merged['streak_freezes_last_refill'], '2026-11-30');
      expect(r.merged['streak_freezes_first_pro_grant_done'], false);
      expect(r.scheduleFreezeSyncUp, false);
    });

    test('D11c the old path still merges at both sites (lower wins, union)', () async {
      await engageDeviceFreezeSwitch();
      await progress(stock: 0, used: ['2026-12-01', '2026-12-10'], stamp: '2026-11-30', version: 4);
      final plain = {...cloud, 'streak_freezes_used_dates': ['2026-12-01']};
      await SyncService.instance.restoreFreezesForTest(kTestUserId, preFetched: plain);
      expect(stock(), 0);
      expect(used(), ['2026-12-01', '2026-12-10']);
      final r = UserRepository.mergeCloudProgress(
          local: prog(), cloud: {...plain, 'current_phase': 2}, istToday: '2026-12-11');
      expect(r.merged['streak_freezes_available'], 0);
    });

    test('D17 an answer older than the cached version keeps the newer version', () async {
      await progress(stock: 1, version: 12);
      StreakProgressService.instance.adoptServerRow(
          StreakProgressService.cloudRowOfSettleAnswer(
              {'available': 1, 'used_dates': <String>[], 'last_refill': '2026-12-07', 'grant_done': false, 'version': 9}));
      expect(prog()['streak_progress_version'], 12);
    });
  });
}
