// OI-538 Landing 4e-i-b3-ii-a (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b3-ii-a" F, v1.1, v1.3): no device code reads an exercise-log row's
// stored `is_pr` flag. Every reader of a row's PR state uses the app's ONE PR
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

final RegExp _isPrLiteral = RegExp(r"""['"]is_pr['"]""");

/// (file, exact trimmed line). Writes and output keys, never a read of a
/// device row's stored flag.
const Map<String, Set<String>> _allowed = {
  // Permanent: the push payload key; the restore fingerprint (the CLOUD row's
  // own flag, `map` = the cloud row).
  'lib/core/services/sync/sync_workout.dart': {
    "'is_pr': isPr,",
    "isPr: map['is_pr'] ?? false);",
    // b3-ii-b deletes: the restore writer's copy of the cloud flag.
    "'is_pr': map['is_pr'] ?? false,",
  },
  // Permanent: two snapshot OUTPUT keys holding the rule's answer.
  'lib/features/ai_coach/services/ai_snapshot_builder.dart': {
    "'is_pr': ?isPr,",
    "'is_pr': hit.flag.isPr,",
  },
  // b3-ii-b deletes: the stored flag's two writers.
  'lib/core/services/workout_write_service.dart': {
    "entry['is_pr'] = _rescanPrFor(box, storedName, dateStr, maxWeight);",
    "final mut = <String, dynamic>{...entry.value, 'is_pr': isPr};",
  },
};

/// The comment-stripped, trimmed text of every line of [source] holding the
/// literal.
List<String> findIsPrLiterals(String source) {
  final hits = <String>[];
  var inBlock = false;
  for (var line in source.split('\n')) {
    if (inBlock) {
      final end = line.indexOf('*/');
      if (end < 0) continue;
      line = line.substring(end + 2);
      inBlock = false;
    }
    while (true) {
      final start = line.indexOf('/*');
      if (start < 0) break;
      final end = line.indexOf('*/', start + 2);
      if (end < 0) {
        line = line.substring(0, start);
        inBlock = true;
        break;
      }
      line = line.substring(0, start) + line.substring(end + 2);
    }
    final slashes = line.indexOf('//');
    if (slashes >= 0) line = line.substring(0, slashes);
    if (_isPrLiteral.hasMatch(line)) hits.add(line.trim());
  }
  return hits;
}

/// The offending lines of one file: every hit not allowed for that file
/// (a whole-line match, never a substring).
List<String> offendersIn(String path, String source) {
  final normalized = path.replaceAll('\\', '/');
  final allowedHere = _allowed.entries
      .where((e) => normalized.endsWith(e.key))
      .expand((e) => e.value)
      .toSet();
  return [
    for (final hit in findIsPrLiterals(source))
      if (!allowedHere.contains(hit)) hit,
  ];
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
      final hits = findIsPrLiterals(File(e.key).readAsStringSync()).toSet();
      for (final line in e.value) {
        expect(hits, contains(line), reason: '${e.key}: $line');
      }
    }
  });
}
