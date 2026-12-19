@Timeout(Duration(minutes: 5))
library;

// OI-526 gap 1 - BEHAVIOURAL. The sign-out wipe used to clear the Hive owner
// (and the owner listenable) only AFTER it had closed or deleted the 7
// user-scoped boxes. Anything that read in between saw "owner set, box gone":
// `HiveError: Box not found`, the 35 token-guarded providers still reading
// (the token only flips to '<anon>' when the listenable goes null), a sync
// entry returning the uid and then touching a closing box, and MigratedKey
// writes landing in a box that was about to be deleted.
//
// The wipe now clears the owner FIRST and sets `isSessionWipeRunning` for its
// duration (kill switch: `disable_signout_teardown_hardening` in migrationBox).
//
// Real Hive, the real token provider, a real provider. The loop is paused
// between boxes by `debugTeardownStepHookForTests`, inside the held
// `_sessionLock`, so each reader is exercised at the exact moment of the gap.
//
// Diagnose: docs/diagnoses/2026-12-02-signout-wipe-owner-first-c4e7a9.md
// Run: flutter test test/contracts/session_wipe_owner_first_behavioral_test.dart

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';

import '../helpers/hive_test_setup.dart';

const _closeReason = 'hive_user_session_close_box';
const _userB = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _roots = HiveUserSession.userScopedBoxRoots;

