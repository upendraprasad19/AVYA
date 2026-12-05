@Timeout(Duration(minutes: 3))
library;

// OI-526 gap 2 - `UserRepository.clearAllData({stillCurrent})`. The callback
// is asked before EACH of the nine boxes; false skips that box (a skipped box
// is not a failure); null clears all nine as before. Real Hive.
//
// Plan: docs/plans/oi208-signout-ceiling.md
// Run: flutter test test/contracts/clear_all_data_superseded_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tempDir);
  });

  final hive = HiveService.instance;
  // In the order clearAllData clears them.
  List<(String, Box Function())> boxes() => [
        ('userBox', () => hive.userBox),
        ('workoutBox', () => hive.workoutBox),
        ('nutritionBox', () => hive.nutritionBox),
        ('healthBox', () => hive.healthBox),
        ('coachBox', () => hive.coachBox),
        ('customBox', () => hive.customBox),
        ('notificationsBox', () => hive.notificationsBox),
        ('syncBox', () => hive.syncBox),
        ('configBox', () => hive.configBox),
      ];

  Future<void> seed() async {
    for (final b in boxes()) {
      await b.$2().put('row', 'v');
    }
  }

  List<String> survivors() =>
      [for (final b in boxes()) if (b.$2().get('row') != null) b.$1];

  test('null clears all nine boxes (the call every other caller makes)',
      () async {
    await seed();
    final result = await UserRepository.instance.clearAllData();
    expect(result.hasFailures, isFalse);
    expect(survivors(), isEmpty);
  });

  test('a callback that stays true clears all nine', () async {
    await seed();
    var asked = 0;
    await UserRepository.instance.clearAllData(stillCurrent: () {
      asked++;
      return true;
    });
    expect(survivors(), isEmpty);
    expect(asked, 9, reason: 'asked before each box');
  });

  test('flipping false after the third box leaves the later boxes alone',
      () async {
    await seed();
    var asked = 0;
    final result = await UserRepository.instance.clearAllData(
        stillCurrent: () => ++asked <= 3);
    expect(result.hasFailures, isFalse, reason: 'a skip is not a failure');
    expect(survivors(), [
      'healthBox',
      'coachBox',
      'customBox',
      'notificationsBox',
      'syncBox',
      'configBox',
    ]);
    expect(asked, 9, reason: 'asked before every box, not once at the start');
  });

  test('false from the start clears nothing and reports no failure', () async {
    await seed();
    final result = await UserRepository.instance
        .clearAllData(stillCurrent: () => false);
    expect(result.hasFailures, isFalse);
    expect(survivors().length, 9);
  });

  test('a callback that throws fails open: every box is cleared and no failure',
      () async {
    await seed();
    final result = await UserRepository.instance
        .clearAllData(stillCurrent: () => throw StateError('boom'));
    expect(result.hasFailures, isFalse,
        reason: 'the throw is not counted as a failed clear');
    expect(survivors(), isEmpty);
  });
}
