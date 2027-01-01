// A tap lands on the thing it asks for (founder, 2026-12-31).
// closes-diagnose: b6e2d4
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/router/tab_navigator_keys.dart';
import 'package:icanbefitter/shared/widgets/landing_anchor.dart';

/// Stands for the profile form: it registers itself as the real one does, and
/// its body fat spot is far below the screen.
class _Form extends StatefulWidget {
  const _Form();
  static int made = 0;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final _typed = TextEditingController();

  @override
  void initState() {
    super.initState();
    _Form.made++;
    openProfileForms
        .add((context: context, worthKeeping: () => _typed.text.isNotEmpty));
  }

  @override
  void dispose() {
    openProfileForms.removeWhere((f) => f.context == context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            TextField(key: const Key('typed'), controller: _typed),
            const SizedBox(height: 2000),
            const LandingAnchor(
                spot: Spot.bodyFat,
                child: SizedBox(height: 60, child: Text('BODY FAT'))),
            const SizedBox(height: 400),
          ]),
        ),
      );
}

class _Shell extends StatelessWidget {
  const _Shell(this.shell);
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context) => Scaffold(body: shell);
}

GoRouter _router() {
  StatefulShellBranch branch(int i, String path, [List<RouteBase>? under]) =>
      StatefulShellBranch(navigatorKey: appTabNavigatorKeys[i], routes: [
        GoRoute(
          path: path,
          builder: (_, __) => Scaffold(body: Text('TAB $path')),
          routes: under ?? const [],
        ),
      ]);
  return GoRouter(initialLocation: '/home', routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, __, shell) => _Shell(shell),
      branches: [
        branch(0, '/home'),
        branch(1, '/train'),
        branch(2, '/nutrition'),
        branch(3, '/ai-coach'),
        branch(4, '/profile',
            [GoRoute(path: 'edit', builder: (_, __) => const _Form())]),
      ],
    ),
  ]);
}

