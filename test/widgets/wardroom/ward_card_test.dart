// WardCard draws what the hand-built cards drew: the same box, in the same place.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

const _in = Key('in');

void main() {
  /// Where the child stands, and the painted box with its rectangle.
  Future<(Rect, Rect, Decoration, Clip)> draw(WidgetTester t, Widget card) async {
    await t.pumpWidget(MaterialApp(
        home: Align(alignment: Alignment.topLeft, child: card)));
    final box = find
        .ancestor(of: find.byKey(_in), matching: find.byType(DecoratedBox))
        .first;
    final container = t.widget<Container>(
        find.ancestor(of: find.byKey(_in), matching: find.byType(Container)).first);
    return (
      t.getRect(find.byKey(_in)),
      t.getRect(box),
      t.widget<DecoratedBox>(box).decoration,
      container.clipBehavior,
    );
  }

  const child = SizedBox(key: _in, width: 90, height: 40);
  BoxDecoration old(Color edge) => BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: edge));

  testWidgets('the plain and the gold-edged card are the hand-built ones',
      (t) async {
    const margin = EdgeInsets.fromLTRB(22, 0, 22, 12);
    const padding = EdgeInsets.fromLTRB(14, 14, 14, 6);
    for (final (variant, edge) in [
      (WardCardVariant.standard, AppColors.line2),
      (WardCardVariant.edged, AppColors.accent.withValues(alpha: 0.33)),
    ]) {
      final was = await draw(t,
          Container(margin: margin, padding: padding, decoration: old(edge), child: child));
      final now = await draw(t,
          WardCard(variant: variant, margin: margin, padding: padding, child: child));
      expect(now, was, reason: '$variant');
    }
  });

  testWidgets('a width, and a bound, count without the margin', (t) async {
    final wide = await draw(
        t,
        const WardCard(
            constraints: BoxConstraints(minWidth: double.infinity),
            margin: EdgeInsets.all(10),
            child: child));
    expect(wide.$2, const Rect.fromLTWH(10, 10, 780, 74));
    final fixed = await draw(
        t,
        const WardCard(
            constraints: BoxConstraints.tightFor(width: 360),
            padding: EdgeInsets.zero,
            child: child));
    expect(fixed.$2.width, 360);
  });

  testWidgets('it cuts its child only when told', (t) async {
    expect((await draw(t, const WardCard(child: child))).$4, Clip.none);
    expect((await draw(t, const WardCard(clips: true, child: child))).$4,
        Clip.antiAlias);
  });
}
