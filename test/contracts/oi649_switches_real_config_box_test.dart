// OI-649: the two local switches read the REAL configBox (a temp-dir Hive), not
// a stub: absent / true / false, and the reading of a closed box.
//
//   disable_provider_retry_rule        -> appProviderRetry delegates to the
//                                         library's defaultRetry when `true`
//   disable_function_default_timeout   -> effectiveFunctionTimeout drops the
//                                         DEFAULT (never an explicit limit)
//
// Mutants: `!= true` turned into `== true` in either getter (absent would then
// read OFF); the delegation to defaultRetry removed; the unreadable-box
// fallback flipped to false.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/function_call_timeout.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/provider_retry.dart';

import '../nutrition_write_service/helpers/nws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await nwsTestSetup();
    if (!Hive.isBoxOpen('configBox')) await Hive.openBox('configBox');
  });
  tearDown(nwsTestTeardown);

  final box = () => HiveService.instance.configBox;
  final transient = Exception('network'); // retryable under both rules

  test('retry rule: ABSENT = rule ON (2 asks of 0.5 s then 1 s, then none)',
      () async {
    await box().delete('disable_provider_retry_rule');
    expect(providerRetryRuleEnabled, isTrue);
    expect(appProviderRetry(0, transient), const Duration(milliseconds: 500));
    expect(appProviderRetry(1, transient), const Duration(seconds: 1));
    expect(appProviderRetry(2, transient), isNull);
  });

  test('retry rule: false = rule ON', () async {
    await box().put('disable_provider_retry_rule', false);
    expect(providerRetryRuleEnabled, isTrue);
    expect(appProviderRetry(2, transient), isNull);
  });

  test('retry rule: true = the library\'s own defaultRetry answers', () async {
    await box().put('disable_provider_retry_rule', true);
    expect(providerRetryRuleEnabled, isFalse);
    for (final n in [0, 1, 2, 5]) {
      expect(appProviderRetry(n, transient),
          ProviderContainer.defaultRetry(n, transient),
          reason: 'retry $n');
    }
    // A final answer is retried by the library, so the switch really reverts.
    expect(appProviderRetry(0, StateError('x')),
        ProviderContainer.defaultRetry(0, StateError('x')));
    expect(appProviderRetry(2, transient), isNotNull);
  });

  test('default timeout: absent / false = 120 s; true = none; explicit wins',
      () async {
    await box().delete('disable_function_default_timeout');
    expect(functionDefaultTimeoutEnabled, isTrue);
    expect(effectiveFunctionTimeout(null, null), const Duration(seconds: 120));
    await box().put('disable_function_default_timeout', false);
    expect(effectiveFunctionTimeout(null, null), const Duration(seconds: 120));
    await box().put('disable_function_default_timeout', true);
    expect(functionDefaultTimeoutEnabled, isFalse);
    expect(effectiveFunctionTimeout(null, null), isNull);
    expect(effectiveFunctionTimeout(const Duration(seconds: 20), null),
        const Duration(seconds: 20));
  });

  test('a closed box reads as rule ON for both switches', () async {
    await box().put('disable_provider_retry_rule', true);
    await box().put('disable_function_default_timeout', true);
    await Hive.box('configBox').close();
    expect(providerRetryRuleEnabled, isTrue);
    expect(functionDefaultTimeoutEnabled, isTrue);
  });
}
