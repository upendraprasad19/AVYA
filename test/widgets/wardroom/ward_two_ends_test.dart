// OI-715 (diagnose 7b2e5d): WardTwoEnds, a line of "left text, right text". The
// test font draws every letter as wide as it is high, so a 10-point letter is
// 10 points wide and the numbers below are exact.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_two_ends.dart';

const _s = TextStyle(fontSize: 10);

Future<void> _pump(WidgetTester tester, Widget child, {double width = 300}) =>
    tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      ),
    ));

void main() {
  testWidgets('both parts fit: the first at the left edge, the second at the '
      'right edge, on one line', (tester) async {
    await _pump(
      tester,
      const WardTwoEnds(
        start: Text('LEFT', key: Key('a'), style: _s),
        end: Text('RIGHT', key: Key('b'), style: _s),
      ),
    );
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    expect(a.left, 0);
    expect(b.right, 300);
    expect(a.top, b.top, reason: 'one line');
    expect(a.right, lessThan(b.left));
  });

  testWidgets('they do not fit: the second is below the first, both inside the '
      'width', (tester) async {
    await _pump(
      tester,
      WardTwoEnds(
        start: Text('A' * 20, key: const Key('a'), style: _s),
        end: Text('B' * 20, key: const Key('b'), style: _s),
      ),
    );
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    expect(b.top, greaterThanOrEqualTo(a.bottom));
    for (final r in [a, b]) {
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(300));
    }
    expect(a.left, 0, reason: 'the first stays at the left edge');
  });

  testWidgets('inside an IntrinsicHeight the box is as high as what is drawn; '
      'a long sentence as the first part wraps', (tester) async {
    final sentence = List.filled(12, 'sentence').join(' ');
    await _pump(
      tester,
      IntrinsicHeight(
        child: WardTwoEnds(
          start: Text(sentence, key: const Key('a'), style: _s),
          end: const Text('END', key: Key('b'), style: _s),
        ),
      ),
    );
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    expect(a.height, greaterThan(10), reason: 'the sentence wrapped');
    expect(a.right, lessThanOrEqualTo(300));
    expect(b.top, greaterThanOrEqualTo(a.bottom));
    final box = tester.getRect(find.byType(WardTwoEnds));
    expect(box.top, a.top);
    expect(box.bottom, closeTo(b.bottom, 0.01),
        reason: 'as high as what is drawn: not shorter (a card cut off), '
            'not taller (empty room)');
    expect(tester.getSize(find.byType(IntrinsicHeight)).height, box.height);
  });
}
