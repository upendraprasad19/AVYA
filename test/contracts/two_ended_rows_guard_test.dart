// A line with a text at each end must have an answer for large system text on a
// narrow phone (OI-715, diagnose 7b2e5d): a Row that pushes its children apart
// (a Spacer, an empty Expanded, or spaceBetween and its two siblings) and lets
// no text give way runs past the screen's edge, and a release build cuts it
// without a word. This test reads lib/ and fails for such a row. The answer is
// `WardTwoEnds`, or an `Expanded`
// around the part that may wrap.
//
// It reads the source, so it sees the shape of a row and not its width. It does
// not see: a row of fixed parts without a gap that pushes; children that come
// from a call or a variable (`children: parts()`, `..._left()`); an alignment
// held in a constant; and a `Flex(` with a direction (lib/ has none).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

/// Rows that stay, by file and by the row's parts, each with its reason. A new
/// row is written with `WardTwoEnds`; it does not go here.
const _known = <String, String>{
  'lib/features/admin/widgets/ops_health_tab.dart: WardChip Text': 'the web dashboard, a desktop page',
  'lib/features/nutrition/widgets/macro_bar.dart: Text Text': 'no screen builds it',
  'lib/features/nutrition/widgets/water_tracker.dart: Icon SizedBox Text Spacer Text': 'no screen builds it',
  'lib/features/nutrition/widgets/edit_macros_sheet.dart: _macroField SizedBox _macroField SizedBox Expanded':
      '_macroField is itself an Expanded',
  'lib/features/onboarding/screens/plan_screen.dart: Text SizedBox Expanded SizedBox Text':
      "'05 \u00B7 05', a line and 'READY': 200 wide at text size 2.0",
  'lib/features/onboarding/screens/welcome_screen.dart: AnchorGlyph SizedBox Text SizedBox Expanded SizedBox Text':
      "'AVYA', a line and 'EST \u00B7 2026': 240 of the 276 at text size 2.0",
};

/// Parts that hold no text of their own, unless a `Text(` stands in them.
const _noText = {'SizedBox', 'Spacer', 'Icon', 'Container', 'IconButton'};

/// The alignments that push a row's children apart.
const _apartAlignments = ['spaceBetween', 'spaceAround', 'spaceEvenly'];

const _flexible = {'Expanded', 'Flexible'};

/// A text anywhere inside a part.
final _aText = RegExp(r'\bText(\.rich)?\(');

/// `Expanded(child: SizedBox())` and its kin: room, and nothing in it.
bool _emptyFlex(String part) {
  final child = _argument(part, 'child');
  return child != null &&
      RegExp(r'^(SizedBox(\.\w+)?|Container)\(').hasMatch(child) &&
      _argument(child, 'child') == null;
}

/// The named argument [name] of the constructor call [call], without `const`.
String? _argument(String call, String name) {
  final open = call.indexOf('(');
  if (open < 0) return null;
  for (final a in _parts(call.substring(open + 1, _close(call, open)))) {
    if (a.startsWith('$name:')) {
      return a.substring(name.length + 1).trim().replaceFirst(RegExp(r'^const\s+'), '');
    }
  }
  return null;
}

