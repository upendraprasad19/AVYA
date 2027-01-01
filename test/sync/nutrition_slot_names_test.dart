@Timeout(Duration(minutes: 2))
library;

// OI-741 (plan docs/plans/meal-sync-lost-answer.md): a food's name the database
// refuses (U+0000, half an emoji, over 200 characters) must not keep its meal
// from being backed up.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_merge.dart';

import 'nutrition_slot_fake_server.dart';
import 'nutrition_slot_harness.dart';

const _day = '2026-11-23';

void main() {
  late Directory dir;
  late FakeNslotServer server;
  late Dev a, b;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('nslot_names');
    Hive.init(dir.path);
    server = FakeNslotServer();
    a = await Dev.open('a', server);
    b = await Dev.open('b', server, clockOffsetMs: 500);
    await a.sync();
    await b.sync();
  });
  tearDown(() async {
    await a.close();
    await b.close();
    await Hive.deleteFromDisk();
    dir.deleteSync(recursive: true);
  });

  String nameOn(Dev d) =>
      ((d.meals.single['items'] as List).single as Map)['name'] as String;

  final half = String.fromCharCode(0xD83E);
  final pair = '$half${String.fromCharCode(0xDD57)}';
  for (final (what, name, sent) in [
    ('half an emoji', 'Dosa $half', 'Dosa'),
    ('U+0000', 'Do${String.fromCharCode(0)}sa', 'Dosa'),
    ('a name of 240 characters', 'x' * 240, 'x' * 200),
    ('an emoji on the edge', '${'x' * 199}$pair', 'x' * 199),
    ('a space on the edge', '${'x' * 199} yz', 'x' * 199),
  ]) {
    test('$what: the meal reaches the other phone, and once is enough',
        () async {
      await a.log(_day, 'lunch', [(name, 100, 300)]);
      await a.push();
      await a.settle();
      expect(a.failures, isEmpty);
      await b.pull();
      await b.settle();
      expect(nameOn(b), sent);
      expect(nameOn(a), name, reason: 'the phone keeps what was typed');

      final before = server.calls.length;
      for (var i = 0; i < 2; i++) {
        await a.sync();
        await b.sync();
      }
      expect(
          server.calls.skip(before).where((c) => c.startsWith('put')), isEmpty);
      expect((nameOn(a), nameOn(b)), (name, sent));
    });
  }

  test('a name the database takes signs as it always did', () {
    // The signature of 2026-11-23: one that moves makes every phone send every
    // meal once more.
    expect(
        nslotCanonicalText({
          'total_calories': 300,
          'items': [
            {'name': ' Masala DOSA $pair ', 'quantity_g': 100, 'calories': 300},
            {'food_name': 'Chai', 'calories': 0},
          ],
        }),
        '300.000|0.000|0.000|0.000|0.000'
        ';masala dosa $pair|100.000|300.000|0.000|0.000|0.000|0.000'
        ';chai|0.000|0.000|0.000|0.000|0.000|0.000');
  });
}
