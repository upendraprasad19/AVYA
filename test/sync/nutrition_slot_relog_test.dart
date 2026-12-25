// LOG AGAIN TODAY on two devices (docs/plans/meal-history-by-day.md, task 4):
// the rows of `NutritionWriteService.relogRows` through the slot sync.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'nutrition_slot_fake_server.dart';
import 'nutrition_slot_harness.dart';

const _past = '2026-12-23';
const _today = '2026-12-24';

void main() {
  late Directory dir;
  late FakeNslotServer server;
  final open = <Dev>[];

  Future<(Dev, Dev, SpyRemote)> pair() async {
    final p = await Dev.open('P', server);
    final w = await Dev.open('W', server, clockOffsetMs: 500);
    open.addAll([p, w]);
    await p.sync();
    await w.sync();
    final spy = SpyRemote(server);
    for (final d in [p, w]) {
      d.server = spy;
      d.restart();
    }
    return (p, w, spy);
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nslot_relog');
    Hive.init(dir.path);
    server = FakeNslotServer();
  });
  tearDown(() async {
    for (final d in open) {
      await d.close();
    }
    open.clear();
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  test('a meal logged again reaches the other device, the past day unchanged',
      () async {
    final (p, w, _) = await pair();
    final a = await p.log(_past, 'dinner', [('Rice', 150, 400)]);
    final b = await p.log(_past, 'dinner', [('Rice', 150, 400)]);
    await p.sync();
    await p.relog([a, b], _today);
    await p.sync();
    await w.sync();
    expect(w.dayCalories(_today), 800);
    expect(w.dayCalories(_past), 800);
    expect(w.content(), p.content());
  });

  test('taken back before it was sent: nothing is sent', () async {
    final (p, w, spy) = await pair();
    final a = await p.log(_past, 'dinner', [('Rice', 150, 400)]);
    await p.sync();
    final before = spy.puts;
    for (final k in await p.relog([a], _today)) {
      await p.delete(k);
    }
    await p.sync();
    expect(spy.puts, before);
    await w.sync();
    expect(w.dayCalories(_today), 0);
  });

  test('taken back after it was sent: gone on both', () async {
    final (p, w, _) = await pair();
    final a = await p.log(_past, 'dinner', [('Rice', 150, 400)]);
    final keys = await p.relog([a], _today);
    await p.sync();
    await w.sync();
    expect(w.dayCalories(_today), 400);
    for (final k in keys) {
      await p.delete(k);
    }
    await p.sync();
    await w.sync();
    expect(p.dayCalories(_today), 0);
    expect(w.dayCalories(_today), 0);
    expect(w.dayCalories(_past), 400);
  });
}
