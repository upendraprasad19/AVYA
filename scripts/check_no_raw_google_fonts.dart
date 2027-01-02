// scripts/check_no_raw_google_fonts.dart
//
// Gate: 37
//
// No file under lib/ names the `google_fonts` package. The three families lie in
// the app (assets/fonts/, OI-773) and `lib/core/theme/typography.dart` builds every
// style from them; the package fetched them from Google at run time and gave each
// style a family of one weight. Until OI-773 this gate asked that DM Sans went
// through typography.dart only (tech-debt audit 2026-05-20, finding C2: 188 call
// sites); that file is held to it too now.
//
// Exit 0 = pass.
// Exit 1 = fail.

import 'dart:io';

void main(List<String> args) async {
  final warnOnly = args.contains('--warn-only');
  final libDir = Directory('lib');
  if (!libDir.existsSync()) {
    stdout.writeln('[Gate 37] SKIP: lib/ not present.');
    exit(0);
  }

  final pattern = RegExp(r'package:google_fonts/|\bGoogleFonts\b');

  final violations = <String>[];
  for (final entity in libDir.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final content = entity.readAsStringSync();
    for (final m in pattern.allMatches(content)) {
      // Compute line number from match offset.
      final prefix = content.substring(0, m.start);
      final lineNum = prefix.split('\n').length;
      violations.add('${entity.path}:$lineNum');
    }
  }

  final tag = warnOnly ? '[Gate 37 WARN]' : '[Gate 37]';
  if (violations.isEmpty) {
    stdout.writeln('$tag PASS: no file under lib/ names the google_fonts package.');
    exit(0);
  }
  final levelTag = warnOnly ? '$tag WARN' : '$tag FAIL';
  stderr.writeln('$levelTag: ${violations.length} place(s) that name google_fonts:');
  for (final v in violations.take(10)) {
    stderr.writeln('  - $v');
  }
  if (violations.length > 10) stderr.writeln('  ... and ${violations.length - 10} more');
  stderr.writeln('');
  stderr.writeln('Fix: use AppTypography.<scale>.copyWith(...) (lib/core/theme/typography.dart).');
  exit(warnOnly ? 0 : 1);
}
