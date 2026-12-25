// OI-714 (diagnose 4d9a2f): the two shared parts of an "own items" section,
// `OwnItemsEmptyHint` and `OwnItemsHeader`, pumped alone with the strings of
// each of the three sections that use them (YOUR FOODS, YOUR EXERCISES, MY
// TEMPLATES).
//
// THE SAME PICTURE AS BEFORE. This file keeps the OLD construction as a
// reference: the `Row` of three `Text`s and the header `Row` with a `Spacer`,
// exactly as the three sections typed them. Where the sentence fits one line,
// the new parts must draw every piece where the old `Row` drew it, in the
// same style, with the system Bold-text setting off and on.
//
// THE TEST FONT. Every glyph is a square of the font size and the font has
// one weight, so a weight is checked on the resolved STYLE, not on a width.
// 276 px and 316 px are the line's width on a 320 dp and a 360 dp phone.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/own_items_section.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/paragraph_line.dart';

typedef _Strings = ({
  String name,
  String title,
  String lead,
  String action,
  String tail,
});

const List<_Strings> _sections = [
  (
    name: 'YOUR FOODS',
    title: 'YOUR FOODS',
    lead: 'No custom foods yet — tap ',
    action: '+ ADD CUSTOM',
    tail: ' to add one.',
  ),
  (
    name: 'YOUR EXERCISES',
    title: 'YOUR EXERCISES',
    lead: 'No custom exercises yet — tap ',
    action: '+ CREATE',
    tail: ' to add one.',
  ),
  (
    name: 'MY TEMPLATES',
    title: 'MY TEMPLATES',
    lead: 'No templates yet — tap ',
    action: '+ CREATE',
    tail: ' to build one.',
  ),
];

String _sentence(_Strings s) => '${s.lead}${s.action}${s.tail}';

const _refLead = Key('ref_lead');
const _refAction = Key('ref_action');
const _refTail = Key('ref_tail');
const _refTitle = Key('ref_title');
const _refHint = Key('ref_hint');
const _hintKey = Key('hint');

/// The hint as the three sections typed it before OI-714.
Widget _oldHint(_Strings s, VoidCallback onTap) => Padding(
  key: _refHint,
  padding: const EdgeInsets.only(top: 4, bottom: 8),
  child: Row(
    children: [
      Text(
        s.lead,
        key: _refLead,
        style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
      ),
      GestureDetector(
        onTap: onTap,
        child: Text(
          s.action,
          key: _refAction,
          style: AppTypography.bodySm.copyWith(
            color: AppColors.accent,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      Text(
        s.tail,
        key: _refTail,
        style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
      ),
    ],
  ),
);

/// The header as the three sections typed it before OI-714.
Widget _oldHeader(_Strings s) => Row(
  children: [
    Text(
      s.title,
      key: _refTitle,
      style: AppTypography.mono.copyWith(
        color: AppColors.textMute,
        letterSpacing: 2,
      ),
    ),
    const Spacer(),
    GestureDetector(
      onTap: () {},
      child: WardChip(label: s.action, tone: WardChipTone.gold),
    ),
  ],
);

/// Pumps [child] at the top left of the screen in a box [width] px wide.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required double width,
  double scale = 1.0,
  bool bold = false,
}) async {
  tester.view.physicalSize = const Size(2400, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale), boldText: bold),
        child: app!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
  await tester.pump();
}

Widget _hint(_Strings s, VoidCallback onAction) => OwnItemsEmptyHint(
  key: _hintKey,
  lead: s.lead,
  action: s.action,
  tail: s.tail,
  onAction: onAction,
);

ParagraphLine _line(WidgetTester tester, _Strings s) =>
    ParagraphLine.of(tester, find.byKey(_hintKey), _sentence(s));

/// What a resolved style looks like to the eye.
List<Object?> _look(TextStyle s) => [
  s.color,
  s.fontWeight,
  s.fontSize,
  s.fontFamily,
  s.height,
  s.letterSpacing,
  s.fontStyle,
  s.decoration,
];

TextStyle _styleOfText(WidgetTester tester, Key key) =>
    tester.renderObject<RenderParagraph>(find.byKey(key)).text.style!;

