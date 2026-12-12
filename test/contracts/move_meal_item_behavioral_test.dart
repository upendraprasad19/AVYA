// test/contracts/move_meal_item_behavioral_test.dart
//
// Contract: nutrition_item_move (programme step 5b, OI-558 item 6).
// Writer: NutritionWriteService.moveMealItem + splitMealRows (+ the shared key
// rule destinationKeyFor, which moveMealLog uses too).
// Readers: NutritionReadService.totalMacrosForDate (the day total), the
// Hive rows the card groups by meal_type, the slot sync (T8, its own file).
//
// FAILS when: a split changes the day total (recompute from items instead of
// allocating the STORED totals), moves the wrong food (no identity guard),
// writes the rows one by one (food loss on a failed write), names the key by
// `DateTime.parse` (wrong day east of IST), or a second un-awaited move of a
// one-food row writes a second row with the same entry_id.
//
// Plan: docs/plans/move-meal-item.md (T1, T2, T3, T5, T6).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/dart_source_slice.dart';
import '../nutrition_write_service/helpers/nws_test_setup.dart';

const _day = '2026-12-04';
final _dayDate = DateTime(2026, 12, 4, 12);
const _oldLoggedAt = '2026-12-04T03:00:00.000Z';
const _oldCreatedAt = '2026-12-04T02:30:00.000Z';

Map<String, dynamic> _item(String name, double q, double cal, double p,
        [double c = 0, double f = 0, double fib = 0]) =>
    {
      'name': name,
      'quantity_g': q,
      'calories': cal,
      'protein': p,
      'carbs': c,
      'fat': f,
      'fiber': fib,
    };

Map<String, dynamic> _row({
  required String key,
  required List<Map<String, dynamic>> items,
  required Map<String, num> totals,
  String slot = 'breakfast',
  String entryId = 'entry-src',
  String date = _day,
}) =>
    {
      'id': key,
      'log_key': key,
      'date': date,
      'meal_type': slot,
      'total_calories': totals['cal'] ?? 0,
      'total_protein': totals['p'] ?? 0,
      'total_carbs': totals['c'] ?? 0,
      'total_fat': totals['f'] ?? 0,
      'total_fiber': totals['fib'] ?? 0,
      'items': items,
      'source': 'manualSearch',
      'logged_at': _oldLoggedAt,
      'created_at': _oldCreatedAt,
      'entry_id': entryId,
    };

String _snapshot() {
  final box = HiveService.instance.nutritionBox;
  final keys = box.keys.map((k) => k.toString()).toList()..sort();
  return jsonEncode({for (final k in keys) k: box.get(k)});
}

Map<String, num> _day5() =>
    NutritionReadService.instance.totalMacrosForDate(_dayDate);

/// What the sheet shows and sends: calories, or the Atwater fallback when 0.
double _shownKcal(Map<String, dynamic> it) {
  final cal = (it['calories'] as num).toDouble();
  if (cal > 0) return cal;
  return 4 * (it['protein'] as num).toDouble() +
      4 * (it['carbs'] as num).toDouble() +
      9 * (it['fat'] as num).toDouble();
}

