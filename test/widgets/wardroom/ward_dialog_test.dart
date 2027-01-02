// wardConfirm and WardDialog: the three answers a question can have, and the frame.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../helpers/large_text.dart';

void main() {
  late List<Object?> answers;

  Future<void> open(WidgetTester tester, Future<Object?> Function(BuildContext) show) async {
    answers = [];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
              onPressed: () async => answers.add(await show(c)),
              child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<bool?> ask(BuildContext c, {bool danger = false, bool outside = true, String body = 'Gone for good.'}) =>
      wardConfirm(c,
          title: 'Delete it?',
          body: body,
          confirm: 'DELETE',
          cancel: 'KEEP',
          danger: danger,
          barrierDismissible: outside,
          confirmKey: const Key('yes'),
          cancelKey: const Key('no'));

  testWidgets('yes is true, no is false', (tester) async {
    for (final (key, answer) in [('yes', true), ('no', false)]) {
      await open(tester, ask);
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(answers, [answer]);
      expect(find.text('Delete it?'), findsNothing);
    }
  });

  testWidgets('put away without an answer is null, not no', (tester) async {
    await open(tester, ask);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answers, [null]);
    await open(tester, ask);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });

  testWidgets('a question that must be answered stays on a tap outside',
      (tester) async {
    await open(tester, (c) => ask(c, outside: false));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answers, isEmpty);
    expect(find.text('Delete it?'), findsOneWidget);
  });

  testWidgets('only a dangerous yes is red', (tester) async {
    Color? yes() => tester.widget<Text>(find.text('DELETE')).style?.color;
    await open(tester, ask);
    expect(yes(), AppColors.accent);
    await tester.tap(find.byKey(const Key('no')));
    await tester.pumpAndSettle();
    await open(tester, (c) => ask(c, danger: true));
    expect(yes(), AppColors.bad);
    expect(tester.widget<Text>(find.text('KEEP')).style?.color, AppColors.textDim);
  });

  testWidgets('the frame is the app\'s: card, 6 px corners, a thin line',
      (tester) async {
    await open(tester,
        (c) => showWardDialog(c, builder: (_) => const WardDialog(content: Text('hello'))));
    final frame = tester.widget<Material>(
        find.ancestor(of: find.text('hello'), matching: find.byType(Material)).first);
    expect(frame.color, AppColors.card);
    expect(
        frame.shape,
        RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: const BorderSide(color: AppColors.line2)));
  });

  testWidgets('a long question at large text fits a small phone', (tester) async {
    useLargeTextPhone(tester, textScale: 2);
    final body = 'यह कसरत आपकी सूची से हमेशा के लिए हट जाएगी। ' * 40;
    final reports = await collectOverflows(
        () => open(tester, (c) => ask(c, body: body)));
    expect(reports, isEmpty, reason: reports.join('\n'));
    // A text squeezed into too little room is cut without a report.
    final words = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(body), matching: find.byType(RichText)));
    expect(words.size.height,
        greaterThanOrEqualTo(words.getMaxIntrinsicHeight(words.size.width) - 0.5),
        reason: 'the whole question can be scrolled to');
    await tester.tap(find.byKey(const Key('yes')));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('a question without a body is its title and its answers',
      (tester) async {
    await open(tester,
        (c) => wardConfirm(c, title: 'Delete photo?', confirm: 'DELETE', cancel: 'CANCEL', danger: true));
    expect(tester.widget<WardDialog>(find.byType(WardDialog)).content, isNull);
    expect(tester.widget<Text>(find.text('DELETE')).style!.color, AppColors.bad);
    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });
}
