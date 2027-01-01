// OI-715: the step header (STEP n / m, % COMPLETE) and the date hint (SCROLL TO
// SELECT) of the onboarding chat with large system text on a 320-wide phone.
@Timeout(Duration(minutes: 2))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/features/onboarding/screens/onboarding_chat_screen.dart';

import '../helpers/large_text.dart';

class _AtDobStep extends OnboardingNotifier {
  @override
  OnboardingState build() => const OnboardingState(currentStep: 1);
}

void main() {
  testWidgets(
      'large text on a 320-wide phone: the onboarding step header and date hint stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [onboardingProvider.overrideWith(_AtDobStep.new)],
        child: const MaterialApp(home: OnboardingChatScreen()),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    });
    final mine = reportsIn(reports, ['onboarding_chat_screen']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final total = onboardingSteps.length;
    final pct = ((2 / total) * 100).round();
    for (final words in ['STEP 2 / $total', '$pct% COMPLETE']) {
      final f = find.text(words);
      expect(f, findsWidgets, reason: '$words is still there');
      for (var i = 0; i < f.evaluate().length; i++) {
        expect(tester.getBottomRight(f.at(i)).dx, lessThanOrEqualTo(320),
            reason: words);
      }
    }
    final hint = find.text('SCROLL TO SELECT  ·  DD / MM / YYYY');
    expect(hint, findsOneWidget, reason: 'the date hint is still there');
    expect(tester.getBottomRight(hint).dx, lessThanOrEqualTo(320));
    await tester.pumpWidget(const SizedBox());
  });
}
