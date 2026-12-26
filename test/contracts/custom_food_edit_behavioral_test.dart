// test/contracts/custom_food_edit_behavioral_test.dart
//
// Programme step 4a (OI-558 item 1, plan docs/plans/custom-food-manage.md): a
// custom food can be viewed and EDITED through ONE writer,
// `NutritionWriteService.upsertCustomFood` (create and edit), with the pure rules
// in `custom_food_rules.dart`.
//
// Real Hive through `setUpHiveForTests`; the real writer, the real repository
// reader. No Supabase client: `SupabaseService.instance.currentUser` is null so
// the owner is 'anon' (the ids below are computed with the same rule).
//
// Mutants (each reddens a test below; the diagnose records the run): create
// reuses a held id; edit id from the key suffix; no held-id check on a minted
// id; edit writes the FIRST key; other keys of the id not removed; std not
// recomputed; type stamp removed; duplicate-name check removed (create / edit);
// submitted reset removed / applied to an approved food; toggle ignored; per-id
// lock instead of one lock; the edit changes the id on a rename.
//
// A plain test(), not testWidgets: real file I/O inside testWidgets hangs
// (CLAUDE.md section 4.9).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import '../helpers/hive_test_setup.dart';

const _uuidA = 'aaaaaaaa-1111-2222-3333-444444444444';
const _uuidB = 'bbbbbbbb-1111-2222-3333-444444444444';

/// The WHOLE cloud row as `_restoreCustomFoods` writes it: no `type`, no
/// `is_custom`.
Map<String, dynamic> _cloudRow(String id, String name,
        {String created = '2026-11-02T08:00:00+00:00',
        bool submitted = false,
        bool approved = false,
        num cal = 150}) =>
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
      'times_logged': 3,
      'approved': approved,
      'submitted_to_db': submitted,
      'created_at': created,
    };

