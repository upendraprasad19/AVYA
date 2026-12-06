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

const _fixturePath = 'supabase/functions/_shared/testdata/serving_unit_fixture.json';

/// A comparison of a map's `weight_unit` entry with the literal 'ml' (either order of the quotes).
final _mlCompare = RegExp(r'''\[\s*['"]weight_unit['"]\s*\]\s*(==|!=)\s*['"]ml['"]''');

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

  test('no file under lib/ other than custom_food_rules.dart reads weight_unit == ml, bar the library-sync copy guard',
      () {
    // sync_community.dart copies a community row's own unit across; it tests 'g' or 'ml', it does not decide ml.
    const allowedLine = "if ((src['weight_unit'] == 'g' || src['weight_unit'] == 'ml') &&";
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('lib/core/services/custom_food_rules.dart')) continue;
      final lines = _stripComments(f.readAsStringSync()).split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (_mlCompare.hasMatch(lines[i]) && !lines[i].contains(allowedLine)) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: 'decide the unit with customFoodServingUnit (rule 25: one rule with the server)');
  });

  test('the source pin sees a comparison (mutant shape)', () {
    expect(_mlCompare.hasMatch("final u = row['weight_unit'] == 'ml';"), isTrue);
    expect(_mlCompare.hasMatch('x["weight_unit"]!="ml"'), isTrue);
    expect(_mlCompare.hasMatch(_stripComments("// row['weight_unit'] == 'ml'\nfinal a = 1;")), isFalse);
  });
}
