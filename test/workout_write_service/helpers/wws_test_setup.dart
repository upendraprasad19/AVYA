import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';

Directory? _tempDir;

Future<void> wwsTestSetup() async {
  _tempDir = await Directory.systemTemp.createTemp('wws_test_');

  // Mock path_provider so Hive.initFlutter-equivalent calls resolve
  // in pure-unit-test mode.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => _tempDir!.path,
  );

  Hive.init(_tempDir!.path);

  // Bypass GuardedBox ownership assertion — Supabase isn't initialised
  // in unit tests. Reset in teardown so leakage doesn't cross suites.
  GuardedBox.testBypassOwnership = true;

  // HiveService.instance.init() registers adapters + opens shared
  // boxes. Must be called before HiveUserSession.openForUser so the
  // user-scoped boxes pick up the same adapter registry.
  await HiveService.instance.init();
  // HiveService is a singleton whose _initialized flag never resets, so from
  // the SECOND test in a worker init() returns early (hive_service.dart:75)
  // while wwsTestTeardown's Hive.close() has closed every shared box. Reopen
  // them here — the list mirrors HiveService._sharedBoxNames, same as
  // test/helpers/hive_test_setup.dart — or HiveUserSession's migrationBox
  // read logs "migrationBox unavailable" on every later test (day-swapper +
  // sync-load Task 31 finding).
  for (final name in const [
    'exerciseBox',
    'foodBox',
    'syncBox',
    'configBox',
    'migrationBox',
  ]) {
    if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
  }

  // Test user — full UUID (HiveUserSession derives 8-hex hash).
  await HiveUserSession.openForUser(
    'test-user-id-12345678-aaaa-bbbb-cccc-dddddddddddd',
  );
}

Future<void> wwsTestTeardown() async {
  // OI-538 4e-i-b1: drain exercise-log follow-up pushes first (returns at once
  // when none is pending; never constructs SyncService), then reset.
  try {
    await ExlogPushState.debugAwaitExlogFollowUpsIfCreated();
    ExlogPushState.debugReset();
  } catch (_) {}
  GuardedBox.testBypassOwnership = false;
  // Close all user-scoped boxes + null out HiveUserSession static state.
  // Without this, the next test's openForUser is a no-op (idempotent
  // same-id short-circuit) but the box files have been deleted.
  await HiveUserSession.closeAll();
  await Hive.deleteFromDisk();
  await Hive.close();
  if (_tempDir != null && await _tempDir!.exists()) {
    await _tempDir!.delete(recursive: true);
  }
  _tempDir = null;
}