void main() {
  test('no row in lib/ holds two texts apart with nothing that gives way', () {
    final found = <String>{};
    var rows = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final r = twoEndedRows(f.readAsStringSync());
      rows += r.rows;
      found.addAll(r.stiff.map((row) => '${f.path.replaceAll(r'\', '/')}: $row'));
    }
    expect(rows, greaterThan(200), reason: 'the scan must see the rows of the app');
    expect(found.difference(_known.keys.toSet()), isEmpty,
        reason: 'use WardTwoEnds (or Expanded around the part that may wrap)');
    expect(_known.keys.toSet().difference(found), isEmpty, reason: 'a row that is gone leaves the list');
  });

  group('what the scan calls such a row', () {
    List<String> stiff(String children, {String more = ''}) =>
        twoEndedRows("Widget b() => Row($more children: [$children]);").stiff;

    test('a Spacer or spaceBetween between two texts, also inside an if or a tap', () {
      expect(stiff("Text('A'), const Spacer(), Text('B')"), hasLength(1));
      expect(stiff("Text('A'), Text('B')", more: 'mainAxisAlignment: MainAxisAlignment.spaceBetween,'), hasLength(1));
      expect(stiff("Text('A'), const Spacer(), if (x(1)) GestureDetector(child: Text('B'))"), hasLength(1));
      expect(stiff("const Text('A'), Spacer(), if (a) ...[Text('B')] else WardChip(label: 'C')"), hasLength(1));
      expect(stiff("Text('a) \${m['k, (']} b'), Spacer(), Text('B')"), hasLength(1), reason: 'brackets in a string');
    });

    test('the other two alignments, a text inside a box, and an empty Expanded as the gap', () {
      expect(stiff("Text('A'), Text('B')", more: 'mainAxisAlignment: MainAxisAlignment.spaceAround,'), hasLength(1));
      expect(stiff("Text('A'), Text('B')", more: 'mainAxisAlignment: MainAxisAlignment.spaceEvenly,'), hasLength(1));
      expect(stiff("Text('A'), Spacer(), Container(padding: p(4), child: Text('B'))"), hasLength(1));
      expect(stiff("Text('A'), Spacer(), SizedBox(width: 40, child: Center(child: Text('B')))"), hasLength(1));
      expect(stiff("Text('A'), const Expanded(child: SizedBox()), Text('B')"), hasLength(1));
      expect(stiff("Text('A'), Expanded(child: const SizedBox.shrink()), Text('B')"), hasLength(1));
      expect(stiff("Text('A'), Expanded(child: SizedBox(height: sp(4))), Text('B')"), hasLength(1));
      expect(stiff("Text('A'), Expanded(flex: 2, child: Container(margin: EdgeInsets.all(4))), Text('B')"), hasLength(1));
    });

    test('a row whose part gives way, a row without a gap, and one text beside an icon are fine', () {
      expect(stiff("Expanded(child: Text('A')), Text('B')", more: 'mainAxisAlignment: MainAxisAlignment.spaceBetween,'), isEmpty);
      expect(stiff("Text('A'), Spacer(), Flexible(child: Text('B'))"), isEmpty);
      expect(stiff("Text('A'), SizedBox(width: 8), Text('B')"), isEmpty);
      expect(stiff("Text('A'), Spacer(), Icon(Icons.close)"), isEmpty);
      expect(stiff("Text('A'), Spacer(), Container(width: 8, height: 8)"), isEmpty);
      expect(stiff("Text('A'), Expanded(child: Container(height: 1, child: Text('B')))"), isEmpty);
      expect(stiff("Text('A'), Expanded(child: SizedBox(height: sp(4), child: Text('B'))), Spacer(), Text('C')"), isEmpty);
      expect(stiff("Row(children: [Text('A')]), Text('B')"), isEmpty);
      expect(twoEndedRows("// Row(children: [Text('A'), Spacer(), Text('B')])").rows, 0);
    });
  });
}

/// Every `Row(` of [source] with a children list, and the ones that hold two
/// parts apart with nothing that gives way (their children's names).
({int rows, List<String> stiff}) twoEndedRows(String source) {
  final src = _blankStrings(stripDartComments(source));
  var rows = 0;
  final stiff = <String>[];
  for (final m in RegExp(r'\bRow\(').allMatches(src)) {
    if (m.start > 0 && RegExp(r'[\w.$]').hasMatch(src[m.start - 1])) continue;
    final args = _parts(src.substring(m.end, _close(src, m.end - 1)));
    final children = args.where((a) => a.startsWith('children:')).firstOrNull;
    final open = children == null
        ? null
        : RegExp(r'^children:\s*(?:const\s*)?(?:<\w+>\s*)?\[').firstMatch(children);
    if (open == null) continue;
    rows++;
    final parts = _children(children!.substring(open.end, _close(children, open.end - 1)));
    bool flexible(String x) => _flexible.contains(_name(x));
    // An Expanded around nothing pushes like a Spacer and gives no text room.
    bool pushes(String x) => _name(x) == 'Spacer' || (flexible(x) && _emptyFlex(x));
    final apart = parts.any(pushes) ||
        args.any((a) => a.startsWith('mainAxisAlignment:') && _apartAlignments.any(a.contains));
    final givesWay = parts.any((x) => flexible(x) && !pushes(x));
    final texts = parts.where((x) => !pushes(x) && (!_noText.contains(_name(x)) || _aText.hasMatch(x)));
    if (apart && !givesWay && texts.length >= 2) {
      stiff.add(parts.map(_name).join(' '));
    }
  }
  return (rows: rows, stiff: stiff);
}

