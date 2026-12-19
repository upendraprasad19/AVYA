// Rule 25 (CLAUDE.md §4.4): every coach tool and every Edge Function
// directory has rows in docs/architecture/coach-one-rule.md, and each row's
// status is honest.
//
// What is checked (all pure functions over an in-memory map path -> text, each
// file read once; the mutants are tests in this file):
//   T1  the `tool:` surfaces equal the tools of registry.ts ALL_TOOLS, the
//       `fn:` surfaces equal the function directories holding index.ts.
//   T2  the table grammar and presence rules, the `own:` path rules included.
//   T3  `pinned`: a Dart test imports the App file, names the fixture and the
//       App symbol; a Deno test names the fixture and imports the Port symbol.
//   T3b `pinned`: the surface's own code imports the Port symbol.
//   T3c `pinned`: the App symbol is used in lib/ (a declaration and a use).
//   T4  `test:` rows cite a real test holding the symbols and the Fixture;
//       `OI-<n>` rows cite an OPEN / IN_PROGRESS board entry whose Surfaces
//       line lists the surface.
//   T5  prints the self-attested rows (`none:`, `test:`, `own:`).
//   T6  every two-sided fixture is some row's Fixture.
//   T7  every OPEN / IN_PROGRESS "(one rule, OI-538 4f)" board entry's
//       Surfaces line is matched by an OI row for each listed surface.
//
// Stated limits:
//   - The TS side uses tsStringLiterals / tsCodeOnly (test/helpers/
//     ts_string_lexer.dart) as they are. The Dart side is LINE based: a line
//     whose trimmed start is `//`, `*` or `/*` is a comment; on other lines a
//     `//` outside quotes ends the line. A symbol on a code line counts even
//     inside a string or interpolation there (a false pass, read at review).
//   - T3b reads import clauses: an imported but unused symbol keeps a row
//     `pinned`. T3 proves a test names the fixture and the symbol, not that
//     the fixture's cases are asserted against it.
//   - T1 is surface level: deleting one row of a surface that keeps other
//     rows is caught only when that row was the surface's only citation of
//     an OI (T7) or the only row naming its fixture (T6).
//   - An `own:` path proves the cited doc names the surface, not that it
//     decided that row (the reason is read at review).
//   - Import and export lines never count as a use of a Dart symbol.
//   - `test:`, `own:` and `none:` rows are self-attested and read at every
//     review. CI's clean checkout is the authoritative run.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/ts_string_lexer.dart';

const String kDocPath = 'docs/architecture/coach-one-rule.md';
const String kRegistryPath = 'supabase/functions/_shared/tools/registry.ts';
const String kBoardPath = 'docs/audit/open_issues.md';
const String kTestdataDir = 'supabase/functions/_shared/testdata/';
const String kHeader = '| Surface | States | App rule | Port | Fixture | Status |';

/// Port aliases a surface may import in place of the canonical name.
const Map<String, String> kPortAliases = {
  'kRankLadder': 'LADDER',
  'kRankGates': 'GATES',
};

/// Fixtures named by one side only, never a row's Fixture by T6.
bool isOneSidedFixture(String base) =>
    base == 'rank_eta_fixture.json' ||
    base == 'server_text_words.json' ||
    base.contains('_pre_') ||
    base.startsWith('parity_texts_') ||
    base.startsWith('tool_declarations_') ||
    base.startsWith('revenuecat_customer_');

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

/// A walked path is kept unless one of its segments starts with `.` or is
/// `node_modules` (a relative walk root, so a checkout path never matters;
/// an absolute root inside `.claude/` keeps nothing and the floors go red).
bool keepPath(String path) {
  for (final seg in path.split('/')) {
    if (seg.isEmpty) continue;
    if (seg.startsWith('.') && seg != '.' && seg != '..') return false;
    if (seg == 'node_modules') return false;
  }
  return true;
}

Iterable<String> _walk(String root, bool Function(String) want) sync* {
  final dir = Directory(root);
  if (!dir.existsSync()) return;
  for (final e in dir.listSync(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final p = e.path.replaceAll('\\', '/');
    if (!keepPath(p) || !want(p)) continue;
    yield p;
  }
}

Map<String, String> loadRepo() {
  final out = <String, String>{};
  void add(String p) => out[p] = File(p).readAsStringSync();
  for (final p in _walk('supabase/functions', (p) => p.endsWith('.ts'))) {
    add(p);
  }
  for (final p in _walk(kTestdataDir, (p) => p.endsWith('.json'))) {
    out[p] = '';
  }
  for (final p in _walk('test', (p) => p.endsWith('_test.dart'))) {
    add(p);
  }
  for (final p in _walk('lib', (p) => p.endsWith('.dart'))) {
    add(p);
  }
  for (final root in const ['docs/plans', 'docs/diagnoses', 'docs/architecture']) {
    for (final p in _walk(root, (p) => p.endsWith('.md'))) {
      add(p);
    }
  }
  add(kBoardPath);
  return out;
}

// ---------------------------------------------------------------------------
// Text helpers
// ---------------------------------------------------------------------------

// Lexing is the cost: every mutant re-runs every check over the same file
// texts, so results are memoised by the text's identity.
final Map<String, List<TsLiteral>> _litMemo = Map.identity();
final Map<String, String> _codeMemo = Map.identity();
final Map<String, List<String>> _dartMemo = Map.identity();
List<TsLiteral> _lits(String text) => _litMemo[text] ??= tsStringLiterals(text);
String _code(String text) => _codeMemo[text] ??= tsCodeOnly(text);
final Map<String, Map<String, bool>> _hasMemo = Map.identity();

/// `text.contains(token)`, memoised by the text's identity.
bool _has(String text, String token) => (_hasMemo[text] ??= {})[token] ??= text.contains(token);

RegExp wordRe(String w) =>
    RegExp('(?<![A-Za-z0-9_\$])${RegExp.escape(w)}(?![A-Za-z0-9_\$])');

/// A name that may hold `-` (a function directory) as a whole word.
RegExp nameRe(String w) =>
    RegExp('(?<![A-Za-z0-9_\$-])${RegExp.escape(w)}(?![A-Za-z0-9_\$-])');

/// Dart code lines (see the stated limits in the header).
List<String> dartCodeLines(String text) => _dartMemo[text] ??= _dartCodeLines(text);

List<String> _dartCodeLines(String text) {
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final t = raw.trimLeft();
    if (t.startsWith('//') || t.startsWith('*') || t.startsWith('/*')) continue;
    var quote = '';
    var cut = raw.length;
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (quote.isNotEmpty) {
        if (c == '\\') {
          i++;
        } else if (c == quote) {
          quote = '';
        }
        continue;
      }
      if (c == "'" || c == '"') {
        quote = c;
      } else if (c == '/' && i + 1 < raw.length && raw[i + 1] == '/') {
        cut = i;
        break;
      }
    }
    out.add(raw.substring(0, cut));
  }
  return out;
}

/// The quoted strings on one Dart code line.
Iterable<String> dartQuoted(String line) =>
    _quotedRe.allMatches(line).map((m) => m.group(1) ?? m.group(2)!);

final RegExp _quotedRe = RegExp('\'([^\']*)\'|"([^"]*)"');

/// [base] is a whole path segment of [s] (segments split on `/` and the TS
/// placeholder U+0000; a Dart `'${root}x.json'` is not recognised: a red, never
/// a false pass).
bool hasSegment(String s, String base) =>
    s.split(RegExp('[/\u0000]')).contains(base);

bool dartNamesFixture(String text, String base) =>
    dartCodeLines(text).any((l) => dartQuoted(l).any((q) => hasSegment(q, base)));

bool tsNamesFixture(String text, String base) =>
    _lits(text).any((l) => !l.isImport && hasSegment(l.text, base));

bool _isImportLine(String l) {
  final t = l.trimLeft();
  return t.startsWith('import ') || t.startsWith('export ');
}

bool dartHasWord(String text, String w) {
  final re = wordRe(w);
  return dartCodeLines(text).any((l) => !_isImportLine(l) && re.hasMatch(l));
}

bool tsHasWord(String text, String w) => wordRe(w).hasMatch(_code(text));