void _expectSameRect(Rect actual, Rect expected, String what) {
  expect(actual.left, closeTo(expected.left, 0.01), reason: '$what: left');
  expect(actual.top, closeTo(expected.top, 0.01), reason: '$what: top');
  expect(actual.right, closeTo(expected.right, 0.01), reason: '$what: right');
  expect(
    actual.bottom,
    closeTo(expected.bottom, 0.01),
    reason: '$what: bottom',
  );
}

void main() {
  testWidgets('typography warmup', (tester) async {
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
              const WardChip(label: 'x', tone: WardChipTone.gold),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  group('OwnItemsEmptyHint', () {
    for (final s in _sections) {
      for (final (scale, bold) in const [
        (1.0, false),
        (1.0, true),
        (1.3, false),
        (1.3, true),
      ]) {
        testWidgets(
          '${s.name}: where it fits one line it is the old Row\'s picture '
          '(text size x$scale, Bold text ${bold ? 'on' : 'off'})',
          (tester) async {
            const width = 1600.0;
            await _pump(
              tester,
              _oldHint(s, () {}),
              width: width,
              scale: scale,
              bold: bold,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: 'the reference fits',
            );
            final oldLead = tester.getRect(find.byKey(_refLead));
            final oldAction = tester.getRect(find.byKey(_refAction));
            final oldTail = tester.getRect(find.byKey(_refTail));
            final oldBox = tester.getRect(find.byKey(_refHint));
            final oldLeadLook = _look(_styleOfText(tester, _refLead));
            final oldActionLook = _look(_styleOfText(tester, _refAction));
            final oldTailLook = _look(_styleOfText(tester, _refTail));

            await _pump(
              tester,
              _hint(s, () {}),
              width: width,
              scale: scale,
              bold: bold,
            );
            expect(tester.takeException(), isNull);
            final line = _line(tester, s);
            expect(line.lines(_sentence(s)), 1);
            _expectSameRect(line.oneLineBox(s.lead), oldLead, 'lead');
            _expectSameRect(line.oneLineBox(s.action), oldAction, 'action');
            _expectSameRect(line.oneLineBox(s.tail), oldTail, 'tail');
            _expectSameRect(
              tester.getRect(find.byKey(_hintKey)),
              oldBox,
              'padded box',
            );
            expect(_look(line.styleOf(s.lead)), oldLeadLook, reason: 'lead');
            expect(
              _look(line.styleOf(s.action)),
              oldActionLook,
              reason: 'action',
            );
            expect(_look(line.styleOf(s.tail)), oldTailLook, reason: 'tail');

            // And the looks are the ones the design names, so that a reference
            // typed wrong cannot make the two agree.
            expect(line.styleOf(s.lead).color, AppColors.textDim);
            expect(line.styleOf(s.action).color, AppColors.accent);
            expect(
              line.styleOf(s.lead).fontWeight,
              bold ? FontWeight.bold : FontWeight.w400,
            );
            expect(
              line.styleOf(s.action).fontWeight,
              bold ? FontWeight.bold : FontWeight.w800,
            );
            expect(line.styleOf(s.action).fontSize, 12);
          },
        );
      }

      for (final width in const [276.0, 316.0]) {
        for (final scale in const [1.0, 1.3, 2.0]) {
          testWidgets(
            '${s.name}: at $width px, text size x$scale it wraps inside '
            'its box, every character drawn, the action whole where it '
            'fits a line',
            (tester) async {
              await _pump(tester, _hint(s, () {}), width: width, scale: scale);
              expect(tester.takeException(), isNull);
              final line = _line(tester, s);
              final sentence = _sentence(s);
              expect(line.lines(sentence), greaterThan(1));
              final glyph = 12 * scale;
              // (A space that ends a wrapped line hangs past the edge and
              // draws nothing: the words are what must be inside.)
              for (final part in [s.lead, s.action, s.tail]) {
                for (final b in line.inkBoxes(part)) {
                  expect(b.left, greaterThanOrEqualTo(-0.01), reason: part);
                  expect(
                    b.right,
                    lessThanOrEqualTo(width + 0.01),
                    reason: part,
                  );
                }
              }
              // Every character of the action is drawn (its boxes add up to
              // its natural width).
              final action = line.boxes(s.action);
              final actionWidth = action.fold<double>(0, (a, b) => a + b.width);
              expect(actionWidth, closeTo(s.action.length * glyph, 1.0));
              if (actionWidth <= width + 0.01) {
                expect(
                  line.lines(s.action),
                  1,
                  reason: '"${s.action}" is not broken across lines',
                );
              } else {
                expect(line.lines(s.action), greaterThan(1));
              }
            },
          );
        }
      }
    }

    testWidgets('ordinary text scaling: a line at x2.0 is twice a line at x1.0 '
        '(never the scale squared)', (tester) async {
      final s = _sections.first;
      await _pump(tester, _hint(s, () {}), width: 1600, scale: 1.0);
      final one = _line(tester, s).box(s.action);
      await _pump(tester, _hint(s, () {}), width: 1600, scale: 2.0);
      final two = _line(tester, s).box(s.action);
      expect(two.height, closeTo(one.height * 2, 0.6));
      expect(two.width, closeTo(one.width * 2, 0.01));
    });

    testWidgets('the cells where ordinary spaces would split the action: it '
        'moves whole to the next line', (tester) async {
      // 368 px (a 412 dp phone): "... tap +" is 27 glyphs, "+ ADD" would be
      // the 31st of 30.6. 386 px (the 430 cap): "+ ADD" fits, "CUSTOM" not.
      final s = _sections.first;
      for (final (width, scale) in const [
        (368.0, 1.0),
        (386.0, 1.0),
        (276.0, 1.3),
      ]) {
        await _pump(tester, _hint(s, () {}), width: width, scale: scale);
        expect(tester.takeException(), isNull);
        final line = _line(tester, s);
        expect(line.lines(s.action), 1, reason: '$width px x$scale');
        // And the lead's last word is on an earlier line than the action.
        expect(
          line.boxes(s.lead).last.top,
          lessThan(line.box(s.action).top - 1),
          reason: '$width px x$scale: the break is BEFORE the action',
        );
      }
    });

    testWidgets('narrower than the action itself: broken by character, no '
        'overflow, nothing lost', (tester) async {
      final s = _sections.first;
      for (final (width, scale) in const [(100.0, 1.0), (276.0, 2.0)]) {
        await _pump(tester, _hint(s, () {}), width: width, scale: scale);
        expect(tester.takeException(), isNull, reason: '$width px x$scale');
        final line = _line(tester, s);
        expect(line.lines(s.action), greaterThan(1));
        final drawn = line
            .boxes(s.action)
            .fold<double>(0, (a, b) => a + b.width);
        expect(drawn, closeTo(s.action.length * 12 * scale, 1.0));
        for (final b in line.inkBoxes(_sentence(s))) {
          expect(b.right, lessThanOrEqualTo(width + 0.01));
        }
      }
    });

    testWidgets('the action is drawn with no-break spaces and read out with '
        'ordinary ones', (tester) async {
      final s = _sections.first;
      await _pump(tester, _hint(s, () {}), width: 1600);
      final span = _line(tester, s).spanOf(s.action);
      expect(span.text, s.action.replaceAll(' ', noBreakSpace));
      expect(span.text, isNot(contains(' ')));
      expect(span.semanticsLabel, s.action);
      expect(span.recognizer, isA<TapGestureRecognizer>());
    });

    testWidgets('no line limit, no cut, left aligned', (tester) async {
      final s = _sections.first;
      await _pump(tester, _hint(s, () {}), width: 276);
      final text = tester.widget<RichText>(
        find.descendant(
          of: find.byKey(_hintKey),
          matching: find.byType(RichText),
        ),
      );
      expect(text.maxLines, isNull);
      expect(text.softWrap, isTrue);
      expect(text.overflow, TextOverflow.clip);
      expect(text.textAlign, TextAlign.start);
    });

    for (final s in _sections) {
      testWidgets('${s.name}: only the action takes the tap, once a tap', (
        tester,
      ) async {
        var taps = 0;
        await _pump(tester, _hint(s, () => taps++), width: 1600);
        final line = _line(tester, s);
        // The tap area is the glyphs' box: in DM Sans the whole line, in the
        // test font 12 of the line's 17 px.
        final action = line.glyphBoxes(s.action).single;
        await tester.tapAt(action.center);
        expect(taps, 1);
        // Both ends of the words, and their top and bottom.
        await tester.tapAt(action.centerLeft + const Offset(2, 0));
        await tester.tapAt(action.centerRight - const Offset(2, 0));
        await tester.tapAt(action.topCenter + const Offset(0, 1));
        await tester.tapAt(action.bottomCenter - const Offset(0, 1));
        expect(taps, 5);
        // The words on either side do nothing.
        await tester.tapAt(line.box(s.lead).center);
        await tester.tapAt(line.box(s.tail).center);
        await tester.tapAt(line.box(s.lead).centerRight - const Offset(8, 0));
        await tester.tapAt(line.box(s.tail).centerLeft + const Offset(8, 0));
        expect(taps, 5);
      });
    }

    testWidgets('a wrapped action takes the tap on each of its pieces', (
      tester,
    ) async {
      final s = _sections.first;
      var taps = 0;
      await _pump(tester, _hint(s, () => taps++), width: 100);
      final pieces = _line(tester, s).boxes(s.action);
      expect(pieces.length, greaterThan(1));
      for (final piece in pieces) {
        await tester.tapAt(piece.center);
      }
      expect(taps, pieces.length);
    });

    testWidgets('a rebuilt parent\'s NEW callback is the one a tap calls', (
      tester,
    ) async {
      final s = _sections.first;
      final calls = <String>[];
      await _pump(tester, _hint(s, () => calls.add('first')), width: 1600);
      await _pump(tester, _hint(s, () => calls.add('second')), width: 1600);
      await tester.tapAt(_line(tester, s).box(s.action).center);
      expect(calls, ['second']);
    });

    testWidgets('ONE recogniser for the life of the hint, disposed with it', (
      tester,
    ) async {
      final s = _sections.first;
      final created = <TapGestureRecognizer>[];
      final disposed = <TapGestureRecognizer>[];
      void listener(ObjectEvent event) {
        final object = event.object;
        if (object is! TapGestureRecognizer) return;
        if (event is ObjectCreated) created.add(object);
        if (event is ObjectDisposed) disposed.add(object);
      }

      FlutterMemoryAllocations.instance.addListener(listener);
      addTearDown(
        () => FlutterMemoryAllocations.instance.removeListener(listener),
      );

      // The hint alone: no header, no button.
      await _pump(tester, _hint(s, () {}), width: 1600);
      final state = tester.state(find.byKey(_hintKey));
      Iterable<TapGestureRecognizer> own(List<TapGestureRecognizer> all) =>
          all.where((r) => identical(r.debugOwner, state));
      expect(own(created), hasLength(1));

      // Three rebuilds: a new callback, a new text size, Bold text.
      await _pump(tester, _hint(s, () {}), width: 1600);
      await _pump(tester, _hint(s, () {}), width: 1600, scale: 1.3);
      await _pump(tester, _hint(s, () {}), width: 1600, bold: true);
      expect(
        tester.state(find.byKey(_hintKey)),
        same(state),
        reason: 'the same hint, rebuilt',
      );
      expect(own(created), hasLength(1), reason: 'not one a build');
      expect(own(disposed), isEmpty);
      final recogniser = own(created).single;
      expect(_line(tester, s).spanOf(s.action).recognizer, same(recogniser));

      await tester.pumpWidget(const SizedBox());
      expect(own(disposed), [same(recogniser)]);
    });

    testWidgets('a screen reader gets the action as one tappable link, named '
        'with ordinary spaces', (tester) async {
      final s = _sections.first;
      final handle = tester.ensureSemantics();
      var taps = 0;
      await _pump(tester, _hint(s, () => taps++), width: 1600);
      final label = RegExp('^${RegExp.escape(s.action)}\$');
      expect(find.semantics.byLabel(label), findsOne);
      final node = find.semantics.byLabel(label).evaluate().single;
      expect(node, isSemantics(isLink: true, hasTapAction: true));
      tester.semantics.tap(find.semantics.byLabel(label));
      await tester.pump();
      expect(taps, 1);
      handle.dispose();
    });
  });

  group('OwnItemsHeader', () {
    Widget header(_Strings s, VoidCallback onAction) => OwnItemsHeader(
      title: s.title,
      actionLabel: s.action,
      onAction: onAction,
    );

    for (final s in _sections) {
      for (final scale in const [1.0, 1.3]) {
        testWidgets(
          '${s.name}: where the title fits it is the old Row\'s picture '
          '(text size x$scale)',
          (tester) async {
            const width = 1600.0;
            await _pump(tester, _oldHeader(s), width: width, scale: scale);
            expect(tester.takeException(), isNull);
            final oldTitle = tester.getRect(find.byKey(_refTitle));
            final oldChip = tester.getRect(find.byType(WardChip));
            final oldRow = tester.getRect(find.byType(Row).first);
            final oldLook = _look(_styleOfText(tester, _refTitle));

            await _pump(tester, header(s, () {}), width: width, scale: scale);
            expect(tester.takeException(), isNull);
            final title = tester.renderObject<RenderParagraph>(
              find.text(s.title),
            );
            // The title's box is now as wide as the free space; its box at its
            // own width is where the old title was.
            final glyphs = ParagraphLine(title).naturalRect;
            _expectSameRect(glyphs, oldTitle, 'title');
            _expectSameRect(
              tester.getRect(find.byType(WardChip)),
              oldChip,
              'pill',
            );
            _expectSameRect(
              tester.getRect(find.byType(OwnItemsHeader)),
              oldRow,
              'header row',
            );
            expect(_look(title.text.style!), oldLook);
            expect(title.text.style!.fontSize, 10);
            expect(title.text.style!.color, AppColors.textMute);
            expect(title.text.style!.letterSpacing, 2);
            // One centre line for the title and the pill.
            expect(glyphs.center.dy, closeTo(oldChip.center.dy, 0.01));
          },
        );
      }

      for (final width in const [276.0, 316.0]) {
        for (final scale in const [1.0, 1.3, 2.0]) {
          testWidgets(
            '${s.name}: at $width px, text size x$scale the pill is whole '
            'at the right edge and the title gives way',
            (tester) async {
              var taps = 0;
              await _pump(
                tester,
                header(s, () => taps++),
                width: width,
                scale: scale,
              );
              expect(tester.takeException(), isNull);
              final chip = tester.getRect(find.byType(WardChip));
              expect(chip.right, closeTo(width, 0.01));
              expect(chip.left, greaterThanOrEqualTo(-0.01));

              // The pill's width is its natural width: it never shrinks.
              await _pump(
                tester,
                Align(
                  alignment: Alignment.topLeft,
                  child: WardChip(label: s.action, tone: WardChipTone.gold),
                ),
                width: 1600,
                scale: scale,
              );
              final natural = tester.getSize(find.byType(WardChip));
              expect(chip.width, closeTo(natural.width, 0.01));
              expect(chip.height, closeTo(natural.height, 0.01));

              await _pump(
                tester,
                header(s, () => taps++),
                width: width,
                scale: scale,
              );
              final title = tester.renderObject<RenderParagraph>(
                find.text(s.title),
              );
              final row = tester.getRect(find.byType(OwnItemsHeader));
              // One line, always: the row is never taller than its taller
              // child on one line.
              expect(title.maxLines, 1);
              expect(title.overflow, TextOverflow.ellipsis);
              expect(
                row.height,
                closeTo(
                  [
                    chip.height,
                    title.size.height,
                  ].reduce((a, b) => a > b ? a : b),
                  0.01,
                ),
              );
              final titleNatural = s.title.length * (10 * scale + 2);
              final room = width - chip.width;
              expect(title.size.width, closeTo(room, 0.01));
              expect(
                title.didExceedMaxLines,
                titleNatural > room + 0.01,
                reason: 'an ellipsis exactly when the title does not fit',
              );

              await tester.tap(find.byType(WardChip));
              expect(taps, 1);
              if (room > 4) {
                await tester.tapAt(Offset(2, row.center.dy));
                expect(taps, 1, reason: 'the title is not a button');
              }
            },
          );
        }
      }
    }
  });

  testWidgets('ownItemsStripHeight is 68 at the normal text size and 114 at double',
      (tester) async {
    Future<double> heightAt(double scale) async {
      late double h;
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Builder(builder: (context) {
          h = ownItemsStripHeight(context);
          return const SizedBox();
        }),
      ));
      return h;
    }

    expect(await heightAt(1.0), 68);
    expect(await heightAt(2.0), 114);
  });
}
