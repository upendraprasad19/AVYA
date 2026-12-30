// One true list of what PRO gives (docs/plans/2026-12-30-free-template-limit.md).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/pro_benefits.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/features/train/widgets/phase2_preview_card.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet_phase_variant.dart';

String _src(String path) => File(path).readAsStringSync();

/// Each line and where the code tells PRO from free: a file and its words.
const _truth = <String, (String, String)>{
  ProBenefits.newPlans: ('lib/features/train/screens/graduation_screen.dart', 'featurePhases2To12'),
  ProBenefits.coachMessages: ('supabase/functions/_shared/ai_limits.ts', 'PRO_CHAT_DAILY_CAP = 20'),
  ProBenefits.coachChangesPlan: ('supabase/functions/_shared/tools/workout/swapExercise.ts', 'tier: "pro"'),
  ProBenefits.coachMedia: ('lib/features/ai_coach/screens/ai_coach/media_picker.dart', 'featurePhotoAnalysis'),
  ProBenefits.scans: ('supabase/functions/_shared/ai_limits.ts', 'PRO_SCAN_MEAL_DAILY = 10'),
  ProBenefits.weeklyReport: ('lib/features/profile/screens/reports_screen.dart', 'featureWeeklyAiReport'),
  ProBenefits.progressReview: ('supabase/functions/progress-review/index.ts', '"free_lifetime"'),
  ProBenefits.suggestions: ('lib/features/profile/widgets/proposal_cards.dart', 'featureWeeklyCheck'),
  ProBenefits.templates: ('lib/features/train/services/template_limit_gate.dart', 'featureTemplatesPro'),
  ProBenefits.photos: ('lib/features/profile/screens/progress_photos_screen.dart', 'featureProgressPhotos'),
  ProBenefits.daySwaps: ('lib/core/services/day_swap/day_swap_allowance.dart', 'isPro ? proLimit : freeLimit'),
  ProBenefits.diet: ('lib/features/nutrition/services/diet_strategy_actions.dart', 'featureDietStrategy'),
  ProBenefits.alerts: ('lib/features/profile/services/notification_prefs_repository.dart', "'plateau_alert'"),
  ProBenefits.sickDays: ('lib/core/services/sick_days/sick_days_rules.dart', 'isPro ? kSickProtectedPro : kSickProtectedFree'),
};

void main() {
  test('every line has the code that makes it true, and no line twice', () {
    expect(_truth.keys.toSet(), ProBenefits.all.toSet());
    expect(ProBenefits.all.toSet(), hasLength(ProBenefits.all.length));
    _truth.forEach((line, at) =>
        expect(_src(at.$1), contains(at.$2), reason: '"$line" in ${at.$1}'));
  });

  test('the numbers read as they should', () {
    expect(ProBenefits.coachMessages, '20 coach messages a day, not 7');
    expect(ProBenefits.scans, '10 meal scans and 10 cart scans a day, not 3 and 1');
    expect(ProBenefits.daySwaps, '3 day swaps a week, not 1');
    expect(ProBenefits.sickDays, '21 protected sick days in 90, not 7');
  });

  test('nothing that is free, or gone, is sold', () {
    final sold = [
      ProBenefits.all.join('\n'),
      for (final f in ['paywall_sheet', 'paywall_sheet_phase_variant'])
        _src('lib/shared/widgets/$f.dart'),
      _src('lib/features/train/widgets/phase2_preview_card.dart'),
    ].join('\n').toLowerCase();
    for (final word in [
      'reasoning', 'pro tips', 'diet plan pdf', 'adjustable food', 'voice notes',
      'biometric', 'morning alerts', 'photo transformation', 'ai-personalised workout',
    ]) {
      expect(sold, isNot(contains(word)));
    }
    expect(_src('lib/features/profile/screens/settings_screen.dart'),
        isNot(contains('TRIAL')));
  });

  test('the two sheets draw this list', () {
    expect(_src('lib/shared/widgets/paywall_sheet.dart'),
        contains('_proBenefits = ProBenefits.all;'));
    expect(ProBenefits.all, containsAll(ProBenefits.phasePitch));
    expect(SubscriptionService.allProFeatures, contains('templates_unlimited'));
  });

  testWidgets('the phase sheet fits a small phone with large text',
      (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
    addTearDown(() => PurchaseMode.debugOverrideForTests = null);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!),
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => showPaywallSheetPhaseVariant(context),
                child: const Text('open'))),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final line in ProBenefits.phasePitch) {
      expect(find.text(line), findsOneWidget);
    }
  });

  testWidgets('phase 2 promises only what is there', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: Phase2BenefitsCard()))));
    expect(find.textContaining(ProBenefits.coachChangesPlan), findsOneWidget);
    expect(find.textContaining(ProBenefits.progressReview), findsOneWidget);
  });
}
