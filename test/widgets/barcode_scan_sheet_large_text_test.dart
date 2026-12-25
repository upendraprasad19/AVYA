// OI-715: the header of the barcode sheet with large system text on a 320-wide
// phone. The camera view, and with it the food result (its four numbers, the
// serving row), cannot be built in a test: a food is set only by a code the
// camera reads.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/widgets/barcode_scan_sheet.dart';

import '../helpers/large_text.dart';

void main() {
  testWidgets(
      'large text on a 320-wide phone: the barcode sheet header stays inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showBarcodeScanSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 600));
    });
    final mine = reportsIn(reports, ['barcode_scan_sheet.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final head = find.text('Scan Barcode');
    expect(head, findsOneWidget, reason: 'the title is still there');
    expect(tester.getBottomRight(head).dx, lessThanOrEqualTo(320));
    final close = find.byIcon(Icons.close);
    if (close.evaluate().isNotEmpty) {
      expect(tester.getBottomRight(close.first).dx, lessThanOrEqualTo(320));
    }
    await tester.pumpWidget(const SizedBox());
  });
}
