// showWardSheet: where a sheet stands, what it is painted on, and its ways out.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/sheet_handle.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

const _body = Key('body');

void main() {
  late List<Object?> answers;

  Future<void> open(WidgetTester tester, Future<Object?> Function(BuildContext) show,
      {double top = 47}) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(top: top);
    tester.view.viewPadding = FakeViewPadding(top: top);
    addTearDown(tester.view.reset);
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

  Widget tallest(BuildContext _) => const SizedBox(key: _body, height: 5000);

  testWidgets('a tall sheet may fill the screen, below the status bar',
      (tester) async {
    await open(tester, (c) => showWardSheet(c, builder: tallest));
    expect(tester.getRect(find.byKey(_body)).top, 47);
  });

  testWidgets('tall: false stops at 9/16 of the screen', (tester) async {
    await open(tester, (c) => showWardSheet(c, tall: false, builder: tallest));
    expect(tester.getRect(find.byKey(_body)).height, closeTo(640 * 9 / 16, 0.01));
  });

  testWidgets('each surface: its colour, and round corners where it paints',
      (tester) async {
    for (final (surface, color) in [
      (WardSheetSurface.card, AppColors.card),
      (WardSheetSurface.page, AppColors.bg),
      (WardSheetSurface.clear, Colors.transparent),
    ]) {
      await open(tester,
          (c) => showWardSheet(c, surface: surface, builder: (_) => const SizedBox(key: _body, height: 90)));
      final sheet = tester.widget<Material>(find
          .ancestor(of: find.byKey(_body), matching: find.byType(Material))
          .first);
      expect(sheet.color, color, reason: '$surface');
      if (surface != WardSheetSurface.clear) {
        expect(
            sheet.shape,
            const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(6))));
      }
      await tester.tapAt(const Offset(10, 60));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the close button, a swipe and a tap outside all answer null',
      (tester) async {
    final ways = <String, Future<void> Function()>{
      'button': () => tester.tap(find.byTooltip('Close')),
      'swipe': () => tester.drag(find.byKey(_body), const Offset(0, 400)),
      'outside': () => tester.tapAt(const Offset(10, 60)),
    };
    for (final MapEntry(key: way, value: leave) in ways.entries) {
      await open(
          tester,
          (c) => showWardSheet<String>(c,
              builder: (_) => const SheetFrame(
                  scrolls: false, child: SizedBox(key: _body, height: 200))));
      await leave();
      await tester.pumpAndSettle();
      expect(find.byKey(_body), findsNothing, reason: way);
      expect(answers, [null], reason: way);
    }
  });

  testWidgets('a sheet gives its answer back', (tester) async {
    await open(
        tester,
        (c) => showWardSheet<int>(c,
            builder: (s) => TextButton(
                onPressed: () => Navigator.pop(s, 7), child: const Text('seven'))));
    await tester.tap(find.text('seven'));
    await tester.pumpAndSettle();
    expect(answers, [7]);
  });

  testWidgets('enableDrag: false holds against a swipe, and a PopScope is honoured',
      (tester) async {
    await open(
        tester,
        (c) => showWardSheet(c,
            enableDrag: false,
            builder: (_) => const PopScope(
                canPop: false,
                child: SheetFrame(
                    scrolls: false, child: SizedBox(key: _body, height: 200)))));
    await tester.drag(find.byKey(_body), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.byKey(_body), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byKey(_body), findsOneWidget);
  });

  testWidgets('the handle: one size and colour, in the middle, under its space',
      (tester) async {
    for (final top in [0.0, 10.0]) {
      await open(
          tester,
          (c) => showWardSheet(c,
              builder: (_) => Column(mainAxisSize: MainAxisSize.min, children: [
                    top == 10 ? const SheetHandle() : SheetHandle(top: top),
                    const SizedBox(key: _body, height: 90, width: 360),
                  ])));
      final bar = find.descendant(
          of: find.byType(SheetHandle), matching: find.byType(DecoratedBox));
      expect(tester.getSize(bar), const Size(36, 4));
      expect(tester.getCenter(bar).dx, 180);
      expect(
          (tester.widget<DecoratedBox>(bar).decoration as BoxDecoration).color,
          AppColors.line2);
      expect(tester.getRect(find.byKey(_body)).top - tester.getRect(bar).top,
          4, reason: 'the bar adds no space below');
      expect(tester.getSize(find.byType(SheetHandle)).height, top + 4);
      await tester.tapAt(const Offset(10, 60));
      await tester.pumpAndSettle();
    }
  });
}