Map<String, dynamic>? _row(String key) {
  final v = HiveService.instance.customBox.get(key);
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

List<String> _foodKeys() => HiveService.instance.customBox.keys
    .whereType<String>()
    .where((k) => k.startsWith('custom_food_'))
    .toList();

Future<WriteResult> _create(String name,
        {double cal = 120, bool share = false}) =>
    NutritionWriteService.instance.upsertCustomFood(
      name: name,
      caloriesPer100g: cal,
      proteinPer100g: 5,
      carbsPer100g: 20,
      fatPer100g: 3,
      servingG: 100,
      submittedToDb: share,
    );

Future<WriteResult> _edit(String id, String name,
        {double cal = 120,
        double protein = 5,
        double carbs = 20,
        double fat = 3,
        String? desc,
        double? servingG = 100,
        bool share = false}) =>
    NutritionWriteService.instance.upsertCustomFood(
      id: id,
      name: name,
      caloriesPer100g: cal,
      proteinPer100g: protein,
      carbsPer100g: carbs,
      fatPer100g: fat,
      servingDesc: desc,
      servingG: servingG,
      submittedToDb: share,
    );

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  final repo = FoodRepository.instance;
  String idOf(String name) =>
      repo.getCustomFoods().firstWhere((f) => f['name'] == name)['id'] as String;

  group('create', () {
    test('goes through the writer: a v5 id, a custom_food_<ms> key, the row the '
        'sheet always wrote', () async {
      final r = await _create('Probe Chaat', cal: 120);
      expect(r.success, isTrue);
      final keys = _foodKeys();
      expect(keys, hasLength(1));
      expect(keys.single, startsWith('custom_food_'));
      final row = _row(keys.single)!;
      expect(row['id'], customFoodV5Id('anon', 'Probe Chaat'));
      expect(row['type'], 'food');
      expect(row['is_custom'], isTrue);
      expect(row['approved'], isFalse);
      expect(row['submitted_to_db'], isFalse);
      expect(row['calories_std'], 120);
      expect(row['times_logged'], 0);
    });

    test('a name another food holds is refused, also by case and spaces (M: '
        'duplicate-name check removed)', () async {
      expect((await _create('Dal Fry')).success, isTrue);
      for (final n in ['Dal Fry', 'dal fry', '  DAL FRY  ']) {
        final r = await _create(n);
        expect(r.success, isFalse, reason: n);
        expect(r.code, 'duplicate_name', reason: n);
      }
      expect(_foodKeys(), hasLength(1), reason: 'nothing was written');
    });

    test('rename away, then create the OLD name: a different id, both foods '
        'survive (M: create reuses a held id)', () async {
      await _create('Dal');
      final dalId = idOf('Dal');
      expect(dalId, customFoodV5Id('anon', 'Dal'));
      expect((await _edit(dalId, 'Dal Fry')).success, isTrue);
      expect(idOf('Dal Fry'), dalId, reason: 'a rename keeps the id');

      expect((await _create('Dal')).success, isTrue);
      final foods = repo.getCustomFoods();
      expect(foods.map((f) => f['name']).toSet(), {'Dal', 'Dal Fry'},
          reason: 'neither food hides the other in the repository');
      final ids = foods.map((f) => f['id']).toSet();
      expect(ids, hasLength(2));
      expect(idOf('Dal'), isNot(dalId));
      expect(isUuidShape(idOf('Dal')), isTrue);
      expect(repo.search('dal').length, 2);
    });
  });

  group('edit', () {
    test('takes the STORED id and keeps it on a rename; keeps created_at, '
        'times_logged, approved; recomputes std; stamps type (M: id from the '
        'key suffix, id changes on rename, std, type)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_uuidA', _cloudRow(_uuidA, 'Amma Upma'));
      expect(idOf('Amma Upma'), _uuidA);

      final r = await _edit(_uuidA, 'Amma Rava Upma', cal: 200, servingG: 150);
      expect(r.success, isTrue);

      expect(_foodKeys(), ['custom_food_$_uuidA']);
      final row = _row('custom_food_$_uuidA')!;
      expect(row['id'], _uuidA);
      expect(row['name'], 'Amma Rava Upma');
      expect(row['calories_per_100g'], 200);
      expect(row['calories_std'], 300, reason: '200 kcal per 100 g x 150 g');
      expect(row['standard_serving_g'], 150);
      expect(row['type'], 'food', reason: 'a restored row had none');
      expect(row['created_at'], '2026-11-02T08:00:00+00:00');
      expect(row['times_logged'], 3);
      expect(row['approved'], isFalse);
      expect(row['updated_at'], isNotNull);
    });

    test('a row with no id at all: the id is MINTED (v5), never the key suffix '
        '(M: id from the key suffix)', () async {
      await HiveService.instance.customBox.put('custom_food_1700000000000', {
        'name': 'Old Khichdi',
        'calories_per_100g': 110,
        'protein_per_100g': 4,
        'carbs_per_100g': 20,
        'fat_per_100g': 2,
        'standard_serving_g': 100,
        'created_at': '2025-01-01T00:00:00.000',
      });
      // The repository shows the key suffix as the id of an id-less row.
      expect(repo.getCustomFoods().single['id'], '1700000000000');

      final r = await _edit('1700000000000', 'Old Khichdi', cal: 115);
      expect(r.success, isTrue);
      final row = _row('custom_food_1700000000000')!;
      expect(row['id'], customFoodV5Id('anon', 'Old Khichdi'));
      expect(isUuidShape(row['id']), isTrue,
          reason: 'a millisecond string would fail every push (22P02)');
      expect(row['calories_per_100g'], 115);
    });

    test('a minted id that another food already holds becomes a v4 (M: no '
        'held-id check on a mint)', () async {
      final held = customFoodV5Id('anon', 'Moong Dal');
      // Another food holds the v5 of "Moong Dal" under a different name.
      await HiveService.instance.customBox.put(
          'custom_food_$held', _cloudRow(held, 'Renamed Elsewhere'));
      await HiveService.instance.customBox.put('custom_food_1700000000001', {
        'name': 'Moong Dal',
        'calories_per_100g': 100,
        'protein_per_100g': 7,
        'carbs_per_100g': 12,
        'fat_per_100g': 1,
        'created_at': '2025-01-02T00:00:00.000',
      });
      final r = await _edit('1700000000001', 'Moong Dal');
      expect(r.success, isTrue);
      final row = _row('custom_food_1700000000001')!;
      expect(isUuidShape(row['id']), isTrue);
      expect(row['id'], isNot(held));
    });

    test('several keys of one id (old re-saves): the edit is written to the '
        'SORTED-LAST key, carries the winner\'s created_at, the others are '
        'removed (M: first key, keys not removed)', () async {
      // The NEWEST created_at sits under the LOWER key.
      await HiveService.instance.customBox.put('custom_food_100',
          _cloudRow(_uuidA, 'Poha', created: '2026-03-01T00:00:00+00:00'));
      await HiveService.instance.customBox.put('custom_food_200',
          _cloudRow(_uuidA, 'Poha', created: '2026-01-01T00:00:00+00:00', cal: 90));
      expect(repo.getCustomFoods().single['calories_per_100g'], 150,
          reason: 'before: the newest created_at wins, under the lower key');

      expect((await _edit(_uuidA, 'Poha', cal: 175)).success, isTrue);

      expect(_foodKeys(), ['custom_food_200'],
          reason: 'one key of the id remains: the sorted-last');
      final row = _row('custom_food_200')!;
      expect(row['created_at'], '2026-03-01T00:00:00+00:00');
      expect(row['calories_per_100g'], 175);
      expect(repo.getCustomFoods().single['calories_per_100g'], 175);
    });

    test('a food that is not there is refused, nothing written', () async {
      final r = await _edit(_uuidB, 'Ghost');
      expect(r.success, isFalse);
      expect(r.errorMessage, 'not_found');
      expect(_foodKeys(), isEmpty);
    });

    test('renaming into another food\'s name is refused; the same name in '
        'another case is allowed (M: duplicate check on edit)', () async {
      await _create('Dal');
      await _create('Rice');
      final riceId = idOf('Rice');
      final refused = await _edit(riceId, ' dal ');
      expect(refused.success, isFalse);
      expect(refused.code, 'duplicate_name');
      expect(repo.getCustomFoods().map((f) => f['name']).toSet(),
          {'Dal', 'Rice'});

      expect((await _edit(riceId, 'RICE')).success, isTrue,
          reason: 'its own name in another case is the same food');
      expect(idOf('RICE'), riceId);
    });

    test('a logged meal is a COPY: an edit changes no nlog row (byte-equal)',
        () async {
      final nlog = {
        'date': '2026-12-03',
        'meal_type': 'lunch',
        'items': [
          {'name': 'Probe Roti', 'quantity_g': 100, 'calories': 120}
        ],
      };
      await HiveService.instance.nutritionBox.put('nlog_2026-12-03_lunch_ab12cd34', nlog);
      await _create('Probe Roti');
      final before = Map<dynamic, dynamic>.of(HiveService.instance.nutritionBox
          .get('nlog_2026-12-03_lunch_ab12cd34') as Map);
      await _edit(idOf('Probe Roti'), 'Probe Roti Big', cal: 300);
      expect(
          Map<dynamic, dynamic>.of(HiveService.instance.nutritionBox
              .get('nlog_2026-12-03_lunch_ab12cd34') as Map),
          before);
    });
  });

  group('share rule', () {
    Future<Map<String, dynamic>> editShared(
        {required bool approved, required bool change, bool share = false}) async {
      await HiveService.instance.customBox.put('custom_food_$_uuidA',
          _cloudRow(_uuidA, 'Shared Dal', submitted: true, approved: approved));
      // The fixture row's own numbers, so `change: false` is a true no-op edit.
      final r = await _edit(_uuidA, 'Shared Dal',
          cal: change ? 999 : 150,
          protein: 6,
          carbs: 18,
          fat: 5,
          desc: '1 bowl',
          servingG: 200,
          share: share);
      expect(r.success, isTrue);
      return _row('custom_food_$_uuidA')!;
    }

    test('a content edit of a submitted, not approved food withdraws it (M: '
        'reset removed)', () async {
      final row = await editShared(approved: false, change: true);
      expect(row['submitted_to_db'], isFalse);
    });

    test('an edit that changes nothing keeps it submitted', () async {
      final row = await editShared(approved: false, change: false);
      expect(row['submitted_to_db'], isTrue);
    });

    test('an approved food keeps submitted_to_db and approved (M: reset '
        'applied to approved); reachable only with the step 4c lock switch '
        'engaged, the live lock refuses the edit', () async {
      await HiveService.instance.configBox.put('disable_custom_food_lock', true);
      final row = await editShared(approved: true, change: true);
      expect(row['submitted_to_db'], isTrue);
      expect(row['approved'], isTrue);
    });

    test('an unsubmitted food takes the toggle; the toggle is ignored once '
        'submitted (M: toggle ignored)', () async {
      await HiveService.instance.customBox
          .put('custom_food_$_uuidA', _cloudRow(_uuidA, 'Plain Dal'));
      await _edit(_uuidA, 'Plain Dal',
          cal: 150, protein: 6, carbs: 18, fat: 5, desc: '1 bowl', servingG: 200, share: true);
      expect(_row('custom_food_$_uuidA')!['submitted_to_db'], isTrue);
    });

    test('the rule itself, every cell', () {
      bool f(bool was, bool app, bool ch, bool req) => submittedAfterEdit(
          wasSubmitted: was,
          approved: app,
          contentChanged: ch,
          requestedShare: req);
      expect(f(false, false, true, true), isTrue);
      expect(f(false, false, true, false), isFalse);
      expect(f(true, false, true, true), isFalse);
      expect(f(true, false, false, false), isTrue);
      expect(f(true, true, true, false), isTrue);
    });
  });

  group('one lock', () {
    test('a create of "X" racing a rename into "X": exactly one succeeds (M: '
        'per-id lock)', () async {
      await _create('Alpha');
      final alphaId = idOf('Alpha');
      final results = await Future.wait([
        _create('Beta'),
        _edit(alphaId, 'Beta'),
      ]);
      expect(results.where((r) => r.success), hasLength(1),
          reason: 'both would pass the duplicate check on a stale read');
      final names = repo.getCustomFoods().map((f) => f['name']).toList();
      expect(names.where((n) => n == 'Beta'), hasLength(1));
    });
  });

  group('one lock, mid-edit window', () {
    test('a create of the OLD name started while a rename is between its two '
        'steps waits for it and then succeeds (M: no lock)', () async {
      // One food under two keys (old re-saves): the rename puts the new row on
      // the sorted-last key, THEN deletes the other key. Without the lock a
      // create of the old name reads the box between the two and is refused
      // (the leftover key still says "Poha").
      await HiveService.instance.customBox.put('custom_food_100',
          _cloudRow(_uuidA, 'Poha', created: '2026-03-01T00:00:00+00:00'));
      await HiveService.instance.customBox.put('custom_food_200',
          _cloudRow(_uuidA, 'Poha', created: '2026-01-01T00:00:00+00:00'));
      final results = await Future.wait([
        _edit(_uuidA, 'Upma'),
        _create('Poha'),
      ]);
      expect(results.map((r) => r.success), [true, true],
          reason: 'the rename frees the old name once it is done');
      final names = repo.getCustomFoods().map((f) => f['name']).toList()..sort();
      expect(names, ['Poha', 'Upma']);
      final ids = repo.getCustomFoods().map((f) => f['id']).toSet();
      expect(ids, hasLength(2));
    });
  });

  group('B-pass folds (guards and their mirrors)', () {
    test('a custom EXERCISE row of the same name is not a food: create and '
        'rename into its name both succeed (M: key prefix widened to custom_)',
        () async {
      await HiveService.instance.customBox.put('custom_exercise_1',
          {'id': 'e1', 'name': 'Plank', 'type': 'exercise'});
      expect((await _create('Plank')).success, isTrue);
      await _create('Dal');
      expect((await _edit(idOf('Dal'), 'plank ')).code, 'duplicate_name',
          reason: 'the new FOOD Plank now holds the name');
      expect((await _edit(idOf('Dal'), 'Plank Dal')).success, isTrue);
      expect(HiveService.instance.customBox.get('custom_exercise_1'), isNotNull);
    });

    test('two keys of one id with an EQUAL created_at: the later key is the '
        'base (the repository\'s tie rule) (M: > instead of >=)', () async {
      await HiveService.instance.customBox.put('custom_food_100',
          {..._cloudRow(_uuidA, 'Poha'), 'times_logged': 7});
      await HiveService.instance.customBox.put('custom_food_200',
          {..._cloudRow(_uuidA, 'Poha'), 'times_logged': 9});
      expect(repo.getCustomFoods().single['times_logged'], 9,
          reason: 'before: the repository shows the later key');
      expect((await _edit(_uuidA, 'Poha', cal: 160)).success, isTrue);
      expect(_row('custom_food_200')!['times_logged'], 9);
      expect(_foodKeys(), ['custom_food_200']);
    });

    test('a NAMELESS key of the id with the newest created_at is not the base '
        '(the repository drops it first)', () async {
      await HiveService.instance.customBox.put('custom_food_100', {
        ..._cloudRow(_uuidA, '', created: '2026-12-01T00:00:00+00:00'),
        'times_logged': 99,
      });
      await HiveService.instance.customBox.put('custom_food_200', {
        ..._cloudRow(_uuidA, 'Poha', created: '2026-01-01T00:00:00+00:00'),
        'times_logged': 3,
      });
      expect((await _edit(_uuidA, 'Poha')).success, isTrue);
      final row = _row('custom_food_200')!;
      expect(row['times_logged'], 3);
      expect(row['created_at'], '2026-01-01T00:00:00+00:00');
    });

    test('a stored id that is NOT a uuid is minted, never kept (a ms string '
        'fails the uuid column on every push) (M: any non-empty id kept)',
        () async {
      await HiveService.instance.customBox.put('custom_food_1700000000001', {
        'id': '1700000000001',
        'name': 'Old Roti',
        'calories_per_100g': 250,
        'protein_per_100g': 8,
        'carbs_per_100g': 50,
        'fat_per_100g': 2,
        'created_at': '2026-11-01T00:00:00+00:00',
      });
      expect((await _edit('1700000000001', 'Old Roti', cal: 260)).success,
          isTrue);
      expect(isUuidShape(_row('custom_food_1700000000001')!['id']), isTrue);
    });

    test('a row with no created_at (or an empty one) gets a valid ISO time '
        '(M: an empty string stored)', () async {
      final row = _cloudRow(_uuidA, 'Poha')..remove('created_at');
      await HiveService.instance.customBox.put('custom_food_100', row);
      expect((await _edit(_uuidA, 'Poha')).success, isTrue);
      expect(DateTime.tryParse('${_row('custom_food_100')!['created_at']}'),
          isNotNull);
      await HiveService.instance.customBox
          .put('custom_food_100', {...row, 'created_at': ''});
      expect((await _edit(_uuidA, 'Poha')).success, isTrue);
      expect(DateTime.tryParse('${_row('custom_food_100')!['created_at']}'),
          isNotNull);
    });

    test('the serving values round to the nearest whole number, as the old '
        'create did (M: floor); an empty name is refused (M: check removed)',
        () async {
      await HiveService.instance.customBox
          .put('custom_food_100', _cloudRow(_uuidA, 'Poha'));
      expect((await _edit(_uuidA, 'Poha', cal: 101, servingG: 55)).success,
          isTrue);
      expect(_row('custom_food_100')!['calories_std'], 56,
          reason: '101 x 0.55 = 55.55');
      final blank = await _create('   ');
      expect(blank.success, isFalse);
      expect(blank.code, 'name_required');
      expect(_foodKeys(), ['custom_food_100']);
    });

    test('saving a submitted, not-approved food with NO serving columns '
        'untouched does not withdraw it from review (the sheet shows the '
        'defaults) (M: null compared as a change)', () async {
      final row = _cloudRow(_uuidA, 'Poha', submitted: true)
        ..remove('standard_serving_desc')
        ..remove('standard_serving_g');
      await HiveService.instance.customBox.put('custom_food_100', row);
      expect(
          (await _edit(_uuidA, 'Poha',
                  cal: 150, protein: 6, carbs: 18, fat: 5, servingG: 100))
              .success,
          isTrue);
      expect(_row('custom_food_100')!['submitted_to_db'], isTrue);
      // A real change still withdraws it.
      expect((await _edit(_uuidA, 'Poha',
                  cal: 151, protein: 6, carbs: 18, fat: 5, servingG: 100))
              .success,
          isTrue);
      expect(_row('custom_food_100')!['submitted_to_db'], isFalse);
    });

    test('the placeholder serving descriptions and a null weight equal the '
        'defaults; a real description or weight is a change', () {
      final base = {
        ..._cloudRow(_uuidA, 'Dal'),
        'standard_serving_g': null,
        'standard_serving_desc': null,
      };
      final next = {
        ...base,
        'standard_serving_g': 100,
        'standard_serving_desc': '1 serving',
      };
      expect(customFoodContentChanged(base, next), isFalse);
      expect(
          customFoodContentChanged(
              {...base, 'standard_serving_desc': '100g'}, next),
          isFalse);
      expect(
          customFoodContentChanged(
              base, {...next, 'standard_serving_desc': '1 bowl'}),
          isTrue);
      expect(customFoodContentChanged(base, {...next, 'standard_serving_g': 150}),
          isTrue);
    });

    test('the key prefix and the id namespace are the pinned literals, and '
        'the new call sites use the constant (presence only)', () {
      expect(kCustomFoodKeyPrefix, 'custom_food_');
      expect(kCustomFoodNamespace, '5a1f0b0c-9dad-11d1-80b4-00c04fd430c8');
      final snap = File('lib/features/ai_coach/services/ai_snapshot_builder.dart')
          .readAsStringSync();
      expect(snap, contains('key.startsWith(kCustomFoodKeyPrefix)'));
      final sync = File('lib/core/services/sync/sync_community.dart')
          .readAsStringSync();
      expect(RegExp(r'key is String &&\s*key\.startsWith\(kCustomFoodKeyPrefix\)')
          .hasMatch(sync), isTrue,
          reason: 'the backfill classifies a food by its key prefix too');
    });

    test('a stale key that cannot be removed does not turn a stored edit into '
        'a failure (source pin: Hive cannot be made to throw on delete here; '
        'presence only)', () {
      final src = File('lib/core/services/nutrition_write_service.dart')
          .readAsStringSync();
      expect(
          RegExp(r'try \{\s*await box\.delete\(k\);\s*\} catch \(e, st\) \{')
              .hasMatch(src),
          isTrue);
      expect(src, contains("reason: 'nutrition_write_service_custom_food_stale_key'"));
      // The sync fires only for a stored write (a refusal starts no pass).
      expect(
          RegExp(r'if \(result\.success\) \{[^}]*syncCustomItemsNow\(\)[^}]*pushSnapshot\(\)')
              .hasMatch(src),
          isTrue);
    });
  });

  group('the pure rules', () {
    test('mintCustomFoodId: v5 unless held under another name; same name is '
        'not a collision', () {
      final v5 = customFoodV5Id('u', 'Dal');
      expect(mintCustomFoodId(userId: 'u', name: 'Dal', rows: const []), v5);
      expect(
          mintCustomFoodId(
              userId: 'u', name: 'Dal', rows: [
            {'id': v5, 'name': 'Dal Fry'}
          ], randomId: () => 'rnd'),
          'rnd');
      expect(
          mintCustomFoodId(userId: 'u', name: 'Dal', rows: [
            {'id': v5, 'name': ' dal '}
          ], randomId: () => 'rnd'),
          v5);
    });

    test('customFoodContentChanged sees the name, each number, the serving',
        () {
      final base = _cloudRow(_uuidA, 'Dal');
      expect(customFoodContentChanged(base, {...base}), isFalse);
      expect(customFoodContentChanged(base, {...base, 'name': 'Dal 2'}), isTrue);
      expect(customFoodContentChanged(base, {...base, 'name': ' DAL '}), isFalse);
      for (final k in [
        'calories_per_100g',
        'protein_per_100g',
        'carbs_per_100g',
        'fat_per_100g',
        'fiber_per_100g',
        'standard_serving_g',
      ]) {
        expect(customFoodContentChanged(base, {...base, k: 999}), isTrue,
            reason: k);
      }
      expect(
          customFoodContentChanged(base, {...base, 'standard_serving_desc': 'x'}),
          isTrue);
    });
  });
}
