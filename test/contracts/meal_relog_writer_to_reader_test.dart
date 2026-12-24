// LOG AGAIN TODAY and its UNDO (docs/plans/meal-history-by-day.md, task 4).
//
// Writer: NutritionWriteService.relogMeals / undoRelog.
// Readers: NutritionReadService.totalMacrosForDate, TodaysMealsCard, the slot
// sync (test/sync/nutrition_slot_relog_test.dart). Real Hive.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

const _rice = FoodItem(
    name: 'Rice', quantityG: 150, calories: 400, protein: 8, carbs: 88, fat: 1,
    fiber: 1);
const _dal = FoodItem(
    name: 'Dal', quantityG: 100, calories: 240, protein: 14, carbs: 30, fat: 6,
    fiber: 5);

final _svc = NutritionWriteService.instance;
Box<dynamic> get _box => HiveService.instance.nutritionBox;

Map<String, Map> _rowsOf(String day) => {
      for (final k in _box.keys)
        if (_box.get(k) case final Map m when m['date'] == day) k as String: m,
    };

Map<String, num> _today() =>
    NutritionReadService.instance.totalMacrosForDate(nowWall());

Future<String> _logPast(List<FoodItem> items,
    {String meal = 'dinner', int? kcal}) async {
  final r = await _svc.logMeal(
    date: DateTime.utc(2026, 12, 23, 15),
    mealType: meal,
    items: items,
    overrideTotalCals: kcal,
    source: NutritionWriteSource.manualSearch,
  );
  return r.logKey!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var clock = DateTime.utc(2026, 12, 24, 6);
  var refreshes = 0;

  setUp(() async {
    await nwsTestSetup();
    for (final name in [
      HiveService.configBoxName,
      HiveService.migrationBoxName,
    ]) {
      if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
    }
    SyncService.pausedForSimulation = true;
    clock = DateTime.utc(2026, 12, 24, 6);
    setTestClock(() => clock);
    NutritionWriteService.undoNow = () => clock;
    refreshes = 0;
    NutritionWriteService.onStateChanged = () => refreshes++;
  });
  tearDown(() async {
    NutritionWriteService.debugAfterRelogWriteForTests = null;
    NutritionWriteService.onStateChanged = null;
    NutritionWriteService.undoNow = DateTime.now;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await nwsTestTeardown();
  });

  test('a meal edited by hand is added exactly as it was saved', () async {
    final key = await _logPast(const [_rice, _dal], kcal: 700);
    await _svc.editLog(logKey: key, updates: {'total_carbs': 95});
    final before = jsonEncode(_box.get(key));
    refreshes = 0;

    final r = await _svc.relogMeals(logKeys: [key]);

    expect(r.result.success, isTrue, reason: '${r.result.errorMessage}');
    expect(refreshes, 1, reason: 'the screen follows the write');
    final t = _today();
    expect((t['calories'], t['protein'], t['carbs'], t['fat'], t['fiber']),
        (700, 22, 95, 7, 6));
    expect(jsonEncode(_box.get(key)), before, reason: 'the past day is as it was');
    final row = _rowsOf('2026-12-24').values.single;
    expect(row['meal_type'], 'dinner');
    expect(row['source'], 'mealRelog');
    expect(row['created_at'], '2026-12-24T06:00:00.000Z');
    expect(row['logged_at'], '2026-12-24T06:00:00.000Z',
        reason: "the sync's clock: the past one would lose to any other row");
    expect(r.receipt!.entryIds, {row['entry_id']});
    expect(row['entry_id'], isNot((_box.get(key) as Map)['entry_id']));
  });

  test('the new row has the keys a logged meal has', () async {
    final key = await _logPast(const [_rice]);
    await _svc.relogMeals(logKeys: [key]);
    final relogged = _rowsOf('2026-12-24').entries.single;
    expect(relogged.value.keys.toSet(), (_box.get(key) as Map).keys.toSet());
    expect(relogged.value['id'], relogged.key);
    expect(relogged.value['log_key'], relogged.key);
  });

  test('two entries with the same foods are two entries again', () async {
    final a = await _logPast(const [_rice]);
    final b = await _logPast(const [_rice]);
    expect(b, '${a}_2');
    final r = await _svc.relogMeals(logKeys: [a, b]);
    final rows = _rowsOf('2026-12-24');
    expect(rows, hasLength(2));
    expect(rows.values.map((m) => m['entry_id']).toSet(), hasLength(2));
    expect(r.receipt!.entryIds, hasLength(2));
    expect(_today()['calories'], 800);

    await _svc.relogMeals(logKeys: [a]);
    expect(_rowsOf('2026-12-24'), hasLength(3), reason: 'a third is a third');
  });

  test('all or nothing: a key that is gone, a meal without foods, no key',
      () async {
    final a = await _logPast(const [_rice]);
    await _box.put('nlog_old', {
      'id': 'nlog_old', 'date': '2026-12-23', 'meal_type': 'dinner',
      'total_calories': 300,
    });
    refreshes = 0;
    for (final keys in [
      [a, 'nlog_missing'],
      [a, 'nlog_old'],
      <String>[],
    ]) {
      final r = await _svc.relogMeals(logKeys: keys);
      expect(r.result.success, isFalse, reason: '$keys');
      expect(r.receipt, isNull);
    }
    expect(_rowsOf('2026-12-24'), isEmpty);
    expect(refreshes, 0);
  });

  test('snack goes to snack, whatever the old row calls it', () async {
    for (final type in ['snack', 'mid_morning', null]) {
      await _box.clear();
      await _box.put('nlog_s', {
        'id': 'nlog_s',
        'date': '2026-12-23',
        if (type != null) 'meal_type': type,
        'total_calories': 100,
        'items': [_dal.toMap()],
      });
      final r = await _svc.relogMeals(logKeys: ['nlog_s']);
      expect(r.result.success, isTrue);
      expect(_rowsOf('2026-12-24').values.single['meal_type'], 'snacks');
    }
  });

  group('the unknown marker is copied, not worked out again', () {
    Future<Map> relogOf({List<String>? entry, List<String>? item}) async {
      await _box.put('nlog_u', {
        'id': 'nlog_u',
        'date': '2026-12-23',
        'meal_type': 'lunch',
        'total_calories': 240,
        'total_protein': 12,
        'items': [
          {..._dal.toMap(), if (item != null) 'unknown': item},
        ],
        if (entry != null) 'unknown_fields': entry,
      });
      await _svc.relogMeals(logKeys: ['nlog_u']);
      return _rowsOf('2026-12-24').values.single;
    }

    test('a value the user has typed since stays known', () async {
      final m = await relogOf(item: ['protein']);
      expect(m.containsKey('unknown_fields'), isFalse);
      expect(((m['items'] as List).single as Map)['unknown'], ['protein']);
    });

    test('a marker only the entry holds is kept', () async {
      final m = await relogOf(entry: ['protein']);
      expect(m['unknown_fields'], ['protein']);
      expect(((m['items'] as List).single as Map).containsKey('unknown'),
          isFalse);
    });
  });

  test('the day is the IST day: 18:45 UTC is already tomorrow in India',
      () async {
    final key = await _logPast(const [_rice]);
    clock = DateTime.utc(2026, 12, 24, 18, 45);
    await _svc.relogMeals(logKeys: [key]);
    final row = _rowsOf('2026-12-25').entries.single;
    expect(row.key, startsWith('nlog_2026-12-25_dinner_'));
  });

  test('beside a log of the same food at the same moment: two rows', () async {
    final key = await _logPast(const [_rice]);
    final relog = _svc.relogMeals(logKeys: [key]);
    final log = _svc.logMeal(
        date: nowWall(),
        mealType: 'dinner',
        items: const [_rice],
        source: NutritionWriteSource.manualSearch);
    await Future.wait([relog, log]);
    expect(_rowsOf('2026-12-24'), hasLength(2));
    expect(_today()['calories'], 800);
  });

  test('a throw after the meal was written is a success, so nobody taps twice',
      () async {
    final key = await _logPast(const [_rice]);
    refreshes = 0;
    NutritionWriteService.debugAfterRelogWriteForTests =
        () => throw HiveError('compaction');
    final r = await _svc.relogMeals(logKeys: [key]);
    expect(r.result.success, isTrue);
    expect(_rowsOf('2026-12-24'), hasLength(1));
    expect(refreshes, 1);

    final removed = await _svc.undoRelog(r.receipt!);
    expect(removed, 1, reason: 'the same for the undo');
    expect(_rowsOf('2026-12-24'), isEmpty);
    expect(refreshes, 2);
  });

  group('what really failed', () {
    test('a meal that did not reach the box is a failure', () async {
      final key = await _logPast(const [_rice]);
      refreshes = 0;
      NutritionWriteService.debugAfterRelogWriteForTests = () {
        // Hive takes the rows out again when the disk refuses them.
        unawaited(_box.deleteAll(_rowsOf('2026-12-24').keys.toList()));
        throw HiveError('disk full');
      };
      final r = await _svc.relogMeals(logKeys: [key]);
      expect(r.result.success, isFalse);
      expect(r.receipt, isNull);
      expect(_rowsOf('2026-12-24'), isEmpty);
      expect(refreshes, 0);
    });

    test('an undo that did not reach the box removed nothing', () async {
      final key = await _logPast(const [_rice]);
      final receipt = (await _svc.relogMeals(logKeys: [key])).receipt!;
      final added = _rowsOf('2026-12-24');
      refreshes = 0;
      NutritionWriteService.debugAfterRelogWriteForTests = () {
        unawaited(_box.putAll(added));
        throw HiveError('disk full');
      };
      expect(await _svc.undoRelog(receipt), 0);
      expect(_today()['calories'], 400);
      expect(refreshes, 0);
    });
  });

  test('a stored total beyond every limit is not copied as it is', () async {
    await _box.put('nlog_huge', {
      'id': 'nlog_huge', 'date': '2026-12-23', 'meal_type': 'dinner',
      'total_calories': 9999999, 'items': [_rice.toMap()],
    });
    await _svc.relogMeals(logKeys: ['nlog_huge']);
    expect(_today()['calories'], lessThan(100000));
  });

  test('the copy and its removal are both sent to the cloud, also when Hive '
      'threw after the write', () async {
    final key = await _logPast(const [_rice]);
    final [_, meals, summary] = SyncService.instance.debugDelays;
    addTearDown(() {
      meals.cancel();
      summary.cancel();
    });
    SyncService.pausedForSimulation = false;
    void sent(String what) {
      expect((meals.isArmed, summary.isArmed), (true, true), reason: what);
      meals.cancel();
      summary.cancel();
    }

    for (final fault in <void Function()?>[
      null,
      () => throw HiveError('compaction'),
    ]) {
      NutritionWriteService.debugAfterRelogWriteForTests = fault;
      expect((meals.isArmed, summary.isArmed), (false, false));
      final r = await _svc.relogMeals(logKeys: [key]);
      sent('logged again');
      expect(await _svc.undoRelog(r.receipt!), 1);
      sent('taken back');
    }
  });

  group('UNDO', () {
    late RelogReceipt receipt;
    late List<String> past;

    setUp(() async {
      past = [
        await _logPast(const [_rice]),
        await _logPast(const [_dal]),
      ];
      await _svc.logMeal(
          date: nowWall(),
          mealType: 'lunch',
          items: const [_dal],
          source: NutritionWriteSource.manualSearch);
      receipt = (await _svc.relogMeals(logKeys: past)).receipt!;
      expect(_today()['calories'], 880);
      refreshes = 0;
    });

    test('takes the whole meal back and nothing else', () async {
      expect(await _svc.undoRelog(receipt), 2);
      expect(_today()['calories'], 240);
      expect(_rowsOf('2026-12-23').keys, unorderedEquals(past));
      expect(refreshes, 1);
      expect(_box.containsKey('recent_deletes'), isFalse,
          reason: 'the coach must not hear of a meal that was never eaten');
      expect(await _svc.undoRelog(receipt), 0);
    });

    test('also after one of them was moved to another meal', () async {
      final k = _rowsOf('2026-12-24')
          .entries
          .firstWhere((e) => receipt.entryIds.contains(e.value['entry_id']))
          .key;
      await _svc.moveMealLog(logKey: k, newMealType: 'breakfast');
      expect(await _svc.undoRelog(receipt), 2);
      expect(_today()['calories'], 240);
    });

    test('30 s after, not 31; not with the clock set back', () async {
      clock = receipt.at.add(const Duration(seconds: 31));
      expect(await _svc.undoRelog(receipt), 0);
      clock = receipt.at.subtract(const Duration(seconds: 1));
      expect(await _svc.undoRelog(receipt), 0);
      expect(_today()['calories'], 880);
      expect(refreshes, 0);
      clock = receipt.at.add(const Duration(seconds: 30));
      expect(await _svc.undoRelog(receipt), 2);
    });

    test('signed out meanwhile: nothing happens, nothing throws', () async {
      await HiveUserSession.closeAll();
      expect(await _svc.undoRelog(receipt), 0);
    });

    test('a deleted meal can still be put back afterwards', () async {
      final lunch = _rowsOf('2026-12-24')
          .entries
          .firstWhere((e) => e.value['meal_type'] == 'lunch')
          .key;
      await _svc.deleteLog(logKey: lunch, allowUndo: true);
      final again = await _svc.relogMeals(logKeys: past);
      await _svc.undoRelog(again.receipt!);
      final back = await _svc.restoreLastDeleted(expectedKey: lunch);
      expect(back.success, isTrue);
      expect(_box.containsKey(lunch), isTrue);
    });
  });
}