void main() {
  late Directory tempDir;
  late List<String> reported;
  late List<String> ranAt;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    reported = <String>[];
    ranAt = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) => reported.add(reason);
    // setUpHiveForTests makes the auth uid FOLLOW the Hive owner, which is null
    // once the wipe clears it first. A signed-in app has a live auth uid until
    // `auth.signOut` (the last teardown step), so pin it.
    debugAuthUidResolverForTests = () => kTestUserId;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
  });

  tearDown(() async {
    HiveUserSession.debugIsWebForTests = null;
    HiveUserSession.debugBeforeWebWipeClear = null;
    HiveUserSession.debugTeardownStepHookForTests = null;
    HiveUserSession.debugCloseBoxForTests = null;
    HiveUserSession.debugOpenBoxForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    HiveUserSession.debugResetHardeningCacheForTests();
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    await tearDownHiveForTests(tempDir);
  });

  String nameOf(String root, [String user = kTestUserId]) =>
      HiveUserSession.namespacedBoxName(root, user);

  Future<void> seedAll() async {
    for (final root in _roots) {
      await Hive.box(nameOf(root)).put('row', 'value of $root');
    }
  }

  /// Runs [probe] at the top of every iteration of the wipe loop. A throw
  /// inside the probe would abort the wipe itself, so it is collected.
  void probeEachStep(
      List<String> failures, Future<void> Function(String root) probe) {
    HiveUserSession.debugTeardownStepHookForTests = (root) async {
      ranAt.add(root);
      try {
        await probe(root);
      } catch (e) {
        failures.add('$root: $e');
      }
    };
  }

  for (final web in const [false, true]) {
    final mode = web ? 'web' : 'native';

    group('owner-first wipe ($mode)', () {
      setUp(() => HiveUserSession.debugIsWebForTests = web);

      test('T1 at every step the owner is gone and readers get an EMPTY box',
          () async {
        await seedAll();
        final failures = <String>[];
        var steps = 0;
        probeEachStep(failures, (root) async {
          steps++;
          expect(HiveUserSession.currentOwnerFullId, isNull,
              reason: 'owner at $root');
          expect(HiveUserSession.currentOwnerHash, isNull,
              reason: 'hash at $root (wrapUserScopedBox reads both)');
          expect(HiveUserSession.currentOwnerListenable.value, isNull,
              reason: 'listenable at $root');
          expect(HiveUserSession.isSessionWipeRunning, isTrue,
              reason: 'flag at $root');
          for (final r in _roots) {
            // A box that is still open is the discriminating case: without
            // the guard it takes the auto-open fallback and serves the rows.
            final box = wrapUserScopedBox<dynamic>(r);
            expect(box.get('row'), isNull, reason: '$r read at $root');
            expect(box.length, 0, reason: '$r length at $root');
          }
        });

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(failures, isEmpty);
        expect(ranAt, _roots, reason: 'the probe must run at every step');
        expect(steps, _roots.length);
        expect(HiveUserSession.isSessionWipeRunning, isFalse);
      });

      test(
          'T1c a listener of the owner listenable already sees the wipe flag '
          'when the owner turns null', () async {
        await seedAll();
        final flagAtNull = <bool>[];
        void onOwner() {
          if (HiveUserSession.currentOwnerListenable.value == null) {
            flagAtNull.add(HiveUserSession.isSessionWipeRunning);
          }
        }

        HiveUserSession.currentOwnerListenable.addListener(onOwner);
        addTearDown(() =>
            HiveUserSession.currentOwnerListenable.removeListener(onOwner));

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(flagAtNull, isNotEmpty, reason: 'the listener must have run');
        expect(flagAtNull.first, isTrue,
            reason: 'the first null a listener sees is the wipe start');
      });

      test('T1b with no auth user the read takes the signed-out StateError',
          () async {
        await seedAll();
        final failures = <String>[];
        probeEachStep(failures, (root) async {
          debugAuthUidResolverForTests = () => null;
          expect(() => wrapUserScopedBox<dynamic>(root), throwsStateError,
              reason: 'unauthenticated reader at $root');
          debugAuthUidResolverForTests = () => kTestUserId;
        });

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(ranAt, _roots, reason: 'the probe must run at every step');
        expect(failures, isEmpty);
      });

      test('T2 ensureOpenedForCurrentSession returns null and opens nothing',
          () async {
        await seedAll();
        final failures = <String>[];
        probeEachStep(failures, (root) async {
          final openBefore =
              _roots.where((r) => Hive.isBoxOpen(nameOf(r))).toList();
          final got = await HiveUserSession.ensureOpenedForCurrentSession()
              .timeout(const Duration(seconds: 1), onTimeout: () => 'HUNG');
          expect(got, isNull, reason: 'ensureOpened at $root');
          final openAfter =
              _roots.where((r) => Hive.isBoxOpen(nameOf(r))).toList();
          expect(openAfter, openBefore, reason: 'boxes opened at $root');
        });

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(ranAt, _roots, reason: 'the probe must run at every step');
        expect(failures, isEmpty);
      });

      test('T3 a MigratedKey write during the wipe lands nowhere', () async {
        await seedAll();
        final failures = <String>[];
        probeEachStep(failures, (root) async {
          if (root != HiveService.userBoxName) return;
          await MigratedKey.write('oi526_probe', 1);
          expect(Hive.box(nameOf(root)).containsKey('oi526_probe'), isFalse,
              reason: 'the user box is about to be wiped');
          expect(HiveService.instance.configBox.containsKey('oi526_probe'),
              isFalse,
              reason: 'the shared configBox was emptied by clearAllData and '
                  'must not carry one user\'s value to the next');
        });

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(ranAt, _roots, reason: 'the probe must run at every step');
        expect(failures, isEmpty);
        expect(HiveService.instance.configBox.containsKey('oi526_probe'),
            isFalse);
      });

      test('T3b outside the wipe a MigratedKey write still reaches userBox',
          () async {
        await MigratedKey.write('oi526_probe', 7);
        expect(Hive.box(nameOf(HiveService.userBoxName)).get('oi526_probe'),
            7);
      });

      test('T5 a normal wipe leaves the flag down and the owner gone',
          () async {
        await seedAll();

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(HiveUserSession.isSessionWipeRunning, isFalse);
        expect(HiveUserSession.currentOwnerFullId, isNull);
        expect(HiveUserSession.currentOwnerListenable.value, isNull);
        for (final r in _roots) {
          expect(Hive.isBoxOpen(nameOf(r)), isFalse, reason: r);
        }
      });

      test('T4 a throw out of the loop still lowers the flag (finally)',
          () async {
        await seedAll();
        var n = 0;
        HiveUserSession.debugTeardownStepHookForTests = (root) async {
          if (++n == 3) throw StateError('boom at $root');
        };

        await expectLater(HiveUserSession.deleteAllFilesForCurrentUser(),
            throwsStateError);

        expect(HiveUserSession.isSessionWipeRunning, isFalse,
            reason: 'a stuck flag would hide the session from every reader');
        expect(HiveUserSession.currentOwnerFullId, isNull);
      });

      test('T6 a token-guarded provider rebuilt mid-wipe reads empty, no error',
          () async {
        await seedAll();
        final c = ProviderContainer(overrides: [
          authStateProvider.overrideWith((ref) => const Stream.empty()),
        ]);
        addTearDown(c.dispose);
        final errors = <Object>[];
        c.listen(waterIntakeProvider, (_, _) {},
            onError: (e, _) => errors.add(e));
        expect(c.read(authUserIdTokenProvider), kTestUserId);
        final failures = <String>[];
        probeEachStep(failures, (root) async {
          // healthBox is closed by the time coachBox's turn comes (roots run
          // user, workout, nutrition, health, coach, ...): the provider's own
          // root is gone while the owner would, in the old order, still be set.
          if (_roots.indexOf(root) < _roots.indexOf(HiveService.coachBoxName)) {
            return;
          }
          c.invalidate(waterIntakeProvider);
          await Future<void>.delayed(Duration.zero);
          Object? value;
          try {
            value = c.read(waterIntakeProvider);
          } catch (e) {
            errors.add(e);
          }
          expect(value, 0, reason: 'empty value at $root');
          expect(c.read(authUserIdTokenProvider), '<anon>',
              reason: 'the token flips as soon as the owner is gone');
        });

        await HiveUserSession.deleteAllFilesForCurrentUser();

        expect(ranAt, _roots, reason: 'the probe must run at every step');
        expect(failures, isEmpty);
        expect(errors, isEmpty);
      });
    });
  }

  group('kill switch', () {
    test('T7 switch set: the old order, no flag, owner still set', () async {
      await seedAll();
      await HiveService.instance.migrationBox
          .put(HiveUserSession.hardeningSwitchKey, true);
      final seen = <String?>[];
      final flags = <bool>[];
      HiveUserSession.debugTeardownStepHookForTests = (root) async {
        seen.add(HiveUserSession.currentOwnerFullId);
        flags.add(HiveUserSession.isSessionWipeRunning);
      };

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(seen, hasLength(_roots.length),
          reason: 'the hook must run at every step');
      expect(seen, everyElement(kTestUserId));
      expect(flags, everyElement(isFalse));
      expect(HiveUserSession.currentOwnerFullId, isNull,
          reason: 'cleared after the loop, as before');
    });

    test('T7b an unreadable migrationBox leaves the fix ON and reports nothing',
        () async {
      await seedAll();
      await Hive.box(HiveService.migrationBoxName).close();
      final seen = <String?>[];
      HiveUserSession.debugTeardownStepHookForTests = (root) async {
        seen.add(HiveUserSession.currentOwnerFullId);
      };

      await HiveUserSession.deleteAllFilesForCurrentUser();

      expect(seen, hasLength(_roots.length),
          reason: 'the hook must run at every step');
      expect(seen, everyElement(isNull));
      expect(reported, isEmpty,
          reason: 'the switch read must be silent (piece 1 T9\' pins it)');
    });
  });

  group('_closeAllLocked (account swap)', () {
    test('T8 one close that throws is reported once; the swap completes',
        () async {
      await seedAll();
      const failing = HiveService.workoutBoxName;
      HiveUserSession.debugCloseBoxForTests = (boxName) async {
        if (boxName == nameOf(failing)) throw StateError('close failed');
      };

      await HiveUserSession.openForUser(_userB);

      expect(reported.where((r) => r == _closeReason), hasLength(1));
      expect(HiveUserSession.currentOwnerFullId, _userB);
      for (final r in _roots) {
        expect(Hive.isBoxOpen(nameOf(r)), r == failing, reason: r);
      }
      // the box whose close threw is still open: close it so tearDown is clean
      await Hive.box(nameOf(failing)).close();
    });

    test('T8b a throw out of the close loop still clears the owner (finally)',
        () async {
      await seedAll();
      var n = 0;
      HiveUserSession.debugTeardownStepHookForTests = (root) async {
        if (++n == 2) throw StateError('boom at $root');
      };

      await expectLater(HiveUserSession.closeAll(), throwsStateError);

      expect(HiveUserSession.currentOwnerFullId, isNull,
          reason: 'owner left set over closed boxes = the S1 state');
      expect(HiveUserSession.currentOwnerListenable.value, isNull);
      expect(HiveUserSession.currentOwnerHash, isNull,
          reason: 'the finally clears the hash too');
    });
  });
}
