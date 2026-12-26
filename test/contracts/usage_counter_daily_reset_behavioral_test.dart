// Diagnose a4d71c — the daily counter reset never reached a user's own box.
//
// Writer: `UsageCounterService.checkAndResetCounters` (stamp `last_daily_reset`).
// Readers: the same method, then `remaining` / `used` / `canUse` (the Log Food
// chip "N/10 USED", the usage gate).
//
// The real order on a phone: the boot call in `main.dart` runs with NO session,
// then the sign-in / resume rollover runs with a session. Before the fix the boot
// call stamped today into the shared `configBox`, the in-session call read that
// stamp through `MigratedKey`'s configBox fallback and skipped, and a user's
// counters added up across days (a free user locked at 10/10 with no log today).
//
// Each test drives that real order against real Hive boxes (no mocks of the
// service); `TZ=Asia/Kolkata` is not needed, the date is read from the same
// `istDateStr(DateTime.now())` the service uses.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart' show RestoreResult;
import 'package:icanbefitter/core/services/usage_counter_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/screens/restoring_screen.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

const _uid = 'facecafe-1111-2222-3333-444444444444';
const _aiKey = 'ai_text_log_count_today';
const _stamp = 'last_daily_reset';

void main() {
  late Directory tempDir;
  final svc = UsageCounterService.instance;
  final ai = AppConstants.featureAiTextLogPro;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('usage_counter_daily_reset_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(HiveService.exerciseBoxName);
    await Hive.openBox(HiveService.foodBoxName);
    await Hive.openBox(HiveService.syncBoxName);
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    HiveService.debugMarkInitializedForTests();
    GuardedBox.testBypassOwnership = true;
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.closeAll();
    await HiveService.instance.configBox.clear();
    await HiveUserSession.openForUser(_uid);
    await HiveService.instance.userBox.clear();
  });

  /// Cold start: boot call with no session, then the session opens and the
  /// rollover runs (restoring screen / resume).
  Future<void> coldStartThenSignIn() async {
    await HiveUserSession.closeAll();
    await svc.checkAndResetCounters(); // main.dart step 2, no session
    await HiveUserSession.openForUser(_uid);
    await svc.checkAndResetCounters(); // rollover, session open
  }

  test(
      'R1 a stale count with NO stamp in the user box resets after a cold '
      'start (the 10/10 bug)', () async {
    await HiveService.instance.userBox.put(_aiKey, 10);
    // The state of a device whose one-shot config migration already ran: the
    // stamp is nowhere in the user box.
    expect(HiveService.instance.userBox.containsKey(_stamp), isFalse);

    await coldStartThenSignIn();

    expect(svc.used(ai, false), 0);
    expect(svc.remaining(ai, false), AppConstants.freeAiTextLogsPerDay);
    expect(svc.canUse(ai, false), isTrue);
  });

  test('R2 the pre-session boot call writes nothing to the shared configBox',
      () async {
    await HiveUserSession.closeAll();
    await svc.checkAndResetCounters();
    final cfg = HiveService.instance.configBox;
    expect(cfg.containsKey(_stamp), isFalse,
        reason: 'a stamp in configBox belongs to no user and used to mask the '
            'in-session reset');
    expect(cfg.containsKey(_aiKey), isFalse);
  });

  test('R3 a stale stamp in configBox does not decide the user\'s reset',
      () async {
    await HiveService.instance.userBox.put(_aiKey, 7);
    await HiveService.instance.configBox
        .put(_stamp, istDateStr(DateTime.now()));

    await svc.checkAndResetCounters();

    expect(svc.used(ai, false), 0,
        reason: 'only the user\'s own stamp may skip the reset');
    expect(HiveService.instance.userBox.get(_stamp),
        istDateStr(DateTime.now()));
  });

  test('R4 same day, stamp already in the user box: the count is kept',
      () async {
    await HiveService.instance.userBox.put(_aiKey, 4);
    await HiveService.instance.userBox
        .put(_stamp, istDateStr(DateTime.now()));

    await coldStartThenSignIn();

    expect(svc.used(ai, false), 4,
        reason: 'a second launch the same day must not give the quota back');
  });

  test('R5 a stamp from an earlier day resets the count', () async {
    await HiveService.instance.userBox.put(_aiKey, 10);
    await HiveService.instance.userBox.put(_stamp, '2000-01-01');

    await coldStartThenSignIn();

    expect(svc.used(ai, false), 0);
  });

  test('R6 a counter increments after the reset and survives the next launch',
      () async {
    await HiveService.instance.userBox.put(_aiKey, 9);
    await coldStartThenSignIn();
    await svc.increment(ai, false);
    await coldStartThenSignIn(); // same day again

    expect(svc.used(ai, false), 1);
  });

  test(
      'R7 a reset that held the lock while the owner changed does nothing '
      '(B-pass F3)', () async {
    await HiveService.instance.userBox.put(_aiKey, 6);
    await HiveService.instance.userBox.put(_stamp, '2000-01-01');

    // The account signs out at the moment the call has the lock, exactly where
    // a call that queued behind another would find itself.
    UsageCounterService.debugAfterResetLockForTests =
        () => HiveUserSession.closeAll();
    addTearDown(() => UsageCounterService.debugAfterResetLockForTests = null);

    await svc.checkAndResetCounters();

    final cfg = HiveService.instance.configBox;
    expect(cfg.containsKey(_stamp), isFalse,
        reason: 'a reset with no owner must not stamp the shared box');
    expect(cfg.containsKey(_aiKey), isFalse,
        reason: 'nor write a counter into the shared box');
  });

  test('R8 the owner changing to ANOTHER account leaves that account alone',
      () async {
    const other = 'deadbeef-aaaa-bbbb-cccc-dddddddddddd';
    await HiveService.instance.userBox.put(_aiKey, 6);
    await HiveService.instance.userBox.put(_stamp, '2000-01-01');

    UsageCounterService.debugAfterResetLockForTests = () async {
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(other);
      await HiveService.instance.userBox.put(_aiKey, 5);
      await HiveService.instance.userBox.put(_stamp, '2000-01-01');
    };
    addTearDown(() => UsageCounterService.debugAfterResetLockForTests = null);

    await svc.checkAndResetCounters();

    expect(HiveService.instance.userBox.get(_aiKey), 5,
        reason: 'the call was made for the first account; the second keeps '
            'its own count until its own rollover');
  });

  test(
      'R9 the CONTINUE escape\'s heal resets the counters at once, restore or '
      'not (B-pass F1)', () async {
    await HiveService.instance.userBox.put(_aiKey, 10);
    await HiveService.instance.userBox.put(_stamp, '2000-01-01');

    // A restore that never succeeds: the reset must not wait for it.
    healAfterRestoreWhenSucceeded(Completer<RestoreResult>().future);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(svc.used(ai, false), 0);
  });

  test(
      'R10 (source pin, presence only) _onContinueAnyway still attaches that '
      'heal inside its session', () {
    final src = File('lib/features/auth/screens/restoring_screen.dart')
        .readAsStringSync()
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'//.*$'), ''))
        .join('\n');
    final start = src.indexOf('Future<void> _onContinueAnyway()');
    expect(start, greaterThan(-1));
    // Bound the search to this method: up to the next member declaration.
    final rest = src.substring(start + 40);
    final next = RegExp(r'\n  (@override|Widget |Future<[^\n]*> _\w+\(|void _\w+\()')
        .firstMatch(rest);
    final body = next == null ? rest : rest.substring(0, next.start);
    expect(
        RegExp(r'if \(ownershipOpen\) healAfterRestoreWhenSucceeded\(')
            .hasMatch(body),
        isTrue,
        reason: 'a comment is stripped and the search stays inside '
            '_onContinueAnyway');
  });

  test(
      'R11 a new account\'s first AI log stamps today, so the first dated '
      'resume does not hand the usage back (round-1 P2-b)', () async {
    // No counters, no stamp: a new user who has not had a rollover yet.
    expect(HiveService.instance.userBox.containsKey(_stamp), isFalse);
    await svc.increment(ai, false);
    expect(HiveService.instance.userBox.get(_stamp), istDateStr(DateTime.now()));

    await coldStartThenSignIn(); // the first resume / rollover, same day

    expect(svc.used(ai, false), 1,
        reason: 'one log made today must still count after the first rollover');
  });

  test('R12 a stale count with NO stamp is still cleared (the stamp-on-first-use '
      'rule must not mask the legacy state)', () async {
    await HiveService.instance.userBox.put(_aiKey, 3);
    await svc.increment(ai, false); // 3 -> 4, current > 0 so no stamp
    expect(HiveService.instance.userBox.containsKey(_stamp), isFalse);

    await coldStartThenSignIn();

    expect(svc.used(ai, false), 0);
  });
}
