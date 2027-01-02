// The shared number rules (plan docs/plans/number-field-3a.md, slice 3a-0).
// Pure tables: what the formatter accepts or refuses, and what the parser
// reads.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/number_input.dart';

TextEditingValue _v(String t, [int? caret]) => TextEditingValue(
    text: t, selection: TextSelection.collapsed(offset: caret ?? t.length));

/// The formatter's answer to an edit from [from] to [to], at 3.1 limits
/// unless given.
String _edit(String from, String to, {int ints = 3, int decs = 1}) =>
    NumberInputFormatter(maxIntDigits: ints, maxDecimals: decs)
        .formatEditUpdate(_v(from), _v(to))
        .text;

void main() {
  group('NumberInputFormatter: typing', () {
    test('digits and one dot are accepted while typing', () {
      expect(_edit('', '7'), '7');
      expect(_edit('7', '72'), '72');
      expect(_edit('72', '72.'), '72.');
      expect(_edit('72.', '72.5'), '72.5');
      expect(_edit('', '.'), '.');
      expect(_edit('.', '.5'), '.5');
      expect(_edit('72.5', ''), '');
    });

    test('a comma becomes a dot, selection kept', () {
      final out = NumberInputFormatter(maxIntDigits: 3, maxDecimals: 1)
          .formatEditUpdate(_v('72'), _v('72,', 3));
      expect(out.text, '72.');
      expect(out.selection, const TextSelection.collapsed(offset: 3));
      expect(_edit('72', '72,5'), '72.5');
    });

    test('refused edits keep the old value: letters, signs, a second '
        'separator, too many digits', () {
      expect(_edit('72', '72a'), '72');
      expect(_edit('72', '-72'), '72');
      expect(_edit('72.5', '72.5.'), '72.5');
      expect(_edit('72.5', '72.55'), '72.5');
      expect(_edit('725', '7255'), '725');
      expect(_edit('', '72,5 kg'), '');
      expect(_edit('', '1,234.5'), '');
    });

    test('a refused edit keeps the old selection', () {
      final old = TextEditingValue(
          text: '72.5', selection: const TextSelection(baseOffset: 0, extentOffset: 4));
      final out = NumberInputFormatter(maxIntDigits: 3, maxDecimals: 1)
          .formatEditUpdate(old, _v('72.5x'));
      expect(out, old);
    });

    test('no decimals: a dot or comma is refused', () {
      expect(_edit('30', '30.', ints: 4, decs: 0), '30');
      expect(_edit('30', '30,', ints: 4, decs: 0), '30');
      expect(_edit('300', '3000', ints: 4, decs: 0), '3000');
      expect(_edit('3000', '30000', ints: 4, decs: 0), '3000');
    });

    test('a paste is judged like typing: a clean number is taken whole, '
        'anything else is refused (nothing is cut)', () {
      expect(_edit('', '72,5'), '72.5');
      expect(_edit('', '82.37'), '');
      expect(_edit('', '1234.56', ints: 3, decs: 1), '');
    });
  });

  group('NumberInputFormatter: never stricter than the value already there',
      () {
    test('a prefilled 72.55 in a 1-decimal field stays editable', () {
      expect(_edit('72.55', '62.55'), '62.55');
      expect(_edit('72.55', '72.5'), '72.5');
      expect(_edit('72.55', '72.555'), '72.55',
          reason: 'a NEW third decimal is still refused');
    });

    test('a prefilled 12345 in a 4-digit field stays editable (the int side)',
        () {
      expect(_edit('12345', '1234', ints: 4, decs: 0), '1234');
      expect(_edit('12345', '12346', ints: 4, decs: 0), '12346');
      expect(_edit('12345', '123456', ints: 4, decs: 0), '12345',
          reason: 'a NEW sixth digit is still refused');
    });

    test('imperial total inches 68.9 edits to 69.9', () {
      expect(_edit('68.9', '69.9'), '69.9');
    });

    test('an old value of the wrong shape counts digits around its first dot',
        () {
      expect(_edit('1.2.3', '1.2'), '1.2');
      expect(_edit('1.2.3', '1.23'), '1.23');
    });
  });

  group('NumberInputFormatter: a malformed value can be deleted (3c-1)', () {
    test('a coach draft of -5.0 walks down to empty, one key at a time', () {
      var t = '-5.0';
      for (final next in ['-5.', '-5', '-', '']) {
        t = _edit(t, next, ints: 4, decs: 2);
        expect(t, next);
      }
    });

    test('a shape-valid result of the deletion must pass the normal rule', () {
      expect(_edit('1.234.5', '1234.5'), '1.234.5',
          reason: '4 integer digits in a 3.1 box (old text had 1)');
      expect(_edit('1.234.5', '1.2345'), '1.2345',
          reason: 'within the old text\'s own 4 decimals after its first dot');
    });

    test('a still-malformed result is accepted (refused at save instead)', () {
      expect(_edit('-100.5', '-1005'), '-1005');
      expect(parseNumberInput('-1005'), isNull);
    });

    test('a shape-valid old text gets no help: limits always hold', () {
      expect(_edit('12.34', '1234', decs: 2), '12.34');
      expect(_edit('100.5', '1005'), '100.5');
    });

    test('a deletion result has its comma read as a dot, like typing', () {
      expect(_edit('-5,0', '5,0', ints: 4, decs: 2), '5.0');
    });

    test('an insertion into a malformed value is still refused', () {
      expect(_edit('-5', '-5.'), '-5');
      expect(_edit('-', '--'), '-');
    });

    test('a text-equal update (composing only) passes as given', () {
      final f = NumberInputFormatter(maxIntDigits: 4, maxDecimals: 2);
      const composing = TextEditingValue(
          text: '-5.0',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4));
      expect(f.formatEditUpdate(_v('-5.0'), composing), composing);
    });
  });

  group('parseNumberInput', () {
    test('reads numbers, a comma as a dot, the partial shapes', () {
      expect(parseNumberInput('72.5'), 72.5);
      expect(parseNumberInput(' 72,5 '), 72.5);
      expect(parseNumberInput('72.'), 72.0);
      expect(parseNumberInput('.5'), 0.5);
      expect(parseNumberInput('3000'), 3000.0);
    });

    test('null for nothing, a lone dot, signs, exponents and words', () {
      expect(parseNumberInput(''), isNull);
      expect(parseNumberInput('  '), isNull);
      expect(parseNumberInput('.'), isNull);
      expect(parseNumberInput('-72'), isNull);
      expect(parseNumberInput('+72'), isNull);
      expect(parseNumberInput('1e5'), isNull);
      expect(parseNumberInput('NaN'), isNull);
      expect(parseNumberInput('Infinity'), isNull);
      expect(parseNumberInput('72 kg'), isNull);
      expect(parseNumberInput('1.2.3'), isNull);
    });
  });
}
