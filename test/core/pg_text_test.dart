// OI-741: text the database takes (lib/core/utils/pg_text.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';

void main() {
  final nul = String.fromCharCode(0);
  final high = String.fromCharCode(0xD83E); // the first half of an emoji
  final low = String.fromCharCode(0xDD57); // the second half
  final pair = '$high$low';

  test('a clean text comes back as it is, the same object', () {
    for (final s in ['', 'Dal', 'दाल चावल', 'Bagel $pair', 'a\nb\tc']) {
      expect(identical(pgSafeText(s), s), isTrue, reason: s);
    }
  });

  test('U+0000 and half pairs go, everything else stays', () {
    expect(pgSafeText('Da${nul}l'), 'Dal');
    expect(pgSafeText('Bagel $high'), 'Bagel ');
    expect(pgSafeText('${low}Bagel'), 'Bagel');
    expect(pgSafeText('$high$pair$low x'), '$pair x');
    expect(pgSafeText('$low$high'), '');
    expect(pgSafeText('दाल$nul चावल'), 'दाल चावल');
  });

  test('a cut never leaves half a pair', () {
    expect(cutText('abc', 3), 'abc');
    expect(cutText('abcd', 3), 'abc');
    expect(cutText('ab$pair', 3), 'ab');
    expect(cutText('a$pair' 'b', 3), 'a$pair');
  });

  test('every text inside lists and maps is cleaned, the rest is untouched',
      () {
    expect(
        pgSafeJson([
          {'na${nul}me': 'Dal$high', 'kcal': 120, 'ok': null},
          ['x$nul', 1.5, true],
        ]),
        [
          {'name': 'Dal', 'kcal': 120, 'ok': null},
          ['x', 1.5, true],
        ]);
  });
}
