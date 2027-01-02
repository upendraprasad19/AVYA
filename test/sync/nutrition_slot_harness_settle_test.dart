@Timeout(Duration(minutes: 3))
library;

// The nutrition slot suite's wait (`Dev.settle`) must not report "finished" for
// a device that is still working. It once gave up after 200 zero-delay turns and
// returned while the section was busy, so S15 read a half-done re-baseline (CI
// run 46235550014, `seed 373: s373d1 not re-baselined`).
//
// It sits beside the harness it tests, not in test/contracts/.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'nutrition_slot_fake_server.dart';
import 'nutrition_slot_harness.dart';

/// Releases whatever a case left held, then closes the device. Safe after a
/// case that already released it, so a red case leaks nothing into the next.
Future<void> _letGo(FakeNslotServer server, Completer<void> gate,
    Future<void> pull, Dev d) async {
  if (!gate.isCompleted) gate.complete();
  server.rowPageGate = null;
  await pull;
  await d.close();
}

/// Completes [gate] after [turns] zero-delay turns. Counted in turns, not in
/// time, so it interleaves with a wait that also counts turns on any machine.
Future<void> _releaseAfterTurns(Completer<void> gate, int turns) async {
  for (var i = 0; i < turns && !gate.isCompleted; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  if (!gate.isCompleted) gate.complete();
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('nslot_settle');
    Hive.init(dir.path);
  });
  tearDown(() async {
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  test('settle() waits for work that outlasts its quick turns', () async {
    final server = FakeNslotServer();
    final d = await Dev.open('held', server);
    final gate = Completer<void>();
    server.rowPageGate = gate; // the pull's first page waits here
    final pull = d.pull();
    final release = _releaseAfterTurns(gate, 1000);
    addTearDown(() async {
      await _letGo(server, gate, pull, d);
      await release;
    });

    await d.settle();

    expect(d.section.busy, isFalse,
        reason: 'settle() returned while the device was still working');
    expect(d.meta['rebaselined'], isTrue);
  });

  test('settle() throws, and does not return, when the section stays busy',
      () async {
    final server = FakeNslotServer();
    final d = await Dev.open('stuck', server);
    final gate = Completer<void>(); // never released inside the case
    server.rowPageGate = gate;
    final pull = d.pull();
    addTearDown(() => _letGo(server, gate, pull, d));
    final waited = Stopwatch()..start();

    await expectLater(
        d.settle(limit: const Duration(milliseconds: 200)),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('stuck: nutrition section'))));

    // The limit it was given, not the 20 s default (the engine's own page
    // timeout would end this pull at about 20 s).
    expect(waited.elapsed, lessThan(const Duration(seconds: 10)));
    expect(d.section.busy, isTrue);
  });
}
