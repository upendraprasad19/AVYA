// First month, piece 1f (plan
// docs/plans/2026-12-29-first-month-1f-promotion.md): an earned promotion opens
// when the Home tab is in front, and only then.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/features/home/widgets/pending_promotion_gate.dart';
import 'package:icanbefitter/features/profile/screens/promotion_celebration_screen.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

late Directory _dir;
int _closed = 0;

String? _slot() => UserRepository.instance.getPendingPromotionRankCode();

Future<GoRouter> _app(WidgetTester tester, {required String at}) async {
  final router = GoRouter(
    initialLocation: at,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => Scaffold(
          body: shell,
          bottomNavigationBar: const Text('TAB BAR'),
        ),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/home',
              builder: (_, _) => PendingPromotionGate(
                  onClosed: () => _closed++,
                  child: const Scaffold(body: Text('HOME SCREEN'))),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
                path: '/train', builder: (_, _) => const Text('TRAIN ROOT')),
          ]),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await _settle(tester);
  return router;
}

/// Home's order of things: the one-time freeze notice is asked for in
/// initState, before the gate below it has looked for a stamp.
class _HomeLike extends StatefulWidget {
  const _HomeLike();
  @override
  State<_HomeLike> createState() => _HomeLikeState();
}

class _HomeLikeState extends State<_HomeLike> {
  String? said;

  void _check() {
    final notice = PendingPromotionGate.takeWhenClear(
        StreakProgressService.instance.takeFreezeNotice);
    if (notice != null) said = notice;
  }

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  Widget build(BuildContext context) => PendingPromotionGate(
        onClosed: () => setState(_check),
        child: Scaffold(body: Text('SAID: ${said ?? 'nothing'}')),
      );
}

/// The celebration holds a 30 s timer, so no pumpAndSettle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _go(WidgetTester tester, GoRouter router, String path) async {
  await tester.runAsync(() async {
    router.go(path);
    await tester.pump();
  });
  await _settle(tester);
}

Future<void> _resume(WidgetTester tester) async {
  await tester.runAsync(() async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });
  await _settle(tester);
}

Future<void> _stamp(WidgetTester tester, String code) => tester.runAsync(
    () => UserRepository.instance.setPendingPromotionRankCode(code));

