// test/contracts/food_weight_unit_asset_test.dart
//
// OI-517 (docs/plans/diet-grams-toggle.md sections 3, 5, 6): the audited set of
// LIQUID rows in assets/data/food_database.json carries `weight_unit: "ml"`
// (absent = grams), nothing else does, and no solid / yogurt row slipped in.
// The set was decided row by row from `scripts/report_serving_weights.dart`
// (soups F0740-F0746, rasam F0188-F0192 and a guava juice F1379 were added by
// the B-pass; F1303 ice cream is flagged only because its description IS
// "100 ml"; sambar and curries stay grams) (never inferred at render time: a name match returns Broccoli (steamed) and
// Tuna in Water). Changing the set is a deliberate edit of BOTH this list and
// the asset, plus a `_foodLibraryVersion` bump in seed_service.dart, plus (since
// migration 202) a migration that marks the new ids in the cloud column
// food_database.weight_unit (pinned by food_database_weight_unit_migration_pin_test.dart).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _liquidIds = <String>{
  'F0031',
  'F0032',
  'F0033',
  'F0034',
  'F0062',
  'F0063',
  'F0064',
  'F0065',
  'F0066',
  'F0067',
  'F0068',
  'F0188',
  'F0189',
  'F0190',
  'F0191',
  'F0192',
  'F0377',
  'F0378',
  'F0379',
  'F0380',
  'F0381',
  'F0382',
  'F0383',
  'F0387',
  'F0409',
  'F0485',
  'F0486',
  'F0487',
  'F0488',
  'F0489',
  'F0490',
  'F0491',
  'F0492',
  'F0493',
  'F0494',
  'F0495',
  'F0496',
  'F0497',
  'F0498',
  'F0499',
  'F0500',
  'F0501',
  'F0502',
  'F0503',
  'F0504',
  'F0505',
  'F0506',
  'F0507',
  'F0508',
  'F0509',
  'F0510',
  'F0511',
  'F0512',
  'F0513',
  'F0514',
  'F0515',
  'F0516',
  'F0517',
  'F0518',
  'F0519',
  'F0520',
  'F0521',
  'F0522',
  'F0523',
  'F0524',
  'F0525',
  'F0526',
  'F0527',
  'F0528',
  'F0529',
  'F0530',
  'F0531',
  'F0532',
  'F0533',
  'F0534',
  'F0535',
  'F0536',
  'F0537',
  'F0622',
  'F0740',
  'F0741',
  'F0742',
  'F0743',
  'F0744',
  'F0745',
  'F0746',
  'F0889',
  'F0890',
  'F0959',
  'F0960',
  'F0961',
  'F0962',
  'F0963',
  'F0964',
  'F0965',
  'F0966',
  'F1094',
  'F1095',
  'F1096',
  'F1097',
  'F1100',
  'F1105',
  'F1106',
  'F1107',
  'F1108',
  'F1109',
  'F1208',
  'F1212',
  'F1213',
  'F1220',
  'F1224',
  'F1228',
  'F1229',
  'F1232',
  'F1233',
  'F1235',
  'F1244',
  'F1246',
  'F1247',
  'F1248',
  'F1251',
  'F1254',
  'F1260',
  'F1268',
  'F1280',
  'F1290',
  'F1291',
  'F1299',
  'F1303',
  'F1306',
  'F1318',
  'F1327',
  'F1330',
  'F1342',
  'F1352',
  'F1354',
  // OI-685 (2026-12-13, founder): ghee and the cooking oils that are liquid at
  // room temperature. Butter, lard, margarine and the nut butters stay grams.
  'F0402',
  'F1345',
  'F0717',
  'F0718',
  'F0719',
  'F0720',
  'F0721',
  'F0722',
  'F0945',
  'F0946',
  'F0947',
  'F1172',
  'F1173',
  'F1174',
  'F1175',
  'F1377',
  'F1378',
  'F1379',
  'F1380',
  'F1382',
  'F1393',
  'F1397',
  'F1411',
  'F1425',
  'F1429',
};

// Rows that LOOK like a drink to the omission detector below but are solids or
// semi-solids (yogurts, curd, cheese, chocolate, canned tuna, puddings, a
// smoothie BOWL): decided one by one, stay grams. A NEW row that matches the
// detector must be added to the asset's liquids or to this list on purpose.
const _looksLikeDrinkButSolid = <String>{
  'F0030',
  'F0365',
  'F0384',
  'F0385',
  'F0386',
  'F0388',
  'F0395',
  'F0396',
  'F0408',
  'F0431',
  'F0617',
  'F0867',
  'F0881',
  'F0882',
  'F0883',
  'F0884',
  'F0885',
  'F0886',
  'F0887',
  'F0888',
  'F0948',
  'F0958',
  'F1019',
  'F1101',
  'F1102',
  'F1103',
  'F1104',
  'F1110',
  'F1118',
  'F1119',
  'F1204',
  'F1226',
  'F1274',
  'F1309',
  'F1359',
  'F1387',
  'F1410',
  'F1413',
};

