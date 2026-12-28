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

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/streak_freeze_clamp_migrator.dart';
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

    test('D6b a restore request waiting for the run to end is not replaced by a later ordinary one', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      final spent = ok(
          available: 0,
          usedDates: ['2026-12-10'],
          verdicts: {'2026-12-10': 'spent'},
          spent: ['2026-12-10']);
      answers.add((_) async {
        await gate.future;
        return spent;
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      settle.request('restore'); // a restore overwrote the cache meanwhile
      settle.request('tick'); // not due on the fresh answer
      answers.add((_) => spent);
      gate.complete();
      await settle.idle;
      expect(sent, hasLength(2),
          reason: 'the restore must be answered by a new call');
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
      expect(WorkoutRepository.instance.settleCandidates().length,
          lessThanOrEqualTo(StreakSettle.maxCandidates));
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
      expect(timers.last.wait, const Duration(minutes: 15),
          reason: 'the literal, not only the constant');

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

  // Code review of PR 501 (B-pass): one case per finding.
  group('B-pass', () {
    test('R1 history not ready (the restore has not settled): the call goes out with NO candidates and says so; the post-restore reckon sends them',
        () async {
      await founderWeek();
      await progress(stock: 0, stamp: '2026-11-30');
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(StreakSettle.historyReady, isFalse);
      // The server judges no day and gives no credit for such a call
      // (harness S47a): the row comes back as it was.
      answers.add((_) => ok(available: 0, stamp: '2026-11-30', version: 3));
      await ask('refill_check');
      expect(sent, hasLength(1));
      expect(sent[0]['p_history_ready'], false);
      expect(sent[0]['p_candidates'], isEmpty,
          reason: 'a device that may lack last week\'s rows names no missed day');
      expect(prog()['streak_freezes_last_refill'], '2026-11-30');

      // Nothing changed: no second call inside the stale bound.
      await ask('refill_check');
      expect(sent, hasLength(1));

      // The marker is set: the flag is part of the digest, so the post-restore
      // reckon asks at once, in full.
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settle.idle;
      expect(sent, hasLength(2));
      expect(sent[1]['p_history_ready'], true);
      expect(sentDates(1), ['2026-12-10']);
    });

    test('R1b history not ready: a server-side cause is still asked and adopted (a new user who buys PRO in the first session gets the grant)',
        () async {
      await progress(stock: 1, grant: false);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      answers.add((_) => ok(available: 3, grant: true, version: 4));
      StreakProgressService.instance.grantFirstProFreezes();
      await settle.idle;
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(1));
      expect(sent[0]['p_history_ready'], false);
      expect(stock(), 3);
      expect(prog()['streak_freezes_first_pro_grant_done'], true);
    });

    test('R1d no missed day at all: the moment the history is ready the device asks again (the credit does not wait for the stale bound)',
        () async {
      for (final d in ['2026-12-07', '2026-12-08', '2026-12-09', '2026-12-10']) {
        await sched(d, 'completed');
      }
      await sched('2026-12-11', 'pending');
      await progress(stock: 0, stamp: '2026-11-30');
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      answers.add((_) => ok(available: 0, stamp: '2026-11-30', version: 3));
      await ask('refill_check');
      expect(sent, hasLength(1));

      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      expect(WorkoutRepository.instance.settleCandidates(), isEmpty,
          reason: 'control: what is sent differs ONLY by the flag');
      answers.add((_) => ok(available: 1, stamp: '2026-12-07', version: 4));
      await ask('refill_check');
      expect(sent, hasLength(2));
      expect(sent[1]['p_history_ready'], true);
      expect(stock(), 1);
    });

    test('R1c a ready device sends the flag true', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'completed'}));
      await ask('reckon');
      expect(sent[0]['p_history_ready'], true);
    });

    test('R2 a session reset while a call is out: the next request starts its own run at once, and the old answer is dropped',
        () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 0, usedDates: ['2026-12-10'], spent: ['2026-12-10'], version: 9);
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(1));

      // SyncService._onUserChanged calls this for the account that signs in.
      settle.resetForUser();
      final gate2 = Completer<void>();
      answers.add((_) async {
        await gate2.future;
        return ok(available: 3, grant: true, version: 5);
      });
      settle.request('pro_grant');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(2),
          reason: 'not folded into the previous run, which ends without reading it');

      // The previous run ends while the live one is still out: it adopts
      // nothing, and it must not clear the live run's single-flight flag.
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(stock(), 1, reason: 'the detached run adopts nothing');
      expect(used(), isEmpty);
      answers.add((_) => ok(available: 3, grant: true, version: 5));
      settle.request('pro_grant');
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(2), reason: 'one run at a time: folded into the live run');

      gate2.complete();
      await settle.idle;
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(3), reason: 'the folded request follows the live run');
      expect(stock(), 3);
      expect(prog()['streak_freezes_first_pro_grant_done'], true);
      expect(prog()['streak_progress_version'], 5);
    });

    test('R3 the mode changes while a call is out (simulation, device switch): the answer is not written over the old path\'s cache',
        () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 0, usedDates: ['2026-12-10'], spent: ['2026-12-10']);
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      SyncService.pausedForSimulation = true;
      gate.complete();
      await settle.idle;
      expect(stock(), 1);
      expect(used(), isEmpty);

      // The sink itself refuses too.
      final wrote = StreakProgressService.instance.adoptServerRow(
          StreakProgressService.cloudRowOfSettleAnswer(
              {'available': 0, 'used_dates': ['2026-12-10'], 'last_refill': '2026-12-07', 'grant_done': false, 'version': 9}),
          spentNow: 1);
      expect(wrote, isFalse);
      expect(stock(), 1);
      SyncService.pausedForSimulation = false;
      expect(
          StreakProgressService.instance.adoptServerRow(
              StreakProgressService.cloudRowOfSettleAnswer(
                  {'available': 0, 'used_dates': ['2026-12-10'], 'last_refill': '2026-12-07', 'grant_done': false, 'version': 9}),
              spentNow: 1),
          isTrue,
          reason: 'the same call in server mode writes (the refusal above is the guard, not the data)');
    });

    test('R4 the run limit ends a chain with something still to ask: owed, and a retry is armed', () async {
      await founderWeek();
      await progress(stock: 1);
      // Every answer is followed by a server-side cause that arrived during it.
      for (var i = 0; i < StreakSettle.maxRunsPerRequest; i++) {
        answers.add((_) {
          settle.request('pro_grant');
          return ok(available: 1, verdicts: {'2026-12-10': 'completed'});
        });
      }
      await ask('reckon');
      expect(sent, hasLength(StreakSettle.maxRunsPerRequest));
      expect(state()['owed'], true);
      expect(timers.where((t) => t.isActive), hasLength(1));
      expect(timers.last.wait, StreakSettle.retryLadder.first);

      // One run fewer ends clean: nothing owed, no timer.
      timers.clear();
      sent.clear();
      for (var i = 0; i < StreakSettle.maxRunsPerRequest - 1; i++) {
        final last = i == StreakSettle.maxRunsPerRequest - 2;
        answers.add((_) {
          if (!last) settle.request('pro_grant');
          return ok(available: 1, verdicts: {'2026-12-10': 'completed'});
        });
      }
      await ask('pro_grant');
      expect(sent, hasLength(StreakSettle.maxRunsPerRequest - 1));
      expect(state()['owed'], false);
      expect(timers.where((t) => t.isActive), isEmpty);
    });

    test('R6 a spend whose answer was lost: the retry\'s row carries it with an empty spent_now, the notice still shows once',
        () async {
      await founderWeek();
      await progress(stock: 1);
      // The server applied the call; the answer never arrived.
      answers.add((_) => throw TimeoutException('lost'));
      await ask('reckon');
      expect(state()['unanswered'], ['2026-12-10']);
      expect(prog()['streak_freeze_just_used'], isNot(true));

      answers.add((_) => ok(available: 0, usedDates: ['2026-12-10'], verdicts: {'2026-12-10': 'covered'}));
      await ask('retry');
      expect(stock(), 0);
      expect(prog()['streak_freeze_just_used'], true);
      expect(prog()['streak_freeze_just_used_count'], 1);
      expect(state().containsKey('unanswered'), isFalse, reason: 'consumed by the adoption');

      // The same row again announces nothing new.
      clockMs += StreakSettle.staleAfter.inMilliseconds;
      answers.add((_) => ok(available: 0, usedDates: ['2026-12-10'], verdicts: {'2026-12-10': 'covered'}));
      await ask('tick');
      expect(prog()['streak_freeze_just_used_count'], 1);
    });

    test('R6b a spend made by ANOTHER device (no unanswered call here) is adopted without a notice', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 0, usedDates: ['2026-12-10'], verdicts: {'2026-12-10': 'covered'}));
      await ask('reckon');
      expect(stock(), 0);
      expect(used(), ['2026-12-10']);
      expect(prog()['streak_freeze_just_used'], isNot(true));
    });

    test('R6d lostSpends: only a date this device sent, that the ledger gained, that the cache lacked and spent_now does not name', () {
      int n(Object? un, List<String> cache, Object? ans, List<String> now) => StreakSettle.lostSpends(
          unanswered: un, cachedLedger: cache, answerLedger: ans, spentNow: now);
      expect(n(null, [], ['2026-12-10'], []), 0);
      expect(n(['2026-12-10'], [], null, []), 0);
      expect(n(['2026-12-10', '2026-12-10'], [], ['2026-12-10', '2026-12-09'], []), 1);
      expect(n(['2026-12-10'], ['2026-12-10'], ['2026-12-10'], []), 0, reason: 'the cache already held it');
      expect(n(['2026-12-10'], [], ['2026-12-10'], ['2026-12-10']), 0, reason: 'this answer names it itself');
      expect(n(['2026-12-10'], [], ['refund:2026-12-10'], []), 0, reason: 'a marker is not a spend');
      expect(n(['2026-12-10', '2026-12-09'], [], ['2026-12-10', '2026-12-09'], ['2026-12-09']), 1);
    });

    test('R6c spent_now and the ledger name the same spend: counted once', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(
          available: 0, usedDates: ['2026-12-10'], verdicts: {'2026-12-10': 'spent'}, spent: ['2026-12-10']));
      await ask('reckon');
      expect(prog()['streak_freeze_just_used_count'], 1);
    });

    test('R10 a scheduled day before the onboarding anchor is never a candidate (the server is not asked to charge it)',
        () async {
      await sched('2026-12-10', 'pending');
      await sched('2026-12-11', 'pending');
      await progress(stock: 1);
      expect([for (final c in WorkoutRepository.instance.settleCandidates()) c.date],
          contains('2026-12-10'),
          reason: 'control: onboarded on 2026-11-01, the day is a miss');
      await HiveService.instance.userBox.put('profile', {
        'id': 'A',
        'onboarding_completed_at': '2026-12-11T09:00:00',
      });
      expect(WorkoutRepository.instance.settleCandidates(), isEmpty);
    });

    test('R9 the tick moves once per change and not at all for an answer that changes nothing', () async {
      await founderWeek();
      await progress(stock: 1);
      final tick = StreakProgressService.instance.freezeCacheTick;
      final t0 = tick.value;
      answers.add((_) => ok(available: 1, version: 3, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(tick.value, t0, reason: 'same row, no memory change, no completion');

      clockMs += StreakSettle.staleAfter.inMilliseconds;
      answers.add((_) => ok(available: 1, version: 3, verdicts: {'2026-12-10': 'not_workout'}));
      await ask('tick');
      expect(tick.value, t0 + 1, reason: 'the not-workout memory changed what the walk shows');

      clockMs += StreakSettle.staleAfter.inMilliseconds;
      answers.add((_) => ok(available: 0, usedDates: ['2026-12-09'], version: 4));
      await ask('tick');
      expect(tick.value, t0 + 2, reason: 'a cache change bumps once, not twice');

      clockMs += StreakSettle.staleAfter.inMilliseconds;
      answers.add((_) => ok(available: 0, usedDates: ['2026-12-09'], version: 4, completions: [
            {'scheduled_date': '2026-12-10', 'completed_at': '2026-12-10T04:28:55.000Z'},
          ]));
      await ask('tick');
      expect(
          (HiveService.instance.workoutBox.get('schedule_2026-12-10') as Map)['status'],
          'completed');
      expect(tick.value, t0 + 3, reason: 'a completion written with the row unchanged still moves it');
    });
  });

  // Seat C: mutation review of PR 501. One case per surviving single-point mutant.
  group('B-pass seat C', () {
    Future<void> rescueWeek() async {
      await sched('2026-12-07', 'completed');
      await HiveService.instance.workoutBox.put('schedule_2026-12-08',
          {'type': 'rest', 'status': 'rest', 'rescued_into': '2026-12-09'});
      await sched('2026-12-09', 'completed');
      await sched('2026-12-10', 'completed');
      await sched('2026-12-11', 'pending');
      await progress(stock: 0, used: ['2026-12-08']);
    }

    Future<void> settleIdle() async {
      await settle.idle;
      await Future<void>.delayed(Duration.zero);
    }

    test('C-E literals: the constants the plan states (S06 S11 S12 S13 S14)', () {
      expect(StreakSettle.tickEvery, const Duration(minutes: 15));
      expect(StreakSettle.unknownRetry, const Duration(minutes: 15));
      expect(StreakSettle.rpcTimeout, const Duration(seconds: 15));
      expect(StreakSettle.maxRunsPerRequest, 5);
      expect(StreakSettle.maxCandidates, 60);
      expect(StreakSettle.staleAfter, const Duration(minutes: 10));
      expect(StreakSettle.retryLadder, const <Duration>[
        Duration(seconds: 20),
        Duration(minutes: 1),
        Duration(minutes: 5),
        Duration(minutes: 15),
      ]);
    });

    test('C-W the 60-candidate cap keeps the 60 newest, in order (W01 / S12)', () {
      final newestFirst = [for (var i = 0; i < 61; i++) 'd$i'];
      final capped = WorkoutRepository.capCandidates(newestFirst);
      expect(capped, hasLength(60));
      expect(capped.first, 'd0');
      expect(capped.last, 'd59');
      expect(capped, newestFirst.sublist(0, 60));
      final exactly = [for (var i = 0; i < 60; i++) i];
      expect(WorkoutRepository.capCandidates(exactly), exactly);
      expect(WorkoutRepository.capCandidates(<int>[]), isEmpty);
    });

    test('C-I1 a gap decided right after a fresh ok answer is sent at once (digest carries the gap) (S67)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(sent, hasLength(1));
      expect(state()['owed'], false);
      expect(sent[0]['p_gap_start'], isNull);

      answers.add((_) => ok(available: 1, gap: '2026-12-11', verdicts: {'2026-12-10': 'no_stock'}));
      settle.noteGapReset('2026-12-11');
      await settleIdle();
      expect(sent, hasLength(2), reason: 'a fresh answer does not hold back a new gap');
      expect(sent[1]['p_gap_start'], '2026-12-11');
    });

    test('C-I2 an earlier gap date never replaces a later one (S68)', () async {
      await founderWeek();
      await progress(stock: 1);
      settle.noteGapReset('2026-12-11');
      await settleIdle();
      settle.noteGapReset('2026-12-05');
      await settleIdle();
      expect(settle.gapOwed, '2026-12-11');
      settle.noteGapReset('2026-12-11');
      expect(settle.gapOwed, '2026-12-11');
    });

    test('C-J1 two rescue-owed rounds walk the ladder (S52 / S78)', () async {
      await rescueWeek();
      for (var i = 0; i < 3; i++) {
        answers.add((_) => ok(available: 0, usedDates: ['2026-12-08'], version: 4));
      }
      await ask('reckon');
      expect(state()['owed'], true);
      expect(timers.last.wait, const Duration(seconds: 20));
      timers.last.fire();
      await settleIdle();
      expect(sent, hasLength(2));
      expect(timers.last.wait, const Duration(minutes: 1), reason: 'the second armed wait is the second step');
      timers.last.fire();
      await settleIdle();
      expect(timers.last.wait, const Duration(minutes: 5));
    });

    test('C-J2 an ok answer resets the ladder: fail, ok, fail waits the FIRST step (S53)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => throw const SocketException('down'));
      await ask('reckon');
      expect(timers.last.wait, const Duration(seconds: 20));
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      timers.last.fire();
      await settleIdle();
      expect(state()['owed'], false);
      clockMs += StreakSettle.staleAfter.inMilliseconds;
      answers.add((_) => throw const SocketException('down'));
      await ask('tick');
      expect(sent, hasLength(3));
      expect(timers.last.wait, const Duration(seconds: 20),
          reason: 'the failure counter went back to zero at the ok answer');
    });

    test('C-J3 the ladder: 20 s, 1 min, 5 min, 15 min, then 15 min again (S09 / S10)', () async {
      await founderWeek();
      await progress(stock: 1);
      const expected = <Duration>[
        Duration(seconds: 20),
        Duration(minutes: 1),
        Duration(minutes: 5),
        Duration(minutes: 15),
        Duration(minutes: 15),
      ];
      for (var i = 0; i < expected.length; i++) {
        answers.add((_) => throw const SocketException('down'));
        if (i == 0) {
          await ask('reckon');
        } else {
          timers.last.fire();
          await settleIdle();
        }
        expect(timers.last.wait, expected[i], reason: 'failure ${i + 1}');
      }
      expect(sent, hasLength(5));
    });

    test('C-K after an ok answer the clock moves BACK: the next tick asks again (S15)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(sent, hasLength(1));
      await ask('tick');
      expect(sent, hasLength(1), reason: 'control: a fresh answer is not asked again');
      clockMs -= 60 * 60 * 1000;
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('tick');
      expect(sent, hasLength(2), reason: 'an answer stamped in the future cannot be trusted');
    });

    test('C-L an ok answer with no row is a failure: retry armed, cache unchanged (S40)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => {'status': 'ok'});
      await ask('reckon');
      expect(settle.lastOutcome, SettleOutcome.failed);
      expect(timers.single.wait, const Duration(seconds: 20));
      expect(state()['owed'], true);
      expect(stock(), 1);
      expect(used(), isEmpty);
      expect(prog()['streak_progress_version'], 3);
    });

    test('C-M the not-workout memory forgets a day after a year, keeps one inside it (S43)', () async {
      await founderWeek();
      await progress(stock: 1);
      await HiveService.instance.userBox.put(StreakSettle.stateKey, {
        'not_workout': {'2026-09-02': 'fp-100-days', '2025-11-06': 'fp-400-days'},
      });
      expect(settle.notWorkoutDates().keys, containsAll(['2026-09-02', '2025-11-06']));
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(sent, hasLength(1));
      expect(settle.notWorkoutDates().keys, ['2026-09-02']);
    });

    test('C-N1 an unknown verdict that also reveals a day: ONE call, retry armed with unknownRetry (S57)', () async {
      await sched('2026-12-07', 'completed');
      await sched('2026-12-08', 'pending');
      await sched('2026-12-09', 'completed');
      await sched('2026-12-10', 'pending');
      await sched('2026-12-11', 'pending');
      await progress(stock: 0);
      answers.add((_) => ok(
            available: 0,
            usedDates: ['2026-12-10'],
            verdicts: {'2026-12-10': 'spent', '2026-12-08': 'unknown'},
            spent: ['2026-12-10'],
          ));
      await ask('reckon');
      expect(sent, hasLength(1), reason: 'an unknown run waits for its plan push, no immediate follow-up');
      expect(WorkoutRepository.instance.settleCandidates().map((c) => c.date), ['2026-12-08'],
          reason: 'control: the adopted stock does reveal 12-08');
      expect(planPushes, 1);
      expect(settle.lastOutcome, SettleOutcome.unknown);
      expect(timers.last.wait, StreakSettle.unknownRetry);
      expect(state()['owed'], true);
    });

    test('C-N2 an after_unknown verdict keeps the run owed like unknown (one plan push, unknownRetry)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'after_unknown'}));
      await ask('reckon');
      expect(settle.lastOutcome, SettleOutcome.unknown);
      expect(state()['owed'], true);
      expect(planPushes, 1);
      expect(timers.last.wait, StreakSettle.unknownRetry);
      expect(stock(), 1);
    });

    test('C-O1 resetForUser cancels the armed retry (S62)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => throw const SocketException('down'));
      await ask('reckon');
      expect(timers.single.cancelled, false);
      settle.resetForUser();
      expect(timers.single.cancelled, true);
    });

    test('C-O2 resetForUser forgets which digest the plan was pushed for: the same unknown pushes again (S63)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'unknown'}));
      await ask('reckon');
      expect(planPushes, 1);
      settle.resetForUser();
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'unknown'}));
      await ask('reckon');
      expect(sent, hasLength(2));
      expect(planPushes, 2);
    });

    test('C-P1 refillIfNewWeek alone sends exactly one call in server mode (P02)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      expect(StreakProgressService.instance.refillIfNewWeek(), isNull);
      await settleIdle();
      expect(sent, hasLength(1));
    });

    test('C-P2 commitConsume alone sends exactly one call in server mode (P06)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      expect(
          StreakProgressService.instance.commitConsume(
              freezesAvailableAfterConsume: 0, usedDatesAfterConsume: ['2026-12-10']),
          1,
          reason: 'it returns the cached stock, writes nothing');
      await settleIdle();
      expect(sent, hasLength(1));
      expect(stock(), 1);
    });

    test('C-P3 commitRefill alone sends exactly one call in server mode (P08)', () async {
      await founderWeek();
      await progress(stock: 1);
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      expect(
          StreakProgressService.instance.commitRefill(maxFreezes: 3, thisMondayStr: '2026-12-07'),
          1);
      await settleIdle();
      expect(sent, hasLength(1));
      expect(stock(), 1);
    });

    test('C-Q an unshown notice count is carried into the next spend: 1 + 1 = 2 (P27)', () async {
      await founderWeek();
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 1,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 3,
        'streak_freeze_just_used': true,
        'streak_freeze_just_used_count': 1,
      });
      answers.add((_) => ok(
          available: 0, usedDates: ['2026-12-10'], verdicts: {'2026-12-10': 'spent'}, spent: ['2026-12-10']));
      await ask('reckon');
      expect(prog()['streak_freeze_just_used'], true);
      expect(prog()['streak_freeze_just_used_count'], 2);
      expect(prog()['streak_freeze_remaining_after_use'], 0,
          reason: 'the notice names the live stock the answer left');
    });

    // The refund replay (PR 508, harness case R19): ONE answer gives a freeze back for a day that
    // was completed and spends it on a later missed day. The freeze moved; the stock did not.
    test('C-R one answer refunds and spends: no new notice; an unshown one is kept, not doubled', () async {
      await founderWeek();
      await progress(stock: 0);
      Map<String, dynamic> moved(int version) => ok(
            available: 0,
            usedDates: ['2026-12-08', 'refund:2026-12-08', '2026-12-10'],
            version: version,
            verdicts: {'2026-12-10': 'spent'},
            spent: ['2026-12-10'],
            refunded: ['2026-12-08'],
          );
      answers.add((_) => moved(5));
      await ask('reckon');
      expect(stock(), 0);
      expect(used(), ['2026-12-08', 'refund:2026-12-08', '2026-12-10']);
      expect(prog()['streak_freeze_just_used'], false);
      expect(prog()['streak_freeze_just_used_count'] ?? 0, 0);

      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': <String>['2026-12-08'],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 3,
        'streak_freeze_just_used': true,
        'streak_freeze_just_used_count': 1,
      });
      clockMs += 11 * 60 * 1000;
      answers.add((_) => moved(6));
      await ask('tick');
      expect(prog()['streak_freeze_just_used'], true);
      expect(prog()['streak_freeze_just_used_count'], 1);
    });

    // OI-681: since the server pays the refund, no sheet can say it; the answer comes after the sheet has closed.
    test('C-B a refund of a spend the user was told of says once that it is back', () async {
      await founderWeek();
      final svc = StreakProgressService.instance;
      Future<void> refund(List<String> dates, int version) async {
        answers.add((_) => ok(
              available: 1,
              usedDates: [for (final d in dates) ...[d, 'refund:$d']],
              version: version,
              refunded: dates,
            ));
        clockMs += 11 * 60 * 1000;
        await ask('tick');
      }

      await progress(stock: 0, used: ['2026-12-08']);
      String? shown;
      void home() => shown = svc.takeFreezeNotice() ?? shown;
      svc.freezeCacheTick.addListener(home);
      addTearDown(() => svc.freezeCacheTick.removeListener(home));
      await refund(['2026-12-08'], 5);
      expect(shown, 'Your Streak Freeze is back.');
      expect(shown, DaySwapCopy.freezeRefundedLine, reason: 'the words of the sheet');
      expect(svc.takeFreezeNotice(), isNull, reason: 'once');

      // Nobody looked between the two answers: they add up.
      svc.freezeCacheTick.removeListener(home);
      await refund(['2026-12-08'], 6);
      await refund(['2026-12-08'], 7);
      expect(svc.takeFreezeNotice(), '2 Streak Freezes are back.');
      expect(prog()['streak_freeze_just_back_count'], 0);
    });

    test('C-B2 of three given back, the one whose notice was never shown is not told', () async {
      await founderWeek();
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': <String>['2026-12-08'],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 3,
        'streak_freeze_just_used': true,
        'streak_freeze_just_used_count': 1,
        'streak_freeze_just_back_count': double.infinity,
      });
      StreakProgressService.instance.adoptServerRow(
          {'streak_freezes_available': 3, 'streak_freezes_used_dates': <String>[]}, refundedNow: 3);
      expect(prog()['streak_freeze_just_used'], false);
      expect(StreakProgressService.instance.takeFreezeNotice(), '2 Streak Freezes are back.');
    });

    test('C-B3 one that is gone again before Home looked is not told, then or later', () async {
      await founderWeek();
      Future<void> waiting(int stock) => HiveService.instance.userBox.put('progress',
          {'streak_freezes_available': stock, 'streak_freeze_just_back_count': 1});
      await waiting(0);
      expect(StreakProgressService.instance.takeFreezeNotice(), isNull);
      expect(prog()['streak_freeze_just_back_count'], 0);
      await waiting(1);
      expect(StreakProgressService.instance.takeFreezeNotice(), 'Your Streak Freeze is back.');
    });

    test('C-F same-length, different dates in used_dates still replace the cache (P31)', () async {
      expect(StreakProgressService.freezeKeysDiffer({'u': ['2026-12-09']}, {'u': ['2026-12-10']}), true);
      expect(StreakProgressService.freezeKeysDiffer({'u': ['2026-12-10']}, {'u': ['2026-12-10']}), false);
      await founderWeek();
      await progress(stock: 1, used: ['2026-12-09'], version: 4);
      answers.add((_) => ok(available: 1, usedDates: ['2026-12-10'], version: 4));
      await ask('reckon');
      expect(used(), ['2026-12-10']);
    });

    test('C-G1 restore not settled: the reckon stores no streak count even with schedule rows (W19 / W20)', () async {
      await founderWeek();
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 1,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 3,
        'current_streak_days': 99,
      });
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settleIdle();
      expect(prog()['current_streak_days'], 99, reason: 'gated off: no persist');
      expect(sent, hasLength(1), reason: 'the ask itself goes out, naming no day');
      expect(sent[0]['p_history_ready'], false);
      expect(sent[0]['p_candidates'], isEmpty);

      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settleIdle();
      expect(prog()['current_streak_days'], 3, reason: 'control: settled, the count is stored');
    });

    test('C-G2 restore settled but no schedule row at all: the reckon stores no streak count (W19 / W20)', () async {
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 1,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 3,
        'current_streak_days': 99,
      });
      expect(WorkoutRepository.instance.hasAnyScheduleRow(), false);
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settleIdle();
      expect(prog()['current_streak_days'], 99, reason: 'an empty schedule is not a streak of 0');

      await sched('2026-12-11', 'pending');
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      await settleIdle();
      expect(prog()['current_streak_days'], 0, reason: 'control: with a row the count is stored');
    });

    test('C-S1 the progress merge in server mode takes the CLOUD version, never the higher one (U02)', () async {
      final local = <String, dynamic>{
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': ['2026-12-01'],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': true,
        'streak_progress_version': 12,
        'current_phase': 2,
      };
      final cloud = {
        'streak_freezes_available': 2,
        'streak_freezes_used_dates': ['2026-12-01', 'refund:2026-12-01'],
        'streak_freezes_last_refill': '2026-11-30',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 9,
        'current_phase': 2,
      };
      final r = UserRepository.mergeCloudProgress(local: local, cloud: cloud, istToday: '2026-12-11');
      expect(r.merged['streak_freezes_available'], 2);
      expect(r.merged['streak_progress_version'], 9,
          reason: 'cloud-always-wins is the general rule of the merge; the freeze post-pass leaves it alone');
      expect(r.scheduleFreezeSyncUp, false);
    });

    test('C-S2 a server-mode freeze restore changes the five freeze keys and nothing else (R07)', () async {
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 0,
        'streak_freeze_used_dates': ['2026-12-10'],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': true,
        'streak_progress_version': 4,
        'current_phase': 4,
        'total_workouts_done': 17,
        'current_streak_days': 5,
        'longest_gap_days': 9,
      });
      final before = Map<String, dynamic>.from(prog());
      await SyncService.instance.restoreFreezesForTest(kTestUserId, preFetched: {
        'streak_freezes_available': 2,
        'streak_freezes_used_dates': ['2026-12-01'],
        'streak_freezes_last_refill': '2026-11-30',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 9,
        'current_phase': 1,
        'total_workouts_done': 1,
      });
      final after = prog();
      expect(after.keys.toSet(), before.keys.toSet(), reason: 'no key added or dropped');
      final changed = {
        for (final k in after.keys)
          if ('${after[k]}' != '${before[k]}') k,
      };
      expect(changed, StreakProgressService.freezeCacheKeys.toSet());
      expect(after['current_phase'], 4);
      expect(after['total_workouts_done'], 17);
    });

    test('C-S3 the lapse clamp migrator does nothing in server mode and leaves its done flag unset (G01)', () async {
      await progress(stock: 3);
      await HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': 8,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_progress_version': 3,
      });
      final mig = HiveService.instance.migrationBox;
      expect(mig.get('streak_freeze_clamp_v1_done'), isNot(true));
      await StreakFreezeClampMigrator.runIfNeeded();
      expect(stock(), 8, reason: 'the server owns the count');
      expect(mig.get('streak_freeze_clamp_v1_done'), isNot(true), reason: 'unset: the old path can still repair');

      await engageDeviceFreezeSwitch();
      await StreakFreezeClampMigrator.runIfNeeded();
      expect(stock(), lessThanOrEqualTo(3), reason: 'control: the old path clamps');
      expect(mig.get('streak_freeze_clamp_v1_done'), true, reason: 'control: and sets its flag');
      await releaseDeviceFreezeSwitch();
    });

    test('C-T1 the token step runs before the call (S30)', () async {
      await founderWeek();
      await progress(stock: 1);
      final order = <String>[];
      final orig = settle.rpcForTests!;
      settle.rpcForTests = (p) {
        order.add('rpc');
        return orig(p);
      };
      settle.freshTokenForTests = () async => order.add('token');
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(order, ['token', 'rpc']);
    });

    test('C-T2 the owner changes while the token is refreshed: no call is sent (S33)', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      settle.freshTokenForTests = () => gate.future;
      answers.add((_) => ok(available: 1));
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else';
      gate.complete();
      await settle.idle;
      expect(sent, isEmpty);
    });

    test('C-T3 a throwing token step does not stop the call (S80)', () async {
      await founderWeek();
      await progress(stock: 1);
      settle.freshTokenForTests = () async => throw StateError('no session');
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      await ask('reckon');
      expect(sent, hasLength(1));
      expect(settle.lastOutcome, SettleOutcome.ok);
    });

    test('C-U1 a new IST day asks again although the picture has no missed day (S64)', () async {
      for (final d in ['2026-12-07', '2026-12-08', '2026-12-09', '2026-12-10', '2026-12-11']) {
        await sched(d, 'completed');
      }
      await progress(stock: 1);
      answers.add((_) => ok(available: 1));
      await ask('reckon');
      expect(sent, hasLength(1));
      expect(WorkoutRepository.instance.settleCandidates(), isEmpty);
      setTestClockTo(DateTime(2026, 12, 12, 0, 30));
      clockMs += 5 * 60 * 1000;
      answers.add((_) => ok(available: 1));
      await ask('tick');
      expect(sent, hasLength(2), reason: 'inside the stale bound, asked because the day changed');
      expect(sent[1]['p_client_ist_date'], '2026-12-12');
    });

    test('C-U2 a request during a run that changes nothing does not start a second run (S28)', () async {
      await founderWeek();
      await progress(stock: 1);
      final gate = Completer<void>();
      answers.add((_) async {
        await gate.future;
        return ok(available: 1, verdicts: {'2026-12-10': 'no_stock'});
      });
      settle.request('reckon');
      await Future<void>.delayed(Duration.zero);
      settle.request('sync_freezes');
      gate.complete();
      await settleIdle();
      expect(sent, hasLength(1), reason: 'nothing changed: the follow-up check finds nothing due');
    });

    test('C-V with no visibility hook and no lifecycle state the tick asks (S71)', () async {
      await founderWeek();
      await progress(stock: 1);
      settle.visibleForTests = null;
      expect(WidgetsBinding.instance.lifecycleState, isNull,
          reason: 'the test binding has no lifecycle state: the "no state yet" branch');
      answers.add((_) => ok(available: 1, verdicts: {'2026-12-10': 'no_stock'}));
      settle.tick();
      await settleIdle();
      expect(sent, hasLength(1));
    });
  });

  // Gap H of the code review: the owner changes in the MIDDLE of the
  // completions write (not before it, which D7b covers).
  group('B-pass owner change mid-write', () {
    const two = [
      {'scheduled_date': '2026-12-10', 'completed_at': '2026-12-10T04:28:55.000Z'},
      {'scheduled_date': '2026-12-11', 'completed_at': '2026-12-11T03:00:00.000Z'},
    ];
    String statusOf(String d) =>
        (HiveService.instance.workoutBox.get('schedule_$d') as Map)['status'] as String;

    /// Flips the live owner as soon as the first row's write is seen.
    StreamSubscription<dynamic> flipAfterFirstRow() => HiveService.instance.workoutBox
        .watch(key: 'schedule_2026-12-10')
        .listen((_) => HiveUserSession.debugCurrentUidResolverForTests = () => 'someone-else');

    test('H1 the writer stops at the row after the change: the second row is not written', () async {
      await founderWeek();
      final sub = flipAfterFirstRow();
      await SyncService.instance.applySettledCompletions(kTestUserId, two);
      await sub.cancel();
      expect(statusOf('2026-12-10'), 'completed', reason: 'control: the first row was written');
      expect(statusOf('2026-12-11'), 'pending');
    });

    test('H2 the adoption stops there too: no settle state, no tick, no restore tick for the next owner', () async {
      await founderWeek();
      await progress(stock: 1);
      final tick = StreakProgressService.instance.freezeCacheTick;
      final t0 = tick.value;
      final sub = flipAfterFirstRow();
      // The row equals the cache, so nothing before the completions moves the tick.
      answers.add((_) => ok(available: 1, version: 3, completions: two));
      await ask('reckon');
      await sub.cancel();
      expect(sent, hasLength(1));
      expect(statusOf('2026-12-11'), 'pending');
      expect(state()['ok_at_ms'], isNull);
      expect(state()['digest'], isNull);
      expect(tick.value, t0);
      expect(SyncService.instance.restoreCompletedTick.value, 0);
    });
  });
}
