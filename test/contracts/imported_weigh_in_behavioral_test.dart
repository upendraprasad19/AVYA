// OI-713: the health import stored the last reading of seven days as TODAY's weigh-in, every day again, and never told the
// profile. A reading belongs to the day it was measured on, and the newest weigh-in is the profile's weight.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/imported_weigh_in.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  final now = DateTime.now();
  DateTime ago(int days) => now.subtract(Duration(days: days));
  String key(int days) => 'weight_${istDateStr(ago(days))}';
  final box = HiveService.instance;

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
  Future<void> manual(int days, double kg) => box.healthBox.put(key(days), {'type': 'weight_log', 'date': istDateStr(ago(days)), 'weight_kg': kg, 'source': 'manual'});
  Future<bool> import(int days, double kg) => storeImportedWeighIn((kg: kg, measuredAt: ago(days)), now: now);

  setUp(() async => dir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(dir));

  test('a reading of five days ago is the weigh-in of that day, once, and the profile follows', () async {
    await profile();
    expect(await import(5, 79.2), isTrue);
    expect(box.healthBox.keys, [key(5)], reason: 'no row for today');
    expect((box.healthBox.get(key(5)) as Map)['weight_kg'], 79.2);
    expect((box.healthBox.get(key(5)) as Map)['date'], istDateStr(ago(5)));
    expect(profileNow()['current_weight_kg'], 79.2);
    expect(profileNow()['daily_calories'], 2000, reason: 'inside the 2 kg band');

    expect(await import(5, 79.2), isFalse, reason: 'the same reading at the next launch');
    expect(box.healthBox.keys, [key(5)]);
  });

  test('an older reading is history: a later weigh-in keeps the profile', () async {
    await profile({'current_weight_kg': 78.0});
    await manual(1, 78.0);
    expect(await import(4, 81.0), isTrue);
    expect(box.healthBox.get(key(4)), isNotNull);
    expect(profileNow()['current_weight_kg'], 78.0);
  });

  test('a day that has a weigh-in keeps it', () async {
    await profile();
    await manual(0, 77.0);
    expect(await import(0, 81.0), isFalse);
    expect((box.healthBox.get(key(0)) as Map)['weight_kg'], 77.0);
    expect(profileNow()['current_weight_kg'], 80.0);
  });

  test('past the band the targets follow, as after a weigh-in in the app', () async {
    await profile();
    expect(await import(0, 76.0), isTrue);
    expect(profileNow()['current_weight_kg'], 76.0);
    expect(profileNow()['targets_basis_weight_kg'], 76.0);
    expect(profileNow()['daily_calories'], isNot(2000));
  });

  test('a phone without the profile yet waits for the restore: nothing is stored or made up', () async {
    expect(await import(0, 76.0), isFalse);
    expect(box.healthBox.keys, isEmpty);
    expect(box.userBox.get('profile'), isNull);
    await box.userBox.put('profile', <String, dynamic>{'full_name': 'X'});
    expect(await import(0, 76.0), isFalse);
  });

  test('a day after today and a weight that is none are refused', () async {
    await profile();
    expect(await import(-2, 80.0), isFalse);
    expect(await import(0, 0), isFalse);
    expect(await import(0, 501), isFalse);
    expect(await import(0, double.nan), isFalse);
    expect(box.healthBox.keys, isEmpty);
  });
}
