// OI-728 (diagnose b29c39): the launch restore that runs without the full reload
// of `/restoring` says when it is over, so what a screen read before it (the
// LAST line of a lift) is read again. Real SyncService over the stub server.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import '../sync/sync_domain_skip_harness.dart';

const _bench = 'Bench Press';

void main() {
  final h = SyncHarness();
  final sync = SyncService.instance;
  late int told;
  void count() => told++;

  setUp(() async {
    await h.setUp();
    h.server.clear();
    h.server.pagedTables['workout_log_sets'] = [
      for (var n = 1; n <= 3; n++)
        {
          'id': '00000000-0000-4000-8000-00000000010$n',
          'user_id': kTestUserId,
          'workout_log_id': SyncService.workoutLogIdForDate('2026-09-01'),
          'exercise_id': _bench,
          'set_number': n,
          'weight_kg': 60.0,
          'reps': 8,
          'completed_at': '2026-09-01T10:00:00+00:00',
          'created_at': '2026-09-01T10:00:00+00:00',
        }
    ];
    h.server.pagedTables['workout_log_exercises'] = [
      {
        'id': '00000000-0000-4000-8000-000000000001',
        'user_id': kTestUserId,
        'workout_log_id': SyncService.workoutLogIdForDate('2026-09-01'),
        'exercise_id': _bench,
        'exercise_name': _bench,
        'set_number': 3,
        'weight_kg': 60,
        'reps': 24,
        'logging_type': 'weight_reps',
        'is_pr': false,
        'completed_at': '2026-09-01T10:00:00+00:00',
        'created_at': '2026-09-01T10:00:00+00:00',
        'deleted_at': null,
      }
    ];
    DaySwapAllowance.debugReadForTests = () async => null;
    sync.launchReload.reset();
    told = 0;
    sync.restoreCompletedTick.addListener(count);
  });
  tearDown(() async {
    // `clear()` keeps the answers of a test; one of them signs somebody else in.
    h.server.getResponders.remove('user_profile');
    sync.restoreCompletedTick.removeListener(count);
    sync.launchReload.reset();
    DaySwapAllowance.debugReadForTests = null;
    await h.tearDown();
  });

  test('a phone without history: LAST read before the restore shows the '
      'restored set', () async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]);
    addTearDown(c.dispose);
    c.listen(lastPerformanceProvider(_bench), (_, _) {});
    expect(c.read(lastPerformanceProvider(_bench)).hasData, isFalse);

    await sync.restoreIfNeededForTest(kTestUserId);

    expect(HiveService.instance.workoutBox.keys.any((k) => '$k'.startsWith('exlog_')), isTrue);
    expect(c.read(lastPerformanceProvider(_bench)).lastWeight, 60);
    expect(told, 1);
  });

  test('a phone with history: the light restore says it too', () async {
    await HiveService.instance.workoutBox
        .put('wlog_2026-01-05', {'type': 'workout_log', 'date': '2026-01-05'});
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(told, 1);
  });

  test('a new user, whose full reload is cancelled: told once', () async {
    final reload = sync.restoreFromCloudForUser();
    final launch = sync.restoreIfNeededForTest(kTestUserId);
    sync.cancelInflightRestore();
    expect((await reload).cancelled, isTrue);
    expect(told, 0, reason: 'the cancelled reload itself says nothing');
    await launch;
    expect(told, 1);
  });

  test('what the full reload covers is told by its own heal, not twice',
      () async {
    sync.launchReload.expect(kTestUserId);
    await sync.restoreFromCloudForUser();
    told = 0;
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(told, 0);
  });

  test('with the old streak gate switched back on, the tick stays shut',
      () async {
    // There `tick > 0` lets the streak debit run, and a light restore brings no
    // completed workouts: the phone would pay for days done on another one.
    await HiveService.instance.configBox
        .put('disable_streak_reckon_user_gate', true);
    await HiveService.instance.workoutBox
        .put('wlog_2026-01-05', {'type': 'workout_log', 'date': '2026-01-05'});
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(told, 0);
  });

  test('its off switch: no word, and the restore runs as before', () async {
    await HiveService.instance.configBox
        .put('disable_launch_restore_tells_screens', true);
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(told, 0);
    expect(HiveService.instance.workoutBox.keys.any((k) => '$k'.startsWith('exlog_')), isTrue);
  });

  test('the start check runs in the background line of requests; what the '
      'screens ask for because of the word does not', () async {
    // Only a marker here: the stub client does not go through the gate.
    RequestGate.current = RequestGate(http.Client());
    addTearDown(() => RequestGate.current = null);
    bool? waits;
    void ask() => waits = RequestGate.waitsHere;
    sync.restoreCompletedTick.addListener(ask);
    addTearDown(() => sync.restoreCompletedTick.removeListener(ask));
    await RequestGate.background(() async {
      expect(RequestGate.waitsHere, isTrue);
      await sync.restoreIfNeededForTest(kTestUserId);
    });
    expect(waits, isFalse);
  });

  test('told after the old goal of the cloud was healed, not before', () async {
    h.server.getResponders['user_profile'] = (_) => [
          {'id': kTestUserId, 'primary_goal': 'recompose'}
        ];
    final goals = <Object?>[];
    void read() => goals
        .add((HiveService.instance.userBox.get('profile') as Map?)?['primary_goal']);
    sync.restoreCompletedTick.addListener(read);
    addTearDown(() => sync.restoreCompletedTick.removeListener(read));
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(goals, ['lose_fat']);
  });

  test('the boxes were closed meanwhile, the account is the same: nobody is '
      'sent to read them', () async {
    final hold = h.server.hold('workout_log_sets', method: 'GET');
    final restore = sync.restoreIfNeededForTest(kTestUserId);
    await hold.arrived;
    await HiveUserSession.closeAll();
    hold.release();
    await restore;
    expect(HiveUserSession.currentOwnerFullId, isNull);
    expect(sync.ownerChangedSince(kTestUserId), isFalse);
    expect(told, 0);
  });

  test('the boxes of another account are open: its screens are not told',
      () async {
    const other = '7a1b2c3d-1111-2222-3333-444444444444';
    final hold = h.server.hold('workout_log_sets', method: 'GET');
    final restore = sync.restoreIfNeededForTest(kTestUserId);
    await hold.arrived;
    await HiveUserSession.openForUser(other);
    hold.release();
    await restore;
    expect(HiveUserSession.currentOwnerFullId, other);
    expect(sync.ownerChangedSince(kTestUserId), isFalse);
    expect(told, 0);
  });

  test('another account by the end: its screens are not told', () async {
    h.server.getResponders['user_profile'] = (_) {
      HiveUserSession.debugCurrentUidResolverForTests =
          () => '7a1b2c3d-1111-2222-3333-444444444444';
      return [];
    };
    await sync.restoreIfNeededForTest(kTestUserId);
    expect(told, 0);
  });
}
