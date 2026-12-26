// A sentence as it is DRAWN, for layout tests: one paragraph, the screen
// rectangles of any run of its characters, and the style a run is painted
// with. Used by the own-items tests (OI-714, diagnose 4d9a2f), where the
// tappable words of a sentence are a span of one paragraph, not a widget, so
// `find.text` cannot see them.
import 'dart:ui' as ui show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The no-break space, built from its code point and never typed.
final String noBreakSpace = String.fromCharCode(0xA0);

/// The text of [span] as drawn (never a screen-reader label), with every
/// no-break space read as an ordinary space.
String drawnText(InlineSpan span) => span
    .toPlainText(includePlaceholders: false, includeSemanticsLabels: false)
    .replaceAll(noBreakSpace, ' ');

/// The text of [span] exactly as drawn, no-break spaces kept.
String rawDrawnText(InlineSpan span) =>
    span.toPlainText(includePlaceholders: false, includeSemanticsLabels: false);

class ParagraphLine {
  ParagraphLine(this.paragraph);

  final RenderParagraph paragraph;

  /// Every paragraph under [scope] whose drawn text is exactly [sentence].
  static List<ParagraphLine> allOf(
    WidgetTester tester,
    Finder scope,
    String sentence,
  ) => [
    for (final p in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: scope, matching: find.byType(RichText)),
    ))
      if (drawnText(p.text) == sentence) ParagraphLine(p),
  ];

  /// The ONE paragraph under [scope] that is the whole [sentence].
  static ParagraphLine of(WidgetTester tester, Finder scope, String sentence) {
    final found = allOf(tester, scope, sentence);
    expect(
      found,
      hasLength(1),
      reason: '"$sentence" is ONE paragraph, so it can wrap',
    );
    return found.single;
  }

  /// The paragraph's box on the screen.
  Rect get rect => paragraph.localToGlobal(Offset.zero) & paragraph.size;

  /// The box the paragraph would have at its own width: where a one-line
  /// `Text` that is NOT stretched would sit. (A text box is not its glyphs'
  /// boxes: with letter spacing the first glyph starts half a space in.)
  Rect get naturalRect =>
      paragraph.localToGlobal(Offset.zero) &
      Size(
        paragraph.getMaxIntrinsicWidth(double.infinity),
        paragraph.size.height,
      );

  /// The screen boxes of [part], one per line it is drawn on, each as tall
  /// as its LINE (the box a `Text` of one line has), not as its glyphs.
  ///
  /// A space at the end of a wrapped line is in its box although it hangs
  /// past the line's end and draws nothing: for "is it inside the edge" use
  /// [inkBoxes].
  List<Rect> boxes(String part) {
    final start = drawnText(paragraph.text).indexOf(part);
    expect(start, greaterThanOrEqualTo(0), reason: '"$part" is in the line');
    return _boxes(start, start + part.length);
  }

  List<Rect> _boxes(int start, int end, {bool tight = false}) {
    final origin = paragraph.localToGlobal(Offset.zero);
    return [
      for (final b in paragraph.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
        boxHeightStyle: tight ? ui.BoxHeightStyle.tight : ui.BoxHeightStyle.max,
      ))
        b.toRect().shift(origin),
    ];
  }

  /// The screen boxes of [part] as tall as its GLYPHS (the font's own ascent
  /// to descent). This is the area a span's tap recogniser answers in. In DM
  /// Sans with no line-height multiplier it is the whole line; in the test
  /// font it is shorter than the line.
  List<Rect> glyphBoxes(String part) {
    final start = drawnText(paragraph.text).indexOf(part);
    expect(start, greaterThanOrEqualTo(0), reason: '"$part" is in the line');
    return _boxes(start, start + part.length, tight: true);
  }

  /// For a paragraph of ONE line: the box a separate one-line `Text` of
  /// [part] would have had there (the words' left and right, the paragraph's
  /// own top and bottom).
  Rect oneLineBox(String part) {
    expect(
      lines(drawnText(paragraph.text)),
      1,
      reason: 'the paragraph is one line',
    );
    final words = box(part);
    final whole = rect;
    return Rect.fromLTRB(words.left, whole.top, words.right, whole.bottom);
  }

  /// The screen boxes of the WORDS of [part]: what is drawn, without the
  /// spaces between and after them.
  List<Rect> inkBoxes(String part) {
    final text = drawnText(paragraph.text);
    final from = text.indexOf(part);
    expect(from, greaterThanOrEqualTo(0), reason: '"$part" is in the line');
    return [
      for (final word in RegExp(r'\S+').allMatches(part))
        ..._boxes(from + word.start, from + word.end),
    ];
  }

  /// The one box that holds [part] when it is drawn on a single line.
  Rect box(String part) {
    final all = boxes(part);
    expect(all, isNotEmpty, reason: '"$part" is drawn');
    return all.reduce((a, b) => a.expandToInclude(b));
  }

  /// The number of lines [part] is drawn on.
  int lines(String part) =>
      boxes(part).map((b) => b.top.round()).toSet().length;

  /// The span that holds [part] as its own text.
  TextSpan spanOf(String part) {
    TextSpan? found;
    paragraph.text.visitChildren((span) {
      if (span is TextSpan &&
          (span.text ?? '').replaceAll(noBreakSpace, ' ').contains(part)) {
        found = span;
        return false;
      }
      return true;
    });
    expect(found, isNotNull, reason: 'one span holds "$part"');
    return found!;
  }

  /// The style [part] is painted with: every style on the path from the
  /// paragraph's root span down to the span that holds [part], merged.
  TextStyle styleOf(String part) {
    TextStyle? found;
    bool walk(InlineSpan span, TextStyle inherited) {
      final own = span.style == null ? inherited : inherited.merge(span.style);
      if (span is! TextSpan) return false;
      if ((span.text ?? '').replaceAll(noBreakSpace, ' ').contains(part)) {
        found = own;
        return true;
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        if (walk(child, own)) return true;
      }
      return false;
    }

    walk(paragraph.text, const TextStyle());
    expect(found, isNotNull, reason: 'one span holds "$part"');
    return found!;
  }
}
