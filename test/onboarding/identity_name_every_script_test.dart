// OI-758: the sign-up screen asks the one name rule (`signUpNameProblem`), so a name in Hindi letters goes through.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/onboarding/screens/identity_screen.dart';

void main() {
  const refused = 'Letters only \u2014 no digits or emoji.';

  Future<void> continueAs(WidgetTester tester, String name) async {
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: IdentityScreen())));
    await tester.enterText(find.byType(TextField).first, name);
    await tester.ensureVisible(find.textContaining('CONTINUE'));
    await tester.tap(find.textContaining('CONTINUE'));
    await tester.pump();
  }

  testWidgets('a name in Hindi letters is taken; the date of birth is asked next', (tester) async {
    await continueAs(tester, 'राम कुमार');
    expect(find.text(refused), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a digit is not', (tester) async {
    await continueAs(tester, 'Ram2');
    expect(find.text(refused), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });
}
