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
}
