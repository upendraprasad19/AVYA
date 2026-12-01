// scripts/check_naming_audit.dart
//
// Gate: 8
//
// Gate 8: Forbidden legacy patterns absent.
//
// For every concept's forbidden_legacy_patterns[] in docs/sot_registry.yaml,
// source-grep lib/ (.dart files only) and assert each pattern is absent.
//
// Exit 0 = pass (all patterns absent).
// Exit 1 = fail (any violation found — hard-fail, no warn-only mode).
//
// T2.3 naming-drift cleanup completed 2026-05-10 — threshold removed.
//
// Usage: dart run scripts/check_naming_audit.dart

import 'dart:io';

import 'forbidden_patterns_lib.dart';

// Files/directories that are allowed to contain forbidden patterns
// because they are the tests / audit docs that reference them as data.
// NOTE: tests/, integration_test/, and supabase/functions/ are excluded
// from the scan entirely (see scanDirs below) — forbidden patterns only
// apply to production lib/ code.
const _allowedPathFragments = [
  'scripts/check_naming_audit.dart',
  'docs/sot_registry.yaml',
  'docs/diagnoses/',
  'CLAUDE.md',
  'MEMORY.md',
  // nutrition_screen.dart is the CANONICAL surface for food-log delete.
  // Its single call to .deleteFoodLog inside _confirmAndDeleteFoodLog IS
  // the pattern the registry wants — not a bypass of it.
  'lib/features/nutrition/screens/nutrition_screen.dart',
];

void main(List<String> args) async {
  final projectRoot = Directory.current.path;
  final registryFile = File('$projectRoot/docs/sot_registry.yaml');

  if (!registryFile.existsSync()) {
    stderr.writeln('[Gate 8] ERROR: docs/sot_registry.yaml not found');
    exit(1);
  }

  final registryContent = registryFile.readAsStringSync();

  // ── 1. Extract forbidden_legacy_patterns ────────────────────────────────
  // Through the shared lib (diagnose c4e9a1): every entry, decoded, with its
  // allow_files; a value that does not decode or a regex that does not
  // compile FAILS the gate (it used to be skipped with a warning, and an
  // entry carrying allow_files was never read at all).
  final List<ForbiddenPatternEntry> patterns;
  try {
    patterns = extractForbiddenPatterns(registryContent);
    for (final e in patterns) {
      e.compile(multiLine: true);
    }
  } on FormatException catch (e) {
    stderr.writeln('[Gate 8] FAIL — ${e.message}');
    exit(1);
  }

  if (patterns.isEmpty) {
    stdout.writeln(
        '[Gate 8] PASS — no forbidden_legacy_patterns defined in registry.');
    exit(0);
  }

  // ── 2. Collect files to scan ─────────────────────────────────────────────

  // Only scan production lib/ code. Tests, integration_test, and Edge Functions
  // are excluded: tests use synthetic Hive fixtures that may reference legacy
  // field names intentionally; Edge Functions have their own type contracts;
  // the goal of this gate is to prevent drift in Flutter production code.
  final scanDirs = ['lib'];
  final scanExtensions = {'.dart', '.ts'};

  final filesToScan = <({String relPath, String content})>[];
  for (final dirName in scanDirs) {
    final dir = Directory('$projectRoot/$dirName');
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final ext = _extension(entity.path);
      if (!scanExtensions.contains(ext)) continue;
      filesToScan.add((
        relPath: entity.path
            .replaceAll('\\', '/')
            .replaceFirst('$projectRoot/', ''),
        content: entity.readAsStringSync(),
      ));
    }
  }

  // ── 3. Run each pattern against all files ────────────────────────────────
  // Through the lib's one scan (B-pass F1): the path skip list here, each
  // entry's own allow_files and the comment-line skip live in
  // scanForbiddenPatterns, which the mirror test runs too.

  final violations =
      scanForbiddenPatterns(patterns, filesToScan, isAllowed: _isAllowed);

  // ── 4. Report ────────────────────────────────────────────────────────────

  if (violations.isEmpty) {
    stdout.writeln('[Gate 8] PASS — no forbidden legacy patterns found'
        ' (${patterns.length} patterns checked across ${filesToScan.length} files).');
    exit(0);
  }

  final limit = violations.take(20).toList();

  stderr.writeln(
      '\n[Gate 8] FAIL — ${violations.length} forbidden-pattern violations:');
  for (final v in limit) {
    stderr.writeln('  ${v.file}:${v.line} — pattern: ${v.pattern}');
    stderr.writeln('    reason: ${v.reason}');
    if (v.lineContent.isNotEmpty) {
      stderr.writeln('    line: ${v.lineContent}');
    }
  }
  if (violations.length > 20) {
    stderr.writeln('  ... and ${violations.length - 20} more.');
  }
  exit(1);
}

// ── Helpers ──────────────────────────────────────────────────────────────────

bool _isAllowed(String relPath) {
  for (final fragment in _allowedPathFragments) {
    if (relPath.contains(fragment)) return true;
  }
  return false;
}

String _extension(String path) {
  final idx = path.lastIndexOf('.');
  if (idx == -1) return '';
  return path.substring(idx);
}