int dartWordCount(String text, String w) {
  final re = wordRe(w);
  var n = 0;
  for (final l in dartCodeLines(text)) {
    if (!_isImportLine(l)) n += re.allMatches(l).length;
  }
  return n;
}

bool isTsTest(String p) => RegExp(r'[._]test\.ts$').hasMatch(p);

class TsImport {
  TsImport(this.resolved, this.names);

  /// The specifier resolved against the importing file's directory.
  final String resolved;

  /// The value names the clause imports (`X as Y` counts X; type-only names
  /// and `import type` / `export type` clauses are left out).
  final Set<String> names;
}

final Map<String, Map<String, List<TsImport>>> _importMemo = Map.identity();

/// Static `import ... from` / `export ... from` edges of a TS file.
List<TsImport> tsImports(String path, String text) =>
    (_importMemo[text] ??= {})[path] ??= _tsImports(path, text);

List<TsImport> _tsImports(String path, String text) {
  final dir = path.substring(0, path.lastIndexOf('/') + 1);
  final out = <TsImport>[];
  var prevEnd = 0;
  for (final lit in _lits(text)) {
    final start = prevEnd;
    prevEnd = lit.end;
    if (!lit.isImport) continue;
    final before = tsCodeOnly(text.substring(start, lit.offset));
    final m = RegExp(r'(import|export)\s+((?:type\s+)?)([\s\S]*?)\s*from\s*$').firstMatch(before);
    if (m == null || m.group(2)!.isNotEmpty) continue;
    final clause = m.group(3)!;
    final names = <String>{};
    final brace = RegExp(r'\{([^}]*)\}').firstMatch(clause);
    if (brace != null) {
      for (final part in brace.group(1)!.split(',')) {
        final t = part.trim();
        if (t.isEmpty || t.startsWith('type ')) continue;
        names.add(t.split(RegExp(r'\s+as\s+')).first.trim());
      }
    }
    final resolved = Uri.parse(dir).resolve(lit.text).path;
    out.add(TsImport(resolved, names));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Tools and directories
// ---------------------------------------------------------------------------

class ToolScan {
  ToolScan(this.files, this.problems);

  /// Tool name -> the one file holding its `name:`.
  final Map<String, String> files;
  final List<String> problems;
}

bool _isToolDefinitionFile(String p) {
  final m = RegExp(r'^supabase/functions/_shared/tools/([^/]+)/([^/]+\.ts)$').firstMatch(p);
  if (m == null) return false;
  final family = m.group(1)!;
  final file = m.group(2)!;
  if (family == '__tests__') return false;
  if (file == 'index.ts' || file == 'types.ts') return false;
  if (file.endsWith('_test.ts') || file.endsWith('.test.ts')) return false;
  return true;
}

ToolScan parseAllTools(Map<String, String> repo) {
  final problems = <String>[];
  final files = <String, String>{};
  final reg = repo[kRegistryPath];
  if (reg == null) return ToolScan(files, ['$kRegistryPath missing']);
  final code = _code(reg);
  final start = code.indexOf('const ALL_TOOLS');
  final end = start < 0 ? -1 : code.indexOf('];', start);
  if (start < 0 || end < 0) return ToolScan(files, ['ALL_TOOLS block not found']);
  final names = [
    for (final m in RegExp(r'^\s*(\w+)Tool,', multiLine: true)
        .allMatches(code.substring(start, end)))
      m.group(1)!,
  ];
  if (names.isEmpty) problems.add('ALL_TOOLS lists no tool');
  final open = RegExp(r'=\s*\[').firstMatch(code.substring(start, end));
  final body = open == null ? code.substring(start, end) : code.substring(start, end).substring(open.end);
  final residue = body.replaceAll(RegExp(r'^\s*\w+Tool,', multiLine: true), '').replaceAll(RegExp(r'[\s,]'), '');
  if (residue.isNotEmpty) {
    problems.add('ALL_TOOLS holds text the one-tool-per-line parse cannot read: ${residue.length > 60 ? residue.substring(0, 60) : residue}');
  }
  final nameKey = RegExp(r'(?<!\.)\bname\s*:\s*$');
  for (final name in names) {
    final holders = <String>[];
    for (final e in repo.entries) {
      if (!_isToolDefinitionFile(e.key) || !_has(e.value, name)) continue;
      final hit = _lits(e.value).any((l) =>
          !l.isImport && l.text == name && nameKey.hasMatch(e.value.substring(0, l.offset)));
      if (hit) holders.add(e.key);
    }
    if (holders.length != 1) {
      problems.add('tool $name: ${holders.length} definition files hold its name: (want 1) $holders');
    } else {
      files[name] = holders.single;
    }
  }
  return ToolScan(files, problems);
}

Set<String> functionDirs(Map<String, String> repo) => {
      for (final p in repo.keys)
        if (RegExp(r'^supabase/functions/([^/]+)/index\.ts$').firstMatch(p) case final m?)
          if (!m.group(1)!.startsWith('.') && !m.group(1)!.startsWith('_')) m.group(1)!,
    };

// ---------------------------------------------------------------------------
// The doc
// ---------------------------------------------------------------------------

class Ref {
  Ref(this.path, this.symbol);
  final String path;
  final String symbol;
  String get last => symbol.split('.').last;
  List<String> get parts => symbol.split('.');
}

class Row {
  Row({
    required this.line,
    required this.surface,
    required this.states,
    required this.app,
    required this.port,
    required this.fixture,
    required this.kind,
    required this.arg,
    required this.reason,
  });
  final int line;
  final String surface;
  final String states;
  final Ref? app;
  final Ref? port;
  final String? fixture;

  /// pinned | test | oi | own | none
  final String kind;
  final String arg;
  final String reason;

  String get surfaceName => surface.substring(surface.indexOf(':') + 1);
  bool get isTool => surface.startsWith('tool:');
  String? get fixtureBase => fixture?.split('/').last;
}

class ParsedDoc {
  ParsedDoc(this.rows, this.problems);
  final List<Row> rows;
  final List<String> problems;
}

final RegExp _refCell =
    RegExp(r'^`([^`\s]+)`\s+`([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)?)`$');
final RegExp _fixtureCell =
    RegExp(r'^`(supabase/functions/_shared/testdata/[^/`\s]+\.json)`$');
final RegExp _surfaceCell = RegExp(r'^`((?:tool|fn):[A-Za-z0-9_-]+)`$');

ParsedDoc parseDoc(String text, Map<String, String> repo) {
  final problems = <String>[];
  final rows = <Row>[];
  final lines = text.split('\n');
  var inFence = false;
  var headerAt = <int>[];
  final fenced = List<bool>.filled(lines.length, false);
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trimLeft().startsWith('```')) {
      inFence = !inFence;
      fenced[i] = true;
      continue;
    }
    fenced[i] = inFence;
    if (!inFence && lines[i].startsWith('|') && lines[i].trim() == kHeader) headerAt.add(i);
  }
  if (headerAt.length != 1) {
    problems.add('the header line must appear exactly once outside fences (found ${headerAt.length})');
    return ParsedDoc(rows, problems);
  }
  final seen = <String>{};
  for (var i = headerAt.single + 1; i < lines.length; i++) {
    final l = lines[i];
    if (fenced[i] || !l.startsWith('|')) {
      for (var j = i + 1; j < lines.length; j++) {
        if (!fenced[j] && lines[j].startsWith('|')) {
          problems.add('$kDocPath:${j + 1}: a table line after the table ended at line ${i + 1}');
          break;
        }
      }
      break;
    }
    if (RegExp(r'^\|[\s|:-]+\|?\s*$').hasMatch(l)) continue;
    final where = '$kDocPath:${i + 1}';
    var body = l.trim();
    body = body.substring(1);
    if (body.endsWith('|')) body = body.substring(0, body.length - 1);
    final cells = body.split('|').map((c) => c.trim()).toList();
    if (cells.length != 6) {
      problems.add('$where: ${cells.length} cells (want 6)');
      continue;
    }
    final s = _surfaceCell.firstMatch(cells[0]);
    if (s == null) {
      problems.add('$where: Surface `${cells[0]}` is not one `tool:<name>` / `fn:<dir>` code span');
      continue;
    }
    final surface = s.group(1)!;
    final states = cells[1];
    if (states.isEmpty || states == '-') problems.add('$where: States is empty');
    if (!seen.add('$surface\u0000$states')) problems.add('$where: duplicate (Surface, States)');
    Ref? ref(String cell, String label, String prefix, String ext) {
      if (cell == '-') return null;
      final m = _refCell.firstMatch(cell);
      if (m == null) {
        problems.add('$where: $label `$cell` is not `-` or `<path>` `<symbol>`');
        return null;
      }
      final r = Ref(m.group(1)!, m.group(2)!);
      if (!r.path.startsWith(prefix) || !r.path.endsWith(ext)) {
        problems.add('$where: $label path ${r.path} must be a $prefix...$ext repo path');
      } else if (!repo.containsKey(r.path)) {
        problems.add('$where: $label path ${r.path} does not exist');
      } else {
        final text = repo[r.path]!;
        final has = r.path.endsWith('.dart') ? dartHasWord(text, r.last) : tsHasWord(text, r.last);
        if (!has) problems.add('$where: $label ${r.last} is not on a code line of ${r.path}');
      }
      return r;
    }

    final appBad = cells[2] != '-' && _refCell.firstMatch(cells[2]) == null;
    final portBad = cells[3] != '-' && _refCell.firstMatch(cells[3]) == null;
    final app = ref(cells[2], 'App rule', 'lib/', '.dart');
    final port = ref(cells[3], 'Port', 'supabase/functions/', '.ts');
    String? fixture;
    var fixtureBad = false;
    if (cells[4] != '-') {
      final f = _fixtureCell.firstMatch(cells[4]);
      if (f == null) {
        problems.add('$where: Fixture `${cells[4]}` is not one `$kTestdataDir<f>.json` code span');
        fixtureBad = true;
      } else {
        fixture = f.group(1)!;
      }
    }
    final st = cells[5];
    String kind;
    var arg = '';
    var reason = '';
    if (st == 'pinned') {
      kind = 'pinned';
    } else if (RegExp(r'^test:\s*`([^`]+)`$').firstMatch(st) case final m?) {
      kind = 'test';
      arg = m.group(1)!;
    } else if (RegExp(r'^(OI-\d+)$').firstMatch(st) case final m?) {
      kind = 'oi';
      arg = m.group(1)!;
    } else if (RegExp(r'^own:\s*`([^`]+)`\s*(.*)$').firstMatch(st) case final m?) {
      kind = 'own';
      arg = m.group(1)!;
      reason = m.group(2)!.trim();
    } else if (RegExp(r'^none:\s*(.*)$').firstMatch(st) case final m?) {
      kind = 'none';
      reason = m.group(1)!.trim();
    } else {
      problems.add('$where: malformed Status `$st`');
      continue;
    }
    final row = Row(
      line: i + 1,
      surface: surface,
      states: states,
      app: app,
      port: port,
      fixture: fixture,
      kind: kind,
      arg: arg,
      reason: reason,
    );
    // Presence.
    if (kind == 'pinned' && (app == null || port == null || fixture == null) &&
        !(appBad || portBad || fixtureBad)) {
      problems.add('$where: `pinned` needs App rule, Port and Fixture');
    }
    if (kind == 'none') {
      if (cells[2] != '-' || cells[3] != '-' || cells[4] != '-') {
        problems.add('$where: a `none:` row has App rule, Port and Fixture all `-`');
      }
      if (reason.length < 15) problems.add('$where: a `none:` reason needs >= 15 characters');
    }
    if (kind == 'own') {
      if (reason.length < 15) problems.add('$where: an `own:` reason needs >= 15 characters');
      problems.addAll(ownPathProblems(where, arg, row.surfaceName, repo));
    }
    rows.add(row);
  }
  // A `none:` row is its surface's only row.
  final bySurface = <String, List<Row>>{};
  for (final r in rows) {
    (bySurface[r.surface] ??= []).add(r);
  }
  for (final r in rows) {
    if (r.kind == 'none' && bySurface[r.surface]!.length != 1) {
      problems.add('$kDocPath:${r.line}: a `none:` row must be ${r.surface}\'s only row');
    }
  }
  return ParsedDoc(rows, problems);
}

