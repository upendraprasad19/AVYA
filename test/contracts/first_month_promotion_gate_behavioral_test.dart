// First month, piece 1f (plan
// docs/plans/2026-12-29-first-month-1f-promotion.md): an earned promotion opens
// when the Home tab is in front, and only then.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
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
    // The push was made in the real zone, so its end is heard there.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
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

  testWidgets('the floor rank is cleared and nothing opens', (tester) async {
    final router = await _app(tester, at: '/train');
    await _stamp(tester, kRankLadder.first.code);
    await _go(tester, router, '/home');
    expect(find.byType(PromotionCelebrationScreen), findsNothing);
    expect(_slot(), isNull);
    await _done(tester);
  });
}
