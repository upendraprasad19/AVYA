// Plan docs/plans/scale2b-delayed-push.md 2.1: the timer of a push that waits for the writes to stop.
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/delayed_push.dart';

void main() {
  void rig(String name, void Function(FakeAsync a, DelayedPush d, List<int> runs) body) => test(
      name,
      () => fakeAsync((a) {
            final runs = <int>[];
            body(
                a,
                DelayedPush(
                    idle: const Duration(seconds: 30),
                    cap: const Duration(seconds: 60),
                    run: () => runs.add(a.elapsed.inSeconds)),
                runs);
          }));

  rig('30 s after the last write', (a, d, runs) {
    d.arm();
    a.elapse(const Duration(seconds: 20));
    d.arm();
    a.elapse(const Duration(seconds: 29));
    expect(runs, isEmpty);
    expect(d.isArmed, isTrue);
    a.elapse(const Duration(seconds: 1));
    expect(runs, [50]);
    expect(d.isArmed, isFalse);
    a.elapse(const Duration(minutes: 5));
    expect(runs, [50]);
  });
  rig('60 s after the first at the latest, then it starts over', (a, d, runs) {
    for (var i = 0; i < 9; i++) {
      d.arm();
      a.elapse(const Duration(seconds: 10));
    }
    expect(runs, [60]);
    a.elapse(const Duration(minutes: 5));
    expect(runs, [60, 110], reason: 'the last write was at 80 s');
  });
  rig('cancelled, nothing runs', (a, d, runs) {
    d.arm();
    d.cancel();
    a.elapse(const Duration(minutes: 5));
    expect(runs, isEmpty);
    expect(d.isArmed, isFalse);
  });
}