void main() {
  setUp(() {
    _Form.made = 0;
    openProfileForms.clear();
    LandingRequest.instance.ask(null);
    LandingRequest.now = DateTime.now;
  });

  Future<GoRouter> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = _router();
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  void landed(WidgetTester tester) {
    expect(find.text('BODY FAT'), findsOneWidget);
    final r = tester.getRect(find.text('BODY FAT'));
    expect(r.top >= 0 && r.bottom <= 800, isTrue, reason: 'not on screen: $r');
  }

  testWidgets('a fresh form opens scrolled to the spot; with no spot it stays '
      'at the top', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    landed(tester);

    router.pop();
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('BODY FAT')).top, greaterThan(800));
  });

  for (final from in ['/profile', '/home']) {
    testWidgets('a form left open (pushed from $from) is shown again: one form, '
        'what was typed is kept', (tester) async {
      final router = await boot(tester);
      router.go(from);
      await tester.pumpAndSettle();
      unawaited(openEditProfile(router));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('typed')), 'kept');
      final tab = from == '/home' ? '/nutrition' : '/home';
      router.go(tab);
      await tester.pumpAndSettle();

      unawaited(openEditProfile(router, Spot.bodyFat));
      await tester.pumpAndSettle();
      expect(_Form.made, 1);
      expect(openProfileForms, hasLength(1));
      expect(find.text('kept', skipOffstage: false), findsOneWidget);
      landed(tester);
    });
  }

  testWidgets('from the Profile page the form has an address of its own, from '
      'another tab it is pushed', (tester) async {
    final router = await boot(tester);
    String path() => router.routerDelegate.currentConfiguration.uri.path;
    router.go('/profile');
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    expect(path(), '/profile/edit');

    router.go('/home');
    await tester.pumpAndSettle();
    router.go('/profile');
    await tester.pumpAndSettle();
    openProfileForms.clear();
    router.go('/home');
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    expect(path(), '/home');
  });

  testWidgets('the tint comes after the screen has stopped, and goes',
      (tester) async {
    final router = await boot(tester);
    double strength() => (tester
            .widget<CustomPaint>(find.descendant(
                of: find.byType(LandingAnchor),
                matching: find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.foregroundPainter is LandingTintPainter)))
            .foregroundPainter! as LandingTintPainter)
        .strength;
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(strength(), 0, reason: 'still scrolling');
    // 100 ms frames: the scroll ends after 300 ms, the tint is full 0.3 s later.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(strength(), 1);
    await tester.pumpAndSettle();
    expect(strength(), 0);
  });

  testWidgets('a tap while on the form scrolls again', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('typed'), skipOffstage: false),
        warnIfMissed: false);
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(_Form.made, 1);
    landed(tester);
    // The keyboard is down: it would cover the spot and pull the form back.
    expect(
        tester
            .widget<EditableText>(
                find.byType(EditableText, skipOffstage: false))
            .focusNode
            .hasFocus,
        isFalse);
  });

  testWidgets('a sheet above the form is left as it is', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('typed')), 'kept');
    unawaited(showModalBottomSheet<void>(
        context: openProfileForms.single.context,
        builder: (_) => const Text('SHEET')));
    await tester.pumpAndSettle();
    router.go('/nutrition');
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(find.text('SHEET'), findsOneWidget);
    expect(_Form.made, 1);
  });

  testWidgets('an untouched form left on another tab is not brought back',
      (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    router.go('/profile');
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(_Form.made, 2);
    landed(tester);
  });

  testWidgets('an untouched form under a sheet on another tab is not brought '
      'back', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    unawaited(showModalBottomSheet<void>(
        context: openProfileForms.single.context,
        builder: (_) => const Text('SHEET')));
    await tester.pumpAndSettle();
    router.go('/nutrition');
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(_Form.made, 2);
    landed(tester);
  });

  testWidgets('of two forms the older one with something typed is shown, and '
      'it alone takes the request', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('typed')), 'kept');
    router.go('/nutrition');
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/profile/edit'));
    await tester.pumpAndSettle();
    expect(openProfileForms, hasLength(2));
    router.go('/train');
    await tester.pumpAndSettle();

    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(find.text('kept'), findsOneWidget);
    landed(tester);
  });

  testWidgets('of two forms the newer one with something typed takes the '
      'request, not the older one', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    router.go('/nutrition');
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/profile/edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('typed')), 'newer');
    router.go('/train');
    await tester.pumpAndSettle();

    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(find.text('newer'), findsOneWidget);
    landed(tester);
  });

  testWidgets('an untouched form under another page is not on screen',
      (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    unawaited(Navigator.of(openProfileForms.single.context).push(
        MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('ABOVE')))));
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(_Form.made, 2);
    landed(tester);
  });

  testWidgets('a form on its way out is not come back to', (tester) async {
    final router = await boot(tester);
    router.go('/profile');
    await tester.pumpAndSettle();
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('typed')), 'leaving');
    router.pop();
    await tester.pump();
    unawaited(openEditProfile(router, Spot.bodyFat));
    await tester.pumpAndSettle();
    expect(find.text('leaving'), findsNothing);
    landed(tester);
  });

  testWidgets('two calls in one frame make one form', (tester) async {
    final router = await boot(tester);
    unawaited(openEditProfile(router));
    unawaited(openEditProfile(router));
    await tester.pumpAndSettle();
    expect(_Form.made, 1);
  });

  test('a request is taken once and forgotten after its time', () {
    var now = DateTime.utc(2030);
    LandingRequest.now = () => now;
    LandingRequest.instance.ask(Spot.pace);
    expect(LandingRequest.instance.take(Spot.bodyFat), isFalse);
    expect(LandingRequest.instance.take(Spot.pace), isTrue);
    expect(LandingRequest.instance.take(Spot.pace), isFalse);
    LandingRequest.instance.ask(Spot.pace);
    now = now.add(LandingRequest.keepFor);
    expect(LandingRequest.instance.take(Spot.pace), isFalse);
  });

  test('the form has one way in: nothing else names its path', () {
    final own = [
      'lib/core/router/landing.dart',
      'lib/core/router/app_router.dart',
    ];
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll('\\', '/');
      if (own.contains(path)) continue;
      final code = f
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      if (RegExp(r'''['"]/(profile/edit|edit-profile)\b|['"]editProfile['"]''')
          .hasMatch(code)) {
        found.add(path);
      }
    }
    expect(found, isEmpty);
  });

  // Presence only: which spot each way in asks for.
  test('each tap asks for its own spot', () {
    const asks = {
      'lib/features/home/widgets/body_fat_prompt_slot.dart': 'Spot.bodyFat',
      'lib/features/profile/widgets/profile_completeness_card.dart':
          'openEditProfile(GoRouter.of(context), field.key)',
      'lib/features/home/widgets/profile_nudge_card.dart':
          'openEditProfile(GoRouter.of(context), field.key)',
      'lib/features/home/widgets/completeness_nudge.dart':
          'openEditProfile(GoRouter.of(context), missing.key)',
      'lib/features/profile/screens/profile/pace_detail_sheet.dart':
          'openEditProfile(router, Spot.pace)',
      'lib/features/profile/screens/profile/body_stats.dart': 'Spot.height',
      'lib/features/profile/screens/progress_review_screen.dart':
          'inputs.gapSpot',
      'lib/features/nutrition/widgets/diet_supplements_section.dart':
          'Spot.dateOfBirth',
      'lib/features/profile/services/tape_estimate_offer.dart':
          'spot: Spot.bodyFat',
      'lib/features/profile/widgets/proposal_cards.dart':
          'notSavedSpot: Spot.sessionLength',
      'lib/features/profile/screens/profile/profile_content.dart':
          'openReports(GoRouter.of(context), Spot.aiReport)',
      'lib/features/ai_coach/widgets/coach_deep_analysis_card.dart':
          'openReports(GoRouter.of(context), Spot.aiReport)',
      'lib/features/home/screens/home_screen.dart':
          'openReports(GoRouter.of(context), Spot.weightTrend)',
      'lib/features/profile/screens/week_recap_screen.dart':
          'openReports(GoRouter.of(context))',
      'lib/features/home/widgets/home_weight_trend_card.dart':
          'onLogWeight: () => showWeightLogSheet(context)',
      'lib/features/profile/screens/profile/journey_timeline.dart':
          'showWeightLogSheet(context)',
    };
    for (final e in asks.entries) {
      final code = File(e.key).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
      expect(code, contains(e.value), reason: e.key);
    }
  });
}
