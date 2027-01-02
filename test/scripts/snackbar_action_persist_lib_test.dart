// OI-676: the scan behind scripts/check_snackbar_action_persist.dart.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/snackbar_persist_lib.dart';

List<SnackBarPersistFinding> _scan(String src) =>
    findActionSnackBarsWithoutPersist(src, file: 't.dart');

void main() {
  group('flags', () {
    test('an action and no persist', () {
      final f = _scan('''
void f() {
  m.showSnackBar(
    SnackBar(
      content: Text('x'),
      action: SnackBarAction(label: 'UNDO', onPressed: () {}),
    ),
  );
}
''');
      expect(f, hasLength(1));
      expect(f.single.line, 3);
    });

    test('persist: true is not enough, only false', () {
      expect(
          _scan("x = SnackBar(content: a, persist: true, action: b);"),
          hasLength(1));
    });

    test('a conditional action still counts', () {
      expect(
          _scan("x = SnackBar(content: a, action: k ? SnackBarAction(label: 'A', onPressed: p) : null);"),
          hasLength(1));
    });

    test('a const SnackBar is scanned', () {
      expect(_scan("x = const SnackBar(content: a, action: b);"), hasLength(1));
    });
  });

  group('passes', () {
    test('persist: false anywhere in the own arguments', () {
      expect(
          _scan("x = SnackBar(content: a, persist: false, action: b);"),
          isEmpty);
      expect(
          _scan("x = SnackBar(action: b, content: a, persist: false,);"),
          isEmpty);
    });

    test('no action needs nothing', () {
      expect(_scan("x = SnackBar(content: Text('a'));"), isEmpty);
    });

    test('SnackBarAction, SnackBarThemeData and a bare name are not a '
        'SnackBar(', () {
      expect(_scan("x = SnackBarAction(label: 'U', onPressed: p);"), isEmpty);
      expect(_scan("x = SnackBarThemeData(actionTextColor: c);"), isEmpty);
    });

    test('an `action:` of a NESTED widget is not the bar\'s', () {
      expect(
          _scan("x = SnackBar(content: Row(children: [Foo(action: 1)]));"),
          isEmpty);
    });

    test('a longer name that starts with `action` is not the action (the '
        'real SnackBar parameter actionOverflowThreshold)', () {
      expect(
          _scan("x = SnackBar(content: a, actionOverflowThreshold: 0.5);"),
          isEmpty);
      expect(
          _scan("x = SnackBar(content: a, actionOverflowThreshold: 0.5, "
              "action: b);"),
          hasLength(1));
    });

    test('a raw string ending in a backslash does not swallow the code after '
        'it', () {
      expect(
          _scan("x = r'\\'; y = SnackBar(content: a, action: b);"),
          hasLength(1));
    });

    test('a quote inside a \${...} interpolation does not end the string',
        () {
      expect(
          _scan("x = \"\${'\"'}\"; y = SnackBar(content: a, action: b);"),
          hasLength(1));
    });

    test('the constructor tear-off spelling SnackBar.new( is scanned too', () {
      expect(_scan("x = SnackBar.new(content: a, action: b);"), hasLength(1));
      expect(
          _scan("x = SnackBar.new(content: a, action: b, persist: false);"),
          isEmpty);
      expect(countSnackBars('x = SnackBar.new(content: a);'), 1);
    });

    test('a persist: false that belongs to a NESTED call does not count', () {
      expect(
          _scan("x = SnackBar(content: Foo(persist: false), action: b);"),
          hasLength(1));
    });

    test('text in strings and comments never counts', () {
      expect(
          _scan(r'''
x = SnackBar(content: Text('use action: (then persist: false'));
// SnackBar(action: x)
/* SnackBar(action: y) */
'''),
          isEmpty);
      // A string holding an unbalanced paren must not end the call early.
      expect(
          _scan(r'''
x = SnackBar(content: Text('smiley :)'), persist: false, action: b);
'''),
          isEmpty);
      // Interpolation with quotes inside.
      expect(
          _scan(r'''
x = SnackBar(content: Text('a ${m['k']} b'), action: z);
'''),
          hasLength(1));
    });
  });

  test('the real tree: every action bar says persist: false, and the scan '
      'sees the bars', () {
    var files = 0;
    var actionBars = 0;
    final all = <SnackBarPersistFinding>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      files++;
      if (RegExp(r'SnackBarAction\s*\(').hasMatch(src)) actionBars++;
      all.addAll(findActionSnackBarsWithoutPersist(src, file: f.path));
    }
    expect(files, greaterThan(500), reason: 'the scan must see the tree');
    // Nearly every bar is built by this one (docs/plans/ui-reuse.md).
    final shared = File('lib/shared/widgets/wardroom/ward_message.dart').readAsStringSync();
    expect(countSnackBars(shared), 1);
    expect(findActionSnackBarsWithoutPersist(shared.replaceFirst('persist: false,', ''), file: 'x'), hasLength(1),
        reason: 'it is judged like any other');
    expect(actionBars, greaterThanOrEqualTo(5),
        reason: 'five files hold an action bar today');
    expect(all, isEmpty, reason: all.join('\n'));
  });
}