/// The widget a part starts with.
String _name(String part) => RegExp(r'^[\w.]*').stringMatch(part) ?? '';

/// The parts of a children list, through `const`, `if`, `else`, `for` and
/// `...[ ]`.
List<String> _children(String list) {
  final out = <String>[];
  for (var x in _parts(list)) {
    var again = true;
    while (again) {
      again = false;
      x = x.replaceFirst(RegExp(r'^const\s+'), '');
      if (RegExp(r'^(if|for)\s*\(').hasMatch(x)) {
        x = x.substring(_close(x, x.indexOf('(')) + 1).trim();
        again = true;
      } else if (x.startsWith(RegExp(r'\.\.\.\??\s*(const\s*)?\['))) {
        final open = x.indexOf('[');
        final end = _close(x, open);
        out.addAll(_children(x.substring(open + 1, end)));
        x = x.substring(end + 1).trim();
        again = x.isNotEmpty;
      }
      if (x.startsWith(RegExp(r'else\b'))) {
        x = x.substring(4).trim();
        again = true;
      }
    }
    if (x.isEmpty) continue;
    out.add(x);
    final other = _topLevelElse(x);
    if (other != null) out.addAll(_children(other));
  }
  return out;
}

/// What follows a top-level `else` in one list element, or null.
String? _topLevelElse(String x) {
  var depth = 0;
  for (var i = 0; i < x.length; i++) {
    if ('([{'.contains(x[i])) depth++;
    if (')]}'.contains(x[i])) depth--;
    if (depth == 0 && x.startsWith(RegExp(r'\selse\b'), i)) return x.substring(i + 5).trim();
  }
  return null;
}

/// The top-level comma-separated parts of [s].
List<String> _parts(String s) {
  final out = <String>[];
  var depth = 0, from = 0;
  for (var i = 0; i < s.length; i++) {
    if ('([{'.contains(s[i])) depth++;
    if (')]}'.contains(s[i])) depth--;
    if (s[i] == ',' && depth == 0) {
      out.add(s.substring(from, i));
      from = i + 1;
    }
  }
  out.add(s.substring(from));
  return [for (final p in out) if (p.trim().isNotEmpty) p.trim()];
}

/// The index of the bracket that closes the one at [open].
int _close(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if ('([{'.contains(s[i])) depth++;
    if (')]}'.contains(s[i]) && --depth == 0) return i;
  }
  throw StateError('no closing bracket');
}

/// [src] with the text of every string literal turned into underscores, so a
/// bracket or a comma inside one is not read as code.
String _blankStrings(String src) {
  final out = StringBuffer();
  var i = 0;
  int skip(int at) {
    final raw = at > 0 && src[at - 1] == 'r';
    final quote = src.startsWith(src[at] * 3, at) ? src[at] * 3 : src[at];
    var j = at + quote.length;
    while (j < src.length && !src.startsWith(quote, j)) {
      if (!raw && src[j] == r'\') {
        j += 2;
      } else if (!raw && src.startsWith(r'${', j)) {
        var depth = 1;
        j += 2;
        while (depth > 0) {
          if (src[j] == "'" || src[j] == '"') {
            j = skip(j);
            continue;
          }
          if (src[j] == '{') depth++;
          if (src[j] == '}') depth--;
          j++;
        }
      } else {
        j++;
      }
    }
    return j + quote.length;
  }

  while (i < src.length) {
    if (src[i] == "'" || src[i] == '"') {
      final end = skip(i);
      out.write('_' * (end - i));
      i = end;
    } else {
      out.write(src[i++]);
    }
  }
  return out.toString();
}
