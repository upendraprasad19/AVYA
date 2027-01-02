// What a user is asked when the renewal could not be stopped
// (docs/plans/delete-cancels-subscription.md).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/features/profile/widgets/billing_choice.dart';

void main() {
  Future<List<BillingChoice?>> open(WidgetTester tester, {required bool play, bool hasPlay = false, double text = 1}) async {
    final said = <BillingChoice?>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: Builder(
          builder: (context) => TextButton(
              onPressed: () async => said.add(await askBillingChoice(context, play: play, hasPlay: hasPlay)),
              child: const Text('open'))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return said;
  }

  testWidgets('Google Play: three ways on, each says itself', (tester) async {
    for (final (label, choice) in [
      (PurchaseCopy.playManageButton, BillingChoice.openStore),
      (PurchaseCopy.billingTryAgain, BillingChoice.tryAgain),
      (PurchaseCopy.billingDeleteAnyway, BillingChoice.deleteAnyway),
    ]) {
      final said = await open(tester, play: true);
      expect(find.text(PurchaseCopy.billingNotStoppedPlay), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(said, [choice]);
    }
  });

  testWidgets('a plan of the web: no way to Google Play', (tester) async {
    await open(tester, play: false);
    expect(find.text(PurchaseCopy.billingNotStoppedWeb), findsOneWidget);
    expect(find.textContaining('GOOGLE PLAY'), findsNothing);
  });

  testWidgets('their PRO is from Google Play and something else failed: they read that it may be off', (tester) async {
    await open(tester, play: false, hasPlay: true);
    expect(find.textContaining(PurchaseCopy.billingPlayMayBeStopped), findsOneWidget);
    expect(find.textContaining(PurchaseCopy.billingNotStoppedWeb), findsOneWidget);
  });

  testWidgets('a tap beside it deletes nothing', (tester) async {
    final said = await open(tester, play: true);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(said, [null]);
  });

  testWidgets('a small phone with large text: nothing overflows, all can be tapped', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final said = await open(tester, play: true, text: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(PurchaseCopy.billingDeleteAnyway));
    await tester.pumpAndSettle();
    expect(said, [BillingChoice.deleteAnyway]);
  });
}
