// AS4a-3: the two columns hold what the client writes: its bound, a text long
// enough for every basis, and nothing for a user without a correction. The SQL
// is read from the draft before the live apply and from the numbered migration
// after it (supabase/local/drafts/README.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';

void main() {
  final files = [
    for (final dir in ['supabase/local/drafts', 'supabase/migrations'])
      for (final f in Directory(dir).listSync().whereType<File>())
        if (RegExp(r'(^|/)(\d{3}_)?user_profile_burn_correction\.sql$')
            .hasMatch(f.path.replaceAll(r'\', '/')))
          f,
  ];

  test('one file: the draft or the migration, never both', () {
    expect(files, hasLength(1), reason: '$files');
  });

  test('the bounds are the client\'s, both columns empty by default', () {
    final sql = files.single
        .readAsStringSync()
        .replaceAll(RegExp(r'--[^\n]*'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(
        sql,
        contains('ADD COLUMN IF NOT EXISTS $kBurnCorrectionPctKey integer '
            'CONSTRAINT user_profile_burn_correction_pct_check '
            'CHECK ($kBurnCorrectionPctKey BETWEEN -$kBurnCorrectionMaxPct '
            'AND $kBurnCorrectionMaxPct)'));
    expect(sql, contains('ADD COLUMN IF NOT EXISTS $kBurnCorrectionBasisKey text '));
    expect(sql, isNot(contains('DEFAULT')));
    expect(sql, isNot(contains('NOT NULL')));
    expect(sql, contains("SET lock_timeout = '5s';"));
    // The rule refuses a longer one (burn_correction_rule_test.dart); a Dart
    // string is never shorter than Postgres counts it.
    const most = kBurnCorrectionBasisMaxLength;
    expect(sql, contains('CHECK (char_length($kBurnCorrectionBasisKey) <= $most)'));
    for (final job in [
      null, 'desk_job', 'lightly_active', 'very_active_job', //
    ]) {
      for (final level in BmrCalculator.activityMultipliers.keys) {
        for (final katch in [true, false]) {
          final basis = burnCorrectionBasis(
              lifestyle: job, activityLevel: level, katch: katch);
          expect(basis.length, lessThanOrEqualTo(most));
          expect(storedBurnCorrection(1, basis)!.basis, basis);
        }
      }
    }
  });
}
