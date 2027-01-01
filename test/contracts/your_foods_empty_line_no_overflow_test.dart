// OI-714 (diagnose 4d9a2f): with no food of the user's own, the helper line
// under YOUR FOODS on the Nutrition tab was a `Row` of three `Text`s. A `Row`
// never wraps, so on a narrow phone the sentence ran past the right edge (a
// RenderFlex overflow: clipped text in release, yellow and black stripes in
// debug). The header row above it (title, Spacer, pill) did the same at large
// system text.
//
// This file pumps the REAL `YourFoodsSection` on real Hive. The line must
// WRAP at any width and text size, keep every word, keep the tap on
// "+ ADD CUSTOM" (and only there), never split those words where they fit a
// line, stay one line where the sentence fits, and there be the SAME PICTURE
// AS BEFORE the fix. The header's pill must stay whole at the right edge.
//
// THE TEST FONT. Every glyph is a square of the font size, so this 12 px
// sentence (26 + 12 + 12 = 50 glyphs) is 600 px at text size x1.0 against
// 310 px in DM Sans on a device: the widths below are stricter than the phones
// they stand for. The line has the surface width minus 44 px of padding, at
// most 386 px (the Nutrition screen's 430 px cap).
//
// THE CELLS THAT PROVE "NEVER SPLIT". With ordinary spaces the engine would
// break inside the action at 412 px x1.0 (368 px = 30.6 glyphs: "... tap +" is
// 27, "+ ADD" would be 31), at 320 px x1.3 (17.6 glyphs a line: "yet — tap +
// ADD" is 15, " CUSTOM" does not fit) and at 800 px x1.0 in the cap (32.1
// glyphs: "... tap + ADD" is 31). With no-break spaces the action moves whole
// to the next line.
//
// TODAY'S PICTURE, IN NUMBERS (`_before`). MEASURED on the commit before the
// fix (419fd866c) by pumping this same section with no cap, not worked out
// from a model: at x1.2 a glyph is 14.39 px, not 14.4. They hold the padding
// (top 4, bottom 8), the 17 px line, each piece's place, and the title's and
// the pill's place. The hint's own box is held by its left, top and bottom
// only: nothing draws it, and it ran to the section's right edge before only
// because a `Row` always spans the width, where one line of text is as wide
// as its words.
//
// HOW THE LINE IS FOUND. Not by widget type (the test must run, and fail, on
// the old code): the line is the one paragraph under the section whose DRAWN
// text, with U+00A0 read as a space, is the lead + the action + the tail. The
// action's place is the paragraph's own text boxes for those characters.
//
// Two groups, ORDER LOAD-BEARING (root CLAUDE.md 4.9): the first test renders
// the fonts with no path_provider mock; the Hive set-up of the second group
// mocks it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/nutrition/widgets/your_foods_section.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/paragraph_line.dart';

const _title = 'YOUR FOODS';
const _lead = 'No custom foods yet — tap ';
const _action = '+ ADD CUSTOM';
const _tail = ' to add one.';
const _sentence = '$_lead$_action$_tail';

/// The section before the fix, measured (see the header).
const _before =
    <
      ({
        double width,
        double scale,
        Rect title,
        Rect pill,
        Rect lead,
        Rect action,
        Rect tail,
        double boxLeft,
        double boxTop,
        double boxBottom,
      })
    >[
      (
        width: 800,
        scale: 1.0,
        title: Rect.fromLTRB(22, 4, 142, 18),
        pill: Rect.fromLTRB(630, 0, 778, 22),
        lead: Rect.fromLTRB(22, 36, 334, 53),
        action: Rect.fromLTRB(334, 36, 478, 53),
        tail: Rect.fromLTRB(478, 36, 622, 53),
        boxLeft: 22,
        boxTop: 32,
        boxBottom: 61,
      ),
      (
        width: 800,
        scale: 1.2,
        title: Rect.fromLTRB(22, 3.5, 162, 20.5),
        pill: Rect.fromLTRB(608.44, 0, 778, 24),
        lead: Rect.fromLTRB(22, 38, 396.16, 59),
        action: Rect.fromLTRB(396.16, 38, 568.84, 59),
        tail: Rect.fromLTRB(568.84, 38, 741.53, 59),
        boxLeft: 22,
        boxTop: 34,
        boxBottom: 67,
      ),
      (
        width: 1400,
        scale: 2.0,
        title: Rect.fromLTRB(22, 1.5, 242, 30.5),
        pill: Rect.fromLTRB(1122, 0, 1378, 32),
        lead: Rect.fromLTRB(22, 46, 646, 80),
        action: Rect.fromLTRB(646, 46, 934, 80),
        tail: Rect.fromLTRB(934, 46, 1222, 80),
        boxLeft: 22,
        boxTop: 42,
        boxBottom: 88,
      ),
    ];