void main() {
  final rows =
      (jsonDecode(File('assets/data/food_database.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();

  test('exactly the audited liquid rows carry weight_unit ml', () {
    final flagged = {
      for (final r in rows)
        if (r.containsKey('weight_unit')) r['id'] as String,
    };
    expect(flagged, _liquidIds);
    for (final r in rows.where((r) => r.containsKey('weight_unit'))) {
      expect(r['weight_unit'], 'ml', reason: r['id'] as String);
    }
  });

  test('every row whose description is a millilitre figure is flagged', () {
    final mlDesc = RegExp(r'\d\s*ml\b', caseSensitive: false);
    for (final r in rows) {
      final desc = (r['standard_serving_desc'] as String? ?? '');
      if (mlDesc.hasMatch(desc)) {
        expect(
          r['weight_unit'],
          'ml',
          reason: '${r['id']} ${r['name']} "$desc"',
        );
      }
    }
  });

  test('the soups, rasam and the guava juice are liquids (B-pass seat A)', () {
    for (final id in [
      ...List.generate(7, (i) => 'F07${40 + i}'),
      ...List.generate(5, (i) => 'F0${188 + i}'),
      'F1379',
    ]) {
      final r = rows.firstWhere((r) => r['id'] == id);
      expect(r['weight_unit'], 'ml', reason: '$id ${r['name']}');
    }
  });

  test('every ghee and cooking-oil row that is liquid reads ml; butter, lard and '
      'margarine stay grams; the gram value is untouched (OI-685)', () {
    final ml = {
      'F0402', 'F1345', 'F0717', 'F0718', 'F0719', 'F0720', 'F0721', 'F0722',
      'F0945', 'F0946', 'F0947', 'F1172', 'F1173', 'F1174', 'F1175', 'F1354',
    };
    final fat = RegExp(r'\b(ghee|gee|oil)\b', caseSensitive: false);
    for (final r in rows) {
      final id = r['id'] as String;
      final isOil = fat.hasMatch(r['name'] as String) &&
          (r['calories_per_100g'] as num) >= 800;
      if (isOil) {
        expect(ml.contains(id), isTrue, reason: '$id ${r['name']} is an oil: list it');
      }
      if (ml.contains(id)) {
        expect(r['weight_unit'], 'ml', reason: id);
      }
    }
    for (final id in ['F0403', 'F0404', 'F0405', 'F1176', 'F1177', 'F1231']) {
      expect(rows.firstWhere((r) => r['id'] == id).containsKey('weight_unit'),
          isFalse, reason: '$id is a solid fat');
    }
    // standard_serving_g feeds calories_std and the golden-pinned catalog.
    // All 16 rows, as they were on main before OI-685 (serving grams, kcal, fat).
    const before = <String, List<num>>{
      'F0402': [5, 45, 5],
      'F1345': [14, 126, 14],
      'F0717': [14, 123.8, 14],
      'F0718': [14, 123.8, 14],
      'F0719': [14, 120.7, 14],
      'F0720': [14, 123.8, 14],
      'F0721': [14, 123.8, 14],
      'F0722': [14, 123.8, 14],
      'F0945': [14, 119.7, 13.3],
      'F0946': [14, 123.8, 14],
      'F0947': [14, 123.8, 14],
      'F1172': [14, 123.8, 14],
      'F1173': [14, 123.8, 14],
      'F1174': [14, 123.8, 14],
      'F1175': [14, 123.8, 14],
      'F1354': [13.7, 122.9, 13.7],
    };
    for (final e in before.entries) {
      final r = rows.firstWhere((r) => r['id'] == e.key);
      expect(
        [r['standard_serving_g'], r['calories_std'], r['fat_std']],
        e.value,
        reason: '${e.key}: only weight_unit may be added',
      );
    }
  });

  test('an omission detector: no unflagged row looks like a drink unless it '
      'was decided to be a solid', () {
    final name = RegExp(
      r'\b(juice|soup|rasam|lassi|buttermilk|chaas|shake|smoothie|milk|tea|'
      r'coffee|drink|water|soda|kadha)\b',
      caseSensitive: false,
    );
    final unit = RegExp(
      r'^[\d/. ]+\s*(glass|cup|can|bottle|tetra|small cup|shot)\b',
      caseSensitive: false,
    );
    for (final r in rows.where((r) => !r.containsKey('weight_unit'))) {
      final desc = r['standard_serving_desc'] as String? ?? '';
      final cat = r['category'] as String? ?? '';
      final looks =
          ((cat == 'beverages' || cat == 'dairy') && unit.hasMatch(desc)) ||
          name.hasMatch(r['name'] as String);
      if (looks) {
        expect(
          _looksLikeDrinkButSolid.contains(r['id']),
          isTrue,
          reason:
              '${r['id']} ${r['name']} "$desc" looks like a drink and is '
              'not flagged: flag it (weight_unit ml) or list it as a solid',
        );
      }
    }
  });

  test('no yogurt, curd, powder or cheese row is a liquid', () {
    final solid = RegExp(
      r'yogurt|yoghurt|dahi|skyr|curd|ricotta|paneer|cheese',
      caseSensitive: false,
    );
    for (final r in rows.where((r) => r.containsKey('weight_unit'))) {
      expect(
        solid.hasMatch(r['name'] as String),
        isFalse,
        reason: '${r['id']} ${r['name']}',
      );
    }
  });
}
