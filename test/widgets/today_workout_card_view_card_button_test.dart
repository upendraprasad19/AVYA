// History: 2026-09-14 (diagnose e2a917) the completed-state "VIEW CARD →"
// OutlinedButton wrapped inside its pill on a squeezed width; it was capped to
// one line with an ellipsis. 2026-12-08 (diagnose 60e11c, founder observation
// on the web app) that ellipsis read "VIE…" in a narrow card. Founder decision:
// DONE itself is the button that opens the workout card, with a short VIEW
// CARD line under it; the side-by-side button is gone. The same diagnose makes
// the minutes optional: a DONE day with no recorded time prints no "0 MIN".
// 2026-12-09 (diagnose 9b4d3e, founder on the same screen): the line under the
// chip still read as a second row. DONE and VIEW CARD are now ONE gold pill,
// one row (a larger DONE, a smaller VIEW CARD), the same pill START uses.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';

/// The card's own floor rule, through its test seam.
bool debugViewCardFits(
  double w,
  double h,
  double done,
  double view,
  double rowH,
) => debugTodayCardViewCardFits(
  availableWidth: w,
  availableHeight: h,
  doneWidth: done,
  viewWidth: view,
  rowHeight: rowH,
);

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  VoidCallback? onViewCard,
  int? durationMin = 45,
  int exerciseCount = 3,
  bool isDone = true,
  bool isInProgress = false,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          // Scrolls, so a card taller than the 600 px test screen (big text on a
          // narrow card) is measured, not clipped by the harness.
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: TodayWorkoutCard(
                  workoutName: 'LEGS',
                  onStart: () {},
                  isDone: isDone,
                  isInProgress: isInProgress,
                  durationMin: durationMin,
                  exerciseCount: exerciseCount,
                  onViewCard: onViewCard,
                  bestLift: 'Leg Extension 45kg',
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _done = find.byKey(const ValueKey('today_done_view_card'));

void main() {
  testWidgets('DONE is the button: a tap on the pill opens the workout card', (
    tester,
  ) async {
    var opened = 0;
    await _pump(tester, width: 520, onViewCard: () => opened++);
    expect(tester.takeException(), isNull);
    expect(
      find.byType(OutlinedButton),
      findsNothing,
      reason: 'the side-by-side VIEW CARD button is gone',
    );

    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    // The VIEW CARD part is part of the same target.
    await tester.tap(find.text('VIEW CARD →'));
    await tester.pumpAndSettle();
    expect(opened, 2);
  });

  // The test font (Ahem) is wider than JetBrains Mono, so the widths below are
  // chosen by the SAME rule the card uses (`_DoneLabel.viewCardFits`) with the
  // test font: 520 and 460 px hold VIEW CARD at a scale of 0.8 or more; 340,
  // 300 and 200 px do not.
  testWidgets(
    'DONE and VIEW CARD are one button on ONE row, drawn at 0.8x or larger',
    (tester) async {
      for (final width in [520.0, 460.0]) {
        await _pump(tester, width: width, onViewCard: () {});
        expect(tester.takeException(), isNull, reason: 'overflow at $width');
        final line = find.text('VIEW CARD →');
        final word = find.text('DONE');
        expect(line, findsOneWidget, reason: 'drawn at $width');
        final pill = tester.getRect(_done);
        expect(pill.contains(tester.getRect(word).center), isTrue);
        expect(
          pill.contains(tester.getRect(line).center),
          isTrue,
          reason: 'VIEW CARD is INSIDE the button at $width',
        );
        expect(
          (tester.getCenter(line).dy - tester.getCenter(word).dy).abs(),
          lessThan(4),
          reason: 'one row, not two, at $width',
        );
        expect(
          tester.getRect(line).left,
          greaterThan(tester.getRect(word).right - 0.01),
          reason: 'beside DONE, not over it',
        );
        final para = tester.renderObject<RenderParagraph>(line);
        expect(para.didExceedMaxLines, isFalse, reason: 'cut at $width');
        expect(
          tester.getRect(line).right,
          lessThanOrEqualTo(pill.right + 0.01),
          reason: 'inside the pill at $width',
        );
        // The effective scale of the row (the FittedBox) is never below 0.8:
        // VIEW CARD is not drawn as specks.
        final fb = find.descendant(of: _done, matching: find.byType(FittedBox));
        final natural = tester
            .getSize(find.descendant(of: fb, matching: find.byType(Row)))
            .width;
        final box = tester.getSize(fb).width;
        expect(
          natural > box ? box / natural : 1.0,
          greaterThanOrEqualTo(0.8),
          reason: 'text shrunk too far at $width',
        );
      }
    },
  );

  testWidgets(
    'a pill too narrow for VIEW CARD at 0.8x keeps DONE, drops VIEW CARD, '
    'and is still the button',
    (tester) async {
      final handle = tester.ensureSemantics();
      for (final width in [340.0, 300.0, 200.0]) {
        var opened = 0;
        await _pump(tester, width: width, onViewCard: () => opened++);
        expect(tester.takeException(), isNull, reason: 'overflow at $width');
        expect(find.text('VIEW CARD →'), findsNothing, reason: 'at $width');
        expect(find.text('DONE'), findsOneWidget);
        // The whole pill still opens the card, and a reader still hears it.
        await tester.tapAt(tester.getTopLeft(_done) + const Offset(3, 3));
        await tester.pumpAndSettle();
        expect(opened, 1, reason: 'pill edge at $width');
        expect(
          find.bySemanticsLabel('Done. View workout card'),
          findsOneWidget,
        );
      }
      handle.dispose();
    },
  );

  testWidgets(
    'a larger OS text size drops VIEW CARD at a width that holds it at '
    'normal size (the floor counts the text scale)',
    (tester) async {
      await _pump(tester, width: 520, onViewCard: () {});
      expect(find.text('VIEW CARD →'), findsOneWidget, reason: 'normal size');
      await _pump(tester, width: 520, onViewCard: () {}, textScale: 2.0);
      expect(tester.takeException(), isNull);
      expect(find.text('VIEW CARD →'), findsNothing, reason: 'text x2');
      expect(find.text('DONE'), findsOneWidget);
    },
  );

  testWidgets('the whole pill is the tap target: its corners open the card', (
    tester,
  ) async {
    var opened = 0;
    await _pump(tester, width: 520, onViewCard: () => opened++);
    final r = tester.getRect(_done);
    for (final p in [
      r.topLeft + const Offset(3, 3),
      r.bottomRight - const Offset(3, 3),
      r.centerLeft + const Offset(3, 0),
      r.centerRight - const Offset(3, 0),
    ]) {
      await tester.tapAt(p);
      await tester.pumpAndSettle();
    }
    expect(opened, 4);
  });

  test(
    'source pin (presence only): the build measures with the tested function',
    () {
      // The widget tests run in the test font, which cannot see this call.
      final src = File(
        'lib/features/home/widgets/today_workout_card.dart',
      ).readAsStringSync();
      expect(src, contains('doneWidth: doneLabelWidth(word.width)'));
    },
  );

  testWidgets('the check mark is an icon, never the font-less glyph', (
    tester,
  ) async {
    await _pump(tester, width: 520, onViewCard: () {});
    expect(
      find.descendant(of: _done, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    expect(
      find.textContaining('✓'),
      findsNothing,
      reason: 'JetBrains Mono has no ✓; the browser fell back to another font',
    );
  });

  testWidgets('DONE is the larger word, VIEW CARD the smaller', (tester) async {
    await _pump(tester, width: 520, onViewCard: () {});
    final done = tester.widget<Text>(find.text('DONE')).style!.fontSize!;
    final view = tester.widget<Text>(find.text('VIEW CARD →')).style!.fontSize!;
    expect(done, greaterThan(view));
  });

  test(
    'the 0.8 floor: width, height, the smaller ratio counts, no limit fits',
    () {
      // natural width = 100 + 6 + 94 = 200; row height 20.
      expect(
        debugViewCardFits(160, 18, 100, 94, 20),
        isTrue,
        reason: 'exactly 0.8 wide, 0.9 high',
      );
      expect(
        debugViewCardFits(159.9, 18, 100, 94, 20),
        isFalse,
        reason: 'just under 0.8 wide',
      );
      expect(
        debugViewCardFits(400, 16, 100, 94, 20),
        isTrue,
        reason: 'exactly 0.8 high',
      );
      expect(
        debugViewCardFits(400, 15.9, 100, 94, 20),
        isFalse,
        reason: 'wide enough, but just under 0.8 high (large text)',
      );
      expect(debugViewCardFits(200, 18, 100, 94, 20), isTrue);
      expect(
        debugViewCardFits(double.infinity, double.infinity, 100, 94, 20),
        isTrue,
      );
    },
  );

  // The founder's web screenshot (2026-12-09): the DONE pill was 130 px wide,
  // so 114 px inside its 8 px padding, and VIEW CARD was missing. The test
  // font (Ahem) cannot say what the real font does, so this pins the
  // arithmetic with the REAL font's metrics: every JetBrains Mono letter and
  // the arrow are exactly 0.6 em wide (read from the font file), the check is
  // a 13 px icon, and a 12 px line is about 15.8 px high.
  test('the real font at the founder\'s 130 px pill: VIEW CARD is drawn', () {
    expect(
      AppTypography.mono.fontFamily,
      contains('JetBrainsMono'),
      reason: 'the 0.6 em widths below are JetBrains Mono\'s',
    );
    const em = 0.6;
    final done = debugTodayCardDoneLabelWidth(
      4 * (em * 12 + 1.2),
    ); // icon, gap, "DONE"
    const view = 11 * (em * 9 + 0.6); // "VIEW CARD →"
    const rowHeight = 12 * 1.32;
    // 114 px inside the pill (the founder's 130 px pill).
    expect(
      debugViewCardFits(114, 18, done, view, rowHeight),
      isTrue,
      reason:
          'natural ${done + 6 + view} px in 114 px is a scale of '
          '${114 / (done + 6 + view)}',
    );
    // Natural width 122.6 px; 0.8 of that is 98.1 px inside, a 114.1 px pill.
    expect(debugViewCardFits(116 - 16, 18, done, view, rowHeight), isTrue);
    expect(debugViewCardFits(112 - 16, 18, done, view, rowHeight), isFalse);
  });

  testWidgets(
    'large text on a WIDE card: the row is too tall for the fixed pill, so '
    'VIEW CARD is dropped (the floor counts the height)',
    (tester) async {
      // 1200 px: width is no limit even at text x2 (Ahem natural width 381 px).
      await _pump(tester, width: 1200, onViewCard: () {});
      expect(find.text('VIEW CARD →'), findsOneWidget, reason: 'normal size');
      await _pump(tester, width: 1200, onViewCard: () {}, textScale: 2.0);
      expect(tester.takeException(), isNull);
      expect(
        find.text('VIEW CARD →'),
        findsNothing,
        reason: 'text x2: a 24 px row in an 18 px pill',
      );
    },
  );

  testWidgets(
    'a narrow card at x3 text: plain DONE, no overflow, still a button',
    (tester) async {
      var opened = 0;
      await _pump(
        tester,
        width: 260,
        onViewCard: () => opened++,
        textScale: 3.0,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('VIEW CARD →'), findsNothing);
      expect(find.text('DONE'), findsOneWidget);
      await tester.tapAt(tester.getCenter(_done));
      await tester.pumpAndSettle();
      expect(opened, 1);
    },
  );

  testWidgets('the DONE pill and the START / RESUME pill match: width, height, '
      'corner, fill, at every width and text size', (tester) async {
    for (final scale in [1.0, 2.0, 3.0]) {
      for (final width in [520.0, 300.0]) {
        Future<(Rect, BoxDecoration)> pillOf({
          required bool isDone,
          bool inProgress = false,
        }) async {
          await _pump(
            tester,
            width: width,
            isDone: isDone,
            isInProgress: inProgress,
            onViewCard: () {},
            textScale: scale,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'overflow at $width x$scale (done=$isDone)',
          );
          final key = isDone
              ? _done
              : find.byKey(const ValueKey('today_start_pill'));
          final box =
              tester
                      .widget<Container>(
                        find.descendant(
                          of: key,
                          matching: find.byType(Container),
                        ),
                      )
                      .decoration!
                  as BoxDecoration;
          return (tester.getRect(key), box);
        }

        final start = await pillOf(isDone: false);
        final resume = await pillOf(isDone: false, inProgress: true);
        final done = await pillOf(isDone: true);
        for (final other in [resume, done]) {
          expect(
            other.$1.width,
            start.$1.width,
            reason: 'width at $width x$scale',
          );
          expect(
            other.$1.height,
            start.$1.height,
            reason: 'height at $width x$scale',
          );
          expect(other.$2.color, start.$2.color);
          expect(other.$2.borderRadius, start.$2.borderRadius);
        }
      }
    }
  });

  testWidgets('one screen-reader button: "Done. View workout card"', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    await _pump(tester, width: 400, onViewCard: () => opened++);
    final node = tester.getSemantics(
      find.bySemanticsLabel('Done. View workout card'),
    );
    expect(node.flagsCollection.isButton, isTrue);
    tester.semantics.tap(find.semantics.byLabel('Done. View workout card'));
    await tester.pumpAndSettle();
    expect(
      opened,
      1,
      reason: 'the declared action is the only way a reader reaches it',
    );
    handle.dispose();
  });

  testWidgets(
    'with no workout card to open: a plain chip, no line, no button',
    (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, width: 400, onViewCard: null);
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('VIEW CARD →'), findsNothing);
      final node = tester.getSemantics(find.bySemanticsLabel('Done'));
      expect(node.flagsCollection.isButton, isFalse);
      await tester.tap(find.text('DONE'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      handle.dispose();
    },
  );

  group('the DONE numbers (60e11c)', () {
    testWidgets('minutes and count', (tester) async {
      await _pump(tester, width: 400, onViewCard: () {});
      expect(find.text('⏱ 45 MIN'), findsOneWidget);
      expect(find.text('3 EX'), findsOneWidget);
      expect(find.text('·'), findsOneWidget);
    });

    testWidgets('no recorded time: the count alone, never "0 MIN"', (
      tester,
    ) async {
      await _pump(tester, width: 400, onViewCard: () {}, durationMin: null);
      expect(find.textContaining('MIN'), findsNothing);
      expect(find.text('·'), findsNothing);
      expect(find.text('3 EX'), findsOneWidget);
    });

    testWidgets('a recorded time and no count: the minutes alone', (
      tester,
    ) async {
      await _pump(tester, width: 400, onViewCard: () {}, exerciseCount: 0);
      expect(find.text('⏱ 45 MIN'), findsOneWidget);
      expect(find.textContaining(' EX'), findsNothing);
      expect(find.text('·'), findsNothing);
    });

    testWidgets('neither: no meta row', (tester) async {
      await _pump(
        tester,
        width: 400,
        onViewCard: () {},
        durationMin: null,
        exerciseCount: 0,
      );
      expect(find.textContaining('MIN'), findsNothing);
      expect(find.textContaining(' EX'), findsNothing);
    });

    testWidgets('a planned day is unchanged: minutes and count, START', (
      tester,
    ) async {
      await _pump(
        tester,
        width: 400,
        isDone: false,
        durationMin: 55,
        exerciseCount: 6,
      );
      expect(find.text('⏱ 55 MIN'), findsOneWidget);
      expect(find.text('6 EX'), findsOneWidget);
      expect(find.text('DONE'), findsNothing);
    });
  });
}
