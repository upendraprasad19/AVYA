// OI-741, OI-751: text the database takes (lib/core/utils/pg_text.dart). The
// fixture is the one the server's port reads
// (supabase/functions/_shared/pg_text_test.ts).
import 'dart:convert';
import 'dart:io';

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

  test('every case of the fixture the server reads too', () {
    final fixture = jsonDecode(
            File('supabase/functions/_shared/testdata/pg_text_fixture.json')
                .readAsStringSync()) as Map<String, dynamic>;
    final clean = (fixture['clean'] as List).cast<Map<String, dynamic>>();
    final cut = (fixture['cut'] as List).cast<Map<String, dynamic>>();
    expect([clean.length, cut.length], [14, 7]);
    for (final c in clean) {
      expect(pgSafeText(c['raw'] as String), c['safe'], reason: '${c['id']}');
    }
    for (final c in cut) {
      expect(cutText(c['raw'] as String, c['max'] as int), c['cut'],
          reason: '${c['id']}');
    }
  });

  test('a clean value keeps its own object at every depth, a broken one only '
      'where it is broken', () {
    final names = <String>['Dal', 'दाल $pair'];
    final row = <String, dynamic>{
      'name': 'Thali',
      'items': names,
      'at': {'kcal': 1.5, 'ok': null},
    };
    expect(identical(pgSafeJson(row), row), isTrue);
    expect(identical(pgSafeRow(row), row), isTrue);

    final broken = pgSafeRow({...row, 'note': 'x$nul'});
    expect(broken['note'], 'x');
    expect(identical(broken['items'], names), isTrue);
    expect(pgSafeRow({'a$nul': 1}), {'a': 1});
    expect(pgSafeRow({'l': [1, 'b$high']}), {'l': [1, 'b']});
  });
}
