// Programme step 7 (docs/plans/saved-food-values.md), CLAUDE.md rule 25: the
// server's saved-food rule and the app's own code read ONE fixture.
//
// `supabase/functions/_shared/testdata/saved_food_fixture.json` is read here
// through the app's own functions (`customFoodNameKey`, `unknownOfCustomFoodRow`)
// and by `supabase/functions/_shared/saved_foods_test.ts` through the server
// port. A row with `divergence: true` is a STATED difference (an `own:` row in
// docs/architecture/coach-one-rule.md) and is checked against its own columns,
// not required to be equal.
//
// Run: flutter test test/contracts/saved_food_parity_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart';
import 'package:icanbefitter/core/services/logged_unknown_rules.dart';

Map<String, dynamic> _fixture() => jsonDecode(File(
            'supabase/functions/_shared/testdata/saved_food_fixture.json')
        .readAsStringSync())
    as Map<String, dynamic>;

void main() {
  final fx = _fixture();

  group('name_key: the app stores the key the server starts from', () {
    for (final c in (fx['name_key'] as List).cast<Map>()) {
      test('"${c['input']}"', () {
        expect(customFoodNameKey(c['input']), c['app_key']);
      });
    }
  });

  group('rows: the app and the server mark the same macros unknown', () {
    for (final c in (fx['rows'] as List).cast<Map>()) {
      test(c['case'] as String, () {
        final row = (c['row'] as Map).cast<String, dynamic>();
        final app = unknownOfCustomFoodRow(row);
        expect(app, (c['app_unknown'] as List).cast<String>());
        if (c['divergence'] == true) {
          // A stated difference: the two columns differ on purpose.
          expect(app, isNot((c['server_unknown'] as List).cast<String>()));
        } else {
          expect(app, (c['server_unknown'] as List).cast<String>());
        }
      });
    }
  });

  test('the fixture has the divergence row the registry states', () {
    final div = (fx['rows'] as List)
        .cast<Map>()
        .where((r) => r['divergence'] == true)
        .toList();
    expect(div, hasLength(1));
  });
}
