// What the data export of the Profile screen holds, over real boxes (OI-744): every row of the user, no bookkeeping, and
// counts of what is in it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/own_logs_back_marks.dart';
import 'package:icanbefitter/features/profile/services/user_data_export.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await setUpHiveForTests());
  tearDown(() => tearDownHiveForTests(dir));

  Map<String, dynamic> export() {
    final hive = HiveService.instance;
    return userDataExport(
      at: DateTime.utc(2031, 3, 5, 6),
      userBox: hive.userBox,
      workoutBox: hive.workoutBox,
      nutritionBox: hive.nutritionBox,
      healthBox: hive.healthBox,
    );
  }

  test('rows, their counts, and none of the bookkeeping beside them', () async {
    final hive = HiveService.instance;
    await hive.userBox.put('profile', {'name': 'Test', 'goal': 'muscle_gain'});
    await hive.userBox.put('something_else', {'secret': 1});
    await hive.workoutBox.put('wlog_2031-03-04', {'date': '2031-03-04', 'status': 'completed'});
    await hive.workoutBox.put('schedule_2031-03-05', {'date': '2031-03-05', 'status': 'planned'});
    await hive.nutritionBox.put('nlog_1', {'meal_type': 'lunch'});
    await hive.nutritionBox.put('nslot_ledger_2031-03-04', {'rev': 1});
    await hive.nutritionBox.put('recent_deletes', ['nlog_0']);
    await hive.healthBox.put('weight_2031-03-04', {'weight_kg': 75.0});
    await hive.healthBox.put('water_ml_2031-03-04', 2500);
    OwnLogsBackMarks.record(failed: const {});
    expect(OwnLogsBackMarks.complete, isTrue);

    final data = export();
    expect(data, {
      'exported_at': '2031-03-05T06:00:00.000Z',
      'profile': {'name': 'Test', 'goal': 'muscle_gain'},
      'workout_logs': [
        {'date': '2031-03-05', 'status': 'planned'},
        {'date': '2031-03-04', 'status': 'completed'},
      ],
      'workout_logs_count': 2,
      'nutrition_logs': [
        {'meal_type': 'lunch'},
      ],
      'nutrition_logs_count': 1,
      'health_logs': [
        {'weight_kg': 75.0},
      ],
      'health_logs_count': 1,
    });
    expect(jsonEncode(data), isNot(contains('own_logs_back')));
  });

  test('what the user told Home goes along; a damaged one is left out', () async {
    final box = HiveService.instance.workoutBox;
    await box.put('missed_question', jsonEncode({'weeks': {'2031-03-03': {'missed_on': '2031-03-04', 'answer': 'other', 'note': 'my words'}}}));
    await box.put('sick_days', jsonEncode({'days': {'2031-03-05': {'p': true}}}));
    await box.put('weekly_aims', jsonEncode({'aims': {'2031-03-03': {'k': 'protein', 'g': 4}}}));
    await box.put('first_week', 'not json');
    final data = export();
    expect(data['missed_question'], {
      'weeks': {
        '2031-03-03': {'missed_on': '2031-03-04', 'answer': 'other', 'note': 'my words'}
      }
    });
    expect(data['sick_days'], {'days': {'2031-03-05': {'p': true}}});
    expect(data['weekly_aims'], {'aims': {'2031-03-03': {'k': 'protein', 'g': 4}}});
    expect(data.containsKey('first_week'), isFalse);
  });

  test('a phone without anything: an empty export, not an error', () {
    expect(export(), {
      'exported_at': '2031-03-05T06:00:00.000Z',
      'profile': <String, dynamic>{},
      'workout_logs': <Object>[],
      'workout_logs_count': 0,
      'nutrition_logs': <Object>[],
      'nutrition_logs_count': 0,
      'health_logs': <Object>[],
      'health_logs_count': 0,
    });
  });
}
