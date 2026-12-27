// BEHAVIORAL CONTRACT TEST — water_target
//
// Concept:   water_target
// Writer:    lib/core/services/water_target_service.dart (setUserOverride)
// Reader:    WaterTargetService.instance.numbers()
//            lib/features/nutrition/providers/nutrition_provider.dart
//            (waterTargetProvider)
//
// Assert:
//   1. After setUserOverride(N), numbers() returns N (no stale value).
//   2. After setUserOverride(null), numbers() falls back to the
//      formula-computed value (override cleared).
//   3. Out-of-range values are clamped (2000 to 5000).
//   4. waterTargetProvider (Riverpod) returns the new target on first read
//      after the override is set (no stale provider cache).

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

// ---------------------------------------------------------------------------
// Fake path provider
// ---------------------------------------------------------------------------

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;

  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;

  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

// ---------------------------------------------------------------------------

void main() {
  late Directory tempDir;
  const fakeUserId = 'aaaaaaaa-bbbb-cccc-dddd-000000000020';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir =
        Directory.systemTemp.createTempSync('water_target_behavioral_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.exerciseBoxName);
    await Hive.openBox(HiveService.foodBoxName);
    await Hive.openBox(HiveService.syncBoxName);
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
    // a2d9f4: a signed-in app has a live auth uid; the providers that serve an
    // empty value on the '<anon>' token read it through this seam. It follows
    // the open session's owner, so there is never an auth/Hive disagreement.
    debugAuthUidResolverForTests = () => HiveUserSession.currentOwnerFullId;
  });

  tearDownAll(() async {
    debugAuthUidResolverForTests = null;
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.openForUser(fakeUserId);
    // Start each test with a clean slate — remove any previous override.
    await WaterTargetService.instance.setUserOverride(null);
  });

  tearDown(() async {
    await WaterTargetService.instance.setUserOverride(null);
    await HiveUserSession.closeAll();
  });

  // -------------------------------------------------------------------------
  // Test 1 — setUserOverride persists and currentTargetMl reads it back
  // -------------------------------------------------------------------------

  test(
    'setUserOverride(3200) → numbers() returns 3200 (no stale value)',
    () async {
      // PRE-CONDITION: no override yet.
      expect(WaterTargetService.instance.numbers().ownMl, isNull);

      // ACT
      await WaterTargetService.instance.setUserOverride(3200);

      // ASSERT — service reader returns new value immediately.
      expect(WaterTargetService.instance.numbers().ownMl, 3200,
          reason:
              'numbers() must return the overridden value 3200 ml '
              'immediately after setUserOverride(3200)');
      expect(WaterTargetService.instance.numbers().ownMl, isNotNull);
    },
  );

  // -------------------------------------------------------------------------
  // Test 2 — clearing the override falls back to formula
  // -------------------------------------------------------------------------

  test(
    'setUserOverride(null) clears the override; numbers() returns formula value',
    () async {
      // Seed a profile so the formula has meaningful inputs.
      await HiveService.instance.userBox.put('profile', <String, dynamic>{
        'current_weight_kg': 70.0,
        'lifestyle_activity': 'lightly_active',
      });
      final formulaValue = WaterTargetService.computeFromProfile(
          HiveService.instance.userBox.get('profile') as Map);

      // Set then clear override.
      await WaterTargetService.instance.setUserOverride(3800);
      expect(WaterTargetService.instance.numbers().ownMl, 3800);

      await WaterTargetService.instance.setUserOverride(null);

      // ASSERT — back to formula.
      expect(WaterTargetService.instance.numbers(), (restMl: formulaValue, ownMl: null, stepsFrom: 15000),
          reason:
              'After clearing the override, numbers() must return the '
              'formula-computed value, not the previous override');
      expect(WaterTargetService.instance.numbers().ownMl, isNull);
    },
  );

  // -------------------------------------------------------------------------
  // Test 3 — values are clamped (2000 to 5000, whoever the user is)
  // -------------------------------------------------------------------------

  test(
    'setUserOverride clamps values to [2000, 5000]',
    () async {
      // Below floor.
      await WaterTargetService.instance.setUserOverride(1000);
      expect(WaterTargetService.instance.numbers().ownMl, 2000,
          reason: 'values below 2000 must be clamped to 2000');

      // Above ceiling.
      await WaterTargetService.instance.setUserOverride(9000);
      expect(WaterTargetService.instance.numbers().ownMl, 5000,
          reason: 'values above 5000 must be clamped to 5000');

      // In-range value survives unchanged.
      await WaterTargetService.instance.setUserOverride(3000);
      expect(WaterTargetService.instance.numbers().ownMl, 3000,
          reason: 'in-range value 3000 must survive unchanged');
    },
  );

  test('a stored number outside the range counts as none', () async {
    for (final (stored, own) in [(1999, null), (2000, 2000), (5000, 5000), (5001, null)]) {
      await HiveService.instance.userBox
          .put('water_target_override_ml', stored);
      expect(WaterTargetService.instance.numbers().ownMl, own,
          reason: '$stored');
    }
  });

  // -------------------------------------------------------------------------
  // Test 4 — waterTargetProvider (Riverpod) reflects the new target
  // -------------------------------------------------------------------------

  test(
    'waterTargetProvider returns the overridden target on first read (no stale cache)',
    () async {
      await WaterTargetService.instance.setUserOverride(3600);

      // Create a fresh ProviderContainer — this simulates the provider being
      // read for the first time after the service state changes.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final target = container.read(waterTargetProvider);

      expect(target, 3600,
          reason:
              'waterTargetProvider must return 3600 after setUserOverride(3600); '
              'it delegates to WaterTargetService.instance.numbers().ownMl '
              'which reads directly from Hive on every call');
    },
  );

  // -------------------------------------------------------------------------
  // d2f7b8 — waterGoalMetProvider: the ONE "water done" rule Home and the
  // Profile daily-goals dot both show (Profile compared against 3000 ml).
  // Real Hive: the target from WaterTargetService, the intake from healthBox.
  // -------------------------------------------------------------------------

  Future<bool> goalMet({required int drunkMl}) async {
    await HiveService.instance.healthBox
        .put('water_ml_${istDateStr(DateTime.now())}', drunkMl);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(waterGoalMetProvider);
  }

  test('a 3500 ml target with 3000 ml drunk is NOT done (Profile said done)',
      () async {
    await WaterTargetService.instance.setUserOverride(3500);
    expect(await goalMet(drunkMl: 3000), isFalse);
  });

  test('a 2500 ml target with 2600 ml drunk IS done (Profile said not done)',
      () async {
    await WaterTargetService.instance.setUserOverride(2500);
    expect(await goalMet(drunkMl: 2600), isTrue);
  });

  test('exactly the target is done (>=, as Home always showed)', () async {
    await WaterTargetService.instance.setUserOverride(3200);
    expect(await goalMet(drunkMl: 3200), isTrue);
    expect(await goalMet(drunkMl: 3199), isFalse);
  });

  test('signed out (<anon>): the 2500 ml floor and no intake, never a throw',
      () async {
    // A signed-in override that must NOT leak into the signed-out read
    // (B-pass F3: without it the floor came from the service either way).
    await WaterTargetService.instance.setUserOverride(3500);
    final container = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('<anon>'),
    ]);
    addTearDown(container.dispose);
    expect(container.read(waterTargetProvider), WaterTargetService.floorMl);
    expect(container.read(waterGoalMetProvider), isFalse);
  });
}
