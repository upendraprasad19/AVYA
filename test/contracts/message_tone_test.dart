// A message that says something failed is red, on every screen (founder,
// 2027-01-02, docs/plans/ui-reuse.md PR 5): `wardMessage(..., tone: bad)`.
// Reads the source (presence only): a literal text that opens with a failure,
// alone or as one arm of a choice, in a call that never names the red tone.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _failure = RegExp(
    r'''^["'](?:Couldn\\?'t|Could not|Failed|Upload failed|Save failed|Snapshot failed|That could not)''');

/// The calls of [name] in [src], each up to its closing bracket.
Iterable<String> _calls(String src, String name) sync* {
  for (final m in RegExp('(?<![A-Za-z_])$name\\(').allMatches(src)) {
    var depth = 1, i = m.end;
    while (depth > 0 && i < src.length) {
      if (src[i] == '(') depth++;
      if (src[i] == ')') depth--;
      i++;
    }
    yield src.substring(m.end, i);
  }
}

/// Names of the texts in `lib/core/copy` that say a failure.
final _failureName = RegExp(r'\w+Copy\.\w*(?:[fF]ailed|[nN]otSaved|[nN]otMoved)\b|\bk\w+FailedMessage\b');

List<String> _paleFailures(String src, [String name = 'wardMessage']) => [
      for (final call in _calls(src, name))
        if ((_failureName.hasMatch(call) || RegExp(r'''(?:^|[?:(,])\s*("(?:[^"\\]|\\.)*|'(?:[^'\\]|\\.)*)''')
                .allMatches(call)
                .any((m) => _failure.hasMatch(m.group(1)!))) &&
            !call.contains('WardMessageTone.bad') &&
            !call.contains('tone: tone'))
          call,
    ];

void main() {
  test('a failure held in a constant is seen too', () {
    expect(_paleFailures('x(wardMessage(SoreCopy.failed));'), hasLength(1));
    expect(_paleFailures('say(ProposalCopy.calorieNotSaved, tone: WardMessageTone.ok);', 'say'), hasLength(1));
    expect(_paleFailures('x(wardMessage(MeasurementCopy.tapeFailed, tone: WardMessageTone.bad));'), isEmpty);
  });

  test('the scan finds a pale failure, and only that', () {
    expect(_paleFailures("x(wardMessage('Failed to save'));"), hasLength(1));
    expect(_paleFailures("x(wardMessage(ok ? 'Saved' : \"Couldn't save\", floating: true));"), hasLength(1));
    expect(_paleFailures("x(wardMessage('Failed', tone: WardMessageTone.bad));"), isEmpty);
    expect(_paleFailures("x(wardMessage('Saved.'));"), isEmpty);
  });

  test('no screen says a failure on the plain or the green bar', () {
    final found = <String>[];
    var calls = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      calls += _calls(src, 'wardMessage').length;
      for (final name in [
        'wardMessage',
        // A helper that asks for the tone; one that always says a failure is red itself.
        if (src.contains('WardMessageTone tone') || src.contains('showProposalLine(')) ...[
          '_say', 'say', '_snack', '_note', 'showProposalLine', //
        ],
      ]) {
        found.addAll(_paleFailures(src, name).map((c) => '${f.path}: $name($c'));
      }
    }
    expect(calls, greaterThan(100), reason: 'the scan must see the messages');
    expect(found, isEmpty);
  });
}
