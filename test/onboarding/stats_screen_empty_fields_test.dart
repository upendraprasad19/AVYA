// number-field 3a-1 (2026-12-14, plan docs/plans/number-field-3a.md v5):
// onboarding Stats starts with EMPTY weight and height (the old '75.0' /
// '175' seeds had to be backspaced), the target suggestion is a HINT that
// follows the typed weight under the label `TARGET · SUGGESTED`, CONTINUE
// range-checks weight 30..300 kg and height 100..250 cm (Edit Profile's
// ranges), and Next walks weight -> target -> height -> body fat.
// Writer: StatsScreen (`_onCalibrate` / BACK) -> route extras.
// Reader: the Details / Goal routes' `state.extra`.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/features/onboarding/screens/stats_screen.dart';

void main() {
  Map<String, dynamic>? detailsExtra;
  Map<String, dynamic>? goalExtra;

  Widget build(String goal, Map<String, dynamic>? initial) {
    detailsExtra = null;
    goalExtra = null;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => StatsScreen(goal: goal, initial: initial),
      ),
      GoRoute(
        path: '/onboarding/details',
        builder: (_, state) {
          detailsExtra =
              Map<String, dynamic>.from((state.extra as Map?) ?? const {});
          return const Scaffold(body: Text('DETAILS'));
        },
      ),
      GoRoute(
        path: '/onboarding/goal',
        builder: (_, state) {
          goalExtra =
              Map<String, dynamic>.from((state.extra as Map?) ?? const {});
          return const Scaffold(body: Text('GOAL'));
        },
      ),
    ]);
    return MaterialApp.router(routerConfig: router);
  }

  Finder field(int i) => find.byType(TextField).at(i);
  TextField tf(WidgetTester t, int i) => t.widget<TextField>(field(i));

  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.textContaining(text);
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, int i, String text) async {
    await tester.enterText(field(i), text);
    await tester.pump();
  }

  testWidgets('a fresh Stats has no 75.0 / 175: weight, target, height empty',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('lose_fat', null));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      expect(tf(tester, i).controller?.text, '', reason: 'field $i');
      expect(tf(tester, i).decoration?.hintText, '—', reason: 'field $i');
    }
    expect(find.text('75.0'), findsNothing);
    expect(find.text('175'), findsNothing);
    expect(find.text('TARGET'), findsOneWidget,
        reason: 'no weight -> no suggestion -> the plain label');
  });

  testWidgets(
      'the suggestion follows the typed weight (320 dp, text scale 1.3): '
      'one-line label, no overflow, equal tile heights', (tester) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(build('lose_fat', null));
    await type(tester, 0, '82');
    expect(tf(tester, 1).decoration?.hintText, '77.0');
    expect(find.text('TARGET · SUGGESTED'), findsOneWidget);
    await type(tester, 0, '90.5');
    expect(tf(tester, 1).decoration?.hintText, '85.5');
    expect(tester.takeException(), isNull, reason: 'no overflow at 320 dp');
    double tileHeight(String label) => tester
        .getSize(find
            .ancestor(of: find.text(label), matching: find.byType(Container))
            .first)
        .height;
    expect(tileHeight('TARGET · SUGGESTED'), tileHeight('WEIGHT'));
    // Typing a target removes the suggestion; clearing the weight too.
    await type(tester, 1, '80');
    expect(find.text('TARGET'), findsOneWidget);
    await type(tester, 1, '');
    await type(tester, 0, '');
    expect(tf(tester, 1).decoration?.hintText, '—');
    expect(find.text('TARGET'), findsOneWidget);
  });

  testWidgets('weight "7" at CONTINUE: the weight range snackbar',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('lose_fat', null));
    await type(tester, 0, '7');
    await type(tester, 2, '175');
    await tapText(tester, 'CONTINUE');
    expect(find.text('Enter a weight between 30 and 300 kg'), findsOneWidget);
    expect(detailsExtra, isNull);
  });

  testWidgets('height "17" at CONTINUE: the height range snackbar',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('lose_fat', null));
    await type(tester, 0, '75');
    await type(tester, 2, '17');
    await tapText(tester, 'CONTINUE');
    expect(find.text('Enter a height between 100 and 250 cm'), findsOneWidget);
    expect(detailsExtra, isNull);
  });

  testWidgets('the edges continue: weight 30 / 300 and height 100 / 250',
      (tester) async {
    tallScreen(tester);
    for (final (w, h) in const [('30', '100'), ('300', '250')]) {
      // recomp has no goal rule: its suggestion (clamped into 40..250) is
      // committed, so only the weight and height ranges are under test.
      await tester.pumpWidget(build('recomp', null));
      await type(tester, 0, w);
      await type(tester, 2, h);
      await tapText(tester, 'CONTINUE');
      expect(detailsExtra?['weight_kg'], double.parse(w), reason: w);
      expect(detailsExtra?['height_cm'], double.parse(h), reason: h);
    }
  });

  testWidgets('Next walks weight -> target -> height -> body fat',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('lose_fat', null));
    await tester.tap(field(0));
    await tester.pump();
    bool focused(int i) => tf(tester, i).focusNode?.hasFocus ?? false;
    expect(focused(0), isTrue);
    for (var i = 1; i < 4; i++) {
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(focused(i), isTrue, reason: 'Next lands on field $i');
    }
    expect(tf(tester, 3).textInputAction, TextInputAction.done);
  });

  testWidgets('an empty target commits the shown suggestion; BACK never does',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('lose_fat', null));
    await type(tester, 0, '75');
    await type(tester, 2, '178');
    await tapText(tester, 'BACK');
    expect(goalExtra?['target_weight_kg'], isNull,
        reason: 'BACK writes the user\'s target only, never the ghost');
    expect(goalExtra?['weight_kg'], 75.0);
    expect(goalExtra?['height_cm'], 178.0, reason: 'B-pass 520 F4');

    await tester.pumpWidget(build('lose_fat', null));
    await type(tester, 0, '75');
    await type(tester, 2, '178');
    await tapText(tester, 'CONTINUE');
    expect(detailsExtra?['target_weight_kg'], 70.0);
    expect(detailsExtra?['seeded_for_goal'], 'lose_fat');

    // Details -> BACK: the committed suggestion is the user's target now.
    await tester.pumpWidget(build('lose_fat', {...?detailsExtra}));
    await tester.pump();
    expect(tf(tester, 1).controller?.text, '70.0');
    expect(find.text('TARGET'), findsOneWidget);
  });

  testWidgets('recomp (no rule): an empty target continues with weight - 2',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('recomp', null));
    await type(tester, 0, '75');
    await type(tester, 2, '178');
    await tapText(tester, 'CONTINUE');
    expect(detailsExtra?['target_weight_kg'], 73.0);
  });

  testWidgets('extras from BACK show as the user\'s own values',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('build_muscle', {
      'weight_kg': 72.5,
      'height_cm': 181.0,
      'target_weight_kg': 76.0,
      'seeded_for_goal': 'build_muscle',
      'body_fat_pct': 18.0,
    }));
    await tester.pump();
    expect(tf(tester, 0).controller?.text, '72.5');
    expect(tf(tester, 1).controller?.text, '76.0');
    expect(tf(tester, 2).controller?.text, '181');
    expect(tf(tester, 3).controller?.text, '18');
  });

  testWidgets('a target kept for another goal is dropped (empty, suggested)',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('build_muscle', {
      'weight_kg': 75.0,
      'height_cm': 178.0,
      'target_weight_kg': 70.0,
      'seeded_for_goal': 'lose_fat',
    }));
    await tester.pump();
    expect(tf(tester, 1).controller?.text, '');
    expect(tf(tester, 1).decoration?.hintText, '78.0');
  });

  // B-pass 520 F1: just outside each edge is refused (the edges themselves
  // continue, above).
  testWidgets('just outside the edges: weight 29.9 / 300.5, height 99 / 251',
      (tester) async {
    tallScreen(tester);
    for (final (w, h, msg) in const [
      ('29.9', '175', 'Enter a weight between 30 and 300 kg'),
      ('300.5', '175', 'Enter a weight between 30 and 300 kg'),
      ('75', '99', 'Enter a height between 100 and 250 cm'),
      ('75', '251', 'Enter a height between 100 and 250 cm'),
    ]) {
      await tester.pumpWidget(build('recomp', null));
      await type(tester, 0, w);
      await type(tester, 2, h);
      await tapText(tester, 'CONTINUE');
      expect(find.text(msg), findsOneWidget, reason: '$w / $h');
      expect(detailsExtra, isNull, reason: '$w / $h');
      // Let the snackbar go before the next case.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle(const Duration(seconds: 5));
    }
  });

  // B-pass 520 F2: Build at 250 kg seeds 250 (the clamp), which is not above
  // the weight: no suggestion, and CONTINUE commits nothing.
  testWidgets('build_muscle at 250 kg: no suggestion, nothing committed',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('build_muscle', null));
    await type(tester, 0, '250');
    expect(tf(tester, 1).decoration?.hintText, '—');
    expect(find.text('TARGET'), findsOneWidget);
    await type(tester, 2, '180');
    await tapText(tester, 'CONTINUE');
    expect(detailsExtra, isNull);
  });

  // B-pass 520 F3: a target from before seeded_for_goal existed is kept.
  testWidgets('a legacy target with no seeded_for_goal shows as typed text',
      (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('build_muscle', {
      'weight_kg': 75.0,
      'height_cm': 178.0,
      'target_weight_kg': 80.0,
    }));
    await tester.pump();
    expect(tf(tester, 1).controller?.text, '80.0');
  });

  // B-pass 520 F6: a half-typed weight outside 30..300 shows no suggestion
  // (it showed `SUGGESTED 40.0` while "7" was typed toward 72).
  testWidgets('a half-typed weight "7" shows no suggestion', (tester) async {
    tallScreen(tester);
    await tester.pumpWidget(build('build_muscle', null));
    await type(tester, 0, '7');
    expect(tf(tester, 1).decoration?.hintText, '—');
    expect(find.text('TARGET'), findsOneWidget);
    await type(tester, 0, '72');
    expect(find.text('TARGET · SUGGESTED'), findsOneWidget);
  });

  // Diagnose 3e7b1d: a typed target outside 40..250 (or unreadable) is
  // refused with a message, never moved into the range silently.
  testWidgets('a typed target outside 40..250 is refused, the edges continue',
      (tester) async {
    tallScreen(tester);
    for (final t in const ['0', '39.9', '250.5', '.']) {
      await tester.pumpWidget(build('recomp', null));
      await type(tester, 0, '75');
      await type(tester, 1, t);
      await type(tester, 2, '178');
      await tapText(tester, 'CONTINUE');
      expect(find.text('Enter a target between 40 and 250 kg'),
          findsOneWidget, reason: t);
      expect(detailsExtra, isNull, reason: t);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle(const Duration(seconds: 5));
    }
    for (final (w, t) in const [('75', '40'), ('200', '250')]) {
      await tester.pumpWidget(build('recomp', null));
      await type(tester, 0, w);
      await type(tester, 1, t);
      await type(tester, 2, '178');
      await tapText(tester, 'CONTINUE');
      expect(detailsExtra?['target_weight_kg'], double.parse(t), reason: t);
    }
  });
}
