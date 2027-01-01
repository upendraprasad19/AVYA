// A title in a narrow box is never broken inside a word: Home's card said
// "RECOVER" and, under it, "Y" on a phone 360 wide (OI-773).
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/widgets/today_workout_card.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_action_row.dart';
import 'package:icanbefitter/features/train/widgets/day_swap_row_trailing.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_whole_words.dart';

/// The words of [text] that stand on more than one line.
List<String> _broken(WidgetTester tester, String text) {
  final p = tester.renderObject<RenderParagraph>(find.text(text));
  final out = <String>[];
  var at = 0;
  for (final word in text.split(' ')) {
    final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: at, extentOffset: at + word.length));
    if ({for (final b in boxes) b.top.round()}.length > 1) out.add(word);
    at += word.length + 1;
  }
  return out;
}

int _lines(WidgetTester tester, String text) => {
      for (final b in tester
          .renderObject<RenderParagraph>(find.text(text))
          .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: text.length)))
        b.top.round()
    }.length;

Future<void> _pump(WidgetTester tester, Widget child, {double width = 120}) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ));

Widget _title(String text) => WardWholeWords(
    child: Text(text, maxLines: 2, style: const TextStyle(fontSize: 24, height: 1, letterSpacing: 0)));

void main() {
  // The test font draws every letter as wide as it is high.
  testWidgets('a word wider than the box shrinks as a whole', (tester) async {
    await _pump(tester, _title('RECOVERY'));
    expect(_lines(tester, 'RECOVERY'), 1);
    final box = tester.getRect(find.byType(WardWholeWords));
    expect(box.width, closeTo(120, 0.1));
    expect(box.height, closeTo(24 * 120 / 192, 0.1));
    expect(tester.getRect(find.text('RECOVERY')).right, closeTo(120, 0.1),
        reason: 'drawn inside the box');
  });

  testWidgets('it still breaks between words, and what fits keeps its size',
      (tester) async {
    await _pump(tester, _title('SHOULDERS & ARMS'));
    expect(_broken(tester, 'SHOULDERS & ARMS'), isEmpty);
    expect(_lines(tester, 'SHOULDERS & ARMS'), 2);
    await _pump(tester, _title('LEG DAY'));
    expect(_lines(tester, 'LEG DAY'), 2);
    expect(tester.getSize(find.byType(WardWholeWords)).height, 48);
  });

  testWidgets('inside an IntrinsicHeight, and a tap lands on it',
      (tester) async {
    var taps = 0;
    await _pump(
        tester,
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: GestureDetector(
                  onTap: () => taps++, child: _title('SHOULDERS & ARMS')),
            ),
          ]),
        ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(WardWholeWords)).height,
        closeTo(48 * 120 / 216, 0.1));
    await tester.tapAt(const Offset(110, 5));
    expect(taps, 1);
  });

  testWidgets('what is tapped is what is drawn', (tester) async {
    // Two words of a shrunk text, each with its own tap: the second line is
    // drawn at half its place.
    final taps = <String>[];
    TapGestureRecognizer on(String w) {
      final r = TapGestureRecognizer()..onTap = () => taps.add(w);
      addTearDown(r.dispose);
      return r;
    }

    await _pump(
        tester,
        WardWholeWords(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: 'ABCDEFGHIJ ', recognizer: on('first')),
              TextSpan(text: 'KLMNOPQRST', recognizer: on('second')),
            ]),
            style: const TextStyle(fontSize: 24, height: 1, letterSpacing: 0),
          ),
        ));
    // 240 wide in 120: each line is 12 high.
    await tester.tapAt(const Offset(60, 6));
    await tester.tapAt(const Offset(60, 18));
    expect(taps, ['first', 'second']);
  });

  testWidgets('it stands on the line of the text beside it', (tester) async {
    await _pump(
        tester,
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            SizedBox(width: 96, child: _title('RECOVERY')),
            const Text('A', style: TextStyle(fontSize: 12, height: 1, letterSpacing: 0)),
          ],
        ));
    // Half its size is the size of its neighbour: both begin at the same height.
    expect(tester.getRect(find.text('RECOVERY')).top,
        closeTo(tester.getRect(find.text('A')).top, 0.6));
    // Before it is laid out, too.
    final box = tester.renderObject<RenderBox>(find.byType(WardWholeWords));
    double dry(double width) => box.getDryBaseline(
        BoxConstraints(maxWidth: width), TextBaseline.alphabetic)!;
    expect(dry(96), closeTo(dry(400) / 2, 0.1));
    expect(box.getDryLayout(const BoxConstraints(maxWidth: 96)), box.size);
  });

  testWidgets('no width between two whole numbers breaks the word',
      (tester) async {
    // A size whose letters are no whole number wide either.
    const word = WardWholeWords(
        child: Text('RECOVERY',
            maxLines: 2,
            style: TextStyle(fontSize: 23.7, height: 1, letterSpacing: 0.13)));
    // Up to the width at which it no longer shrinks.
    for (var w = 96.0; w < 200; w += 0.37) {
      await _pump(tester, word, width: w);
      expect(_lines(tester, 'RECOVERY'), 1, reason: '$w');
    }
  });

  testWidgets('a word of fifty letters is not shrunk out of sight', (tester) async {
    await _pump(tester, _title('A' * 50));
    expect(tester.getSize(find.byType(WardWholeWords)).height, 24,
        reason: 'two lines at half the size');
  });

  testWidgets('a centred title is centred in a box of a fixed width',
      (tester) async {
    await _pump(
        tester,
        const WardWholeWords(
            child: Text('HI',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, height: 1, letterSpacing: 0))));
    expect(tester.getRect(find.text('HI')).width, 120);
  });

  testWidgets("Home's card on a phone 360 wide", (tester) async {
    for (final name in ['RECOVERY', 'SHOULDERS & ARMS', 'FULL BODY + CORE']) {
      await _pump(tester, TodayWorkoutCard(workoutName: name, onStart: () {}),
          width: 316);
      expect(_broken(tester, name), isEmpty, reason: name);
    }
    tester.takeException(); // OI-768: the START button, one pixel
  });

  testWidgets('the two buttons above the meals, and a session of the week',
      (tester) async {
    await _pump(tester, LogActionRow(onLogFood: () {}, onLogHydration: () {}),
        width: 316);
    final p = tester.renderObject<RenderParagraph>(find.text('LOG HYDRATION'));
    expect(p.didExceedMaxLines, isFalse);
    expect(tester.getRect(find.text('LOG HYDRATION')).right, lessThan(316));

    await _pump(
        tester,
        const DaySwapNameCell(
            name: 'FULL BODY + CORE',
            style: TextStyle(fontSize: 14),
            date: null),
        width: 150);
    expect(_lines(tester, 'FULL BODY + CORE'), 2);
  });
}
