// OI-654: the text a coach reply bubble shows, through `settledReplyText` (the
// one function chat_area.dart calls), with a real PendingToolIntentsNotifier,
// the real dispatcher and real Hive. The reply says "Queued. Tap APPLY to log
// it."; what the bubble shows follows the card.
//
// Mutants: the settle returning the text; the dispatched marker not read (the
// restart case reddens); the unlinked branch worded as applied; the kill switch
// ignored; a `pending` card treated as settled.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/coach_card_outcome_outbox.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';

import '../helpers/hive_test_setup.dart';

const _line = 'Queued. Tap APPLY to confirm.';
const _reply = 'Aye, Recruit. A 3-day hotel plan. $_line';

ToolIntent _hotel(String id) => ToolIntent(
      id: id,
      type: 'generate_hotel_workout',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: '3-day hotel plan',
      createdAt: DateTime.now(),
    );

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

  void cacheHotel(String id) => HotelWorkoutPlanner.instance.cache(
        id,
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

  String shown(List<ToolIntentRef> refs, List<ToolIntent> live) =>
      settledReplyText(text: _reply, refs: refs, liveIntents: live);

  const ref = ToolIntentRef(id: 'q1', type: 'generate_hotel_workout');

  test('a card still waiting for APPLY: the sentence is true and stays', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(pendingToolIntentsProvider.notifier).addIntents([_hotel('q1')]);
    expect(shown([ref], c.read(pendingToolIntentsProvider)), _reply);
  });

  test('APPLY settles the sentence to Applied. (real dispatcher)', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(pendingToolIntentsProvider.notifier);
    n.addIntents([_hotel('q1')]);
    cacheHotel('q1');
    final result = await n.confirm('q1');
    expect(result.success, isTrue);
    expect(shown([ref], c.read(pendingToolIntentsProvider)),
        'Aye, Recruit. A 3-day hotel plan. Applied.');
    expect(HiveService.instance.coachBox.get(dispatchedMarkerKey('q1')),
        isNotNull);
  });

  test('DISMISS settles it to Dismissed.', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(pendingToolIntentsProvider.notifier);
    n.addIntents([_hotel('q1')]);
    n.reject('q1');
    expect(shown([ref], c.read(pendingToolIntentsProvider)),
        'Aye, Recruit. A 3-day hotel plan. Dismissed.');
  });

  test('an app restart (a fresh container, the markers kept) still says '
      'Applied.', () async {
    final c1 = ProviderContainer();
    final n = c1.read(pendingToolIntentsProvider.notifier);
    n.addIntents([_hotel('q1')]);
    cacheHotel('q1');
    await n.confirm('q1');
    c1.dispose();
    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    expect(c2.read(pendingToolIntentsProvider), isEmpty);
    expect(shown([ref], c2.read(pendingToolIntentsProvider)),
        'Aye, Recruit. A 3-day hotel plan. Applied.');
  });

  test('the sign-out: the box is wiped and the row restored from the cloud, '
      'so no link and no marker: the card is gone, said so', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(pendingToolIntentsProvider.notifier);
    n.addIntents([_hotel('q1')]);
    cacheHotel('q1');
    await n.confirm('q1');
    await HiveService.instance.coachBox.clear();
    final fresh = ProviderContainer();
    addTearDown(fresh.dispose);
    // a restored row carries no link
    expect(shown(const [], fresh.read(pendingToolIntentsProvider)),
        'Aye, Recruit. A 3-day hotel plan. That card is no longer open.');
  });

  test('a link whose card is not in state and left no marker reads '
      'Not applied.', () {
    expect(shown([ref], const []),
        'Aye, Recruit. A 3-day hotel plan. Not applied.');
  });

  test('the kill switch returns the text unchanged', () async {
    await HiveService.instance.configBox.put(kDisableQueuedLineSettleKey, true);
    expect(shown(const [], const []), _reply);
    expect(shown([ref], const []), _reply);
  });

  // Diagnose 9d2c7f: the founder's own reproduction (web, 2026-12-08). The
  // model worded the sentence itself; the row restored after a sign-in carries
  // the cloud's recorded outcome.
  test('a self-worded queued sentence restored with outcome applied reads '
      'Applied.; while its card waits it stays', () {
    const said = 'Queued. Tap APPLY on the card to log the curd and whey.';
    const restored = ToolIntentRef(
        id: '711504f4-d7a1-4643-88b0-319954a7fe2a',
        type: 'log_meal_by_text',
        outcome: 'applied');
    expect(
        settledReplyText(text: said, refs: [restored], liveIntents: const []),
        'Applied.');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(pendingToolIntentsProvider.notifier).addIntents([_hotel('q1')]);
    expect(
        settledReplyText(
            text: said,
            refs: [ref],
            liveIntents: c.read(pendingToolIntentsProvider)),
        said);
  });

  // Diagnose a4d6f1 (founder web check 2026-12-09): "log 1 egg" got "Queued. Tap
  // APPLY to log it." with NO card made. A fresh reply that links no card says
  // so; an old one stays the neutral "no longer open".
  group('a "Queued" reply that made no card (a4d6f1)', () {
    final now = DateTime(2026, 12, 9, 10, 40);
    String shownAt(DateTime? repliedAt, {List<ToolIntentRef> refs = const []}) =>
        settledReplyText(
          text: 'Queued. Tap APPLY to log it.',
          refs: refs,
          liveIntents: const [],
          repliedAt: repliedAt,
          clock: () => now,
        );

    test('a UTC stamp against a local clock is compared as instants', () {
      // The stored `created_at` is a UTC `Z` instant; the live clock is local.
      final nowUtc = DateTime.utc(2026, 12, 9, 5, 10);
      final nowLocal = nowUtc.toLocal();
      String at(DateTime stamp) => settledReplyText(
            text: 'Queued. Tap APPLY to log it.',
            refs: const [],
            liveIntents: const [],
            repliedAt: stamp,
            clock: () => nowLocal,
          );
      expect(at(nowUtc.subtract(const Duration(minutes: 5))),
          kQueuedSettledUnbacked);
      expect(at(nowUtc.subtract(const Duration(hours: 2))),
          kQueuedSettledNoCard);
    });

    test('a reply restored from the cloud with its card link keeps the card '
        'words, never the honest line (OI-663 restore)', () {
      // A cloud row whose queued element carries an intent_id and no outcome.
      final restored = coachRestoredCardLink([
        {
          'name': 'logMealByText',
          'status': 'queued',
          'intent_id': '711504f4-d7a1-4643-88b0-319954a7fe2a',
          'intent_type': 'log_meal_by_text',
        },
      ]);
      final refs = ToolIntentRef.parseList(restored['tool_intents']);
      expect(refs, hasLength(1));
      expect(
          settledReplyText(
            text: 'Queued. Tap APPLY to log it.',
            refs: refs,
            liveIntents: const [],
            repliedAt: now.subtract(const Duration(minutes: 5)),
            clock: () => now,
          ),
          kQueuedSettledNoCard);
    });

    test('the words (literal: a copy change is a decision, not a refactor)', () {
      expect(kQueuedSettledUnbacked,
          "I couldn't queue that. Please say it again.");
      expect(kQueuedSettledUnbacked, isNot(kQueuedSettledNoCard));
    });

    test('a fresh reply with no card reads the honest line', () {
      expect(shownAt(now.subtract(const Duration(seconds: 30))),
          kQueuedSettledUnbacked);
      expect(shownAt(now), kQueuedSettledUnbacked);
      expect(shownAt(now.subtract(const Duration(minutes: 59))),
          kQueuedSettledUnbacked);
    });

    test('an hour or older, a future stamp or no stamp keeps the neutral '
        'line', () {
      expect(shownAt(now.subtract(kToolIntentTtl)), kQueuedSettledNoCard);
      expect(shownAt(now.subtract(const Duration(hours: 5))),
          kQueuedSettledNoCard);
      expect(shownAt(now.add(const Duration(minutes: 1))),
          kQueuedSettledNoCard);
      expect(shownAt(null), kQueuedSettledNoCard);
    });

    test('a reply that links a card never reads the honest line', () {
      const applied = ToolIntentRef(
          id: '711504f4-d7a1-4643-88b0-319954a7fe2a',
          type: 'log_meal_by_text',
          outcome: 'applied');
      expect(shownAt(now.subtract(const Duration(seconds: 30)), refs: [applied]),
          'Applied.');
    });

    test('a self-worded sentence and a reply with no queued sentence', () {
      expect(
          settledReplyText(
            text: 'Aye. Queued. Tap APPLY on the card to log the egg.',
            refs: const [],
            liveIntents: const [],
            repliedAt: now,
            clock: () => now,
          ),
          'Aye. $kQueuedSettledUnbacked');
      expect(
          settledReplyText(
            text: 'Logged your set.',
            refs: const [],
            liveIntents: const [],
            repliedAt: now,
            clock: () => now,
          ),
          'Logged your set.');
    });

    test('the kill switch returns the text unchanged', () async {
      await HiveService.instance.configBox.put(kDisableQueuedLineSettleKey, true);
      expect(shownAt(now), 'Queued. Tap APPLY to log it.');
    });
  });

  test('a reply with no prescribed sentence never reads the box', () {
    expect(
        settledReplyText(
            text: 'Logged your set.', refs: [ref], liveIntents: const []),
        'Logged your set.');
  });
}
