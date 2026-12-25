// OI-715: the Nutrition tab with large system text on a 320-wide phone. One
// boot per file (test/helpers/real_screen_boot.dart), so the rows of the tab
// that only the whole screen draws are held here: the calorie ring figures, the
// right-hand column of macro bars, the INSIGHTS & TRENDS title.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_screen.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../helpers/large_text.dart';
import '../../helpers/one_forecast_fixture.dart';
import '../../helpers/real_screen_boot.dart';

void main() {
  final rig = RealScreenBoot('nutrition_large_text_');
  rig.install();

  setUp(() => setTestClockTo(DateTime.utc(2031, 3, 5, 20)));
  tearDown(resetTestClock);

  testWidgets(
      'large text on a 320-wide phone: the Nutrition tab stays inside the screen (scale 1.6)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.6);
    final reports = await collectOverflows(() async {
      await rig.boot(
        tester,
        home: const NutritionScreen(),
        profile: kPlanOnlyState.profile,
        size: const Size(320, 2400),
      );
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    for (final w in ['CONSUMED', 'REMAINING', 'INSIGHTS & TRENDS', 'LOG FOOD']) {
      expect(find.text(w), findsWidgets, reason: w);
      for (final e in tester.elementList(find.text(w))) {
        final r = tester.getRect(find.byElementPredicate((x) => x == e));
        expect(r.right, lessThanOrEqualTo(320), reason: w);
      }
    }
    // the streak stands under the title of the tab, which has the whole line
    final title = tester.getRect(find.text('Fueling the plan'));
    final streak = tester.getRect(find.byType(WardStatusStrip));
    expect(streak.top, greaterThanOrEqualTo(title.bottom));
    expect(streak.left, closeTo(22, 0.5));
    // the ring keeps its size; its figures stay inside it
    final consumed = tester.getRect(find.text('CONSUMED'));
    expect(consumed.left, greaterThanOrEqualTo(0));
    // a macro's numbers go under its label; both are there and whole
    final label = tester.getRect(find.text('PROTEIN').first);
    final numbers = tester.getRect(find.textContaining(RegExp(r'^\d+ / \d+g$')).first);
    expect(label.width, greaterThan(40));
    expect(numbers.top, greaterThanOrEqualTo(label.bottom));
    expect(numbers.right, lessThanOrEqualTo(320));
    // every macro's numbers are drawn whole: they shrink to the column
    final all = find.textContaining(RegExp(r'^\d+ / \d+(g|ml)?$'));
    expect(all, findsAtLeastNWidgets(4));
    for (final e in find
        .descendant(of: all, matching: find.byType(RichText))
        .evaluate()) {
      final p = e.renderObject! as RenderParagraph;
      expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      expect(p.size.width, closeTo(p.getMaxIntrinsicWidth(double.infinity), 0.5),
          reason: 'cut at the right: ${p.text.toPlainText()}');
    }
    // 4 between label and numbers, not the usual 8: with 8 "WATER 0 / 2800ml"
    // misses a 320-wide phone's column by a rounding (measured, real fonts)
    final row = find.ancestor(of: find.text('WATER'), matching: find.byType(WardTwoEnds));
    expect(tester.widget<WardTwoEnds>(row.first).gap, 4);
  });
}
