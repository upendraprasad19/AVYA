// OI-649: the limit of one attempt of a callFunction call, decided in ONE pure
// function (lib/core/services/function_call_timeout.dart).
//
// Mutants: a coach-budget call given the default (a 120 s photo call clipped);
// an explicit limit ignored; the default dropped for a plain call; the switch
// also removing an explicit limit.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/function_call_timeout.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';

void main() {
  const twenty = Duration(seconds: 20);

  test('an explicit limit always wins, with or without a budget', () {
    expect(effectiveFunctionTimeout(twenty, null, defaultEnabled: true), twenty);
    expect(effectiveFunctionTimeout(twenty, CoachCallBudget(), defaultEnabled: true),
        twenty);
  });

  test('a call with a coach budget has NO default: the budget owns its limits',
      () {
    expect(
        effectiveFunctionTimeout(null, CoachCallBudget(), defaultEnabled: true),
        isNull);
  });

  test('any other call gets the 120 s default', () {
    expect(effectiveFunctionTimeout(null, null, defaultEnabled: true),
        const Duration(seconds: 120));
    expect(SupabaseService.defaultFunctionTimeout, const Duration(seconds: 120));
  });

  test('the switch removes the DEFAULT only, never an explicit limit', () {
    expect(effectiveFunctionTimeout(null, null, defaultEnabled: false), isNull);
    expect(effectiveFunctionTimeout(twenty, null, defaultEnabled: false), twenty);
  });

  test('with Hive not open the switch reads ON (an unreadable box = rule ON)',
      () {
    expect(functionDefaultTimeoutEnabled, isTrue);
    expect(effectiveFunctionTimeout(null, null), const Duration(seconds: 120));
  });
}
