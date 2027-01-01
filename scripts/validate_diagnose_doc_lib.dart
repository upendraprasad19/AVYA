// scripts/validate_diagnose_doc_lib.dart
//
// Pure validation logic — importable by tests without spawning a subprocess.
// The CLI entry point (validate_diagnose_doc.dart) delegates to this.

import 'dart:io';

const requiredFields = <String>[
  'bug_id', 'date', 'batch', 'status', 'symptom', 'concept',
  'sot_registry_entry', 'writers', 'readers', 'hive_key_prefix',
  'hive_key_formula', 'sync_methods', 'restore_methods', 'cloud_table',
  'cloud_columns', 'contract_test_path', 'ist_handling',
  'provider_invalidations', 'telemetry_op_types', 'cross_account_guard',
  'forbidden_patterns_checked', 'proposed_fix', 'regression_test_planned',
  'touched_layers_checked',
  'impact_analysis',
];

/// Fields required for diagnose-docs dated on or after this cutoff (inclusive).
/// Pre-existing docs are grandfathered — they don't need these fields and
/// won't fail validation if absent.
const _blastRadiusEnforcementDate = '2026-05-28';

/// Field -> the first doc date (inclusive) that must carry it.
const _newRequiredFieldsSince = <String, String>{
  'blast_radius': _blastRadiusEnforcementDate,
  'existing_code_checked': '2027-01-02', // CLAUDE.md §4.4 rule 26
};

const _validBlastRadius = <String>[
  'feature', 'account', 'platform', 'catastrophic',
];

const placeholderPatterns = <String>[
  'TBD', 'TODO', '<...>', '???', 'tbd', 'todo',
];

/// True when [field] says something: a word on its line or in the lines that belong to it (indented,
/// blank or list lines). Quotes, brackets, a dash, `null`, `~`, a comment or the template's own
/// `<...>` text are no answer. Line by line, so a long line cannot make it slow.
bool _isAnswered(String frontmatter, String field) {
  final lines = frontmatter.split('\n');
  final at = lines.indexWhere((l) => l.startsWith('$field:'));
  if (at < 0) return false;
  final own = [
    lines[at].substring(field.length + 1),
    ...lines.skip(at + 1).takeWhile((l) => l.trim().isEmpty || RegExp(r'^(\s|- )').hasMatch(l)),
  ];
  return own.any((line) {
    final said = line
        .replaceFirst(RegExp(r'(^|\s)#.*$'), '')
        .replaceAll(RegExp(r'<[^<>]*>'), '')
        .trim();
    return said != 'null' && RegExp(r'[A-Za-z]').hasMatch(said);
  });
}

/// Result of validating a diagnose-doc.
class ValidationResult {
  final bool isValid;
  final String? error;

  const ValidationResult.ok()
      : isValid = true,
        error = null;
  const ValidationResult.fail(this.error) : isValid = false;
}

/// Validate a diagnose-doc given its full [content] string.
///
/// The [projectRoot] parameter is used to resolve file:line references.
/// Defaults to the current working directory.
ValidationResult validateDiagnoseDoc(
  String content, {
  String? projectRoot,
}) {
  final root = projectRoot ?? Directory.current.path;

  // Normalize line endings (CRLF → LF) so the regex works on Windows.
  final normalised = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // Extract YAML frontmatter block between the first pair of `---` delimiters.
  final fmMatch =
      RegExp(r'^---\n(.*?)\n---', dotAll: true).firstMatch(normalised);
  if (fmMatch == null) {
    return const ValidationResult.fail('No YAML frontmatter found');
  }
  final fm = fmMatch.group(1)!;

  // 1. Required field presence
  for (final field in requiredFields) {
    if (!RegExp('^$field:', multiLine: true).hasMatch(fm)) {
      return ValidationResult.fail('missing required field: $field');
    }
  }

  // 1b. Newer fields enforced only for docs dated ≥ enforcement cutoff.
  final dateMatch =
      RegExp(r'^date:\s*(\d{4}-\d{2}-\d{2})', multiLine: true).firstMatch(fm);
  if (dateMatch != null) {
    final docDate = dateMatch.group(1)!;
    for (final MapEntry(key: field, value: since) in _newRequiredFieldsSince.entries) {
      if (docDate.compareTo(since) < 0) continue;
      if (!_isAnswered(fm, field)) {
        return ValidationResult.fail('missing required field (new since $since): $field');
      }
    }
    if (docDate.compareTo(_blastRadiusEnforcementDate) >= 0) {
      // Cross-validate blast_radius value if present.
      final brMatch = RegExp(
        r'^blast_radius:\s*([a-z]+)',
        multiLine: true,
      ).firstMatch(fm);
      if (brMatch != null) {
        final value = brMatch.group(1)!;
        if (!_validBlastRadius.contains(value)) {
          return ValidationResult.fail(
            'invalid blast_radius value: "$value" '
            '(must be one of: ${_validBlastRadius.join(" | ")})',
          );
        }
      }
    }
  }

  // 2. Placeholder scan
  for (final placeholder in placeholderPatterns) {
    if (fm.contains(placeholder)) {
      return ValidationResult.fail(
          'placeholder value detected: $placeholder');
    }
  }

  // 3. file:line resolution for writers / readers / ist_handling entries.
  //
  // Matches YAML inline-map entries like:
  //   { file: lib/foo.dart, method: bar, line: 42 }
  //   { file: lib/foo.dart, line: 42, source: ... }
  final fileLineRegex = RegExp(
    r'\{[^}]*file:\s*([^\s,}]+)[^}]*line:\s*(\d+)[^}]*\}',
  );
  for (final m in fileLineRegex.allMatches(fm)) {
    final relPath = m.group(1)!.trim();
    final line = int.parse(m.group(2)!.trim());
    final referenced = File('$root/$relPath');
    if (!referenced.existsSync()) {
      return ValidationResult.fail(
        'file:line does not resolve — $relPath does not exist',
      );
    }
    final lineCount = referenced.readAsLinesSync().length;
    if (line < 1 || line > lineCount) {
      return ValidationResult.fail(
        'file:line does not resolve — $relPath line $line outside [1, $lineCount]',
      );
    }
  }

  // Section: touched_layers_checked must have non-empty body + at least one
  // entry with verified or fixed_in_this_batch status.
  final touchedMatch = RegExp(
    r'^touched_layers_checked:\s*\n((?:\s+-\s.*\n?)+)',
    multiLine: true,
  ).firstMatch(fm);
  if (touchedMatch == null) {
    return ValidationResult.fail(
        'touched_layers_checked field is missing or empty');
  }
  final touchedBody = touchedMatch.group(1)!;
  if (!touchedBody.contains(RegExp(r'status:\s*(verified|fixed_in_this_batch)'))) {
    return ValidationResult.fail(
        'touched_layers_checked needs at least one entry with status '
        'verified or fixed_in_this_batch');
  }

  return const ValidationResult.ok();
}
