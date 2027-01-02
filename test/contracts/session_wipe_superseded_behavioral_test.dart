@Timeout(Duration(minutes: 3))
library;

// OI-526 gap 2 - BEHAVIOURAL. `HiveUserSession.deleteAllFilesForCurrentUser`
// takes an optional `stillCurrent` callback and evaluates it INSIDE
// `_sessionLock`, after the owner-null early return. A teardown that waited
// for the lock while another user's `openForUser` ran must not wipe that
// user's boxes.
//
// The lock is held by `openForUser(B)` (paused inside its `_closeAllLocked`
// through `debugTeardownStepHookForTests`) while the wipe queues behind it.
// Real Hive, real files.
//
// Plan: docs/plans/oi208-signout-ceiling.md
// Run: flutter test test/contracts/session_wipe_superseded_behavioral_test.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';

import '../helpers/hive_test_setup.dart';

const _b = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _roots = HiveUserSession.userScopedBoxRoots;

void main() {
  late Directory tempDir;
  late List<String> events;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    events = <String>[];
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add(op);
    // B has persisted rows from an earlier session; A (the test user) is open.
    await HiveUserSession.openForUser(_b);
    await Hive.box(HiveUserSession.namespacedBoxName(_roots.first, _b))
        .put('row', 'B data');
    await HiveUserSession.openForUser(kTestUserId);
  });

  tearDown(() async {
    HiveUserSession.debugTeardownStepHookForTests = null;
    HiveUserSession.debugResetHardeningCacheForTests();
    ErrorTelemetry.debugOnLogEventForTests = null;
    await tearDownHiveForTests(tempDir);
  });

  /// Starts `openForUser(B)` and holds it inside the lock (it is closing A).
  /// Returns the open's future and the gate that lets it finish.
  Future<(Future<void>, Completer<void>)> holdLockWithOpenOfB() async {
    final entered = Completer<void>();
    final release = Completer<void>();
    var first = true;
    HiveUserSession.debugTeardownStepHookForTests = (root) async {
      if (!first) return;
      first = false;
      entered.complete();
      await release.future.timeout(const Duration(seconds: 5),
          onTimeout: () => throw StateError('HUNG: lock never released'));
    };
    final open = HiveUserSession.openForUser(_b);
    await entered.future.timeout(const Duration(seconds: 5),
        onTimeout: () => throw StateError('HUNG: hook never entered'));
    return (open, release);
  }

  bool bOpen() => _roots.every(
      (r) => Hive.isBoxOpen(HiveUserSession.namespacedBoxName(r, _b)));

  test('a callback that goes false while queued: the new session survives',
      () async {
    final (open, release) = await holdLockWithOpenOfB();
    var current = true;
    var asked = 0;
    final wipe = HiveUserSession.deleteAllFilesForCurrentUser(
        stillCurrent: () {
      asked++;
      return current;
    });
    // The sign-in landed while the wipe waited.
    current = false;
    release.complete();
    await open;
    await wipe.timeout(const Duration(seconds: 5),
        onTimeout: () => throw StateError('HUNG: wipe'));
    expect(asked, 1, reason: 'asked once, inside the lock, after the open');
    expect(HiveUserSession.currentOwnerFullId, _b);
    expect(bOpen(), isTrue, reason: "B's boxes are still open");
    expect(
        Hive.box(HiveUserSession.namespacedBoxName(_roots.first, _b))
            .get('row'),
        'B data');
    expect(events, contains('hive_session_wipe_superseded'));
  });

  test('a callback that stays true wipes the session that is current',
      () async {
    final (open, release) = await holdLockWithOpenOfB();
    final wipe = HiveUserSession.deleteAllFilesForCurrentUser(
        stillCurrent: () => true);
    release.complete();
    await open;
    await wipe.timeout(const Duration(seconds: 5),
        onTimeout: () => throw StateError('HUNG: wipe'));
    expect(HiveUserSession.currentOwnerFullId, isNull);
    expect(bOpen(), isFalse);
    expect(events, isNot(contains('hive_session_wipe_superseded')));
  });

  test('no callback wipes exactly as before', () async {
    final (open, release) = await holdLockWithOpenOfB();
    final wipe = HiveUserSession.deleteAllFilesForCurrentUser();
    release.complete();
    await open;
    await wipe.timeout(const Duration(seconds: 5),
        onTimeout: () => throw StateError('HUNG: wipe'));
    expect(HiveUserSession.currentOwnerFullId, isNull);
    expect(bOpen(), isFalse);
  });

  test('a callback that throws fails open: the wipe runs', () async {
    final wipe = HiveUserSession.deleteAllFilesForCurrentUser(
        stillCurrent: () => throw StateError('boom'));
    await wipe.timeout(const Duration(seconds: 5),
        onTimeout: () => throw StateError('HUNG: wipe'));
    expect(HiveUserSession.currentOwnerFullId, isNull);
  });

  test('with the owner already null the callback is never asked', () async {
    await HiveUserSession.deleteAllFilesForCurrentUser();
    var asked = 0;
    await HiveUserSession.deleteAllFilesForCurrentUser(stillCurrent: () {
      asked++;
      return true;
    });
    expect(asked, 0, reason: 'the owner-null return comes first');
  });

  test('the kill switch ON: the callback is ignored and the wipe runs',
      () async {
    await HiveService.instance.migrationBox
        .put(HiveUserSession.hardeningSwitchKey, true);
    final (open, release) = await holdLockWithOpenOfB();
    final wipe = HiveUserSession.deleteAllFilesForCurrentUser(
        stillCurrent: () => false);
    release.complete();
    await open;
    await wipe.timeout(const Duration(seconds: 5),
        onTimeout: () => throw StateError('HUNG: wipe'));
    expect(HiveUserSession.isSignOutHardeningOff, isTrue);
    expect(HiveUserSession.currentOwnerFullId, isNull,
        reason: 'engaged: every step runs as before');
    await HiveService.instance.migrationBox
        .delete(HiveUserSession.hardeningSwitchKey);
  });
}
