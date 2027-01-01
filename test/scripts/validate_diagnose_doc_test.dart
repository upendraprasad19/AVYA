// test/scripts/validate_diagnose_doc_test.dart
//
// Tests for the diagnose-doc validator.
//
// Imports the library directly (no subprocess) so the suite runs under both
// `dart test` and `flutter test` without PATH or process-spawning issues.

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

// Import directly from the scripts/ directory.
import '../../scripts/validate_diagnose_doc_lib.dart';

/// Load a fixture file relative to the project root and validate it.
ValidationResult _validate(String fixturePath) {
  final root = Directory.current.path;
  final content = File('$root/$fixturePath').readAsStringSync();
  return validateDiagnoseDoc(content, projectRoot: root);
}

void main() {
  group('validate_diagnose_doc', () {
    test('exits 0 on valid sample', () {
      final result = _validate('test/scripts/fixtures/valid_diagnose.md');
      expect(result.isValid, isTrue,
          reason: 'Expected valid; got error: ${result.error}');
    });

    test('exits non-zero on missing field', () {
      final result =
          _validate('test/scripts/fixtures/missing_field_diagnose.md');
      expect(result.isValid, isFalse);
      expect(result.error, contains('missing required field'));
    });

    test('exits non-zero on placeholder value (TBD)', () {
      final result =
          _validate('test/scripts/fixtures/placeholder_diagnose.md');
      expect(result.isValid, isFalse);
      expect(result.error, contains('placeholder value'));
    });

    test('exits non-zero on file:line not resolving', () {
      final result =
          _validate('test/scripts/fixtures/bad_fileline_diagnose.md');
      expect(result.isValid, isFalse);
      expect(result.error, contains('does not resolve'));
    });

    group('existing_code_checked (CLAUDE.md rule 26)', () {
      final sample = File('test/scripts/fixtures/valid_diagnose.md').readAsStringSync();
      ValidationResult doc(String date, [String field = '']) => validateDiagnoseDoc(
          sample
              .replaceFirst('date: 2026-05-12', 'date: $date\nblast_radius: feature')
              .replaceFirst('proposed_fix:', '${field}proposed_fix:'));

      test('a doc of the first day without it is refused, by name', () {
        final r = doc('2027-01-02');
        expect(r.isValid, isFalse);
        expect(r.error, contains('existing_code_checked'));
      });

      test('a doc of the day before is not asked for it', () {
        expect(doc('2027-01-01').error, isNull);
      });

      test('a value on the line, a block and a list are all an answer', () {
        for (final v in [
          'existing_code_checked: searched the sheets, reuses SheetFrame, nothing new\n',
          'existing_code_checked: |\n  searched the sheets\n',
          'existing_code_checked:\n  - searched the sheets\n',
          'existing_code_checked:\n- searched the sheets\n',
          'existing_code_checked: |\n\n  searched the sheets\n',
          'existing_code_checked: |2\n  searched the sheets\n',
          'existing_code_checked: | # why\n  searched the sheets\n',
        ]) {
          expect(doc('2027-01-02', v).error, isNull, reason: v);
        }
      });

      test('a field that says nothing is not an answer', () {
        for (final v in const [
          '', ' |', ' ""', " ''", ' null', ' ~', ' []', ' -', ' # nothing', '\n  # nothing',
          ' |\n  <what was searched, what is reused>',
        ]) {
          expect(doc('2027-01-02', 'existing_code_checked:$v\n').isValid, isFalse, reason: v);
        }
      });
    });
  });
}
