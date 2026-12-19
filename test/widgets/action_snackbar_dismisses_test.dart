// OI-676: an action SnackBar must obey its duration.
//
// Flutter 3.41.4 `SnackBar` sets `persist = persist ?? action != null`
// (snack_bar.dart:303) and a persistent bar ignores `duration`
// (scaffold.dart:622). This pins both halves against the pinned SDK:
//   1. the SDK default still bites (an action bar without `persist: false`
//      stays up past its duration), so the guard is not protecting nothing;
//   2. a bar built as the app builds it (action + `persist: false`) goes away
//      after its duration.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(WidgetTester tester, SnackBar bar) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => ScaffoldMessenger.of(context).showSnackBar(bar),
          child: const Text('show'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('show'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text('Meal deleted'), findsOneWidget);
}

void main() {
  testWidgets('SDK default: an action bar with no persist: false stays past '
      'its duration (the defect)', (tester) async {
    await _show(
      tester,
      SnackBar(
        content: const Text('Meal deleted'),
        duration: const Duration(seconds: 10),
        action: SnackBarAction(label: 'UNDO', onPressed: () {}),
      ),
    );
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(find.text('Meal deleted'), findsOneWidget,
        reason: 'if this fails the SDK stopped persisting and OI-676 is moot');
  });

  testWidgets('with persist: false the action bar goes away after its '
      'duration', (tester) async {
    await _show(
      tester,
      SnackBar(
        content: const Text('Meal deleted'),
        duration: const Duration(seconds: 10),
        persist: false,
        action: SnackBarAction(label: 'UNDO', onPressed: () {}),
      ),
    );
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('Meal deleted'), findsNothing);
  });
}
