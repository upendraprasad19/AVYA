@Timeout(Duration(minutes: 3))
library;

// Programme step 6d-ii (OI-587, plan docs/plans/custom-food-slot-carry.md): the
// slot sync carries a logged entry's unknown marker in BOTH directions.
// `unknown_fields` (entry) and `unknown` (each item) travel as the cloud entry
// keys `u` and `ui` (a list of per-item lists, position WITHIN the entry); both
// sets are part of the signature. Tests P2 (payload), P3/P3b/P4/P5/P6 (two
// devices), P7 (foreign cloud rows), P8 (what a restored entry feeds the
// writer), P9 (the creation-only switch), P10 (an older build strips), P11 (the
// fake server never aliases), P12 (the upgrade state). P1 (the pure signature)
// lives in nutrition_slot_merge_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_engine.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_merge.dart';
import 'package:icanbefitter/core/services/sync/nutrition_slot_remote.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_food_modes/search_mode_body.dart'
    show relogItem;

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

  /// Two devices, both re-baselined on an empty server, sharing ONE spy so
  /// `spy.puts` counts every put of either.
  Future<(Dev, Dev, SpyRemote)> pairWithSpy() async {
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

  Map<String, dynamic> only(Dev d) =>
      Map<String, dynamic>.from(d.meals.single);

  List<Map> itemsOf(Map<dynamic, dynamic> m) =>
      [for (final i in m['items'] as List) i as Map];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('nslot_unknown');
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

  // ------------------------------------------------------------------ P2

  group('P2 push payload', () {
    Map<String, dynamic> row(String id,
            {List<Object?>? entryU, required List<Object?> items}) =>
        {
          'date': d1,
          'meal_type': 'lunch',
          'entry_id': id,
          'total_calories': 300,
          'total_protein': 20,
          'total_carbs': 30,
          'total_fat': 10,
          'total_fiber': 5,
          'items': items,
          if (entryU != null) kEntryUnknownKey: entryU,
          'logged_at': '2026-11-23T04:00:00.000Z',
          'created_at': '2026-11-23T04:00:00.000Z',
          'source': 'manualSearch',
        };
    Map<String, dynamic> item(String name, {Object? unknown}) => {
          'name': name,
          'quantity_g': 100,
          'calories': 100,
          'protein': 5,
          'carbs': 5,
          'fat': 5,
          'fiber': 1,
          if (unknown != null) kItemUnknownKey: unknown,
        };
    Map<String, dynamic> entryOf(Map<String, dynamic> r) =>
        NslotEngine.buildPayload(
            [NslotLocalRow('nlog_${d1}_lunch_aaaaaaaa', r)])!.entries.single;

    test('an unmarked row sends exactly the HEAD key set (no u, no ui)', () {
      final e = entryOf(row('e1', items: [item('Dal'), item('Rice')]));
      expect(e.keys.toSet(), {'id', 'k', 's', 'la', 'ca', 'src', 't', 'n'});
      expect(e.containsKey('u'), isFalse);
      expect(e.containsKey('ui'), isFalse);
    });

    test('the key constants keep their cloud spelling', () {
      expect(kEntryCloudUnknownKey, 'u');
      expect(kEntryCloudItemUnknownKey, 'ui');
    });

    test('a marked entry sends u; a mixed row sends ui by position', () {
      final e = entryOf(row('e1', entryU: [
        'protein'
      ], items: [
        item('Dal', unknown: ['protein']),
        item('Rice'),
      ]));
      expect(e['u'], ['protein']);
      expect(e['ui'], [
        ['protein'],
        <String>[],
      ]);
    });

    test('entry marker only: u and no ui; item markers only: ui and no u', () {
      final a = entryOf(row('e1', entryU: ['fat'], items: [item('Dal')]));
      expect(a['u'], ['fat']);
      expect(a.containsKey('ui'), isFalse);
      final b = entryOf(row('e2', items: [
        item('Dal', unknown: ['carbs']),
      ]));
      expect(b.containsKey('u'), isFalse);
      expect(b['ui'], [
        ['carbs']
      ]);
    });

    test('the sent lists are the NORMALISED ones (junk, order, duplicates)', () {
      final a = entryOf(row('e1', entryU: [
        'bogus',
        'fat',
        'protein',
        'protein'
      ], items: [
        item('Dal', unknown: ['fat', 'zzz', 'protein']),
      ]));
      expect(a['u'], ['protein', 'fat']);
      expect(a['ui'], [
        ['protein', 'fat']
      ]);
      final b = entryOf(row('e2', entryU: ['bogus'], items: [
        item('Dal', unknown: 'protein'),
      ]));
      expect(b.containsKey('u'), isFalse);
      expect(b.containsKey('ui'), isFalse);
    });

    test('ui is aligned to the items that are SENT (a non-Map item is skipped)',
        () {
      final e = entryOf(row('e1', items: [
        'not-a-map',
        item('Dal'),
        item('Rice', unknown: ['protein']),
      ]));
      expect(e['n'], 2);
      expect(e['ui'], [
        <String>[],
        ['protein'],
      ]);
    });
  });

  // ------------------------------------------------------------------ P3, P3b

  test('P3: a mixed entry travels exactly, and nothing is pushed again',
      () async {
    final (p, w, spy) = await pairWithSpy();
    await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
        unknownByItem: {
          0: ['protein']
        });
    await p.sync();
    await w.sync();
    final m = only(w);
    expect(m[kEntryUnknownKey], ['protein']);
    final its = itemsOf(m);
    expect(its[0][kItemUnknownKey], ['protein']);
    expect(its[1].containsKey(kItemUnknownKey), isFalse);
    expect(w.content(), p.content());
    final before = spy.puts;
    await p.sync();
    await w.sync();
    await p.sync();
    await w.sync();
    expect(spy.puts, before, reason: 'equal signatures: the ledger is quiet');
    expect(w.content(), p.content());
  });

  test('P3b: ui is by position within the entry, in a shuffled two-entry slot',
      () async {
    server.shuffleItems = true;
    final (p, w, _) = await pairWithSpy();
    // BOTH entries carry a marker (on different item positions), so whichever
    // sorts second in the slot starts at a non-zero slot-global item index.
    for (var day = 1; day <= 6; day++) {
      final date = '2026-12-0$day';
      await p.log(date, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
          unknownByItem: {
            0: ['protein']
          });
      await p.log(date, 'lunch', [('Roti', 50, 90), ('Poha', 100, 150)],
          unknownByItem: {
            1: ['fat']
          });
    }
    await p.sync();
    await w.sync();
    expect(w.content(), p.content());
    expect(w.meals, hasLength(12));
    for (final m in w.meals) {
      final its = itemsOf(m);
      final names = [for (final i in its) i['name']];
      final marked = names.contains('Poha') ? 'Poha' : 'Dal';
      final known = names.contains('Poha') ? 'Roti' : 'Rice';
      final field = marked == 'Poha' ? 'fat' : 'protein';
      expect(m[kEntryUnknownKey], [field], reason: '$names');
      expect(its[names.indexOf(marked)][kItemUnknownKey], [field],
          reason: '$names');
      expect(its[names.indexOf(known)].containsKey(kItemUnknownKey), isFalse,
          reason: '$names');
    }
  });

  // ------------------------------------------------------------------ P4

  test('P4: a marker-only edit is pushed, and a clear reaches the other device',
      () async {
    final (p, w, spy) = await pairWithSpy();
    final k = await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
        unknown: ['protein']);
    await p.sync();
    await w.sync();
    expect(only(w)[kEntryUnknownKey], ['protein']);

    var before = spy.puts;
    await p.clearMarker(k); // what a stated total leaves: items keep theirs
    await p.sync();
    expect(spy.puts, before + 1, reason: 'the entry marker is part of the signature');
    await w.sync();
    final m = only(w);
    expect(m.containsKey(kEntryUnknownKey), isFalse);
    for (final i in itemsOf(m)) {
      expect(i[kItemUnknownKey], ['protein'],
          reason: "A's state travels: the items are still marked on B");
    }
    before = spy.puts;
    for (var i = 0; i < 2; i++) {
      await p.sync();
      await w.sync();
    }
    expect(spy.puts, before, reason: 'the item-only shape does not ping-pong');
    expect(w.content(), p.content());

    // An item-only edit is pushed as well.
    before = spy.puts;
    await p.setItemMarker(k, 0, const []);
    await p.sync();
    expect(spy.puts, before + 1);
    await w.sync();
    final its = itemsOf(only(w));
    expect(its[0].containsKey(kItemUnknownKey), isFalse);
    expect(its[1][kItemUnknownKey], ['protein']);
    before = spy.puts;
    await p.sync();
    await w.sync();
    expect(spy.puts, before);
    expect(w.content(), p.content());
  });

  test('P4 mirror: a marker ADDED to an unmarked entry reaches the other device',
      () async {
    final (p, w, spy) = await pairWithSpy();
    final k = await p.log(d1, 'lunch', [('Dal', 150, 200)]);
    await p.sync();
    await w.sync();
    expect(only(w).containsKey(kEntryUnknownKey), isFalse);
    final before = spy.puts;
    await p.setMarker(k, ['carbs']);
    await p.sync();
    expect(spy.puts, before + 1);
    await w.sync();
    final m = only(w);
    expect(m[kEntryUnknownKey], ['carbs']);
    expect(itemsOf(m).single.containsKey(kItemUnknownKey), isFalse,
        reason: 'no copy rule: the items come back as the sender had them');
    expect(w.content(), p.content());
  });

  // ------------------------------------------------------------------ P5

  // The harness clock is virtual and deterministic (+1000 ms per write, each device
  // with its own offset), so which side wins is DECIDED by the test with
  // `advanceClock`, never read back from the clocks.
  Future<(Dev, Dev, String)> conflictPair({required bool wEditsLater}) async {
    final (p, w, _) = await pairWithSpy();
    final k = await p.log(d1, 'lunch', [('Dal', 150, 200)]);
    await p.sync();
    await w.sync();
    final wk = only(w)['id'] as String;
    if (wEditsLater) w.advanceClock(const Duration(seconds: 30));
    await p.setMarker(k, ['protein']);
    await w.editQty(wk, 300);
    for (var i = 0; i < 3; i++) {
      await p.sync();
      await w.sync();
    }
    expect(w.content(), p.content());
    return (p, w, k);
  }

  test('P5a: a conflict the marker edit wins keeps the marker on both devices',
      () async {
    final (p, w, _) = await conflictPair(wEditsLater: false);
    for (final d in [p, w]) {
      final m = only(d);
      expect(m[kEntryUnknownKey], ['protein'], reason: d.name);
      expect(itemsOf(m).single['quantity_g'], 150, reason: d.name);
    }
  });

  test('P5b: a conflict the quantity edit wins takes the whole row, marker gone',
      () async {
    final (p, w, _) = await conflictPair(wEditsLater: true);
    for (final d in [p, w]) {
      final m = only(d);
      expect(m.containsKey(kEntryUnknownKey), isFalse, reason: d.name);
      expect(itemsOf(m).single['quantity_g'], 300, reason: d.name);
    }
  });

  // ------------------------------------------------------------------ P6

  test('P6: a fresh device and a snapshot restore receive the entry exactly',
      () async {
    final (p, w, _) = await pairWithSpy();
    // A device that already re-baselined, and lacks the entry.
    final d = await dev('D', offset: 900);
    await d.sync();
    await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
        unknownByItem: {
          1: ['carbs']
        });
    await p.sync();
    // (a) a brand-new device: the re-baseline.
    final c = await dev('C', offset: 1300);
    await c.sync();
    // (b) the steady restore on the already re-baselined D.
    final snapshot = await server.rowsPage();
    final r = await d.section
        .restoreBody(kUser, preFetched: snapshot, fetchRows: () async => snapshot);
    expect(r.ok, isTrue);
    for (final x in [c, d]) {
      final m = only(x);
      expect(m[kEntryUnknownKey], ['carbs'], reason: x.name);
      final its = itemsOf(m);
      expect(its[0].containsKey(kItemUnknownKey), isFalse, reason: x.name);
      expect(its[1][kItemUnknownKey], ['carbs'], reason: x.name);
      expect(x.content(), p.content(), reason: x.name);
    }
    await w.sync();
    expect(w.content(), p.content());
  });

  // ------------------------------------------------------------------ P7

  group('P7 foreign cloud rows', () {
    Map<String, dynamic> cloud({
      Object? u,
      Object? ui,
      bool withU = true,
      bool withUi = true,
      int nItems = 2,
      bool legacy = false,
    }) =>
        {
          'id': 'row-1',
          'date': d1,
          'meal_type': 'lunch',
          'rev': 1,
          'legacy_rev': 0,
          'updated_at': '2026-11-23T04:00:00.000000+00:00',
          'created_at': '2026-11-23T04:00:00.000000+00:00',
          'total_calories': 300,
          'total_protein': 20,
          'total_carbs': 30,
          'total_fat': 10,
          'total_fiber': 5,
          'entries': legacy
              ? null
              : [
                  {
                    'id': 'e1',
                    'k': 'nlog_${d1}_lunch_aaaaaaaa',
                    's': 'x',
                    'la': '2026-11-23T04:00:00.000Z',
                    'ca': '2026-11-23T04:00:00.000Z',
                    'src': 'manualSearch',
                    't': {
                      'calories': 300,
                      'protein': 20,
                      'carbs': 30,
                      'fat': 10,
                      'fiber': 5
                    },
                    'n': nItems,
                    if (withU) 'u': u,
                    if (withUi) 'ui': ui,
                  },
                ],
          'nutrition_log_items': [
            for (var i = 0; i < nItems; i++)
              {
                'entry_key': 'e1',
                'item_index': i,
                'food_name': 'Food$i',
                'quantity_g': 100,
                'calories': 100,
                'protein': 5,
                'carbs': 5,
                'fat': 5,
                'fiber': 1,
              },
          ],
        };

    Map<String, dynamic> local(Map<String, dynamic> raw) =>
        NslotCloudRow.fromJson(raw)!.toLocalEntries().single;

    void expectUnmarked(Map<String, dynamic> m) {
      expect(m.containsKey(kEntryUnknownKey), isFalse);
      for (final i in m['items'] as List) {
        expect((i as Map).containsKey(kItemUnknownKey), isFalse);
      }
    }

    test('absent, empty, junk and non-list keys all give an unmarked row', () {
      expectUnmarked(local(cloud(withU: false, withUi: false)));
      expectUnmarked(local(cloud(u: <String>[], ui: <Object>[])));
      expectUnmarked(local(cloud(u: ['x'], ui: [
        ['x'],
        'y'
      ])));
      expectUnmarked(local(cloud(u: 'protein', ui: 'x')));
      expectUnmarked(local(cloud(u: null, ui: null)));
      expectUnmarked(local(cloud(legacy: true)));
    });

    test('a marked row is rebuilt through the normaliser', () {
      final m = local(cloud(u: [
        'fat',
        'protein',
        'bogus'
      ], ui: [
        ['fat', 'protein'],
        <String>[],
      ]));
      expect(m[kEntryUnknownKey], ['protein', 'fat']);
      final its = [for (final i in m['items'] as List) i as Map];
      expect(its[0][kItemUnknownKey], ['protein', 'fat']);
      expect(its[1].containsKey(kItemUnknownKey), isFalse);
    });

    test('a ui longer than the item count is applied by position, excess ignored',
        () {
      final m = local(cloud(nItems: 1, ui: [
        ['protein'],
        ['fat'],
        ['carbs'],
      ]));
      final its = [for (final i in m['items'] as List) i as Map];
      expect(its, hasLength(1));
      expect(its.single[kItemUnknownKey], ['protein']);
      expect(m.containsKey(kEntryUnknownKey), isFalse);
    });

    test('a ui SHORTER than the item count marks only the leading items', () {
      final m = local(cloud(ui: [
        ['fat']
      ]));
      final its = [for (final i in m['items'] as List) i as Map];
      expect(its[0][kItemUnknownKey], ['fat']);
      expect(its[1].containsKey(kItemUnknownKey), isFalse);
    });

    test('each rebuilt marker is its own list (no shared instance)', () {
      final m = local(cloud(u: ['protein'], ui: [
        ['protein'],
        ['protein'],
      ]));
      final its = [for (final i in m['items'] as List) i as Map];
      expect(identical(its[0][kItemUnknownKey], its[1][kItemUnknownKey]), isFalse);
      expect(identical(m[kEntryUnknownKey], its[0][kItemUnknownKey]), isFalse);
    });
  });

  // ------------------------------------------------------------------ P8

  test('P8: a restored mixed entry feeds splitMealRows and relogItem exactly',
      () async {
    final (p, w, _) = await pairWithSpy();
    await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
        unknownByItem: {
          0: ['protein']
        });
    await p.sync();
    await w.sync();
    final restored = only(w);
    final marked = NutritionWriteService.splitMealRows(
      sourceRow: restored,
      itemIndex: 0,
      newSlot: 'dinner',
      newEntryId: 'new-1',
      newKey: 'nlog_${d1}_dinner_11111111',
      nowIso: '2026-11-23T10:00:00.000Z',
    );
    expect(marked.newRow[kEntryUnknownKey], ['protein']);
    expect(marked.sourceRow.containsKey(kEntryUnknownKey), isFalse,
        reason: 'the row left holds only the known food');
    final known = NutritionWriteService.splitMealRows(
      sourceRow: restored,
      itemIndex: 1,
      newSlot: 'dinner',
      newEntryId: 'new-2',
      newKey: 'nlog_${d1}_dinner_22222222',
      nowIso: '2026-11-23T10:00:00.000Z',
    );
    expect(known.newRow.containsKey(kEntryUnknownKey), isFalse,
        reason: 'no false mark on the known food');
    expect(known.sourceRow[kEntryUnknownKey], ['protein']);
    final its = itemsOf(restored);
    expect(relogItem(FoodItem.fromMap(Map<String, dynamic>.from(its[0]))).unknown,
        ['protein']);
    expect(relogItem(FoodItem.fromMap(Map<String, dynamic>.from(its[1]))).unknown,
        isEmpty);
  });

  // ------------------------------------------------------------------ P9

  group('P9 the creation-only switch', () {
    Future<void> engage() async {
      HiveService.debugMarkInitializedForTests();
      final cfg = await Hive.openBox('configBox');
      await cfg.put('disable_logged_unknown_marker', true);
      expect(SyncFlags.loggedUnknownMarkerEnabled, isFalse,
          reason: 'precondition: the switch is really engaged');
    }

    Future<void> release() async {
      await Hive.box('configBox').delete('disable_logged_unknown_marker');
    }

    test('a stored marker still travels, still moves the signature, survives a pull',
        () async {
      final (p, w, spy) = await pairWithSpy();
      final k = await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
          unknown: ['protein']);
      final expectedSig = nslotSignature(p.nut.get(k) as Map);
      await engage();
      try {
        // (a) pushed with u, signed with the marker.
        await p.sync();
        final entry = ((await server.rowsPage()).single['entries'] as List).single
            as Map;
        expect(entry['u'], ['protein']);
        expect(entry['s'], expectedSig);
        // (c) a device with the switch engaged pulls it and KEEPS it locally.
        await w.sync();
        expect(only(w)[kEntryUnknownKey], ['protein']);
        expect(itemsOf(only(w))[0][kItemUnknownKey], ['protein']);
        // and then pushes an edit: the cloud copy still has u.
        await w.editQty(only(w)['id'] as String, 222);
        await w.sync();
        final after = ((await server.rowsPage()).single['entries'] as List).single
            as Map;
        expect(after['u'], ['protein']);
        await p.sync();
        // (b) a clear is a signature change under the switch too.
        final before = spy.puts;
        await p.clearMarker(k);
        await p.sync();
        expect(spy.puts, before + 1);
        await w.sync();
        expect(only(w).containsKey(kEntryUnknownKey), isFalse);
      } finally {
        await release();
      }
    });
  });

  // ------------------------------------------------------------------ P10

  test('P10: an older build strips the markers; the new device takes the cloud',
      () async {
    final (p, w, spy) = await pairWithSpy();
    await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)],
        unknown: ['protein']);
    await p.sync();
    await w.sync();
    expect(only(w)[kEntryUnknownKey], ['protein']);
    // What an older build's buildPayload writes for the same slot: the fixed
    // key set only. (It keeps the NEW `s`, unlike a real old build: the client
    // recomputes signatures from content and ignores `s`.)
    final rows = [
      for (final m in p.meals)
        NslotLocalRow(m['id'] as String, Map<String, dynamic>.from(m)),
    ];
    final pl = NslotEngine.buildPayload(rows)!;
    final stripped = [
      for (final e in pl.entries)
        Map<String, dynamic>.from(e)
          ..remove('u')
          ..remove('ui'),
    ];
    final res = await server.put(
        date: d1,
        mealType: 'lunch',
        baseRev: server.currentRev(d1, 'lunch'),
        totals: pl.totals,
        entries: stripped,
        items: pl.items);
    expect(res.ok, isTrue);
    await p.sync();
    expect(only(p).containsKey(kEntryUnknownKey), isFalse,
        reason: 'the originating device loses the marker too (stated, 2.5)');
    for (final i in itemsOf(only(p))) {
      expect(i.containsKey(kItemUnknownKey), isFalse);
    }
    final before = spy.puts;
    await w.sync();
    await p.sync();
    await w.sync();
    expect(spy.puts, before, reason: 'no loop');
    expect(w.content(), p.content());
  });

  // ------------------------------------------------------------------ P11

  group('P11 the fake server keeps its own copy', () {
    test('mutating the pushed payload or a read page never changes the row',
        () async {
      final rows = [
        NslotLocalRow('nlog_${d1}_lunch_aaaaaaaa', {
          'date': d1,
          'meal_type': 'lunch',
          'entry_id': 'e1',
          'total_calories': 100,
          'total_protein': 5,
          'total_carbs': 5,
          'total_fat': 5,
          'total_fiber': 1,
          kEntryUnknownKey: ['protein'],
          'items': [
            {
              'name': 'Dal',
              'quantity_g': 100,
              'calories': 100,
              'protein': 5,
              'carbs': 5,
              'fat': 5,
              'fiber': 1,
              kItemUnknownKey: ['protein'],
            },
          ],
          'logged_at': '2026-11-23T04:00:00.000Z',
          'created_at': '2026-11-23T04:00:00.000Z',
          'source': 'manualSearch',
        }),
      ];
      final pl = NslotEngine.buildPayload(rows)!;
      final r = await server.put(
          date: d1,
          mealType: 'lunch',
          baseRev: 0,
          totals: pl.totals,
          entries: pl.entries,
          items: pl.items);
      expect(r.ok, isTrue);
      (pl.entries.single['u'] as List).add('FORGED');
      (pl.entries.single['t'] as Map)['calories'] = 99999;
      final page1 = await server.rowsPage();
      final e1 = (page1.single['entries'] as List).single as Map;
      expect(e1['u'], ['protein'], reason: 'the put copied the payload');
      expect((e1['t'] as Map)['calories'], 100);
      (e1['u'] as List).add('FORGED2');
      (e1['t'] as Map)['calories'] = 77777;
      final e2 = ((await server.rowsPage()).single['entries'] as List).single
          as Map;
      expect(e2['u'], ['protein'], reason: 'a read page is its own copy');
      expect((e2['t'] as Map)['calories'], 100);
    });
  });

  // ------------------------------------------------------------------ P12

  group('P12 the upgrade state', () {
    /// Puts markers into the Hive row WITHOUT touching logged_at: the shape
    /// 6d-i left behind (the row changed, the ledger still holds the unmarked
    /// signature).
    Future<void> rawMark(Dev d, String key,
        {List<String>? entry, Map<int, List<String>> items = const {}}) async {
      final m = Map<String, dynamic>.from(d.nut.get(key) as Map);
      if (entry != null) m[kEntryUnknownKey] = entry;
      m['items'] = [
        for (final (i, it) in (m['items'] as List).indexed)
          {
            ...Map<String, dynamic>.from(it as Map),
            if (items[i] != null) kItemUnknownKey: items[i],
          },
      ];
      await d.nut.put(key, m);
    }

    test('a marked 6d-i row is pushed ONCE; an unmarked row beside it is not',
        () async {
      final (p, w, spy) = await pairWithSpy();
      final kA = await p.log(d1, 'lunch', [('Dal', 150, 200), ('Rice', 100, 130)]);
      await p.log(d1, 'lunch', [('Egg', 50, 80)]);
      await p.sync();
      await w.sync();
      final headSig = nslotSignature(p.nut.get(kA) as Map);
      await rawMark(p, kA, entry: [
        'protein'
      ], items: {
        0: ['protein'],
        1: ['protein'],
      });
      expect(nslotSignature(p.nut.get(kA) as Map), isNot(headSig));
      final before = spy.puts;
      await p.push();
      await p.settle();
      expect(spy.puts, before + 1);
      final marked = [
        for (final e in ((await server.rowsPage()).single['entries'] as List))
          e as Map
      ].where((e) => e['u'] != null).toList();
      expect(marked, hasLength(1));
      expect(marked.single['ui'], [
        ['protein'],
        ['protein'],
      ]);
      await p.push();
      await p.settle();
      expect(spy.puts, before + 1, reason: 'a second push sends nothing');
      await w.sync();
      expect(w.content(), p.content());
      expect(w.meals.where((m) => m[kEntryUnknownKey] != null), hasLength(1));
      await p.sync();
      await w.sync();
      expect(spy.puts, before + 1, reason: 'and nothing loops');
    });

    test('items marked with the entry key EMPTY (after a stated total) travel',
        () async {
      final (p, w, spy) = await pairWithSpy();
      final k = await p.log(d1, 'dinner', [('Dal', 150, 200), ('Rice', 100, 130)]);
      await p.sync();
      await w.sync();
      await rawMark(p, k, items: {
        1: ['fat']
      });
      final before = spy.puts;
      await p.push();
      await p.settle();
      expect(spy.puts, before + 1);
      final e =
          ((await server.rowsPage()).single['entries'] as List).single as Map;
      expect(e.containsKey('u'), isFalse);
      expect(e['ui'], [
        <String>[],
        ['fat']
      ]);
      await w.sync();
      final m = only(w);
      expect(m.containsKey(kEntryUnknownKey), isFalse);
      expect(itemsOf(m)[1][kItemUnknownKey], ['fat']);
      expect(itemsOf(m)[0].containsKey(kItemUnknownKey), isFalse);
      await p.sync();
      await w.sync();
      expect(spy.puts, before + 1);
      expect(w.content(), p.content());
    });
  });
}
