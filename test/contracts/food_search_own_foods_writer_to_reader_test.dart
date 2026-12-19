// test/contracts/food_search_own_foods_writer_to_reader_test.dart
//
// OI-557 + OI-212 (diagnose a59977, docs/plans/foodsearch-own-foods.md): the food
// search reads the SIGNED-IN user's own foods (customBox) next to the bundled
// library (foodBox), and a foodBox row that belongs to an ACCOUNT is never read.
//
// Two bugs, one rule. (1) `addCustomFood` also wrote the user's food into the
// device-wide foodBox, which every account on the device reads and sign-out never
// clears: the next account found it. (2) A food restored from the cloud lives only
// in the per-user customBox, which the search never read: it was not searchable.
//
// Real Hive through `setUpHiveForTests` (no mocks of the repository); the real
// `CustomFoodNotifier.addCustomFood` for the writer.
//
// Mutants (each reddens a test below; the diagnose records the run): M1 search
// ignores own foods; M2 getAll keeps account-owned rows; M3 only search filters;
// M4 addCustomFood writes foodBox again; M5 own after shared; M7 limit before the
// merge; M8 getById without the own fallback; M12 own rows untagged; M13 / M14 the
// predicate drops a term; M15 the predicate also hides own rows; M16 own reads
// through rawBox with no try; M16b no per-row guard; M17 oldest created_at wins;
// M21 the stored map tagged in place.
//
// A plain test(), not testWidgets: real file I/O inside testWidgets hangs
// (CLAUDE.md section 4.9).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';

/// A second account on the same device.
const _userB = '7a1b2c3d-1111-2222-3333-444444444444';

/// The WHOLE cloud row, as `_restoreCustomFoods` writes it
/// (`sync_community.dart`: `customBox.put('custom_food_$id', item)`): it carries
/// `user_id` and `approved`, and NO `type`, NO `is_custom`.
Map<String, dynamic> _cloudRow(String id, String name,
        {num cal = 150, String created = '2026-11-02T08:00:00+00:00'}) =>
    {
      'id': id,
      'user_id': kTestUserId,
      'name': name,
      'calories_per_100g': cal,
      'protein_per_100g': 6,
      'carbs_per_100g': 18,
      'fat_per_100g': 5,
      'fiber_per_100g': 0,
      'standard_serving_desc': '1 bowl',
      'standard_serving_g': 200,
      'calories_std': (cal * 2).round(),
      'approved': false,
      'submitted_to_db': false,
      'created_at': created,
    };

/// A bundled library row (the asset has `source`, `category`, `is_indian`; no
/// `user_id`, no `is_custom`).
Map<String, dynamic> _bundled(String id, String name) => {
      'id': id,
      'name': name,
      'source': 'icanbefitter_seed',
      'category': 'zz_probe',
      'is_indian': true,
      'calories_per_100g': 100,
      'protein_per_100g': 5,
      'carbs_per_100g': 10,
      'fat_per_100g': 2,
      'standard_serving_desc': '1 serving',
      'standard_serving_g': 100,
    };

/// What the OLD `addCustomFood` put into foodBox: `is_custom: true`, `type`, NO
/// `user_id`.
Map<String, dynamic> _legacyCopy(String id, String name) => {
      'id': id,
      'name': name,
      'is_custom': true,
      'type': 'food',
      'approved': false,
      'category': 'zz_copy_only',
      'is_indian': true,
      'calories_per_100g': 100,
      'standard_serving_g': 100,
    };

/// What the community pull puts into foodBox: the cloud row (`user_id`, NO
/// `is_custom`) with `source: 'community'`.
Map<String, dynamic> _pulledRow(String id, String name, {num cal = 100}) => {
      ..._cloudRow(id, name, cal: cal),
      'source': 'community',
      'approved': true,
      'category': 'zz_copy_only',
      'is_indian': true,
    };