Future<WriteResult> _move(
  String key,
  int idx,
  String slot,
  Map<String, dynamic> item,
) =>
    NutritionWriteService.instance.moveMealItem(
      logKey: key,
      itemIndex: idx,
      newMealType: slot,
      expectedName: item['name'] as String,
      expectedQuantityG: (item['quantity_g'] as num).toDouble(),
      expectedKcal: _shownKcal(item),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(nwsTestSetup);
  tearDown(() async {
    NutritionWriteService.debugMoveItemFramesForTests = null;
    NutritionWriteService.debugAfterMoveItemPutForTests = null;
    NutritionWriteService.onStateChanged = null;
    await nwsTestTeardown();
  });

  const srcKey = 'nlog_2026-12-04_breakfast_aaaaaaaa';

  // ── T1: the day total is conserved for every kind of stored total ──────
  group('T1 totals are allocated, never recomputed', () {
    final fixtures = <String, ({
      List<Map<String, dynamic>> items,
      Map<String, num> totals,
    })>{
      'fractional items, stored round(sum)': (
        items: [
          _item('Dal', 100, 152.5, 5.5, 20.5, 1.5, 2.5),
          _item('Rice', 100, 152.5, 5.5, 20.5, 1.5, 2.5),
        ],
        totals: {'cal': 305, 'p': 11, 'c': 41, 'f': 3, 'fib': 5},
      ),
      'AI override (stored 500 over items 480)': (
        items: [
          _item('Dal', 100, 100, 10, 12, 2, 1),
          _item('Rice', 100, 380, 20, 60, 5, 3),
        ],
        totals: {'cal': 500, 'p': 35, 'c': 75, 'f': 9, 'fib': 5},
      ),
      'Edit-Macros edit (stored 400 over items 480)': (
        items: [
          _item('Dal', 100, 100, 10, 12, 2, 1),
          _item('Rice', 100, 380, 20, 60, 5, 3),
        ],
        totals: {'cal': 400, 'p': 25, 'c': 60, 'f': 6, 'fib': 3},
      ),
      'a zero-kcal item in the row': (
        items: [
          _item('Water', 250, 0, 0),
          _item('Rice', 100, 300, 6, 60, 1, 1),
        ],
        totals: {'cal': 300, 'p': 6, 'c': 60, 'f': 1, 'fib': 1},
      ),
      'plain integer row': (
        items: [
          _item('Oats', 50, 200, 7, 30, 4, 4),
          _item('Milk', 200, 120, 6, 10, 5, 0),
          _item('Banana', 100, 90, 1, 23, 0, 3),
        ],
        totals: {'cal': 410, 'p': 14, 'c': 63, 'f': 9, 'fib': 7},
      ),
      'a zero-calorie item with macros (Atwater fallback 185) under an override':
          (
        items: [
          _item('Rice', 150, 0, 4, 40, 1, 1),
          _item('Dal', 100, 100, 10, 12, 2, 1),
        ],
        totals: {'cal': 300, 'p': 14, 'c': 52, 'f': 3, 'fib': 2},
      ),
      'absent total_calories and a stored zero protein': (
        items: [
          _item('A', 100, 100, 10),
          _item('B', 100, 200, 20),
        ],
        totals: {'p': 0},
      ),
    };

    fixtures.forEach((name, fx) {
      for (var idx = 0; idx < fx.items.length; idx++) {
        test('$name: move item $idx keeps all five day totals exact',
            () async {
          final row = _row(key: srcKey, items: fx.items, totals: fx.totals);
          if (name.startsWith('absent')) row.remove('total_calories');
          await HiveService.instance.nutritionBox.put(srcKey, row);
          final before = _day5();

          final r = await _move(srcKey, idx, 'lunch', fx.items[idx]);
          expect(r.success, isTrue, reason: '${r.errorMessage}');

          expect(_day5(), before, reason: 'the day total must not move');
          final box = HiveService.instance.nutritionBox;
          final src = Map<String, dynamic>.from(box.get(srcKey) as Map);
          final moved = Map<String, dynamic>.from(box.get(r.logKey) as Map);
          expect(r.logKey, isNot(srcKey));
          expect(src['entry_id'], 'entry-src');
          expect(src['meal_type'], 'breakfast');
          expect(src['items'], hasLength(fx.items.length - 1));
          expect((src['items'] as List).map((e) => (e as Map)['name']),
              isNot(contains(fx.items[idx]['name'])));
          expect(moved['entry_id'], isNot('entry-src'));
          expect(moved['meal_type'], 'lunch');
          expect(moved['date'], _day);
          expect(moved['source'], 'manualSearch');
          expect(moved['created_at'], _oldCreatedAt,
              reason: 'the slot time label must not jump to now');
          expect((moved['items'] as List), hasLength(1));
          expect(((moved['items'] as List).first as Map)['name'],
              fx.items[idx]['name']);
          expect(moved['logged_at'], isNot(_oldLoggedAt));
          expect(src['logged_at'], moved['logged_at'],
              reason: 'both rows carry the new sync merge clock');
        });
      }
    });

    test('splitMealRows: injected clock lands on both rows; stored maps stay '
        'untouched; non-numeric item keys survive', () {
      final source = _row(
        key: srcKey,
        items: [
          {'food_name': 'Legacy', 'brand': 'x'},
          _item('B', 100, 200, 20),
        ],
        totals: {'cal': 200, 'p': 20},
      );
      final before = jsonEncode(source);
      final out = NutritionWriteService.splitMealRows(
        sourceRow: source,
        itemIndex: 0,
        newSlot: 'dinner',
        newEntryId: 'new-id',
        newKey: 'nlog_2026-12-04_dinner_bbbbbbbb',
        nowIso: '2030-01-01T00:00:00.000Z',
      );
      expect(jsonEncode(source), before, reason: 'input must not be mutated');
      expect(out.newRow['logged_at'], '2030-01-01T00:00:00.000Z');
      expect(out.sourceRow['logged_at'], '2030-01-01T00:00:00.000Z');
      final movedItem = (out.newRow['items'] as List).first as Map;
      expect(movedItem['food_name'], 'Legacy');
      expect(movedItem['brand'], 'x');
      expect(out.newRow['total_calories'], 0,
          reason: 'a zero-value item takes its (zero) share');
      expect(out.sourceRow['total_calories'], 200);
    });

    test('the STORED total is shared by item weight (an override is carried '
        'proportionally, not dropped, not left on the source)', () async {
      // AI override: items 100 + 380 = 480 kcal, stored 500.
      final dal = _item('Dal', 100, 100, 10, 12, 2, 1);
      final rice = _item('Rice', 100, 380, 20, 60, 5, 3);
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(
              key: srcKey,
              items: [dal, rice],
              totals: {'cal': 500, 'p': 35, 'c': 75, 'f': 9, 'fib': 5}));
      final r = await _move(srcKey, 0, 'lunch', dal);
      final box = HiveService.instance.nutritionBox;
      final moved = box.get(r.logKey) as Map;
      final src = box.get(srcKey) as Map;
      // round(500 * 100 / 480) = 104; the source keeps 396 (not the 380 its
      // item sums to, which would drop 16 kcal of the user's real total).
      expect(moved['total_calories'], 104);
      expect(src['total_calories'], 396);
      // protein: round(35 * 10 / 30) = 12, source 23.
      expect(moved['total_protein'], 12);
      expect(src['total_protein'], 23);

      // Edit-Macros edit: stored 400 over items 480: Rice moved = round(400 *
      // 380 / 480) = 317, the source keeps 83.
      await box.clear();
      await box.put(
          srcKey,
          _row(
              key: srcKey,
              items: [dal, rice],
              totals: {'cal': 400, 'p': 25, 'c': 60, 'f': 6, 'fib': 3}));
      final r2 = await _move(srcKey, 1, 'dinner', rice);
      expect((box.get(r2.logKey) as Map)['total_calories'], 317);
      expect((box.get(srcKey) as Map)['total_calories'], 83);
    });

    test('an item with calories 0 takes its Atwater-fallback share, and the '
        'identity guard accepts the fallback kcal the sheet shows', () async {
      final rice = _item('Rice', 150, 0, 4, 40, 1, 1); // 4*4 + 4*40 + 9*1 = 185
      final dal = _item('Dal', 100, 100, 10, 12, 2, 1);
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(
              key: srcKey,
              items: [rice, dal],
              totals: {'cal': 300, 'p': 14, 'c': 52, 'f': 3, 'fib': 2}));
      final r = await NutritionWriteService.instance.moveMealItem(
        logKey: srcKey,
        itemIndex: 0,
        newMealType: 'lunch',
        expectedName: 'Rice',
        expectedQuantityG: 150,
        expectedKcal: 185, // what the sheet shows and sends
      );
      expect(r.success, isTrue, reason: '${r.code} ${r.errorMessage}');
      final box = HiveService.instance.nutritionBox;
      // round(300 * 185 / 285) = 195; the source keeps 105.
      expect((box.get(r.logKey) as Map)['total_calories'], 195);
      expect((box.get(srcKey) as Map)['total_calories'], 105);
    });

    test('an absurd row is the stated non-conserving case (the FC6 clamp wins)',
        () async {
      final items = [_item('A', 100, 100, 1), _item('B', 100, 100, 1)];
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(key: srcKey, items: items, totals: {'cal': 999999, 'p': 2}));
      final r = await _move(srcKey, 0, 'lunch', items[0]);
      expect(r.success, isTrue);
      final src = HiveService.instance.nutritionBox.get(srcKey) as Map;
      final moved = HiveService.instance.nutritionBox.get(r.logKey) as Map;
      // 999999 stored, shares of ~500k each: BOTH rows pass the FC6 ceiling
      // (15000), so dropping the clamp on either one reddens this.
      expect(src['total_calories'], lessThanOrEqualTo(15000));
      expect(moved['total_calories'], lessThanOrEqualTo(15000));
    });
  });

  // ── T2: no-ops and refusals leave the box byte-identical ──────────────
  group('T2 refusals and no-ops', () {
    final items = [_item('A', 100, 100, 5), _item('B', 100, 200, 10)];
    Future<void> seed() => HiveService.instance.nutritionBox.put(
        srcKey,
        _row(key: srcKey, items: items, totals: {'cal': 300, 'p': 15}));

    test('same slot is a no-op', () async {
      await seed();
      final before = _snapshot();
      final r = await _move(srcKey, 0, 'breakfast', items[0]);
      expect(r.success, isTrue);
      expect(_snapshot(), before);
    });

    test('refusals carry a code and write nothing', () async {
      await seed();
      final before = _snapshot();
      final cases = <String, WriteResult>{
        'bad_index': await _move(srcKey, 5, 'lunch', items[0]),
        'bad_index ': await _move(srcKey, -1, 'lunch', items[0]),
        'bad_slot': await _move(srcKey, 0, 'brunch', items[0]),
        'not_found': await _move('nlog_none', 0, 'lunch', items[0]),
        'item_changed': await _move(srcKey, 1, 'lunch', items[0]),
      };
      cases.forEach((code, r) {
        expect(r.success, isFalse, reason: code);
        expect(r.code, code.trim(), reason: code);
      });
      expect(_snapshot(), before);
    });

    test('the identity guard compares the quantity and the kcal too (the same '
        'food, edited, is not the food the sheet showed)', () async {
      await seed();
      final before = _snapshot();
      final qty = await NutritionWriteService.instance.moveMealItem(
        logKey: srcKey,
        itemIndex: 0,
        newMealType: 'lunch',
        expectedName: 'A',
        expectedQuantityG: 250,
        expectedKcal: 100,
      );
      final kcal = await NutritionWriteService.instance.moveMealItem(
        logKey: srcKey,
        itemIndex: 0,
        newMealType: 'lunch',
        expectedName: 'A',
        expectedQuantityG: 100,
        expectedKcal: 180,
      );
      expect(qty.code, 'item_changed');
      expect(kcal.code, 'item_changed');
      expect(_snapshot(), before);
    });

    test('a non-canonical stored date is refused (bad_date)', () async {
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(
              key: srcKey,
              items: items,
              totals: {'cal': 300},
              date: '2026-12-04T00:00:00.000Z'));
      final before = _snapshot();
      final r = await _move(srcKey, 0, 'lunch', items[0]);
      expect(r.code, 'bad_date');
      expect(_snapshot(), before);
    });

    test('a malformed item is a fail, never a throw', () async {
      final bad = [
        {'name': 5, 'quantity_g': 'x'},
        _item('B', 100, 200, 10),
      ];
      await HiveService.instance.nutritionBox.put(
          srcKey, _row(key: srcKey, items: bad, totals: {'cal': 200}));
      final before = _snapshot();
      final r = await NutritionWriteService.instance.moveMealItem(
        logKey: srcKey,
        itemIndex: 0,
        newMealType: 'lunch',
        expectedName: 'x',
        expectedQuantityG: 0,
        expectedKcal: 0,
      );
      expect(r.success, isFalse);
      expect(_snapshot(), before);
    });

    test('a one-food row delegates to moveMealLog: same entry, no second row',
        () async {
      final one = [_item('Oats', 100, 300, 10)];
      await HiveService.instance.nutritionBox
          .put(srcKey, _row(key: srcKey, items: one, totals: {'cal': 300}));
      final r = await _move(srcKey, 0, 'lunch', one[0]);
      expect(r.success, isTrue);
      final box = HiveService.instance.nutritionBox;
      expect(box.containsKey(srcKey), isFalse);
      expect(box.keys, hasLength(1));
      expect((box.get(r.logKey) as Map)['entry_id'], 'entry-src');
    });
  });

  // ── T3: identity, double invocation, collisions ───────────────────────
  group('T3 identity and collisions', () {
    test('stale index: the same call after the list changed moves nothing',
        () async {
      final items = [
        _item('A', 100, 100, 5),
        _item('B', 100, 200, 10),
        _item('C', 100, 300, 15),
      ];
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(key: srcKey, items: items, totals: {'cal': 600, 'p': 30}));
      // A is moved first; the sheet still holds B at index 1.
      final first = await _move(srcKey, 0, 'lunch', items[0]);
      expect(first.success, isTrue);
      final before = _snapshot();
      final stale = await _move(srcKey, 1, 'dinner', items[1]);
      expect(stale.code, 'item_changed',
          reason: 'index 1 is now C, not the B the sheet showed');
      expect(_snapshot(), before);
    });

    test('double invocation of the same food moves ONE food', () async {
      final items = [
        _item('A', 100, 100, 5),
        _item('B', 100, 200, 10),
        _item('C', 100, 300, 15),
      ];
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(key: srcKey, items: items, totals: {'cal': 600, 'p': 30}));
      final res = await Future.wait([
        _move(srcKey, 1, 'lunch', items[1]),
        _move(srcKey, 1, 'lunch', items[1]),
      ]);
      expect(res.where((r) => r.success), hasLength(1));
      final src = HiveService.instance.nutritionBox.get(srcKey) as Map;
      expect((src['items'] as List).map((e) => (e as Map)['name']),
          ['A', 'C']);
    });

    test('two un-awaited moves of a ONE-food row leave one row (claim)',
        () async {
      final one = [_item('Oats', 100, 300, 10)];
      await HiveService.instance.nutritionBox
          .put(srcKey, _row(key: srcKey, items: one, totals: {'cal': 300}));
      final res = await Future.wait([
        _move(srcKey, 0, 'lunch', one[0]),
        _move(srcKey, 0, 'lunch', one[0]),
      ]);
      expect(res.where((r) => r.success), hasLength(1));
      expect(res.map((r) => r.code), contains('move_in_progress'));
      expect(HiveService.instance.nutritionBox.keys, hasLength(1));
    });

    test('two un-awaited splits of IDENTICAL twin foods move ONE (the writer '
        'claims the row, the identity guard alone cannot tell twins apart)',
        () async {
      final egg = _item('Egg', 50, 70, 6);
      final items = [egg, Map<String, dynamic>.from(egg), _item('Toast', 30, 80, 3)];
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(key: srcKey, items: items, totals: {'cal': 220, 'p': 15}));
      final res = await Future.wait([
        _move(srcKey, 0, 'lunch', egg),
        _move(srcKey, 0, 'lunch', egg),
      ]);
      expect(res.where((r) => r.success), hasLength(1));
      expect(res.map((r) => r.code), contains('move_in_progress'));
      final src = HiveService.instance.nutritionBox.get(srcKey) as Map;
      expect((src['items'] as List), hasLength(2));
    });

    test('an un-awaited moveMealLog (Edit Macros) during a split is refused: '
        'it must not act on the already-shrunk row', () async {
      final items = [_item('A', 100, 100, 5), _item('B', 100, 200, 10)];
      await HiveService.instance.nutritionBox.put(
          srcKey, _row(key: srcKey, items: items, totals: {'cal': 300}));
      final split = _move(srcKey, 1, 'lunch', items[1]);
      final whole = NutritionWriteService.instance
          .moveMealLog(logKey: srcKey, newMealType: 'dinner');
      final res = await Future.wait([split, whole]);
      expect(res[0].success, isTrue);
      expect(res[1].code, 'move_in_progress');
      expect(HiveService.instance.nutritionBox.containsKey(srcKey), isTrue);
    });

    test('two un-awaited moveMealLog calls on one row: the second is refused '
        '(the claim lives in moveMealLog itself, not only in moveMealItem)',
        () async {
      final one = [_item('Oats', 100, 300, 10)];
      await HiveService.instance.nutritionBox
          .put(srcKey, _row(key: srcKey, items: one, totals: {'cal': 300}));
      final res = await Future.wait([
        NutritionWriteService.instance
            .moveMealLog(logKey: srcKey, newMealType: 'lunch'),
        NutritionWriteService.instance
            .moveMealLog(logKey: srcKey, newMealType: 'dinner'),
      ]);
      expect(res[0].success, isTrue);
      expect(res[1].code, 'move_in_progress');
      expect(HiveService.instance.nutritionBox.keys, hasLength(1));
    });

    test('the same food already in the destination: first FREE key, two '
        'entries stay two', () async {
      final oats = _item('Oats', 100, 300, 10);
      final lunch = await NutritionWriteService.instance.logMeal(
        date: _dayDate,
        mealType: 'lunch',
        items: const [
          FoodItem(
              name: 'Oats',
              quantityG: 100,
              calories: 300,
              protein: 10,
              carbs: 0,
              fat: 0,
              fiber: 0)
        ],
        source: NutritionWriteSource.manualSearch,
      );
      final items = [oats, _item('Milk', 100, 100, 5)];
      await HiveService.instance.nutritionBox.put(
          srcKey, _row(key: srcKey, items: items, totals: {'cal': 400}));
      final r = await _move(srcKey, 0, 'lunch', oats);
      expect(r.success, isTrue);
      expect(r.logKey, '${lunch.logKey}_2');
      expect(HiveService.instance.nutritionBox.containsKey(lunch.logKey),
          isTrue);
    });

    test('a second split of the SAME row while one is in flight is refused; '
        'issued one after the other, both land (no lost write)', () async {
      final items = [
        _item('A', 100, 100, 5),
        _item('B', 100, 200, 10),
        _item('C', 100, 300, 15),
      ];
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(key: srcKey, items: items, totals: {'cal': 600, 'p': 30}));
      final f1 = _move(srcKey, 0, 'lunch', items[0]);
      final f2 = _move(srcKey, 0, 'lunch', items[1]);
      final res = await Future.wait([f1, f2]);
      expect(res[0].success, isTrue);
      expect(res[1].code, 'move_in_progress');
      // The user (or the sheet) tries again once the first write finished.
      final again = await _move(srcKey, 0, 'lunch', items[1]);
      expect(again.success, isTrue,
          reason: '${again.code} ${again.errorMessage}');
      final lunchKeys = HiveService.instance.nutritionBox.keys
          .where((k) => k.toString().contains('_lunch_'));
      expect(lunchKeys, hasLength(2));
    });
  });

  // ── T5: the shared key rule ───────────────────────────────────────────
  group('T5 destination key rule', () {
    final goldens = <List<Map<String, dynamic>>>[
      [_item('Oats', 100, 300, 10)],
      [_item('Milk', 200, 120, 6)],
      [_item('Dal', 150.5, 200, 9), _item('Rice', 100, 130, 3)],
      [_item('Egg', 50, 70, 6)],
      [_item('Paneer Tikka', 120, 280, 18)],
    ];

    test('destinationKeyFor is byte-identical to computeLogKey on the stored '
        'IST date (checked in the zone the suite runs in; the source ban below '
        'is the guard against the DateTime.parse pair)', () {
      for (final items in goldens) {
        final foods = [for (final m in items) FoodItem.fromMap(m)];
        for (final slot in ['breakfast', 'lunch', 'dinner', 'snacks']) {
          final expected = NutritionWriteService.computeLogKey(
              istDate: utcDateOfIstDateStr(_day)!,
              mealType: slot,
              items: foods);
          expect(
              NutritionWriteService.destinationKeyFor(
                  _day, slot, items, (_) => false),
              expected);
        }
      }
    });

    test('the writers never use DateTime.parse / computeLogKey (source ban: CI '
        'pins IST and cannot see the zone itself)', () {
      final src = stripDartComments(
          File('lib/core/services/nutrition_write_service.dart')
              .readAsStringSync());
      for (final header in [
        'Future<WriteResult> moveMealLog({',
        'Future<WriteResult> moveMealItem({',
      ]) {
        final body = functionBody(src, header);
        expect(body, isNotEmpty, reason: header);
        expect(body, isNot(contains('DateTime.parse(')), reason: header);
        expect(body, isNot(contains('computeLogKey(')), reason: header);
      }
    });

    test('the key a move writes names the row date in the process zone '
        '(run it with TZ=Asia/Singapore to see the old defect)', () async {
      final items = [_item('A', 100, 100, 5), _item('B', 100, 200, 10)];
      await HiveService.instance.nutritionBox.put(
          srcKey, _row(key: srcKey, items: items, totals: {'cal': 300}));
      final item = await _move(srcKey, 0, 'lunch', items[0]);
      expect(item.logKey, startsWith('nlog_${_day}_lunch_'));
      final whole = await NutritionWriteService.instance
          .moveMealLog(logKey: srcKey, newMealType: 'dinner');
      expect(whole.logKey, startsWith('nlog_${_day}_dinner_'));
    });
  });

  // ── T6: failure atomicity and order ───────────────────────────────────
  group('T6 failure atomicity and write order', () {
    final items = [_item('A', 100, 100, 5), _item('B', 100, 200, 10)];
    late String preSource;

    Future<void> seed() async {
      await HiveService.instance.nutritionBox.put(
          srcKey,
          _row(key: srcKey, items: items, totals: {'cal': 300, 'p': 15}));
      preSource = jsonEncode(HiveService.instance.nutritionBox.get(srcKey));
    }

    test('(a) the NEW row is listed before the source', () async {
      await seed();
      List<String>? order;
      NutritionWriteService.debugMoveItemFramesForTests =
          (f) => order = f.keys.toList();
      final r = await _move(srcKey, 0, 'lunch', items[0]);
      expect(r.success, isTrue);
      expect(order, [r.logKey, srcKey]);
    });

    for (final poison in ['source', 'new']) {
      test('(${poison == 'source' ? 'b' : 'c'}) a write that fails AFTER '
          'Hive began its transaction leaves both keys as they were '
          '(poison in the $poison frame)', () async {
        await seed();
        String? newKey;
        var invalidations = 0;
        NutritionWriteService.onStateChanged = () => invalidations++;
        NutritionWriteService.debugMoveItemFramesForTests = (frames) {
          newKey = frames.keys.firstWhere((k) => k != srcKey);
          final target = poison == 'source' ? srcKey : newKey!;
          (frames[target] as Map<String, dynamic>)['poison'] = Object();
        };
        final r = await _move(srcKey, 0, 'lunch', items[0]);
        expect(r.success, isFalse);
        final box = HiveService.instance.nutritionBox;
        expect(jsonEncode(box.get(srcKey)), preSource);
        expect(box.containsKey(newKey), isFalse,
            reason: 'a half-written split must not keep the new row');
        expect(invalidations, 0);
      });
    }

    test('(d) moveMealLog with an un-encodable macro update: fail, source '
        'kept, claim released', () async {
      await seed();
      final r1 = await NutritionWriteService.instance.moveMealLog(
        logKey: srcKey,
        newMealType: 'lunch',
        macroUpdates: <String, dynamic>{'x': Object()},
      );
      expect(r1.success, isFalse);
      final box = HiveService.instance.nutritionBox;
      expect(jsonEncode(box.get(srcKey)), preSource,
          reason: 'a failed put must never reach the delete');
      expect(box.keys, hasLength(1));
      final r2 = await NutritionWriteService.instance
          .moveMealLog(logKey: srcKey, newMealType: 'lunch');
      expect(r2.success, isTrue, reason: 'the in-flight claim was released');
    });

    test('(e) Hive throwing AFTER the commit (compaction) is still a success: '
        'rows written, UI refreshed once', () async {
      await seed();
      var invalidations = 0;
      NutritionWriteService.onStateChanged = () => invalidations++;
      NutritionWriteService.debugAfterMoveItemPutForTests =
          () => throw StateError('compaction failed after commit');
      final r = await _move(srcKey, 0, 'lunch', items[0]);
      NutritionWriteService.debugAfterMoveItemPutForTests = null;
      expect(r.success, isTrue, reason: '${r.code} ${r.errorMessage}');
      final box = HiveService.instance.nutritionBox;
      expect(box.containsKey(r.logKey), isTrue);
      expect(((box.get(srcKey) as Map)['items'] as List), hasLength(1));
      expect(invalidations, 1);
    });

    test('a successful split invalidates once', () async {
      await seed();
      var invalidations = 0;
      NutritionWriteService.onStateChanged = () => invalidations++;
      final r = await _move(srcKey, 0, 'lunch', items[0]);
      expect(r.success, isTrue);
      expect(invalidations, 1);
    });
  });
}
