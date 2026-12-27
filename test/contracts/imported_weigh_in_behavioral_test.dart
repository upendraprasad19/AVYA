// OI-713: the health import stored the last reading of seven days as TODAY's weigh-in, every day again, and never told the
// profile. A reading belongs to the day it was measured on, and the newest weigh-in is the profile's weight. It waits for
// the user's own logs: the health sync runs before this start's restore.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/imported_weigh_in.dart';
import 'package:icanbefitter/core/services/sync/own_logs_back_marks.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_profile_write.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  final box = HiveService.instance;
  final sync = SyncService.instance;
  final stored = <WeighInRefresh?>[];

  // Noon IST today, so no case turns on the hour the test runs at.
  final noon = DateTime.parse('${istDateStr(DateTime.now())}T06:30:00Z');
  DateTime ago(int days) => noon.subtract(Duration(days: days));
  String key(int days) => 'weight_${istDateStr(ago(days))}';

  Future<void> profile([Map<String, dynamic> more = const {}]) => box.userBox.put('profile', <String, dynamic>{
        'current_weight_kg': 80.0,
        'target_weight_kg': 72.0,
        'primary_goal': 'lose_fat',
        'height_cm': 175.0,
        'gender': 'male',
        'date_of_birth': '1995-06-15',
        'activity_level': 'moderate',
        'days_per_week': 4,
        'pace_preference': 'balanced',
        'daily_calories': 2000,
        'protein_grams': 150,
        'targets_basis_weight_kg': 80.0,
        ...more,
      });
  Map profileNow() => box.userBox.get('profile') as Map;
  Iterable<String> weighIns() => box.healthBox.keys.whereType<String>().where((k) => k.startsWith('weight_'));
  Map<String, Object> row(int days, double kg) =>
      {'type': 'weight_log', 'date': istDateStr(ago(days)), 'weight_kg': kg, 'source': 'manual'};
  Future<void> manual(int days, double kg) => box.healthBox.put(key(days), row(days, kg));
  Future<void> import(int days, double kg) => ImportedWeighIns.instance.take((kg: kg, measuredAt: ago(days)));

  /// Waits until [n] readings were stored: that is real disk work, and a fixed
  /// number of event turns was too few on a busy CI machine (PR 703).
  Future<void> storedReadings(int n) async {
    final end = DateTime.now().add(const Duration(seconds: 20));
    while (stored.length < n) {
      if (DateTime.now().isAfter(end)) fail('stored ${stored.length} of $n readings');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    dir = await setUpHiveForTests();
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    sync.debugSetRestoreSettledUserIdForTest(kTestUserId);
    stored.clear();
    ImportedWeighIns.onStored = stored.add;
  });
  tearDown(() async {
    ImportedWeighIns.onStored = null;
    sync.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await tearDownHiveForTests(dir);
  });

  test('a reading of five days ago is the weigh-in of that day, once, and the profile follows', () async {
    await profile();
    await import(5, 79.2);
    expect(weighIns(), [key(5)], reason: 'no row for today');
    expect((box.healthBox.get(key(5)) as Map)['weight_kg'], 79.2);
    expect((box.healthBox.get(key(5)) as Map)['date'], istDateStr(ago(5)));
    expect(profileNow()['current_weight_kg'], 79.2);
    expect(profileNow()['daily_calories'], 2000, reason: 'inside the 2 kg band');
    expect(stored, hasLength(1));

    await import(5, 79.2);
    expect(weighIns(), [key(5)], reason: 'the same reading at the next launch');
    expect(stored, hasLength(1));
  });

  test('the thirtieth weigh-in earns its badge, also when the health app brings it', () async {
    await profile();
    for (var d = 1; d < 30; d++) {
      await manual(d, 80.0);
    }
    await import(0, 80.0);
    expect(box.configBox.get('unlockedBadges'), contains('weightLogged30'));
  });

  test('the day is the one in India, wherever the phone is', () async {
    await profile();
    final lateEvening = ago(3).add(const Duration(hours: 13, minutes: 30)); // 01:30 IST of the next day
    await ImportedWeighIns.instance.take((kg: 79.0, measuredAt: lateEvening));
    expect(weighIns(), [key(2)]);
  });

  test('an older reading is history: a later weigh-in keeps the profile', () async {
    await profile({'current_weight_kg': 78.0});
    await manual(1, 78.0);
    await import(4, 81.0);
    expect(box.healthBox.get(key(4)), isNotNull);
    expect(profileNow()['current_weight_kg'], 78.0);
    expect(stored, [null], reason: 'the chart has a new point');
  });

  test('a day that has a weigh-in keeps it', () async {
    await profile();
    await manual(0, 77.0);
    await import(0, 81.0);
    expect((box.healthBox.get(key(0)) as Map)['weight_kg'], 77.0);
    expect(profileNow()['current_weight_kg'], 80.0);
    expect(stored, isEmpty);
  });

  test('a later reading of the same day takes the place of the earlier one, and the profile follows', () async {
    await profile();
    await import(0, 79.0);
    await import(0, 78.6);
    expect((box.healthBox.get(key(0)) as Map)['weight_kg'], 78.6);
    expect(profileNow()['current_weight_kg'], 78.6);
    expect(stored, hasLength(2));
  });

  test('of two readings that wait, the newer one is stored', () async {
    await profile();
    sync.debugSetRestoreSettledUserIdForTest(null);
    await import(2, 79.0);
    await import(1, 78.4);
    sync.debugSetRestoreSettledUserIdForTest(kTestUserId);
    sync.restoreCompletedTick.value++;
    await storedReadings(1);
    expect(weighIns(), [key(1)]);
  });

  test('a reading that waits is not given to the next account on this phone', () async {
    const other = '11111111-aaaa-bbbb-cccc-dddddddddddd';
    await profile();
    sync.debugSetRestoreSettledUserIdForTest(null);
    await import(1, 76.0);

    HiveUserSession.debugCurrentUidResolverForTests = () => other;
    await HiveUserSession.openForUser(other);
    await profile({'current_weight_kg': 60.0});
    sync.debugSetRestoreSettledUserIdForTest(other);
    sync.restoreCompletedTick.value++;
    await pumpEventQueue();
    expect(weighIns(), isEmpty);
    expect(profileNow()['current_weight_kg'], 60.0);

    // The profile write asks too: the account can change between the row and the profile.
    final result = await writeWeighInToProfile(76.0, owner: kTestUserId);
    expect(result.wrote, isFalse);
    expect(profileNow()['current_weight_kg'], 60.0);
  });

  test('past the band the targets follow, as after a weigh-in in the app', () async {
    await profile();
    await import(1, 76.0);
    expect(profileNow()['current_weight_kg'], 76.0);
    expect(profileNow()['targets_basis_weight_kg'], 76.0);
    expect(profileNow()['daily_calories'], isNot(2000));
    expect(stored.single!.targetsMoved, isTrue);
  });

  test('a phone that has not its own logs back waits, and stores when this start\'s restore is over', () async {
    await profile();
    sync.debugSetRestoreSettledUserIdForTest(null);
    await import(2, 76.0);
    expect(weighIns(), isEmpty);
    expect(profileNow()['current_weight_kg'], 80.0);

    // The restore brings the weigh-in another phone wrote for that day, and its profile.
    await manual(2, 78.5);
    await profile({'current_weight_kg': 78.5});
    sync.debugSetRestoreSettledUserIdForTest(kTestUserId);
    sync.restoreCompletedTick.value++;
    await pumpEventQueue();
    expect((box.healthBox.get(key(2)) as Map)['weight_kg'], 78.5);
    expect(profileNow()['current_weight_kg'], 78.5);

    sync.debugSetRestoreSettledUserIdForTest(null);
    await import(1, 78.0);
    expect(weighIns(), [key(2)]);
    sync.debugSetRestoreSettledUserIdForTest(kTestUserId);
    sync.restoreCompletedTick.value++;
    await storedReadings(1);
    expect(profileNow()['current_weight_kg'], 78.0);
  });

  test('a restore that lost the weigh-ins stores nothing; one without a network does when they came back lately', () async {
    await profile();
    sync.debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
    await import(1, 78.0);
    sync.restoreCompletedTick.value++;
    await pumpEventQueue();
    expect(weighIns(), isEmpty);

    sync.debugSetRestoreSettledUserIdForTest(null);
    OwnLogsBackMarks.record(failed: const {});
    await pumpEventQueue();
    sync.debugSetRestoreEndedUserIdForTest(kTestUserId);
    sync.restoreGaveUpTick.value++;
    await storedReadings(1);
    expect(weighIns(), [key(1)]);
  });

  test('a phone without the profile stores nothing and makes none up', () async {
    await import(1, 76.0);
    expect(weighIns(), isEmpty);
    expect(box.userBox.get('profile'), isNull);
    await box.userBox.put('profile', <String, dynamic>{'full_name': 'X'});
    await import(1, 76.0);
    expect(weighIns(), isEmpty);
  });

  test('a day after today and a weight that is none are refused', () async {
    await profile();
    for (final days in [-1, -2]) {
      await import(days, 80.0);
    }
    for (final kg in [0.0, -1.0, 500.1, double.nan]) {
      await import(1, kg);
    }
    expect(weighIns(), isEmpty);
  });

  test('a weigh-in typed while the import waits for the profile has the last word', () async {
    await profile();
    final gate = Future<void>.delayed(const Duration(milliseconds: 60));
    final held = ProfileWriteService.instance.debugHoldLockUntil(gate);
    final importing = import(0, 79.0);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(weighIns(), [key(0)]);
    await HealthWriteService.instance.logWeight(date: noon, weightKg: 78.0, source: WriteSource.manual);
    await importing;
    await held;
    expect((box.healthBox.get(key(0)) as Map)['weight_kg'], 78.0);
    expect(profileNow()['current_weight_kg'], 80.0, reason: 'the typed weigh-in writes the profile itself');
  });

  test('a profile that cannot be written takes the weigh-in back, and the next start brings both', () async {
    await profile();
    ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
    await import(1, 79.0);
    expect(weighIns(), isEmpty, reason: 'with the row the next start would find the day done');
    expect(stored, isEmpty);

    await import(1, 79.0);
    expect(weighIns(), [key(1)]);
    expect(profileNow()['current_weight_kg'], 79.0);
    expect(stored, hasLength(1));

    ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
    await import(1, 78.6);
    expect((box.healthBox.get(key(1)) as Map)['weight_kg'], 79.0, reason: 'the earlier reading of that day is back');
    await import(1, 78.6);
    expect((box.healthBox.get(key(1)) as Map)['weight_kg'], 78.6);
    expect(profileNow()['current_weight_kg'], 78.6);
  });

  test('a weigh-in typed while the profile write fails is not taken back', () async {
    await profile();
    final gate = Future<void>.delayed(const Duration(milliseconds: 60));
    final held = ProfileWriteService.instance.debugHoldLockUntil(gate);
    ProfileWriteService.instance.debugFailNextPatchWith = StateError('disk');
    final importing = import(0, 79.0);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await HealthWriteService.instance.logWeight(date: noon, weightKg: 78.0, source: WriteSource.manual);
    await importing;
    await held;
    expect((box.healthBox.get(key(0)) as Map)['weight_kg'], 78.0);
  });

  test('a reading is not kept for the day its account comes back', () async {
    const other = '11111111-aaaa-bbbb-cccc-dddddddddddd';
    await profile();
    sync.debugSetRestoreSettledUserIdForTest(null);
    await import(1, 76.0);

    HiveUserSession.debugCurrentUidResolverForTests = () => other;
    await HiveUserSession.openForUser(other);
    sync.debugSetRestoreSettledUserIdForTest(other);
    sync.restoreCompletedTick.value++;
    await pumpEventQueue();

    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await HiveUserSession.openForUser(kTestUserId);
    await profile();
    sync.debugSetRestoreSettledUserIdForTest(kTestUserId);
    sync.restoreCompletedTick.value++;
    await pumpEventQueue();
    expect(weighIns(), isEmpty);
  });

  test('a weight is read back to the oldest day of the mean the targets follow', () {
    expect(weightReadFrom(DateTime.utc(2031, 5, 20, 9)), DateTime.utc(2031, 5, 14, 9));
  });

  test('the newest reading counts, under the moment it was measured', () {
    HealthDataPoint point(double kg, DateTime at) => HealthDataPoint(
          uuid: '$at',
          value: NumericHealthValue(numericValue: kg),
          type: HealthDataType.WEIGHT,
          unit: HealthDataUnit.KILOGRAM,
          dateFrom: at,
          dateTo: at,
          sourcePlatform: HealthPlatformType.googleHealthConnect,
          sourceDeviceId: '',
          sourceId: '',
          sourceName: '',
        );
    expect(newestWeightOf(const []), isNull);
    expect(newestWeightOf([point(80, ago(5)), point(79, ago(2)), point(81, ago(6))]), (kg: 79.0, measuredAt: ago(2)));
  });

  test('the app tells the screens, and takes the callback back', () {
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains('showImportedWeighIn(ref.invalidate, refresh,\n            context: AppRouter.navigatorKey.currentContext);'));
    expect(app, contains('ImportedWeighIns.onStored = null;'));
  });

  test('the wirings (source): the health sync hands its reading over; the row and the snapshot are pushed', () {
    final health = File('lib/core/services/health_sync_service.dart').readAsStringSync();
    expect(health, contains('    final weight = await fetchLatestWeight();\n    if (weight != null) await ImportedWeighIns.instance.take(weight);'));
    expect(health, contains('final from = weightReadFrom(now);'));
    expect(health, contains('types: [HealthDataType.WEIGHT],\n        startTime: from,'));
    final own = File('lib/core/services/imported_weigh_in.dart').readAsStringSync();
    expect(own, contains('    unawaited(SyncService.instance.syncWeightNow());\n    unawaited(SyncService.instance.pushSnapshot());\n'));
  });
}
