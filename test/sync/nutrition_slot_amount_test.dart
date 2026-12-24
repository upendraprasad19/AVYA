@Timeout(Duration(minutes: 3))
library;

// The slot sync carries the amount of each food in words ("2 rotis"), plan
// docs/plans/food-amount-text.md, task 3: the cloud entry key `qi`, one text or
// null per item by position WITHIN the entry. It is NOT part of the signature,
// so `Dev.content()` cannot see it: every test looks at the rows.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/logged_amount_rules.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_engine.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_merge.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_remote.dart';

import 'nutrition_slot_fake_server.dart';
import 'nutrition_slot_harness.dart';

const _d = '2026-12-24';

void main() {
  late Directory dir;
  late FakeNslotServer server;
  final open = <Dev>[];

  Future<Dev> dev(String name, {int offset = 0}) async {
    final d = await Dev.open(name, server, clockOffsetMs: offset);
    open.add(d);
    return d;
  }

  Future<(Dev, Dev, SpyRemote)> pair() async {
    final p = await dev('P');
    final w = await dev('W', offset: 500);
    await p.sync();
    await w.sync();
    final spy = SpyRemote(server);
    for (final d in [p, w]) {
      d.server = spy;
      d.restart();
    }
    return (p, w, spy);
  }

  /// `food name -> amount` of every stored food; a food without one is null.
  Map<String, Object?> amounts(Dev d) => {
        for (final m in d.meals)
          for (final i in m['items'] as List)
            '${(i as Map)['name']}': i[kItemAmountKey],
      };

  /// [d] becomes a phone whose copy has no texts: it runs an older build, or
  /// pulled the meals before it was updated.
  Future<void> forget(Dev d) async {
    for (final k in d.nut.keys.toList()) {
      final v = d.nut.get(k);
      if (v is! Map || v['items'] is! List) continue;
      await d.nut.put(k, {
        ...Map<String, dynamic>.from(v),
        'items': [
          for (final i in v['items'] as List)
            Map<String, dynamic>.from(i as Map)..remove(kItemAmountKey),
        ],
      });
    }
  }

  Future<void> quiet(SpyRemote spy, List<Dev> devs) async {
    final before = spy.puts;
    for (var i = 0; i < 2; i++) {
      for (final d in devs) {
        await d.sync();
      }
    }
    expect(spy.puts, before, reason: 'nothing goes back and forth');
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nslot_amount');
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

  group('what is sent', () {
    Map<String, dynamic> item(String name, {Object? amount}) => {
          'name': name, 'quantity_g': 100, 'calories': 100, 'protein': 5,
          'carbs': 5, 'fat': 5, 'fiber': 1,
          if (amount != null) kItemAmountKey: amount,
        };
    Map<String, dynamic> entryOf(List<Object?> items) =>
        NslotEngine.buildPayload([
          NslotLocalRow('nlog_${_d}_lunch_aaaaaaaa', {
            'date': _d, 'meal_type': 'lunch', 'entry_id': 'e1',
            'total_calories': 100, 'total_protein': 5, 'total_carbs': 5,
            'total_fat': 5, 'total_fiber': 1, 'items': items,
            'logged_at': '2026-12-24T04:00:00.000Z',
            'created_at': '2026-12-24T04:00:00.000Z', 'source': 'aiText',
          })
        ])!
            .entries
            .single;

    test('an entry without amounts sends exactly the keys it always did', () {
      expect(entryOf([item('Dal'), item('Rice')]).keys.toSet(),
          {'id', 'k', 's', 'la', 'ca', 'src', 't', 'n'});
    });

    test('one text or null per food that is SENT (a non-Map member is skipped)',
        () {
      final e = entryOf([
        'not-a-map',
        item('Dal'),
        item('Roti', amount: '2 rotis'),
      ]);
      expect(e['n'], 2);
      expect(e[kEntryCloudItemAmountKey], [null, '2 rotis']);
    });

    test('junk in a stored row is not sent', () {
      for (final junk in <Object>[
        'x' * 300, '2${String.fromCharCode(0)} rotis',
        '2 rotis${String.fromCharCode(0xD83C)}', 2, const ['2 rotis'],
        '1 serving',
      ]) {
        expect(entryOf([item('Roti', amount: junk)]).keys,
            isNot(contains(kEntryCloudItemAmountKey)),
            reason: '$junk');
      }
    });

    test('the signature does not know it', () {
      Map<String, dynamic> row(Object? a) => {
            'total_calories': 100, 'total_protein': 5, 'total_carbs': 5,
            'total_fat': 5, 'total_fiber': 1,
            'items': [item('Roti', amount: a)],
          };
      expect(nslotSignature(row('2 rotis')), nslotSignature(row(null)));
    });
  });

  test('each amount stays with its own food: two entries of one meal, foods '
      'returned shuffled', () async {
    server.shuffleItems = true;
    final (p, w, spy) = await pair();
    // BOTH entries carry a text, on different positions, so the entry that
    // sorts second starts at a slot-wide index above 0.
    await p.log(_d, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
        amounts: {0: '1 bowl'});
    await p.log(_d, 'lunch', [('Roti', 50, 90), ('Poha', 100, 150)],
        amounts: {1: '2 plates'});
    await p.sync();
    await w.sync();
    const all = {'Dal': '1 bowl', 'Rice': null, 'Roti': null, 'Poha': '2 plates'};
    expect(amounts(w), all);
    expect(amounts(p), all);
    await quiet(spy, [p, w]);

    // A new phone, or the app installed again.
    final fresh = await dev('N', offset: 900);
    await fresh.sync();
    expect(amounts(fresh), all);
  });

  test('a phone without the texts logs into the meal: the phone that logged '
      'them keeps them, nothing goes back and forth', () async {
    final (p, w, spy) = await pair();
    await p.log(_d, 'lunch', [('Roti', 50, 90)], amounts: {0: '2 rotis'});
    await p.sync();
    await w.sync();
    await forget(w);
    await w.log(_d, 'lunch', [('Curd', 100, 60)]);
    await w.sync();
    await p.sync();
    expect(amounts(p), {'Roti': '2 rotis', 'Curd': null});
    await quiet(spy, [p, w]);
    expect(amounts(p), {'Roti': '2 rotis', 'Curd': null});
  });

  test('such a phone changes that very food: the text is gone, the food is '
      'right, nothing goes back and forth', () async {
    final (p, w, spy) = await pair();
    await p.log(_d, 'lunch', [('Roti', 50, 90)], amounts: {0: '2 rotis'});
    await p.sync();
    await w.sync();
    await forget(w);
    await w.editQty(w.meals.single['id'] as String, 75);
    await w.sync();
    await p.sync();
    expect(amounts(p), {'Roti': null});
    expect(((p.meals.single['items'] as List).single as Map)['quantity_g'], 75);
    expect(p.content(), w.content());
    await quiet(spy, [p, w]);
  });

  test('a change on a phone WITH the text takes it along', () async {
    final (p, w, _) = await pair();
    await p.log(_d, 'lunch', [('Roti', 50, 90)], amounts: {0: '2 rotis'});
    await p.sync();
    await w.sync();
    await w.editQty(w.meals.single['id'] as String, 75);
    await w.sync();
    await p.sync();
    expect(amounts(p), {'Roti': '2 rotis'});
  });

  test('a meal from before the slot sync keeps it when the phone first takes '
      'the new sync', () async {
    final p = await dev('P');
    await p.log(_d, 'lunch', [('Roti', 50, 90)],
        amounts: {0: '2 rotis'}, withId: false);
    await p.sync();
    expect(p.meals.single['entry_id'], isA<String>());
    expect(amounts(p), {'Roti': '2 rotis'});
    final fresh = await dev('N', offset: 500);
    await fresh.sync();
    expect(amounts(fresh), {'Roti': '2 rotis'});
  });

  test('a broken character never keeps a meal from being backed up', () async {
    final (p, w, _) = await pair();
    await p.log(_d, 'lunch', [('Roti', 50, 90)],
        amounts: {0: '2${String.fromCharCode(0)} rotis'});
    await p.sync();
    await w.sync();
    expect(w.dayCalories(_d), 90);
    expect(p.failures, isEmpty);
  });

  test('foreign rows: junk under the key gives no text, extra members are '
      'ignored', () {
    List<Object?> read(Object? qi) {
      final row = NslotCloudRow.fromJson({
        'id': 'r1', 'date': _d, 'meal_type': 'lunch', 'rev': 1,
        'updated_at': '2026-12-24T04:00:00Z', 'created_at': null,
        'legacy_rev': 0, 'total_calories': 1, 'total_protein': 1,
        'total_carbs': 1, 'total_fat': 1, 'total_fiber': 1,
        'entries': [
          {
            'id': 'e1', 'k': null, 's': 's', 'la': null, 'ca': null,
            'src': 'aiText', 't': const <String, dynamic>{}, 'n': 2,
            kEntryCloudItemAmountKey: qi,
          },
        ],
        'nutrition_log_items': [
          for (var i = 0; i < 2; i++)
            {
              'entry_key': 'e1', 'item_index': i, 'food_name': 'F$i',
              'quantity_g': 100, 'calories': 1, 'protein': 1, 'carbs': 1,
              'fat': 1, 'fiber': 1,
            },
        ],
      })!;
      return [
        for (final i in row.toLocalEntries().single['items'] as List)
          (i as Map).containsKey(kItemAmountKey) ? i[kItemAmountKey] : null,
      ];
    }

    expect(read(['2 rotis', null, 'extra']), ['2 rotis', null]);
    expect(read(['2 rotis']), ['2 rotis', null]);
    for (final junk in <Object?>[
      null, 'x', 7, const <Object>[], [3, 'y' * 300], [const [], null],
    ]) {
      expect(read(junk), [null, null], reason: '$junk');
    }
  });
}