List<String> ownPathProblems(String where, String path, String surfaceName, Map<String, String> repo) {
  final out = <String>[];
  if (path.split('/').contains('..')) {
    out.add('$where: `own:` path $path has a `..` segment');
    return out;
  }
  if (!(path.startsWith('docs/plans/') ||
      path.startsWith('docs/diagnoses/') ||
      path.startsWith('docs/architecture/'))) {
    out.add('$where: `own:` path $path is not under docs/plans, docs/diagnoses or docs/architecture');
    return out;
  }
  if (path == kDocPath) {
    out.add('$where: `own:` cites the registry doc itself');
    return out;
  }
  final text = repo[path];
  if (text == null) {
    out.add('$where: `own:` path $path does not exist');
  } else if (!nameRe(surfaceName).hasMatch(text)) {
    out.add('$where: `own:` path $path does not name $surfaceName');
  }
  return out;
}

// ---------------------------------------------------------------------------
// Checks
// ---------------------------------------------------------------------------

List<String> t1(List<Row> rows, Set<String> tools, Set<String> dirs) {
  final out = <String>[];
  final toolRows = {for (final r in rows) if (r.isTool) r.surfaceName};
  final fnRows = {for (final r in rows) if (!r.isTool) r.surfaceName};
  for (final t in tools.difference(toolRows)) {
    out.add('T1: tool $t has no row');
  }
  for (final t in toolRows.difference(tools)) {
    out.add('T1: row tool:$t is not a tool of ALL_TOOLS');
  }
  for (final d in dirs.difference(fnRows)) {
    out.add('T1: function directory $d has no row');
  }
  for (final d in fnRows.difference(dirs)) {
    out.add('T1: row fn:$d is not a function directory with index.ts');
  }
  return out;
}

/// The surface's own files: `fn:` = non-test .ts files directly in its
/// directory; `tool:` = the one file holding its `name:`.
List<String> ownFiles(Row r, Map<String, String> repo, Map<String, String> toolFiles) {
  if (r.isTool) {
    final f = toolFiles[r.surfaceName];
    return f == null ? const [] : [f];
  }
  final prefix = 'supabase/functions/${r.surfaceName}/';
  return [
    for (final p in repo.keys)
      if (p.startsWith(prefix) &&
          !p.substring(prefix.length).contains('/') &&
          p.endsWith('.ts') &&
          !p.endsWith('_test.ts') &&
          !p.endsWith('.test.ts'))
        p,
  ];
}

List<String> t3(Row r, Map<String, String> repo, Map<String, String> toolFiles) {
  final out = <String>[];
  final where = '$kDocPath:${r.line} ${r.surface}';
  final app = r.app!;
  final port = r.port!;
  final base = r.fixtureBase!;
  // Port symbol declared as a type: never pinned.
  final portText = repo[port.path];
  if (portText != null &&
      RegExp('export\\s+(interface|type)\\s+${RegExp.escape(port.symbol)}\\b')
          .hasMatch(_code(portText))) {
    out.add('T3 $where: Port ${port.symbol} is a type, never `pinned`');
  }
  // Dart side.
  final importLine = "import 'package:icanbefitter/${app.path.substring('lib/'.length)}'";
  final dartOk = repo.entries.any((e) {
    if (!e.key.endsWith('_test.dart') || !_has(e.value, base)) return false;
    if (!e.value.split('\n').any((l) => l.trimLeft().startsWith(importLine))) return false;
    if (!dartNamesFixture(e.value, base)) return false;
    return app.parts.every((p) => dartHasWord(e.value, p));
  });
  if (!dartOk) {
    out.add('T3 $where: no Dart test imports ${app.path}, names $base and calls ${app.symbol}');
  }
  // Deno side (canonical name only).
  final denoOk = repo.entries.any((e) {
    if (!isTsTest(e.key) || !_has(e.value, base) || !_has(e.value, port.symbol)) return false;
    if (!tsNamesFixture(e.value, base)) return false;
    return tsImports(e.key, e.value)
        .any((imp) => imp.resolved == port.path && imp.names.contains(port.symbol));
  });
  if (!denoOk) {
    out.add('T3 $where: no Deno test names $base and imports ${port.symbol} from ${port.path}');
  }
  // T3b: the surface's own code imports the Port symbol.
  final alias = kPortAliases[port.symbol];
  final own = ownFiles(r, repo, toolFiles);
  final edge = own.any((f) => tsImports(f, repo[f]!).any((imp) =>
      imp.resolved == port.path &&
      (imp.names.contains(port.symbol) || (alias != null && imp.names.contains(alias)))));
  if (!edge) {
    out.add('T3b $where: its own files $own do not import ${port.symbol} from ${port.path}');
  }
  // T3c: the App symbol is used by production code.
  var n = 0;
  for (final e in repo.entries) {
    if (e.key.startsWith('lib/') && _has(e.value, app.last)) n += dartWordCount(e.value, app.last);
  }
  if (n < 2) out.add('T3c $where: ${app.last} occurs $n time(s) on lib/ code lines (want >= 2)');
  return out;
}

