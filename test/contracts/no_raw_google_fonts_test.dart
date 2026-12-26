// Regression test for tech-debt audit 2026-05-20, finding C2:
// typography codemod.
//
// Before C2: 188 ad-hoc `GoogleFonts.getFont('DM Sans', ...)` callsites
// inlined across feature code (defeats font caching, theme overrides,
// palette-swap). AppTypography existed as SoT but only ~2 files used it.
//
// After C2 (2026-05-21, `feat/tech-debt-audit-resume-4`):
// - All DM Sans usage routed through `AppTypography.<scale>` /
//   `AppTypography.dmSansFamily()`.
// - Gate 37 (`scripts/check_no_raw_google_fonts.dart`) flipped to
//   hard-fail (exit 1 on any direct `GoogleFonts.getFont('DM Sans'...)`
//   outside `lib/core/theme/typography.dart`).
//
// Since OI-773 the families are files of the app and nothing under lib/ may
// name the package. This contract test invokes the gate and asserts exit 0, and
// that a planted file fails it.
//
// closes-diagnose: 2026-05-21-typography-codemod-C2

@Timeout(Duration(minutes: 3))
library;

// TIMEOUT RAISED FROM THE 30s DEFAULT (2026-08-13, diagnose 4f2a9e).
// This file spawns real subprocesses (`dart run` / shell), and a cold `dart run`
// costs seconds on its own — VM start plus kernel compile. Under the
// merge-commit regression-catalog walk, which runs ~700 tests concurrently,
// those subprocesses take long enough to blow the 30s PER-TEST default, and the
// walk reports failures for tests that pass standalone every time. Measured: one
// such file takes 33s wall with ZERO contention.
// Applied to the whole subprocess-spawning class, not only the files observed
// failing — fixing just the observed instances is what let this recur twice.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

void main() {
  test('Gate 37 fails a file under lib/ that names the package', () {
    final dir = Directory.systemTemp.createTempSync('gate37_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final gate = File('scripts/check_no_raw_google_fonts.dart').absolute.path;
    int run(String source, {String at = 'lib/core/theme/typography.dart'}) {
      File('${dir.path}/$at')
        ..createSync(recursive: true)
        ..writeAsStringSync(source);
      return runSpawn('dart', [gate],
              why: 'Gate 37 on a planted file',
              workingDirectory: dir.path,
              runInShell: true)
          .exitCode;
    }

    expect(run("const a = TextStyle(fontFamily: 'DM Sans');"), 0);
    expect(run("import 'package:google_fonts/google_fonts.dart';"), 1);
    expect(run("final a = GoogleFonts\n    .getFont('Fraunces');"), 1);
    // Everywhere under lib/, not in the theme's folder alone.
    expect(run("const a = TextStyle(fontFamily: 'DM Sans');"), 0);
    expect(run('final a = GoogleFonts.inter();', at: 'lib/features/home/widgets/x.dart'), 1);
  });

  test('Gate 37 — nothing under lib/ names the google_fonts package',
      () {
    // Windows requires `runInShell: true` (or `dart.bat`) because the
    // bare `dart` token is resolved by cmd.exe via PATHEXT, not directly
    // by CreateProcessW.
    final result = runSpawn(
      'dart',
      ['run', 'scripts/check_no_raw_google_fonts.dart'],
      why: 'Gate 37 check_no_raw_google_fonts',
      workingDirectory: Directory.current.path,
      runInShell: true,
    );
    final out = (result.stdout as String) + (result.stderr as String);
    expect(result.exitCode, 0,
        reason:
            'Gate 37 must exit 0. Use '
            'AppTypography.<scale>.copyWith(...) instead.\n\nGate output:\n$out');
  });
}
