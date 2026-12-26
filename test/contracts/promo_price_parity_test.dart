// OI-608 (rule 25, coach and app use one rule): the discounted charge of a
// promo code. The app's rule `lib/core/utils/promo_price.dart` runs on
// `supabase/functions/_shared/testdata/promo_price_fixture.json`; the Deno
// test `_shared/promo_price_test.ts` runs the server port
// `supabase/functions/_shared/promo_price.ts` on the same file. The source
// pins (comments stripped) hold the paywall and the three payment functions
// on the one rule: no hand copy of the formula is left.
library;

import 'dart:convert';
import 'dart:io';

import 'package:icanbefitter/core/utils/promo_price.dart';
import 'package:flutter_test/flutter_test.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/promo_price_fixture.json';
const _paywallPath = 'lib/shared/widgets/paywall_sheet.dart';
const _serverFiles = {
  'supabase/functions/create-razorpay-order/index.ts': 2,
  'supabase/functions/verify-payment/index.ts': 2,
  'supabase/functions/razorpay-webhook/index.ts': 3,
};

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture holds the plan prices and the half-paise cases', () {
    expect(cases.length, greaterThanOrEqualTo(25));
    expect(cases.any((c) => c['base_paise'] == 34900 && c['pct'] == 15 && c['paise'] == 29665), isTrue);
    expect(cases.any((c) => c['base_paise'] == 34901 && c['pct'] == 50 && c['paise'] == 17451), isTrue);
  });

  for (final c in cases) {
    test("discountedPaise: ${c['note']} -> ${c['paise']}", () {
      expect(discountedPaise(c['base_paise'] as int, c['pct'] as int), c['paise'] as int);
    });
  }

  test('range guard: equals the paywall expression before OI-608 for every stored discount', () {
    // The paywall's hand copy before OI-608, kept here as the reference.
    int before(int b, int p) => (b * (100 - p) / 100).round();
    var checked = 0;
    for (var p = 0; p <= 100; p++) {
      for (final b in const [34900, 299900]) {
        expect(discountedPaise(b, p), before(b, p), reason: 'base $b pct $p');
        checked++;
      }
    }
    for (var p = 1; p <= 90; p++) {
      for (var b = 1; b <= 20000; b++) {
        if (discountedPaise(b, p) != before(b, p)) {
          fail('base $b pct $p: ${discountedPaise(b, p)} != ${before(b, p)}');
        }
        checked++;
      }
    }
    expect(checked, 202 + 90 * 20000);
  });

  test('a half paise rounds up, as JS Math.round does for a non-negative value', () {
    // The discount is 1..90 (CHECK, migration 160) and the base is positive, so
    // the value is never negative: Dart round() (half away from zero) and JS
    // Math.round (half up) agree on every input the server can see.
    expect(discountedPaise(1, 50), 1);
    expect(discountedPaise(150, 67), 50);
    expect(discountedPaise(34901, 50), 17451);
  });

  group('one rule, no hand copy', () {
    test('the paywall calls the rule and keeps no formula of its own', () {
      final src = stripComments(File(_paywallPath).readAsStringSync());
      expect(src, contains("import 'package:icanbefitter/core/utils/promo_price.dart';"));
      expect(
        RegExp(r'return\s+discountedPaise\(\s*basePaise\s*,\s*_promoDiscountPct\s*\)\s*;')
            .allMatches(src)
            .length,
        1,
      );
      expect(_handCopy.hasMatch(src), isFalse, reason: 'a hand copy of the promo formula (any spacing)');
    });

    for (final e in _serverFiles.entries) {
      test('${e.key} prices a promo only through the port', () {
        final src = stripComments(File(e.key).readAsStringSync());
        expect(
          RegExp(r'import\s*\{\s*discountedPaise\s*\}\s*from\s*"\.\./_shared/promo_price\.ts"\s*;')
              .hasMatch(src),
          isTrue,
        );
        expect(RegExp(r'(?<![\w.])discountedPaise\(').allMatches(src).length, e.value);
        expect(_handCopy.hasMatch(src), isFalse, reason: 'a hand copy of the promo formula (any spacing)');
      });
    }

    test('the hand-copy pattern sees every spacing (B-pass 2026-12-16)', () {
      for (final copy in const [
        'Math.round(b * (100 - p) / 100)',
        'Math.round(fullPrice*(100-pct)/100)',
        '(b*( 100 -p)/ 100 ).round()',
        'x * (100\n - pct)',
      ]) {
        expect(_handCopy.hasMatch(copy), isTrue, reason: copy);
      }
      expect(_handCopy.hasMatch('discountedPaise(amountPaise, discountPct)'), isFalse);
    });

    test('the comment stripper drops comments and keeps code and strings', () {
      expect(
        stripComments('a(); // b()\n/* c()\n d() */ e("http://x"); f(\'// y\');'),
        'a(); \n e("http://x"); f(\'// y\');',
      );
    });
  });
}

/// A hand copy of the promo formula in any spacing: its `(100 - pct)` term.
/// (Not `/ 100)`: the paywall divides paise by 100 for whole rupees, a unit change.)
final RegExp _handCopy = RegExp(r'\(\s*100\s*-');

/// Drops `//` line comments and `/* */` block comments outside string and
/// template literals (enough for these Dart and TypeScript files).
String stripComments(String s) {
  final out = StringBuffer();
  var i = 0;
  String? quote;
  while (i < s.length) {
    final c = s[i];
    if (quote != null) {
      out.write(c);
      if (c == r'\' && i + 1 < s.length) {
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