void _expectRect(Rect actual, Rect expected, String what) {
  // The measured numbers are printed to two decimals.
  expect(actual.left, closeTo(expected.left, 0.011), reason: '$what: left');
  expect(actual.top, closeTo(expected.top, 0.011), reason: '$what: top');
  expect(actual.right, closeTo(expected.right, 0.011), reason: '$what: right');
  expect(
    actual.bottom,
    closeTo(expected.bottom, 0.011),
    reason: '$what: bottom',
  );
}

void main() {
  testWidgets('typography warmup - GoogleFonts caches before any Hive mock', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('a', style: AppTypography.bodySm),
              Text(
                'b',
                style: AppTypography.bodySm.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text('c', style: AppTypography.mono),
              Text('d', style: AppTypography.body),
              Text('e', style: AppTypography.h3),
              const WardChip(label: 'x', tone: WardChipTone.gold),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  group('the empty YOUR FOODS line', () {
    late Directory tmp;

    setUp(() async {
      tmp = await setUpHiveForTests();
    });

    tearDown(() async {
      await tearDownHiveForTests(tmp);
    });

    /// Pumps the section the way the Nutrition screen holds it: inside the
    /// screen's 430 px content cap unless [capped] is false.
    Future<void> pump(
      WidgetTester tester,
      double width,
      double scale, {
      bool capped = true,
    }) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      const section = YourFoodsSection();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: capped
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: section,
                      )
                    : section,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final section = find.byType(YourFoodsSection);

    /// The one paragraph that holds the whole sentence. None on the old code
    /// (three paragraphs, one a piece): every case fails here at the latest.
    ParagraphLine line(WidgetTester tester) =>
        ParagraphLine.of(tester, section, _sentence);

    /// The hint's own padded box: the nearest `Padding` above the sentence.
    Rect paddedBox(WidgetTester tester) => tester.getRect(
      find
          .ancestor(
            of: find.descendant(
              of: section,
              matching: find.byWidgetPredicate(
                (w) => w is RichText && drawnText(w.text) == _sentence,
              ),
            ),
            matching: find.byType(Padding),
          )
          .first,
    );

    /// The left and right edge the section's content may use.
    (double, double) edges(WidgetTester tester) {
      final box = tester.getRect(section);
      return (
        box.left + AppSpacing.screenPadding,
        box.right - AppSpacing.screenPadding,
      );
    }

    for (final (width, scale) in const [
      (320.0, 1.0),
      (320.0, 1.3),
      (320.0, 2.0),
      (360.0, 1.0),
      (360.0, 1.3),
      (412.0, 1.0),
      (800.0, 1.0),
    ]) {
      testWidgets('at $width px, text size x$scale: no overflow, every word '
          'inside the section, the action never split, the pill whole at the '
          'right edge', (tester) async {
        await pump(tester, width, scale);
        expect(
          tester.takeException(),
          isNull,
          reason: 'the line or the header runs past the right edge',
        );

        final (left, right) = edges(tester);
        final l = line(tester);

        // Nothing of the line lies outside the padded section.
        expect(l.rect.left, greaterThanOrEqualTo(left - 0.01));
        expect(l.rect.right, lessThanOrEqualTo(right + 0.01));
        // (A space that ends a wrapped line hangs past the edge and draws
        // nothing: the words are what must be inside.)
        for (final part in const [_lead, _action, _tail]) {
          final boxes = l.inkBoxes(part);
          expect(boxes, isNotEmpty, reason: '"$part" is drawn');
          for (final b in boxes) {
            expect(b.left, greaterThanOrEqualTo(left - 0.01), reason: part);
            expect(b.right, lessThanOrEqualTo(right + 0.01), reason: part);
          }
        }

        // Every character of the action is drawn, and it stays on ONE line
        // wherever it fits one.
        final action = l.boxes(_action);
        final actionWidth = action.fold<double>(0, (sum, b) => sum + b.width);
        expect(actionWidth, closeTo(_action.length * 12 * scale, 1.0));
        if (actionWidth <= right - left + 0.01) {
          expect(
            l.lines(_action),
            1,
            reason: '"$_action" is not broken across lines',
          );
        } else {
          // Wider than a line (the test font at x2.0): broken by character.
          expect(l.lines(_action), greaterThan(1));
        }

        // Left aligned: every line of the sentence starts at the left edge.
        final starts = <int, double>{};
        for (final b in l.boxes(_sentence)) {
          final top = b.top.round();
          starts[top] = starts.containsKey(top)
              ? (b.left < starts[top]! ? b.left : starts[top]!)
              : b.left;
        }
        for (final start in starts.values) {
          expect(
            start,
            closeTo(left, 0.01),
            reason:
                'a line starts at the '
                'left edge (not centred, not right aligned)',
          );
        }

        // The header: one pill, whole, at the right edge.
        expect(
          find.text(_action),
          findsOneWidget,
          reason: 'the header pill; the words in the line are not a widget',
        );
        final pill = tester.getRect(find.byType(WardChip));
        expect(pill.right, closeTo(right, 0.01));
        expect(pill.left, greaterThanOrEqualTo(left - 0.01));
        expect(
          ParagraphLine.of(tester, section, _title).rect.left,
          closeTo(left, 0.01),
        );
      });
    }

    for (final b in _before) {
      testWidgets('where the sentence fits, the picture is the one before the '
          'fix (${b.width} px, text size x${b.scale})', (tester) async {
        await pump(tester, b.width, b.scale, capped: false);
        expect(tester.takeException(), isNull);
        final l = line(tester);
        expect(l.lines(_sentence), 1);
        _expectRect(l.oneLineBox(_lead), b.lead, 'lead');
        _expectRect(l.oneLineBox(_action), b.action, 'action');
        _expectRect(l.oneLineBox(_tail), b.tail, 'tail');
        // The title's own box is now as wide as the free space; its box at
        // its own width is where the old title sat.
        _expectRect(
          ParagraphLine.of(tester, section, _title).naturalRect,
          b.title,
          'title',
        );
        _expectRect(tester.getRect(find.byType(WardChip)), b.pill, 'pill');
        final box = paddedBox(tester);
        expect(box.left, closeTo(b.boxLeft, 0.011));
        expect(box.top, closeTo(b.boxTop, 0.011));
        expect(box.bottom, closeTo(b.boxBottom, 0.011));
        expect(box.right, lessThanOrEqualTo(edges(tester).$2 + 0.01));
      });
    }

    testWidgets('the words keep their look: dim text, the action in the accent '
        'colour and extra bold, one size, one family', (tester) async {
      await pump(tester, 360, 1.0);
      final l = line(tester);
      final action = l.styleOf(_action);
      expect(action.color, AppColors.accent);
      expect(action.fontWeight, FontWeight.w800);
      expect(action.fontSize, AppTypography.bodySm.fontSize);
      expect(action.fontFamily, AppTypography.bodySm.fontFamily);
      for (final part in const [_lead, _tail]) {
        final s = l.styleOf(part);
        expect(s.color, AppColors.textDim, reason: part);
        expect(s.fontWeight, AppTypography.bodySm.fontWeight, reason: part);
        expect(s.fontSize, AppTypography.bodySm.fontSize, reason: part);
        expect(s.fontFamily, AppTypography.bodySm.fontFamily, reason: part);
      }
    });

    testWidgets('it wraps only when it must: one line at 800 px with no cap, '
        'more than one at 320 px', (tester) async {
      await pump(tester, 800, 1.0, capped: false);
      expect(tester.takeException(), isNull);
      final oneLine = line(tester).rect.height;
      expect(line(tester).lines(_sentence), 1);

      await pump(tester, 320, 1.0);
      expect(tester.takeException(), isNull);
      expect(line(tester).lines(_sentence), greaterThan(1));
      expect(line(tester).rect.height, greaterThan(oneLine + 1));
    });

    // The tap area of words in a sentence is their GLYPHS' box (the font's
    // ascent to descent). In DM Sans with no line-height multiplier (hhea
    // 992 / -310 / 0, `bodySm` has no `height`) that is the whole 15.6 px
    // line, the box the old `Text` had; in the test font it is 12 of the
    // line's 17 px, so the top and bottom taps are taken on the glyphs' box.
    testWidgets('a tap on the words in the line opens the add-food sheet, at '
        'the narrow width too: the middle, both ends, the top and the bottom '
        'of the words', (tester) async {
      for (final at in const [
        'middle',
        'first glyph',
        'last glyph',
        'top',
        'bottom',
      ]) {
        await pump(tester, 320, 1.3);
        expect(line(tester).lines(_action), 1);
        final box = line(tester).glyphBoxes(_action).single;
        final point = switch (at) {
          'first glyph' => box.centerLeft + const Offset(2, 0),
          'last glyph' => box.centerRight - const Offset(2, 0),
          'top' => box.topCenter + const Offset(0, 1),
          'bottom' => box.bottomCenter - const Offset(0, 1),
          _ => box.center,
        };
        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(find.text('Add Custom Food'), findsOneWidget, reason: at);
        expect(tester.takeException(), isNull, reason: at);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a tap on the dim words on either side does nothing (the tap '
        'target is the action, as before)', (tester) async {
      await pump(tester, 800, 1.0, capped: false);
      final l = line(tester);
      for (final part in const [_lead, _tail]) {
        await tester.tapAt(l.box(part).center);
        await tester.pumpAndSettle();
        expect(find.text('Add Custom Food'), findsNothing, reason: part);
      }
    });

    testWidgets('the header pill opens the add-food sheet', (tester) async {
      await pump(tester, 320, 1.3);
      await tester.tap(find.byType(WardChip));
      await tester.pumpAndSettle();
      expect(find.text('Add Custom Food'), findsOneWidget);
    });
  });
}
