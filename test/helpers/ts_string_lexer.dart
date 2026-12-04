// A small TypeScript string-literal lexer for source-reading tests
// (OI-538 Landing 3d-iii, test/contracts/server_text_snapshot_paths_test.dart).
//
// It returns every string literal in a .ts source: "double", 'single' and
// `template` literals, escapes decoded, each `${...}` expression replaced by
// one U+0000 placeholder (so no word or path runs across it). Line and block
// comments are skipped, regex literals are skipped (a `/` after an operator,
// an opening bracket, a comma, `return`, or at the start), and a literal that
// is a module specifier (`from "..."`, `import "..."`, `import("...")`) is
// flagged so callers can leave it out.

class TsLiteral {
  const TsLiteral(this.text,
      {required this.isImport, required this.offset, required this.end});
  final String text;
  final bool isImport;

  /// The index of the opening quote and the index just past the closing one.
  final int offset;
  final int end;
}

const String kTsPlaceholder = '\u0000';

const String _regexAfter = '=(,:!&|?;{}[+-*%<>~^';

bool _isIdent(String c) {
  final u = c.codeUnitAt(0);
  return (u >= 0x30 && u <= 0x39) ||
      (u >= 0x41 && u <= 0x5a) ||
      (u >= 0x61 && u <= 0x7a) ||
      c == '_' ||
      c == r'$';
}

bool _isSpace(String c) => c == ' ' || c == '\n' || c == '\r' || c == '\t';

class _Read {
  const _Read(this.text, this.end);
  final String text;
  final int end;
}

String _escape(String c) {
  switch (c) {
    case 'n':
      return '\n';
    case 't':
      return '\t';
    case 'r':
      return '\r';
    case '0':
      return '\u0000';
    case '\n':
      return ''; // a line continuation
    default:
      return c; // \\ \' \" \` \$ and any other escaped char
  }
}

/// Reads the literal opening at [start]; returns its decoded text and the
/// index just past its closing quote.
_Read _readString(String src, int start) {
  final q = src[start];
  final buf = StringBuffer();
  var i = start + 1;
  final n = src.length;
  while (i < n && src[i] != q) {
    final c = src[i];
    if (c == r'\' && i + 1 < n) {
      final e = src[i + 1];
      if (e == 'u' && i + 5 < n && src[i + 2] != '{') {
        final hex = int.tryParse(src.substring(i + 2, i + 6), radix: 16);
        if (hex != null) {
          buf.writeCharCode(hex);
          i += 6;
          continue;
        }
      }
      buf.write(_escape(e));
      i += 2;
      continue;
    }
    if (q == '`' && c == r'$' && i + 1 < n && src[i + 1] == '{') {
      i = _skipExpression(src, i + 2);
      buf.write(kTsPlaceholder);
      continue;
    }
    buf.write(c);
    i++;
  }
  return _Read(buf.toString(), i < n ? i + 1 : n);
}

/// Skips a `${...}` expression body starting just after `${`; returns the
/// index just past its closing `}`. Nested strings, templates, braces and
/// comments are honoured (a `//` comment inside `${...}` holding an
/// apostrophe once opened a 4,000-character runaway literal in
/// weekly-report/index.ts: Landing 3d-iii B-pass seat B).
int _skipExpression(String src, int start) {
  var depth = 1;
  var i = start;
  final n = src.length;
  while (i < n && depth > 0) {
    final c = src[i];
    if (src.startsWith('//', i)) {
      final j = src.indexOf('\n', i);
      i = j < 0 ? n : j;
      continue;
    }
    if (src.startsWith('/*', i)) {
      final j = src.indexOf('*/', i + 2);
      i = j < 0 ? n : j + 2;
      continue;
    }
    if (c == '"' || c == "'" || c == '`') {
      i = _readString(src, i).end;
      continue;
    }
    if (c == '{') depth++;
    if (c == '}') depth--;
    i++;
  }
  return i;
}

int _skipRegex(String src, int start) {
  var i = start + 1;
  var inClass = false;
  final n = src.length;
  while (i < n) {
    final c = src[i];
    if (c == r'\') {
      i += 2;
      continue;
    }
    if (c == '\n') return i; // not a regex after all; stop at the line end
    if (c == '[') inClass = true;
    if (c == ']') inClass = false;
    if (c == '/' && !inClass) {
      i++;
      while (i < n && _isIdent(src[i])) {
        i++;
      }
      return i;
    }
    i++;
  }
  return i;
}

