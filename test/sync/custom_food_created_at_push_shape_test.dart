// OI-652 (plan docs/plan-reviews/oi652-custom-food-created-at-utc.md, test 4):
// what the PUSH sends in `created_at`.
//
//   * a row the WRITER stamped goes out as a UTC instant (ends in `Z`): the old
//     writer sent the phone's local time with no offset, which the cloud read as
//     UTC (5.5 h in the future for an IST phone);
//   * a LEGACY row (a no-offset string already stored) is sent VERBATIM and its
//     fingerprint is UNCHANGED: the plan REJECTED a push-time heal, because a
//     changed fingerprint makes the row look like an unpushed local edit
//     (`shouldAdoptCloudFood`) and re-pushes stale content over another device's
//     edit;
//   * a row that already carries an offset is sent verbatim.
//
// Mutants: the writer back to `now.toIso8601String()` (the first two tests
// redden in every zone); a push-time rewrite of created_at (the legacy and
// offset tests redden; the second pass of the legacy test would also push).
//
// A plain test(), not testWidgets (real file I/O hangs in a testWidgets body).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import 'sync_domain_skip_harness.dart';

const _idLegacy = 'bbbbbbbb-1111-2222-3333-444444444444';
const _idOffset = 'cccccccc-1111-2222-3333-444444444444';

void main() {
  late SyncHarness h;
  setUp(() async {
    h = SyncHarness();
    await h.setUp();
    h.server.clear();
  });
  tearDown(() async => h.tearDown());

  List<Map<String, dynamic>> foodWrites() => [
        for (final r in h.server.writesTo('user_custom_foods')) ...r.rows,
      ];

  test('a custom food the writer stamped is pushed with a UTC created_at',
      () async {
    final before = DateTime.now().toUtc();
    final r = await NutritionWriteService.instance.upsertCustomFood(
      name: 'Probe Dal',
      caloriesPer100g: 120,
      proteinPer100g: 5,
      carbsPer100g: 20,
      fatPer100g: 3,
      servingG: 150,
    );
    expect(r.success, isTrue);
    await SyncService.instance.pushCustomItemsForSyncDomain();
    final sent = foodWrites().last['created_at'] as String;
    expect(sent.endsWith('Z'), isTrue, reason: 'no offset = read as UTC by the cloud');
    final at = DateTime.parse(sent);
    expect(at.isUtc, isTrue);
    expect(at.difference(before).inSeconds.abs(), lessThan(30));
  });

  test('a saved meal the writer stamped is pushed with a UTC created_at',
      () async {
    final r = await NutritionWriteService.instance.saveMealPreset(
      name: 'Probe Bowl',
      items: const [
        {'name': 'rice', 'quantity_g': 100, 'calories': 130}
      ],
      totalCalories: 130,
      totalProtein: 3,
      totalCarbs: 28,
      totalFat: 0,
    );
    expect(r.success, isTrue);
    h.server.clear();
    await SyncService.instance.pushSavedMealsForSyncDomain();
    final rows = h.server.writesTo('user_saved_meals');
    expect(rows, isNotEmpty);
    final sent = rows.last.rows.single['created_at'] as String;
    expect(sent.endsWith('Z'), isTrue);
    expect(DateTime.parse(sent).isUtc, isTrue);
  });

  test('a LEGACY no-offset created_at is sent VERBATIM and is pushed once '
      '(no heal, fingerprint unchanged)', () async {
    const legacy = '2026-12-07T16:50:14.938217';
    await HiveService.instance.customBox.put('custom_food_1', {
      'id': _idLegacy,
      'name': 'Legacy Food',
      'calories_per_100g': 100,
      'standard_serving_g': 100,
      'submitted_to_db': false,
      'created_at': legacy,
    });
    await SyncService.instance.pushCustomItemsForSyncDomain();
    expect(foodWrites().single['created_at'], legacy);
    h.server.clear();
    await SyncService.instance.pushCustomItemsForSyncDomain();
    expect(foodWrites(), isEmpty,
        reason: 'unchanged content = unchanged fingerprint = nothing re-sent');
    final stored = HiveService.instance.customBox.get('custom_food_1') as Map;
    expect(stored['created_at'], legacy, reason: 'the local row is never rewritten');
  });

  test('a created_at that already carries an offset is sent verbatim', () async {
    const withOffset = '2026-11-02T08:00:00+00:00';
    await HiveService.instance.customBox.put('custom_food_2', {
      'id': _idOffset,
      'name': 'Cloud Food',
      'calories_per_100g': 100,
      'standard_serving_g': 100,
      'created_at': withOffset,
    });
    await SyncService.instance.pushCustomItemsForSyncDomain();
    expect(foodWrites().single['created_at'], withOffset);
  });

  // OI-741: the database refuses half an emoji and U+0000, and with them the row.
  test('a broken character in a name does not reach the cloud', () async {
    final half = String.fromCharCode(0xD83E);
    final nul = String.fromCharCode(0);
    await HiveService.instance.customBox.put('custom_food_3', {
      'id': _idOffset,
      'name': 'Ragi Dosa$half',
      'calories_per_100g': 100,
      'standard_serving_desc': '1 pie${nul}ce',
      'standard_serving_g': 100,
    });
    await SyncService.instance.pushCustomItemsForSyncDomain();
    final food = foodWrites().single;
    expect((food['name'], food['standard_serving_desc']),
        ('Ragi Dosa', '1 piece'));

    final saved = await NutritionWriteService.instance.saveMealPreset(
      name: 'My Bowl$half',
      items: [
        {'name': 'rice$nul', 'quantity_g': 100, 'calories': 130}
      ],
      totalCalories: 130,
      totalProtein: 3,
      totalCarbs: 28,
      totalFat: 0,
    );
    expect(saved.success, isTrue);
    await SyncService.instance.pushSavedMealsForSyncDomain();
    final meal = h.server.writesTo('user_saved_meals').last.rows.single;
    expect(meal['name'], 'My Bowl');
    expect(((meal['items'] as List).single as Map)['name'], 'rice');
    expect(NutritionWriteService.savedMealKey('My Bowl$half'),
        NutritionWriteService.savedMealKey('My Bowl'),
        reason: 'a reload finds the meal under the key it has here');

    // Nothing is left of this name: a meal without one would be stored.
    final none = await NutritionWriteService.instance.saveMealPreset(
      name: ' $nul$half ',
      items: const [],
      totalCalories: 0,
      totalProtein: 0,
      totalCarbs: 0,
      totalFat: 0,
    );
    expect(none.success, isFalse);
  });
}