bool _testHasWord(String path, String text, String w) =>
    path.endsWith('.dart') ? dartHasWord(text, w) : tsHasWord(text, w);

bool _testQuotes(String path, String text, String Function(String) pick, bool Function(String) ok) {
  if (path.endsWith('.dart')) {
    return dartCodeLines(text).any((l) => dartQuoted(l).any((q) => ok(pick(q))));
  }
  return _lits(text).any((l) => !l.isImport && ok(pick(l.text)));
}

List<String> t4Test(Row r, Map<String, String> repo) {
  final out = <String>[];
  final where = '$kDocPath:${r.line} ${r.surface}';
  final p = r.arg;
  if (!(p.endsWith('_test.dart') || isTsTest(p))) {
    out.add('T4 $where: `test:` $p is not a test file');
    return out;
  }
  final text = repo[p];
  if (text == null) {
    out.add('T4 $where: `test:` $p does not exist');
    return out;
  }
  for (final ref in [r.app, r.port]) {
    if (ref == null) continue;
    if (!_testHasWord(p, text, ref.last)) out.add('T4 $where: $p lacks ${ref.last} on a code line');
  }
  final base = r.fixtureBase;
  if (base != null) {
    final named = p.endsWith('.dart') ? dartNamesFixture(text, base) : tsNamesFixture(text, base);
    if (!named) out.add('T4 $where: $p does not name its Fixture $base');
  }
  if (r.app == null && r.port == null) {
    final paths = RegExp(r'[\w./-]+/[\w.-]+\.(?:ts|dart|json|sql|md)').allMatches(r.states).map((m) => m.group(0)!);
    final held = paths.any((path) => _testQuotes(p, text, (q) => q, (q) => q.contains(path)));
    if (!held) out.add('T4 $where: States names no repo path that $p holds inside quotes');
  }
  return out;
}

/// The board section of one OI: its first Status word and its Surfaces tokens.
(String?, Set<String>?) boardEntry(String board, String oi) {
  final lines = board.split('\n');
  final head = RegExp('^## ${RegExp.escape(oi)}\\b');
  final at = lines.indexWhere(head.hasMatch);
  if (at < 0) return (null, null);
  String? status;
  Set<String>? surfaces;
  for (var i = at + 1; i < lines.length && !lines[i].startsWith('## '); i++) {
    final l = lines[i];
    if (status == null) {
      final m = RegExp(r'^\s*-\s*\*\*Status\*\*\s*:\s*(.*)$').firstMatch(l);
      if (m != null) {
        status = RegExp(r'[A-Za-z_]+').firstMatch(m.group(1)!.replaceAll('*', ''))?.group(0);
      }
    }
    if (surfaces == null) {
      final m = RegExp(r'^\s*-\s*\*\*Surfaces\*\*\s*:\s*(.*)$').firstMatch(l);
      if (m != null) {
        surfaces = {
          for (final t in m.group(1)!.split(','))
            if (RegExp(r'^`([^`]+)`$').firstMatch(t.trim()) case final c?) c.group(1)!,
        };
      }
    }
  }
  return (status, surfaces);
}

List<String> t4Oi(Row r, Map<String, String> repo) {
  final out = <String>[];
  final where = '$kDocPath:${r.line} ${r.surface}';
  for (final ref in [r.app, r.port]) {
    if (ref == null) continue;
    final text = repo[ref.path];
    if (text == null) continue; // reported by the grammar
    final has = ref.path.endsWith('.dart') ? dartHasWord(text, ref.last) : tsHasWord(text, ref.last);
    if (!has) out.add('T4 $where: ${ref.last} is not on a code line of ${ref.path}');
  }
  final (status, surfaces) = boardEntry(repo[kBoardPath] ?? '', r.arg);
  if (status == null) {
    out.add('T4 $where: ${r.arg} has no board entry with a Status line');
  } else if (status != 'OPEN' && status != 'IN_PROGRESS') {
    out.add('T4 $where: ${r.arg} is $status (want OPEN or IN_PROGRESS)');
  }
  if (surfaces == null || !surfaces.contains(r.surface)) {
    out.add('T4 $where: ${r.arg} has no Surfaces line listing `${r.surface}`');
  }
  return out;
}

List<String> t6(List<Row> rows, Map<String, String> repo) {
  final out = <String>[];
  final rowFixtures = {for (final r in rows) if (r.fixtureBase != null) r.fixtureBase!};
  for (final p in repo.keys) {
    if (!p.startsWith(kTestdataDir) || p.substring(kTestdataDir.length).contains('/')) continue;
    final base = p.substring(kTestdataDir.length);
    if (isOneSidedFixture(base) || rowFixtures.contains(base)) continue;
    final dart = repo.entries.any((e) =>
        e.key.endsWith('_test.dart') && _has(e.value, base) && dartNamesFixture(e.value, base));
    if (!dart) continue;
    final deno = repo.entries.any((e) =>
        isTsTest(e.key) && _has(e.value, base) && tsNamesFixture(e.value, base));
    if (deno) out.add('T6: two-sided fixture $base is no row\'s Fixture');
  }
  return out;
}

/// Every problem of the doc against the repo; empty = the registry holds.
List<String> allProblems(String doc, Map<String, String> repo) {
  final tools = parseAllTools(repo);
  final parsed = parseDoc(doc, repo);
  final out = <String>[...tools.problems, ...parsed.problems];
  out.addAll(t1(parsed.rows, tools.files.keys.toSet(), functionDirs(repo)));
  for (final r in parsed.rows) {
    switch (r.kind) {
      case 'pinned':
        if (r.app != null && r.port != null && r.fixture != null) {
          out.addAll(t3(r, repo, tools.files));
        }
      case 'test':
        out.addAll(t4Test(r, repo));
      case 'oi':
        out.addAll(t4Oi(r, repo));
    }
  }
  out.addAll(t6(parsed.rows, repo));
  out.addAll(t7(parsed.rows, repo[kBoardPath] ?? ''));
  return out;
}

