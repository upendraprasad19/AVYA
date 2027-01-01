import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

void main() {
  Future<List<Object?>> open(WidgetTester tester, {required bool busy}) async {
    final results = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await showModalBottomSheet<String>(
            context: context,
            builder: (_) => SheetTopBar(busy: busy),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('the close button closes the sheet with no result',
      (tester) async {
    final results = await open(tester, busy: false);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SheetTopBar), findsNothing);
    expect(results, [null]);
  });

  testWidgets('while a save is in flight the close button does nothing',
      (tester) async {
    final results = await open(tester, busy: true);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SheetTopBar), findsOneWidget);
    expect(results, isEmpty);
  });

  testWidgets('a tall body under the 9/16 cap scrolls below a bar that stays',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (_) => const SheetFrame(
              child: SizedBox(height: 2000, child: Text('top')),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final close = tester.getRect(find.byTooltip('Close'));
    final top = tester.getTopLeft(find.text('top')).dy;
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('top')).dy, lessThan(top));
    expect(tester.getRect(find.byTooltip('Close')), close);
  });

}
