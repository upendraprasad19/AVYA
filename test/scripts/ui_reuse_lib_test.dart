// The pure part of the reuse gate (CLAUDE.md §4.4 rule 26): what it counts, and what it calls a rise.
library;

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/ui_reuse_lib.dart';

int _n(ReuseKind k, String source) => countIn(source)[k]!;

Counts _tree(ReuseKind k, Map<String, int> files) =>
    {for (final x in ReuseKind.values) x: x == k ? files : const {}};

void main() {
  void counts(ReuseKind kind, {required List<String> yes, required List<String> no}) {
    test('${kind.name}: counted', () {
      for (final s in yes) {
        expect(_n(kind, s), 1, reason: s);
      }
    });
    test('${kind.name}: not counted', () {
      for (final s in no) {
        expect(_n(kind, s), 0, reason: s);
      }
    });
  }

  counts(ReuseKind.message, yes: [
    "m.showSnackBar(SnackBar(content: Text('x')));",
    "const SnackBar (content: x);",
    "SnackBar.new(content: x);",
  ], no: [
    "m.showSnackBar(wardMessage('x'));",
    "SnackBarAction(label: 'UNDO', onPressed: f);",
    "// SnackBar(content: x)",
    "final s = 'SnackBar(';",
    "SnackBarBehavior.floating;",
  ]);

  counts(ReuseKind.sheet, yes: [
    'showModalBottomSheet(context: c, builder: b);',
    'showModalBottomSheet<String>(context: c, builder: b);',
    'showModalBottomSheet<({bool reset, int? newMl})>(context: c, builder: b);',
    'showModalBottomSheet<Map<String, List<int>>>(context: c, builder: b);',
    'Navigator.push(c, ModalBottomSheetRoute(builder: b));',
    'showCupertinoModalPopup<void>(context: c, builder: b);',
    'showBottomSheet(context: c, builder: b);',
  ], no: [
    'showWardSheet<String>(c, builder: b);',
    '/// Opens with [showModalBottomSheet].',
  ]);

  counts(ReuseKind.dialog, yes: [
    'showDialog<bool>(context: c, builder: b);',
    'showGeneralDialog(context: c, pageBuilder: b);',
    'showAdaptiveDialog<void>(context: c, builder: b);',
    'showCupertinoDialog(context: c, builder: b);',
    'final r = DialogRoute<void>(context: c, builder: b);',
    'final r = RawDialogRoute<void>(pageBuilder: b);',
    'final r = CupertinoDialogRoute<void>(context: c, builder: b);',
  ], no: [
    'showWardDialog<bool>(c, builder: b);',
    "wardConfirm(c, title: 't', body: 'b', confirm: 'y', cancel: 'n');",
    'showDatePicker(context: c);',
  ]);

  counts(ReuseKind.handle, yes: [
    'Container(width: 36, height: 4, decoration: BoxDecoration(color: a));',
    'Container(decoration: const BoxDecoration(color: a), height: 3.0, margin: m, width: 40);',
    'AnimatedContainer(duration: d, width: 24, height: 2, decoration: BoxDecoration(color: a));',
    'Ink(width: 64, height: 6, decoration: BoxDecoration(color: a));',
  ], no: [
    'Container(width: 36, height: 36, decoration: BoxDecoration(color: a));',
    'Container(width: 23, height: 4, decoration: BoxDecoration(color: a));',
    'Container(width: 65, height: 4, decoration: BoxDecoration(color: a));',
    'Container(width: 36, height: 1, decoration: BoxDecoration(color: a));',
    'Container(width: 36, height: 7, decoration: BoxDecoration(color: a));',
    'Container(width: 36, height: 4, color: a);',
    'Container(width: w, height: 4, decoration: BoxDecoration(color: a));',
  ]);

  counts(ReuseKind.cardCopy, yes: [
    'BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.line2), '
        'borderRadius: BorderRadius.circular(AppRadius.card));',
    'BoxDecoration(borderRadius: BorderRadius.circular(6), color: AppColors.card, '
        'border: Border.all(color: AppColors.line2, width: 1,),);',
    'BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.line2), '
        'borderRadius: BorderRadius.circular(AppRadius.cardM));',
    'BoxDecoration(color: AppColors.card, border: Border.all(width: 1.0, color: AppColors.line2), '
        'borderRadius: BorderRadius.circular(6.0));',
  ], no: [
    'BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.line2), '
        'borderRadius: BorderRadius.circular(AppRadius.sharp));',
    'BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.accent), '
        'borderRadius: BorderRadius.circular(AppRadius.card));',
    'BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.line2, width: 2), '
        'borderRadius: BorderRadius.circular(AppRadius.card));',
    'BoxDecoration(color: AppColors.card, border: Border.all(color: AppColors.line2), '
        'borderRadius: BorderRadius.circular(AppRadius.card), boxShadow: s);',
  ]);

  counts(ReuseKind.goldButton, yes: [
    'BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(AppRadius.sharp),);',
  ], no: [
    'BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(AppRadius.pill));',
    'BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(AppRadius.sharp), boxShadow: s);',
  ]);

  counts(ReuseKind.monthList, yes: [
    "const m = ['Jan', 'Feb', 'Mar'];",
    "const m = [\n  'Jan',\n  'Feb',\n];",
    'const m = ["Jan", "Feb"];',
  ], no: [
    "const m = ['January', 'February'];",
    "// ['Jan', 'Feb']",
  ]);

  counts(ReuseKind.weekdayList, yes: [
    "const d = ['Mon', // the first\n 'Tue'];",
  ], no: [
    "const d = ['MON', 'TUE'];",
  ]);

  test('the shared file of a kind is not counted, its neighbour is', () {
    const raw = 'showDialog(context: c, builder: b);';
    for (final path in owners[ReuseKind.dialog]!) {
      final near = path.replaceFirst('.dart', '_2.dart');
      expect(scan({path: raw, near: raw})[ReuseKind.dialog], {near: 1});
    }
  });

  group('a rise', () {
    const k = ReuseKind.sheet;
    test('is a higher total, with the files and how much', () {
      final r = raised(_tree(k, {'a': 3, 'b': 1}), _tree(k, {'a': 1, 'b': 1})).single;
      expect((r.kind, r.before, r.after), (k, 2, 4));
      expect(r.files, {'a': 2});
    });
    test('is not a move, a split or a removal', () {
      for (final now in [{'new': 2}, {'a': 1, 'new': 1}, {'a': 1}, <String, int>{}]) {
        expect(raised(_tree(k, now), _tree(k, {'a': 2})), isEmpty, reason: '$now');
      }
    });
    test('a kind that fell does not pay for one that rose', () {
      final now = {..._tree(k, {'a': 1}), ReuseKind.dialog: {'a': 0}};
      final base = {..._tree(k, const {}), ReuseKind.dialog: {'a': 5}};
      expect(raised(now, base).single.kind, k);
    });
  });

  test('unreachable follows import, export, part and both arms of a condition', () {
    final tree = {
      'lib/main.dart': "import 'a.dart';\nimport 'package:icanbefitter/b/b.dart';\n",
      'lib/main_dev.dart': "import 'dev.dart' deferred as dev;",
      'lib/dev.dart': '',
      'lib/a.dart': "export 'b/c.dart' show C;\npart 'a_part.dart';\n// import 'dead.dart';\n",
      'lib/a_part.dart': "part of 'a.dart';",
      'lib/b/b.dart': "import '../stub.dart'\n    if (dart.library.js_interop) '../web.dart';",
      'lib/b/c.dart': '',
      'lib/stub.dart': '',
      'lib/web.dart': '',
      'lib/dead.dart': "import 'dead_too.dart';",
      'lib/dead_too.dart': "import 'dead.dart';",
    };
    final roots = rootsOf(tree.keys);
    expect(roots, {'lib/main.dart', 'lib/main_dev.dart'});
    expect(unreachable(tree, roots: roots), {'lib/dead.dart', 'lib/dead_too.dart'});
  });

  test('the base for every placement', () {
    Base at(bool ci, int parents, bool mergingMain, {bool push = false}) =>
        chooseBase(ci: ci, push: push, parents: parents, mergingMain: mergingMain);
    expect(at(true, 2, false), Base.firstParent, reason: 'a PR check');
    expect(at(true, 2, false, push: true), Base.pushStart, reason: 'a landed PR, or more than one');
    expect(at(true, 1, false), Base.pushStart, reason: 'a commit pushed to main');
    expect(at(false, 1, true), Base.mergeHead, reason: 'main coming into a branch');
    expect(at(false, 1, false), Base.mergeBase);
    expect(at(false, 2, false), Base.mergeBase, reason: 'a local tip that is a merge is no PR check');
  });

  test('an approval needs a kind, a number and a reason on one line; kinds add up', () {
    expect(approvalsIn('''
Revert "x"

reuse-gate-approved: message +23: the old ones back
  Reuse-Gate-Approved: unusedfile +2: two files
reuse-gate-approved: message +1 : one more
reuse-gate-approved: message +5:
reuse-gate-approved: message 5: no plus
reuse-gate-approved: nothing +5: no such kind
see reuse-gate-approved: message +9: in a sentence
'''), [
      (kind: ReuseKind.message, count: 23, why: 'the old ones back'),
      (kind: ReuseKind.unusedFile, count: 2, why: 'two files'),
      (kind: ReuseKind.message, count: 1, why: 'one more'),
    ]);
  });
}
