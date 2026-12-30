// test/contracts/food_text_usage_gate_test.dart
//
// Programme step 6c, commit E0 (plan docs/plans/custom-food-ai-estimate.md):
// the daily AI text-log gate is ONE function, `passesFoodTextUsageGate`, used by
// the Log Food AI tab and its mic (through the private wrapper the mic and send
// pins read by name) and by the custom food sheet's "Estimate with AI".
//
// Headless limits, stated: the usage counter is Hive-backed and a Hive put in a
// widget test's fake zone wedges teardown (food_logger_send_test.dart header), so
// the AT-CAP behavior (paywall for free, message for PRO) is not driven here; it
// is pinned by SOURCE order (the cap test, then `context.mounted`, then the
// awaited gate) and the wrapper's call, and the device check covers the paywall.
// What IS behavioral: under the cap the function answers true, makes no message
// and shows nothing.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/nutrition/services/food_text_usage_gate.dart';

void main() {
  testWidgets('under the cap the gate answers true, with no message',
      (tester) async {
    final messages = <String>[];
    bool? answer;
    await tester.pumpWidget(ProviderScope(
        overrides: [freeAiStateProvider.overrideWithValue(FreeAiState.open)],
        child: MaterialApp(
      home: Consumer(builder: (context, ref, _) {
        return TextButton(
          onPressed: () async => answer = await passesFoodTextUsageGate(
            context,
            ref,
            isPro: false,
            onMessage: messages.add,
          ),
          child: const Text('go'),
        );
      }),
    )));
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(answer, isTrue);
    expect(messages, isEmpty);
  });

  group('source pins (presence only)', () {
    String src(String p) => File(p).readAsStringSync();

    test('the gate tests the cap, then context.mounted, then awaits the gate',
        () {
      final s = src('lib/features/nutrition/services/food_text_usage_gate.dart');
      final ended = s.indexOf('if (!aiOpenOrOffer(context, ref)) return false;');
      final cap = s.indexOf('usage.canUse(');
      expect(ended, inInclusiveRange(1, cap), reason: 'under the cap too');
      final mounted = s.indexOf('if (!context.mounted) return false;');
      final gate = s.indexOf('await SubscriptionService.instance.gateAndVerify(');
      expect(cap, greaterThan(0));
      expect(mounted, greaterThan(cap));
      expect(gate, greaterThan(mounted));
      expect(s, contains('if (!context.mounted) return;'),
          reason: 'the paywall call after the await is guarded too');
    });

    test('the logger wrapper and the custom food sheet both use the one gate',
        () {
      final logger = src('lib/features/nutrition/widgets/food_logger_section.dart');
      expect(logger, contains('passesFoodTextUsageGate(context'));
      expect(logger, contains('Future<bool> _passesUsageGate(bool isPro)'));
      expect(logger, isNot(contains('gateAndVerify(')),
          reason: 'the rule lives in one place');
    });
  });
}
