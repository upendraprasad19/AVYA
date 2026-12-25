@Timeout(Duration(minutes: 5))
library;

// OI-740 (plan docs/plans/meal-sync-lost-answer.md): the server stored a push or
// a delete, but its answer never reached the phone. What the user did since then
// must hold: a deleted meal stays deleted, a meal taken back stays.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_engine.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_remote.dart';

import 'nutrition_slot_fake_server.dart';
import 'nutrition_slot_harness.dart';

const _day = '2026-11-23';

void main() {
  late Directory dir;
  late FakeNslotServer server;
  late LossyLine line;
  late Dev a, b;
  final open = <Dev>[];

  Future<Dev> dev(String name, NslotRemote remote, {int offset = 0}) async {
    final d = await Dev.open(name, remote, clockOffsetMs: offset);
    open.add(d);
    return d;
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('nslot_lost');
    Hive.init(dir.path);
    server = FakeNslotServer();
    line = LossyLine(server);
    a = await dev('a', line);
    b = await dev('b', server, offset: 500);
    await a.sync();
    await b.sync();
  });
  tearDown(() async {
    for (final d in open) {
      await d.close();
    }
    open.clear();
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  Future<void> pushLost(Dev d) async {
    line.loseAnswers = true;
    await d.push();
    await d.settle();
    line.loseAnswers = false;
  }

  Future<void> settleAll() async {
    for (var i = 0; i < 3; i++) {
      await a.sync();
      await b.sync();
    }
  }

  num kcal(Dev d) => d.dayCalories(_day);
  Map<String, dynamic> undoOf(Dev d, String key) =>
      Map<String, dynamic>.from(d.nut.get(key) as Map);
  Map<dynamic, dynamic> ledger(Dev d) =>
      d.nut.get('$kNslotLedgerPrefix$_day') as Map? ?? const {};

  test('a meal deleted after a lost answer stays deleted on both phones',
      () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    await a.delete(k);
    await settleAll();
    expect((kcal(a), kcal(b)), (0, 0));
  });

  test('the push alone sends that delete: no pull is needed', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    await a.delete(k);
    await a.push();
    await a.settle();
    await b.pull();
    await b.settle();
    expect((kcal(a), kcal(b)), (0, 0));
  });

  test('the second meal of a slot, deleted after a lost answer', () async {
    await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await a.sync();
    final k = await a.log(_day, 'lunch', [('Rice', 100, 130)]);
    await pushLost(a);
    await a.delete(k);
    await a.push();
    await a.settle();
    await b.pull();
    await b.settle();
    expect((kcal(a), kcal(b)), (400, 400));
  });

  test('a delete whose answer was lost and then taken back: the meal stays',
      () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await a.sync();
    final undo = undoOf(a, k);
    await a.delete(k);
    await pushLost(a);
    await a.nut.put(k, undo);
    await settleAll();
    expect((kcal(a), kcal(b)), (400, 400));
  });

  test('one of two meals: deleted, answer lost, taken back', () async {
    await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    final k = await a.log(_day, 'lunch', [('Rice', 100, 130)]);
    await a.sync();
    final undo = undoOf(a, k);
    await a.delete(k);
    await pushLost(a);
    await a.nut.put(k, undo);
    await settleAll();
    expect((kcal(a), kcal(b)), (530, 530));
  });

  test('an edit on its way when the app was closed, then taken back: the push '
      'alone sends it', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await a.sync();
    await a.sync(); // the index now holds the revision too
    final before = undoOf(a, k);
    await a.editQty(k, 250);
    // Closed: nothing after the answer runs, so the index of what was sent
    // still says that the meal of before is in the cloud.
    line.onceOnTheWay = () async => a.ownerChanged = true;
    await a.push();
    await a.settle();
    a.ownerChanged = false;
    a.restart();
    await a.nut.put(k, before);
    await a.push();
    await a.settle();
    await b.pull();
    await b.settle();
    expect(((b.meals.single['items'] as List).single as Map)['quantity_g'],
        100.0);
  });

  test('a push that arrives after the delete that overtook it: the meal stays '
      'deleted', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    line.holdRequests = true;
    await a.push();
    await a.settle();
    line.holdRequests = false;
    await a.delete(k);
    await a.push();
    await a.settle();
    await line.deliver();
    await b.pull();
    await b.settle();
    expect(kcal(b), 400, reason: 'it did arrive');
    await settleAll();
    expect((kcal(a), kcal(b)), (0, 0));
  });

  test('a push that arrives twice, the meal deleted while it is on its way: it '
      'stays deleted', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    line
      ..sendTwice = true
      ..onceOnTheWay = () => a.delete(k);
    await a.push();
    await a.settle();
    expect(kcal(a), 0);
    await settleAll();
    expect((kcal(a), kcal(b)), (0, 0));
  });

  test('deleted on both phones, taken back on the first while its delete is on '
      'the way: the UNDO was last, the meal stays', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await a.sync();
    await b.sync();
    final undo = undoOf(a, k);
    final onB = b.nut.keys.firstWhere((x) => nslotIsMealRow(x, b.nut.get(x)));
    await b.delete(onB as String);
    await a.delete(k);
    line.beforeItArrives = () async {
      await b.push();
      await b.settle();
      await a.nut.put(k, undo);
    };
    await a.push();
    await a.settle();
    await settleAll();
    expect((kcal(a), kcal(b)), (400, 400));
  });

  test('tried again and again without a network: noted once, and gone with the '
      'first answer', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    line.dropRequests = true;
    var writes = 0;
    final sub = a.nut
        .watch(key: '$kNslotLedgerPrefix$_day')
        .listen((_) => writes++);
    for (var i = 0; i < 4; i++) {
      await a.push();
      await a.settle();
    }
    await sub.cancel();
    line.dropRequests = false;
    final id = (a.nut.get(k) as Map)['entry_id'];
    expect(((ledger(a)['lunch'] as Map)['o'] as Map)[id], hasLength(1));
    expect(writes, 1);
    await a.push();
    await a.settle();
    expect((ledger(a)['lunch'] as Map).containsKey('o'), isFalse);
  });

  test('signed out while the note goes to the disk: nothing is sent', () async {
    await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    final before = server.calls.length;
    final sub = a.nut
        .watch(key: '$kNslotLedgerPrefix$_day')
        .listen((_) => a.ownerChanged = true);
    await a.push();
    await a.settle();
    await sub.cancel();
    expect(a.ownerChanged, isTrue, reason: 'the note was written');
    expect(server.calls.skip(before).where((c) => c != 'now'), isEmpty);
  });

  test('a meal moved after a lost answer is in the new slot alone', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    await a.move(k, 'dinner');
    await settleAll();
    for (final d in [a, b]) {
      expect([for (final m in d.meals) m['meal_type']], ['dinner']);
    }
  });

  test('a meal another phone adds in between stays', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    await b.sync();
    await b.log(_day, 'lunch', [('Egg', 50, 78)]);
    await b.sync();
    await a.delete(k);
    await settleAll();
    expect((kcal(a), kcal(b)), (78, 78));
  });

  test('another phone edited it in between: the edit stays (S9)', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    await b.sync();
    final onB = b.nut.keys.firstWhere((x) => nslotIsMealRow(x, b.nut.get(x)));
    await b.editQty(onB as String, 250);
    await b.sync();
    await a.delete(k);
    await settleAll();
    for (final d in [a, b]) {
      expect(((d.meals.single['items'] as List).single as Map)['quantity_g'],
          250.0);
    }
  });

  test('another phone made the same edit: it is not this phone\'s own, and the '
      'delete does not take it away (S9)', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await a.sync();
    await b.sync();
    line.dropRequests = true;
    await a.editQty(k, 250);
    await a.push();
    await a.settle();
    line.dropRequests = false;
    await a.delete(k);
    final onB = b.nut.keys.firstWhere((x) => nslotIsMealRow(x, b.nut.get(x)));
    await b.editQty(onB as String, 250);
    await b.push();
    await b.settle();
    await settleAll();
    for (final d in [a, b]) {
      expect(((d.meals.single['items'] as List).single as Map)['quantity_g'],
          250.0);
    }
  });

  test('the app was closed in between: the note is on the disk', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    a.restart();
    await a.delete(k);
    await settleAll();
    expect((kcal(a), kcal(b)), (0, 0));
  });

  test('a full reload in between does not bring it back', () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    await a.delete(k);
    await a.section.restoreBody(kUser, fetchRows: () => server.rowsPage());
    await a.settle();
    expect(kcal(a), 0);
    await settleAll();
    expect((kcal(a), kcal(b)), (0, 0));
  });

  test('a request that never arrived: the delete is asked once, then silence',
      () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    line.dropRequests = true;
    await a.push();
    await a.settle();
    line.dropRequests = false;
    await a.delete(k);
    await settleAll();
    expect((kcal(a), kcal(b)), (0, 0));
    final before = server.calls.length;
    await a.push();
    await a.settle();
    expect(server.calls.skip(before).where((c) => c != 'now'), isEmpty,
        reason: 'nothing is owed any more');
  });

  test('the kill switch: no note is written and an old one is not read',
      () async {
    final k = await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await pushLost(a);
    expect((ledger(a)['lunch'] as Map)['o'], isNotEmpty);
    await a.cfg.put(kDisableNutritionSentNoteKey, true);
    await a.delete(k);
    await settleAll();
    expect((kcal(a), kcal(b)), (400, 400), reason: 'the behaviour of before');

    await a.log(_day, 'dinner', [('Rice', 100, 130)]);
    await pushLost(a);
    expect(ledger(a).containsKey('dinner'), isFalse);
  });

  test('a broken note is read as far as it goes, and never throws', () {
    Map<String, List<String>>? sent(Object? o) =>
        NslotLedgerSlot.fromJson({'rev': 3, 'ua': 'u', 'e': {'x': 's'}, 'o': o})
            ?.sent;
    expect(sent(null), isEmpty);
    expect(sent('text'), isEmpty);
    expect(sent([1]), isEmpty);
    expect(sent({'x': 's'}), isEmpty, reason: 'no list');
    expect(sent({'x': 's', 'y': ['s@t', '', 7]}), {
      'y': ['s@t', '', '7'],
    });
  });

  test('an answered push leaves the ledger as it was before OI-740', () async {
    await a.log(_day, 'lunch', [('Dal', 100, 400)]);
    await a.sync();
    expect((ledger(a)['lunch'] as Map).keys.toSet(), {'rev', 'ua', 'e'});
  });

  // One phone writes, the other only reads: whatever is lost on the way, no
  // push and no pull may change what the writing phone shows.
  test('one writer: sync never changes what the user sees', () async {
    final failures = <String>[];
    for (var seed = 0; seed < 250 && failures.length < 3; seed++) {
      final rng = Random(seed);
      final s = FakeNslotServer(seed: seed);
      final l = LossyLine(s);
      final w = await Dev.open('w$seed', l);
      final r = await Dev.open('r$seed', s);
      await w.sync();
      await r.sync();
      final trail = <String>[];
      Map<String, dynamic>? undo;
      for (var step = 0; step < 40; step++) {
        final keys = [
          for (final k in w.nut.keys)
            if (nslotIsMealRow(k, w.nut.get(k))) k as String,
        ];
        if (rng.nextInt(4) == 0) await l.deliver();
        final roll = rng.nextInt(10);
        final slot = ['lunch', 'dinner'][rng.nextInt(2)];
        if (roll < 2 || (roll < 6 && keys.isEmpty)) {
          await w.log(_day, slot, [('Dal', 100, 100 + rng.nextInt(9) * 10)]);
          trail.add('log');
        } else if (roll == 2) {
          await w.editQty(keys[rng.nextInt(keys.length)], 10 + rng.nextInt(90));
          trail.add('edit');
        } else if (roll == 3) {
          final k = keys[rng.nextInt(keys.length)];
          undo = undoOf(w, k);
          await w.delete(k);
          trail.add('delete');
        } else if (roll == 4) {
          final u = undo;
          if (u != null && nslotUndoRefusal(u, w.nut, true) == null) {
            await w.nut.put(u['id'] as String, u);
            trail.add('undo');
          }
          undo = null;
        } else if (roll == 5) {
          await w.move(keys[rng.nextInt(keys.length)], slot);
          trail.add('move');
        } else {
          l
            ..loseAnswers = rng.nextInt(3) == 0
            ..dropRequests = rng.nextInt(6) == 0
            ..holdRequests = rng.nextInt(5) == 0;
          final before = w.content();
          await (roll < 9 ? w.push() : w.pull());
          await w.settle();
          trail.add('${roll < 9 ? 'push' : 'pull'}'
              '${l.dropRequests ? '!' : l.holdRequests ? '~' : l.loseAnswers ? '?' : ''}');
          l
            ..loseAnswers = false
            ..dropRequests = false
            ..holdRequests = false;
          if ('${w.content()}' != '$before') {
            failures.add('seed $seed after $trail\n$before\n${w.content()}');
            break;
          }
        }
      }
      final want = w.content();
      await l.deliver();
      for (var i = 0; i < 3; i++) {
        await w.sync();
        await r.sync();
      }
      if ('${w.content()}' != '$want' || '${r.content()}' != '$want') {
        failures.add('seed $seed end $trail');
      }
      await w.close();
      await r.close();
    }
    expect(failures, isEmpty);
  });
}
