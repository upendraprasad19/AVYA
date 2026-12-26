// OI-287 (diagnose 1e852c): the account's swap count is fetched as part of
// every launch restore, the sign-in restore, and on app resume. These drive
// the real SyncService entry points over the stub server and count the reads
// the allowance makes (its read seam), then check the count landed.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import 'sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  final allowance = DaySwapAllowance.instance;
  late int reads;
  late String week;

  setUp(() async {
    await h.setUp();
    reads = 0;
    week = DaySwapRules.mondayOf(istTodayStr());
    allowance.resetRefreshStateForTests();
    DaySwapAllowance.debugReadForTests = () async {
      reads++;
      return {
        'limit': 3,
        'pro': true,
        'weeks': {week: 2}
      };
    };
    for (final t in [
      'user_progress',
      'user_profile',
      'user_custom_exercises',
      'user_custom_foods',
      'workout_templates',
      'user_preferences',
    ]) {
      h.server.getResponders[t] = (_) => [];
    }
  });

  tearDown(() async {
    DaySwapAllowance.debugReadForTests = null;
    await h.tearDown();
  });

  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    await allowance.lastRefreshForTests;
  }

  test('a launch on a device WITH history (the light restore) reads the count',
      () async {
    await HiveService.instance.workoutBox
        .put('wlog_2026-01-05', {'type': 'workout_log', 'date': '2026-01-05'});
    expect(allowance.current(week, isPro: true).left, 3);

    await SyncService.instance.restoreIfNeededForTest(kTestUserId);
    await settle();

    expect(reads, 1);
    expect(allowance.current(week, isPro: true).left, 1,
        reason: 'two swaps made on another device');
  });

  test('a launch on an EMPTY device (the full restore) reads the count',
      () async {
    await SyncService.instance.restoreIfNeededForTest(kTestUserId);
    await settle();
    expect(reads, 1);
    expect(allowance.current(week, isPro: true).used, 2);
  });

  test('the sign-in restore reads the count, whatever its own result',
      () async {
    final result = await SyncService.instance.restoreFromCloudForUser();
    await settle();
    expect(reads, 1, reason: 'restore result: $result');
    expect(allowance.current(week, isPro: true).used, 2);
  });

  test('one app start asks once: the reload did, the launch restore it covers '
      'does not (scale phase 4a-2)', () async {
    await HiveService.instance.workoutBox
        .put('wlog_2026-01-05', {'type': 'workout_log', 'date': '2026-01-05'});
    SyncService.instance.launchReload.expect(kTestUserId);
    await SyncService.instance.restoreFromCloudForUser();
    await settle(); // its answer is in: a second question would be a second read
    await SyncService.instance.restoreIfNeededForTest(kTestUserId);
    await settle();
    SyncService.instance.launchReload.reset();
    expect(reads, 1);
  });

  test('two launch restores back to back both read (a restore forces past '
      'the resume throttle)', () async {
    await HiveService.instance.workoutBox
        .put('wlog_2026-01-05', {'type': 'workout_log', 'date': '2026-01-05'});
    await SyncService.instance.restoreIfNeededForTest(kTestUserId);
    await settle();
    await SyncService.instance.restoreIfNeededForTest(kTestUserId);
    await settle();
    expect(reads, 2);
  });

  test('app resume reads the count, at most once per two minutes', () async {
    // SyncService's constructor wired the hook; touching the instance makes
    // sure it ran.
    SyncService.instance;
    final resumed = HiveService.instance.onAppResumed;
    expect(resumed, isNotNull);

    resumed!();
    await settle();
    expect(reads, 1);
    expect(allowance.current(week, isPro: true).used, 2);

    resumed();
    await settle();
    expect(reads, 1, reason: 'a second resume inside the window');
  });

  test('no live user: a resume sends no read', () async {
    // B-pass (PR 487) mutation survivor C2: the SyncService guard alone.
    SyncService.instance;
    final prior = HiveUserSession.debugCurrentUidResolverForTests;
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    try {
      HiveService.instance.onAppResumed!();
      await Future<void>.delayed(Duration.zero);
    } finally {
      HiveUserSession.debugCurrentUidResolverForTests = prior;
    }
    expect(reads, 0);
  });

  test('the kill switch stops every trigger', () async {
    await HiveService.instance.configBox
        .put('disable_day_swap_allowance_read', true);
    await SyncService.instance.restoreIfNeededForTest(kTestUserId);
    HiveService.instance.onAppResumed!();
    await Future<void>.delayed(Duration.zero);
    expect(reads, 0);
    expect(allowance.current(week, isPro: true).left, 3);
  });
}
