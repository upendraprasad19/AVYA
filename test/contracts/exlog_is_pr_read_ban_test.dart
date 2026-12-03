// OI-538 Landing 4e-i-b3-ii-a (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b3-ii-a" F, v1.1, v1.3; "4e-i-b3-ii-b"): no device code reads or
// writes an exercise-log row's stored `is_pr` flag (old rows may still carry a
// stale one; nothing reads it). Every reader of a row's PR state uses the app's ONE PR
// rule (`prFlagsOf` / `prFlagDetailsOf`); the stored flag was a second copy
// that drifted from it (diagnoses 4e2a1d, 4e1b1a).
//
// The ban is on the quoted LITERAL is_pr (either quote, the closing quote
// required, so 'is_pro' is a different word) anywhere in lib/, comments
// stripped, except the lines below, keyed by (file, exact trimmed line). A
// spelling-based ban on `['is_pr']` reads would miss a constant, a map pattern
// or a local; any reader needs the literal.
//
// Comment stripping is copied from exlog_type_field_read_ban_test.dart: `//`
// cuts the line and `/* */` blocks are removed, also inside a string literal.
// That can only HIDE a literal (a string holding `//` before it), never make a
// false hit; no allowlisted line holds `//`.
@Tags(['contract'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

final RegExp _isPrLiteral = RegExp(r"""['"]is_pr['"]""");

/// (file, exact trimmed line) -> how many times that line may appear (B-pass
/// 31-F2: a second copy of an allowed line, e.g. a new Hive write spelled like
/// the payload key, is an offender). Rule values and the cloud row's flag,
/// never a device row's stored flag.
const Map<String, Map<String, int>> _allowed = {
  // Permanent: the push payload key; the restore fingerprint (the CLOUD row's
  // own flag, `map` = the cloud row).
  'lib/core/services/sync/sync_workout.dart': {
    "'is_pr': isPr,": 1,
    "isPr: map['is_pr'] ?? false);": 1,
  },
  // Permanent: two snapshot OUTPUT keys holding the rule's answer.
  'lib/features/ai_coach/services/ai_snapshot_builder.dart': {
    "'is_pr': ?isPr,": 1,
    "'is_pr': hit.flag.isPr,": 1,
  },
};

/// The comment-stripped, trimmed text of every line of [source] holding the
/// literal. Comments are removed by the shared string-aware scanner
/// (`stripDartComments`): a `/*` inside a `//` comment or a string no longer
/// blinds the rest of the file (B-pass 31-F1).
List<String> findIsPrLiterals(String source) => [
      for (final line in stripDartComments(source).split('\n'))
        if (_isPrLiteral.hasMatch(line)) line.trim(),
    ];

/// The offending lines of one file: every hit not allowed for that file
/// (a whole-line match, never a substring).
List<String> offendersIn(String path, String source) {
  final normalized = path.replaceAll('\\', '/');
  final allowedHere = <String, int>{
    for (final e in _allowed.entries)
      if (normalized.endsWith(e.key)) ...e.value,
  };
  final seen = <String, int>{};
  final offenders = <String>[];
  for (final hit in findIsPrLiterals(source)) {
    final n = (seen[hit] ?? 0) + 1;
    seen[hit] = n;
    if (n > (allowedHere[hit] ?? 0)) offenders.add(hit);
  }
  return offenders;
}

void main() {
  group('scanner (proves the ban can fire)', () {
    test('flags a stored-flag read in every spelling', () {
      expect(findIsPrLiterals("final p = log['is_pr'] == true;"), hasLength(1));
      expect(findIsPrLiterals('if (m["is_pr"] == true) n++;'), hasLength(1));
      expect(findIsPrLiterals("const k = 'is_pr';"), hasLength(1));
      expect(findIsPrLiterals("  case {'is_pr': true}:"), hasLength(1));
    });

    test('ignores is_pro, other words and comments', () {
      expect(findIsPrLiterals("final p = data['is_pro'] == true;"), isEmpty);
      expect(findIsPrLiterals("final k = 'is_pr_count';"), isEmpty);
      expect(findIsPrLiterals("// reads log['is_pr']"), isEmpty);
      expect(findIsPrLiterals("/* log['is_pr'] */ final x = 1;"), isEmpty);
      expect(findIsPrLiterals("/*\n log['is_pr']\n*/\nfinal x = 1;"), isEmpty);
    });

    // B-pass 31-F1: the old line scanner opened a block at the `/*` of
    // `lib/features/*/x` inside a `//` comment and skipped the rest of the
    // file; a `/*` inside a string did the same.
    test('a /* inside a line comment or a string does not hide later lines',
        () {
      expect(
          findIsPrLiterals(
              "// see lib/features/*/providers/\nfinal p = log['is_pr'];"),
          hasLength(1));
      expect(
          findIsPrLiterals(
              "final g = 'lib/*';\nfinal p = log['is_pr'];"),
          hasLength(1));
      expect(
          findIsPrLiterals(
              "/* a\n b */ final p = log['is_pr'];\nfinal q = 1;"),
          ["final p = log['is_pr'];"],
          reason: 'a multi-line block keeps the line structure');
    });

    test('an allowed line passes only in its own file, and only whole', () {
      const file = 'lib/core/services/sync/sync_workout.dart';
      expect(offendersIn(file, "      'is_pr': isPr,"), isEmpty);
      expect(offendersIn('C:\\r\\lib\\core\\services\\sync\\sync_workout.dart',
          "      'is_pr': isPr,"), isEmpty);
      // The same line in another file is an offender.
      expect(offendersIn('lib/features/train/x.dart', "'is_pr': isPr,"),
          hasLength(1));
      // A read hidden on an allowed line's prefix is not the whole line.
      expect(offendersIn(file, "'is_pr': isPr, x = log['is_pr'];"),
          hasLength(1));
      // B-pass 31-F2: a second copy of an allowed line is an offender.
      expect(offendersIn(file, "'is_pr': isPr,\nx = {'is_pr': isPr,"),
          hasLength(1));
      // The pre-v1.3 fingerprint read of the HIVE row is an offender.
      expect(offendersIn(file, "isPr: logMap['is_pr']);"), hasLength(1));
      // The receipt's old read is an offender.
      expect(
          offendersIn('lib/features/train/widgets/workout_receipt_card.dart',
              "final isPr = log['is_pr'] as bool? ?? false;"),
          hasLength(1));
    });
  });

  test('no file under lib/ reads the stored is_pr flag', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      for (final hit in offendersIn(f.path, f.readAsStringSync())) {
        offenders.add('${f.path}: $hit');
      }
    }
    expect(offenders, isEmpty,
        reason: 'read a row\'s PR state through the app\'s PR rule '
            '(DevicePrFlags / prFlagDetailsOf), never the stored is_pr');
  });

  test('every allowed line still exists (a stale allowlist is a finding)', () {
    for (final e in _allowed.entries) {
      final hits = findIsPrLiterals(File(e.key).readAsStringSync());
      for (final a in e.value.entries) {
        expect(hits.where((h) => h == a.key).length, a.value,
            reason: '${e.key}: ${a.key} (exact count)');
      }
    }
  });
}
