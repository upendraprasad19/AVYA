// OI-654 (concept coach_queued_line_settlement): the whole chain, writer to
// reader, with real Hive, the real repository, the real notifier and the real
// dispatcher: the stored reply and its link -> ChatHistoryNotifier.build ->
// settledReplyText, before APPLY, after APPLY, after an app restart and after a
// sign-out wipe.
//
// Mutants: the link not written; the link not read by build(); the marker not
// read; the settle returning the text.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

import '../helpers/hive_test_setup.dart';

const _line = 'Queued. Tap APPLY to confirm.';

void main() {
  late Directory tempDir;
  final today = nowWall();
  String day(int offset) => istDateStr(today.add(Duration(days: offset)));

  setUp(() async {
    tempDir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
  });
  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tempDir);
  });

  ToolIntent hotel() => ToolIntent(
        id: 'w2r1',
        type: 'generate_hotel_workout',
        payload: const <String, dynamic>{},
        confirmationClass: ConfirmationClass.destructive,
        previewSummary: '3-day hotel plan',
        createdAt: DateTime.now(),
      );

  String bubble(ProviderContainer c) {
    final m = c
        .read(chatHistoryProvider)
        .where((m) => !m.isUser && m.text.contains('hotel plan'))
        .single;
    return settledReplyText(
      text: m.text,
      refs: m.toolIntents,
      liveIntents: c.read(pendingToolIntentsProvider),
    );
  }

  test('reply and link stored, read back by build(), worded from the card: '
      'live, applied, restarted, signed out', () async {
    final intent = hotel();
    final key = await CoachInteractionRepository.instance
        .saveUserMessagePending(userMessage: 'plan a hotel workout', mode: 'quick');
    await CoachInteractionRepository.instance.updateInteractionWithResponse(
      key,
      aiResponse: 'A 3-day hotel plan. $_line',
      modelUsed: 'm',
      toolIntents: ToolIntentRef.queuedOf([intent]),
    );

    final c1 = ProviderContainer();
    final n = c1.read(pendingToolIntentsProvider.notifier);
    n.addIntents([intent]); // the cards are registered before the bubble
    expect(bubble(c1), 'A 3-day hotel plan. $_line', reason: 'the card is live');

    HotelWorkoutPlanner.instance.cache(
      intent.id,
      const <HotelWorkoutDay>[],
      [
        for (final d in [day(1), day(2)])
          <String, dynamic>{
            'date': d,
            'type': 'workout',
            'workout_name': 'Hotel',
            'status': 'planned',
            'exercises': const <Map<String, dynamic>>[],
          },
      ],
    );
    expect((await n.confirm(intent.id)).success, isTrue);
    expect(bubble(c1), 'A 3-day hotel plan. Applied.');
    c1.dispose();

    // app restart: provider state gone, the marker stays in the box
    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    expect(c2.read(pendingToolIntentsProvider), isEmpty);
    expect(bubble(c2), 'A 3-day hotel plan. Applied.');

    // sign-out: the box is wiped; the same reply comes back from the cloud with no link
    await HiveService.instance.coachBox.clear();
    await HiveService.instance.coachBox.put('coach_restored', {
      'id': '11111111-2222-3333-4444-555555555555',
      'user_message': 'plan a hotel workout',
      'ai_response': 'A 3-day hotel plan. $_line',
      'model_used': 'm',
      'mode': 'quick',
      'is_user_message': true,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'source': 'cloud_restore',
    });
    final c3 = ProviderContainer();
    addTearDown(c3.dispose);
    expect(bubble(c3), 'A 3-day hotel plan. That card is no longer open.');
  });
}
