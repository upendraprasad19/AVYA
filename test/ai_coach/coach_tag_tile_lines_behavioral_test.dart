// BEHAVIORAL TEST, OI-664 (diagnose c3e664): the legacy tag-card and
// completion-tile sentences of a coach reply are worded from their card's
// state, through the REAL send methods, the real card providers, real Hive and
// `settledReplyText`.
//
// Writers: SendMessageNotifier (the reply bubble's `replyKey`, the expected
//   set), PendingLogActionsNotifier.addActions (a card's `replyKey`, the
//   covered set), WorkoutDraftNotifier (the draft's and the held draft's key),
//   CompletionPromptStore (the tile row).
// Readers: coachTagLiveFor + settledReplyText (the bubble's text).
//
// Mutants: the `finally` removal dropped; the early expected add dropped; a
// card's key not set; the draft's key dropped by copyWith; the held key not
// emitted; the covered note dropped; the unfiltered list replaced by the
// not-dismissed one.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/ai_service.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/completion_prompt_store.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_ask.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_tag_live.dart';
import 'package:icanbefitter/features/ai_coach/services/queued_line_settlement.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';

const _user = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
const _skip = 'Queued. It logs in 5 seconds unless you tap SKIP.';
const _confirm = 'Queued. Tap CONFIRM to log it.';
const _tile = 'Tap Complete workout on the tile below to finish today.';

class _Ai implements AiService {
  final calls = <Completer<AiChatResponse>>[];

  @override
  Future<AiChatResponse> chat(String message, Map<String, dynamic> context,
      {List<Map<String, dynamic>>? history,
      String? clientKey,
      bool clientRetry = false,
      CoachCallBudget? budget}) {
    final c = Completer<AiChatResponse>();
    calls.add(c);
    return c.future;
  }

