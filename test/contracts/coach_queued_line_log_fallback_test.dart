// OI-654 (B-pass P2-1/P2-2): once a settled card has left provider state (a
// prune after 5 minutes, an app restart), the chat line still says what
// happened, because `CoachActionLog` (the writer of `recent_coach_actions`)
// keeps the result of the last list-applying actions for 24 hours and
// `settledReplyText` reads it back through `CoachActionLog.storedResultOf`.
//
// Real Hive, the real log writer, the real settle reader. Mutants: the
// `loggedResult` argument dropped from `settledReplyText` (partial and no-change
// read as "Applied."); `storedResultOf` returning null; the window check
// removed (a 2-day-old record keeps deciding).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_action_log.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';

import '../helpers/hive_test_setup.dart';

const _line = 'Queued. Tap APPLY to confirm.';

ToolIntent _intent(String id) => ToolIntent(
      id: id,
      type: 'generate_hotel_workout',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: 'hotel plan',
      createdAt: DateTime.now(),
    );

void main() {
  late Directory tempDir;
  setUp(() async {
    tempDir = await setUpHiveForTests();
    CoachActionLog.resetForTests();
  });
  tearDown(() async {
    CoachActionLog.resetForTests();
    await tearDownHiveForTests(tempDir);
  });

  Future<String> settledAfterPrune(ToolIntent i, Object? data) async {
    await CoachActionLog.record(i,
        expectedOwner: HiveUserSession.currentOwnerFullId,
        success: true,
        data: data);
    // the dispatcher's marker, the card gone from provider state
    await HiveService.instance.coachBox
        .put(dispatchedMarkerKey(i.id), DateTime.now().toUtc().toIso8601String());
    return settledReplyText(
        text: _line,
        refs: ToolIntentRef.queuedOf([i]),
        liveIntents: const <ToolIntent>[]);
  }

  test('a full success still reads Applied. after the card is pruned', () async {
    expect(await settledAfterPrune(_intent('l1'), {'schedules': [{'date': 'd'}]}),
        'Applied.');
  });

  test('a partly applied action reads Applied in part. after the prune',
      () async {
    final data = {
      'schedules': [
        {'date': 'd'}
      ],
      'not_applied': [
        {'date': 'e', 'reason': 'done'}
      ],
    };
    final i = _intent('l2');
    expect(await settledAfterPrune(i, data), 'Applied in part.');
    expect(CoachActionLog.storedResultOf('l2'), isNotNull);
  });

  test('an action that changed nothing reads No changes were made.', () async {
    expect(
        await settledAfterPrune(_intent('l3'), {kNothingChangedKey: true}),
        'No changes were made.');
  });

  test('no record, or an unknown id, is no information (null)', () async {
    expect(CoachActionLog.storedResultOf('nope'), isNull);
  });

  test('a record older than the window no longer decides', () async {
    final i = _intent('l4');
    final t0 = DateTime.now().subtract(const Duration(days: 2));
    CoachActionLog.now = () => t0;
    await CoachActionLog.record(i,
        expectedOwner: HiveUserSession.currentOwnerFullId,
        success: true,
        data: {kNothingChangedKey: true});
    CoachActionLog.now = DateTime.now;
    expect(CoachActionLog.storedResultOf('l4'), isNull);
  });
}
