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

/// The violations the gates report, through the gates' own scan.
List<String> _violations(
        List<ForbiddenPatternEntry> entries, Map<String, String> sources) =>
    [
      for (final h in scanForbiddenPatterns(entries,
          [for (final s in sources.entries) (relPath: s.key, content: s.value)]))
        '${h.file}: ${h.pattern}',
    ];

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

  group('the line reader (B-pass F2)', () {
    test('a value ending in an escaped backslash, or holding an escaped quote', () {
      final entries = extractForbiddenPatterns(_registry(r'''
      - { pattern: "end\\\\", reason: "r1" }
      - { pattern: "say \"hi\" now", reason: "r2 \"q\"" }'''));
      expect(entries.map((e) => e.pattern), [r'end\\', 'say "hi" now']);
      expect(entries[1].reason, 'r2 "q"');
    });
    test("a single-quoted value reads '' as one quote", () {
      final e = extractForbiddenPatterns(
          _registry("      - { pattern: 'it''s', reason: 'a''b' }")).single;
      expect(e.pattern, "it's");
      expect(e.reason, "a'b");
    });
    test('an entry with no quoted pattern on its line throws, naming the line', () {
      for (final bad in [
        '      - { pattern: unquoted, reason: "r" }',
        '      - { reason: "r",\n          pattern: "next_line" }',
      ]) {
        expect(() => extractForbiddenPatterns(_registry(bad)),
            throwsA(isA<FormatException>()
                .having((e) => e.message, 'message', contains('sot_registry.yaml:4'))),
            reason: bad);
      }
    });
    test('allow_files: items trimmed, empty items dropped', () {
      final e = extractForbiddenPatterns(_registry(
              '      - { pattern: "p", allow_files: " lib/a.dart , ,lib/b.dart,", reason: "r" }'))
          .single;
      expect(e.allowFiles, ['lib/a.dart', 'lib/b.dart']);
    });
    test('a comment line at any indent inside the block does not end it', () {
      final entries = extractForbiddenPatterns(_registry('''
      - { pattern: "one", reason: "r" }
  # a comment at indent 2
# and one at indent 0
      - { pattern: "two", reason: "r" }'''));
      expect(entries.map((e) => e.pattern), ['one', 'two']);
    });
  });

  group('scanForbiddenPatterns, the one scan of Gate 8 and its mirror (B-pass F1)', () {
    final entries = extractForbiddenPatterns(_registry(r'''
      - { pattern: "box\\.delete\\(", allow_files: "lib/ok.dart", reason: "del" }
      - { pattern: "legacyKey", reason: "key" }'''));
    test("an entry's allow_files skips that entry only; other patterns still check the file", () {
      final hits = scanForbiddenPatterns(entries, [
        (relPath: 'lib/ok.dart', content: 'box.delete(k);\nfinal a = legacyKey;'),
        (relPath: 'lib/bad.dart', content: 'x;\nbox.delete(k);'),
      ]);
      expect(hits.map((h) => '${h.file}:${h.line}:${h.reason}'),
          unorderedEquals(['lib/ok.dart:2:key', 'lib/bad.dart:2:del']));
    });
    test('a match on a comment line is not reported; isAllowed skips a file', () {
      final hits = scanForbiddenPatterns(entries, [
        (relPath: 'lib/c.dart', content: '// legacyKey\n/* legacyKey */\n * legacyKey'),
        (relPath: 'lib/skip.dart', content: 'legacyKey'),
        (relPath: 'lib/hit.dart', content: 'final x = legacyKey;'),
      ], isAllowed: (p) => p == 'lib/skip.dart');
      expect(hits.map((h) => h.file), ['lib/hit.dart']);
      expect(hits.single.lineContent, 'final x = legacyKey;');
    });
  });

  group('the real registry', () {
    late List<ForbiddenPatternEntry> entries;
    setUpAll(() {
      entries = extractForbiddenPatterns(
          File('docs/sot_registry.yaml').readAsStringSync());
    });

    test('every pattern decodes and compiles', () {
      // Every brace-form entry line in a forbidden block yields one entry (an
      // unreadable one throws), so the count is exact (B-pass F2).
      final src = File('docs/sot_registry.yaml').readAsLinesSync();
      var inBlock = false;
      var lines = 0;
      for (final l in src) {
        if (l.trim().startsWith('#')) continue;
        if (RegExp(r'^\s{4}forbidden_legacy_patterns:\s*$').hasMatch(l)) {
          inBlock = true;
          continue;
        }
        if (!inBlock) continue;
        if (RegExp(r'^\s{6}-\s*\{').hasMatch(l)) {
          lines++;
        } else if (RegExp(r'^\s{0,4}\S').hasMatch(l)) {
          inBlock = false;
        }
      }
      expect(entries.length, lines);
      expect(entries.length, greaterThanOrEqualTo(33));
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
