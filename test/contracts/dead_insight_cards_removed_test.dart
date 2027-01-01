// OI-304 (plan docs/plans/athlete-state-as2a-dead-insight-cards.md): the two
// insight cards no screen built are gone, with the code only they used, and no
// live file or document names them. Reads files only.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The left boundary lets the live look-alikes through
/// (`ai_insight_card.dart`, `CoachDeepAnalysisCard`).
final _dead = RegExp(
  r'(?<![A-Za-z0-9_])(insight_card\.dart|deep_analysis_card\.dart|'
  r'InsightCard|DeepAnalysisCard|topInsightProvider|getTopInsight)'
  r'(?![A-Za-z0-9_])',
);

const _self = 'test/contracts/dead_insight_cards_removed_test.dart';

/// Each folder with the least number of files its walk must read (about nine in
/// ten of what it held on 2026-12-21), so a wrong path or a cut walk cannot pass.
const _roots = <String, int>{
  'lib': 750,
  'test': 1900,
  'integration_test': 30,
  'supabase': 670,
  'scripts': 250,
  'docs/architecture': 16,
};

const _files = <String>[
  'docs/sot_registry.yaml',
  'docs/naming_conventions.md',
  'CLAUDE.md',
];

/// A stray byte that is not UTF-8 must not hide the rest of a file; only a
/// binary file (a NUL byte) is left out.
String? _text(File f) {
  final bytes = f.readAsBytesSync();
  return bytes.contains(0) ? null : utf8.decode(bytes, allowMalformed: true);
}

void main() {
  test('no live file or document names them or carries their name', () {
    final hits = <String>[];
    void scan(String path, String text) {
      final lines = text.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final m = _dead.firstMatch(lines[i]);
        if (m != null) hits.add('$path:${i + 1} ${m.group(0)}');
      }
    }

    _roots.forEach((root, least) {
      var read = 0;
      for (final f in Directory(root)
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()) {
        final path = f.path.replaceAll(r'\', '/');
        if (path == _self) continue;
        if (_dead.hasMatch(path)) hits.add('$path: the file itself');
        final text = _text(f);
        if (text == null) continue;
        read++;
        scan(path, text);
      }
      expect(read, greaterThanOrEqualTo(least), reason: root);
    });
    for (final path in _files) {
      scan(path, File(path).readAsStringSync());
    }
    expect(hits, isEmpty);
  });

  test('the matcher sees each dead name and none of the live ones', () {
    for (final dead in [
      "import '../widgets/insight_card.dart';",
      'widgets/deep_analysis_card.dart',
      'InsightCard(',
      'const DeepAnalysisCard({',
      'ref.watch(topInsightProvider)',
      '.getTopInsight()',
    ]) {
      expect(_dead.hasMatch(dead), isTrue, reason: dead);
    }
    for (final live in [
      "import '../widgets/ai_insight_card.dart';",
      "import '../../widgets/coach_deep_analysis_card.dart';",
      'AiInsightCard(',
      'CoachDeepAnalysisCard(),',
    ]) {
      expect(_dead.hasMatch(live), isFalse, reason: live);
    }
  });
}
