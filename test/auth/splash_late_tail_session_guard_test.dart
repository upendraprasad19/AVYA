// OI-563 (diagnose in docs/diagnoses/): the splash's late init tail must not
// open the Hive session of a user the splash parked on /sign-in (or /reset).
// After a start slower than the 12 s ceiling the splash navigates away and
// unmounts while `_runDeferredInit` keeps running (OI-542); with a saved
// sign-in the tail's steps open the session, so a later address-bar navigation
// to a gated address skips the /restoring gate and, on an empty store, reads
// "not onboarded" and lands on /onboarding.
//
// The REAL splash runs in a private GoRouter (the real redirect), the start is
// a held seam, and the REAL migrator and advance are the session openers (the
// harness fakes only log). The owner is observed through
// `HiveUserSession.currentOwnerFullId`.
//
// Real-file I/O of `openForUser` completes in the real zone but its
// continuation lands in the fake zone, so every wait here is `drain`: a loop of
// a real delay plus a pump that THROWS at its deadline (never a silent give-up).
//
// Run: flutter test test/auth/splash_late_tail_session_guard_test.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';

import '../helpers/splash_boot_harness.dart';

const _skipLine = '[Splash] late tail skipped session steps';
const _sixSteps = <String>[
  'seedIfNeeded',
  'pushSnapshot',
  'checkAndSync',
  'evaluateEntitlementAtBoot',
  'refreshFromSupabase',
  'advance:isPro',
];
const _sessionSteps = <String>[
  'pushSnapshot',
  'checkAndSync',
  'evaluateEntitlementAtBoot',
  'refreshFromSupabase',
  'advance:isPro',
];

bool _ownerOpen() => HiveUserSession.currentOwnerFullId != null;

/// Lets real Hive I/O that a regression started finish (real delay plus a
/// fake-zone pump), so a "no session opened" assertion is read AFTER an opener
/// could have completed: `currentOwnerFullId` is set only after the real box
/// opens (hive_user_session.dart:321), and two tail steps open the session
/// WITHOUT a log witness (the resync migrator and rank evaluation). Without
/// this a step hoisted out of the guard still reads "owner == null" at the
/// instant the skip line is seen (OI-563 B-pass).
Future<void> settleRealIo(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
}

/// [settleRealIo], then the DETERMINISTIC witness (B-pass seat C: the wall-time
/// wait alone has a 2.5x margin on one machine). `ensureOpenedForCurrentSession`
/// resolves the uid through `debugCurrentUidResolverForTests` synchronously on
/// entry (hive_user_session.dart:217), before any I/O, so a count of zero means
/// no opener, silent or not, even STARTED; this holds at any wait length.
Future<void> settleNoOpen(WidgetTester tester, _Ctx c) async {
  await settleRealIo(tester);
  expect(c.h.uidResolverCalls, 0,
      reason: 'no session opener was even started for the parked user');
}

