// Rule 25, OI-727 (diagnose c727e4): ONE rule for the hours a night's row
// states. The app's own function (`HealthReadService.sleepHoursOfRow`) and the
// server's port (`supabase/functions/_shared/sleep_row.ts` `sleepHoursOfRow`,
// used by i-see-you-callout) read the same fixture; the port's half is
// `_shared/sleep_row_test.ts` (Deno).
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/sleep_row_hours_parity_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';

void main() {
  final fixture = jsonDecode(
      File('supabase/functions/_shared/testdata/sleep_row_fixture.json')
          .readAsStringSync()) as Map<String, dynamic>;
  final rows = (fixture['rows'] as List).cast<Map<String, dynamic>>();

  test('the fixture holds nights and rows that are none', () {
    expect(rows.length, greaterThanOrEqualTo(25));
    expect(rows.where((c) => c['hours'] != null), isNotEmpty);
    expect(rows.where((c) => c['hours'] == null), isNotEmpty);
  });

  test("the app states the fixture's hours, row by row", () {
    for (final c in rows) {
      expect(HealthReadService.sleepHoursOfRow(c['row']),
          (c['hours'] as num?)?.toDouble(),
          reason: '${c['note']}');
    }
  });
}
