// 4d7b13: a WardButton's label is one line that never wrapped, so with large
// text on a narrow phone it ran past the button's edge. The test font is wider
// than the app's, which makes every case here stricter than a phone.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

void main() {
  Future<void> pump(WidgetTester tester, WardButton button,
      {double width = 320, double scale = 1}) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
          body: Center(
              child: Padding(
                  padding: const EdgeInsets.all(32), child: button))),
    ));
    await tester.pump();
  }

  /// Where the label is drawn, after any shrinking.
  Rect drawn(WidgetTester tester, String label) =>
      tester.getRect(find.text(label));

  for (final label in [
    ProposalCopy.n3Ask,
    ProposalCopy.n4Ask,
    ProposalCopy.t1Ask,
    ProposalCopy.t3Ask,
    ProposalCopy.t4Ask,
    ProposalCopy.useFormula,
    ProposalCopy.calorieAsk(2124),
    ProposalCopy.n6Ask(3),
    ProposalCopy.n7Ask,
    ProposalCopy.r1Ask('12:45 AM'),
  ]) {
    testWidgets('$label stays inside its button at twice the text size',
        (tester) async {
      await pump(tester, WardButton(label: label, onPressed: () {}), scale: 2);
      expect(tester.takeException(), isNull);
      final button = tester.getRect(find.byType(WardButton));
      final text = drawn(tester, label);
      expect(text.left, greaterThanOrEqualTo(button.left + 18));
      expect(text.right, lessThanOrEqualTo(button.right - 18));
      expect((text.center.dx - button.center.dx).abs(), lessThan(0.5));
    });
  }

  testWidgets('beside an icon on each side it leaves both their room',
      (tester) async {
    await pump(
        tester,
        WardButton(
            label: ProposalCopy.n3Ask,
            leading: const SizedBox(key: Key('lead'), width: 24, height: 24),
            trailing: const SizedBox(key: Key('trail'), width: 24, height: 24),
            onPressed: () {}),
        scale: 2);
    expect(tester.takeException(), isNull);
    final text = drawn(tester, ProposalCopy.n3Ask);
    expect(tester.getRect(find.byKey(const Key('lead'))).right,
        lessThanOrEqualTo(text.left - 9.5));
    expect(tester.getRect(find.byKey(const Key('trail'))).left,
        greaterThanOrEqualTo(text.right + 9.5));
  });

  testWidgets('a label that fits keeps its size', (tester) async {
    for (final full in [true, false]) {
      await pump(tester,
          WardButton(label: 'SAVE', fullWidth: full, onPressed: () {}),
          width: 430);
      final box = tester.renderObject<RenderBox>(find.text('SAVE'));
      expect(drawn(tester, 'SAVE').size, box.size, reason: 'full width $full');
      expect(tester.getRect(find.byType(WardButton)).width,
          full ? 430 - 64 : lessThan(150));
    }
  });

  testWidgets('a button as wide as its label stands in a row without a width',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      WardButton(label: 'SAVE', fullWidth: false, onPressed: () {}),
      const Spacer(),
    ]))));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(WardButton)).width, greaterThan(40));
  });
}