/// T7: every OPEN / IN_PROGRESS "(one rule, OI-538 4f)" board entry's
/// Surfaces line is matched, surface by surface, by an OI row citing it.
List<String> t7(List<Row> rows, String board) {
  final out = <String>[];
  final cited = {for (final r in rows) if (r.kind == 'oi') '${r.arg}\u0000${r.surface}'};
  for (final m in RegExp(r'^## (OI-\d+) — (.*)$', multiLine: true).allMatches(board)) {
    if (!m.group(2)!.contains('(one rule, OI-538 4f)')) continue;
    final oi = m.group(1)!;
    final (status, surfaces) = boardEntry(board, oi);
    if (status != 'OPEN' && status != 'IN_PROGRESS') continue;
    if (surfaces == null) {
      out.add('T7: $oi is a one-rule entry with no Surfaces line');
      continue;
    }
    for (final s in surfaces) {
      if (!cited.contains('$oi\u0000$s')) out.add('T7: $oi lists `$s` but no row cites it');
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

late final Map<String, String> _repo = loadRepo();
late final String _doc = File(kDocPath).readAsStringSync();

Map<String, String> _with(Map<String, String> changes) => {..._repo, ...changes};

String _replaceOnce(String text, String from, String to) {
  final at = text.indexOf(from);
  expect(at, greaterThanOrEqualTo(0), reason: 'mutant anchor not found: $from');
  expect(text.indexOf(from, at + 1), -1, reason: 'mutant anchor not unique: $from');
  final out = text.replaceFirst(from, to);
  expect(out, isNot(text), reason: 'mutant did not apply');
  return out;
}

/// The first doc line holding every needle.
String _docLine(List<String> needles) {
  final hits = _doc.split('\n').where((l) => l.startsWith('|') && needles.every(l.contains)).toList();
  if (hits.isEmpty) throw StateError('no doc row holds $needles');
  return hits.first;
}

void _red(String doc, Map<String, String> repo, String label) {
  expect(allProblems(doc, repo), isNotEmpty, reason: 'mutant stayed green: $label');
}

void _redWith(String doc, Map<String, String> repo, String expected, String label) {
  final problems = allProblems(doc, repo);
  expect(problems.any((p) => p.contains(expected)), isTrue,
      reason: 'mutant $label did not report "$expected"; got $problems');
}

/// [reg] with its ALL_TOOLS `logSetTool,` line (comment-agnostic) replaced by [to] of it.
String _inAllTools(String reg, String Function(String line) to) {
  final start = reg.indexOf('const ALL_TOOLS');
  expect(start, greaterThanOrEqualTo(0));
  final m = RegExp(r'^\s*logSetTool,.*$', multiLine: true).firstMatch(reg.substring(start));
  expect(m, isNotNull, reason: 'logSetTool line not found in ALL_TOOLS');
  final out = reg.substring(0, start + m!.start) + to(m.group(0)!) + reg.substring(start + m.end);
  expect(out, isNot(reg));
  return out;
}

/// A doc row of [kind] whose surface has exactly one row (optionally a tool: or fn: one).
String _soleRow(String kind, {String prefix = ''}) {
  final rows = _doc.split('\n').where((l) => l.startsWith('| `')).toList();
  String surf(String l) => RegExp(r'`((?:tool|fn):[^`]+)`').firstMatch(l)!.group(1)!;
  final hit = rows.where((l) =>
      l.contains(kind) && surf(l).startsWith(prefix) && rows.where((x) => surf(x) == surf(l)).length == 1);
  if (hit.isEmpty) throw StateError('no sole-row surface with $kind $prefix');
  return hit.first;
}

void _green(String doc, Map<String, String> repo, String label) {
  expect(allProblems(doc, repo), isEmpty, reason: 'mutant went red: $label');
}

// A synthetic open OI, held in memory only. T7 and the OI-row checks need an OPEN "(one rule, OI-538 4f)" board entry
// whose row carries a symbol; a real OI is a moving anchor (OI-592, then OI-610 / OI-611 closed and broke these
// tests), so the base is built here and first asserted green. Nothing synthetic is written to the doc or the board.
const String _synthOi = 'OI-99990';
const String _synthSurface = 'fn:weekly-report';
const String _synthRow = '| `fn:weekly-report` | synthetic statement of the registry test | '
    '`lib/shared/repositories/exercise_repository.dart` `ExerciseRepository.getByExactName` | - | - | OI-99990 |';

/// The doc with [_synthRow] right after an existing row of the same surface.
String _synthDoc() {
  final after = _docLine(['`$_synthSurface`', 'weight change of the week']);
  return _replaceOnce(_doc, '$after\n', '$after\n$_synthRow\n');
}

/// The board with the synthetic entry BEFORE the first real one (a real section must follow it: the
/// "Surfaces in the next section" case moves the line there).
String _synthBoard() {
  final board = _repo[kBoardPath]!;
  final at = RegExp(r'^## OI-\d+ — ', multiLine: true).firstMatch(board)!.start;
  const entry = '## $_synthOi — synthetic entry for the registry test (one rule, OI-538 4f)\n\n'
      '- **Status**: OPEN\n- **Blocked on**: none\n- **Surfaces**: `$_synthSurface`\n\n';
  return board.substring(0, at) + entry + board.substring(at);
}

const String _fakeOwnDoc = 'docs/plans/zz-one-rule-mutant.md';

void main() {
  test('floors: the walks see the tree', () {
    final ts = _repo.keys.where((p) => p.endsWith('.ts')).length;
    final dartTests = _repo.keys.where((p) => p.endsWith('_test.dart')).length;
    expect(ts, greaterThanOrEqualTo(340));
    expect(dartTests, greaterThanOrEqualTo(1000));
    expect(parseAllTools(_repo).files.length, greaterThanOrEqualTo(21));
  });

  test('the registry holds (T1-T4, T6)', () {
    expect(allProblems(_doc, _repo), isEmpty);
  });

  test('T5: the self-attested rows', () {
    final rows = parseDoc(_doc, _repo).rows;
    for (final kind in const ['none', 'test', 'own']) {
      final of = rows.where((r) => r.kind == kind).toList();
      // ignore: avoid_print
      print('$kind: ${of.length} rows: ${of.map((r) => r.surface).toSet().join(', ')}');
    }
    final pinned = rows.where((r) => r.kind == 'pinned').length;
    // ignore: avoid_print
    print('pinned: $pinned rows');
    expect(rows, isNotEmpty);
  });

  test('the lexers run over every in-scope .ts without throwing', () {
    for (final e in _repo.entries) {
      if (!e.key.endsWith('.ts')) continue;
      tsStringLiterals(e.value);
      tsCodeOnly(e.value);
    }
  });

  group('walk mutants', () {
    test('an absolute root inside .claude keeps nothing (floors red)', () {
      expect(keepPath('/home/u/avya/.claude/worktrees/x/supabase/functions/a/index.ts'), isFalse);
      expect(keepPath('supabase/functions/a/index.ts'), isTrue);
      expect(keepPath('test/.dart_tool/x_test.dart'), isFalse);
      expect(keepPath('supabase/functions/node_modules/x.ts'), isFalse);
    });

    test('a fake directory / no index.ts / `_` prefix', () {
      _red(_doc, _with({'supabase/functions/zz-fake/index.ts': ''}), 'fake directory');
      expect(functionDirs(_with({'supabase/functions/zz-fake/other.ts': ''})),
          isNot(contains('zz-fake')));
      expect(functionDirs(_repo), isNot(contains('_shared')));
    });
  });

  group('tool mutants', () {
    final reg = _repo[kRegistryPath]!;
    test('an ALL_TOOLS entry commented out', () {
      _redWith(_doc, _with({kRegistryPath: _inAllTools(reg, (l) => '  // logSetTool,')}),
          'tool:logSet is not a tool of ALL_TOOLS', 'commented entry');
    });

    test('a new tool with no row; two tools on one line', () {
      _redWith(
          _doc,
          _with({
            kRegistryPath: _inAllTools(reg, (l) => '$l\n  zzNewTool,'),
            'supabase/functions/_shared/tools/workout/zzNew.ts': 'export const zzNewTool = { name: "zzNew" };',
          }),
          'tool zzNew has no row',
          'new tool');
      _redWith(_doc, _with({kRegistryPath: _inAllTools(reg, (l) => '  logSetTool, zzExtraTool,')}),
          'one-tool-per-line parse', 'two on one line');
    });

    const logSet = 'supabase/functions/_shared/tools/workout/logSet.ts';
    final src = _repo[logSet]!;
    test('a renamed name: / name: only in a comment / a ternary', () {
      _red(_doc, _with({logSet: _replaceOnce(src, 'name: "logSet"', 'name: "logSetX"')}), 'renamed');
      _red(_doc, _with({logSet: _replaceOnce(src, 'name: "logSet"', '// name: "logSet"\n  name: "x"')}),
          'comment only');
      _red(_doc, _with({logSet: _replaceOnce(src, 'name: "logSet"', 'name: e.name : "logSet"')}),
          'ternary');
    });

    test('a tool name in a _test.ts outside __tests__ / types.ts / __tests__ (green)', () {
      _green(_doc, _with({'supabase/functions/_shared/tools/workout/zz_test.ts': 'const t = { name: "logSet" };'}),
          '_test.ts');
      _green(_doc, _with({'supabase/functions/_shared/tools/workout/types.ts': 'const t = { name: "logSet" };'}),
          'types.ts');
      _green(_doc, _with({'supabase/functions/_shared/tools/__tests__/zz.ts': 'const t = { name: "logSet" };'}),
          '__tests__');
    });
  });

  group('grammar mutants', () {
    final anyNone = _docLine(['none:']);
    test('fake rows and deleted rows', () {
      _red(_replaceOnce(_doc, anyNone, '$anyNone\n| `tool:zzFake` | x | - | - | - | none: nothing the app shows here |'),
          _repo, 'fake tool row');
      _red(_replaceOnce(_doc, anyNone, '$anyNone\n| `fn:zz-fake` | x | - | - | - | none: nothing the app shows here |'),
          _repo, 'fake fn row');
      _redWith(_replaceOnce(_doc, '${_soleRow('none:', prefix: 'tool:')}\n', ''), _repo, 'has no row', 'deleted sole tool: row');
      _redWith(_replaceOnce(_doc, '${_soleRow('none:', prefix: 'fn:')}\n', ''), _repo, 'has no row', 'deleted sole fn: row');
      // The anchor is the synthetic open OI (see _synthOi): its row deleted, its board entry still lists the surface.
      final sDoc = _synthDoc();
      final sRepo = _with({kBoardPath: _synthBoard()});
      _green(sDoc, sRepo, 'the synthetic base');
      _redWith(_replaceOnce(sDoc, '$_synthRow\n', ''), sRepo, 'T7: $_synthOi lists `$_synthSurface`', 'deleted OI row of a multi-row surface');
      final cuesRow = _docLine(['tool:getFormCues', 'pinned']);
      _redWith(_replaceOnce(_doc, '$cuesRow\n', ''), _repo, 'T6: two-sided fixture exercise_cues_fixture.json', 'deleted pinned row (fixture only it names)');
      final own = _docLine(['fn:future-prediction', 'own:']);
      final lines = _doc.split('\n');
      final at = lines.indexOf(own);
      final blank = ([...lines]..insert(at, '')).join('\n');
      _redWith(blank, _repo, 'a table line after the table ended', 'blank line inside the table');
    });

    test('duplicate (Surface, States), 5 and 7 cells, header in a fence, header twice, absent', () {
      final p = _docLine(['pinned']);
      _redWith(_replaceOnce(_doc, p, '$p\n$p'), _repo, 'duplicate (Surface, States)', 'duplicate');
      _red(_replaceOnce(_doc, anyNone, anyNone.replaceFirst(RegExp(r'\|\s*-\s*\|'), '|')), _repo, '5 cells');
      _red(_replaceOnce(_doc, anyNone, anyNone.replaceFirst(RegExp(r'\|\s*-\s*\|'), '| - | - |')), _repo, '7 cells');
      _red(_replaceOnce(_doc, kHeader, '```\n$kHeader'), _repo, 'table in a fence');
      _red(_replaceOnce(_doc, kHeader, '$kHeader\n\n$kHeader'), _repo, 'header twice');
      _red(_replaceOnce(_doc, kHeader, '| Surface | States |'), _repo, 'header absent');
    });

    test('pinned missing a cell; none: with a cell / a Fixture / beside a row / short', () {
      final p = _docLine(['pinned']);
      final cells = p.split('|');
      for (final i in [3, 4, 5]) {
        final m = [...cells]..[i] = ' - ';
        _red(_replaceOnce(_doc, p, m.join('|')), _repo, 'pinned missing cell $i');
      }
      final nCells = anyNone.split('|');
      _red(_replaceOnce(_doc, anyNone, ([...nCells]..[5] = ' `supabase/functions/_shared/testdata/weight_change_fixture.json` ').join('|')),
          _repo, 'none: with a Fixture');
      _red(_replaceOnce(_doc, anyNone, ([...nCells]..[4] = ' `supabase/functions/_shared/weight_change.ts` `weightChangeOver` ').join('|')),
          _repo, 'none: with a Port');
      final surface = RegExp(r'`((?:tool|fn):[^`]+)`').firstMatch(anyNone)!.group(1)!;
      _red(_replaceOnce(_doc, anyNone, '$anyNone\n| `$surface` | other | - | - | - | none: nothing the app shows here |'),
          _repo, 'none: beside a second row');
      _red(_replaceOnce(_doc, anyNone, anyNone.replaceFirst(RegExp(r'none:.*\|\s*$'), 'none: 14 chars right |')),
          _repo, 'none: 14-char reason');
      _green(_replaceOnce(_doc, anyNone, anyNone.replaceFirst(RegExp(r'none:.*\|\s*$'), 'none: 15 chars exactly |')),
          _repo, 'none: 15-char reason');
    });

    test('OI / own: rows with a Fixture (green); a Fixture outside testdata (red)', () {
      // On the synthetic base (see _synthOi): the doc may hold no real OI row (OI-606 closed the last one).
      final sDoc = _synthDoc();
      final sRepo = _with({kBoardPath: _synthBoard()});
      _green(sDoc, sRepo, 'the synthetic base');
      const oi = _synthRow;
      final oc = oi.split('|');
      _green(_replaceOnce(sDoc, oi, ([...oc]..[5] = ' `supabase/functions/_shared/testdata/weight_change_fixture.json` ').join('|')),
          sRepo, 'OI with a Fixture');
      final own = _docLine(['own:']);
      final wc = own.split('|');
      _green(_replaceOnce(_doc, own, ([...wc]..[5] = ' `supabase/functions/_shared/testdata/weight_change_fixture.json` ').join('|')),
          _repo, 'own: with a Fixture');
      _red(_replaceOnce(sDoc, oi, ([...oc]..[5] = ' `supabase/functions/_shared/weight_change.ts` ').join('|')),
          sRepo, 'Fixture outside testdata');
    });

    test('three-part symbol, two symbols, malformed Status', () {
      final p = _docLine(['pinned']);
      final m = RegExp(r'`([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)?)` \|').firstMatch(p)!;
      _red(_replaceOnce(_doc, p, p.replaceFirst(m.group(0)!, '`A.b.${m.group(1)}` |')), _repo, 'three parts');
      _red(_replaceOnce(_doc, p, p.replaceFirst(m.group(0)!, '`${m.group(1)}` `x` |')), _repo, 'two symbols');
      _red(_replaceOnce(_doc, p, p.replaceFirst(RegExp(r'pinned\s*\|\s*$'), 'pinnedd |')), _repo, 'malformed Status');
    });
  });

  group('own: mutants', () {
    final own = _docLine(['own:']);
    final path = RegExp(r'own:\s*`([^`]+)`').firstMatch(own)!.group(1)!;
    test('no / short reason, outside the trees, not naming the surface, missing, registry doc, ..', () {
      _red(_replaceOnce(_doc, own, own.replaceFirst(RegExp(r'own:.*\|\s*$'), 'own: `$path` |')), _repo, 'no reason');
      _red(_replaceOnce(_doc, own, own.replaceFirst(RegExp(r'own:.*\|\s*$'), 'own: `$path` too short |')), _repo, 'short');
      _red(_replaceOnce(_doc, own, own.replaceFirst('`$path`', '`CLAUDE.md`')), _repo, 'outside the trees');
      _red(_replaceOnce(_doc, own, own.replaceFirst('`$path`', '`$_fakeOwnDoc`')),
          _with({_fakeOwnDoc: 'names nothing relevant'}), 'does not name the surface');
      _red(_replaceOnce(_doc, own, own.replaceFirst('`$path`', '`docs/plans/zz-missing.md`')), _repo, 'missing');
      _red(_replaceOnce(_doc, own, own.replaceFirst('`$path`', '`$kDocPath`')), _repo, 'registry doc');
      _redWith(_replaceOnce(_doc, own, own.replaceFirst('`$path`', '`docs/plans/../plans/${path.split('/').last}`')),
          _repo, 'has a `..` segment', '.. segment');
    });
  });

  group('T3 mutants (the weight-change row)', () {
    const dartTest = 'test/contracts/weight_change_rule_parity_test.dart';
    const denoTest = 'supabase/functions/_shared/weight_change_test.ts';
    const base = 'weight_change_fixture.json';
    final dart = _repo[dartTest]!;
    final deno = _repo[denoTest]!;
    test('the row is pinned (anchor)', () {
      _docLine(['weightChangeOver', 'pinned']);
    });

    test('fixture only in a comment / not a whole segment / only in an import / one side only', () {
      final dartRef = RegExp("['\"][^'\"]*$base['\"]").firstMatch(dart)!.group(0)!;
      _red(_doc, _with({dartTest: dart.replaceAll(dartRef, "'x'").replaceFirst('void main', '// $dartRef\nvoid main')}),
          'Dart: comment only');
      _red(_doc, _with({dartTest: dart.replaceAll(base, 'x$base')}), 'Dart: not a whole segment');
      _red(_doc, _with({denoTest: deno.replaceAll(base, 'x$base')}), 'Deno: not a whole segment');
      final denoLit = tsStringLiterals(deno).firstWhere((l) => !l.isImport && l.text.contains(base));
      _red(_doc, _with({denoTest: '${deno.substring(0, denoLit.offset)}"x"${deno.substring(denoLit.end)}\n// "$base"'}),
          'Deno: comment only');
      _red(_doc, _with({denoTest: '${deno.substring(0, denoLit.offset)}"x"${deno.substring(denoLit.end)}\nimport "./testdata/$base";'}),
          'Deno: import specifier only');
    });

    test('an interpolated-prefix literal (green) and a merged segment (red)', () {
      final denoLit = tsStringLiterals(deno).firstWhere((l) => !l.isImport && l.text.contains(base));
      String withLit(String lit) => '${deno.substring(0, denoLit.offset)}$lit${deno.substring(denoLit.end)}';
      _green(_doc, _with({denoTest: withLit('`\${here}testdata/$base`')}), 'interpolated prefix');
      _red(_doc, _with({denoTest: withLit('`\${here}xtestdata$base`')}), 'merged segment');
    });

    test('Dart: no App import / only the class part / App symbol only in comments', () {
      _red(_doc, _with({dartTest: dart.replaceAll("import 'package:icanbefitter/core/utils/weight_change.dart'", "import 'package:icanbefitter/core/utils/x.dart'")}),
          'no App import');
      final noSym = dart.split('\n').map((l) => l.trimLeft().startsWith('import') ? l : l.replaceAll('weightChangeOver', 'other')).join('\n');
      _red(_doc, _with({dartTest: noSym}), 'App symbol absent from code lines');
      final commented = dart.split('\n').map((l) => !l.trimLeft().startsWith('import') && l.contains('weightChangeOver') ? '// $l' : l).join('\n');
      _red(_doc, _with({dartTest: commented}), 'App symbol only on comment lines');
    });

    test('Deno: Port symbol absent from the clause / type-only / another directory', () {
      final imp = RegExp(r'import\s*\{[^}]*\}\s*from\s*"\./weight_change\.ts";').firstMatch(deno)!.group(0)!;
      final clause = RegExp(r'\{([^}]*)\}').firstMatch(imp)!.group(1)!;
      final without = clause.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty && s != 'weightChangeOver').join(', ');
      _red(_doc, _with({denoTest: deno.replaceFirst(imp, 'import { ${without.isEmpty ? 'x' : without} } from "./weight_change.ts";')}),
          'absent from clause');
      _red(_doc, _with({denoTest: deno.replaceFirst(imp, imp.replaceFirst('import {', 'import type {'))}), 'import type');
      _red(_doc, _with({denoTest: deno.replaceFirst(imp, imp.replaceFirst('weightChangeOver', 'type weightChangeOver'))}),
          'inline type');
      _red(_doc, _with({denoTest: deno.replaceFirst(imp, imp.replaceFirst('"./weight_change.ts"', '"../weight_change.ts"'))}),
          'another directory');
      _green(_doc, _with({denoTest: deno.replaceFirst(imp, imp.replaceFirst('"./weight_change.ts"', '"../_shared/weight_change.ts"'))}),
          'a correct relative path');
    });

    test('a Port symbol declared as a type is never pinned', () {
      final p = _docLine(['weightChangeOver', 'pinned']);
      const port = 'supabase/functions/_shared/weight_change.ts';
      _red(_doc, _with({port: '${_repo[port]!}\nexport type weightChangeOver = number;\n'}), 'type symbol');
      expect(p, isNotEmpty);
    });

    test('T3b: every edge of fn:weekly-report cut / export from / export type / dynamic import', () {
      const wb = 'supabase/functions/weekly-report/weight_block.ts';
      final src = _repo[wb]!;
      final imp = RegExp(r'import\s*\{[^}]*\}\s*from\s*"\.\./_shared/weight_change\.ts";').firstMatch(src)!.group(0)!;
      final clause = RegExp(r'\{([^}]*)\}').firstMatch(imp)!.group(1)!;
      final rest = clause.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty && s != 'weightChangeOver').join(', ');
      _red(_doc, _with({wb: src.replaceFirst(imp, 'import { $rest } from "../_shared/weight_change.ts";')}), 'edge cut');
      _green(_doc, _with({wb: '${src.replaceFirst(imp, 'import { $rest } from "../_shared/weight_change.ts";')}\nexport { weightChangeOver } from "../_shared/weight_change.ts";\n'}),
          'export from');
      _red(_doc, _with({wb: '${src.replaceFirst(imp, 'import { $rest } from "../_shared/weight_change.ts";')}\nexport type { weightChangeOver } from "../_shared/weight_change.ts";\n'}),
          'export type from');
      _red(_doc, _with({wb: '${src.replaceFirst(imp, 'import { $rest } from "../_shared/weight_change.ts";')}\nconst m = await import("../_shared/weight_change.ts");\n'}),
          'dynamic import');
      _red(_doc, _with({wb: src.replaceFirst(imp, imp.replaceFirst('weightChangeOver', 'weightChangeOver as w2, weighInsX').replaceFirst('weightChangeOver as w2', 'weighIns as w2'))}),
          'a different symbol of the Port file');
    });

    test('T3c: the production uses renamed (only the declaration left)', () {
      const app = 'lib/core/utils/weight_change.dart';
      final changes = <String, String>{};
      for (final e in _repo.entries) {
        if (!e.key.startsWith('lib/') || !_has(e.value, 'weightChangeOver')) continue;
        if (e.key == app) {
          final first = e.value.indexOf(wordRe('weightChangeOver'));
          final head = e.value.substring(0, first + 'weightChangeOver'.length);
          changes[app] = head + e.value.substring(head.length).replaceAll(wordRe('weightChangeOver'), 'renamedX');
        } else {
          changes[e.key] = e.value.replaceAll(wordRe('weightChangeOver'), 'renamedX');
        }
      }
      final repo = _with(changes);
      var n = 0;
      for (final e in repo.entries) {
        if (e.key.startsWith('lib/')) n += dartWordCount(e.value, 'weightChangeOver');
      }
      expect(n, lessThan(2), reason: 'mutant did not drop the lib/ uses below 2');
      _red(_doc, repo, 'production uses renamed');
    });
  });

  group('alias and sibling mutants', () {
    test('a rank row importing the alias LADDER stays green; another symbol is red', () {
      final rows = parseDoc(_doc, _repo).rows.where((r) => r.kind == 'pinned' && r.port?.symbol == 'kRankLadder');
      expect(rows, isNotEmpty);
      final r = rows.first;
      final tools = parseAllTools(_repo).files;
      final own = ownFiles(r, _repo, tools);
      final f = own.firstWhere((p) => tsImports(p, _repo[p]!).any((i) => i.names.contains('LADDER')));
      final src = _repo[f]!;
      expect(t3(r, _repo, tools).where((m) => m.startsWith('T3b')), isEmpty);
      final cut = src.replaceAll(RegExp(r'(?<=[{,\s])LADDER(?=[\s,}])'), 'LADDER_X');
      expect(cut, isNot(src));
      expect(t3(r, {..._repo, f: cut}, tools).where((m) => m.startsWith('T3b')), isNotEmpty);
    });

    test('a pinned tool row whose Port only a sibling tool imports', () {
      final p = _docLine(['tool:getPRTimeline', 'pinned']);
      _red(_replaceOnce(_doc, p, p.replaceFirst('tool:getPRTimeline', 'tool:logSet')), _repo, 'sibling only');
    });
  });

  group('T4 / T6 mutants', () {
    test('test: citing a non-test file / lacking a symbol / not naming its Fixture / both - without the path', () {
      final t = _docLine(['test:', '`supabase/functions/_shared/testdata/']);
      final path = RegExp(r'test:\s*`([^`]+)`').firstMatch(t)!.group(1)!;
      _red(_replaceOnce(_doc, t, t.replaceFirst('`$path`', '`CLAUDE.md`')), _repo, 'non-test file');
      final text = _repo[path]!;
      final base = RegExp(r'testdata/([^`]+)`').firstMatch(t)!.group(1)!;
      _red(_doc, _with({path: text.replaceAll(base, 'zz_other.json')}), 'test does not name its Fixture');
      final sym = parseDoc(_doc, _repo).rows.firstWhere((r) => r.line == _doc.split('\n').indexOf(t) + 1);
      final ref = sym.app ?? sym.port;
      if (ref != null) {
        _red(_doc, _with({path: text.replaceAll(RegExp('(?<![A-Za-z0-9_\$])${ref.last}(?![A-Za-z0-9_\$])'), '${ref.last}Zz')}),
            'test lacks a symbol');
      }
      final both = parseDoc(_doc, _repo).rows.firstWhere((r) => r.kind == 'test' && r.app == null && r.port == null);
      final named = RegExp(r'[\w./-]+/[\w.-]+\.(?:ts|dart|json|sql|md)').allMatches(both.states).map((m) => m.group(0)!);
      var bt = _repo[both.arg]!;
      for (final n in named) {
        bt = bt.replaceAll(n, 'zz/none.ts');
      }
      _red(_doc, _with({both.arg: bt}), 'both - and the path absent');
    });

    test('OI row: symbol only in a comment, CLOSED, absent, Surfaces lacking / prefix / next section; IN_PROGRESS and spacing green', () {
      // On the synthetic base (see _synthOi): no real OI row carries a symbol today.
      final board = _synthBoard();
      final sDoc = _synthDoc();
      Map<String, String> sWith(Map<String, String> changes) => {..._repo, kBoardPath: board, ...changes};
      _green(sDoc, sWith(const {}), 'the synthetic base');
      final row = parseDoc(sDoc, sWith(const {})).rows.firstWhere((r) => r.kind == 'oi' && r.arg == _synthOi);
      expect(row.app ?? row.port, isNotNull);
      final ref = (row.app ?? row.port)!;
      final file = _repo[ref.path]!;
      final commented = ref.path.endsWith('.dart')
          ? file.split('\n').map((l) => wordRe(ref.last).hasMatch(l) ? '// $l' : l).join('\n')
          : file.split('\n').map((l) => wordRe(ref.last).hasMatch(l) ? '// $l' : l).join('\n');
      _red(sDoc, sWith({ref.path: commented}), 'OI symbol only in a comment');
      final oi = row.arg;
      final lines = board.split('\n');
      final at = lines.indexWhere((l) => RegExp('^## $oi\\b').hasMatch(l));
      var statusAt = -1;
      var surfAt = -1;
      for (var i = at + 1; i < lines.length && !lines[i].startsWith('## '); i++) {
        if (statusAt < 0 && lines[i].startsWith('- **Status**:')) statusAt = i;
        if (surfAt < 0 && lines[i].startsWith('- **Surfaces**:')) surfAt = i;
      }
      expect(statusAt, greaterThan(0));
      expect(surfAt, greaterThan(0));
      String edit(int i, String to) => ([...lines]..[i] = to).join('\n');
      _red(sDoc, sWith({kBoardPath: edit(statusAt, '- **Status**: CLOSED')}), 'CLOSED');
      _green(sDoc, sWith({kBoardPath: edit(statusAt, '- **Status**: IN_PROGRESS')}), 'IN_PROGRESS');
      _red(sDoc, sWith({kBoardPath: board.replaceFirst(lines[at], '## OI-99999 — moved')}), 'absent');
      final surfLine = lines[surfAt];
      final tokens = surfLine.substring(surfLine.indexOf(':') + 1).split(',').map((s) => s.trim()).toList();
      _red(sDoc, sWith({kBoardPath: edit(surfAt, '- **Surfaces**: ${tokens.where((t) => t != '`${row.surface}`').join(', ')}')}),
          'Surfaces lacking the surface');
      _red(sDoc, sWith({kBoardPath: edit(surfAt, '- **Surfaces**: ${tokens.map((t) => t == '`${row.surface}`' ? '`${row.surface}-pro`' : t).join(', ')}')}),
          'a prefix-sharing token');
      _green(sDoc, sWith({kBoardPath: edit(surfAt, '-  **Surfaces** :  ${tokens.join(' ,  ')}')}), 'other spacing');
      final moved = [...lines]..removeAt(surfAt);
      final next = moved.indexWhere((l) => l.startsWith('## '), at + 1);
      moved.insert(next + 1, surfLine);
      _red(sDoc, sWith({kBoardPath: moved.join('\n')}), 'Surfaces in the next section');
    });

    test('T6: a stub two-sided fixture no row names; a test: row carrying it (green)', () {
      const stub = '${kTestdataDir}zz_stub_fixture.json';
      final repo = _with({
        stub: '',
        'test/contracts/zz_stub_test.dart': "final f = 'supabase/functions/_shared/testdata/zz_stub_fixture.json';",
        'supabase/functions/_shared/zz_stub_test.ts': 'const f = "./testdata/zz_stub_fixture.json";',
      });
      _red(_doc, repo, 'stub fixture');
      final anyNone = _docLine(['none:']);
      final row = '| `fn:ai-proxy` | stub supabase/functions/_shared/testdata/zz_stub_fixture.json | - | - | '
          '`supabase/functions/_shared/testdata/zz_stub_fixture.json` | test: `test/contracts/zz_stub_test.dart` |';
      _green(_replaceOnce(_doc, anyNone, '$anyNone\n$row'), repo, 'a test: row carrying the stub (T6 satisfied)');
    });

    test('every exempt fixture is one-sided today', () {
      for (final p in _repo.keys.where((p) => p.startsWith(kTestdataDir))) {
        final base = p.substring(kTestdataDir.length);
        if (!isOneSidedFixture(base)) continue;
        final dart = _repo.entries.any((e) => e.key.endsWith('_test.dart') && _has(e.value, base) && dartNamesFixture(e.value, base));
        final deno = _repo.entries.any((e) => isTsTest(e.key) && _has(e.value, base) && tsNamesFixture(e.value, base));
        expect(dart && deno, isFalse, reason: '$base is exempt from T6 but two-sided');
      }
    });

    test('a ref whose symbol is not in its own file; a symbol only on an import line', () {
      final p = _docLine(['tool:getFormCues', 'pinned']);
      _redWith(_replaceOnce(_doc, p, p.replaceFirst('`lib/shared/widgets/exercise_plate/exercise_cues.dart`', '`lib/core/utils/weight_change.dart`')),
          _repo, 'is not on a code line of lib/core/utils/weight_change.dart', 'App path without the symbol');
      expect(dartHasWord("import 'package:x/y.dart' show zzSym;\nvoid f() {}", 'zzSym'), isFalse);
      expect(dartHasWord("import 'package:x/y.dart' show zzSym;\nvoid f() => zzSym();", 'zzSym'), isTrue);
    });

    test('helper: regex literals with a backtick and an odd quote do not throw', () {
      const src = 'const a = /`/; const b = /"/; const c = "x";';
      expect(tsStringLiterals(src).map((l) => l.text), contains('x'));
      expect(() => tsCodeOnly(src), returnsNormally);
    });
  });
}
