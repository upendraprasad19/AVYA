// Landing 2a (diagnose 7c2e91): the forcing function for the recurrence class
// "a write's result is ignored and the screen says done" (5aa251, 8f3d22,
// 7c2e91). In the three files that class has now been fixed in, every
// `upsertScheduled(` call must BIND its `WriteResult` to a name (or return
// it), so the next reader can see what happens to it.
//
// A source sweep is presence-only by nature; the behaviour is pinned by
// coach_apply_write_result_behavioral_test.dart,
// swap_shorten_write_result_test.dart and
// template_assign_write_result_test.dart. This test stops a NEW dropped
// result from being added to these files unnoticed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The statements in [source] that call `upsertScheduled(` and do not bind or
/// return its result. A statement runs back from the call to the previous
/// `;`, `{` or `}`; comments are stripped first. Accepted openings:
/// `final <name> =`, `var <name> =`, `<name> =`, `return`. `_` is not a name.
List<String> droppedUpsertResults(String source) {
  final code = source
      .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
      .split('\n')
      .map((line) {
        final i = line.indexOf('//');
        return i < 0 ? line : line.substring(0, i);
      })
      .join('\n');
  final flagged = <String>[];
  final bound = RegExp(
      r'^(?:(?:final|var)\s+(?:[A-Za-z][\w<>?, ]*\s+)?([A-Za-z_]\w*)\s*=[^=]'
      r'|([A-Za-z_]\w*)\s*=[^=]'
      r'|return\b)');
  var from = 0;
  while (true) {
    final call = code.indexOf('upsertScheduled(', from);
    if (call < 0) break;
    from = call + 1;
    var start = call;
    while (start > 0 && !';{}'.contains(code[start - 1])) {
      start--;
    }
    final statement = code.substring(start, call).trim();
    // The declaration itself (`Future<WriteResult> upsertScheduled({`).
    if (RegExp(r'^Future<\w+>$').hasMatch(statement)) continue;
    final m = bound.firstMatch(statement);
    final name = m == null ? null : (m.group(1) ?? m.group(2));
    final ok = m != null && name != '_';
    if (!ok) flagged.add(statement.replaceAll(RegExp(r'\s+'), ' '));
  }
  return flagged;
}

void main() {
  group('the sweep itself (negative controls)', () {
    test('a bare await is flagged', () {
      expect(
        droppedUpsertResults('''
          void f() async {
            await WorkoutWriteService.instance.upsertScheduled(date: d);
          }
        '''),
        hasLength(1),
      );
    });

    test('a multi-line bare await is flagged', () {
      expect(
        droppedUpsertResults('''
          void f() async {
            await WorkoutWriteService.instance
                .upsertScheduled(date: d);
          }
        '''),
        hasLength(1),
      );
    });

    test('binding to _ is flagged', () {
      expect(
        droppedUpsertResults('''
          void f() async {
            final _ = await WorkoutWriteService.instance.upsertScheduled();
          }
        '''),
        hasLength(1),
      );
    });

    test('unawaited(...) is flagged', () {
      expect(
        droppedUpsertResults('''
          void f() {
            unawaited(WorkoutWriteService.instance.upsertScheduled());
          }
        '''),
        hasLength(1),
      );
    });

    test('an inline if on the result is flagged on purpose: bind it to a name',
        () {
      expect(
        droppedUpsertResults('''
          void f() async {
            if (!(await WorkoutWriteService.instance.upsertScheduled()).success) {}
          }
        '''),
        hasLength(1),
      );
    });

    test('a bound result is accepted, on one line or several', () {
      expect(
        droppedUpsertResults('''
          void f() async {
            final written = await WorkoutWriteService.instance.upsertScheduled();
            final movedRes = await WorkoutWriteService.instance
                .upsertScheduled(date: d);
            var w = await x.upsertScheduled();
            w = await x.upsertScheduled();
          }
        '''),
        isEmpty,
      );
    });

    test('a returned result is accepted', () {
      expect(
        droppedUpsertResults('''
          Future<WriteResult> f() {
            return WorkoutWriteService.instance.upsertScheduled();
          }
        '''),
        isEmpty,
      );
    });

    test('a call that appears only in a comment is ignored', () {
      expect(
        droppedUpsertResults('''
          // await x.upsertScheduled(date: d);
          /* await x.upsertScheduled(); */
          void f() {}
        '''),
        isEmpty,
      );
    });

    test('several statements: only the dropped one is flagged', () {
      final flagged = droppedUpsertResults('''
        void f() async {
          final a = await x.upsertScheduled();
          await x.upsertScheduled(date: second);
          final b = await x.upsertScheduled();
        }
      ''');
      expect(flagged, hasLength(1));
      expect(flagged.single, startsWith('await x.'));
    });
  });

  group('no dropped result in the three fixed files', () {
    for (final path in const [
      'lib/features/ai_coach/services/tool_dispatcher.dart',
      'lib/core/services/template_service.dart',
      'lib/core/services/swap_service.dart',
    ]) {
      test(path, () {
        final source = File(path).readAsStringSync();
        expect('upsertScheduled('.allMatches(source).length, greaterThan(0),
            reason: 'the sweep must be looking at real call sites');
        expect(droppedUpsertResults(source), isEmpty,
            reason: 'bind the WriteResult to a name and branch on it '
                '(diagnose 7c2e91)');
      });
    }

    test('the sweep sees every call site it should (4 + 2 + 2)', () {
      int calls(String path) {
        final code = File(path)
            .readAsStringSync()
            .split('\n')
            .map((l) {
              final i = l.indexOf('//');
              return i < 0 ? l : l.substring(0, i);
            })
            .join('\n');
        return 'upsertScheduled('.allMatches(code).length;
      }

      expect(calls('lib/features/ai_coach/services/tool_dispatcher.dart'), 4,
          reason: 'reschedule destination, moved stamp, dropped stamp, and '
              'the one _putCoachRow that hotel / regenerate / switch goal '
              'share');
      expect(calls('lib/core/services/template_service.dart'), 3,
          reason: 'planned, what stood there before, a rest day in its place');
      expect(calls('lib/core/services/swap_service.dart'), 2);
    });
  });
}
