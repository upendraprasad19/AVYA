// OI-776: the phone's health store is read again when the user comes back to
// the app or opens the sheet, and that never opens the system's own window.
// The plugin's channel is faked; every call it gets is written down.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart' show HealthDataType;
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
    HealthSyncService.sleepTypes = const [HealthDataType.SLEEP_ASLEEP];
  });
  tearDownAll(() async {
    phone.remove();
    HealthSyncService.sleepTypes = const [HealthDataType.SLEEP_SESSION];
    await tearDownHiveForTests(dir);
  });
  setUp(phone.calls.clear);

  final service = HealthSyncService.instance;
  late final box = HiveService.instance.configBox;
  Object? stepsToday() =>
      (HiveService.instance.healthBox.get('step_${istTodayStr()}') as Map?)?['steps'];

  /// The read ends although [call] gets no answer.
  Future<void> endsWithout(String call) async {
    HealthSyncService.answerWithin = const Duration(milliseconds: 50);
    phone
      ..hangsOn = call
      ..calls.clear();
    service.debugLastReadForTests();
    await service.readAgain().timeout(const Duration(seconds: 3),
        onTimeout: () => fail('$call holds the read up'));
    expect(phone.calls, contains(call));
    phone.hangsOn = null;
    HealthSyncService.answerWithin = const Duration(seconds: 10);
    service.debugLastReadForTests();
  }

  test('the sleep asked for is the whole session', () {
    final source =
        File('lib/core/services/health_sync_service.dart').readAsStringSync();
    expect(source, contains('sleepTypes = const [HealthDataType.SLEEP_SESSION];'));
  });

  test('while the sync is off it does not touch the phone', () async {
    expect(await service.readAgain(), isFalse);
    expect(phone.calls, isEmpty);
  });

  test('no answer to what is allowed, on the very first read: it ends too', () async {
    await box.put('health_sync_enabled', true);
    await endsWithout('hasPermissions');
    expect(box.get('health_sync_enabled'), true, reason: 'no answer is no "no"');
  });

  test('the phone allows nothing: asked quietly, never with a window; the switch goes off and '
      'nothing is written', () async {
    await box.put('health_sync_enabled', true);
    expect(await service.readAgain(), isTrue, reason: 'the screens show another state');
    expect(phone.calls, contains('hasPermissions'));
    expect(phone.calls, isNot(contains('requestAuthorization')));
    expect(box.get('health_sync_enabled'), isNull, reason: 'as if nobody had touched it');
    expect(stepsToday(), isNull);
  });

  test('a start of the app never opens the window either', () async {
    await box.put('health_sync_enabled', true);
    await service.syncToHive();
    expect(phone.calls, isNot(contains('requestAuthorization')));
  });

  test('a second read within a minute is left out; a clock set back does not stop it', () async {
    phone.granted = true;
    await box.put('health_sync_enabled', true);
    expect(await service.readAgain(), isFalse);
    expect(phone.calls, isEmpty);
    service.debugLastReadForTests(DateTime.now().add(const Duration(hours: 2)));
    expect(await service.readAgain(), isTrue);
    expect(stepsToday(), 4321);
  });

  test('after the minute it reads again and says that something came', () async {
    phone.steps = 5000;
    service.debugLastReadForTests();
    expect(await service.readAgain(), isTrue);
    expect(stepsToday(), 5000);
    expect(service.stepsReadAt, isNotNull);
    expect(phone.calls, isNot(contains('requestAuthorization')));
  });

  test("a lower count, or 0, does not replace the day's: the account's row knows more", () async {
    for (final n in [120, 0]) {
      phone.steps = n;
      service.debugLastReadForTests();
      expect(await service.readAgain(), isTrue, reason: 'the time of the read moves');
      expect(stepsToday(), 5000, reason: '$n');
    }
  });

  test('no count from the phone: nothing is written over, and it says so', () async {
    phone.steps = null;
    service.debugLastReadForTests();
    expect(await service.readAgain(), isFalse);
    expect(stepsToday(), 5000);
  });

  test('no count, but a night of sleep: the screens read again', () async {
    final midnight = istMidnightUtc(nowWall());
    phone.slept = (
      from: midnight.subtract(const Duration(hours: 1)),
      to: midnight.add(const Duration(hours: 6)),
    );
    service.debugLastReadForTests();
    expect(await service.readAgain(), isTrue);
    expect(stepsToday(), 5000);
    expect(HiveService.instance.healthBox.get('sleep_log_${istTodayStr()}'), isNotNull);
    phone.slept = null;
  });

  test('steps allowed and weight not: the steps come, and nothing is asked for', () async {
    phone
      ..steps = 6000
      ..without = 'WEIGHT';
    service.debugLastReadForTests();
    expect(await service.readAgain(), isTrue);
    expect(stepsToday(), 6000);
    expect(phone.calls, isNot(contains('getData WEIGHT')));
    phone.without = 'STEPS';
    phone.calls.clear();
    service.debugLastReadForTests();
    await service.readAgain();
    expect(phone.calls, isNot(contains('getTotalStepsInInterval')));
    expect(phone.calls, contains('getData WEIGHT'));
    expect(box.get('health_sync_enabled'), true);
    phone.without = null;
  });

  test('a phone that cannot say what is allowed: nothing is read, and the switch stays', () async {
    phone
      ..confused = true
      ..steps = 9000;
    service.debugLastReadForTests();
    expect(await service.readAgain(), isFalse);
    expect(box.get('health_sync_enabled'), true);
    expect(stepsToday(), 6000);
    phone.confused = false;
  });

  test('no word on what is allowed: an iPhone never says, elsewhere it is a no', () async {
    phone.silent = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final iPhone = await service.isAllowed();
    debugDefaultTargetPlatformOverride = null;
    expect(iPhone, isTrue);
    expect(await service.isAllowed(), isFalse);
    phone.silent = false;
  });

  test('an answer that never comes ends, whichever it is, and the next read works', () async {
    var steps = 7000;
    for (final call in ['hasPermissions', 'getTotalStepsInInterval', 'getData']) {
      await endsWithout(call);
      phone.steps = ++steps;
      service.debugLastReadForTests();
      expect(await service.readAgain(), isTrue, reason: call);
      expect(stepsToday(), steps, reason: call);
    }
  });
}
