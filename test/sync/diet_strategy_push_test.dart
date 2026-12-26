// OI-651 (docs/plans/coach-one-rule-batch5.md, PR 3b): the cloud copy of the
// diet strategy follows the device. The strategy is changed through the
// app's write door (`UserProfileNotifier.setDietStrategy`), then the REAL
// profile push (`pushUserProfileForSyncDomain`) runs against the stub server
// and the `user_profile` upsert row is read: it carries the stored key after
// every change, and no key at all with the strategy flag off.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart' show kTestUserId;
import 'sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  late ProviderContainer c;

  setUp(() async {
    await h.setUp();
    SyncService.pausedForSimulation = true;
    h.server.clear();
    DietStrategyFlags.debugEnabledOverride = true;
    UserProfileNotifier.debugFoodTypeEffects = FoodTypeWriteEffects(
      currentUserId: () => kTestUserId,
      pushSnapshot: () {},
      lockFields: (_) async {},
    );
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]);
    await HiveService.instance.userBox.put('profile', <String, dynamic>{
      'full_name': 'T',
      'goal': 'build_muscle',
      'current_weight_kg': 75.0,
    });
  });

  tearDown(() async {
    c.dispose();
    UserProfileNotifier.debugFoodTypeEffects = null;
    ProfileWriteService.debugOnFireSync = null;
    DietStrategyFlags.debugEnabledOverride = null;
    SyncService.pausedForSimulation = false;
    await h.tearDown();
  });

  Future<Map<String, dynamic>> pushedRow() async {
    h.server.clear();
    SyncService.pausedForSimulation = false;
    try {
      await SyncService.instance
          .pushUserProfileForSyncDomain()
          .timeout(const Duration(minutes: 2));
    } finally {
      SyncService.pausedForSimulation = true;
    }
    final rows = [
      for (final r in h.server.writesTo('user_profile')) ...r.rows,
    ];
    expect(rows, hasLength(1), reason: 'one user_profile upsert row');
    return rows.single;
  }

  Future<void> choose(DietStrategy s) async {
    expect(
        await c.read(userProfileProvider.notifier).setDietStrategy(s), isTrue);
    expect(UserRepository.instance.getProfile()!['diet_strategy'],
        s.storageKey);
  }

  test('a profile that never chose a strategy sends no key', () async {
    final row = await pushedRow();
    expect(row['user_id'], kTestUserId);
    expect(row.containsKey('diet_strategy'), isFalse);
  });

  test('the row follows every change: low_carb, keto, low_carb, balanced',
      () async {
    for (final s in [
      DietStrategy.lowCarb,
      DietStrategy.keto,
      DietStrategy.lowCarb,
      DietStrategy.balanced,
    ]) {
      await choose(s);
      final row = await pushedRow();
      expect(row['diet_strategy'], s.storageKey, reason: 'after $s');
    }
  });

  // B-pass finding 1: the tests above call the push by hand. This one
  // observes the TRIGGER: a real change of the strategy asks for the profile
  // sync (ProfileWriteService's fire, counted at its seam), an unchanged one
  // does not.
  test('a strategy change fires the profile sync; an unchanged one does not',
      () async {
    var fired = 0;
    ProfileWriteService.debugOnFireSync = () => fired++;
    await choose(DietStrategy.lowCarb);
    expect(fired, 1);
    await choose(DietStrategy.lowCarb);
    expect(fired, 1, reason: 'the stored value was already low_carb');
    await choose(DietStrategy.keto);
    expect(fired, 2);
  });

  test('flag off: the row carries no key even for a stored strategy',
      () async {
    await choose(DietStrategy.lowCarb);
    DietStrategyFlags.debugEnabledOverride = false;
    final row = await pushedRow();
    expect(row.containsKey('diet_strategy'), isFalse);
  });
}
