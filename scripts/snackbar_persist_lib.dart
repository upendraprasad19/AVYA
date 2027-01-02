// scripts/snackbar_persist_lib.dart
//
// Pure scan behind scripts/check_snackbar_action_persist.dart (OI-676).
//
// Flutter 3.41.4 `SnackBar` sets `persist = persist ?? action != null`
// (snack_bar.dart:303), and a persistent bar ignores its `duration`
// (scaffold.dart:622). So a `SnackBar(... action: ...)` that does not say
// `persist: false` stays on screen until the user taps it. This scan finds
// every `SnackBar(` whose OWN argument list (depth 1) holds `action:` but no
// `persist: false`.

/// One offending `SnackBar(` call.
class SnackBarPersistFinding {
  final String file;
  final int line;
  final String reason;
  const SnackBarPersistFinding(this.file, this.line, this.reason);

  @override
  String toString() => '$file:$line  $reason';
}

/// The source with string contents and comments blanked (same length, same
/// newlines), so a `(`, `action:` or `//` inside a string or a comment never
/// reaches the depth walk. Handles `'...'`, `"..."`, raw strings, `'''...'''`
/// and `${ ... }` interpolation (which may itself hold strings). With
/// [keepStrings] only the comments are blanked.
String blankStringsAndComments(String src, {bool keepStrings = false}) {
  final out = StringBuffer();
  var i = 0;
  final n = src.length;

  void blank(int from, int to) {
    for (var k = from; k < to; k++) {
      out.write(src[k] == '\n' ? '\n' : ' ');
    }
  }

  // Returns the index just past the string that starts at [start].
  int skipString(int start) {
    var j = start;
    var raw = false;
    if (src[j] == 'r' && j + 1 < n && (src[j + 1] == '"' || src[j + 1] == "'")) {
      raw = true;
      j++;
    }
    final q = src[j];
    final triple = j + 2 < n && src[j + 1] == q && src[j + 2] == q;
    j += triple ? 3 : 1;
    while (j < n) {
      final c = src[j];
      if (!raw && c == r'\') {
        j += 2;
        continue;
      }
      if (!raw && c == r'$' && j + 1 < n && src[j + 1] == '{') {
        var depth = 1;
        j += 2;
        while (j < n && depth > 0) {
          final d = src[j];
          if (d == '{') {
            depth++;
          } else if (d == '}') {
            depth--;
          } else if (d == '"' || d == "'") {
            j = skipString(j);
            continue;
          }
          j++;
        }
        continue;
      }
      if (c == q) {
        if (!triple) return j + 1;
        if (j + 2 < n && src[j + 1] == q && src[j + 2] == q) return j + 3;
      } else if (!triple && c == '\n') {
        return j; // unterminated: stop at the line end rather than run on
      }
      j++;
    }
    return n;
  }

  while (i < n) {
    final c = src[i];
    if (c == '/' && i + 1 < n && src[i + 1] == '/') {
      var j = i;
      while (j < n && src[j] != '\n') {
        j++;
      }
      blank(i, j);
      i = j;
    } else if (c == '/' && i + 1 < n && src[i + 1] == '*') {
      var j = src.indexOf('*/', i + 2);
      j = j < 0 ? n : j + 2;
      blank(i, j);
      i = j;
    } else if (c == '"' ||
        c == "'" ||
        (c == 'r' &&
            i + 1 < n &&
            (src[i + 1] == '"' || src[i + 1] == "'") &&
            (i == 0 || !RegExp(r'[A-Za-z0-9_$]').hasMatch(src[i - 1])))) {
      final end = skipString(i);
      // Keep the opening quote so the shape stays readable; blank the rest.
      if (keepStrings) {
        out.write(src.substring(i, end));
      } else {
        out.write(' ');
        blank(i + 1, end);
      }
      i = end;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// Every `SnackBar(` in [source] whose own arguments hold `action:` without
/// `persist: false`. [file] is only used for the report.
List<SnackBarPersistFinding> findActionSnackBarsWithoutPersist(
  String source, {
  String file = '<source>',
}) {
  final code = blankStringsAndComments(source);
  final findings = <SnackBarPersistFinding>[];
  // `\bSnackBar\s*\(` never matches `SnackBarAction(` or `SnackBarThemeData(`.
  final re = RegExp(r'\bSnackBar\s*(?:\.\s*new\s*)?\(');
  for (final m in re.allMatches(code)) {
    final open = m.end - 1;
    var depth = 0;
    var i = open;
    var hasAction = false;
    String? persistValue;
    while (i < code.length) {
      final ch = code[i];
      if (ch == '(' || ch == '[' || ch == '{') {
        depth++;
      } else if (ch == ')' || ch == ']' || ch == '}') {
        depth--;
        if (depth == 0) break;
      } else if (depth == 1) {
        if (_argStart(code, i, 'action')) {
          hasAction = true;
        } else if (_argStart(code, i, 'persist')) {
          var j = i + 'persist'.length;
          while (j < code.length && code[j] != ':') {
            j++;
          }
          j++;
          final b = StringBuffer();
          var d = 0;
          while (j < code.length) {
            final c = code[j];
            if (c == '(' || c == '[' || c == '{') d++;
            if (c == ')' || c == ']' || c == '}') {
              if (d == 0) break;
              d--;
            }
            if (c == ',' && d == 0) break;
            b.write(c);
            j++;
          }
          persistValue = b.toString().trim();
        }
      }
      i++;
    }
    if (hasAction && persistValue != 'false') {
      final line = '\n'.allMatches(code.substring(0, m.start)).length + 1;
      findings.add(SnackBarPersistFinding(
        file,
        line,
        persistValue == null
            ? 'SnackBar has `action:` and no `persist: false` (the bar ignores '
                'its duration and never goes away)'
            : 'SnackBar has `action:` and `persist: $persistValue` (must be '
                '`persist: false`)',
      ));
    }
  }
  return findings;
}

/// Number of `SnackBar(` constructions in [source] (a sanity count for the
/// real-tree run: a scan that sees none is not scanning).
int countSnackBars(String source) =>
    RegExp(r'\bSnackBar\s*(?:\.\s*new\s*)?\(').allMatches(blankStringsAndComments(source)).length;

/// A named argument `name:` that starts right after `(` or `,` (skipping
/// whitespace), so `backgroundAction:` or a nested field never matches.
bool _argStart(String code, int i, String name) {
  if (!code.startsWith(name, i)) return false;
  var k = i + name.length;
  while (k < code.length && (code[k] == ' ' || code[k] == '\t')) {
    k++;
  }
  if (k >= code.length || code[k] != ':') return false;
  var j = i - 1;
  while (j >= 0 &&
      (code[j] == ' ' || code[j] == '\n' || code[j] == '\r' || code[j] == '\t')) {
    j--;
  }
  if (j < 0) return false;
  return code[j] == '(' || code[j] == ',';
}
