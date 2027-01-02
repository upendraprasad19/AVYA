// scripts/ui_reuse_lib.dart
//
// Pure part of scripts/check_ui_reuse.dart (CLAUDE.md §4.4 rule 26, plan docs/plans/ui-reuse.md):
// counts UI pieces built by hand where a shared one exists, and compares two trees.

import 'snackbar_persist_lib.dart' show blankStringsAndComments;

enum ReuseKind {
  message('raw SnackBar', 'wardMessage'),
  sheet('raw bottom sheet', 'showWardSheet with a SheetFrame'),
  dialog('raw dialog', 'wardConfirm, or WardDialog in showWardDialog'),
  handle('hand-drawn sheet handle', 'SheetFrame, SheetTopBar or SheetHandle'),
  cardCopy('copy of the card decoration', 'WardCard'),
  goldButton('copy of the gold button decoration', 'WardButton'),
  monthList('own list of month names', 'lib/core/utils/date_utils.dart'),
  weekdayList('own list of weekday names', 'lib/core/utils/date_utils.dart'),
  unusedFile('file the app cannot reach', 'it, or delete it');

  const ReuseKind(this.what, this.instead);
  final String what;
  final String instead;
}

/// The files that hold a kind for everyone. Exact paths: they are not counted.
const owners = <ReuseKind, Set<String>>{
  ReuseKind.message: {'lib/shared/widgets/wardroom/ward_message.dart'},
  ReuseKind.sheet: {'lib/shared/widgets/wardroom/ward_sheet.dart'},
  ReuseKind.dialog: {'lib/shared/widgets/wardroom/ward_dialog.dart'},
  ReuseKind.handle: {'lib/shared/widgets/sheet_handle.dart'},
  ReuseKind.cardCopy: {'lib/shared/widgets/wardroom/ward_card.dart'},
  ReuseKind.goldButton: {'lib/shared/widgets/wardroom/ward_button.dart'},
  ReuseKind.monthList: {'lib/core/utils/date_utils.dart'},
  ReuseKind.weekdayList: {'lib/core/utils/date_utils.dart'},
};

/// kind -> path -> count.
typedef Counts = Map<ReuseKind, Map<String, int>>;

/// Every named argument of the call whose `(` is at [open], without spaces; the
/// positional ones under '0', '1'...
Map<String, String> argumentsAt(String code, int open) {
  final args = <String, String>{};
  var depth = 0, start = open + 1, place = 0;
  void take(int end) {
    final text = code.substring(start, end).replaceAll(RegExp(r'\s+'), '');
    final named = RegExp(r'^(\w+):(?!:)').firstMatch(text);
    if (named != null) {
      args[named.group(1)!] = text.substring(named.end);
    } else if (text.isNotEmpty) {
      args['${place++}'] = text;
    }
    start = end + 1;
  }

  for (var i = open; i < code.length; i++) {
    final c = code[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      if (--depth == 0) {
        take(i);
        break;
      }
    } else if (c == ',' && depth == 1) {
      take(i);
    }
  }
  return args;
}

/// The `(` of every call of one of [names], with any type arguments between.
Iterable<int> callsOf(List<String> names, String code) sync* {
  for (final m in RegExp('\\b(?:${names.join('|')})\\b').allMatches(code)) {
    var i = m.end;
    void space() {
      while (i < code.length && code[i].trim().isEmpty) {
        i++;
      }
    }

    space();
    if (code.startsWith('.', i)) {
      final isNew = RegExp(r'\.\s*new\b').matchAsPrefix(code, i);
      if (isNew == null) continue;
      i = isNew.end;
      space();
    }
    if (i < code.length && code[i] == '<') {
      var depth = 0;
      for (; i < code.length; i++) {
        if (code[i] == '<') depth++;
        if (code[i] == '>' && --depth == 0) break;
        if (code[i] == ';') break;
      }
      i++;
      space();
    }
    if (i < code.length && code[i] == '(') yield i;
  }
}

const _six = r'(?:AppRadius\.(?:card[LMS]?|row)|6(?:\.0)?)';
final _sixCorners = RegExp('^BorderRadius\\.circular\\($_six,?\\)\$');
final _cardLine = RegExp(r'^Border\.all\((?:color:AppColors\.line2(?:,width:1(?:\.0)?)?|width:1(?:\.0)?,color:AppColors\.line2),?\)$');
final _sharpCorners = RegExp(r'^BorderRadius\.circular\(AppRadius\.sharp,?\)$');

bool _isHandle(Map<String, String> a) {
  final w = double.tryParse(a['width'] ?? ''), h = double.tryParse(a['height'] ?? '');
  return w != null && h != null && w >= 24 && w <= 64 && h >= 2 && h <= 6 &&
      RegExp(r'^(?:const)?BoxDecoration\(').hasMatch(a['decoration'] ?? '');
}

