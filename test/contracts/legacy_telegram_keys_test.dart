// OI-683: the two local keys of the dropped Telegram coach channel
// (`telegram_connected`, `coach_channel`) may still sit on an old install.
// Nothing writes or reads them any more. This pins what happens to a leftover:
// the config -> user migrator no longer carries it into the account's box, and
// sign-out (`UserRepository.clearAllData`) still removes it from both boxes.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/user_config_migrator.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

const _legacy = <String, Object>{
  'telegram_connected': true,
  'coach_channel': 'telegram',
};

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tempDir);
  });

  test('the migrator leaves a leftover channel key where it is', () async {
    final cfg = HiveService.instance.configBox;
    for (final e in _legacy.entries) {
      await cfg.put(e.key, e.value);
    }
    // Positive control: a key that IS user-scoped moves in the same run.
    await cfg.put('ai_trial_start', '2026-04-15T08:00:00Z');

    final result = await UserConfigMigrator.runIfNeeded();

    final userBox = HiveService.instance.userBox;
    expect(result.copiedKeys, contains('ai_trial_start'));
    expect(userBox.containsKey('ai_trial_start'), isTrue);
    for (final key in _legacy.keys) {
      expect(result.copiedKeys, isNot(contains(key)));
      expect(userBox.containsKey(key), isFalse, reason: key);
    }
  });

  test('sign-out clears a leftover channel key from both boxes', () async {
    final cfg = HiveService.instance.configBox;
    final userBox = HiveService.instance.userBox;
    for (final e in _legacy.entries) {
      await cfg.put(e.key, e.value);
      await userBox.put(e.key, e.value);
    }

    await UserRepository.instance.clearAllData();

    for (final key in _legacy.keys) {
      expect(HiveService.instance.configBox.containsKey(key), isFalse,
          reason: 'configBox $key');
      expect(HiveService.instance.userBox.containsKey(key), isFalse,
          reason: 'userBox $key');
    }
  });
}