List<String> _ids(Iterable<Map<String, dynamic>> rows) =>
    [for (final r in rows) r['id'].toString()];

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  final repo = FoodRepository.instance;

  test('a cloud-restored own food is found FIRST, tagged, and the stored row '
      'is not touched (M1, M12, M15, M21)', () async {
    final hive = HiveService.instance;
    await hive.customBox.put('custom_food_u-1', _cloudRow('u-1', 'Amma Upma'));
    await hive.foodBox.put('F9001', _bundled('F9001', 'Upma Instant'));
    final before = Map<dynamic, dynamic>.of(
        hive.customBox.get('custom_food_u-1') as Map);

    final hits = repo.search('upma');

    expect(_ids(hits), ['u-1', 'F9001'],
        reason: 'the own food first, then the library');
    expect(hits.first['is_custom'], isTrue, reason: 'tagged so the list marks it');
    expect(hits.last.containsKey('is_custom'), isFalse);
    expect(Map<dynamic, dynamic>.of(hive.customBox.get('custom_food_u-1') as Map),
        before,
        reason: 'a COPY is tagged, never the stored row');
  });

  test('two accounts on one device: B never finds A\'s food, whatever the old '
      'writer left in the shared box (M2, M3)', () async {
    final hive = HiveService.instance;
    await hive.customBox.put('custom_food_a1', _cloudRow('a1', 'Zesty Salad'));
    // What the old addCustomFood wrote next to it, in the box every account reads.
    await hive.foodBox.put('a1', _legacyCopy('a1', 'Zesty Salad'));
    expect(_ids(repo.search('zesty')), ['a1'],
        reason: 'as A: the own row, listed once (the shared copy is ignored)');

    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(_userB);
    expect(repo.search('zesty'), isEmpty,
        reason: 'as B: A\'s own row is in A\'s box, A\'s shared copy is ignored');
    expect(repo.getById('a1'), isNull);
    expect(repo.getAll().where((f) => f['id'] == 'a1'), isEmpty);

    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(kTestUserId);
    expect(_ids(repo.search('zesty')), ['a1'], reason: 'A signs back in: found');
    expect(repo.getById('a1')!['name'], 'Zesty Salad');
  });

  test('an account-owned foodBox row (the old copy, a pulled row) is returned '
      'by NO reader; a bundled row is (M2, M3, M13, M14)', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('F9001', _bundled('F9001', 'Probe Dal'));
    await hive.foodBox.put('L1', _legacyCopy('L1', 'Probe Dal Legacy'));
    await hive.foodBox.put('P1', {
      ..._pulledRow('P1', 'Probe Dal Pulled'),
      // each half of the predicate has its own killer: the legacy copy has NO
      // user_id, the pulled row has NO is_custom
    });
    expect(_legacyCopy('L1', 'x').containsKey('user_id'), isFalse);
    expect(_pulledRow('P1', 'x').containsKey('is_custom'), isFalse);

    expect(_ids(repo.search('probe dal')), ['F9001']);
    expect(_ids(repo.getAll()), ['F9001']);
    expect(_ids(repo.getByCategory('zz_probe')), ['F9001']);
    expect(repo.getByCategory('zz_copy_only'), isEmpty);
    expect(repo.getCategories(), ['zz_probe'],
        reason: 'the copies\' category is not offered');
    expect(_ids(repo.getIndianFoods()), ['F9001']);
    expect(repo.getById('L1'), isNull);
    expect(repo.getById('P1'), isNull);
    expect(repo.getById('F9001'), isNotNull);
  });

  test('the real pulled shape: a shared-box row with user_id AND the same id as '
      'an own row with other macros: ONE hit, the own one (M8, M15)', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('c2', _pulledRow('c2', 'Shared Id Dish', cal: 100));
    await hive.customBox
        .put('custom_food_c2', _cloudRow('c2', 'Shared Id Dish', cal: 222));

    final hits = repo.search('shared id dish');
    expect(hits, hasLength(1));
    expect(hits.single['calories_per_100g'], 222);
    expect(hits.single['is_custom'], isTrue);
    expect(repo.getById('c2')!['calories_per_100g'], 222);
  });

  test('two own rows with one id (a re-save): the NEWEST created_at wins, even '
      'under the lower key (M17)', () async {
    final hive = HiveService.instance;
    // box.keys iterates sorted: the NEWER row sits under the lexicographically
    // LOWER key, so "last key wins" would pick the stale one.
    await hive.customBox.put('custom_food_1',
        _cloudRow('dup-1', 'Re Saved Dish', cal: 300, created: '2026-12-02T10:00:00'));
    await hive.customBox.put('custom_food_2',
        _cloudRow('dup-1', 'Re Saved Dish', cal: 100, created: '2026-12-01T10:00:00'));

    final hits = repo.search('re saved');
    expect(hits, hasLength(1));
    expect(hits.single['calories_per_100g'], 300);
    expect(repo.getCustomFoods(), hasLength(1));
  });

  test('limit caps own + shared in total and the own foods come first, also '
      'when a library food has the same name (M5, M7)', () async {
    final hive = HiveService.instance;
    await hive.customBox.put('custom_food_o1',
        _cloudRow('o1', 'Dal Makhani', created: '2026-12-02T09:00:00'));
    await hive.customBox.put('custom_food_o2',
        _cloudRow('o2', 'Dal Tadka', created: '2026-12-01T09:00:00'));
    await hive.foodBox.put('F9002', _bundled('F9002', 'Dal Makhani'));
    await hive.foodBox.put('F9003', _bundled('F9003', 'Dal Fry'));
    await hive.foodBox.put('F9004', _bundled('F9004', 'Dal Palak'));

    final capped = repo.search('dal', limit: 3);
    expect(capped, hasLength(3));
    expect(_ids(capped).take(2), ['o1', 'o2'],
        reason: 'own foods first, newest first');
    expect(capped[2]['id'], 'F9002');

    final all = repo.search('dal');
    expect(_ids(all), ['o1', 'o2', 'F9002', 'F9003', 'F9004'],
        reason: 'the same-named library food is a second row, after the own one');
    expect(repo.search('dal', limit: 1).single['id'], 'o1');
  });

  test('getById answers an own food (a restored device) and not another '
      'account\'s (M8)', () async {
    final hive = HiveService.instance;
    await hive.customBox.put('custom_food_u-9', _cloudRow('u-9', 'Restored Poha'));
    expect(repo.getById('u-9')!['name'], 'Restored Poha');
    expect(repo.getById('nope'), isNull);

    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(_userB);
    expect(repo.getById('u-9'), isNull);
  });

  group('TOTAL: a bundled lookup never throws because of the user box (M16)', () {
    Future<void> seed() async {
      final hive = HiveService.instance;
      await hive.customBox.put('custom_food_u-1', _cloudRow('u-1', 'Amma Upma'));
      await hive.foodBox.put('F9001', _bundled('F9001', 'Upma Instant'));
    }

    void expectSharedAnswersOnly() {
      expect(_ids(repo.search('upma')), ['F9001']);
      expect(repo.getById('F9001'), isNotNull);
      expect(repo.getById('u-1'), isNull);
      expect(repo.getCustomFoods(), isEmpty);
    }

    test('g1: auth and Hive owner disagree (the empty-stub box)', () async {
      await seed();
      debugAuthUidResolverForTests = () => '99999999-aaaa-bbbb-cccc-dddddddddddd';
      expectSharedAnswersOnly();
    });

    test('g2: signed out with no owner (the StateError branch)', () async {
      await seed();
      await HiveUserSession.closeAll();
      debugAuthUidResolverForTests = () => null;
      expectSharedAnswersOnly();
    });

    test('g3: the user box is closed (Hive.box throws)', () async {
      await seed();
      final name = HiveUserSession.namespacedBoxName('customBox', kTestUserId);
      await Hive.box(name).close();
      try {
        expectSharedAnswersOnly();
      } finally {
        await Hive.openBox(name);
      }
    });

    test('g4: one corrupt row hides no other food (M16b)', () async {
      final hive = HiveService.instance;
      await hive.customBox.put('custom_food_good', _cloudRow('g-1', 'Good Upma'));
      await hive.customBox.put('custom_food_bad1', {'id': 'b1', 'name': 5});
      await hive.customBox.put(
          'custom_food_bad2', <dynamic, dynamic>{1: 'x', 'name': 'Weird Upma'});
      await hive.customBox.put('custom_food_bad3', 'not a map');
      await hive.customBox.put(7, _cloudRow('k-7', 'Numeric Key Upma'));

      expect(_ids(repo.search('upma')), ['g-1']);
      expect(_ids(repo.getCustomFoods()), ['g-1']);
    });
  });

  test('the REAL addCustomFood writes the customBox and NOT the foodBox, and '
      'the new food is found by the search (M4)', () async {
    final hive = HiveService.instance;
    final foodBefore = hive.foodBox.keys.toSet();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(customFoodProvider.notifier).addCustomFood(
          name: 'Probe Chaat',
          caloriesPer100g: 120,
          proteinPer100g: 5,
          carbsPer100g: 20,
          fatPer100g: 3,
        );
    await pumpEventQueue();

    expect(hive.foodBox.keys.toSet(), foodBefore,
        reason: 'no copy of the user\'s food in the box every account reads');
    final own = hive.customBox.keys
        .whereType<String>()
        .where((k) => k.startsWith('custom_food_'))
        .toList();
    expect(own, hasLength(1));
    final hits = repo.search('probe chaat');
    expect(hits, hasLength(1));
    expect(hits.single['is_custom'], isTrue);
  });

  test('the own-food read takes the custom_food_ prefix ALONE: a custom '
      'EXERCISE row in the same box is never a food (B-pass P2-1)', () async {
    final hive = HiveService.instance;
    await hive.customBox.put('custom_food_f1', _cloudRow('f1', 'Probe Roti'));
    await hive.customBox.put('custom_exercise_e1',
        {..._cloudRow('e1', 'Probe Roti Row'), 'type': 'food'});
    await hive.customBox.put('other_key', _cloudRow('o9', 'Probe Roti Other'));

    expect(_ids(repo.getCustomFoods()), ['f1']);
    expect(_ids(repo.search('probe roti')), ['f1']);
    expect(repo.getById('e1'), isNull);
    expect(repo.getById('o9'), isNull);
  });

  test('isAccountOwnedRow shapes: only is_custom == true or a non-null user_id '
      'marks a row (B-pass P2-2, M13, M14)', () {
    bool owned(Map<String, dynamic> m) => FoodRepository.isAccountOwnedRow(m);
    expect(owned({'id': 'x'}), isFalse, reason: 'the bundled shape');
    expect(owned({'is_custom': true}), isTrue);
    expect(owned({'is_custom': false}), isFalse);
    expect(owned({'is_custom': 'true'}), isFalse, reason: 'a string is not the bool');
    expect(owned({'is_custom': null}), isFalse);
    expect(owned({'user_id': 'u'}), isTrue);
    expect(owned({'user_id': null}), isFalse, reason: 'a null user_id owns nothing');
    expect(owned({'user_id': ''}), isTrue, reason: 'any non-null user_id marks it');
    expect(owned({'source': 'community'}), isFalse,
        reason: 'a library row from a service-role feed stays shared');
    expect(FoodRepository.isOwnFoodResult({'is_custom': true}), isTrue);
    expect(FoodRepository.isOwnFoodResult({'is_custom': false}), isFalse);
    expect(FoodRepository.isOwnFoodResult({'user_id': 'u'}), isFalse);
  });

  test('a shared row with NEITHER key but source community stays visible to '
      'every reader (B-pass seat 2 #9: the mirror of the filter)', () async {
    final hive = HiveService.instance;
    await hive.foodBox.put('G1', {
      'id': 'G1',
      'name': 'Probe Global Khichdi',
      'source': 'community',
      'category': 'zz_global',
      'calories_per_100g': 90,
    });
    expect(_ids(repo.search('probe global')), ['G1']);
    expect(repo.getById('G1'), isNotNull);
    expect(_ids(repo.getAll()), ['G1']);
    expect(repo.getCategories(), ['zz_global']);
  });

  test('own-food read rules: an id-less row takes the key suffix, a blank or '
      'missing name is skipped, a tie keeps the later key, equal times sort by '
      'name (B-pass P3)', () async {
    final hive = HiveService.instance;
    await hive.customBox.put('custom_food_noid', {
      'name': 'Probe Zed Idless',
      'calories_per_100g': 50,
      'created_at': '2026-12-01T10:00:00',
    });
    await hive.customBox.put('custom_food_blank',
        {..._cloudRow('blank', '   '), 'created_at': '2026-12-01T10:00:00'});
    await hive.customBox.put('custom_food_noname', {
      'id': 'noname',
      'calories_per_100g': 10,
      'created_at': '2026-12-01T10:00:00',
    });
    await hive.customBox.put('custom_food_t1',
        _cloudRow('tie', 'Probe Tie', cal: 100, created: '2026-12-01T10:00:00'));
    await hive.customBox.put('custom_food_t2',
        _cloudRow('tie', 'Probe Tie', cal: 200, created: '2026-12-01T10:00:00'));

    final foods = repo.getCustomFoods();
    expect(_ids(foods), ['tie', 'noid'],
        reason: 'equal created_at: name ascending (Probe Tie before Probe Zed), '
            'which is the REVERSE of the key order; blank and missing names are '
            'not foods');
    expect(foods.first['calories_per_100g'], 200,
        reason: 'a tie on created_at keeps the later key');
    expect(repo.getById('noid')!['name'], 'Probe Zed Idless');
  });

  test('GUARD: the bundled asset has no row with is_custom or user_id (the '
      'filter is permanent and the delete would remove one)', () {
    final rows = (jsonDecode(
            File('assets/data/food_database.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    expect(rows, isNotEmpty);
    expect(rows.where(FoodRepository.isAccountOwnedRow), isEmpty);
  });
}
