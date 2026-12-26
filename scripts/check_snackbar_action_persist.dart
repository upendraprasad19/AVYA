// scripts/check_snackbar_action_persist.dart
//
// Gate (OI-676, diagnose in docs/diagnoses/2026-12-11-snackbar-action-persist-*.md):
// a `SnackBar(...)` with an `action:` must also say `persist: false`.
//
// Why: Flutter 3.41.4 defaults `persist` to `action != null`
// (snack_bar.dart:303) and a persistent bar ignores its `duration`
// (scaffold.dart:622), so an UNDO bar stays on every tab until tapped, and a
// stray late tap restores an old deletion.
//
// The scan is `scripts/snackbar_persist_lib.dart` (strings and comments
// blanked, depth-1 argument walk). Usage: dart run scripts/check_snackbar_action_persist.dart

import 'dart:io';

import 'snackbar_persist_lib.dart';

void main() {
  final lib = Directory('lib');
  if (!lib.existsSync()) {
    stderr.writeln('[snackbar-action-persist] FAIL: lib/ does not exist');
    exit(1);
  }
  final findings = <SnackBarPersistFinding>[];
  var snackBars = 0;
  for (final f in lib.listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart')) continue;
    final rel = f.path.replaceAll('\\', '/');
    final src = f.readAsStringSync();
    snackBars += countSnackBars(src);
    findings.addAll(findActionSnackBarsWithoutPersist(src, file: rel));
  }
  if (snackBars == 0) {
    stderr.writeln('[snackbar-action-persist] FAIL: scanned lib/ and saw no '
        'SnackBar( at all; the scan is broken.');
    exit(1);
  }
  if (findings.isNotEmpty) {
    stderr.writeln('[snackbar-action-persist] FAIL: ${findings.length} '
        'SnackBar(s) with an action and no `persist: false`:');
    for (final x in findings) {
      stderr.writeln('  - $x');
    }
    stderr.writeln('Add `persist: false,` to the SnackBar (Flutter 3.41.4 '
        'makes an action bar persistent and ignores its duration).');
    exit(1);
  }
  stdout.writeln('[snackbar-action-persist] OK: $snackBars SnackBar( sites '
      'scanned; every one with an action says persist: false.');
}
