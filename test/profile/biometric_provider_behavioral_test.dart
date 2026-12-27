// OI-776: what the health sheet is given to show, and what a tap on its button
// comes to.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import '../helpers/fake_health_phone.dart';
import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  final phone = FakeHealthPhone();
  setUpAll(() async {
    dir = await setUpHiveForTests();
    phone.install();
  });
  tearDownAll(() async {
    phone.remove();
    await tearDownHiveForTests(dir);
  });
  setUp(() async {
    await HiveService.instance.healthBox.clear();
    await HiveService.instance.configBox.delete('health_sync_enabled');
  });

  Object? stored() => HiveService.instance.configBox.get('health_sync_enabled');
  String day(int ago) =>
      dayKeyOf(parseDayKey(istTodayStr())!.subtract(Duration(days: ago)));
  Future<void> row(String key, Map<String, Object?> value) =>
      HiveService.instance.healthBox.put(key, value);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('a refusal says so and leaves the switch untouched, so the app may ask again', () async {
    phone.granted = false;
    final c = container();
    expect(await c.read(biometricProvider.notifier).toggleSync(true), HealthToggle.refused);
    expect(stored(), isNull);
  });

  test('allowed: on; and off is a choice of this phone', () async {
    phone.granted = true;
    final c = container();
    expect(await c.read(biometricProvider.notifier).toggleSync(true), HealthToggle.on);
    expect(stored(), true);
    expect(c.read(biometricProvider).isSyncEnabled, isTrue);
    expect(await c.read(biometricProvider.notifier).toggleSync(false), HealthToggle.off);
    expect(stored(), false);
  });

  test('off outlives a sign-out, for this account alone; a new on forgets it', () async {
    final box = HiveService.instance.migrationBox;
    phone.granted = true;
    final n = container().read(biometricProvider.notifier);
    await n.toggleSync(false);
    expect(box.get(BiometricNotifier.kTurnedOffByKey), kTestUserId);
    await n.toggleSync(true);
    expect(box.get(BiometricNotifier.kTurnedOffByKey), isNull);
    await box.put(BiometricNotifier.kTurnedOffByKey, 'somebody-else');
    await n.toggleSync(true);
    expect(box.get(BiometricNotifier.kTurnedOffByKey), 'somebody-else');
    await box.delete(BiometricNotifier.kTurnedOffByKey);
  });

  test('on again without a window where the phone still allows it, and not for another account',
      () async {
    phone.calls.clear();
    phone.granted = false;
    final n = container().read(biometricProvider.notifier);
    expect(await n.resumeSync(stillOwner: () => true), isFalse);
    expect(stored(), isNull);
    phone.granted = true;
    expect(await n.resumeSync(stillOwner: () => false), isTrue);
    expect(stored(), isNull);
    expect(await n.resumeSync(stillOwner: () => true), isTrue);
    expect(stored(), true);
    expect(phone.calls, contains('getTotalStepsInInterval'));
    expect(phone.calls, isNot(contains('requestAuthorization')));
  });

  test("the time is that of this phone's own read today, not a row's from the cloud", () async {
    phone.granted = true;
    final today = day(0);
    await row('step_$today', {
      'type': 'step_log', 'date': today, 'steps': 9500, 'source': 'health_connect',
      'created_at': '2036-01-02T03:35:00Z',
    });
    final c = container();
    await c.read(biometricProvider.notifier).toggleSync(true);
    final b = c.read(biometricProvider);
    expect(b.stepsToday, 9500);
    expect(b.readAt, HealthSyncService.instance.stepsReadAt);
    expect(b.readAt!.year, isNot(2036));
    setTestClockTo(nowWall().add(const Duration(days: 1)));
    addTearDown(resetTestClock);
    expect(container().read(biometricProvider).readAt, isNull, reason: 'read yesterday');
  });

  test("the weight is the newest from the phone, of the last seven days", () async {
    await HiveService.instance.configBox.put('health_sync_enabled', true);
    double? kg() => container().read(biometricProvider).phoneWeightKg;
    await row('w7', {'date': day(7), 'weight_kg': 70, 'source': 'health_connect'});
    expect(kg(), isNull, reason: 'eight days with today');
    await row('b', {'date': day(3), 'weight_kg': 73, 'source': 'health_connect'});
    await row('a', {'date': day(5), 'weight_kg': 75, 'source': 'health_connect'});
    await row('w1', {'date': day(1), 'weight_kg': 71, 'source': 'manual'});
    expect(kg(), 73);
    expect(container().read(biometricProvider).phoneWeightOn, day(3));
    await row('c', {'date': day(6), 'weight_kg': 76, 'source': 'health_connect'});
    expect(kg(), 73);
    await HiveService.instance.healthBox.deleteAll(['a', 'b']);
    expect(kg(), 76, reason: 'the seventh day counts');
    await row('t', {'date': day(0), 'weight_kg': 77, 'source': 'health_connect'});
    expect(kg(), 77);
    expect(container().read(biometricProvider).phoneWeightOn, isNull);
  });
}
