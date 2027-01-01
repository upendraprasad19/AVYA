// OI-654 (plan round 2, the blocker): the queued cards must be in provider
// state BEFORE the reply bubble that points at them is built. A bubble built
// first reads every linked id as gone and flashes "Not applied." on a fresh
// "Queued. Tap APPLY" reply until the later `addIntents` lands.
//
// A source-position pin over the three reply methods of ai_coach_provider.dart
// (media, send, auth re-send), counted so a fourth site fails; plus the
// behavioural half: a bubble built AFTER the registration keeps the line.
//
// Mutants: `_registerQueuedIntents` moved after `replaceLastMessage` at one
// site (the position test reddens); the helper not filtering auto-run intents.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

import '../helpers/hive_test_setup.dart';

void main() {
  final src = File('lib/features/ai_coach/providers/ai_coach_provider.dart')
      .readAsStringSync();

  test('every reply site registers the queued cards before building the '
      'bubble, and links them in the same call that stores the reply', () {
    final registers = RegExp(r'_registerQueuedIntents\(ref, (\w+)\.toolIntents\);')
        .allMatches(src)
        .toList();
    final replaces =
        RegExp(r'chatNotifier\.replaceLastMessage\(ChatMessage\(\s*text: detectAndStripJsonShapedReply\((\w+)\.reply')
            .allMatches(src)
            .toList();
    expect(replaces, hasLength(3), reason: 'media, send and auth re-send');
    expect(registers, hasLength(3));
    for (var i = 0; i < 3; i++) {
      expect(registers[i].group(1), replaces[i].group(1),
          reason: 'site $i registers the response whose bubble it builds');
      expect(registers[i].start, lessThan(replaces[i].start),
          reason: 'site $i: the cards are registered BEFORE the bubble');
      if (i < 2) {
        expect(replaces[i].start, lessThan(registers[i + 1].start),
            reason: 'one registration per site, in order');
      }
    }
    // the stored reply carries the link in the same call
    expect(
        RegExp(r'toolIntents: ToolIntentRef\.queuedOf\(\w+\.toolIntents\)')
            .allMatches(src)
            .length,
        6,
        reason: 'three bubbles + three updateInteractionWithResponse calls');
  });

  test('a turn that fails after the registration takes its own cards back '
      '(media, send and auth re-send each retract what they registered)', () {
    // The registered ids are tracked per site and retracted in that site's catch.
    expect(RegExp(r'\.retractPending\((registeredQueued|retryRegistered)\)')
            .allMatches(src)
            .length,
        3);
    expect(
        RegExp(r'(registeredQueued|retryRegistered) = _registerQueuedIntents\(')
            .allMatches(src)
            .length,
        3,
        reason: 'every registration site records its ids');
  });

  test('a bubble built after the registration keeps the line while its card '
      'waits for APPLY (the order the sites now have)', () async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final intent = ToolIntent(
      id: 'o1',
      type: 'log_meal_by_text',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.trivial,
      previewSummary: '',
      createdAt: DateTime.now(),
    );
    const line = 'Queued. Tap APPLY to log it.';
    // the OLD order: bubble first, cards not registered yet -> the flash
    expect(
        settledReplyText(
            text: line,
            refs: ToolIntentRef.queuedOf([intent]),
            liveIntents: c.read(pendingToolIntentsProvider)),
        'Not applied.',
        reason: 'this is what the old order showed');
    // the NEW order
    c.read(pendingToolIntentsProvider.notifier).addIntents([intent]);
    expect(
        settledReplyText(
            text: line,
            refs: ToolIntentRef.queuedOf([intent]),
            liveIntents: c.read(pendingToolIntentsProvider)),
        line);
  });
}
