@Timeout(Duration(minutes: 3))
library;

// Programme step 5b (OI-558 item 6, docs/plans/move-meal-item.md T8): a split
// (one food out of a combined entry) through the nutrition slot sync.
//
// The local write is the harness's `splitItem`, which calls the writer's own
// pure `splitMealRows` / `destinationKeyFor`, so the harness cannot drift from
// the writer. Pinned: a second device converges on two entries and the same
// day total, in BOTH push orders (the engine pushes slots alphabetically, so
// breakfast -> lunch pushes the shrunk source first, dinner -> breakfast the
// new slot first); a concurrent OLDER edit of the source on the other device
// loses to the bumped `logged_at`; the two rows have different entry ids.
//
// Mutants (each reddens a test below): `splitMealRows` not bumping the
// source's `logged_at`; the new row sharing the source's `entry_id`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'nutrition_slot_fake_server.dart';
import 'nutrition_slot_harness.dart';

const d1 = '2026-11-23';

void main() {
  late Directory dir;
  late FakeNslotServer server;
  final open = <Dev>[];

  Future<Dev> dev(String name, {int offset = 0}) async {
    final d = await Dev.open(name, server, clockOffsetMs: offset);
    open.add(d);
    return d;
  }

  Future<(Dev, Dev)> pair() async {
    final p = await dev('P');
    final w = await dev('W', offset: 500);
    await p.sync();
    await w.sync();
    return (p, w);
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('nslot_split');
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

  for (final (from, to) in [('breakfast', 'lunch'), ('dinner', 'breakfast')]) {
    test('split $from -> $to: the other device converges on two entries and '
        'the same day total', () async {
      final (p, w) = await pair();
      final k = await w.log(
          d1, from, [('Dal', 150, 200), ('Rice', 100, 130), ('Roti', 40, 90)]);
      await w.sync();
      await p.sync();
      final totalBefore = p.dayCalories(d1);
      expect(totalBefore, w.dayCalories(d1));

      await w.splitItem(k, 1, to);
      expect(w.dayCalories(d1), totalBefore,
          reason: 'the split itself conserves the day total');
      await w.sync();
      await p.sync();

      expect(p.content(), w.content());
      expect(p.meals, hasLength(2));
      expect(p.dayCalories(d1), totalBefore);
      final ids = p.meals.map((m) => m['entry_id']).toSet();
      expect(ids, hasLength(2), reason: 'the new food is its own entry');
      final bySlot = {for (final m in p.meals) m['meal_type']: m};
      expect((bySlot[from]!['items'] as List), hasLength(2));
      expect((bySlot[to]!['items'] as List), hasLength(1));
      expect(w.failures, isEmpty);
      expect(p.failures, isEmpty);
    });
  }

  test('a concurrent OLDER edit of the source on the other device loses to '
      'the split (the source logged_at is bumped)', () async {
    final (p, w) = await pair();
    final k = await p.log(d1, 'breakfast', [('Dal', 150, 200), ('Rice', 100, 130)]);
    await p.sync();
    await w.sync();

    // P edits the quantity (its clock), then W — whose clock is an hour
    // ahead — splits the same entry. Neither has synced the other yet.
    await p.editQty(k, 999);
    w.advanceClock(const Duration(hours: 1));
    await w.splitItem(k, 1, 'lunch');

    await w.sync();
    await p.sync();
    await w.sync();
    await p.sync();

    expect(p.content(), w.content());
    expect(p.meals, hasLength(2),
        reason: 'the split wins: the older edit must not undo it');
    final breakfast = p.meals.firstWhere((m) => m['meal_type'] == 'breakfast');
    expect((breakfast['items'] as List), hasLength(1));
  });
}
