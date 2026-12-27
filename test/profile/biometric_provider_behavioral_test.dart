// OI-776: what the health sheet is given to show, and what a tap on its button
// comes to.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  test("the time is that of the phone's own count, not of a typed one", () async {
    await HiveService.instance.configBox.put('health_sync_enabled', true);
    final today = day(0);
    await row('step_$today', {
      'type': 'step_log', 'date': today, 'steps': 900, 'source': 'manual',
      'created_at': '2036-01-02T03:00:00Z',
    });
    expect(container().read(biometricProvider).readAt, isNull);
    await row('step_$today', {
      'type': 'step_log', 'date': today, 'steps': 950, 'source': 'health_connect',
      'created_at': '2036-01-02T03:35:00Z',
    });
    final b = container().read(biometricProvider);
    expect([b.stepsToday, b.readAt], [950, DateTime.utc(2036, 1, 2, 3, 35)]);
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
    await row('c', {'date': day(6), 'weight_kg': 76, 'source': 'health_connect'});
    expect(kg(), 73);
    await HiveService.instance.healthBox.deleteAll(['a', 'b']);
    expect(kg(), 76, reason: 'the seventh day counts');
  });
}
