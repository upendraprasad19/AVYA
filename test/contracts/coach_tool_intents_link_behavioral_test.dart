// OI-654: the link from a stored coach reply to the cards it queued.
//
// WRITER: CoachInteractionRepository.updateInteractionWithResponse(toolIntents:)
// writes `tool_intents` in the SAME put as `ai_response`.
// READERS: ChatHistoryNotifier.build (the AI bubble's `toolIntents`) and
// settledReplyText.
//
// Mutants (each reddens a test below): the key written by a second put; the key
// not removed when a later call has none; the repository forwarder dropping the
// parameter; `build()` not carrying the link; the cloud-restored row given a
// link; the push payload carrying the key.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart' show coachRowFromCloud;

import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';

import '../helpers/hive_test_setup.dart';

ToolIntent _intent(String id, String type) => ToolIntent(
      id: id,
      type: type,
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.trivial,
      previewSummary: '',
      createdAt: DateTime.now(),
    );

void main() {
  late Directory tempDir;
  setUp(() async => tempDir = await setUpHiveForTests());
  tearDown(() async => tearDownHiveForTests(tempDir));

  Future<String> pendingRow() async => CoachInteractionRepository.instance
      .saveUserMessagePending(userMessage: 'log amul shake', mode: 'quick');

  Map<String, dynamic> row(String key) =>
      Map<String, dynamic>.from(HiveService.instance.coachBox.get(key) as Map);

  test('the reply and its link land together; a later call without cards '
      'removes the link', () async {
    final key = await pendingRow();
    await CoachInteractionRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'Queued. Tap APPLY to log it.',
      modelUsed: 'm',
      toolIntents:
          ToolIntentRef.queuedOf([_intent('i1', 'log_meal_by_text')]),
    );
    var r = row(key);
    expect(r['ai_response'], 'Queued. Tap APPLY to log it.');
    expect(ToolIntentRef.parseList(r['tool_intents']).map((e) => e.id), ['i1']);

    // the 60 s dedup reuse can update one row twice: no stale link survives
    await CoachInteractionRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'Second reply.',
      modelUsed: 'm',
    );
    r = row(key);
    expect(r.containsKey('tool_intents'), isFalse);
  });

  test('an auto-run intent is never part of the link', () {
    final refs = ToolIntentRef.queuedOf([
      _intent('a', 'request_completion_tile'),
      _intent('b', 'log_set'),
    ]);
    expect(refs.map((r) => r.id), ['b']);
  });

  test('a later in-place update of the row keeps the link', () async {
    final key = await pendingRow();
    await CoachInteractionRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'Queued. Tap APPLY to log it.',
      modelUsed: 'm',
      toolIntents: [const ToolIntentRef(id: 'i1', type: 'log_meal_by_text')],
    );
    await CoachInteractionRepository.instance
        .recordMediaSaveDecision(key, saved: true);
    expect(ToolIntentRef.parseList(row(key)['tool_intents']), hasLength(1));
  });

  test('the repository forwarder passes the link on', () async {
    final key = await pendingRow();
    await AiCoachRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'Queued. Tap APPLY to log it.',
      modelUsed: 'm',
      toolIntents: [const ToolIntentRef(id: 'i9', type: 'log_set')],
    );
    expect(ToolIntentRef.parseList(row(key)['tool_intents']).single.id, 'i9');
  });

  test('ChatHistoryNotifier.build carries the link onto the AI bubble', () async {
    final key = await pendingRow();
    await CoachInteractionRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'Queued. Tap APPLY to log it.',
      modelUsed: 'm',
      toolIntents: [const ToolIntentRef(id: 'i1', type: 'log_meal_by_text')],
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ai = container
        .read(chatHistoryProvider)
        .where((m) => !m.isUser && m.text.startsWith('Queued'))
        .single;
    expect(ai.toolIntents.single.id, 'i1');
    // the user bubble of the same row has none
    final user =
        container.read(chatHistoryProvider).where((m) => m.isUser).single;
    expect(user.toolIntents, isEmpty);
  });

  test('a row restored from the cloud after a REAL wipe has no link', () async {
    final key = await pendingRow();
    await CoachInteractionRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'Queued. Tap APPLY to log it.',
      modelUsed: 'm',
      toolIntents: [const ToolIntentRef(id: 'i1', type: 'log_meal_by_text')],
    );
    // the sign-out: the coach box is wiped; the next sign-in rebuilds from the cloud
    await HiveService.instance.coachBox.clear();
    final restored = coachRowFromCloud({
      'id': '11111111-2222-3333-4444-555555555555',
      'user_message': 'log amul shake',
      'ai_response': 'Queued. Tap APPLY to log it.',
      'model_used': 'm',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'channel': 'app',
    });
    expect(restored.containsKey('tool_intents'), isFalse);
    await HiveService.instance.coachBox.put('coach_restored', restored);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ai = container
        .read(chatHistoryProvider)
        .where((m) => m.text.startsWith('Queued'))
        .single;
    expect(ai.toolIntents, isEmpty);
  });

  test('the cloud push payloads never name the key (local only)', () {
    final src = File('lib/core/services/sync/sync_coach.dart').readAsStringSync();
    expect(src.contains('tool_intents'), isFalse);
  });
}
