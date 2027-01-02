import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/widgets/auth_header.dart';

void main() {
  group('AuthHeader', () {
    testWidgets('renders eyebrow + title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AuthHeader(eyebrow: 'RECRUIT REGISTRY', title: 'Sign in'),
          ),
        ),
      );
      expect(find.text('RECRUIT REGISTRY'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('back button when onBack provided', (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuthHeader(
              eyebrow: 'RECRUIT REGISTRY',
              title: 'Sign in',
              onBack: () => pressed = true,
            ),
          ),
        ),
      );
      final backBtn = find.byKey(const ValueKey('auth-header-back'));
      expect(backBtn, findsOneWidget);
      await tester.tap(backBtn);
      expect(pressed, true);
    });

    testWidgets('no back button when onBack null', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AuthHeader(eyebrow: 'RECRUIT REGISTRY', title: 'Sign in'),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('auth-header-back')), findsNothing);
    });

    testWidgets('renders mini AVYA seal', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AuthHeader(eyebrow: 'RECRUIT REGISTRY', title: 'Sign in'),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('auth-header-seal')), findsOneWidget);
    });
  });

  group('AuthBrandMark', () {
    Future<void> show(WidgetTester t, Widget mark) => t.pumpWidget(
        MaterialApp(home: Scaffold(body: SizedBox(width: 320, child: mark))));
    const arrow = ValueKey('auth-header-back');
    double dim(WidgetTester t) => t
        .widget<Opacity>(find.ancestor(
            of: find.byIcon(Icons.arrow_back), matching: find.byType(Opacity)))
        .opacity;

    testWidgets('the crest, the words and the title stand on one middle line',
        (t) async {
      await show(t, AuthBrandMark(title: 'Sign in', onBack: () {}));
      for (final f in [
        find.byType(Image),
        find.text('RECRUIT REGISTRY'),
        find.text('Sign in'),
      ]) {
        expect(t.getCenter(f).dx, closeTo(160, 0.6));
      }
    });

    testWidgets('the arrow goes back; while something runs it is dim, does '
        'nothing and keeps its place', (t) async {
      var back = 0;
      await show(t, AuthBrandMark(title: 'Sign in', onBack: () => back++));
      final at = t.getRect(find.byKey(arrow));
      final title = t.getRect(find.text('Sign in'));
      expect(dim(t), 1);
      await t.tap(find.byKey(arrow));
      expect(back, 1);

      await show(t, const AuthBrandMark(title: 'Sign in'));
      expect(dim(t), lessThan(0.5));
      await t.tap(find.byKey(arrow), warnIfMissed: false);
      expect(back, 1);
      expect(t.getRect(find.byKey(arrow)), at);
      expect(t.getRect(find.text('Sign in')), title);
    });

    testWidgets('without an arrow the crest stands at the top', (t) async {
      await show(t, const AuthBrandMark(title: 'CONFIRM ACCOUNT', hasBack: false));
      expect(find.byKey(arrow), findsNothing);
      expect(t.getTopLeft(find.byType(AuthBrandMark)).dy, 0);
      expect(t.getRect(find.byType(Image)).top, closeTo(12, 0.1));
    });
  });
}