  @override
  Future<AiChatResponse> chatWithMedia(String message, String mediaUrl,
      String mediaType, Map<String, dynamic> context,
      {String? clientKey, CoachCallBudget? budget}) {
    final c = Completer<AiChatResponse>();
    calls.add(c);
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProSub implements SubscriptionService {
  @override
  bool isPro() => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _water([int ml = 500]) => {
      'action': 'log_water',
      'data': <String, dynamic>{'ml': ml},
    };

Map<String, dynamic> _draft(String name) => {
      'action': 'confirm_workout_log',
      'data': <String, dynamic>{
        'exercises': [
          <String, dynamic>{
            'name': name,
            'logging_type': 'weight_reps',
            'sets': [
              <String, dynamic>{'weight_kg': 40, 'reps': 8},
            ],
          },
        ],
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('coach_tag_tile_lines');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tempDir.path,
    );
    Hive.init(tempDir.path);
    GuardedBox.testBypassOwnership = true;
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.closeAll();
    for (final name in [
      HiveService.workoutBoxName,
      HiveService.coachBoxName,
      HiveService.configBoxName,
      HiveService.migrationBoxName,
      'workoutBox_aaaaaaaa',
      'coachBox_aaaaaaaa',
    ]) {
      if (Hive.isBoxOpen(name)) await Hive.box(name).close();
      try {
        await Hive.deleteBoxFromDisk(name);
      } catch (_) {}
    }
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    if (!Hive.isBoxOpen(HiveService.exerciseBoxName)) {
      await Hive.openBox(HiveService.exerciseBoxName);
    }
    HiveService.instance.markInitializedForTests();
    await HiveUserSession.openForUser(_user);
    SyncService.pausedForSimulation = true;
    CoachInteractionRepository.clearInFlight();
    SendMessageNotifier.refreshSessionOverride = null;
  });

  tearDown(() async {
    SendMessageNotifier.refreshSessionOverride = null;
    SyncService.pausedForSimulation = false;
    await HiveUserSession.closeAll();
  });

  late _Ai ai;

  ProviderContainer container() {
    ai = _Ai();
    final c = ProviderContainer(overrides: [
      authStateProvider.overrideWith((ref) => const Stream.empty()),
      authUserIdTokenProvider.overrideWithValue(_user),
      aiServiceProvider.overrideWithValue(ai),
      subscriptionServiceProvider.overrideWithValue(_ProSub()),
    ]);
    addTearDown(c.dispose);
    for (final sub in [
      c.listen(chatHistoryProvider, (_, _) {}),
      c.listen(messageLimitProvider, (_, _) {}),
      c.listen(sendMessageProvider, (_, _) {}),
      c.listen(pendingLogActionsProvider, (_, _) {}),
      c.listen(workoutDraftProvider, (_, _) {}),
      c.listen(coachTagExpectedProvider, (_, _) {}),
      c.listen(coachTagCoveredProvider, (_, _) {}),
    ]) {
      addTearDown(sub.close);
    }
    return c;
  }

  Future<void> untilCalls(int n) async {
    for (var i = 0; i < 300 && ai.calls.length < n; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(ai.calls.length, n, reason: 'the model call was reached');
  }

  Future<void> settleLimit(ProviderContainer c, int before) async {
    for (var i = 0; i < 200 && c.read(messageLimitProvider) == before; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  String onlyChatKey() => HiveService.instance.coachBox.keys
      .whereType<String>()
      .singleWhere((k) => RegExp(r'^coach_[0-9]+$').hasMatch(k));

  /// The bubble text through the chat area's own function (`coachBubbleText`).
  String shown(ProviderContainer c, ChatMessage m, {DateTime Function()? clock}) =>
      coachBubbleText(
        message: m,
        intents: c.read(pendingToolIntentsProvider),
        expected: c.read(coachTagExpectedProvider),
        covered: c.read(coachTagCoveredProvider),
        actions: c.read(pendingLogActionsProvider),
        draft: c.read(workoutDraftProvider),
        clock: clock,
      );

  ChatMessage reply(ProviderContainer c) =>
      c.read(chatHistoryProvider).lastWhere((m) => !m.isUser && !m.isLoading);

  Future<void> sendAndAnswer(ProviderContainer c, AiChatResponse r) async {
    final before = c.read(messageLimitProvider);
    final f = c.read(sendMessageProvider.notifier).send('log it');
    await untilCalls(1);
    ai.calls.single.complete(r);
    await f;
    await settleLimit(c, before);
  }

  group('a water tag card', () {
    test('live while its card is open; logged or skipped reads the neutral word at once',
        () async {
      for (final end in ['logged', 'dismissed']) {
        final c = container();
        await sendAndAnswer(
            c,
            AiChatResponse(
                reply: 'Water, 500 ml. $_skip',
                modelUsed: 't',
                tokensUsed: 0,
                actions: [_water()]));
        final key = onlyChatKey();
        final m = reply(c);
        expect(m.replyKey, key, reason: 'the live bubble carries the turn key');
        final card = c.read(pendingLogActionsProvider).single;
        expect(card.replyKey, key, reason: 'the card is linked to its reply');
        expect(c.read(coachTagExpectedProvider), isEmpty,
            reason: 'the finally removed the expected key');
        expect(shown(c, m), coachButtonWords(m.text),
            reason: 'card open: kept, with the buttons\' names of now');

        final n = c.read(pendingLogActionsProvider.notifier);
        end == 'logged' ? n.markLogged(card.id) : n.dismiss(card.id);
        expect(shown(c, m), 'Water, 500 ml. $kQueuedSettledNoCard',
            reason: '$end, card still in the list');
        n.removeSettled();
        expect(shown(c, m), 'Water, 500 ml. $kQueuedSettledNoCard');
        c.dispose();
        await HiveUserSession.closeAll();
        await Hive.deleteBoxFromDisk('coachBox_aaaaaaaa');
        await HiveUserSession.openForUser(_user);
      }
    });

    test('the first frame of the reply: the key is expected and no card exists yet',
        () async {
      final c = container();
      final seen = <String>[];
      c.listen(chatHistoryProvider, (_, next) {
        final last = next.last;
        if (last.isUser || last.isLoading || last.replyKey == null) return;
        seen.add('expected=${c.read(coachTagExpectedProvider).contains(last.replyKey)}'
            ' cards=${c.read(pendingLogActionsProvider).length}'
            ' text=${shown(c, last)}');
      });
      await sendAndAnswer(
          c,
          AiChatResponse(
              reply: _confirm, modelUsed: 't', tokensUsed: 0, actions: [_water()]));
      expect(seen, isNotEmpty);
      expect(seen.first, 'expected=true cards=0 text=${coachButtonWords(_confirm)}',
          reason: 'never worded closed between the bubble and its card');
      expect(c.read(coachTagExpectedProvider), isEmpty);
    });

    test('a reply whose tag makes no card (water above 5000 ml) reads the neutral word',
        () async {
      final c = container();
      await sendAndAnswer(
          c,
          AiChatResponse(
              reply: _skip, modelUsed: 't', tokensUsed: 0, actions: [_water(9000)]));
      expect(c.read(pendingLogActionsProvider), isEmpty);
      expect(c.read(coachTagExpectedProvider), isEmpty);
      expect(shown(c, reply(c)), kQueuedSettledNoCard,
          reason: 'a FRESH reply with no refs is not worded "couldn\'t queue"');
    });

    test('a reply with no tag action never becomes expected', () async {
      final c = container();
      final everExpected = <bool>[];
      c.listen(coachTagExpectedProvider, (_, next) => everExpected.add(next.isNotEmpty));
      await sendAndAnswer(
          c, const AiChatResponse(reply: 'Aye.', modelUsed: 't', tokensUsed: 0));
      expect(everExpected.where((e) => e), isEmpty);
    });
  });

  group('every exit removes the expected key', () {
    test('a throw after the bubble (the stored-reply write fails)', () async {
      final c = container();
      var closed = false;
      c.listen(chatHistoryProvider, (_, next) {
        final last = next.last;
        if (closed || last.isUser || last.isLoading || last.replyKey == null) {
          return;
        }
        closed = true;
        expect(c.read(coachTagExpectedProvider), isNotEmpty);
        // The reply's own write (and the error write after it) now throws.
        unawaited(HiveService.instance.coachBox.close());
      });
      final f = c.read(sendMessageProvider.notifier).send('log it');
      await untilCalls(1);
      ai.calls.single.complete(AiChatResponse(
          reply: _skip, modelUsed: 't', tokensUsed: 0, actions: [_water()]));
      try {
        await f;
      } catch (_) {
        // The error path's own write throws too; the finally still ran.
      }
      expect(closed, isTrue);
      expect(c.read(coachTagExpectedProvider), isEmpty);
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(_user);
    });

    test('the auth re-send: the second answer\'s card is linked, the key removed',
        () async {
      SendMessageNotifier.refreshSessionOverride = () async {};
      final c = container();
      final before = c.read(messageLimitProvider);
      final f = c.read(sendMessageProvider.notifier).send('log it');
      await untilCalls(1);
      ai.calls[0].completeError(Exception('401 unauthorized'));
      await untilCalls(2);
      ai.calls[1].complete(AiChatResponse(
          reply: _skip, modelUsed: 't', tokensUsed: 0, actions: [_water()]));
      await f;
      await settleLimit(c, before);
      final key = onlyChatKey();
      expect(reply(c).replyKey, key);
      expect(c.read(pendingLogActionsProvider).single.replyKey, key);
      expect(c.read(coachTagExpectedProvider), isEmpty);
      expect(shown(c, reply(c)), coachButtonWords(_skip));
    });

    test('the auth re-send that fails after its bubble', () async {
      SendMessageNotifier.refreshSessionOverride = () async {};
      final c = container();
      var closed = false;
      c.listen(chatHistoryProvider, (_, next) {
        final last = next.last;
        if (closed || last.isUser || last.isLoading || last.replyKey == null) {
          return;
        }
        closed = true;
        unawaited(HiveService.instance.coachBox.close());
      });
      final f = c.read(sendMessageProvider.notifier).send('log it');
      await untilCalls(1);
      ai.calls[0].completeError(Exception('401 unauthorized'));
      await untilCalls(2);
      ai.calls[1].complete(AiChatResponse(
          reply: _skip, modelUsed: 't', tokensUsed: 0, actions: [_water()]));
      try {
        await f;
      } catch (_) {}
      expect(closed, isTrue);
      expect(c.read(coachTagExpectedProvider), isEmpty);
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(_user);
    });

    test('the photo path links its card too', () async {
      final c = container();
      final f = c.read(sendMessageProvider.notifier).sendWithMedia('my bottle',
          mediaUrl: 'https://x.supabase.co/storage/v1/object/chat-media/u/a.jpg');
      await untilCalls(1);
      ai.calls.single.complete(AiChatResponse(
          reply: _skip, modelUsed: 't', tokensUsed: 0, actions: [_water()]));
      await f;
      final key = onlyChatKey();
      expect(reply(c).replyKey, key);
      expect(c.read(pendingLogActionsProvider).single.replyKey, key);
      expect(c.read(coachTagExpectedProvider), isEmpty);
    });
  });

  group('the workout draft', () {
    test('the draft carries its reply key and keeps it across a submit start and an edit',
        () async {
      final c = container();
      await sendAndAnswer(
          c,
          AiChatResponse(
              reply: _confirm,
              modelUsed: 't',
              tokensUsed: 0,
              actions: [_draft('Bench Press')]));
      final key = onlyChatKey();
      final n = c.read(workoutDraftProvider.notifier);
      var d = c.read(workoutDraftProvider)!;
      expect(d.replyKey, key);
      expect(shown(c, reply(c)), coachButtonWords(_confirm));
      expect(n.beginSubmit(d.id, DateTime.now()), isNotNull);
      d = c.read(workoutDraftProvider)!;
      expect(d.isSubmitting, isTrue);
      expect(d.replyKey, key, reason: 'copyWith keeps the key');
      expect(shown(c, reply(c)), coachButtonWords(_confirm), reason: 'still live mid-submit');
    });

    test('a held draft keeps its own reply live; the first reply stays live too',
        () async {
      final c = container();
      final n = c.read(workoutDraftProvider.notifier);
      n.setDraft(_draft('Bench Press')['data'] as Map<String, dynamic>,
          replyKey: 'coach_1');
      final first = c.read(workoutDraftProvider)!;
      n.beginSubmit(first.id, DateTime.now()); // touched: the next one is held
      n.setDraft(_draft('Squat')['data'] as Map<String, dynamic>,
          replyKey: 'coach_2');
      final d = c.read(workoutDraftProvider)!;
      expect(d.replyKey, 'coach_1');
      expect(d.hasHeldDraft, isTrue);
      expect(d.heldReplyKey, 'coach_2', reason: 'the held key is STATE');
      bool live(String k) => coachTagLiveFor(
          replyKey: k,
          expected: const {},
          covered: const {},
          actions: const [],
          draft: c.read(workoutDraftProvider),
          typedLive: () => false,
          now: nowWall());
      expect(live('coach_1'), isTrue);
      expect(live('coach_2'), isTrue);
      expect(live('coach_3'), isFalse);
      // A later card replaces the held one: the replaced reply closes.
      n.setDraft(_draft('Row')['data'] as Map<String, dynamic>,
          replyKey: 'coach_3');
      expect(live('coach_2'), isFalse);
      expect(live('coach_3'), isTrue);
    });

    test('a held card PROMOTED after a discard keeps its own reply key '
        '(B-pass d4bdf2a91 finding 2)', () async {
      final c = container();
      final n = c.read(workoutDraftProvider.notifier);
      n.setDraft(_draft('Bench Press')['data'] as Map<String, dynamic>,
          replyKey: 'coach_1');
      n.beginSubmit(c.read(workoutDraftProvider)!.id, DateTime.now());
      n.setDraft(_draft('Squat')['data'] as Map<String, dynamic>,
          replyKey: 'coach_2');
      n.discard();
      final d = c.read(workoutDraftProvider)!;
      expect(d.exercises.single.name, 'Squat');
      expect(d.replyKey, 'coach_2',
          reason: 'the promoted card is the second reply\'s card');
      expect(d.heldReplyKey, isNull);
      bool live(String k) => coachTagLiveFor(
          replyKey: k,
          expected: const {},
          covered: const {},
          actions: const [],
          draft: d,
          typedLive: () => false,
          now: nowWall());
      expect(live('coach_2'), isTrue);
      expect(live('coach_1'), isFalse);
    });
  });

  group('coachTagLiveFor: the draft card\'s status', () {
    test('a saved card is closed; a failed or partly saved card stays live', () {
      bool live(DraftCardStatus status) => coachTagLiveFor(
          replyKey: 'k',
          expected: const {},
          covered: const {},
          actions: const [],
          draft: WorkoutDraft(
              id: 'd',
              exercises: const [],
              date: DateTime(2026, 12, 17),
              status: status,
              replyKey: 'k'),
          typedLive: () => false,
          now: nowWall());
      for (final s in DraftCardStatus.values) {
        expect(live(s), !isSavedDraftStatus(s), reason: '$s');
      }
      expect(live(DraftCardStatus.pending), isTrue);
      expect(live(DraftCardStatus.noneSaved), isTrue);
      expect(live(DraftCardStatus.partial), isTrue);
      expect(live(DraftCardStatus.saved), isFalse);
    });
  });

  group('a tag action covered by a typed card', () {
    // A typed meal card covers the legacy food tag of the same response
    // (`typedLogCoverage`: foodCovered).
    ToolIntent mealCard() => ToolIntent(
          id: 'i1',
          type: 'log_meal_by_text',
          payload: const <String, dynamic>{'text': 'dal and rice'},
          confirmationClass: ConfirmationClass.trivial,
          previewSummary: 'dal and rice',
          createdAt: DateTime.now(),
        );
    const foodTag = <String, dynamic>{
      'action': 'log_food',
      'data': <String, dynamic>{
        'name': 'dal and rice',
        'calories_estimate': 420,
      },
    };

    test('covered + typed card live: kept; typed card gone: closed', () async {
      final c = container();
      await sendAndAnswer(
          c,
          AiChatResponse(
              reply: _confirm,
              modelUsed: 't',
              tokensUsed: 0,
              actions: const [foodTag],
              toolIntents: [mealCard()]));
      final key = onlyChatKey();
      expect(c.read(pendingLogActionsProvider), isEmpty,
          reason: 'the food tag is suppressed: the typed card covers it');
      expect(c.read(coachTagCoveredProvider), {key});
      final m = reply(c);
      expect(shown(c, m), coachButtonWords(_confirm), reason: 'the typed card is live');
      c.read(pendingToolIntentsProvider.notifier).retractPending(['i1']);
      expect(shown(c, m), kQueuedSettledNoCard);
    });

    test('NOT covered: a live typed card does not keep a logged water line',
        () async {
      final c = container();
      await sendAndAnswer(
          c,
          AiChatResponse(
              reply: 'Water too. $_skip',
              modelUsed: 't',
              tokensUsed: 0,
              actions: [_water()],
              toolIntents: [mealCard()]));
      expect(c.read(coachTagCoveredProvider), isEmpty);
      final m = reply(c);
      expect(shown(c, m), coachButtonWords(m.text));
      final card = c.read(pendingLogActionsProvider).single;
      c.read(pendingLogActionsProvider.notifier).markLogged(card.id);
      expect(shown(c, m), 'Water too. $kQueuedSettledNoCard',
          reason: 'the typed card is still live, but it does not cover the water');
    });
  });

  group('after a restart', () {
    test('a rebuilt bubble carries the key and the turn time, and reads the neutral word',
        () async {
      final c = container();
      await sendAndAnswer(
          c,
          AiChatResponse(
              reply: _skip, modelUsed: 't', tokensUsed: 0, actions: [_water()]));
      final key = onlyChatKey();
      c.dispose();
      final c2 = container(); // fresh providers: no card, no expected key
      final m = c2.read(chatHistoryProvider).lastWhere((m) => !m.isUser);
      expect(m.replyKey, key);
      expect(m.turnAt, isNotNull);
      expect(m.timestamp.difference(m.turnAt!), const Duration(seconds: 1),
          reason: 'turnAt is the row time without the +1 s sort offset');
      expect(shown(c2, m), kQueuedSettledNoCard);
    });
  });

  group('the key sets', () {
    test('a new set on every change, capped, cleared on an auth change', () {
      String token = _user;
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => token),
      ]);
      addTearDown(c.dispose);
      final states = <Set<String>>[];
      c.listen(coachTagExpectedProvider, (_, next) => states.add(next));
      final n = c.read(coachTagExpectedProvider.notifier);
      n.add('a');
      n.add('a');
      n.add('b');
      n.remove('a');
      n.remove('zzz');
      expect(states.map((s) => s.join(',')).toList(), ['a', 'a,b', 'b']);
      expect(identical(states[0], states[1]), isFalse);
      for (var i = 0; i < CoachTagKeysNotifier.maxKeys + 10; i++) {
        n.add('k$i');
      }
      expect(c.read(coachTagExpectedProvider).length, CoachTagKeysNotifier.maxKeys);
      expect(c.read(coachTagExpectedProvider).contains('b'), isFalse,
          reason: 'the oldest key leaves first');
      token = 'bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee';
      c.invalidate(authUserIdTokenProvider);
      expect(c.read(coachTagExpectedProvider), isEmpty);
    });
  });

  group('coachTagLiveFor: a stale food card', () {
    test('a food card past its hour is closed', () {
      final old = PendingLogAction(
        id: 'f1',
        type: LogActionType.food,
        data: const <String, dynamic>{},
        displayText: 'dal',
        createdAt: nowWall().subtract(const Duration(hours: 2)),
      )..replyKey = 'k';
      final fresh = PendingLogAction(
        id: 'f2',
        type: LogActionType.food,
        data: const <String, dynamic>{},
        displayText: 'dal',
      )..replyKey = 'k2';
      bool live(String k) => coachTagLiveFor(
          replyKey: k,
          expected: const {},
          covered: const {},
          actions: [old, fresh],
          draft: null,
          typedLive: () => false,
          now: nowWall());
      expect(old.isStaleFood(nowWall()), isTrue);
      expect(live('k'), isFalse);
      expect(live('k2'), isTrue);
      expect(
          coachTagLiveFor(
              replyKey: null,
              expected: const {'k'},
              covered: const {},
              actions: [fresh],
              draft: null,
              typedLive: () => true,
              now: nowWall()),
          isFalse,
          reason: 'a bubble with no key (a restored cloud reply) is never live');
    });
  });

  group('the completion tile, through real Hive', () {
    final today = istTodayStr();

    Future<ChatMessage> tileReply(ProviderContainer c) async {
      await sendAndAnswer(
          c, const AiChatResponse(reply: _tile, modelUsed: 't', tokensUsed: 0));
      return reply(c);
    }

    test('open tile: kept; resolved: the tile word; a reshow flips it back',
        () async {
      final c = container();
      final m = await tileReply(c);
      await CompletionPromptStore.instance.write(
          dateStr: today, plannedCount: 5, loggedCount: 2, reshow: true);
      expect(shown(c, m), _tile);
      await CompletionPromptStore.instance.resolve(today);
      expect(shown(c, m), kQueuedSettledNoTile);
      await CompletionPromptStore.instance.write(
          dateStr: today, plannedCount: 5, loggedCount: 3, reshow: true);
      expect(shown(c, m), _tile);
    });

    test('no tile row: kept for two minutes, then the tile word; never "couldn\'t queue"',
        () async {
      final c = container();
      final m = await tileReply(c);
      expect(shown(c, m), _tile);
      expect(
          shown(c, m,
              clock: () => m.timestamp.add(const Duration(minutes: 3))),
          kQueuedSettledNoTile);
    });

    test('an OLD resolved row of today does not close a fresh reply', () async {
      await CompletionPromptStore.instance.write(
          dateStr: today, plannedCount: 5, loggedCount: 2, reshow: true);
      await CompletionPromptStore.instance.resolve(today);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final c = container();
      final m = await tileReply(c);
      expect(shown(c, m), _tile, reason: 'inside the grace');
      expect(
          shown(c, m,
              clock: () => m.timestamp.add(const Duration(minutes: 3))),
          kQueuedSettledNoTile);
    });

    test('a rebuilt bubble finds its own tile by the TURN time, not the +1 s sort time',
        () async {
      final c = container();
      await sendAndAnswer(
          c, const AiChatResponse(reply: _tile, modelUsed: 't', tokensUsed: 0));
      final key = onlyChatKey();
      final turn = DateTime.parse(
          (HiveService.instance.coachBox.get(key) as Map)['created_at'] as String);
      // The tile of a fast turn: written half a second after the turn began.
      await HiveService.instance.coachBox
          .put(CompletionPromptStore.keyFor(istDateStr(turn)), {
        'kind': 'completion_prompt',
        'date': istDateStr(turn),
        'planned_count': 5,
        'logged_count': 2,
        'created_at': turn
            .add(const Duration(milliseconds: 500))
            .toUtc()
            .toIso8601String(),
        'resolved_at': null,
      });
      c.dispose();
      final c2 = container();
      final m = c2
          .read(chatHistoryProvider)
          .lastWhere((m) => !m.isUser && m.kind == null);
      expect(m.turnAt, isNotNull);
      // The bubble is read later the SAME IST day (a tile closes with its
      // day). Half an hour later, unless the suite runs in the last half hour
      // before IST midnight: then at the turn's own instant, which is always
      // its own day (B-pass 66519a1c2 finding 5: "one second later" still
      // crossed midnight in the day's last second). This test read "no
      // longer open" every night from 23:30 (seen red on CI and locally,
      // 2026-12-17 23:48 IST).
      final halfHour = turn.add(const Duration(minutes: 30));
      final later = istDateStr(halfHour) == istDateStr(turn) ? halfHour : turn;
      expect(shown(c2, m, clock: () => later), _tile,
          reason: 'an open tile of this very turn must not read "no longer open"');
    });

    test('a reply just before IST midnight finds its tile on the NEXT day\'s row '
        '(B-pass d4bdf2a91 finding 1)', () async {
      final c = container();
      // 23:59:30 IST on a fixed day = 18:29:30 UTC; the tile is stamped and
      // dated just after midnight, on the next IST day.
      final turn = DateTime.utc(2026, 12, 10, 18, 29, 30);
      final tileAt = turn.add(const Duration(seconds: 45));
      expect(istDateStr(tileAt) == istDateStr(turn), isFalse);
      await HiveService.instance.coachBox
          .put(CompletionPromptStore.keyFor(istDateStr(tileAt)), {
        'kind': 'completion_prompt',
        'date': istDateStr(tileAt),
        'planned_count': 5,
        'logged_count': 2,
        'created_at': tileAt.toIso8601String(),
        'resolved_at': null,
      });
      final m = ChatMessage(
          text: _tile, isUser: false, timestamp: turn, turnAt: turn);
      // Ten minutes on (past the grace): the tile is open, the sentence stays.
      expect(
          shown(c, m, clock: () => turn.add(const Duration(minutes: 10))), _tile);
    });

    test('a USER message that quotes a prescribed sentence is never reworded', () {
      final c = container();
      final old = DateTime.now().subtract(const Duration(days: 2));
      final m = ChatMessage(
          text: '$_tile $_skip', isUser: true, timestamp: old, turnAt: old);
      expect(shown(c, m), '$_tile $_skip');
      final coach = ChatMessage(
          text: '$_tile $_skip', isUser: false, timestamp: old, turnAt: old);
      expect(shown(c, coach), '$kQueuedSettledNoTile $kQueuedSettledNoCard');
    });

    test('one clock for both families: the tile grace follows the app clock seam '
        '(B-pass d4bdf2a91 finding 5)', () async {
      final c = container();
      final m = await tileReply(c);
      expect(shown(c, m), _tile, reason: 'no row yet, inside the grace');
      setTestClock(() => DateTime.now().add(const Duration(minutes: 5)));
      addTearDown(resetTestClock);
      expect(shown(c, m), kQueuedSettledNoTile,
          reason: 'with no clock argument the function reads nowWall');
    });

    test('chat_area.dart passes the tag fact, the turn time and the UNFILTERED cards '
        '(source, presence only)', () {
      final src =
          File('lib/features/ai_coach/screens/ai_coach/chat_area.dart')
              .readAsStringSync();
      for (final needle in const [
        'final allLogActions = ref.watch(pendingLogActionsProvider);',
        'final tagExpected = ref.watch(coachTagExpectedProvider);',
        'final tagCovered = ref.watch(coachTagCoveredProvider);',
        'final text = coachBubbleText(',
        'intents: allIntents,',
        'expected: tagExpected,',
        'covered: tagCovered,',
        'actions: allLogActions,',
        'draft: workoutDraft,',
      ]) {
        expect(needle.allMatches(src).length, 1, reason: needle);
      }
    });

    test('the kill switch returns the stored text for every family', () async {
      final c = container();
      await sendAndAnswer(
          c,
          const AiChatResponse(
              reply: '$_skip $_tile Queued. Tap APPLY to log it.',
              modelUsed: 't',
              tokensUsed: 0));
      final m = reply(c);
      DateTime later() => m.timestamp.add(const Duration(hours: 3));
      expect(shown(c, m, clock: later),
          '$kQueuedSettledNoCard $kQueuedSettledNoTile $kQueuedSettledNoCard');
      await HiveService.instance.configBox.put(kDisableQueuedLineSettleKey, true);
      expect(shown(c, m, clock: later), coachButtonWords(m.text));
    });
  });
}
