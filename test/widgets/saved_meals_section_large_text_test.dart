// OI-715: a saved meal with large system text on a 320-wide phone: its numbers
// and the times it was used, its calories and RE-LOG.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/saved_meals_section.dart';

import '../helpers/large_text.dart';

class _Saved extends SavedMealsNotifier {
  @override
  List<Map<String, dynamic>> build() => [
        {
          'name': 'Paneer wrap',
          'total_calories': 1420,
          'total_protein': 132,
          'total_carbs': 148,
          'total_fat': 112,
          'times_used': 13,
        },
      ];
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [savedMealsProvider.overrideWith(_Saved.new)],
    child: const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: SavedMealsSection())),
    ),
  ));
  await tester.pump();
}

void main() {
  for (final scale in [1.3, 1.6]) {
    testWidgets('at text size $scale the whole meal stays inside the screen',
        (tester) async {
      useLargeTextPhone(tester, textScale: scale);
      final reports = await collectOverflows(() => _pump(tester));
      expect(reports, isEmpty, reason: reports.join('\n'));
      for (final words in ['P:132g', '\u00D713', '1420 KCAL', 'RE-LOG']) {
        expect(find.textContaining(words), findsOneWidget, reason: words);
      }
      expect(textsPastTheEdge(tester), isEmpty);
      // the calories and the button stand below the numbers
      expect(tester.getTopLeft(find.text('RE-LOG')).dy,
          greaterThan(tester.getBottomLeft(find.textContaining('P:132g')).dy));
    });
  }

  testWidgets('at the normal text size they stand beside the numbers',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.0, width: 412);
    await _pump(tester);
    expect(tester.getTopLeft(find.text('RE-LOG')).dy,
        lessThan(tester.getBottomLeft(find.textContaining('P:132g')).dy));
  });
}
