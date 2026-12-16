// OI-597 (rule 25, coach and app use one rule): the app's days-left rule and
// words, `lib/core/utils/days_until_expiry.dart`, run on
// `supabase/functions/_shared/testdata/days_until_expiry_fixture.json`; the
// Deno test `_shared/days_until_expiry_test.ts` runs the port
// `supabase/functions/_shared/days_until_expiry.ts` on the same file.
// The last group pins that the expiry-reminder push uses the port: no Deno
// test drives that handler, so this is its only guard.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/days_until_expiry.dart';

const _fixturePath =
    'supabase/functions/_shared/testdata/days_until_expiry_fixture.json';
const _pushPath = 'supabase/functions/expiry-reminder/index.ts';

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture is not empty', () {
    expect(cases.length, greaterThanOrEqualTo(10));
  });

  for (final c in cases) {
    test("daysUntilExpiryAt: ${c['note']} -> ${c['days']}, '${c['text']}'", () {
      final days = daysUntilExpiryAt(
        DateTime.parse(c['end_iso'] as String),
        DateTime.parse(c['now_iso'] as String),
      );
      expect(days, c['days'] as int);
      expect(expiryDaysText(days), c['text'] as String);
    });
  }

  group('expiry-reminder uses the one rule', () {
    // Comments stripped first, so a call left in a comment does not count
    // (B-pass 2026-12-16), and a comment that names an old rule does not redden.
    final src = _stripComments(File(_pushPath).readAsStringSync());

    test('imports both port symbols from _shared/days_until_expiry.ts', () {
      expect(
        RegExp(r'import\s*\{\s*daysUntilExpiryAt,\s*expiryDaysText\s*\}\s*from\s*'
                r'"\.\./_shared/days_until_expiry\.ts"')
            .hasMatch(src),
        isTrue,
      );
    });

    test('daysLeft comes from the port, and the push words come from it', () {
      expect(
        RegExp(r'(?<![\w.])const\s+daysLeft\s*=\s*daysUntilExpiryAt\(\s*endDate\.getTime\(\)\s*,\s*now\.getTime\(\)\s*\)\s*;')
            .allMatches(src)
            .length,
        1,
      );
      expect(
        RegExp(r'(?<![\w.])const\s+daysText\s*=\s*expiryDaysText\(\s*daysLeft\s*\)\s*;')
            .allMatches(src)
            .length,
        1,
      );
      expect(
        RegExp(r'message:\s*`Your PRO plan expires \$\{daysText\}\. ').hasMatch(src),
        isTrue,
      );
      // daysLeft is declared once and never reassigned.
      expect(RegExp(r'(?<![\w.])daysLeft\s*=[^=]').allMatches(src).length, 1);
      expect(RegExp(r'(?<![\w.])daysText\s*=[^=]').allMatches(src).length, 1);
    });

    test('keeps no rounding of its own and no today / tomorrow words', () {
      expect(src.contains('Math.ceil('), isFalse,
          reason: 'OI-597: the push rounded days up while the app rounds down');
      expect(src.contains('Math.round('), isFalse);
      expect(src.contains('"tomorrow"'), isFalse);
      expect(src.contains('"today"'), isFalse);
    });

    test('the comment stripper drops comments and keeps code', () {
      expect(
        _stripComments('a(); // b()\n/* c()\n d() */ e("http://x");'),
        'a(); \n e("http://x");',
      );
    });
  });
}

/// Drops `//` line comments and `/* */` block comments outside string and
/// template literals (enough for this file's TypeScript).
String _stripComments(String s) {
  final out = StringBuffer();
  var i = 0;
  String? quote;
  while (i < s.length) {
    final c = s[i];
    if (quote != null) {
      out.write(c);
      if (c == '\\' && i + 1 < s.length) {
        out.write(s[i + 1]);
        i += 2;
        continue;
      }
      if (c == quote) quote = null;
      i++;
      continue;
    }
    if (c == '"' || c == "'" || c == '`') {
      quote = c;
      out.write(c);
      i++;
      continue;
    }
    if (s.startsWith('//', i)) {
      final nl = s.indexOf('\n', i);
      i = nl < 0 ? s.length : nl;
      continue;
    }
    if (s.startsWith('/*', i)) {
      final end = s.indexOf('*/', i + 2);
      i = end < 0 ? s.length : end + 2;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}
