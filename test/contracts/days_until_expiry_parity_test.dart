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
    final src = File(_pushPath).readAsStringSync();

    test('imports both port symbols from _shared/days_until_expiry.ts', () {
      expect(
        RegExp(r'import\s*\{\s*daysUntilExpiryAt,\s*expiryDaysText\s*\}\s*from\s*'
                r'"\.\./_shared/days_until_expiry\.ts"')
            .hasMatch(src),
        isTrue,
      );
      expect(src, contains('daysUntilExpiryAt(endDate.getTime(), now.getTime())'));
      expect(src, contains('expiryDaysText(daysLeft)'));
    });

    test('keeps no rounding of its own and no today / tomorrow words', () {
      expect(src.contains('Math.ceil('), isFalse,
          reason: 'OI-597: the push rounded days up while the app rounds down');
      expect(src.contains('"tomorrow"'), isFalse);
      expect(src.contains('"today"'), isFalse);
    });
  });
}
