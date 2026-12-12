// OI-674 seat C (mutation review of PR 501): the WIRING of the streak settle.
//
// The behaviour of `StreakSettle` itself is pinned in
// test/contracts/streak_settle_behavioral_test.dart. This file pins what plugs
// it into the app, the places where a single deleted line leaves every other
// test green:
//   B  the two chip providers follow `freezeCacheTick` (and let go of it);
//   C  Home listens to `freezeCacheTick` and stops listening (source pin: a
//      widget test of the whole Home screen is too heavy);
//   D  app resume asks, a user change forgets (behavioural, through the real
//      hooks `HiveService.onAppResumed` and `SingletonLifecycleRegistry`);
//   E  `DayRolloverObserver` ticks every 15 minutes through the visibility
//      check, stops on dispose (behavioural, fake clock);
//   R03 / W  two guards no test can reach (source pins, body by brace match).
//
// Source pins strip comments first, assert the needle EXISTS before any index
// comparison, and cut a method body by brace matching (never a character window).
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/singleton_lifecycle_registry.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';

import '../helpers/hive_test_setup.dart';
import '../sync/sync_domain_skip_harness.dart';

// ── source helpers ──────────────────────────────────────────────────────────

/// The source with `//` and `/* */` comments blanked out (string literals kept
/// intact, so a `//` inside a URL string is not a comment).
String stripComments(String src) {
  final out = StringBuffer();
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    final next = i + 1 < src.length ? src[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
    } else if (c == '/' && next == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i += 2;
    } else if (c == "'" || c == '"') {
      out.write(c);
      i++;
      while (i < src.length && src[i] != c) {
        if (src[i] == r'\' && i + 1 < src.length) {
          out.write(src[i]);
          i++;
        }
        out.write(src[i]);
        i++;
      }
      if (i < src.length) out.write(src[i]);
      i++;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// The text between the braces of the member whose header matches [header]
/// (the header regex must end right before the opening brace's `)` / `{`).
/// Brace matching skips string literals. Null when the header is absent.
String? bodyOf(String stripped, RegExp header) {
  final m = header.firstMatch(stripped);
  if (m == null) return null;
  final open = stripped.indexOf('{', m.end);
  if (open < 0) return null;
  var depth = 0;
  var i = open;
  while (i < stripped.length) {
    final c = stripped[i];
    if (c == "'" || c == '"') {
      i++;
      while (i < stripped.length && stripped[i] != c) {
        if (stripped[i] == r'\') i++;
        i++;
      }
    } else if (c == '{') {
      depth++;
    } else if (c == '}') {
      depth--;
      if (depth == 0) return stripped.substring(open + 1, i);
    }
    i++;
  }
  return null;
}

String _read(String path) => stripComments(File(path).readAsStringSync());

class _FakeTimer implements Timer {
  _FakeTimer(this.wait, this.fire);
  final Duration wait;
  final void Function() fire;
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  bool get isActive => !cancelled;
  @override
  int get tick => 0;
}

typedef _CaptureCallback = void Function(WidgetRef ref);

class _RefCaptureWidget extends ConsumerStatefulWidget {
  const _RefCaptureWidget({required this.onCapture});
  final _CaptureCallback onCapture;

  @override
  ConsumerState<_RefCaptureWidget> createState() => _RefCaptureWidgetState();
}

class _RefCaptureWidgetState extends ConsumerState<_RefCaptureWidget> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onCapture(ref);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  final h = SyncHarness();
  final settle = StreakSettle.instance;
  final sent = <Map<String, dynamic>>[];
  final timers = <_FakeTimer>[];
  var clockMs = 0;

  Future<void> sched(String date, String status) => HiveService.instance
      .workoutBox
      .put('schedule_$date', {'type': 'PUSH', 'status': status});

  Future<void> founderWeek() async {
    await sched('2026-12-07', 'completed');
    await sched('2026-12-08', 'completed');
    await sched('2026-12-09', 'completed');
    await sched('2026-12-10', 'pending');
    await sched('2026-12-11', 'pending');
  }

  Future<void> progress({required int stock}) =>
      HiveService.instance.userBox.put('progress', {
        'streak_freezes_available': stock,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': '2026-12-07',
        'streak_freezes_first_pro_grant_done': false,
        'streak_progress_version': 3,
      });

  Future<void> common() async {
    SyncService.pausedForSimulation = false;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    setTestClockTo(DateTime(2026, 12, 11, 10));
    clockMs = DateTime(2026, 12, 11, 10).millisecondsSinceEpoch;
    final cfg = HiveService.instance.configBox;
    await cfg.put('isPro', true);
    await cfg.put('expiresAt', '2027-09-01T00:00:00Z');
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'onboarding_completed_at': '2026-11-01T10:00:00',
    });
    sent.clear();
    timers.clear();
    settle.resetForTests();
    settle.nowMs = () => clockMs;
    settle.rpcForTests = (params) async {
      sent.add(Map<String, dynamic>.from(params));
      throw StateError('no answer');
    };
    settle.timerForTests = (wait, fire) {
      final t = _FakeTimer(wait, fire);
      timers.add(t);
      return t;
    };
    settle.planPushForTests = () async {};
    settle.visibleForTests = () => true;
  }

  Future<void> cleanup() async {
    await settle.idle;
    settle.resetForTests();
    resetTestClock();
    SyncService.pausedForSimulation = false;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
  }

  group('B the chip providers follow freezeCacheTick (H01 H02 H04)', () {
    setUp(() async {
      await h.setUp();
      await common();
    });
    tearDown(() async {
      await cleanup();
      await h.tearDown();
    });

    test('B1 the freeze chip provider rebuilds on the tick and not without it (H02)', () async {
      await progress(stock: 0);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(streakFreezeProvider), 0);

      await progress(stock: 2); // the cache changes underneath, no tick
      expect(container.read(streakFreezeProvider), 0,
          reason: 'control: a Notifier reads Hive once per build');

      StreakProgressService.instance.freezeCacheTick.value++;
      expect(container.read(streakFreezeProvider), 2,
          reason: 'the server answer landed: the chip follows');
    });

    test('B2 the streak count provider rebuilds on the tick and not without it (H01)', () async {
      await founderWeek();
      await progress(stock: 0);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(streakProvider), 0);

      await progress(stock: 1); // the cached stock now covers 12-10
      expect(container.read(streakProvider), 0,
          reason: 'control: no rebuild without the tick');

      StreakProgressService.instance.freezeCacheTick.value++;
      expect(container.read(streakProvider), 3);
    });

    test('B3 disposing the container removes the tick listener; a later tick does not throw (H04)', () async {
      final tick = StreakProgressService.instance.freezeCacheTick;
      // ignore: invalid_use_of_protected_member
      expect(tick.hasListeners, isFalse, reason: 'nothing else listens in this file');
      final container = ProviderContainer();
      container.read(streakFreezeProvider);
      // ignore: invalid_use_of_protected_member
      expect(tick.hasListeners, isTrue, reason: 'the bridge listens while the container lives');
      container.dispose();
      // ignore: invalid_use_of_protected_member
      expect(tick.hasListeners, isFalse, reason: 'and lets go when it is disposed');
      tick.value++;
    });
  });

  group('C Home listens to freezeCacheTick (HS01 HS02)', () {
    final src = _read('lib/features/home/screens/home_screen.dart');

    test('C1 initState adds the listener, dispose removes the SAME callback', () {
      expect(src, contains('_checkStreakFreezeUsed'), reason: 'needle exists');
      final init = bodyOf(src, RegExp(r'void\s+initState\(\)\s*'));
      final dispose = bodyOf(src, RegExp(r'void\s+dispose\(\)\s*'));
      expect(init, isNotNull);
      expect(dispose, isNotNull);
      final add = RegExp(
          r'StreakProgressService\.instance\s*\.freezeCacheTick\s*\.addListener\(\s*_checkStreakFreezeUsed\s*\)');
      final remove = RegExp(
          r'StreakProgressService\.instance\s*\.freezeCacheTick\s*\.removeListener\(\s*_checkStreakFreezeUsed\s*\)');
      expect(add.hasMatch(init!), isTrue,
          reason: 'initState must add _checkStreakFreezeUsed as a freezeCacheTick listener');
      expect(remove.hasMatch(dispose!), isTrue,
          reason: 'dispose must remove the same callback');
      expect(add.hasMatch(dispose), isFalse);
      expect(remove.hasMatch(init), isFalse);
    });

    test('C2 the callback is a no-argument method of the State that reads the notice', () {
      final body = bodyOf(src, RegExp(r'void\s+_checkStreakFreezeUsed\(\)\s*'));
      expect(body, isNotNull, reason: 'a void() method, usable as a ValueNotifier listener');
      expect(body, contains('takeFreezeNotice'));
    });
  });

  group('D resume asks, a user change forgets (SY01 SY02)', () {
    setUp(() async {
      await h.setUp();
      await common();
    });
    tearDown(() async {
      await cleanup();
      await h.tearDown();
    });

    test('D1 the resume hook the SyncService registers requests a settle (SY01)', () async {
      await founderWeek();
      await progress(stock: 1);
      expect(SyncService.instance, isNotNull); // constructs it: the hook is installed
      final hook = HiveService.instance.onAppResumed;
      expect(hook, isNotNull, reason: 'SyncService installs _onAppResumed');
      hook!();
      await settle.idle;
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(1), reason: 'the resume trigger asked once');
    });

    test('D2 the user-change hook the SyncService registers resets the settle (SY02)', () async {
      await founderWeek();
      await progress(stock: 1);
      expect(SyncService.instance, isNotNull);
      settle.request('reckon');
      await settle.idle;
      await Future<void>.delayed(Duration.zero);
      expect(timers, hasLength(1), reason: 'the failed call armed a retry');
      expect(timers.single.cancelled, isFalse);
      SingletonLifecycleRegistry.notifyUserChanged();
      expect(timers.single.cancelled, isTrue,
          reason: 'a user change cancels the previous user\'s retry');
    });

    test('D3 source: both hooks name the call inside the right method body', () {
      final src = _read('lib/core/services/sync_service.dart');
      expect(src, contains('StreakSettle.instance.request'), reason: 'needle exists');
      final resumed = bodyOf(src, RegExp(r'void\s+_onAppResumed\(\)\s*'));
      final changed = bodyOf(src, RegExp(r'void\s+_onUserChanged\(\)\s*'));
      expect(resumed, isNotNull);
      expect(changed, isNotNull);
      expect(resumed, contains("StreakSettle.instance.request('resume')"));
      expect(changed, contains('StreakSettle.instance.resetForUser()'));
      expect(changed, isNot(contains("request('resume')")));
    });
  });

  group('E the rollover observer ticks the settle (D01-D04)', () {
    testWidgets('E1 a tick every 15 minutes, through the visibility check; none after dispose',
        (tester) async {
      // Hive only (no stub server): a server's keep-alive timer would be a
      // pending fake timer at the end of the test.
      late Directory dir;
      await tester.runAsync(() async {
        dir = await setUpHiveForTests();
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        await common();
        await founderWeek();
        await progress(stock: 1);
      });

      var visibleAsked = 0;
      settle.visibleForTests = () {
        visibleAsked++;
        return false; // hidden: tick() must stop here
      };

      WidgetRef? captured;
      await tester.pumpWidget(ProviderScope(
        child: _RefCaptureWidget(onCapture: (r) => captured = r),
      ));
      await tester.pump();
      expect(captured, isNotNull);

      final observer = DayRolloverObserver.instance;
      observer.dispose(); // a clean slate (the singleton outlives a test)
      observer.init(captured!);

      await tester.pump(const Duration(minutes: 14, seconds: 59));
      expect(visibleAsked, 0, reason: 'not yet');
      await tester.pump(const Duration(seconds: 1));
      expect(visibleAsked, 1, reason: 'the first tick, after 15 minutes (D01)');
      expect(sent, isEmpty,
          reason: 'hidden app: the tick asks nothing; request(tick) directly would send a call (D02)');
      await tester.pump(const Duration(minutes: 15));
      expect(visibleAsked, 2, reason: 'and again 15 minutes later');

      // A second init while attached adds no second timer.
      observer.init(captured!);
      await tester.pump(const Duration(minutes: 15));
      expect(visibleAsked, 3, reason: 'one timer, not two');

      observer.dispose();
      await tester.pump(const Duration(minutes: 45));
      expect(visibleAsked, 3, reason: 'dispose cancels the tick (D03)');
      expect(sent, isEmpty);

      // `init` started an unawaited configBox write in the fake zone: let its
      // continuations run (real I/O, then the fake microtasks) before the
      // box is closed.
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(seconds: 1));
      }

      // Visible again: the very same tick now reaches the server.
      settle.visibleForTests = () => true;
      await tester.runAsync(() async {
        settle.tick();
        await settle.idle;
      });
      expect(sent, hasLength(1), reason: 'control: the fixture does make a hidden-only difference');

      await tester.runAsync(cleanup);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      // The close runs in the test's own (fake) zone, driven by real waits and
      // pumps, because the box's pending write from `init` lives there.
      var closed = false;
      final closing = tearDownHiveForTests(dir).whenComplete(() => closed = true);
      for (var i = 0; i < 300 && !closed; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(closed, isTrue, reason: 'the Hive teardown finished');
      await closing;
    });
  });

  group('guards no test can reach (R03, W01)', () {
    test('R03 the freeze push retry returns in server mode before it fetches or pushes', () {
      final src = _read('lib/core/services/sync/sync_restore_completeness.dart');
      expect(src, contains('_retrySyncFreezesOnceAfterConflict'), reason: 'needle exists');
      final body = bodyOf(src, RegExp(r'Future<void>\s+_retrySyncFreezesOnceAfterConflict\(\{[^}]*\}\)\s*async\s*'));
      expect(body, isNotNull);
      final guard = body!.indexOf('if (StreakSettle.serverMode) return;');
      expect(guard, greaterThanOrEqualTo(0), reason: 'the guard exists in the body');
      for (final later in ['.rpc(', '.from(', 'update_streak_progress']) {
        final at = body.indexOf(later);
        expect(at == -1 || at > guard, isTrue,
            reason: 'the guard comes before the first "$later" (or there is none)');
      }
    });

    test('W01 settleCandidates caps through capCandidates, not an inline take', () {
      final src = _read('lib/features/train/repositories/workout_repository.dart');
      expect(src, contains('capCandidates'), reason: 'needle exists');
      final body = bodyOf(src, RegExp(r'List<SettleCandidate>\s+settleCandidates\(\)\s*'));
      expect(body, isNotNull);
      expect(body, contains('capCandidates(dates)'));
    });

    test('R04 every writer of the merged cloud progress asks again when a freeze key was replaced', () {
      // Presence only (the rule itself: W10 of streak_settle_wire_test.dart).
      // A third caller of mergeCloudProgress owes the same call.
      final sites = <String, int>{};
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final src = stripComments(f.readAsStringSync());
        final merges = 'UserRepository.mergeCloudProgress('.allMatches(src).length;
        if (merges == 0) continue;
        final path = f.path.replaceAll('\\', '/');
        sites[path] = merges;
        expect('requestIfRestoreReplaced('.allMatches(src).length, merges,
            reason: '$path: one ask per merge site');
        final put = src.indexOf(RegExp(r"put\('progress',\s*\w+\.merged\)"));
        expect(put, isNonNegative, reason: path);
        expect(src.indexOf('requestIfRestoreReplaced('), greaterThan(put),
            reason: '$path: asked before the cache holds the row');
      }
      expect(sites, {
        'lib/core/services/sync/sync_profile.dart': 1,
        'lib/core/services/auth_session_bootstrapper.dart': 1,
      });
    });

    test('the pins themselves: stripComments keeps strings, bodyOf cuts by braces', () {
      const sample = "void f() { var s = '// not a comment {'; if (x) { y(); } } // tail\nvoid g() { z(); }";
      final stripped = stripComments(sample);
      expect(stripped, contains("'// not a comment {'"));
      expect(stripped, isNot(contains('tail')));
      expect(bodyOf(stripped, RegExp(r'void\s+f\(\)\s*')), contains('y();'));
      expect(bodyOf(stripped, RegExp(r'void\s+f\(\)\s*')), isNot(contains('z();')));
      expect(bodyOf(stripped, RegExp(r'void\s+nope\(\)\s*')), isNull);
    });
  });
}