/// The count of every kind but [ReuseKind.unusedFile] in one file.
Map<ReuseKind, int> countIn(String source) {
  final code = blankStringsAndComments(source);
  final text = blankStringsAndComments(source, keepStrings: true);
  int calls(List<String> names, [bool Function(Map<String, String>)? where]) =>
      callsOf(names, code).where((at) => where == null || where(argumentsAt(code, at))).length;
  bool exactly(Map<String, String> a, Set<String> keys) =>
      a.length == keys.length && a.keys.every(keys.contains);
  return {
    ReuseKind.message: calls(['SnackBar']),
    ReuseKind.sheet: calls([
      'showModalBottomSheet', 'showBottomSheet', 'ModalBottomSheetRoute', 'showCupertinoModalPopup', //
    ]),
    ReuseKind.dialog: calls([
      'showDialog', 'showGeneralDialog', 'showAdaptiveDialog', 'showCupertinoDialog', //
      'DialogRoute', 'RawDialogRoute', 'CupertinoDialogRoute',
    ]),
    ReuseKind.handle: calls(['Container', 'AnimatedContainer', 'Ink'], _isHandle),
    ReuseKind.cardCopy: calls(
        ['BoxDecoration'],
        (a) =>
            exactly(a, {'color', 'border', 'borderRadius'}) &&
            a['color'] == 'AppColors.card' &&
            _cardLine.hasMatch(a['border']!) &&
            _sixCorners.hasMatch(a['borderRadius']!)),
    ReuseKind.goldButton: calls(
        ['BoxDecoration'],
        (a) =>
            exactly(a, {'color', 'borderRadius'}) &&
            a['color'] == 'AppColors.accent' &&
            _sharpCorners.hasMatch(a['borderRadius']!)),
    ReuseKind.monthList: RegExp(r'''(['"])Jan\1\s*,\s*(['"])Feb\2''').allMatches(text).length,
    ReuseKind.weekdayList: RegExp(r'''(['"])Mon\1\s*,\s*(['"])Tue\2''').allMatches(text).length,
  };
}

/// [sources]: path -> text of every `lib/**.dart`.
Counts scan(Map<String, String> sources) {
  final counts = <ReuseKind, Map<String, int>>{for (final k in ReuseKind.values) k: {}};
  for (final MapEntry(key: path, value: source) in sources.entries) {
    for (final MapEntry(key: kind, value: n) in countIn(source).entries) {
      if (n > 0 && !(owners[kind]?.contains(path) ?? false)) counts[kind]![path] = n;
    }
  }
  return counts;
}

/// `lib/main*.dart`.
Set<String> rootsOf(Iterable<String> paths) =>
    {for (final p in paths) if (RegExp(r'^lib/main\w*\.dart$').hasMatch(p)) p};

/// The files no import, export, part or conditional import reaches from [roots].
Set<String> unreachable(Map<String, String> sources, {required Set<String> roots}) {
  final seen = {...roots}, todo = [...roots];
  while (todo.isNotEmpty) {
    final from = todo.removeLast();
    final text = blankStringsAndComments(sources[from] ?? '', keepStrings: true);
    for (final d in RegExp(r'^\s*(?:import|export|part)\s[^;]*;', multiLine: true).allMatches(text)) {
      for (final m in RegExp(r'''['"]([^'"]+\.dart)['"]''').allMatches(d.group(0)!)) {
        final uri = m.group(1)!;
        final String to;
        if (uri.startsWith('package:icanbefitter/')) {
          to = 'lib/${uri.substring('package:icanbefitter/'.length)}';
        } else if (uri.contains(':')) {
          continue;
        } else {
          to = Uri.parse(from).resolve(uri).path;
        }
        if (sources.containsKey(to) && seen.add(to)) todo.add(to);
      }
    }
  }
  return sources.keys.toSet().difference(seen);
}

class Raise {
  Raise(this.kind, this.before, this.after, this.files);
  final ReuseKind kind;
  final int before, after;

  /// path -> how many more than before.
  final Map<String, int> files;
}

int total(Counts counts, ReuseKind kind) =>
    (counts[kind] ?? const {}).values.fold(0, (a, b) => a + b);

Map<String, int> risen(Counts now, Counts base, ReuseKind kind) => {
      for (final MapEntry(key: path, value: n) in (now[kind] ?? const <String, int>{}).entries)
        if (n > (base[kind]?[path] ?? 0)) path: n - (base[kind]?[path] ?? 0),
    };

/// The kinds whose TOTAL is higher than in [base]. A move or a split is no raise.
List<Raise> raised(Counts now, Counts base) => [
      for (final k in ReuseKind.values)
        if (total(now, k) > total(base, k)) Raise(k, total(base, k), total(now, k), risen(now, base, k)),
    ];

/// Where the base comes from. Pure, so every placement has a test.
enum Base { firstParent, pushStart, mergeHead, mergeBase }

/// [push]: GitHub runs for a push, which may hold more than its last commit.
Base chooseBase({required bool ci, required bool push, required int parents, required bool mergingMain}) => ci
    ? (parents > 1 && !push ? Base.firstParent : Base.pushStart)
    : (mergingMain ? Base.mergeHead : Base.mergeBase);

/// A rise the founder said yes to: [count] more of [kind], for the reason [why].
typedef Approval = ({ReuseKind kind, int count, String why});

/// Every `reuse-gate-approved: <kind> +<count>: <why>` line of [text] (commit messages).
/// A line that lacks one of the three approves nothing.
List<Approval> approvalsIn(String text) => [
      for (final m in RegExp(r'^[ \t]*reuse-gate-approved:[ \t]*(\w+)[ \t]+\+(\d+)[ \t]*:[ \t]*(\S.*)$', multiLine: true, caseSensitive: false)
          .allMatches(text))
        for (final k in ReuseKind.values)
          if (k.name.toLowerCase() == m.group(1)!.toLowerCase())
            (kind: k, count: int.parse(m.group(2)!), why: m.group(3)!.trim()),
    ];
