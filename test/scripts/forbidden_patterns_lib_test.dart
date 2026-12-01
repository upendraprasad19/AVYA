// test/scripts/forbidden_patterns_lib_test.dart
//
// Rule-24 test for Gate 50 (check_reader_manifest_complete) and Gate 8
// (check_naming_audit): both read docs/sot_registry.yaml's
// forbidden_legacy_patterns through scripts/forbidden_patterns_lib.dart.
// Diagnose c4e9a1: the values were never YAML-decoded, so `log\\['x'\\]`
// compiled to "log\" plus a character class and 29 patterns could never
// match the code they forbid (one matched the TS text `log\n` instead).
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/forbidden_patterns_lib.dart';

String _registry(String entries) => '''
concepts:
  - concept: demo
    forbidden_legacy_patterns:
$entries
    class_constraints: |
      - { pattern: "not_in_a_forbidden_block", reason: "outside" }
''';

/// The violations the gates report: a pattern hitting a source that is not
/// in that pattern's allow_files.
List<String> _violations(
    List<ForbiddenPatternEntry> entries, Map<String, String> sources) {
  final out = <String>[];
  for (final e in entries) {
    final re = e.compile();
    for (final s in sources.entries) {
      if (e.allowFiles.contains(s.key)) continue;
      if (re.hasMatch(s.value)) out.add('${s.key}: ${e.pattern}');
    }
  }
  return out;
}

void main() {
  group('decodeYamlDoubleQuoted', () {
    test('a YAML-escaped backslash is one regex backslash', () {
      expect(decodeYamlDoubleQuoted(r"log\\['x'\\]"), r"log\['x'\]");
      expect(decodeYamlDoubleQuoted(r'a\"b'), 'a"b');
      expect(decodeYamlDoubleQuoted('plain'), 'plain');
    });

    test('an escape the registry does not use throws (never a silent meaning)',
        () {
      expect(() => decodeYamlDoubleQuoted(r'workoutBox\.put'),
          throwsFormatException);
      expect(() => decodeYamlDoubleQuoted(r'a\n'), throwsFormatException);
      expect(() => decodeYamlDoubleQuoted('trailing\\'), throwsFormatException);
    });
  });

  group('extractForbiddenPatterns', () {
    test('reads every entry of a forbidden block, decoded, with allow_files',
        () {
      final entries = extractForbiddenPatterns(_registry(r'''
      - { pattern: "log\\['best'\\]", reason: "r1" }
      # a comment line inside the block
      - { pattern: "box\\.delete\\(", allow_files: "lib/a.dart, lib/b.dart", reason: "r2" }'''));
      expect(entries.map((e) => e.pattern), [r"log\['best'\]", r'box\.delete\(']);
      expect(entries[1].allowFiles, ['lib/a.dart', 'lib/b.dart']);
      expect(entries[0].reason, 'r1');
      // The class_constraints block is not a forbidden block.
      expect(entries.any((e) => e.pattern.contains('not_in_a')), isFalse);
    });

    test('a decoded pattern matches the code it forbids, not the TS text log\\n',
        () {
      final entries = extractForbiddenPatterns(
          _registry(r'''      - { pattern: "log\\['best'\\]", reason: "r" }'''));
      final re = entries.single.compile();
      expect(re.hasMatch("final x = log['best'];"), isTrue);
      expect(re.hasMatch(r'"they log\n"'), isFalse);
    });

    test('a single-backslash value names its registry line and throws', () {
      expect(
          () => extractForbiddenPatterns(
              _registry(r'''      - { pattern: "box\.put", reason: "r" }''')),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('sot_registry.yaml:4'))));
    });

    test('a regex that does not compile throws (no RegExp.escape fallback)', () {
      final e = extractForbiddenPatterns(
              _registry(r'''      - { pattern: "box\\.put(", reason: "r" }'''))
          .single; // an unterminated group
      expect(e.compile, throwsFormatException);
    });

    test('check_reader_manifest_complete / check_naming_audit report a hit '
        'outside allow_files and none inside it', () {
      final entries = extractForbiddenPatterns(_registry(r'''
      - { pattern: "box\\.delete\\(", allow_files: "lib/ok.dart", reason: "r" }'''));
      final violations = _violations(entries, {
        'lib/ok.dart': 'box.delete(k);',
        'lib/bad.dart': 'box.delete(k);',
        'lib/clean.dart': 'box.get(k);',
      });
      expect(violations, isNotEmpty);
      expect(violations, ['lib/bad.dart: box\\.delete\\(']);
    });
  });

  group('the real registry', () {
    late List<ForbiddenPatternEntry> entries;
    setUpAll(() {
      entries = extractForbiddenPatterns(
          File('docs/sot_registry.yaml').readAsStringSync());
    });

    test('every pattern decodes and compiles', () {
      expect(entries.length, greaterThanOrEqualTo(30));
      for (final e in entries) {
        expect(e.compile, returnsNormally, reason: 'line ${e.line}');
        expect(e.compile(multiLine: true), isA<RegExp>());
      }
    });

    // Each pattern below must match a real sample of the code it forbids, so
    // a decoder regression (the c4e9a1 class) reddens here and not silently.
    const samples = <String, String>{
      r"log\['best_single_set_duration'\]":
          "final d = log['best_single_set_duration'];",
      r'nutritionBox\.delete\(': 'await nutritionBox.delete(key);',
      r'\bwaterMl\s*[><=!]=?\s*3000\b|\bwaterMl\s*>=\s*3000':
          'final done = waterMl >= 3000;',
      r'\[.sets_completed.\]\s*=': "updates['sets_completed'] = 3;",
      r"configBox\.get\('isPro": "configBox.get('isPro')",
      r'istDateStr\(istNow\(\)\)': 'istDateStr(istNow())',
      r"workoutBox\.put\('schedule_": "workoutBox.put('schedule_2026-12-01', m)",
    };

    test('each sampled pattern is present and matches its sample', () {
      for (final s in samples.entries) {
        final matching = entries.where((e) => e.pattern == s.key).toList();
        expect(matching, isNotEmpty, reason: 'pattern ${s.key} not in registry');
        expect(matching.first.compile().hasMatch(s.value), isTrue,
            reason: '${s.key} must match ${s.value}');
      }
    });
  });
}