/// The check, then the opening, which writes: both frames in real time.
Future<void> _stampAndOpen(WidgetTester tester, String code) async {
  await _stamp(tester, code);
  await tester.runAsync(() async {
    await tester.pump();
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await _settle(tester);
}

Future<void> _done(WidgetTester tester) =>
    tester.runAsync(() => tester.pumpWidget(const SizedBox()));

void main() {
  final earned = kRankLadder[1].code;

  setUp(() async {
    _closed = 0;
    _dir = await setUpHiveForTests();
  });
  tearDown(() async => tearDownHiveForTests(_dir));

  testWidgets('behind another tab: nothing opens and the stamp stays',
      (tester) async {
    final router = await _app(tester, at: '/home');
    await _go(tester, router, '/train');
    await _stamp(tester, earned);
    await _resume(tester);
    expect(find.byType(PromotionCelebrationScreen), findsNothing);
    expect(_slot(), earned);

    // Coming to Home opens it over the tab bar and uses the stamp up.
    await _go(tester, router, '/home');
    expect(find.byType(PromotionCelebrationScreen), findsOneWidget);
    expect(find.text('TAB BAR'), findsNothing);
    expect(_slot(), isNull);

    Navigator.of(tester.element(find.byType(PromotionCelebrationScreen))).pop();
    await _settle(tester);
    expect(find.text('HOME SCREEN'), findsOneWidget);
    await _go(tester, router, '/train');
    await _go(tester, router, '/home');
    expect(find.byType(PromotionCelebrationScreen), findsNothing);
    await _done(tester);
  });

  testWidgets('a line on screen is not drawn on the celebration, nor dropped',
      (tester) async {
    await _app(tester, at: '/home');
    ScaffoldMessenger.of(tester.element(find.text('HOME SCREEN'))).showSnackBar(
        const SnackBar(
            duration: Duration(seconds: 60), content: Text('Freeze used.')));
    await tester.pump(const Duration(milliseconds: 500));
    await _stamp(tester, earned);
    expect(PendingPromotionGate.celebrationDue, isTrue);
    await _resume(tester);
    expect(find.byType(PromotionCelebrationScreen), findsOneWidget);
    expect(find.text('Freeze used.'), findsNothing);
    expect(PendingPromotionGate.celebrationDue, isTrue);
    expect(_closed, 0);

    Navigator.of(tester.element(find.byType(PromotionCelebrationScreen))).pop();
    await _settle(tester);
    expect(find.text('Freeze used.'), findsOneWidget);
    expect(PendingPromotionGate.celebrationDue, isFalse);
    expect(_closed, 1);
    await _done(tester);
  });

  for (final onAppNavigator in [false, true]) {
    testWidgets(
        'under a ${onAppNavigator ? 'dialog' : 'sheet'}: the stamp stays',
        (tester) async {
      await _app(tester, at: '/home');
      final home = tester.element(find.text('HOME SCREEN'));
      if (onAppNavigator) {
        unawaited(showDialog<void>(
            context: home,
            builder: (_) => const AlertDialog(content: Text('OVER'))));
      } else {
        unawaited(showModalBottomSheet<void>(
            context: home, builder: (_) => const Text('OVER')));
      }
      await _settle(tester);
      await _stamp(tester, earned);
      await _resume(tester);
      expect(find.byType(PromotionCelebrationScreen), findsNothing);
      expect(_slot(), earned);

      // In real time: the gate's check may run as this closes, and it writes.
      await tester.runAsync(() async {
        Navigator.of(tester.element(find.text('OVER'))).pop();
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await _settle(tester);
      // A sheet of Home's own navigator closing is noticed at once.
      if (onAppNavigator) await _resume(tester);
      expect(find.byType(PromotionCelebrationScreen), findsOneWidget);
      await _done(tester);
    });
  }

  testWidgets('a stamp that lands while Home is in front opens it',
      (tester) async {
    await _app(tester, at: '/home');
    await tester.runAsync(() async {
      await UserRepository.instance.setPendingPromotionRankCode(earned);
      await tester.pump();
      await tester.pump();
      // The stamp is used and the screen not built yet: still due.
      expect(_slot(), isNull);
      expect(find.byType(PromotionCelebrationScreen), findsNothing);
      expect(PendingPromotionGate.celebrationDue, isTrue);
    });
    await _settle(tester);
    expect(find.byType(PromotionCelebrationScreen), findsOneWidget);
    await _done(tester);
  });

  testWidgets('first mount: the freeze notice waits for the celebration',
      (tester) async {
    await tester.runAsync(() async {
      await HiveService.instance.userBox.put('progress', <String, dynamic>{
        'streak_freeze_just_used': true,
        'streak_freeze_just_used_count': 1,
        'streak_freezes_available': 1,
      });
      await UserRepository.instance.setPendingPromotionRankCode(earned);
      await tester.pumpWidget(const MaterialApp(home: _HomeLike()));
      await tester.pump();
    });
    await _settle(tester);
    expect(find.byType(PromotionCelebrationScreen), findsOneWidget);
    final progress = HiveService.instance.userBox.get('progress') as Map;
    expect(progress['streak_freeze_just_used'], isTrue,
        reason: 'not taken while nobody could read it');

    await tester.runAsync(() async {
      Navigator.of(tester.element(find.byType(PromotionCelebrationScreen)))
          .pop();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _settle(tester);
    expect(find.textContaining('Streak Freeze'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('a celebration taken away by its navigator holds nothing back',
      (tester) async {
    await _app(tester, at: '/home');
    await _stampAndOpen(tester, earned);
    expect(PendingPromotionGate.celebrationDue, isTrue);
    await _done(tester);
    expect(PendingPromotionGate.celebrationDue, isFalse);
  });

  testWidgets('a rank earned while a celebration is open opens after it',
      (tester) async {
    await _app(tester, at: '/home');
    await _stampAndOpen(tester, earned);
    final next = kRankLadder[2].code;
    await _stamp(tester, next);
    await _settle(tester);
    expect(_slot(), next);
    await tester.runAsync(() async {
      Navigator.of(tester.element(find.byType(PromotionCelebrationScreen)))
          .pop();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    });
    await _settle(tester);
    expect(
        tester
            .widget<PromotionCelebrationScreen>(
                find.byType(PromotionCelebrationScreen))
            .newRankCode,
        next);
    expect(_slot(), isNull);
    await _done(tester);
  });

  testWidgets('Home gone before it could open: the stamp stays',
      (tester) async {
    await _app(tester, at: '/home');
    await tester.runAsync(() async {
      await UserRepository.instance.setPendingPromotionRankCode(earned);
      // This frame checks and plans the opening; the next one loses Home.
      await tester.pump();
      expect(_slot(), earned);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
    expect(_slot(), earned);
  });

  testWidgets('a dialog that comes up first: the stamp stays', (tester) async {
    await _app(tester, at: '/home');
    final home = tester.element(find.text('HOME SCREEN'));
    await tester.runAsync(() async {
      await UserRepository.instance.setPendingPromotionRankCode(earned);
      await tester.pump();
      unawaited(showDialog<void>(
          context: home,
          builder: (_) => const AlertDialog(content: Text('OVER'))));
      await tester.pump();
      await tester.pump();
    });
    await _settle(tester);
    expect(find.byType(PromotionCelebrationScreen), findsNothing);
    expect(_slot(), earned);
    await _done(tester);
  });

  testWidgets('the floor rank is cleared and nothing opens', (tester) async {
    final router = await _app(tester, at: '/train');
    await _stamp(tester, kRankLadder.first.code);
    await _go(tester, router, '/home');
    expect(find.byType(PromotionCelebrationScreen), findsNothing);
    expect(_slot(), isNull);
    await _done(tester);
  });
}
