// OI-776: the phone's health store is read again when the user comes back to
// the app or opens the sheet, and that never opens the system's own window.
// The plugin's channel is faked; every call it gets is written down.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/fake_health_phone.dart';
import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  final phone = FakeHealthPhone();

  // The service is one object for the whole app, so the tests run in order.
  setUpAll(() async {
    dir = await setUpHiveForTests();
    phone.install();
  });
  tearDownAll(() async {
    phone.remove();
    await tearDownHiveForTests(dir);
  });
  setUp(phone.calls.clear);

  final service = HealthSyncService.instance;
  Object? stepsToday() =>
      (HiveService.instance.healthBox.get('step_${istTodayStr()}') as Map?)?['steps'];

  test('while the sync is off it does not touch the phone', () async {
    expect(await service.readAgain(), isFalse);
    expect(phone.calls, isEmpty);
  });

  test('without the permission it asks quietly, never with a window, and writes nothing', () async {
    await HiveService.instance.configBox.put('health_sync_enabled', true);
    expect(await service.readAgain(), isFalse);
    expect(phone.calls, contains('hasPermissions'));
    expect(phone.calls, isNot(contains('requestAuthorization')));
    expect(stepsToday(), isNull);
  });

  test('a second read within a minute is left out', () async {
    phone.granted = true;
    expect(await service.readAgain(), isFalse);
    expect(phone.calls, isEmpty);
  });

  test("a start of the app reads, and may ask; the count is today's", () async {
    phone.granted = false;
    await service.syncToHive();
    expect(phone.calls, contains('requestAuthorization'));
    phone.granted = true;
    await service.syncToHive();
    expect(stepsToday(), 4321);
  });

  test('after the minute it reads again and says that something came', () async {
    phone.steps = 5000;
    service.debugForgetLastReadForTests();
    expect(await service.readAgain(), isTrue);
    expect(stepsToday(), 5000);
    expect(phone.calls, isNot(contains('requestAuthorization')));
  });

  test('no count from the phone: nothing is written over, and it says so', () async {
    phone.steps = null;
    service.debugForgetLastReadForTests();
    expect(await service.readAgain(), isFalse);
    expect(stepsToday(), 5000);
  });
}
