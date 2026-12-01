// scripts/forbidden_patterns_lib.dart
//
// The ONE reader of the `forbidden_legacy_patterns:` blocks of
// `docs/sot_registry.yaml`, shared by Gate 50
// (`check_reader_manifest_complete.dart`), Gate 8 (`check_naming_audit.dart`)
// and the Gate 8 mirror test (`test/contracts/naming_audit_test.dart`).
//
// Why it exists (2026-12-01, diagnose c4e9a1): both gates read the values
// with hand parsers that never decoded YAML escapes. The registry writes a
// regex backslash as `\\` inside a double-quoted value, so `log\\['x'\\]`
// compiled to "log\" plus a one-character class and could never match the
// code it forbids. Gate 50 also fell back to `RegExp.escape` on a compile
// error, and Gate 8 skipped a bad regex with a warning: both turned a broken
// rule into a silent pass. Here a value is decoded the YAML way, an escape
// the registry does not use is an error, and a regex that does not compile
// is an error. Nothing is skipped silently.
//
// No `exit`, no I/O: callers read the file and decide the exit code.

/// One `- { pattern: "...", reason: "...", allow_files: "..." }` entry.
class ForbiddenPatternEntry {
  const ForbiddenPatternEntry({
    required this.pattern,
    required this.reason,
    required this.allowFiles,
    required this.line,
  });

  /// The decoded regex source.
  final String pattern;
  final String reason;

  /// Repo-relative paths exempt from THIS pattern only.
  final List<String> allowFiles;

  /// 1-based line in the registry.
  final int line;

  /// Compiles [pattern]; a regex that does not compile throws a
  /// [FormatException] naming the registry line (never a fallback).
  RegExp compile({bool multiLine = false}) {
    try {
      return RegExp(pattern, multiLine: multiLine);
    } on FormatException catch (e) {
      throw FormatException(
          'sot_registry.yaml:$line: forbidden pattern does not compile '
          '(${e.message}): $pattern');
    }
  }
}

/// Decodes the inside of a YAML double-quoted scalar, for the escapes the
/// registry uses: `\\` -> `\` and `\"` -> `"`. Any other escape (YAML would
/// read `\n` as a newline and reject `\.`) throws, so a value written with a
/// single backslash is caught instead of meaning something else.
String decodeYamlDoubleQuoted(String raw) {
  final out = StringBuffer();
  var i = 0;
  while (i < raw.length) {
    final c = raw[i];
    if (c != r'\') {
      out.write(c);
      i++;
      continue;
    }
    if (i + 1 >= raw.length) {
      throw FormatException('a trailing backslash in "$raw"');
    }
    final e = raw[i + 1];
    if (e == r'\' || e == '"') {
      out.write(e);
      i += 2;
      continue;
    }
    throw FormatException(
        'unsupported escape "\\$e" in "$raw" (write a regex backslash as \\\\)');
  }
  return out.toString();
}

/// The value of `key:` on a flow-mapping [line], decoded: a double-quoted
/// value through [decodeYamlDoubleQuoted], a single-quoted one with `''`
/// read as `'`. Null when the key is absent or its value is not quoted.
String? readYamlQuotedValue(String line, String key) {
  final ix = line.indexOf(key);
  if (ix < 0) return null;
  final after = line.substring(ix + key.length).trim();
  if (after.isEmpty) return null;
  final quote = after[0];
  if (quote == '"') {
    var i = 1;
    while (i < after.length) {
      final c = after[i];
      if (c == r'\' && i + 1 < after.length) {
        i += 2;
        continue;
      }
      if (c == '"') return decodeYamlDoubleQuoted(after.substring(1, i));
      i++;
    }
    return null;
  }
  if (quote == "'") {
    final buf = StringBuffer();
    var i = 1;
    while (i < after.length) {
      final c = after[i];
      if (c == "'") {
        if (i + 1 < after.length && after[i + 1] == "'") {
          buf.write("'");
          i += 2;
          continue;
        }
        return buf.toString();
      }
      buf.write(c);
      i++;
    }
    return null;
  }
  return null;
}

final RegExp _blockHeader = RegExp(r'^\s{4}forbidden_legacy_patterns:\s*$');
final RegExp _entryLine = RegExp(r'^\s{6}-\s*\{');
final RegExp _blockEnd = RegExp(r'^\s{0,4}\S');

/// Every `- { pattern: ... }` entry inside a `forbidden_legacy_patterns:`
/// block (4-space key, 6-space entries). Comment lines are skipped. A value
/// that does not decode throws a [FormatException] naming the line.
List<ForbiddenPatternEntry> extractForbiddenPatterns(String registry) {
  final out = <ForbiddenPatternEntry>[];
  final lines = registry.split('\n');
  var inBlock = false;
  for (var n = 0; n < lines.length; n++) {
    final line = lines[n];
    if (line.trim().startsWith('#')) continue;
    if (_blockHeader.hasMatch(line)) {
      inBlock = true;
      continue;
    }
    if (!inBlock) continue;
    if (_entryLine.hasMatch(line)) {
      String? pat;
      String? rsn;
      String? allowRaw;
      try {
        pat = readYamlQuotedValue(line, 'pattern:');
        rsn = readYamlQuotedValue(line, 'reason:');
        allowRaw = readYamlQuotedValue(line, 'allow_files:');
      } on FormatException catch (e) {
        throw FormatException('sot_registry.yaml:${n + 1}: ${e.message}');
      }
      if (pat == null) continue;
      final allow = allowRaw == null
          ? const <String>[]
          : allowRaw
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();
      out.add(ForbiddenPatternEntry(
          pattern: pat, reason: rsn ?? '', allowFiles: allow, line: n + 1));
      continue;
    }
    if (_blockEnd.hasMatch(line)) inBlock = false;
  }
  return out;
}
