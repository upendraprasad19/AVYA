// OI-538 Landing 4e-ii-a2-i: the app's ONE weight-change rule
// (lib/core/utils/weight_change.dart: weighIns, weightChangeOver,
// weightChangeText; Nutrition History's monthly rows) and its server port
// (supabase/functions/_shared/weight_change.ts, used by the coach's
// getProgressSummary and weekly-report) give the same answers over ONE fixture
// (supabase/functions/_shared/testdata/weight_change_fixture.json, also run by
// _shared/weight_change_test.ts). The rows go through the app's own weigh-in list
// (weightEntriesOf), as they do on the device: each row carries an ascending
// updated_at_ms (its input order) and a zero-padded key, so the device's same-day
// order is the fixture's input order.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/weight_change_rule_parity_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/core/utils/weight_entries.dart';

void main() {
  final fixture = jsonDecode(File(
          'supabase/functions/_shared/testdata/weight_change_fixture.json')
      .readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
  final textCases =
      (fixture['text_cases'] as List).cast<Map<String, dynamic>>();

  test('the fixture holds every branch', () {
    expect(cases.length, greaterThanOrEqualTo(10));
    expect(cases.where((c) => c['expected'] == null), isNotEmpty);
    expect(
        cases.where((c) =>
            c['expected'] != null && (c['expected'] as Map)['anchorKey'] != null),
        isNotEmpty);
  });

  for (final c in cases) {
    test('weighIns + weightChangeOver: ${c['name']}', () {
      final rows = (c['rows'] as List).cast<Map<String, dynamic>>();
      final box = <String, dynamic>{
        for (var i = 0; i < rows.length; i++)
          'weight_row_${i.toString().padLeft(3, '0')}': {
            'type': 'weight_log',
            'date': rows[i]['date'],
            'weight_kg': rows[i]['weight_kg'],
            'updated_at_ms': 1000 + i,
          },
      };
      final ins = weighIns([
        for (final e in weightEntriesOf(box)) (e.date, e.weight),
      ]);
      expect(
          [for (final (d, kg) in ins) [d, kg]],
          [
            for (final p in (c['ins'] as List).cast<List>())
              [p[0] as String, (p[1] as num).toDouble()],
          ]);
      final wc = weightChangeOver(ins, c['from'] as String, c['to'] as String,
          keyLength: c['keyLength'] as int);
      final exp = c['expected'] as Map<String, dynamic>?;
      if (exp == null) {
        expect(wc, isNull);
      } else {
        expect(wc, isNotNull);
        expect(wc!.change, closeTo((exp['change'] as num).toDouble(), 1e-9));
        expect(wc.anchorKey, exp['anchorKey']);
      }
    });
  }

  for (final t in textCases) {
    test('weightChangeText: ${t['x']}', () {
      final x = (t['x'] as num?)?.toDouble();
      expect(weightChangeText(x), t['text']);
    });
  }
}
