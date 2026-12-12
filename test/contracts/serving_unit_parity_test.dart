// test/contracts/serving_unit_parity_test.dart
//
// Programme step 6e part 2b (OI-590, CLAUDE.md rule 25: the coach and the app use one rule): the unit of a
// food row's serving. The app's rule is `customFoodServingUnit` (lib/core/services/custom_food_rules.dart);
// the server port is `servingUnitOf` (supabase/functions/_shared/serving_unit.ts). Both read ONE fixture,
// supabase/functions/_shared/testdata/serving_unit_fixture.json (the Deno side:
// supabase/functions/_shared/serving_unit_test.ts).
//
// Mutants (each reddens a test below): `customFoodServingUnit` returning 'ml' for any non-null unit, or
// matching case-insensitively (the ML / padded rows); a second comparison of a row's weight_unit with 'ml'
// added anywhere in lib/ (the source pin).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_free_item.dart';

const _fixturePath = 'supabase/functions/_shared/testdata/serving_unit_fixture.json';

/// A comparison of a map's `weight_unit` entry with the literal 'ml': the entry on the left (an optional cast
/// or `?.toString()` between), or the literal on the left. Matched over the WHOLE comment-stripped text, so a
/// comparison split across two lines is seen. A comparison through a variable is out of reach of a grep: the
/// fixture rows below also run through the consumers (freePickItem here, isLiquidFood in
/// diet_serving_view_writer_to_reader_test.dart).
final _mlCompare = RegExp(
    r'''\[\s*['"]weight_unit['"]\s*\]\s*\)?\s*(as\s+\w+\??\s*\)?\s*)?(\?\.toString\(\)\s*)?(==|!=)\s*['"]ml['"]'''
    r'''|['"]ml['"]\s*(==|!=)\s*\(?\s*[\w.]+\[\s*['"]weight_unit['"]\s*\]''');

String _stripComments(String src) => src
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .split('\n')
    .map((l) => l.replaceFirst(RegExp(r'(^|\s)//.*$'), ''))
    .join('\n');

void main() {
  final rows = ((jsonDecode(File(_fixturePath).readAsStringSync()) as Map)['rows'] as List)
      .cast<Map<String, dynamic>>();

  test('fixture is non-trivial and has both outcomes', () {
    expect(rows.length, greaterThanOrEqualTo(10));
    expect(rows.any((r) => r['expected'] == 'ml'), isTrue);
    expect(rows.any((r) => r['expected'] == 'g'), isTrue);
    expect((rows.firstWhere((r) => r['label'] == 'absent key')['row'] as Map), isEmpty);
  });

  for (final r in rows) {
    test('customFoodServingUnit(${r['label']}) == ${r['expected']}', () {
      expect(customFoodServingUnit(r['row'] as Map), r['expected']);
    });
  }

  // A consumer's runtime guard (B-pass seat B P2-2): a lower-cased or aliased spelling in freePickItem hides
  // from the grep above but not from a row the fixture gives a junk unit.
  for (final r in rows) {
    test('freePickItem names the fixture unit for ${r['label']} at an off-step multiple', () {
      final row = <String, dynamic>{
        'id': 'x1',
        'name': 'Probe',
        'standard_serving_desc': '1 glass',
        'standard_serving_g': 100,
        'calories_per_100g': 50,
      };
      // Only the unit comes from the fixture row (its other keys are not this probe's serving).
      if ((r['row'] as Map).containsKey('weight_unit')) row['weight_unit'] = (r['row'] as Map)['weight_unit'];
      expect(freePickItem(row: row, multiple: 1.3, role: null).servingDesc, '130 ${r['expected']}');
    });
  }

  test('no file under lib/ other than custom_food_rules.dart reads weight_unit == ml, bar the library-sync copy guard',
      () {
    // sync_community.dart copies a community row's own unit across; it tests 'g' or 'ml', it does not decide ml.
    const allowedLine = "if ((src['weight_unit'] == 'g' || src['weight_unit'] == 'ml') &&";
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (f.path.replaceAll(r'\', '/').endsWith('lib/core/services/custom_food_rules.dart')) continue;
      final text = _stripComments(f.readAsStringSync()).replaceAll(allowedLine, '');
      if (_mlCompare.hasMatch(text)) hits.add(f.path);
    }
    expect(hits, isEmpty, reason: 'decide the unit with customFoodServingUnit (rule 25: one rule with the server)');
  });

  test('the source pin sees a comparison (mutant shape)', () {
    expect(_mlCompare.hasMatch("final u = row['weight_unit'] == 'ml';"), isTrue);
    expect(_mlCompare.hasMatch('x["weight_unit"]!="ml"'), isTrue);
    expect(_mlCompare.hasMatch("final u = (row['weight_unit'] as String?) == 'ml';"), isTrue);
    expect(_mlCompare.hasMatch("final u = 'ml' == row['weight_unit'];"), isTrue);
    expect(_mlCompare.hasMatch("final u = row['weight_unit']?.toString() == 'ml';"), isTrue);
    expect(_mlCompare.hasMatch("final u = row['weight_unit']\n    == 'ml';"), isTrue);
    expect(_mlCompare.hasMatch(_stripComments("// row['weight_unit'] == 'ml'\nfinal a = 1;")), isFalse);
    expect(_mlCompare.hasMatch("final u = customFoodServingUnit(row) == 'ml';"), isFalse);
  });
}
