import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Puts the test's window at [width] x [height] points (320 x 2400 by default:
/// a narrow phone, tall enough that nothing scrolls out of reach) with the
/// system text at [textScale]. Both are restored when the test ends.
///
/// Call it AFTER a file's own setup helper if that helper fixes the window
/// size, then pump again.
void useLargeTextPhone(
  WidgetTester tester, {
  double textScale = 1.3,
  double width = 320,
  double height = 2400,
}) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, height);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

/// Runs [body] and returns the render-overflow reports ("A RenderFlex
/// overflowed by N pixels ...") made while it ran. Every other error goes to
/// the handler that was installed before. The handler is restored BEFORE this
/// returns, so the caller can `expect` freely.
Future<List<String>> collectOverflows(Future<void> Function() body) async {
  final previous = FlutterError.onError;
  final found = <String>[];
  FlutterError.onError = (details) {
    final text = details.toString();
    if (text.contains('overflowed')) {
      final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(text)?.group(0);
      found.add('${details.exceptionAsString()} (${where ?? 'location unknown'})');
    } else if (previous != null) {
      previous(details);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return found;
}

/// The widest right edge, in points, of what [finder] draws (a text that must
/// stay on the screen).
double rightEdgeOf(WidgetTester tester, Finder finder) =>
    tester.getBottomRight(finder.first).dx;

/// Every `Text` the tree draws whose right edge is past [width] points (the
/// screen's edge). Empty when everything is inside.
List<String> textsPastTheEdge(WidgetTester tester, {double width = 320}) {
  final out = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final w = e.widget as Text;
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize || !box.attached) continue;
    final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
    if (right > width + 0.5) out.add('${w.data ?? w.textSpan?.toPlainText()} ($right)');
  }
  return out;
}

/// The reports of [collectOverflows] that name one of [files] (a source file
/// name or a part of its path).
List<String> reportsIn(List<String> reports, List<String> files) => [
      for (final r in reports)
        if (files.any(r.contains)) r,
    ];

/// Fails unless every `Text` that [finder] finds is drawn whole: no line is cut
/// off, no word is broken inside, and it ends inside [width] points.
void expectWhole(WidgetTester tester, Finder finder, {double width = 320}) {
  final found = finder.evaluate().toList();
  expect(found, isNotEmpty, reason: 'nothing found for $finder');
  for (final e in found) {
    final words = (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText();
    final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.byElementPredicate((x) => x == e), matching: find.byType(RichText)));
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$words is cut off');
    expect(paragraph.getMinIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(paragraph.size.width + 0.5),
        reason: '$words: a word is broken inside');
    final right = paragraph.localToGlobal(Offset(paragraph.size.width, 0)).dx;
    expect(right, lessThanOrEqualTo(width + 0.5), reason: '$words ends at $right');
  }
}
