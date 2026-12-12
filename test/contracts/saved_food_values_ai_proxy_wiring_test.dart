// Programme step 7 (docs/plans/saved-food-values.md): the `ai-proxy`
// `food_text_analysis` branch wiring. PRESENCE ONLY (source-grep): the behaviour
// of the shared rule is run by `_shared/saved_foods_test.ts` and
// `_shared/food_parser_saved_foods_test.ts`; this file pins WHERE the branch
// calls it, because a resolver moved inside the parse `try` would stamp
// `failed_parse` and burn a unit, and a read moved before the reservation
// would cost a database read on a capped request.
//
// Mutants (each reddens a test below): the opt-in compared with `==` / truthy;
// the switch check removed; the read moved above the reservation; the resolver
// outside its own `try`; the prompt addendum or the larger output limit dropped.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('supabase/functions/ai-proxy/index.ts').readAsStringSync();
  // The food_text_analysis branch only (the lookup lives nowhere else).
  final start = src.indexOf('use_saved_foods === true');
  final food = start < 0
      ? ''
      : src.substring(
          start - 2000,
          // ends where the food branch ends (the vision branch starts), not at a magic length
          src.indexOf('Vision abuse cap', start),
        );

  test('the opt-in is strictly `=== true` and respects the server switch', () {
    expect(
      RegExp(r'use_saved_foods === true && !isSavedFoodLookupDisabled\(\)')
          .hasMatch(src),
      isTrue,
    );
    expect(RegExp(r'use_saved_foods\s*(==|!=)[^=]').hasMatch(src), isFalse);
    expect(RegExp(r'if \(use_saved_foods\)').hasMatch(src), isFalse);
  });

  test('the read happens AFTER the reservation, before the prompt', () {
    final reserved = src.indexOf('const reservationId = reservation?.id');
    final read = src.indexOf('await loadSavedFoodCandidates(');
    final prompt = src.indexOf('savedFoodPromptAddendum(savedFoods)');
    expect(reserved, greaterThan(0));
    expect(read, greaterThan(reserved), reason: 'read before the reservation');
    expect(prompt, greaterThan(read));
  });

  test('the resolver has its own try/catch inside the parse', () {
    final i = src.indexOf('resolveSavedFoodItems(parsed, savedFoods');
    expect(i, greaterThan(0));
    final before = src.substring(i - 220, i);
    expect(before, contains('try {'),
        reason: 'a resolver failure must never reach the outer catch');
    final after = src.substring(i, i + 260);
    expect(after, contains('catch'));
    expect(src, contains('savedFoods.length > 0 ? 1536 : 1024'));
  });

  test('the resolver runs for EVERY reply (a key a model typed is stripped with no candidates too)', () {
    final parse = src.indexOf('let parsed = JSON.parse(stripJsonFences(content))');
    final call = src.indexOf('resolveSavedFoodItems(parsed, savedFoods');
    expect(parse, greaterThan(0));
    expect(call, greaterThan(parse));
    expect(src.substring(parse, call), isNot(contains('savedFoods.length')),
        reason: 'a candidate-count guard would let a stray saved_food_id reach the client');
  });

  test('the response and the stored text carry the resolved body', () {
    // `parsed` is reassigned by the resolver, so the stored text and the
    // response (both `JSON.stringify(parsed)`) are the resolved body.
    expect(food, contains('let parsed = JSON.parse(stripJsonFences(content))'));
    expect(food, contains('parsed = resolveSavedFoodItems('));
    expect(food, contains('return new Response(JSON.stringify(parsed)'));
  });
}
