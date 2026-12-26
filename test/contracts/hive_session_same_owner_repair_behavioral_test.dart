@Timeout(Duration(minutes: 5))
library;

// OI-526 gap 3 - BEHAVIOURAL. `openForUser(sameUser)` used to return at once
// ("hive_session_reopen_noop") without checking that the 7 boxes were open, and
// `ensureOpenedForCurrentSession` returned the uid on `owner == userId` alone.
// A session whose owner is set over a closed box (a throwing close, a box
// closed from outside) therefore stayed broken: every read threw `Box not
// found` until a different user signed in.
//
// The same-owner branch now reopens ONLY the closed boxes (never deletes a
// box, never fires the owner listenable or the singleton registry), and a box
// whose reopen keeps failing is left alone for 60 s so the ~120 `ensureOpened`
// call sites cannot flood the lock and the telemetry.
//
// Diagnose: docs/diagnoses/2026-12-02-signout-wipe-owner-first-c4e7a9.md
// Run: flutter test test/contracts/hive_session_same_owner_repair_behavioral_test.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

const _repairOpenReason = 'hive_user_session_repair_open';
const _roots = HiveUserSession.userScopedBoxRoots;

void main() {
  late Directory tempDir;
  late List<String> reported;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    reported = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => reported.add(reason);
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
  });

  tearDown(() async {
    HiveUserSession.debugOpenBoxForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    HiveUserSession.debugResetHardeningCacheForTests();
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  String nameOf(String root) =>
      HiveUserSession.namespacedBoxName(root, kTestUserId);

  File fileOf(String root) =>
      File('${tempDir.path}/${nameOf(root).toLowerCase()}.hive');

  Future<void> seedAndClose(String root) async {
    await Hive.box(nameOf(root)).put('row', 'value of $root');
    await Hive.box(nameOf(root)).close();
    expect(Hive.isBoxOpen(nameOf(root)), isFalse);
  }

  test('T9 openForUser(same) reopens exactly the closed box, silently',
      () async {
    const closed = HiveService.workoutBoxName;
    await seedAndClose(closed);
    final other = Hive.box(nameOf(HiveService.userBoxName));
    var ownerEvents = 0;
    void onOwner() => ownerEvents++;
    HiveUserSession.currentOwnerListenable.addListener(onOwner);
    addTearDown(
        () => HiveUserSession.currentOwnerListenable.removeListener(onOwner));
    var registryCalls = 0;
    SingletonLifecycleRegistry.register('oi526_repair', () => registryCalls++);
    addTearDown(
        () => SingletonLifecycleRegistry.register('oi526_repair', () {}));

    await HiveUserSession.openForUser(kTestUserId);

    expect(Hive.isBoxOpen(nameOf(closed)), isTrue);
    expect(Hive.box(nameOf(closed)).get('row'), 'value of $closed',
        reason: 'the repair reopens the file, it never recreates it');
    expect(identical(Hive.box(nameOf(HiveService.userBoxName)), other), isTrue,
        reason: 'boxes that were open are not touched');
    expect(ownerEvents, 0);
    expect(registryCalls, 0);
    expect(HiveUserSession.currentOwnerFullId, kTestUserId);
  });

  test('T10 with every box open the same-owner call is the old no-op',
      () async {
    final before = {for (final r in _roots) r: Hive.box(nameOf(r))};

    await HiveUserSession.openForUser(kTestUserId);

    for (final r in _roots) {
      expect(identical(Hive.box(nameOf(r)), before[r]), isTrue, reason: r);
    }
  });

  test('T11 ensureOpenedForCurrentSession repairs a closed box', () async {
    const closed = HiveService.healthBoxName;
    await seedAndClose(closed);

    final got = await HiveUserSession.ensureOpenedForCurrentSession();

    expect(got, kTestUserId);
    expect(Hive.isBoxOpen(nameOf(closed)), isTrue);
  });

  test('T12 switch set: no repair, the old no-op', () async {
    const closed = HiveService.coachBoxName;
    await seedAndClose(closed);
    await HiveService.instance.migrationBox
        .put(HiveUserSession.hardeningSwitchKey, true);

    await HiveUserSession.openForUser(kTestUserId);
    final got = await HiveUserSession.ensureOpenedForCurrentSession();

    expect(got, kTestUserId);
    expect(Hive.isBoxOpen(nameOf(closed)), isFalse);
  });

  test(
      'T13 a repair whose open throws is reported once, leaves the box closed '
      'and its file on disk, and still repairs the other boxes', () async {
    const broken = HiveService.customBoxName;
    const fine = HiveService.nutritionBoxName;
    await seedAndClose(broken);
    await seedAndClose(fine);
    expect(fileOf(broken).existsSync(), isTrue);
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      // A HiveError is what a corrupt box raises; the first-open path would
      // answer it with deleteBoxFromDisk, the repair must not.
      if (boxName == nameOf(broken)) throw HiveError('corrupt on purpose');
    };

    await HiveUserSession.openForUser(kTestUserId);

    expect(reported.where((r) => r == _repairOpenReason), hasLength(1));
    expect(Hive.isBoxOpen(nameOf(broken)), isFalse);
    expect(fileOf(broken).existsSync(), isTrue,
        reason: 'the repair never deletes a box');
    expect(Hive.isBoxOpen(nameOf(fine)), isTrue);
    expect(HiveUserSession.currentOwnerFullId, kTestUserId);
  });

  test('T14 the 60 s rest: 59 s still rests, 61 s retries', () async {
    const broken = HiveService.customBoxName;
    await seedAndClose(broken);
    var attempts = 0;
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      if (boxName == nameOf(broken)) {
        attempts++;
        throw HiveError('still broken');
      }
    };
    var now = DateTime(2026, 12, 2, 10);
    setTestClock(() => now);

    await HiveUserSession.ensureOpenedForCurrentSession();
    expect(attempts, 1);
    expect(reported.where((r) => r == _repairOpenReason), hasLength(1));

    now = now.add(const Duration(seconds: 30));
    await HiveUserSession.ensureOpenedForCurrentSession();
    await HiveUserSession.openForUser(kTestUserId);
    expect(attempts, 1, reason: 'cool-down: no retry, no lock, no report');
    expect(reported.where((r) => r == _repairOpenReason), hasLength(1));

    now = DateTime(2026, 12, 2, 10).add(const Duration(seconds: 59));
    await HiveUserSession.ensureOpenedForCurrentSession();
    expect(attempts, 1, reason: '59 s is still inside the rest');

    now = DateTime(2026, 12, 2, 10).add(const Duration(seconds: 61));
    await HiveUserSession.ensureOpenedForCurrentSession();
    expect(attempts, 2, reason: 'after 60 s the box is tried again');
  });

  test('T14b a clock stepped back does not block the retry', () async {
    const broken = HiveService.customBoxName;
    await seedAndClose(broken);
    var attempts = 0;
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      if (boxName == nameOf(broken)) {
        attempts++;
        throw HiveError('still broken');
      }
    };
    var now = DateTime(2026, 12, 2, 10);
    setTestClock(() => now);

    await HiveUserSession.ensureOpenedForCurrentSession();
    expect(attempts, 1);

    now = now.subtract(const Duration(hours: 1));
    await HiveUserSession.ensureOpenedForCurrentSession();
    expect(attempts, 2,
        reason: 'a negative age means the rest is over, not "wait an hour"');
  });

  test('T14c after a swap a failure stamped for user A does not rest B\'s same box',
      () async {
    const broken = HiveService.customBoxName;
    await seedAndClose(broken);
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      if (boxName == nameOf(broken)) throw HiveError('A broken');
    };
    var now = DateTime(2026, 12, 2, 10);
    setTestClock(() => now);
    await HiveUserSession.ensureOpenedForCurrentSession();
    expect(reported.where((r) => r == _repairOpenReason), hasLength(1));

    // swap to B 5 s later (both the first-open and the close path clear the
    // map, so only their removal TOGETHER is pinned), close B's custom box
    // and ask again
    const userB = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
    HiveUserSession.debugCurrentUidResolverForTests = () => userB;
    HiveUserSession.debugOpenBoxForTests = null;
    now = now.add(const Duration(seconds: 5));
    await HiveUserSession.openForUser(userB);
    await Hive.box(HiveUserSession.namespacedBoxName(broken, userB)).close();
    await HiveUserSession.ensureOpenedForCurrentSession();

    expect(
        Hive.isBoxOpen(HiveUserSession.namespacedBoxName(broken, userB)), isTrue,
        reason: 'the swap cleared the rest map: B is repaired at once');
  });

  test(
      'T15 with the switch set no repair runs, and the rest map stays empty '
      '(a stamp would suppress the repair once the switch is cleared)',
      () async {
    const closed = HiveService.notificationsBoxName;
    await seedAndClose(closed);
    await HiveService.instance.migrationBox
        .put(HiveUserSession.hardeningSwitchKey, true);
    var attempts = 0;
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      attempts++;
      throw StateError('must not be reached with the switch set');
    };

    await HiveUserSession.openForUser(kTestUserId);
    expect(attempts, 0);
    expect(reported, isNot(contains(_repairOpenReason)));

    await HiveService.instance.migrationBox
        .delete(HiveUserSession.hardeningSwitchKey);
    HiveUserSession.debugResetHardeningCacheForTests();
    HiveUserSession.debugOpenBoxForTests = null;
    await HiveUserSession.openForUser(kTestUserId);
    expect(Hive.isBoxOpen(nameOf(closed)), isTrue,
        reason: 'repair runs at once (the reset above clears the map, so this '
            'pins only that the switch-set session did not repair)');
  });

  test(
      'T16 the FIRST open still answers a corrupt box by deleting and '
      'reopening it, and reports it', () async {
    const userB = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
    const corrupt = HiveService.healthBoxName;
    final bName = HiveUserSession.namespacedBoxName(corrupt, userB);
    var thrown = 0;
    HiveUserSession.debugCurrentUidResolverForTests = () => userB;
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      if (boxName == bName && thrown++ == 0) throw HiveError('corrupt');
    };

    await HiveUserSession.openForUser(userB);

    expect(thrown, 1);
    expect(Hive.isBoxOpen(bName), isTrue);
    expect(reported, contains('hive_user_session_open_box_corrupt'));
    expect(reported, isNot(contains(_repairOpenReason)));
    expect(HiveUserSession.currentOwnerFullId, userB);
  });

  test(
      'T16b the sequential first open (disable_parallel_hive_box_open) '
      'recovers a corrupt box too', () async {
    const userB = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
    const corrupt = HiveService.healthBoxName;
    final bName = HiveUserSession.namespacedBoxName(corrupt, userB);
    await HiveService.instance.configBox
        .put('disable_parallel_hive_box_open', true);
    var thrown = 0;
    HiveUserSession.debugCurrentUidResolverForTests = () => userB;
    HiveUserSession.debugOpenBoxForTests = (boxName) async {
      if (boxName == bName && thrown++ == 0) throw HiveError('corrupt');
    };

    await HiveUserSession.openForUser(userB);

    expect(thrown, 1);
    expect(Hive.isBoxOpen(bName), isTrue);
    expect(reported, contains('hive_user_session_open_box_corrupt'));
    expect(HiveUserSession.currentOwnerFullId, userB);
  });
}
