// OI-715: WardShrinkToBox, the content of a box of fixed size. Content that
// fits keeps its size and place; content taller than the box shrinks to it as
// ONE piece; the lines break where they do without it (the content is laid out
// at the box's own width).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_shrink_to_box.dart';

const _style = TextStyle(fontSize: 10);

Widget _host(Widget box) => MaterialApp(
      home: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: box),
      ),
    );

Widget _col(List<String> lines) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [for (final l in lines) Text(l, style: _style)],
    );

void main() {
  testWidgets('content that fits keeps its size and its place', (tester) async {
    // The place a fitting content has: centred in the box, at the box's width.
    Widget shrinking() => SizedBox(
          width: 100,
          height: 100,
          child: WardShrinkToBox(child: _col(['abc', 'de'])),
        );
    Widget plain() => SizedBox(
          width: 100,
          height: 100,
          child: Center(child: SizedBox(width: 100, child: _col(['abc', 'de']))),
        );
    await tester.pumpWidget(_host(plain()));
    final plainA = tester.getRect(find.text('abc'));
    final plainB = tester.getRect(find.text('de'));
    await tester.pumpWidget(_host(shrinking()));
    expect(tester.getRect(find.text('abc')), plainA,
        reason: 'same size, same place as without it');
    expect(tester.getRect(find.text('de')), plainB);
    expect(tester.getRect(find.text('abc')).height, 14,
        reason: 'a line of 10-point text, unscaled');
  });

  testWidgets('content taller than the box shrinks to it, as one piece',
      (tester) async {
    // five lines of 10 points (Ahem: each line 10 high) in a box 25 high
    final lines = ['a', 'b', 'c', 'd', 'e'];
    await tester.pumpWidget(_host(SizedBox(
      width: 100,
      height: 25,
      child: WardShrinkToBox(child: _col(lines)),
    )));
    final first = tester.getRect(find.text('a'));
    final last = tester.getRect(find.text('e'));
    expect(last.bottom - first.top, lessThanOrEqualTo(25.01),
        reason: 'the whole content is inside the 25-point box');
    expect(first.top, greaterThanOrEqualTo(0));
    expect(last.bottom, lessThanOrEqualTo(25.01));
    // one piece: every line is scaled by the same factor
    final factor = first.height / 10;
    expect(factor, lessThan(1), reason: 'it shrank');
    for (final l in lines) {
      expect(tester.getRect(find.text(l)).height, closeTo(10 * factor, 0.01),
          reason: 'line $l has the same factor');
    }
    // and nothing overflows
    expect(tester.takeException(), isNull);
  });

  testWidgets('lines break where they do without it', (tester) async {
    // The words do not fit on one 50-wide line, so they break at the spaces.
    const words = 'abcd efgh ijkl';
    Future<Size> sizeOf(Widget box) async {
      await tester.pumpWidget(_host(box));
      return tester.getSize(find.text(words));
    }

    final plain = await sizeOf(const SizedBox(
      width: 50,
      child: Text(words, style: _style),
    ));
    final shrinking = await sizeOf(const SizedBox(
      width: 50,
      height: 200,
      child: WardShrinkToBox(child: Text(words, style: _style)),
    ));
    await tester.pumpWidget(_host(const Text('abcd', style: _style)));
    final oneLine = tester.getSize(find.text('abcd')).height;
    expect(plain.height, greaterThan(oneLine * 1.5),
        reason: 'without it the words wrap onto more than one line');
    expect(shrinking, plain, reason: 'the same lines inside the box');
    expect(shrinking.width, lessThanOrEqualTo(50.01));
  });
}
