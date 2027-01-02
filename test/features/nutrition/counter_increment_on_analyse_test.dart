// Test #11 M1+M2: Verify counter increment architectural contract.
//
// Source-scan tests (mirroring test/sync/sync_gap_test.dart pattern) that
// confirm:
//   - NutritionWriteService.logMeal does NOT call UsageCounterService.increment
//     (counter removed from save site in Test #11 M1)
//   - food_logger_section calls increment in the _analyse path (API-call site)
//   - scan_meal section: ScanMealNotifier.scanImage() in nutrition_provider
//     calls increment on success (API-call site)
//   - cart_auditor_section (via nutrition_provider CartAuditorNotifier) calls
//     increment at the analyseCart API-call site
//   - tool_dispatcher does NOT increment for a coach meal (OI-493 Landing A:
//     the coach's parse is not a food_text_analysis call, so it spent a
//     client unit the server never counts; the behavioral twin is P7 in
//     test/contracts/coach_vs_screen_meal_log_parity_test.dart)
//
// These tests are fast (file I/O only, no Hive, no Flutter) and run as part
// of `flutter test` without a device.

import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Test #11 M1 — counter at API-call site, not save site', () {
    test(
        'NutritionWriteService.logMeal does NOT call UsageCounterService.increment',
        () async {
      final source = await File(
              'lib/core/services/nutrition_write_service.dart')
          .readAsString();

      // Locate the logMeal method body
      final logMealIdx = source.indexOf('Future<WriteResult> logMeal');
      expect(logMealIdx, isNot(-1),
          reason: 'Could not find logMeal method in nutrition_write_service');

      final tail = source.substring(logMealIdx);
      // Find the next top-level method (two-space indent + Future/void/etc.)
      final nextMethodMatch =
          RegExp(r'\n  (Future|void|String|bool|WriteResult)', multiLine: true)
              .firstMatch(tail.substring(100)); // skip past the signature
      final body = nextMethodMatch != null
          ? tail.substring(0, 100 + nextMethodMatch.start)
          : tail;

      expect(
        body,
        isNot(contains('UsageCounterService')),
        reason:
            'Counter should be incremented at API-call site, not at save site '
            '(Test #11 M1). Found UsageCounterService reference inside logMeal body.',
      );
    });

    test('food_logger_section calls UsageCounterService.increment in _analyse path',
        () async {
      final source = await File(
              'lib/features/nutrition/widgets/food_logger_section.dart')
          .readAsString();

      // Verify the increment call exists
      expect(
        source,
        contains('UsageCounterService.instance.increment'),
        reason:
            'AI text counter must increment at the _analyse callsite in '
            'food_logger_section.dart (Test #11 M1).',
      );

      // Verify it is in the _analyse method, not a dead comment
      final analyseIdx = source.indexOf('Future<void> _analyse()');
      expect(analyseIdx, isNot(-1),
          reason: 'Could not find _analyse method');

      final analyseBody = source.substring(analyseIdx);
      expect(
        analyseBody.contains('UsageCounterService.instance.increment'),
        isTrue,
        reason:
            'UsageCounterService.increment must be called inside _analyse(), '
            'not outside it.',
      );
    });

    test(
        'ScanMealNotifier.scanImage calls UsageCounterService.increment on success',
        () async {
      final source = await File(
              'lib/features/nutrition/providers/nutrition_provider.dart')
          .readAsString();

      // Locate scanImage
      final scanImageIdx = source.indexOf('Future<void> scanImage(');
      expect(scanImageIdx, isNot(-1),
          reason: 'Could not find scanImage in nutrition_provider');

      // The increment should appear within a reasonable range after scanImage.
      // Use 2000 chars to safely cover the full method body.
      final scanImageBody = source.substring(scanImageIdx, scanImageIdx + 2000);
      // Tech-debt audit 2026-05-20 / A7 (B5 D9-D10) migrated
      // UsageCounterService from a singleton accessor to a Riverpod
      // provider. ScanMealNotifier.scanImage now reads via
      // `ref.read(usageCounterServiceProvider).increment(...)` instead
      // of `UsageCounterService.instance.increment(...)`. Accept either
      // shape — both express "increment at the API-call site".
      final hasSingletonForm =
          scanImageBody.contains('UsageCounterService.instance.increment');
      final hasProviderForm = RegExp(
              r'ref\.read\(\s*usageCounterServiceProvider\s*\)\.increment')
          .hasMatch(scanImageBody);
      expect(
        hasSingletonForm || hasProviderForm,
        isTrue,
        reason:
            'Scan counter must increment inside ScanMealNotifier.scanImage() '
            'on the API-success path (Test #11 M1). Accepts either '
            '`UsageCounterService.instance.increment` (legacy singleton) or '
            '`ref.read(usageCounterServiceProvider).increment` (post-A7).',
      );
      expect(
        scanImageBody,
        contains('featureScanMealPro'),
        reason:
            'scanImage increment must use featureScanMealPro constant.',
      );
    });

    test(
        'CartAuditorNotifier.analyseCart calls UsageCounterService.increment on success '
        '(Test #11 M2)',
        () async {
      final source = await File(
              'lib/features/nutrition/providers/nutrition_provider.dart')
          .readAsString();

      final analyseCartIdx = source.indexOf('Future<void> analyseCart(');
      expect(analyseCartIdx, isNot(-1),
          reason: 'Could not find analyseCart in nutrition_provider');

      // 2000 chars, matching scanImageBody's own window above — 1000 was
      // enough only until this batch's A5/OI-226 telemetry fix (test seam +
      // unawaited(ErrorTelemetry.logEvent(...)) ahead of the increment call)
      // pushed the real .increment call to offset ~993, straddling a fixed
      // 1000-char cutoff and chopping the token mid-word. Same class as
      // logMeal's own "find the next method" technique above exists to
      // avoid — a fixed offset is a size assumption about code that will
      // keep growing.
      final analyseCartBody =
          source.substring(analyseCartIdx, analyseCartIdx + 2000);
      // Same A7 migration as scanImage — accept both singleton + provider forms.
      final hasSingletonForm =
          analyseCartBody.contains('UsageCounterService.instance.increment');
      final hasProviderForm = RegExp(
              r'ref\.read\(\s*usageCounterServiceProvider\s*\)\.increment')
          .hasMatch(analyseCartBody);
      expect(
        hasSingletonForm || hasProviderForm,
        isTrue,
        reason:
            'Cart auditor counter must increment inside CartAuditorNotifier.analyseCart() '
            'on the API-success path (Test #11 M2). Accepts either singleton '
            'or provider form post-A7.',
      );
      expect(
        analyseCartBody,
        contains('featureCartAuditorPro'),
        reason:
            'analyseCart increment must use featureCartAuditorPro constant.',
      );
    });

    test(
        'tool_dispatcher._executeLogMealByText does NOT call '
        'UsageCounterService (OI-493: a coach meal spends no AI-text unit)',
        () async {
      final source = await File(
              'lib/features/ai_coach/services/tool_dispatcher.dart')
          .readAsString();

      // Locate the method DEFINITION (not the switch case) and slice to the
      // method's own end, never a fixed-size window.
      final methodIdx =
          source.indexOf('Future<ToolExecutionResult> _executeLogMealByText(');
      expect(methodIdx, isNot(-1),
          reason:
              'Could not find _executeLogMealByText definition in '
              'tool_dispatcher.dart');
      final end = source.indexOf('\n  }\n', methodIdx);
      expect(end, greaterThan(methodIdx));
      final methodBody = source.substring(methodIdx, end);
      expect(methodBody, contains('CoachMealLog.write('),
          reason: 'the slice must be the real method body');
      expect(
        methodBody,
        isNot(contains('UsageCounterService')),
        reason:
            'The coach meal parse is not a food_text_analysis call: the '
            'server trigger never counts it, so a client increment drifted '
            'the "X remaining" count (OI-493 Landing A, D8).',
      );
      expect(methodBody, isNot(contains('featureAiTextLogPro')));
      expect(
          File('lib/features/ai_coach/services/coach_meal_log.dart')
              .readAsStringSync(),
          isNot(contains('UsageCounterService')),
          reason: 'nor in the shared coach meal writer');
    });
  });

  group('Test #11 M4 — quantityG fallback to 100.0 (not 0)', () {
    test('AiBreakdownNotifier.saveMeal does not write quantityG: 0', () async {
      final source = await File(
              'lib/features/nutrition/providers/nutrition_provider.dart')
          .readAsString();

      // Locate the save body: since the single-flight guard (OI-493 Landing B)
      // `saveMeal` wraps `_saveMealOnce`, which builds the items.
      final saveMealIdx = source.indexOf('Future<WriteResult> _saveMealOnce(');
      expect(saveMealIdx, isNot(-1),
          reason: 'Could not find _saveMealOnce in nutrition_provider');

      // The body should not have quantityG: 0
      final saveMealEnd = source.indexOf('\n  }\n', saveMealIdx);
      expect(saveMealEnd, greaterThan(saveMealIdx));
      final saveMealBody = source.substring(saveMealIdx, saveMealEnd);
      expect(
        saveMealBody,
        isNot(contains('quantityG: 0')),
        reason:
            'saveMeal must not write quantityG: 0 — use 100.0 as the canonical '
            '"per 100g" fallback (Test #11 M4).',
      );
      // Programme step 7: an item the server resolved against a saved food
      // carries its real grams (`AiFoodItem.quantityG`); every other item
      // falls back to the 100.0 sentinel, as before.
      expect(
        saveMealBody,
        contains('quantityG: item.quantityG ?? 100.0'),
        reason:
            'saveMeal must use quantityG: 100.0 as the fallback sentinel.',
      );
    });

    test('scan_meal_section _save does not write quantityG: 0', () async {
      final source = await File(
              'lib/features/nutrition/widgets/scan_meal_section.dart')
          .readAsString();

      // Find _save method
      final saveIdx = source.indexOf('Future<void> _save()');
      expect(saveIdx, isNot(-1),
          reason: 'Could not find _save in scan_meal_section.dart');

      // Use 1600 chars to cover the full _save body including the items map.
      final saveBody = source.substring(saveIdx, saveIdx + 1600);
      expect(
        saveBody,
        isNot(contains('quantityG: 0')),
        reason:
            'scan_meal_section._save must not write quantityG: 0 '
            '(Test #11 M4).',
      );
      expect(
        saveBody,
        contains('quantityG: 100.0'),
        reason:
            'scan_meal_section._save must use quantityG: 100.0 as fallback.',
      );
    });

    test('coach_meal_log coachItemsFromParsedMeal does not write quantityG: 0',
        () async {
      // OI-493 Landing A: tool_dispatcher._writeFoodLogFromIntent was
      // deleted; the coach tool's items come from coachItemsFromParsedMeal.
      final source = await File(
              'lib/features/ai_coach/services/coach_meal_log.dart')
          .readAsString();

      final methodIdx =
          source.indexOf('List<FoodItem> coachItemsFromParsedMeal(');
      expect(methodIdx, isNot(-1),
          reason: 'Could not find coachItemsFromParsedMeal in '
              'coach_meal_log.dart');
      final end = source.indexOf('\n}\n', methodIdx);
      expect(end, greaterThan(methodIdx));
      final methodBody = source.substring(methodIdx, end);
      expect(
        methodBody,
        isNot(contains('quantityG: 0')),
        reason: 'coachItemsFromParsedMeal must not write quantityG: 0 '
            '(Test #11 M4).',
      );
      // Programme step 7: a saved food's item keeps its real grams
      // (`extras.quantityG ?? 100.0`); the totals fallback item and every
      // other item keep the 100.0 sentinel.
      expect(
        'quantityG: 100.0'.allMatches(methodBody).length,
        1,
        reason: 'the totals fallback item uses the 100.0 sentinel.',
      );
      expect(
        'quantityG: extras.quantityG ?? 100.0'.allMatches(methodBody).length,
        1,
        reason: 'the per-item fallback is the 100.0 sentinel.',
      );
      expect(
          File('lib/features/ai_coach/services/tool_dispatcher.dart')
              .readAsStringSync(),
          isNot(contains('_writeFoodLogFromIntent')),
          reason: 'the old second writer stays deleted');
    });
  });
}