/// Waits (real delay + pump, so the fake-zone continuations of real I/O run)
/// until [until] holds; THROWS at the deadline.
Future<void> drain(
  WidgetTester tester,
  bool Function() until, {
  Duration deadline = const Duration(seconds: 30),
  String what = 'condition',
}) async {
  final end = DateTime.now().add(deadline);
  while (!until()) {
    if (DateTime.now().isAfter(end)) {
      throw StateError('drain deadline passed waiting for $what');
    }
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

class _Ctx {
  _Ctx(this.h, this.printed, this.calls, this.router, this.hold);
  final SplashBootHarness h;

  /// The held Supabase start (the seam is set BEFORE the splash mounts: its
  /// `initState` calls `initialize()` at once).
  final Completer<void> hold;
  final List<String> printed;
  final List<String> calls;
  final GoRouter router;

  bool get skipSeen => printed.contains(_skipLine);

  /// The `splash_late_tail_skipped` events (`opType:message`), openSession:false only.
  List<String> get skipEvents => h.telemetry
      .where((e) => e.startsWith('splash_late_tail_skipped:'))
      .toList();

  /// Elapse the splash's 3 s minimum and 12 s ceiling so no timer is pending.
  Future<void> elapseSplashTimers(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 13));
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  Future<void> run(
    WidgetTester tester,
    Future<void> Function(_Ctx c) body, {
    bool openSession = true,
    bool holdStart = true,
    String initialLocation = '/splash',
    Future<void> Function(SplashBootHarness h)? beforeSplash,
    Future<void> Function()? afterSetUp,
  }) async {
    final h = SplashBootHarness();
    final printed = <String>[];
    final origPrint = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) {
      if (m != null) printed.add(m);
    };
    await tester.runAsync(() => h.setUp(openSession: openSession));
    try {
      if (afterSetUp != null) await tester.runAsync(afterSetUp);
      if (beforeSplash != null) await beforeSplash(h);
      final hold = Completer<void>();
      if (holdStart) SupabaseService.initializerForTest = () => hold.future;
      final calls = <String>[];
      final router =
          buildSplashTestRouter(initialLocation: initialLocation, calls: calls);
      await tester.pumpWidget(
        ProviderScope(
          overrides: h.overrides,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      final c = _Ctx(h, printed, calls, router, hold);
      try {
        await body(c);
      } catch (e) {
        // ignore: avoid_print
        print('DIAG log=${h.log.lines} owner=${HiveUserSession.currentOwnerFullId} '
            'loc=${locationOf(router)} printed=${printed.where((l) => l.contains('Splash') || l.contains('Hive') || l.contains('rror')).toList()}');
        rethrow;
      } finally {
        // Settle BEFORE the harness tearDown closes the boxes, also after a
        // failed body: real openers still in flight need fake-zone pumps to
        // finish, and `closeAll` waits on their lock (a red case would hang).
        await c.elapseSplashTimers(tester);
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump();
        }
      }
    } finally {
      debugPrint = origPrint;
      var closed = false;
      unawaited(HiveUserSession.closeAll().then((_) => closed = true));
      await drain(tester, () => closed, what: "closeAll after the openers settle");
      await tester.runAsync(h.tearDown);
    }
  }

  Future<void> gated(WidgetTester tester, _Ctx c, String target) async {
    c.router.go(target);
    await tester.pump();
    await tester.pump();
  }

  /// The parked-user flow shared by A and A-next: a start held past the 12 s
  /// ceiling parks the signed-out user on /sign-in, then the start is released
  /// with a saved sign-in and no owner open.
  Future<void> parkedFlow(WidgetTester tester, _Ctx c) async {
    await tester.pump(const Duration(seconds: 13));
    await tester.pump(const Duration(seconds: 1));
    expect(locationOf(c.router), '/sign-in');
    expect(_ownerOpen(), isFalse);

    await tester.runAsync(c.h.signIn);
    c.hold.complete();
    await drain(tester, () => c.skipSeen || _ownerOpen(),
        what: 'the skip decision or an opened owner');
    await settleNoOpen(tester, c);

    expect(c.skipSeen, isTrue,
        reason: 'the tail decided to skip its session steps');
    expect(c.skipEvents,
        ['splash_late_tail_skipped:routedToGate=false mounted=false'],
        reason: 'the skip leaves one release-visible trace');
    expect(_ownerOpen(), isFalse,
        reason: 'nothing opened the Hive session for the parked user');
    expect(c.h.log.lines, ['seedIfNeeded'],
        reason: 'the session-free seed still ran; no session step did');

    await gated(tester, c, '/home');
    expect(c.calls, contains('/home'));
    expect(c.calls, isNot(contains('/onboarding')),
        reason: 'the empty store must not be read as "not onboarded"');
    expect(locationOf(c.router), '/restoring');
  }

  testWidgets(
      'A. a start held past 12 s, released with a saved sign-in and no owner: '
      'the tail opens no session, and a later navigation to /home ends at '
      '/restoring', (tester) async {
    await run(tester, (c) => parkedFlow(tester, c), openSession: false);
  });

  testWidgets(
      'A-next. the same with /splash?next=%2Fadmin while signed out: the '
      'destination is /sign-in, so a `next` parameter alone must not make the '
      'user count as being on the gate (B-pass mutant R2)', (tester) async {
    await run(tester, (c) => parkedFlow(tester, c),
        openSession: false, initialLocation: '/splash?next=%2Fadmin');
  });

  testWidgets(
      'A-seed. a recovery user who is ALREADY signed in, the SEED held past '
      '12 s: the splash routes to /reset and unmounts, so the tail that resumes '
      'when the seed answers opens no session (B-pass mutants P1, R3b: the '
      'decision must be made after the last wait that can outlive the splash)',
      (tester) async {
    await run(
      tester,
      (c) async {
        await tester.pump(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        expect(locationOf(c.router), '/reset');
        expect(c.h.log.lines, isEmpty, reason: 'the seed is held');

        c.h.seed.seedGate!.complete();
        await drain(tester, () => c.skipSeen || _ownerOpen(),
            what: 'the skip decision or an opened owner');
        await settleNoOpen(tester, c);

        expect(c.skipSeen, isTrue);
        expect(c.skipEvents,
            ['splash_late_tail_skipped:routedToGate=false mounted=false']);
        expect(_ownerOpen(), isFalse);
        expect(c.h.log.lines, ['seedIfNeeded']);
      },
      openSession: false,
      holdStart: false,
      afterSetUp: () async => AppRouter.isPasswordRecovery = true,
      beforeSplash: (h) async {
        h.seed.seedGate = Completer<void>();
        await tester.runAsync(h.signIn);
      },
    );
  });

  testWidgets(
      'B. start inside the ceiling, splash still mounted: all six steps run '
      'and the session opens (mirror: the guard must not skip a mounted splash)',
      (tester) async {
    await run(tester, (c) async {
      await tester.runAsync(c.h.signIn);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Scaffold), findsOneWidget, reason: "the splash is mounted");
      c.hold.complete();
      await tester.pump();
      expect(c.h.log.lines.take(5), _sixSteps.take(5),
          reason: "the tail decided to run while the splash is mounted");
      expect(c.skipSeen, isFalse);
      expect(c.skipEvents, isEmpty);
      // Unmount the splash BEFORE waiting on the real openers (a mounted splash
      // plus a real-I/O wait in this zone does not pump).
      await tester.pump(const Duration(seconds: 13));
      await tester.pump(const Duration(seconds: 1));
      await drain(tester, () => c.h.log.lines.contains("advance:isPro"),
          what: "the last tail step");
      expect(c.h.log.lines, _sixSteps);
      expect(_ownerOpen(), isTrue);
    }, openSession: false);
  });

  testWidgets(
      'C. fast signed-in start, SEED held past 12 s: the splash routes to '
      '/restoring and unmounts, the tail still runs once the seed answers '
      '(mirror: the guard must not skip a user on the gate path)',
      (tester) async {
    await run(
      tester,
      (c) async {
        await tester.pump(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        expect(locationOf(c.router), '/restoring');
        expect(c.h.log.lines, isEmpty, reason: 'the seed is held');

        c.h.seed.seedGate!.complete();
        await drain(tester, () => c.h.log.lines.contains('advance:isPro'),
            what: 'the last tail step');
        expect(c.h.log.lines, _sixSteps);
        expect(_ownerOpen(), isTrue);
        expect(c.skipSeen, isFalse);
        expect(c.skipEvents, isEmpty);
      },
      openSession: false,
      holdStart: false,
      beforeSplash: (h) async {
        h.seed.seedGate = Completer<void>();
        await tester.runAsync(h.signIn);
      },
    );
  });

  testWidgets(
      'C-admin. the same with /splash?next=%2Fadmin: the destination '
      '/restoring?next=%2Fadmin still counts as the gate', (tester) async {
    await run(
      tester,
      (c) async {
        await tester.pump(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        expect(locationOf(c.router), '/restoring?next=%2Fadmin');
        c.h.seed.seedGate!.complete();
        await drain(tester, () => c.h.log.lines.contains('advance:isPro'),
            what: 'the last tail step');
        expect(c.h.log.lines, _sixSteps);
        expect(c.skipSeen, isFalse);
        expect(c.skipEvents, isEmpty);
      },
      openSession: false,
      holdStart: false,
      initialLocation: '/splash?next=%2Fadmin',
      beforeSplash: (h) async {
        h.seed.seedGate = Completer<void>();
        await tester.runAsync(h.signIn);
      },
    );
  });

  testWidgets(
      'C-reset. a password-recovery splash routes to /reset (not the gate): '
      'the late tail opens no session', (tester) async {
    await run(
      tester,
      (c) async {
        await tester.pump(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        expect(locationOf(c.router), '/reset');
        await tester.runAsync(c.h.signIn);
        c.hold.complete();
        await drain(tester, () => c.skipSeen || _ownerOpen(),
            what: 'the skip decision or an opened owner');
        await settleNoOpen(tester, c);
        expect(c.skipSeen, isTrue);
        expect(c.skipEvents, ['splash_late_tail_skipped:routedToGate=false mounted=false']);
        expect(_ownerOpen(), isFalse);
        expect(c.h.log.lines, ['seedIfNeeded'],
            reason: 'only the session-free seed ran, no session step');
      },
      openSession: false,
      afterSetUp: () async => AppRouter.isPasswordRecovery = true,
    );
  });

  testWidgets(
      'C2. unmounted, routed to /sign-in, but the owner is ALREADY open: the '
      'tail runs (mirror: the guard only skips when no owner is open)',
      (tester) async {
    await run(tester, (c) async {
      await tester.pump(const Duration(seconds: 13));
      await tester.pump(const Duration(seconds: 1));
      expect(locationOf(c.router), '/sign-in');
      await tester.runAsync(c.h.signIn);
      c.hold.complete();
      await drain(tester, () => c.h.log.lines.contains('advance:isPro'),
          what: 'the last tail step');
      expect(c.h.log.lines, _sixSteps);
      expect(c.skipSeen, isFalse);
      expect(c.h.sync.reloadAnnounced, isFalse,
          reason: 'on /sign-in no reload follows (scale phase 4a-2)');
    });
  });

  testWidgets(
      'C3. the splash unmounted by another navigation before any '
      '_navigateNext: the late tail opens no session', (tester) async {
    await run(tester, (c) async {
      await tester.pump(const Duration(seconds: 1));
      c.router.go('/sign-in');
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SplashScreen), findsNothing,
          reason: "unmounted by the other navigation, not by _navigateNext");
      await tester.pump(const Duration(seconds: 13));
      await tester.pump(const Duration(seconds: 1));
      expect(locationOf(c.router), '/sign-in');

      await tester.runAsync(c.h.signIn);
      c.hold.complete();
      await drain(tester, () => c.skipSeen || _ownerOpen(),
          what: 'the skip decision or an opened owner');
      await settleNoOpen(tester, c);
      expect(c.skipSeen, isTrue);
      expect(c.skipEvents, ['splash_late_tail_skipped:routedToGate=null mounted=false']);
      expect(_ownerOpen(), isFalse);
      for (final s in _sessionSteps) {
        expect(c.h.log.lines, isNot(contains(s)), reason: 'no session step: $s');
      }
    }, openSession: false);
  });

  testWidgets(
      'D. kill switch disable_late_tail_session_guard engaged: the OI-542 '
      'behaviour verbatim: the late tail opens the session and the later '
      'navigation lands on /onboarding (A is not vacuous)', (tester) async {
    await run(
      tester,
      (c) async {
        await tester.pump(const Duration(seconds: 13));
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(c.h.signIn);
        c.hold.complete();
        await drain(tester, _ownerOpen, what: 'an opened owner');
        expect(c.skipSeen, isFalse);
        expect(c.skipEvents, isEmpty);

        await gated(tester, c, '/home');
        expect(locationOf(c.router), '/onboarding',
            reason: 'with the owner open the empty store reads "not onboarded"');
      },
      openSession: false,
      afterSetUp: () => HiveService.instance.configBox
          .put('disable_late_tail_session_guard', true),
    );
  });
}
