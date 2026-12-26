// OI-714 (diagnose 4d9a2f): the three "own items" sections (YOUR FOODS on
// Nutrition, YOUR EXERCISES and MY TEMPLATES on Train) each typed the same
// header `Row` and the same one-sentence `Row` of three `Text`s, and all
// three ran off the right edge of a narrow phone. They now call ONE shared
// header and ONE shared hint (`lib/shared/widgets/own_items_section.dart`).
//
// SOURCE PINS, PRESENCE ONLY (root CLAUDE.md 4.4 rule 21): this file proves
// each section CALLS the shared parts with its own words and its own action,
// and holds no `Row` of its own for them. That the shared parts wrap, keep
// the tap and draw the old picture is proven by behaviour:
// `test/widgets/own_items_section_test.dart` (the parts alone),
// `test/contracts/your_foods_empty_line_no_overflow_test.dart` (the real
// Nutrition section) and
// `test/contracts/train_own_items_empty_lines_no_overflow_test.dart` (the
// real Train screen).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

String _collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String _read(String path) => stripDartComments(File(path).readAsStringSync());

/// The whole text of the one call of [name] in [src], brackets balanced.
String _call(String src, String name) {
  final starts = RegExp('\\b$name\\(').allMatches(src).toList();
  expect(starts, hasLength(1), reason: '$name( is called exactly once');
  var depth = 0;
  for (var i = starts.single.end - 1; i < src.length; i++) {
    final c = src[i];
    if (c == '(') depth++;
    if (c == ')') {
      depth--;
      if (depth == 0) {
        return _collapse(src.substring(starts.single.start, i + 1));
      }
    }
  }
  fail('$name( is never closed');
}

int _count(String src, String needle) => needle.allMatches(src).length;

const _sections = <({String path, int rows, String header, String hint})>[
  (
    path: 'lib/features/nutrition/widgets/your_foods_section.dart',
    rows: 0,
    header:
        "OwnItemsHeader( title: 'YOUR FOODS', actionLabel: '+ ADD CUSTOM', "
        'onAction: () => showCustomFoodSheet(context), )',
    hint:
        "OwnItemsEmptyHint( lead: 'No custom foods yet — tap ', "
        "action: '+ ADD CUSTOM', tail: ' to add one.', "
        'onAction: () => showCustomFoodSheet(context), )',
  ),
  (
    path: 'lib/features/train/screens/train/your_exercises_section.dart',
    rows: 0,
    header:
        "OwnItemsHeader( title: 'YOUR EXERCISES', actionLabel: '+ CREATE', "
        'onAction: () => _openCreateCustomExerciseSheet(context), )',
    hint:
        "OwnItemsEmptyHint( lead: 'No custom exercises yet — tap ', "
        "action: '+ CREATE', tail: ' to add one.', "
        'onAction: () => _openCreateCustomExerciseSheet(context), )',
  ),
  (
    path: 'lib/features/train/screens/train/templates_section.dart',
    // The template CARD's own row, in the `else` branch: not a sentence.
    rows: 1,
    header:
        "OwnItemsHeader( title: 'MY TEMPLATES', actionLabel: '+ CREATE', "
        "onAction: () => context.go('/train/template-builder'), )",
    hint:
        "OwnItemsEmptyHint( lead: 'No templates yet — tap ', "
        "action: '+ CREATE', tail: ' to build one.', "
        "onAction: () => context.go('/train/template-builder'), )",
  ),
];

void main() {
  for (final s in _sections) {
    final name = s.path.split('/').last;
    group(name, () {
      late String src;
      setUpAll(() => src = _read(s.path));

      test(
        'calls the shared header once, with its own title, pill and action',
        () {
          expect(_call(src, 'OwnItemsHeader'), s.header);
        },
      );

      test('calls the shared hint once, with its own sentence and action', () {
        expect(_call(src, 'OwnItemsEmptyHint'), s.hint);
      });

      test('keeps no row of its own for the header or the sentence', () {
        expect(
          _count(src, 'Row('),
          s.rows,
          reason:
              'a sentence in a Row cannot wrap; the header Row lives in '
              'the shared file',
        );
        for (final banned in const ['Spacer(', 'Wrap(', 'Flex(']) {
          expect(_count(src, banned), 0, reason: banned);
        }
        if (s.rows == 1) {
          // The one row left is the template card's, after the `else`.
          expect(src.indexOf('Row('), greaterThan(src.indexOf('else')));
          expect(src.indexOf('Row('), greaterThan(src.indexOf('WardCard(')));
        }
      });

      test('the words of the sentence are typed once, as arguments of the '
          'hint', () {
        final hint = _call(src, 'OwnItemsEmptyHint');
        for (final m in RegExp(r"(lead|tail): '([^']+)'").allMatches(hint)) {
          expect(_count(src, m.group(2)!), 1, reason: m.group(2));
        }
        expect(_count(src, 'TapGestureRecognizer'), 0);
        expect(_count(src, 'Text.rich'), 0);
      });
    });
  }

  group('own_items_section.dart', () {
    const shared = 'lib/shared/widgets/own_items_section.dart';

    test('is the only file under lib/ that declares the two parts', () {
      final declaring = <String, List<String>>{
        'class OwnItemsHeader ': [],
        'class OwnItemsEmptyHint ': [],
      };
      for (final f
          in Directory('lib')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        for (final decl in declaring.keys) {
          if (src.contains(decl)) declaring[decl]!.add(f.path);
        }
      }
      expect(declaring['class OwnItemsHeader '], [shared]);
      expect(declaring['class OwnItemsEmptyHint '], [shared]);
    });

    test('exactly the three sections call them', () {
      final callers = <String>[];
      for (final f
          in Directory('lib')
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart') && f.path != shared)) {
        final src = stripDartComments(f.readAsStringSync());
        if (src.contains('OwnItemsHeader(') ||
            src.contains('OwnItemsEmptyHint(')) {
          callers.add(f.path);
        }
      }
      expect(callers.toSet(), {for (final s in _sections) s.path});
    });

    test(
      'draws the action as text in the sentence, never as a widget in it',
      () {
        final src = _read(shared);
        // A WidgetSpan child is scaled by the system text size, and a Text in
        // it scales again: the action would be drawn at the scale squared.
        expect(_count(src, 'WidgetSpan'), 0);
        expect(_count(src, 'Text.rich('), 1);
        expect(_count(src, 'TapGestureRecognizer('), 1);
        expect(_count(src, '_tap.dispose()'), 1);
        // The no-break space is built from its code point, never typed.
        expect(_count(src, 'String.fromCharCode(0xA0)'), 1);
        expect(
          File(shared).readAsStringSync().contains(String.fromCharCode(0xA0)),
          isFalse,
          reason: 'no invisible character in the source file',
        );
      },
    );
  });
}