List<TsLiteral> tsStringLiterals(String src) => _lex(src).literals;

/// [src] with every string literal's body replaced by `""` and every comment
/// by one space: the code alone, so a word found here is a key, a field or an
/// identifier, never prose (B-pass seat B: a `tool_field` entry used to pass
/// on a word that appeared only in a comment).
/// The index of the `}` that closes the `{` at [open] in [src], counting
/// braces outside string literals and comments; -1 when it never closes
/// (3d-iii delta seat D3: a fixed-indent search could end early or late).
int tsMatchingBrace(String src, int open) {
  final lexed = _lex(src);
  final skips = <(int, int)>[
    for (final l in lexed.literals) (l.offset, l.end),
    ...lexed.comments,
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var depth = 0;
  var k = 0;
  for (var i = open; i < src.length; i++) {
    while (k < skips.length && skips[k].$2 <= i) {
      k++;
    }
    if (k < skips.length && skips[k].$1 <= i) {
      i = skips[k].$2 - 1;
      continue;
    }
    final c = src[i];
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

String tsCodeOnly(String src) {
  final lexed = _lex(src);
  final cuts = <(int, int, String)>[
    for (final l in lexed.literals) (l.offset, l.end, '""'),
    for (final c in lexed.comments) (c.$1, c.$2, ' '),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final b = StringBuffer();
  var last = 0;
  for (final (from, to, put) in cuts) {
    if (from < last) continue;
    b.write(src.substring(last, from));
    b.write(put);
    last = to;
  }
  b.write(src.substring(last));
  return b.toString();
}

/// [src] with every comment blanked to spaces (newlines kept): string
/// literals stay, and every offset is the same as in [src].
String tsCommentsBlanked(String src) {
  final chars = src.split('');
  for (final (from, to) in _lex(src).comments) {
    for (var i = from; i < to && i < chars.length; i++) {
      if (chars[i] != '\n') chars[i] = ' ';
    }
  }
  return chars.join();
}

class _Lexed {
  _Lexed(this.literals, this.comments);
  final List<TsLiteral> literals;
  final List<(int, int)> comments;
}

_Lexed _lex(String src) {
  final out = <TsLiteral>[];
  final comments = <(int, int)>[];
  final n = src.length;
  var i = 0;
  var prevSig = ''; // last significant (non-space) char outside literals
  var prevWord = ''; // the identifier that ended at prevSig, if any
  var parenOwner = ''; // the identifier right before the last '('
  while (i < n) {
    final c = src[i];
    if (src.startsWith('//', i)) {
      final j = src.indexOf('\n', i);
      final e = j < 0 ? n : j;
      comments.add((i, e));
      i = e;
      continue;
    }
    if (src.startsWith('/*', i)) {
      final j = src.indexOf('*/', i + 2);
      final e = j < 0 ? n : j + 2;
      comments.add((i, e));
      i = e;
      continue;
    }
    if (c == '"' || c == "'" || c == '`') {
      final isImport = prevWord == 'from' ||
          prevWord == 'import' ||
          (prevSig == '(' && parenOwner == 'import');
      final r = _readString(src, i);
      out.add(TsLiteral(r.text, isImport: isImport, offset: i, end: r.end));
      i = r.end;
      prevSig = c;
      prevWord = '';
      continue;
    }
    if (c == '/' &&
        (prevSig.isEmpty || _regexAfter.contains(prevSig) || prevWord == 'return')) {
      i = _skipRegex(src, i);
      prevSig = '/';
      prevWord = '';
      continue;
    }
    if (_isIdent(c)) {
      final s = i;
      while (i < n && _isIdent(src[i])) {
        i++;
      }
      prevWord = src.substring(s, i);
      prevSig = src[i - 1];
      continue;
    }
    if (!_isSpace(c)) {
      if (c == '(') parenOwner = prevWord;
      prevSig = c;
      prevWord = '';
    }
    i++;
  }
  return _Lexed(out, comments);
}
