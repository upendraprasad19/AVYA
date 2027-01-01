// push-lands: a tapped push opens the place it names, the weight sheet, or the
// coach with its words (docs/plans/push-lands.md, diagnose d4b7e9).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/router/push_tap.dart';
import 'package:icanbefitter/core/router/tab_navigator_keys.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/pending_promotion_gate.dart';
import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';
import 'package:icanbefitter/features/profile/screens/promotion_celebration_screen.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/widgets/landing_anchor.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  late Directory dir;
  late GoRouter router;
  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));
  setUp(() {
    PushTap.instance.take();
    PushTap.typing = 0;
    PushTap.now = DateTime.now;
    LandingRequest.instance.ask(null);
  });

  String here() => router.routerDelegate.currentConfiguration.uri.path;

  Future<void> open(WidgetTester tester, String start,
      {FreeAiState ai = FreeAiState.open}) async {
    GoRoute at(String path, [List<RouteBase> below = const []]) => GoRoute(
        path: path,
        builder: (_, s) => Scaffold(body: Text(s.matchedLocation)),
        routes: below);
    var i = 0;
    StatefulShellBranch tab(RouteBase r) => StatefulShellBranch(
        navigatorKey: appTabNavigatorKeys[i++], routes: [r]);
    router = GoRouter(initialLocation: start, routes: [
      at('/over'),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => PushTapOpener(shell: shell, child: shell),
        branches: [
          tab(at('/home')),
          tab(at('/train')),
          tab(at('/nutrition')),
          tab(at('/ai-coach')),
          tab(GoRoute(
            path: '/profile',
            builder: (_, _) => const Scaffold(
              body: SingleChildScrollView(
                child: Column(children: [
                  SizedBox(height: 3000),
                  LandingAnchor(
                      spot: Spot.subscription, child: Text('MY PLAN')),
                  SizedBox(height: 900),
                ]),
              ),
            ),
            routes: [at('reports')],
          )),
        ],
      ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        freeAiStateProvider.overrideWithValue(ai),
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Map<String, dynamic> data,
      {String? id = 'n1', String? text = 'words'}) async {
    PushTap.instance.tapped(data, id: id, text: text);
    await tester.pumpAndSettle();
  }

  const weighIn = {'screen': '/home', 'spot': 'log_weight'};
  Finder sheet() => find.byType(WeightLogSheet);

  testWidgets('the Monday weigh-in opens the weight sheet over Home, once',
      (tester) async {
    for (final from in ['/profile', '/home']) {
      await open(tester, from);
      await tap(tester, weighIn);
      expect(here(), '/home');
      expect(sheet(), findsOneWidget, reason: from);
      // A second one while it is open adds none.
      await tap(tester, weighIn);
      expect(sheet(), findsOneWidget, reason: from);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a tap that starts the app opens it too', (tester) async {
    PushTap.instance.tapped(weighIn);
    await open(tester, '/home');
    expect(sheet(), findsOneWidget);
  });

  testWidgets('no weight sheet over an open dialog, nor with a form open',
      (tester) async {
    await open(tester, '/home');
    unawaited(showDialog<void>(
        context: tester.element(find.text('/home')),
        builder: (_) => const Text('sure?')));
    await tester.pumpAndSettle();
    await tap(tester, weighIn);
    expect(sheet(), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await open(tester, '/home');
    PushTap.typing = 1;
    await tap(tester, weighIn);
    expect(sheet(), findsNothing);
    PushTap.typing = 0;
  });

  testWidgets('a plan that ends lands on the subscription', (tester) async {
    await open(tester, '/home');
    await tap(tester, {'screen': '/profile', 'spot': 'subscription'});
    expect(here(), '/profile');
    expect(find.text('MY PLAN').hitTestable(), findsOneWidget);
  });

  testWidgets('the Sunday brief asks for the report; an unknown place or one of another screen for nothing',
      (tester) async {
    await open(tester, '/home');
    await tap(tester, {'screen': '/profile/reports', 'spot': 'ai_report'});
    expect(here(), '/profile/reports');
    expect(LandingRequest.instance.take(Spot.aiReport), isTrue);
    for (final spot in ['nowhere', 'ai_report', 7]) {
      await tap(tester, {'screen': '/profile', 'spot': spot});
      expect(here(), '/profile');
      expect(LandingRequest.instance.take('$spot'), isFalse);
    }
  });

  group('a push for the coach', () {
    List<String> said(WidgetTester tester) => [
          for (final m in ProviderScope.containerOf(
                  tester.element(find.byType(PushTapOpener)))
              .read(chatHistoryProvider))
            m.text
        ];
    const mine = {'screen': '/ai_coach', 'chat_for': kTestUserId};

    setUp(() => HiveService.instance.coachBox.clear());

    testWidgets('shows its words in a chat that was already drawn',
        (tester) async {
      await tester.runAsync(() async {
        await open(tester, '/home');
        expect(said(tester), isNot(contains('words')));
        await tap(tester, mine);
        expect(here(), '/ai-coach');
        expect(said(tester), contains('words'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
    });

    testWidgets('opens the coach without them when they are for somebody else, or there are none',
        (tester) async {
      await tester.runAsync(() async {
        await open(tester, '/home');
        for (final (data, id, text) in [
          ({'screen': '/ai_coach', 'chat_for': 'other'}, 'n1', 'words'),
          ({'screen': '/ai_coach'}, 'n1', 'words'),
          (mine, null, 'words'),
          (mine, 'n1', ' '),
        ]) {
          router.go('/home');
          await tester.pumpAndSettle();
          await tap(tester, data, id: id, text: text);
          expect(here(), '/ai-coach');
          expect(HiveService.instance.coachBox.keys, isEmpty);
        }
      });
    });

    group('a promotion', () {
      const promoted = {...mine, 'rank': 'SD1'};
      final celebration = find.byType(PromotionCelebrationScreen);
      setUp(() => HiveService.instance.userBox.clear());

      Future<void> frames(WidgetTester tester) async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      testWidgets('is celebrated first; closing that shows the coach',
          (tester) async {
        await tester.runAsync(() async {
          await open(tester, '/home');
          PushTap.instance.tapped(promoted, id: 'n1', text: 'words');
          await frames(tester);
          expect(celebration, findsOneWidget);
          await tester.tap(find.text('Tap anywhere to dismiss'));
          await frames(tester);
          expect(celebration, findsNothing);
          expect(here(), '/ai-coach');
          expect(said(tester), contains('words'));
          // Once per rank: a second tap goes straight to the coach.
          PushTap.instance.tapped(promoted, id: 'n1', text: 'words');
          await frames(tester);
          expect(celebration, findsNothing);
          // The phone's own rank check comes later with the same rank.
          await UserRepository.instance.setPendingPromotionRankCode('SD1');
          expect(PendingPromotionGate.celebrationDue, isFalse);
          await UserRepository.instance.setPendingPromotionRankCode('LS');
          expect(PendingPromotionGate.celebrationDue, isTrue);
        });
      });

      testWidgets('of somebody else, of the first rung or unknown is not',
          (tester) async {
        await tester.runAsync(() async {
          await open(tester, '/home');
          for (final (i, data) in [
            {...promoted, 'chat_for': 'other'},
            {'screen': '/ai_coach', 'rank': 'SD1'},
            {...promoted, 'rank': 'SD2'},
            {...promoted, 'rank': 'XX'},
            {...promoted, 'rank': 3},
          ].indexed) {
            PushTap.instance.tapped(data, id: 'n$i', text: 'words $i');
            await frames(tester);
            expect(celebration, findsNothing, reason: '$data');
            expect(here(), '/ai-coach');
            expect(said(tester).contains('words $i'), i > 1, reason: '$data');
          }
        });
      });

      testWidgets('below one that was celebrated is not celebrated any more',
          (tester) async {
        await tester.runAsync(() async {
          await UserRepository.instance.setCelebratedRankCode('LS');
          await open(tester, '/home');
          PushTap.instance.tapped(promoted, id: 'n1', text: 'words');
          await frames(tester);
          expect(celebration, findsNothing);
          expect(UserRepository.instance.getCelebratedRankCode(), 'LS');
          PushTap.instance
              .tapped({...promoted, 'rank': 'PO'}, id: 'n2', text: 'words');
          await frames(tester);
          expect(celebration, findsOneWidget);
        });
      });

      testWidgets('is celebrated without an id or words too', (tester) async {
        await tester.runAsync(() async {
          await open(tester, '/home');
          PushTap.instance.tapped(promoted);
          await frames(tester);
          expect(celebration, findsOneWidget);
          expect(HiveService.instance.coachBox.keys, isEmpty);
        });
      });

      testWidgets('stays when the tap takes a page over the tabs away',
          (tester) async {
        await tester.runAsync(() async {
          await open(tester, '/home');
          unawaited(router.push('/over'));
          await frames(tester);
          expect(find.text('/over'), findsOneWidget);
          PushTap.instance.tapped(promoted, id: 'n1', text: 'words');
          await frames(tester);
          expect(find.text('/over', skipOffstage: false), findsNothing);
          expect(celebration, findsOneWidget);
        });
      });

      testWidgets('is celebrated over Home when the free AI has ended',
          (tester) async {
        await tester.runAsync(() async {
          await open(tester, '/train', ai: FreeAiState.ended);
          PushTap.instance.tapped(promoted, id: 'n1', text: 'words');
          await frames(tester);
          expect(celebration, findsOneWidget);
          expect(here(), '/home');
          expect(HiveService.instance.coachBox.keys, isEmpty);
        });
      });
    });

    testWidgets('the free AI has ended: Home, and nothing is put in the chat',
        (tester) async {
      await tester.runAsync(() async {
        await open(tester, '/train', ai: FreeAiState.ended);
        await tap(tester, mine);
        expect(here(), '/home');
        expect(HiveService.instance.coachBox.keys, isEmpty);
      });
    });
  });
}
