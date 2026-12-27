import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:icanbefitter/core/constants/body_measurement_sites.dart';
import 'package:icanbefitter/core/constants/body_measurement_specs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/completion_prompt_store.dart';
import 'package:icanbefitter/core/services/coach_chat_clear.dart';
import 'package:icanbefitter/features/train/services/coach_day_completion.dart';
import 'package:icanbefitter/features/train/services/workout_completion_bookkeeping.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/prediction_service.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/ai_service.dart' show AiChatResponse;
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/pg_text.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/services/coach_block.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart'
    show Proposal;
import '../copy/coach_replies.dart';
import '../copy/workout_draft_copy.dart';
import '../repositories/ai_coach_repository.dart';
import '../repositories/coach_interaction_repository.dart';
import '../services/ai_snapshot_builder.dart' show AiSnapshotBuilder;
import '../services/coach_log_for_turn.dart';
import 'coach_shown_suggestion_provider.dart';
import '../services/coach_meal_log.dart';
import '../services/conversational_log_handler.dart';
import 'pending_tool_intents_provider.dart';
import '../models/tool_intent.dart';
import '../models/tool_intent_ref.dart';

// ── Chat Message Model ───────────────────────────────────────────

/// Unit 1 (coach-completion-tap-card) — typed payload for a
/// `completion_prompt` chat row. Carries the counts the card renders ("3 of
/// 5 down") and the date it acts on. Read from the coachBox
/// `completion_prompt_<date>` row by [ChatHistoryNotifier].
class CompletionPromptData {
  /// IST date-string (`yyyy-MM-dd`) of the scheduled day this card completes.
  final String date;

  /// Total planned exercises for the day (from `schedule_<date>['exercises']`).
  final int planned;

  /// How many planned exercises already have a log today.
  final int logged;

  const CompletionPromptData({
    required this.date,
    required this.planned,
    required this.logged,
  });
}

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isLoading;
  final bool isError;
  final String? mode; // 'quick' or 'deep' for reasoning tab
  final String? mediaUrl; // URL of attached photo (Supabase Storage)
  final String? mediaType; // 'image'

  /// Unit 8 (coach-media-consent, OI-25) — raw Storage path of the attached
  /// photo (e.g. `<uid>/<ms>.jpg` in the `chat-media` bucket), captured at
  /// upload time. [mediaUrl] is a SHORT-TTL (600s) signed URL that expires
  /// long before a user decides whether to save the photo — this field is
  /// the stable handle `CoachMediaRepository.saveForLater` copies from.
  final String? mediaStoragePath;

  /// Unit 8 — true once the AI's analysis of this photo has returned
  /// (mirrors the SAME coach_* row's ai_response/pending/failed state).
  /// Gates when the save-consent chip may appear — never before analysis
  /// completes, per the founder's migration-070 design note.
  final bool mediaAnalysisComplete;

  /// Unit 8 — the user's save/decline decision for this photo, or null if
  /// undecided. Persisted in place on the coach_* row's
  /// `media_save_state` field so the chip doesn't re-prompt on rebuild.
  final String? mediaSaveState; // null | 'saved' | 'declined'

  /// Unit 1 (coach-completion-tap-card) — non-null tags this row as a
  /// special coach action tile rather than a plain user/AI turn. Currently
  /// only 'completion_prompt' (the two-button early-finish card). When set,
  /// [promptData] carries the render data and the chat area switches to the
  /// completion-prompt tile instead of a [ChatBubble].
  final String? kind;

  /// Unit 1 — render data for a `kind == 'completion_prompt'` row. Null for
  /// every ordinary chat message.
  final CompletionPromptData? promptData;
  /// Bug #19 — Identifies the original user message that produced this error
  /// bubble. When set, the chat UI shows a Retry button that re-sends this
  /// text via [SendMessageNotifier.send].
  final String? retryUserMessage;
  /// Bug #19 — Coach Hive key for the failed/pending entry. Used so the
  /// retry path can update the same row instead of creating a duplicate.
  final String? coachKey;

  /// Bug 2026-05-16 photo-analysis-500 — true when the user-side photo
  /// message failed to upload (Storage failure) or `ai-media-proxy`
  /// returned `error_type='storage'` (image upload incomplete). Drives
  /// the chat bubble's "PHOTO FAILED — Tap to retry" tile instead of
  /// the confusing broken-image icon.
  final bool mediaFailed;

  /// OI-654 — the queued cards ({id, type}) this AI reply points at, read from
  /// the row's local-only `tool_intents` (written in the same put as the reply)
  /// or taken from the live response. Empty for a user bubble, for a reply that
  /// queued nothing and for a row written before the link existed.
  final List<ToolIntentRef> toolIntents;

  /// OI-664: the turn's coach Hive key on an AI REPLY bubble (live and
  /// rebuilt), so the legacy tag cards made for that reply can be found
  /// (`coachTagLiveFor`). NOT [coachKey]: that one marks an error bubble and
  /// drives the photo-saving spinner.
  final String? replyKey;

  /// OI-664: the turn's own time on a REBUILT reply (the row's `created_at`,
  /// without the +1 s sort offset [timestamp] carries). Null on a live reply,
  /// whose [timestamp] is the reply time. The completion-tile rule compares a
  /// tile's `created_at` against it.
  final DateTime? turnAt;

  const ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isLoading = false,
    this.isError = false,
    this.mode,
    this.mediaUrl,
    this.mediaType,
    this.retryUserMessage,
    this.coachKey,
    this.mediaFailed = false,
    this.kind,
    this.promptData,
    this.mediaStoragePath,
    this.mediaAnalysisComplete = false,
    this.mediaSaveState,
    this.toolIntents = const [],
    this.replyKey,
    this.turnAt,
  });

  /// Unit 8 — returns a copy with media-consent fields overridden. Used by
  /// [ChatHistoryNotifier.updateMessageMediaState] to flip
  /// `mediaAnalysisComplete`/`mediaSaveState` on the live in-memory bubble
  /// without a full Hive rebuild (mirrors [ChatHistoryNotifier.replaceLastMessage]'s
  /// in-place list-splice style).
  ChatMessage copyWithMediaState({
    bool? mediaAnalysisComplete,
    String? mediaSaveState,
  }) {
    return ChatMessage(
      text: text,
      isUser: isUser,
      timestamp: timestamp,
      isLoading: isLoading,
      isError: isError,
      mode: mode,
      mediaUrl: mediaUrl,
      mediaType: mediaType,
      retryUserMessage: retryUserMessage,
      coachKey: coachKey,
      mediaFailed: mediaFailed,
      kind: kind,
      promptData: promptData,
      mediaStoragePath: mediaStoragePath,
      mediaAnalysisComplete: mediaAnalysisComplete ?? this.mediaAnalysisComplete,
      mediaSaveState: mediaSaveState ?? this.mediaSaveState,
      toolIntents: toolIntents,
      replyKey: replyKey,
      turnAt: turnAt,
    );
  }
}

// ── Chat History ─────────────────────────────────────────────────

/// Bug #19 — Internal carrier for a coachBox row + its Hive key, so the
/// chat history loader can attach the key to error bubbles for Retry.
class _CoachEntry {
  final String key;
  final String createdAt;
  final Map<String, dynamic> data;
  const _CoachEntry({
    required this.key,
    required this.createdAt,
    required this.data,
  });
}

class ChatHistoryNotifier extends Notifier<List<ChatMessage>> {
  @override
  List<ChatMessage> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return <ChatMessage>[];
    final coachBox = HiveService.instance.coachBox;
    final messages = <ChatMessage>[];

    // Bug #19 — also capture the Hive key alongside the value so we can
    // surface failed/pending entries with their key (needed for the Retry
    // button to update the right row instead of inserting a duplicate).
    final entries = <_CoachEntry>[];
    // OI-479 — "Clear conversation" hides every row created at or before the
    // marker (read ONCE per build). Today's unresolved completion tile is
    // exempt (D3); it still goes once the day is completed or resolved.
    final clearedAt = CoachChatClear.clearedAt();
    for (final key in coachBox.keys) {
      final raw = coachBox.get(key);
      if (raw is! Map) continue;
      // The coaching_notes singleton key is not a chat row.
      if (key.toString() == 'coaching_notes') continue;
      final interaction = Map<String, dynamic>.from(raw);
      // Unit 1 (coach-completion-tap-card) — kind-tagged action rows
      // (currently only 'completion_prompt') are NOT ordinary user/AI turns.
      // They carry no user_message / ai_response and MUST NOT be rendered as
      // a chat bubble. A collapsed 'completion_prompt' row is still an entry
      // so it can sort into place — but it's rendered by the dedicated branch
      // in the render loop below. Skip a RESOLVED prompt entirely (the user
      // already tapped [Log more] / [Complete workout]).
      final kind = interaction['kind'] as String?;
      if (kind == 'completion_prompt' && interaction['resolved_at'] != null) {
        continue;
      }
      // Coach workout parity 1b (OI-490, decision F): a prompt for a day
      // before IST today is inert (`CoachDayCompletion.completeOnTap` refuses
      // it), so it is not rendered. A pure FILTER: build never writes; the
      // stale row is resolved by `CompletionPromptStore.write`'s sweep.
      if (kind == 'completion_prompt' &&
          ((interaction['date'] as String?) ?? '').compareTo(istTodayStr()) <
              0) {
        continue;
      }
      if (kind != 'completion_prompt' &&
          CoachChatClear.isHiddenByClear(interaction, clearedAt)) {
        continue;
      }
      final createdAt = interaction['created_at'] as String? ?? '';
      entries.add(_CoachEntry(
        key: key.toString(),
        createdAt: createdAt,
        data: interaction,
      ));
    }

    entries.sort((a, b) => a.createdAt.compareTo(b.createdAt));

    for (final entry in entries) {
      final interaction = entry.data;

      // Unit 1 (coach-completion-tap-card) — an UNRESOLVED completion-prompt
      // row (resolved rows were already filtered out above) renders as a
      // dedicated two-button coach tile, NOT as a user/AI bubble. Emit a
      // typed ChatMessage(kind, promptData) and continue — never let its
      // (absent) user_message / ai_response fall through to the turn parser.
      if (interaction['kind'] == 'completion_prompt') {
        final promptCreatedAt =
            DateTime.tryParse(entry.createdAt) ?? DateTime.now();
        messages.add(ChatMessage(
          text: '',
          isUser: false,
          timestamp: promptCreatedAt,
          kind: 'completion_prompt',
          promptData: CompletionPromptData(
            date: (interaction['date'] as String?) ?? '',
            planned: (interaction['planned_count'] as num?)?.toInt() ?? 0,
            logged: (interaction['logged_count'] as num?)?.toInt() ?? 0,
          ),
        ));
        continue;
      }

      // A2c (2026-09-21), corrected A2d (same day, review round on A2c) — a
      // restored row from a non-chat ANALYSIS channel (food_text_analysis /
      // scan_meal / cart_auditor / weekly_report / app_event) must never
      // render as a chat bubble — _restoreCoachInteractions (sync_coach.dart)
      // pulls ALL ai_coach_interactions rows with no channel filter of its
      // own. A2c's first cut reused recentHistoryExchanges' coachChatChannels
      // ALLOWLIST here too, which silently dropped every legitimate
      // proactive/paywall channel outside {'app','chat','in_app_orphan'} —
      // see CoachInteractionRepository.nonChatAnalysisChannels for the
      // corrected DENYLIST and why. A null channel means a local coach write,
      // always chat.
      final channel = interaction['channel'] as String?;
      if (channel != null &&
          CoachInteractionRepository.nonChatAnalysisChannels.contains(channel)) {
        continue;
      }

      final userMsg = interaction['user_message'] as String?;
      final aiResponse = interaction['ai_response'] as String?;
      final mediaUrl = interaction['media_url'] as String?;
      final mediaType = interaction['media_type'] as String?;
      final mediaStoragePath = interaction['media_storage_path'] as String?;
      final mediaSaveState = interaction['media_save_state'] as String?;
      final mode = interaction['mode'] as String?;
      final isPending = interaction['pending'] == true;
      final isFailed = interaction['failed'] == true;
      final createdAt = DateTime.tryParse(entry.createdAt) ?? DateTime.now();
      // Unit 8 — analysis is "complete" once this row's AI half has resolved
      // successfully. Same row, same flags the AI-bubble branch below uses.
      final mediaAnalysisComplete =
          !isPending && !isFailed && aiResponse != null && aiResponse.isNotEmpty;

      if (userMsg != null && userMsg.isNotEmpty) {
        messages.add(ChatMessage(
          text: userMsg,
          isUser: true,
          timestamp: createdAt,
          mediaUrl: mediaUrl,
          mediaType: mediaType,
          mode: mode,
          // Unit 8 — previously omitted on the success path (only the
          // error/pending AI bubble carried coachKey, for Retry). The user
          // bubble needs it too so the save-consent chip can key its Hive
          // write back to this exact row.
          coachKey: entry.key,
          mediaStoragePath: mediaStoragePath,
          mediaAnalysisComplete: mediaAnalysisComplete,
          mediaSaveState: mediaSaveState,
        ));
      }

      // Bug #19 — Surface the AI side of the conversation in three states:
      //   1. Success (default): aiResponse is non-empty, pending/failed false
      //   2. Failed: render as error bubble with Retry button
      //   3. Pending: leftover from a crash mid-call → render as error bubble
      //      with the same Retry affordance (the request never completed)
      if (isFailed) {
        final errText = (interaction['error_text'] as String?) ??
            (aiResponse != null && aiResponse.isNotEmpty
                ? (detectAndStripJsonShapedReply(aiResponse,
                        allowYamlHeuristic: false) ??
                    aiResponse)
                : 'Sorry, something went wrong. Tap Retry to try again.');
        messages.add(ChatMessage(
          text: errText,
          isUser: false,
          timestamp: createdAt.add(const Duration(seconds: 1)),
          isError: true,
          mode: mode,
          retryUserMessage: userMsg,
          coachKey: entry.key,
        ));
      } else if (isPending) {
        messages.add(ChatMessage(
          text:
              'This message didn\'t finish — probably the app closed or the network dropped. Tap Retry to send it again.',
          isUser: false,
          timestamp: createdAt.add(const Duration(seconds: 1)),
          isError: true,
          mode: mode,
          retryUserMessage: userMsg,
          coachKey: entry.key,
        ));
      } else if (aiResponse != null && aiResponse.isNotEmpty) {
        // A2a (2026-09-21) — this is the RESTORE-path render (build() runs
        // on every cold boot / after a background sync writes new rows), so
        // a JSON-shaped reply stored before this fix shipped would otherwise
        // keep reappearing raw on every relaunch even after the live-send
        // sites below are fixed. The Hive value itself stays untouched —
        // only the rendered bubble text is cleaned.
        messages.add(ChatMessage(
          text: detectAndStripJsonShapedReply(aiResponse,
                  allowYamlHeuristic: false) ??
              aiResponse,
          isUser: false,
          timestamp: createdAt.add(const Duration(seconds: 1)),
          mode: mode,
          toolIntents: ToolIntentRef.parseList(interaction['tool_intents']),
          replyKey: entry.key,
          turnAt: createdAt,
        ));
      }
    }

    if (messages.isEmpty) {
      messages.add(ChatMessage(
        text:
            'Bridge here, Recruit. Standing by for orders. Workouts, nutrition, recovery — fire away.',
        isUser: false,
        timestamp: DateTime.now(),
      ));
    }

    return messages;
  }

  /// Bug #19 — Force a rebuild from coachBox after a save/update so the UI
  /// reflects pending/failed/success transitions immediately. Used by
  /// [SendMessageNotifier] in addition to its in-memory bubble updates.
  ///
  /// A send in flight survives the rebuild (diagnose 3e7b41): its loading
  /// bubble lives only in memory, and its Hive row is still `pending`, which
  /// [build] renders as a "didn't finish" error (the crash-leftover case).
  /// The tool dispatcher refreshes after a log_set APPLY or the S3 tile,
  /// which can run while a reply is pending. So the in-flight row's AI-side
  /// bubble (matched by the loading bubble's `coachKey`) is dropped and the
  /// loading bubble stays LAST: the reply's [replaceLastMessage] then swaps
  /// the loading bubble and nothing else (a tile written meanwhile stays).
  /// Every exit of a send replaces its loading bubble, so a loading bubble in
  /// state means a send is in flight.
  void refreshFromHive() {
    final rebuilt = build();
    final inFlight = state.where((m) => m.isLoading).toList();
    if (inFlight.isEmpty) {
      state = rebuilt;
      return;
    }
    final keys = inFlight.map((m) => m.coachKey).whereType<String>().toSet();
    state = [
      ...rebuilt.where(
          (m) => !(!m.isUser && m.isError && keys.contains(m.coachKey))),
      ...inFlight,
    ];
  }

  /// Unit 1 (coach-completion-tap-card) — stamps `resolved_at` on the
  /// completion-prompt row for [date] so it stops rendering (the [Log more]
  /// handler + the successful [Complete workout] handler both call this),
  /// then rebuilds the thread. Idempotent: no-op if the row is missing.
  Future<void> resolveCompletionPrompt(String date) async {
    // Coach workout parity 1b: the one prompt-row writer.
    await CompletionPromptStore.instance.resolve(date);
    refreshFromHive();
  }

  /// Unit 1 — the [Complete workout] handler. Since coach workout parity 1b
  /// (OI-490) a thin call to the ONE tap path,
  /// [CoachDayCompletion.completeOnTap] (door `coachTap`, `completed_via:
  /// 'tap'`), shared with Train's COMPLETE WORKOUT button: today only (a past
  /// partial day stays not done, decision F), never a rest / moved / no-plan
  /// day, never a day with no exercise log; an already-completed day is a
  /// success with no write. Rebuilds the thread so the resolved tile drops.
  /// Provider invalidation (workout / home) is the caller's job (it holds the
  /// WidgetRef). Never throws.
  Future<CoachTapResult> completeWorkoutFromPrompt(String date) async {
    final result = await CoachDayCompletion.instance
        .completeOnTap(date: date, door: CompletionDoor.coachTap);
    refreshFromHive();
    return result;
  }

  /// The IST `yyyy-MM-dd` → UTC-midnight conversion the tap uses
  /// ([utcDateFromIstDateStr], `coach_day_completion.dart`).
  static DateTime? _utcDateFromIstDateStr(String dateStr) =>
      utcDateFromIstDateStr(dateStr);

  /// Test seam for the finding-2 timezone fix. Exposes the exact date-key
  /// conversion `completeWorkoutFromPrompt` feeds to `markCompleted`, so a
  /// host-TZ-independent test can prove it round-trips through `istDateStr`
  /// back to the SAME `yyyy-MM-dd` (which `DateTime.parse(dateStr)` — device
  /// LOCAL midnight — does NOT east of UTC+5:30).
  @visibleForTesting
  static DateTime? utcDateFromIstDateStrForTest(String dateStr) =>
      _utcDateFromIstDateStr(dateStr);

  void addMessage(ChatMessage message) {
    state = [...state, message];
  }

  void replaceLastMessage(ChatMessage message) {
    if (state.isEmpty) return;
    state = [...state.sublist(0, state.length - 1), message];
  }

  /// Unit 8 (coach-media-consent) — flips the LIVE in-memory user photo
  /// bubble's `mediaAnalysisComplete`/`mediaSaveState` in place, by
  /// [coachKey]. [replaceLastMessage] only swaps the trailing AI bubble
  /// when a reply lands, so without this the user's own photo bubble
  /// (added earlier, mid-list) would never see `mediaAnalysisComplete`
  /// flip to true until the next full Hive rebuild (app restart / auth
  /// change) — the save-consent chip would silently never appear during
  /// the live send that triggered it. No-op if [coachKey] isn't found
  /// (e.g. the message already scrolled out of an older session's state).
  void updateMessageMediaState(
    String coachKey, {
    bool? mediaAnalysisComplete,
    String? mediaSaveState,
  }) {
    final idx = state.indexWhere((m) => m.isUser && m.coachKey == coachKey);
    if (idx == -1) return;
    final updated = state[idx].copyWithMediaState(
      mediaAnalysisComplete: mediaAnalysisComplete,
      mediaSaveState: mediaSaveState,
    );
    state = [...state.sublist(0, idx), updated, ...state.sublist(idx + 1)];
  }

  void removeLastMessage() {
    if (state.isEmpty) return;
    state = [...state.sublist(0, state.length - 1)];
  }

  /// Bug 2026-05-16 photo-analysis-500 — marks the most recent user-side
  /// photo message as `mediaFailed=true` so the chat bubble renders the
  /// "PHOTO FAILED — Tap to retry" affordance instead of the broken-image
  /// icon. Walks the list from the end and stops at the first user message
  /// that carries a `mediaUrl` (since the very last entry is typically
  /// the AI loading placeholder / error bubble).
  void markLastUserMediaFailed() {
    if (state.isEmpty) return;
    for (var i = state.length - 1; i >= 0; i--) {
      final m = state[i];
      if (!m.isUser) continue;
      if ((m.mediaUrl == null || m.mediaUrl!.isEmpty) &&
          (m.mediaType == null || m.mediaType!.isEmpty)) {
        continue;
      }
      if (m.mediaFailed) return; // already marked — no-op
      final updated = ChatMessage(
        text: m.text,
        isUser: true,
        timestamp: m.timestamp,
        isLoading: m.isLoading,
        isError: m.isError,
        mode: m.mode,
        mediaUrl: m.mediaUrl,
        mediaType: m.mediaType,
        retryUserMessage: m.retryUserMessage,
        coachKey: m.coachKey,
        mediaFailed: true,
      );
      state = [
        ...state.sublist(0, i),
        updated,
        ...state.sublist(i + 1),
      ];
      return;
    }
  }
}

/// OI-654: register the QUEUED cards of a reply in provider state BEFORE the
/// reply bubble is built. The bubble reads each linked intent's state to word a
/// "Queued. Tap APPLY" sentence; an intent that is not registered yet reads as
/// gone, so the order is load-bearing (`coach_queued_reply_order_test.dart`).
/// Idempotent: `addIntents` skips an id it holds, and the later full call still
/// carries the auto-run dispatch.
///
/// Returns the registered ids so a turn that fails AFTER the registration (the
/// error bubble replaces the reply, a retry mints new cards) can take its own
/// cards back with `retractPending`.
List<String> _registerQueuedIntents(Ref ref, List<ToolIntent> intents) {
  final queued =
      intents.where((i) => !kAutoRunIntentTypes.contains(i.type)).toList();
  if (queued.isEmpty) return const [];
  ref.read(pendingToolIntentsProvider.notifier).addIntents(queued);
  return [for (final i in queued) i.id];
}

/// OI-664: a small set of coach reply keys, cleared on an auth change. Two
/// instances: [coachTagExpectedProvider] and [coachTagCoveredProvider]. Every
/// change emits a NEW set (the chat watches it); at most [maxKeys] are kept.
class CoachTagKeysNotifier extends Notifier<Set<String>> {
  static const int maxKeys = 50;

  @override
  Set<String> build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    return const <String>{};
  }

  void add(String key) {
    if (state.contains(key)) return;
    final next = <String>{...state, key};
    while (next.length > maxKeys) {
      next.remove(next.first);
    }
    state = next;
  }

  void remove(String key) {
    if (!state.contains(key)) return;
    state = <String>{...state}..remove(key);
  }
}

/// OI-664: the replies whose legacy tag cards are about to be created. A
/// reply's key is added before its bubble is built and removed once
/// `addActions` has run (or the turn failed), so the bubble's "Queued. Tap
/// CONFIRM ..." sentence is not worded as closed in the frames between the
/// bubble and its card. No time grace: the removal is in a `finally`.
final coachTagExpectedProvider =
    NotifierProvider<CoachTagKeysNotifier, Set<String>>(
        CoachTagKeysNotifier.new);

/// OI-664: the replies for which `addActions` dropped a tag action because a
/// typed card of the same response covers it. Only for those does a live
/// typed card keep the tag sentence as written.
final coachTagCoveredProvider =
    NotifierProvider<CoachTagKeysNotifier, Set<String>>(
        CoachTagKeysNotifier.new);

/// What a chat turn carries beside the context, read in the same stretch: the
/// suggestion Home shows (AS6b-1), then as much of the Captain's Log as fits
/// (AS6a). The send and its re-send each read their own. `told` is the
/// suggestion that went with it, null without one or when it did not fit.
({Map<String, dynamic> context, Proposal? told}) _withCoachReads(
    Ref ref, Map<String, dynamic> context) {
  final first = coachSuggestionForTurn(ref);
  final withFirst = AiSnapshotBuilder.withOpenSuggestion(
      context, first == null ? null : openSuggestionOf(first));
  return (
    context: AiSnapshotBuilder.withCaptainsLog(withFirst, coachLogForTurn(ref)),
    told: withFirst.containsKey(kOpenSuggestionSnapshotKey) ? first : null,
  );
}

/// AS6b-1b: the card of [told] stands under this reply when the bubble's text
/// points to it. Called right before the bubble is drawn, and not on a Retry: the
/// server may hand out the finished answer of the first request again, which
/// spoke of the suggestion of that time.
void _showSuggestionCard(
    Ref ref, String replyKey, Proposal? told, String reply) {
  if (told == null) return;
  final text =
      detectAndStripJsonShapedReply(reply, allowYamlHeuristic: false) ?? reply;
  if (!pointsToCard(text)) return;
  ref.read(coachShownSuggestionProvider.notifier).show(replyKey, told);
}

/// OI-664: marks [key] as expecting tag cards when the reply carries tag
/// actions. Called right after `_registerQueuedIntents`, before the bubble.
void _expectTagCards(Ref ref, String key, List<Map<String, dynamic>> actions) {
  if (actions.isEmpty) return;
  ref.read(coachTagExpectedProvider.notifier).add(key);
}

/// OI-664: the reply's tag cards exist now (or never will). Called ONLY from
/// the `finally` of the two send methods, so every exit runs it: the success
/// path (no await sits between `addActions` and the `finally`), a throw after
/// the bubble, and the auth re-send inside the `catch`. Safe after a dispose.
void _tagCardsSettled(Ref ref, String key) {
  try {
    ref.read(coachTagExpectedProvider.notifier).remove(key);
  } catch (_) {
    // A disposed container has no set to clear.
  }
}

final chatHistoryProvider =
    NotifierProvider<ChatHistoryNotifier, List<ChatMessage>>(
        ChatHistoryNotifier.new);

// ── Message Limit ────────────────────────────────────────────────

/// Tracks how many user messages have been sent today (IST-keyed).
///
/// The old implementation called [AiCoachRepository.getTodayUserMessageCount]
/// on every build — an O(N) scan over the full coachBox. At 500+ lifetime
/// messages this is measurable on the UI thread (scrolls, keystrokes, etc.).
///
/// New approach:
///   • Persists a counter at `userBox['msg_count_<istDateStr>']`.
///   • [build] returns the cached value in O(1). On a cache miss (first read
///     of a new IST day) it falls back to the repository scan once to seed the
///     counter, then writes it so subsequent reads skip the scan.
///   • [incrementToday] is called by the chat-send path after a successful AI
///     response — writes the new value to Hive and updates Riverpod state.
///   • [pruneOld] deletes `msg_count_*` keys older than 7 days. Fire-and-forget
///     on app launch (wired in splash_screen._runDeferredInit).
class MessageLimitNotifier extends Notifier<int> {
  static const _keyPrefix = 'msg_count_';

  /// OI-45 (usage-counter-race batch, 2026-07-29) — same read-modify-write
  /// shape as `UsageCounterService.increment`. Verified there (see that
  /// class's own `_locks` doc comment) that this specific same-device
  /// interleaving is structurally impossible under Dart's single-threaded
  /// event loop + Hive's synchronous-in-memory `Box.put()` — kept as
  /// defense-in-depth, not a reproducible-bug fix. Chat's real daily
  /// cap (free 7 / PRO 20) is enforced server-side regardless, by
  /// `trg_chat_app_rate_limit` (migration 153).
  Completer<void>? _lock;

  @override
  int build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return 0;
    final today = istDateStr(DateTime.now());
    final box = HiveService.instance.userBox;
    final cached = box.get('$_keyPrefix$today') as int?;
    if (cached != null) return cached;
    // Cache miss (new IST day or first ever run) — fall back to full scan once.
    final scanned = AiCoachRepository.instance.getTodayUserMessageCount();
    // Seed synchronously; subsequent reads will hit the O(1) path.
    box.put('$_keyPrefix$today', scanned);
    return scanned;
  }

  /// Increments the today counter in Hive and updates Riverpod state.
  /// Must be called exactly once per successful user-sent message.
  /// Serialized via [_lock] so two same-device concurrent sends never lose
  /// an increment to a stale read.
  Future<void> incrementToday() async {
    while (_lock != null) {
      try {
        await _lock!.future;
      } catch (_) {/* swallowed; holder will release */}
    }
    final c = Completer<void>();
    _lock = c;
    try {
      final today = istDateStr(DateTime.now());
      final box = HiveService.instance.userBox;
      final current = box.get('$_keyPrefix$today') as int? ?? 0;
      final next = current + 1;
      await box.put('$_keyPrefix$today', next);
      state = next;
    } finally {
      _lock = null;
      if (!c.isCompleted) c.complete();
    }
  }

  /// Removes `msg_count_*` keys older than 7 IST days. Call fire-and-forget
  /// on app launch — non-blocking, safe to fail silently.
  /// Nobody signed in: there is no box to tidy.
  static Future<void> pruneOld() async {
    if (HiveUserSession.currentOwnerFullId == null) return;
    final box = HiveService.instance.userBox;
    final today = DateTime.parse(istDateStr(DateTime.now()));
    final cutoff = today.subtract(const Duration(days: 7));
    final toDelete = <dynamic>[];
    for (final key in box.keys) {
      if (key is String && key.startsWith(_keyPrefix)) {
        final dateStr = key.substring(_keyPrefix.length);
        try {
          final keyDate = DateTime.parse(dateStr);
          if (keyDate.isBefore(cutoff)) toDelete.add(key);
        } catch (_) {
          // Malformed key — skip silently.
        }
      }
    }
    if (toDelete.isNotEmpty) {
      await box.deleteAll(toDelete);
    }
  }

  // Legacy no-arg increment kept for any existing call-site that hasn't
  // been migrated to [incrementToday]. Schedules the async write in the
  // background so it doesn't change existing call signatures.
  void increment() {
    unawaited(incrementToday());
  }
}

final messageLimitProvider =
    NotifierProvider<MessageLimitNotifier, int>(MessageLimitNotifier.new);

// ── Send Message ─────────────────────────────────────────────────

class SendMessageNotifier extends Notifier<bool> {
  @override
  bool build() => false; // isLoading

  /// Send a message with an attached media URL (PRO photo analysis).
  ///
  /// The in-flight flag is claimed SYNCHRONOUSLY, before the first await
  /// (diagnose 3e7b41): it used to be set only after the pending row was
  /// written, so two taps in one frame (a double Retry, Retry plus a chip)
  /// both passed the guard and left an orphan loading bubble. Released in
  /// `finally` on every exit, early returns included.
  Future<void> sendWithMedia(
    String message, {
    required String mediaUrl,
    String mediaType = 'image',
    String? mediaStoragePath,
  }) async {
    if (state) return; // Already sending
    state = true;
    try {
      await _sendWithMediaBody(pgSafeText(message),
          mediaUrl: mediaUrl,
          mediaType: mediaType,
          mediaStoragePath: mediaStoragePath);
    } finally {
      state = false;
    }
  }

  Future<void> _sendWithMediaBody(
    String message, {
    required String mediaUrl,
    required String mediaType,
    String? mediaStoragePath,
  }) async {
    final chatNotifier = ref.read(chatHistoryProvider.notifier);
    final repo = AiCoachRepository.instance;
    final captionForLog = message.isEmpty ? 'Analyse this photo' : message;

    // Bug #19 — TWO-WRITE PATTERN, step 1: persist the user message + media
    // thumbnail BEFORE the AI call. Survives restart on crash/network drop.
    final coachKey = await repo.saveUserMessagePending(
      userMessage: '[Photo] $captionForLog',
      mode: 'media',
      mediaUrl: mediaUrl,
      mediaType: mediaType,
      mediaStoragePath: mediaStoragePath,
    );

    // OI-503: live from the key until after the last Hive write (see
    // [_sendBody]).
    CoachInteractionRepository.beginInFlight(coachKey);
    try {
      await _sendWithMediaKeyed(
        coachKey,
        captionForLog: captionForLog,
        mediaUrl: mediaUrl,
        mediaType: mediaType,
        mediaStoragePath: mediaStoragePath,
        chatNotifier: chatNotifier,
        repo: repo,
      );
    } finally {
      CoachInteractionRepository.endInFlight(coachKey);
    }
  }

  /// The rest of [_sendWithMediaBody] once the turn's key is known and counted
  /// in flight (OI-503). Its body is unchanged from before the split.
  Future<void> _sendWithMediaKeyed(
    String coachKey, {
    required String captionForLog,
    required String mediaUrl,
    required String mediaType,
    required String? mediaStoragePath,
    required ChatHistoryNotifier chatNotifier,
    required AiCoachRepository repo,
  }) async {
    // AS6b-1b: the suggestion's card stands under the newest reply only.
    ref.read(coachShownSuggestionProvider.notifier).clear();

    // Add user message with media thumbnail. coachKey is threaded through
    // (Unit 8) so updateMessageMediaState can find this exact bubble again
    // once the AI reply lands, and so the save-consent chip's Hive write
    // targets the right row.
    chatNotifier.addMessage(ChatMessage(
      text: captionForLog,
      isUser: true,
      timestamp: DateTime.now(),
      mediaUrl: mediaUrl,
      mediaType: mediaType,
      coachKey: coachKey,
      mediaStoragePath: mediaStoragePath,
    ));

    // Add loading placeholder (its coachKey ties it to this turn's pending
    // row for refreshFromHive, diagnose 3e7b41).
    chatNotifier.addMessage(ChatMessage(
      text: '',
      isUser: false,
      timestamp: DateTime.now(),
      isLoading: true,
      coachKey: coachKey,
    ));

    var registeredQueued = const <String>[];
    try {
      await SyncService.instance.flushBeforeCoachTurn();
      final context = repo.buildAiContext();

      // OI-505 fix 2: a photo turn is bounded too (120 s), and an abandoned
      // call stops sending (the budget).
      final mediaBudget = CoachCallBudget();
      final aiResponse = await ref
          .read(aiServiceProvider)
          .chatWithMedia(
            captionForLog,
            mediaUrl,
            mediaType,
            context,
            clientKey: coachKey,
            budget: mediaBudget,
          )
          .timeout(CoachCallBudget.effectiveMediaTimeout, onTimeout: () {
        mediaBudget.expired = true;
        throw TimeoutException('coach photo call timed out');
      });

      // A2a (2026-09-21) — strip a JSON/YAML-shaped Gemini reply before it
      // ever reaches the chat bubble. The Hive-persisted copy below keeps
      // the ORIGINAL aiResponse.reply — only the rendered bubble is cleaned.
      // OI-654: the queued cards are in provider state BEFORE the bubble that
      // points at them is built (see _registerQueuedIntents).
      registeredQueued = _registerQueuedIntents(ref, aiResponse.toolIntents);
      // OI-664: the tag cards come after two awaits; until then the reply's
      // key is "expected" so its CONFIRM / SKIP sentence is not worded closed.
      _expectTagCards(ref, coachKey, aiResponse.actions);
      chatNotifier.replaceLastMessage(ChatMessage(
        text: detectAndStripJsonShapedReply(aiResponse.reply,
                allowYamlHeuristic: false) ??
            aiResponse.reply,
        isUser: false,
        timestamp: DateTime.now(),
        toolIntents: ToolIntentRef.queuedOf(aiResponse.toolIntents),
        replyKey: coachKey,
      ));

      // Bug #19 — TWO-WRITE PATTERN, step 2: update the same pending row.
      await repo.updateInteractionWithResponse(
        coachKey,
        aiResponse: aiResponse.reply,
        modelUsed: aiResponse.modelUsed,
        hadHardFailure: aiResponse.hadHardFailure,
        refunded: aiResponse.refunded,
        toolIntents: ToolIntentRef.queuedOf(aiResponse.toolIntents),
      );

      // Unit 8 — analysis just completed; flip the LIVE user photo bubble
      // (not just the Hive row) so the save-consent chip can render this
      // session, without waiting for a full rebuild. See
      // updateMessageMediaState's doc for why replaceLastMessage alone
      // (which only touches the trailing AI bubble) isn't enough here.
      if (mediaStoragePath != null) {
        chatNotifier.updateMessageMediaState(
          coachKey,
          mediaAnalysisComplete: true,
        );
      }

      await repo.extractCoachingNotes();
      ref.invalidate(coachInsightProvider);
      // Part B: a media turn runs through ai-media-proxy, which spends no CHAT
      // unit (free: the 5-lifetime image meter; PRO: the media caps), so it must
      // not tick the local chat tally either (no message-limit notifier here).

      ref.read(pendingLogActionsProvider.notifier).dropStaleFood();
      if (aiResponse.actions.isNotEmpty) {
        ref.read(pendingLogActionsProvider.notifier).addActions(
              aiResponse.actions,
              ref,
              // F1 — suppress a legacy log card covered by a typed intent.
              coverage:
                  typedLogCoverage(aiResponse.toolIntents),
              replyKey: coachKey,
            );
      }

      // NEW: typed tool intents dispatch (Phase A — runs alongside legacy actions[])
      if (aiResponse.toolIntents.isNotEmpty) {
        ref
            .read(pendingToolIntentsProvider.notifier)
            .addIntents(aiResponse.toolIntents);
      }
    } catch (e) {
      final errStr2 = e.toString();
      // OI-654: cards registered for a reply that did not finish are taken back.
      ref
          .read(pendingToolIntentsProvider.notifier)
          .retractPending(registeredQueued);
      // A5/OI-226 (f7a2c9, 2026-09-21): every branch below shows the user a
      // distinct AI/network-failure chat bubble (no internet, photo too
      // large, storage upload incomplete, Gemini 502/503/504, PRO-required),
      // but pre-fix only the generic fallback branch called ErrorTelemetry —
      // confirmed live via client_errors returning ZERO rows for a
      // fully-reproduced Gemini-error/storage-timeout incident window. The
      // sibling send() method's catch (below) already logs unconditionally
      // at the top before branching; this mirrors that exact pattern so
      // every branch here is covered too.
      final clippedTop =
          errStr2.length > 500 ? errStr2.substring(0, 500) : errStr2;
      unawaited(ErrorTelemetry.logEvent('ai_coach_send_with_media_failed',
          message: clippedTop));
      final String errorMsg;
      // Bug 2026-05-16 photo-analysis-500 — true when the server reported
      // `error_type='storage'` (image upload incomplete) OR when the
      // user-side upload-related copy fired. Drives the chat-bubble photo
      // tile to render the "PHOTO FAILED" affordance instead of the
      // broken-image icon. The `chatHistoryProvider.notifier` re-renders
      // the user-side message with `mediaFailed=true` so the broken-image
      // placeholder is replaced before the user gives up on the chat.
      final bool isStorageFailure = errStr2.contains('upload incomplete') ||
          errStr2.contains("error_type: 'storage'") ||
          errStr2.contains('error_type":"storage"') ||
          errStr2.contains('Only Supabase Storage URLs are allowed');
      // OI-505: classified by TYPE: a TimeoutException's text can carry digits
      // that match the status substrings below. The photo may still be analysed
      // on the server (a free user's 5-image meter spends a unit per attempt).
      if (e is TimeoutException) {
        errorMsg =
            'The photo is taking too long. It may still be analysed, so check the chat in a minute before sending it again.';
      } else if (errStr2.contains('Failed host lookup') || errStr2.contains('SocketException')) {
        errorMsg = 'No internet connection. Please check your network and try again.';
      } else if (errStr2.contains('Image too large') || errStr2.contains('max 5242880')) {
        errorMsg = 'That photo is too large (max 5 MB). Please pick a smaller one or retake at lower resolution.';
      } else if (errStr2.contains('Only Supabase Storage URLs are allowed')) {
        errorMsg = 'Upload failed — please try picking the photo again.';
      } else if (errStr2.contains('upload incomplete')) {
        // Bug 2026-05-16 — `error_type='storage'` from ai-media-proxy.
        // The photo URL didn't resolve server-side (CDN propagation or
        // upload failure). User-actionable: pick the photo again.
        errorMsg = 'Photo upload failed — please try picking the photo again.';
      } else if (errStr2.contains('Message too long')) {
        errorMsg = 'Your caption is too long (max 5000 chars). Please shorten it and try again.';
      } else if (errStr2.contains('PRO subscription required') || errStr2.contains('subscription required')) {
        errorMsg = PurchaseCopy.photoAnalysisProRequired(
            purchaseUi: showsUpgradeAffordance());
      } else if (errStr2.contains('502') || errStr2.contains('503') || errStr2.contains('504')) {
        errorMsg = 'The vision model is temporarily unavailable. Please try again in a minute.';
      } else {
        // APK Test #15.1 / Bug D — log the unmatched error BEFORE the
        // user-facing apology so the next user report has a root cause we
        // can diagnose. Pre-fix the generic fallback ran silently — zero
        // telemetry, zero ability to isolate the actual ai-media-proxy
        // reject reason. Now every unmatched ai-media-proxy failure
        // leaves a breadcrumb.
        // closes-diagnose: 2026-05-12-ai-media-proxy-telemetry-d8e5b3
        final clipped =
            errStr2.length > 500 ? errStr2.substring(0, 500) : errStr2;
        unawaited(ErrorTelemetry.logEvent('ai_media_proxy_unknown_error',
            message: clipped));
        errorMsg = 'Sorry, I couldn\'t analyse that photo. Please try again.';
      }
      chatNotifier.replaceLastMessage(ChatMessage(
        text: errorMsg,
        isUser: false,
        timestamp: DateTime.now(),
        isError: true,
        // Note: media retry uses the original mediaUrl, but we don't surface a
        // Retry button on media failures yet (the photo upload may have been
        // garbage-collected from the device picker by then). The persisted row
        // still survives restart so the user can see what they sent.
        coachKey: coachKey,
      ));
      // Bug 2026-05-16 photo-analysis-500 — if the failure was specifically
      // a storage / upload-incomplete failure, mark the user-side photo
      // bubble's `mediaFailed=true` so its tile flips from broken-image to
      // "PHOTO FAILED — Tap to retry". Without this, the user is staring at
      // a black square with no actionable signal.
      if (isStorageFailure) {
        chatNotifier.markLastUserMediaFailed();
      }
      // Bug #19 — Persist the failed state.
      await repo.updateInteractionWithError(coachKey, errorText: errorMsg);
    } finally {
      // OI-664: every exit (a throw after the bubble, a failed re-send).
      _tagCardsSettled(ref, coachKey);
      state = false;
    }
  }

  /// The in-flight flag is claimed SYNCHRONOUSLY, before the first await, and
  /// released in `finally` on every exit (diagnose 3e7b41; see
  /// [sendWithMedia]).
  Future<void> send(
    String message, {
    /// Bug #19 — When non-null, the retry path reuses an existing pending/failed
    /// coachBox entry instead of creating a new row. This preserves the original
    /// timestamp and avoids history duplication when the user taps Retry.
    String? existingCoachKey,
  }) async {
    // OI-751: the text kept on the phone, sent, and later looked up in the
    // cloud is one text, and one the database takes.
    message = pgSafeText(message);
    if (message.trim().isEmpty) return;
    if (state) return; // Already sending
    state = true;
    try {
      await _sendBody(message, existingCoachKey: existingCoachKey);
    } finally {
      state = false;
    }
  }

  Future<void> _sendBody(String message, {String? existingCoachKey}) async {
    final chatNotifier = ref.read(chatHistoryProvider.notifier);
    final limitNotifier = ref.read(messageLimitProvider.notifier);
    final currentLimit = ref.read(messageLimitProvider);
    // 2026-04-18 · `isPro` is only used for the client-side pre-send guard
    // below. The actual model + rate-limit enforcement now lives inside the
    // single `ai-proxy` Edge Function — no client-side routing between
    // chat / chatPro / reason any more.
    // A7 / B5 D9-D10 — canonical provider path.
    final isPro = ref.read(subscriptionServiceProvider).isPro();

    // Free user limit check — silent return; UI already shows the limit.
    if (!isPro && currentLimit >= AppConstants.freeAiMessagesPerDay) return;

    final repo = AiCoachRepository.instance;

    // Bug #19 — TWO-WRITE PATTERN, step 1: persist the user message to
    // coachBox BEFORE the AI call. This way, if the app crashes mid-call or
    // the network drops, the message survives a restart and shows up as a
    // failed/pending bubble with a Retry button (instead of vanishing).
    //
    // On retry, we reuse the existing key so we update the same row instead
    // of duplicating history.
    final String coachKey = existingCoachKey ??
        await repo.saveUserMessagePending(
          userMessage: message,
          mode: 'quick',
        );

    // OI-503 (plan docs/plans/2026-11-13-coach-chat-time-dup.md, C3): this
    // turn is live from the moment its key is known until after its last Hive
    // write, so a cloud restore or push running meanwhile never writes into
    // it. The `try` opens AT the count, before the Retry's reset put, so no
    // throw, return or early exit can leak the count.
    CoachInteractionRepository.beginInFlight(coachKey);
    try {
      if (existingCoachKey != null) {
        // Reset the existing row back to pending state for the retry attempt.
        final raw = HiveService.instance.coachBox.get(coachKey);
        if (raw is Map) {
          final entry = Map<String, dynamic>.from(raw);
          entry['pending'] = true;
          entry['failed'] = false;
          entry['ai_response'] = '';
          entry.remove('error_text');
          await HiveService.instance.coachBox.put(coachKey, entry);
        }
      }
      await _sendKeyed(
        message,
        coachKey,
        existingCoachKey: existingCoachKey,
        chatNotifier: chatNotifier,
        limitNotifier: limitNotifier,
        isPro: isPro,
        repo: repo,
      );
    } finally {
      CoachInteractionRepository.endInFlight(coachKey);
    }
  }

  /// OI-505 test seam: replaces the session refresh before an auth re-send.
  @visibleForTesting
  static Future<void> Function()? refreshSessionOverride;

  /// OI-505 fix 2 and 4: ONE bounded send of the chat call. The primary send
  /// and the auth re-send both go through it, so both carry the turn's key, its
  /// history and the Retry marker (`clientRetry`, true only when the user
  /// pressed Retry on this turn's own bubble), and both are bounded by
  /// [timeout]. On timeout the call's [CoachCallBudget] is marked expired, so
  /// the abandoned call sends nothing more, and a [TimeoutException] is thrown.
  Future<AiChatResponse> _chatBounded(
    String message,
    Map<String, dynamic> context, {
    required List<Map<String, dynamic>>? history,
    required String coachKey,
    required bool isRetry,
    required Duration timeout,
  }) {
    final budget = CoachCallBudget();
    return ref
        .read(aiServiceProvider)
        .chat(message, context,
            history: history,
            clientKey: coachKey,
            clientRetry: isRetry,
            budget: budget)
        .timeout(timeout, onTimeout: () {
      budget.expired = true;
      throw TimeoutException('coach chat call timed out');
    });
  }

  /// The rest of [_sendBody] once the turn's key is known and counted in
  /// flight (OI-503). Its body is unchanged from before the split.
  Future<void> _sendKeyed(
    String message,
    String coachKey, {
    required String? existingCoachKey,
    required ChatHistoryNotifier chatNotifier,
    required MessageLimitNotifier limitNotifier,
    required bool isPro,
    required AiCoachRepository repo,
  }) async {
    // AS6b-1b: the suggestion's card stands under the newest reply only.
    ref.read(coachShownSuggestionProvider.notifier).clear();

    // Add user message (skip on retry — the bubble already exists in history)
    if (existingCoachKey == null) {
      chatNotifier.addMessage(ChatMessage(
        text: message,
        isUser: true,
        timestamp: DateTime.now(),
      ));
    }

    // Add loading placeholder (or replace existing failed bubble with
    // loading). Its coachKey ties it to this turn's pending row, so a
    // refreshFromHive while the reply is pending keeps it (diagnose 3e7b41).
    // On a retry the loading bubble goes in FIRST, so the refresh drops the
    // row's old error bubble instead of re-rendering it as "didn't finish".
    chatNotifier.addMessage(ChatMessage(
      text: '',
      isUser: false,
      timestamp: DateTime.now(),
      isLoading: true,
      coachKey: coachKey,
    ));
    if (existingCoachKey != null) {
      chatNotifier.refreshFromHive();
    }

    // Unit 2 — coach short-term memory: assemble the last N complete exchanges
    // ONCE here so BOTH the primary send below AND the auth-retry re-send (in
    // the catch) carry the same history. Kill-switch:
    // configBox['disable_coach_history']. `excludeKey: coachKey` drops the
    // current turn's OWN row on EVERY path (fresh write + 60s-dedup-reuse +
    // retry) so it can never self-leak (Hermes P3). History is an OPTIONAL
    // enrichment — its assembly must NEVER abort the current message, so any
    // failure falls back to null (Hermes P2 failure-mode: the read is OUTSIDE
    // the send try below).
    List<Map<String, dynamic>>? coachHistory;
    try {
      coachHistory =
          HiveService.instance.configBox.get('disable_coach_history') == true
              ? null
              : repo.recentHistoryExchanges(excludeKey: coachKey);
    } catch (e) {
      coachHistory = null;
      debugPrint('[AiCoachProvider.send] history assembly failed (ignored): $e');
    }


    // OI-505 fix 2: ONE stopwatch for the whole turn, the auth re-send in the
    // catch included (a hard 90 s deadline, see [CoachCallBudget]).
    final turnWatch = Stopwatch()..start();
    // Whose words these are: the re-send below builds its context again.
    final writer = HiveUserSession.currentOwnerFullId;
    var resendTimedOut = false;
    var registeredQueued = const <String>[];
    try {
      // Build FULL context from all Hive boxes via repository,
      // then enrich with historical data if the message is a historical query.
      // The coach's tools read the cloud (scale phase 2b): at most 3 s.
      await SyncService.instance.flushBeforeCoachTurn();
      final baseContext = repo.buildAiContext();
      final (:context, :told) =
          _withCoachReads(ref, repo.enrichContextForQuery(message, baseContext));

      // Single Gemini-backed endpoint (ai-proxy) handles both free + PRO
      // 2026-04-18 onward. Free/PRO differentiation is the server-side daily
      // cap (free 7 / PRO 20, `_shared/ai_limits.ts`; no trial) — the client no longer picks a backend.
      final aiResponse = await _chatBounded(
        message,
        context,
        history: coachHistory,
        coachKey: coachKey,
        isRetry: existingCoachKey != null,
        timeout: CoachCallBudget.effectiveChatTimeout,
      );

      // Replace loading with actual response
      // A2a (2026-09-21) — strip a JSON/YAML-shaped Gemini reply before it
      // ever reaches the chat bubble. The Hive-persisted copy below keeps
      // the ORIGINAL aiResponse.reply — only the rendered bubble is cleaned.
      // OI-654: the queued cards are in provider state BEFORE the bubble that
      // points at them is built (see _registerQueuedIntents).
      registeredQueued = _registerQueuedIntents(ref, aiResponse.toolIntents);
      // OI-664: the tag cards come after two awaits; until then the reply's
      // key is "expected" so its CONFIRM / SKIP sentence is not worded closed.
      _expectTagCards(ref, coachKey, aiResponse.actions);
      if (existingCoachKey == null) {
        _showSuggestionCard(ref, coachKey, told, aiResponse.reply);
      }
      chatNotifier.replaceLastMessage(ChatMessage(
        text: detectAndStripJsonShapedReply(aiResponse.reply,
                allowYamlHeuristic: false) ??
            aiResponse.reply,
        isUser: false,
        timestamp: DateTime.now(),
        toolIntents: ToolIntentRef.queuedOf(aiResponse.toolIntents),
        replyKey: coachKey,
      ));

      // Bug #19 — TWO-WRITE PATTERN, step 2: update the same pending entry
      // with the AI response (don't write a new row).
      await repo.updateInteractionWithResponse(
        coachKey,
        aiResponse: aiResponse.reply,
        modelUsed: aiResponse.modelUsed,
        hadHardFailure: aiResponse.hadHardFailure,
        refunded: aiResponse.refunded,
        toolIntents: ToolIntentRef.queuedOf(aiResponse.toolIntents),
      );

      // Extract coaching notes after every AI response
      await repo.extractCoachingNotes();
      ref.invalidate(coachInsightProvider);

      // Part B: tick unless the SERVER refunded this turn (`refunded`, not
      // `hadHardFailure`: a content-blocked apology DID spend the unit).
      if (!aiResponse.refunded) limitNotifier.increment();

      // Dispatch any structured log actions from AI response
      // OI-348 Landing 3b (B-pass F1): every reply clears expired food cards.
      ref.read(pendingLogActionsProvider.notifier).dropStaleFood();
      if (aiResponse.actions.isNotEmpty) {
        ref.read(pendingLogActionsProvider.notifier).addActions(
              aiResponse.actions,
              ref,
              // F1 — drop a legacy log card when the same response also carries
              // its typed tool intent (one confirm affordance, not two).
              coverage:
                  typedLogCoverage(aiResponse.toolIntents),
              replyKey: coachKey,
            );
      }

      // NEW: typed tool intents dispatch (Phase A — runs alongside legacy actions[])
      if (aiResponse.toolIntents.isNotEmpty) {
        ref
            .read(pendingToolIntentsProvider.notifier)
            .addIntents(aiResponse.toolIntents);
      }
    } catch (e) {
      ref
          .read(pendingToolIntentsProvider.notifier)
          .retractPending(registeredQueued);
      debugPrint('[AiCoachProvider.sendMessage] error: $e');
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('ai_coach_send_message_failed',
          message: clipped));

      // Detect session/auth errors — refresh token and auto-retry ONCE.
      // Single inline retry (not recursive) prevents the old infinite-loop bug.
      //
      // OI-505: a TimeoutException is classified by TYPE, never by its text (a
      // Duration prints digits such as `0:00:40.140123`, which contain `401`),
      // and an auth error that arrives after 60 s is not re-sent: the whole
      // turn stays inside the 90 s deadline.
      final isTimeout = e is TimeoutException;
      final isAuthError = !isTimeout &&
          (errStr.contains('No active session') ||
              errStr.contains('401') || errStr.contains('unauthorized') ||
              errStr.contains('jwt') || errStr.contains('Session expired'));

      if (isAuthError && turnWatch.elapsed <= CoachCallBudget.effectiveLatestAuthResend) {
        debugPrint('[AiCoachProvider] Auth error detected, refreshing token + auto-retry...');
        var retryRegistered = const <String>[];
        try {
          await (refreshSessionOverride?.call() ??
                  SupabaseService.instance.client.auth.refreshSession())
              .timeout(CoachCallBudget.effectiveAuthRefreshTimeout);
          if (HiveUserSession.currentOwnerFullId != writer) {
            throw StateError('another account signed in');
          }
          debugPrint('[AiCoachProvider] Hard refresh succeeded — retrying once...');

          // Single inline retry after successful token refresh.
          // Reuse the outer-scope `repo` (AiCoachRepository.instance) so the
          // pending coachKey from step 1 stays visible to the success path.
          final retryContext = repo.buildAiContext();
          final (context: retryEnriched, told: retryTold) = _withCoachReads(
              ref, repo.enrichContextForQuery(message, retryContext));

          // A7 / B5 D9-D10 — canonical provider path.
          // Unit 2 — the retry MUST carry the same history as the primary send
          // (else a token-refresh retry silently drops conversation continuity).
          final retryResponse = await _chatBounded(
            message,
            retryEnriched,
            history: coachHistory,
            coachKey: coachKey,
            isRetry: existingCoachKey != null,
            timeout: CoachCallBudget.resendTimeout(turnWatch.elapsed),
          );

          // Retry succeeded — update UI and return
          // A2a (2026-09-21) — same guard as the primary send path above;
          // the auth-retry path renders a Gemini reply too and must not be
          // the one untouched site that reintroduces this bug.
          // OI-654: queued cards first, then the bubble that points at them.
          retryRegistered = _registerQueuedIntents(ref, retryResponse.toolIntents);
          _expectTagCards(ref, coachKey, retryResponse.actions); // OI-664
          if (existingCoachKey == null) {
            _showSuggestionCard(ref, coachKey, retryTold, retryResponse.reply);
          }
          chatNotifier.replaceLastMessage(ChatMessage(
            text: detectAndStripJsonShapedReply(retryResponse.reply,
                    allowYamlHeuristic: false) ??
                retryResponse.reply,
            isUser: false,
            timestamp: DateTime.now(),
            toolIntents: ToolIntentRef.queuedOf(retryResponse.toolIntents),
            replyKey: coachKey,
          ));
          // Bug #19 — update the SAME pending coachBox row, don't insert a new one.
          await repo.updateInteractionWithResponse(
            coachKey,
            aiResponse: retryResponse.reply,
            modelUsed: retryResponse.modelUsed,
            hadHardFailure: retryResponse.hadHardFailure,
            refunded: retryResponse.refunded,
            toolIntents: ToolIntentRef.queuedOf(retryResponse.toolIntents),
          );
          await repo.extractCoachingNotes();
          ref.invalidate(coachInsightProvider);
          if (!retryResponse.refunded) limitNotifier.increment();
          ref.read(pendingLogActionsProvider.notifier).dropStaleFood();
          if (retryResponse.actions.isNotEmpty) {
            ref.read(pendingLogActionsProvider.notifier).addActions(
                  retryResponse.actions,
                  ref,
                  // F1 — suppress a legacy log card covered by a typed intent.
                  coverage:
                      typedLogCoverage(retryResponse.toolIntents),
                  replyKey: coachKey,
                );
          }
          // NEW: typed tool intents dispatch (Phase A — runs alongside legacy actions[])
          if (retryResponse.toolIntents.isNotEmpty) {
            ref
                .read(pendingToolIntentsProvider.notifier)
                .addIntents(retryResponse.toolIntents);
          }
          return; // Success — skip error message below
        } catch (retryErr) {
          ref
              .read(pendingToolIntentsProvider.notifier)
              .retractPending(retryRegistered);
          debugPrint('[AiCoachProvider] Auto-retry after refresh failed: $retryErr');
          // OI-505: a re-send (or its refresh) that timed out shows the timeout
          // copy, not the original auth error's text.
          resendTimedOut = retryErr is TimeoutException;
          // Fall through to error message
        }
      }

      // Duplicate telemetry call adjacent to the apology-message switch so
      // Gate 15's 30-line lookback finds it next to the user-facing copy.
      // The primary log at the top of this catch already fired with the same
      // payload; this is a guard to keep the lookback honest.
      unawaited(ErrorTelemetry.logEvent('ai_coach_send_message_apology_shown',
          message: clipped));
      final String errorMsg;
      if (isTimeout || resendTimedOut) {
        errorMsg = 'The coach took too long to answer. Tap Retry to ask again.';
      } else if (errStr.contains('in_progress')) {
        // OI-505 fix 4: the server is still working on this turn (a Retry sent
        // while the first run was pending). Matched BEFORE the 502/503/504
        // branch below, which would show it as "temporarily unavailable".
        errorMsg = 'The coach is still working on your last message. Tap Retry in a moment.';
      } else if (errStr.contains('Failed host lookup') ||
          errStr.contains('Failed to fetch') ||
          errStr.contains('SocketException')) {
        errorMsg = 'No internet connection. Please check your network and try again.';
      } else if (isAuthError) {
        errorMsg = 'Session error. Please try again.';
      } else if (errStr.contains('User not found') || errStr.contains('status 404')) {
        errorMsg = 'Account not synced with server. Please sign out and sign in again to fix this.';
      } else if (errStr.contains('RATE_LIMITED')) {
        // Part B: tier-aware. The 429 body carries `tier` + `limit` (ai-proxy);
        // free gets the upgrade nudge, PRO gets the plain reset time.
        errorMsg = CoachReplies.chatRateLimitedFromError(errStr, isPro: isPro);
      } else if (errStr.contains('Message too long')) {
        errorMsg = 'Your message is too long (max 5000 chars). Please shorten it and try again.';
      } else if (errStr.contains('Snapshot too large')) {
        // Shouldn't happen after client-side compaction in AiService._compactContext,
        // but surface clearly if it ever slips past.
        errorMsg = 'Your coaching context is unusually large. Please try a shorter question or contact support.';
      } else if (errStr.contains('PRO subscription required') || errStr.contains('subscription required')) {
        errorMsg = PurchaseCopy.featureProRequired(
            purchaseUi: showsUpgradeAffordance());
      } else if (errStr.contains('502') || errStr.contains('503') || errStr.contains('504')) {
        errorMsg = 'The AI model is temporarily unavailable. Please try again in a minute.';
      } else if (errStr.contains('FunctionException')) {
        errorMsg = 'The AI model is temporarily unavailable. Please try again shortly.';
      } else {
        errorMsg = 'Sorry, something went wrong. Please try again.';
      }
      chatNotifier.replaceLastMessage(ChatMessage(
        text: errorMsg,
        isUser: false,
        timestamp: DateTime.now(),
        isError: true,
        retryUserMessage: message,
        coachKey: coachKey,
      ));
      // Bug #19 — Mark the pending coachBox entry as failed so it survives a
      // restart and the Retry button knows which row to re-use.
      await repo.updateInteractionWithError(coachKey, errorText: errorMsg);
    } finally {
      // OI-664: every exit (a throw after the bubble, a failed re-send).
      _tagCardsSettled(ref, coachKey);
      state = false;
    }
  }
}

final sendMessageProvider =
    NotifierProvider<SendMessageNotifier, bool>(SendMessageNotifier.new);

// ── Reasoning Mode (retired 2026-04-18) ──────────────────────────
//
// The `reasoningModeProvider` used to back a Chat/Reasoning toggle in
// the AI coach header. Both modes were merged into the single
// Gemini-backed `ai-proxy` endpoint on 2026-04-18. Any lingering
// callers are a migration bug — report to maintainer.

// ── Prediction Card ──────────────────────────────────────────────

/// Detects a JSON / code-fence / YAML-style-flat-key:value shaped AI reply
/// and strips it down to plain prose. Gemini sometimes returns one of these
/// shapes (e.g. `{"predictions":[...]}` or `outcome_3_months: weight_kg:77.5`)
/// even when the prompt asks for plain prose. PURE — no Hive access, no side
/// effects. Extracted from the prediction-card-only
/// `PredictionNotifier._sanitisePredictionText` (observation-batch-and-digest-
/// redesign 2026-09-21 / A2a) so the chat-reply path can reuse the SAME
/// detection logic WITHOUT that method's Hive write-back, which targets a
/// single global `prediction_text` key read by the unrelated Profile-tab
/// prediction card — reusing the impure version for chat would silently
/// overwrite that card with unrelated chat content.
///
/// Returns [raw] unchanged (by identity) when no structured shape is
/// detected, so a caller can test `result != raw` to know whether cleaning
/// actually happened.
///
/// [allowYamlHeuristic] gates step 2 below (any line matching
/// `snake_case_key:`) — the JSON/code-fence path (step 1) stays active
/// either way. **Defaults to true, matching the prediction card's original,
/// unchanged behavior; every CHAT call site passes false explicitly.**
/// Fixed by a Hermes pass (L1, 2026-09-21): the YAML heuristic is a safe fit
/// for the prediction card's contract (always a single short tagline, so ANY
/// key:value line is already anomalous) but not for free-form chat replies,
/// where a line like `protein: 150g` or `rest: 90s` is completely normal
/// coaching prose, not a malformed-output signal. Applying it to chat
/// shredded real multi-line replies into `150g · 200g · 60g`, silently
/// dropping the surrounding sentences. The JSON/code-fence path has no such
/// false-positive risk for either caller — nothing starts a legitimate reply
/// with a literal `{`, `[`, or code fence.
String? detectAndStripJsonShapedReply(
  String? raw, {
  bool allowYamlHeuristic = true,
}) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  // 1. JSON / code-fence path.
  if (trimmed.startsWith('{') || trimmed.startsWith('[') || trimmed.startsWith('```')) {
    var body = trimmed;
    if (body.startsWith('```')) {
      body = body.replaceFirst(RegExp(r'^```(json)?\n?'), '');
      if (body.endsWith('```')) body = body.substring(0, body.length - 3);
      body = body.trim();
    }

    try {
      final decoded = json.decode(body);
      if (decoded is Map) {
        for (final key in ['summary', 'tagline', 'text', 'prediction']) {
          final v = decoded[key];
          if (v is String && v.trim().isNotEmpty) {
            return v.trim();
          }
        }
        final preds = decoded['predictions'];
        if (preds is List && preds.isNotEmpty) {
          final first = preds.first;
          if (first is Map) {
            for (final key in ['summary', 'tagline', 'text', 'timeframe']) {
              final v = first[key];
              if (v is String && v.trim().isNotEmpty) {
                return v.trim();
              }
            }
          } else if (first is String && first.trim().isNotEmpty) {
            return first.trim();
          }
        }
      } else if (decoded is List && decoded.isNotEmpty) {
        final first = decoded.first;
        if (first is String && first.trim().isNotEmpty) {
          return first.trim();
        }
      }
    } catch (_) {
      // Fall through to artefact-stripping fallback below.
    }

    // Last-ditch: remove obvious JSON syntax so the user sees something
    // readable rather than `{"predictions":[{...`.
    final stripped = body
        .replaceAll(RegExp(r'[\{\}\[\]"]'), '')
        .replaceAll(RegExp(r'\s*,\s*'), ' · ')
        .replaceAll(RegExp(r'\s*:\s*'), ': ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (stripped.isNotEmpty) {
      return stripped;
    }
    return null;
  }

  // 2. YAML-style flat key:value detection — prediction-card ONLY, see
  // [allowYamlHeuristic] doc above for why chat must never reach this.
  // Heuristic: 1+ lines starting with "snake_case_word:" suggests Gemini
  // chose a structured shape despite the prompt forbidding JSON.
  final keyValuePattern = RegExp(r'^[a-z_][a-z_0-9]*\s*:', multiLine: true);
  final matches =
      allowYamlHeuristic ? keyValuePattern.allMatches(trimmed).toList() : const [];
  if (matches.isNotEmpty) {
    final lines = trimmed.split('\n');
    String? bestProseLine;

    for (final line in lines) {
      final colonIdx = line.indexOf(':');
      if (colonIdx == -1) continue;
      final key = line.substring(0, colonIdx).trim();
      // Only treat as a "key" if it looks like a snake_case identifier
      if (!RegExp(r'^[a-z_][a-z_0-9]*$').hasMatch(key)) continue;
      final value = line.substring(colonIdx + 1).trim();

      // Pick the longest value that looks like prose (>20 chars, has spaces)
      if (value.length > 20 && value.contains(' ')) {
        if (bestProseLine == null || value.length > bestProseLine.length) {
          bestProseLine = value;
        }
      }
    }

    if (bestProseLine != null) {
      return bestProseLine;
    }

    // No long prose value — strip keys, join values
    final values = <String>[];
    for (final line in lines) {
      final colonIdx = line.indexOf(':');
      if (colonIdx == -1) {
        final trimmedLine = line.trim();
        if (trimmedLine.isNotEmpty) values.add(trimmedLine);
        continue;
      }
      final value = line.substring(colonIdx + 1).trim();
      if (value.isNotEmpty) values.add(value);
    }
    if (values.isNotEmpty) {
      return values.join(' · ');
    }
  }

  // 3. Plain prose — pass through unchanged (same identity as raw).
  return raw;
}

class PredictionData {
  final String? predictionText;
  final DateTime? generatedAt;
  final bool canRefresh; // PRO: monthly, or whenever isStale
  final bool isStale; // Goal changed and the text was not regenerated

  const PredictionData({
    this.predictionText,
    this.generatedAt,
    this.canRefresh = false,
    this.isStale = false,
  });
}

class PredictionNotifier extends Notifier<PredictionData> {
  /// Sanitises a prediction_text value stored in Hive.
  ///
  /// Gemini sometimes returns JSON (e.g. `{"predictions":[...]}`) or YAML-
  /// style flat key:value output (e.g. `outcome_3_months: weight_kg:77.5`)
  /// even when the prompt asks for plain prose. Rather than showing raw
  /// structured text in the card, this method:
  ///   1. Handles JSON / code-fence shapes (existing logic).
  ///   2. NEW (F4): detects YAML-style snake_case key:value lines and
  ///      extracts the longest prose value, or joins stripped values.
  ///   3. Returns plain prose unchanged.
  ///
  /// The cleaned value is written back to Hive via [_writeBackToHive] so
  /// the decode path runs at most once per stored value.
  ///
  /// Thin wrapper (A2a, 2026-09-21): the detection/stripping logic itself
  /// now lives in the PURE, Hive-free [detectAndStripJsonShapedReply], so the
  /// chat-reply path can reuse it without this method's Hive write-back —
  /// see that function's doc for why reusing THIS method directly would have
  /// been a data-corruption hazard.
  static String? _sanitisePredictionText(String? raw) {
    final cleaned = detectAndStripJsonShapedReply(raw);
    // `cleaned == raw` (identity) means the plain-prose passthrough ran —
    // matches the original's behavior of returning `raw` unchanged with no
    // write-back. Any other non-null result came from an actual cleaning
    // branch and must be persisted, exactly as the original did inline.
    if (cleaned != null && cleaned != raw) {
      _writeBackToHive(cleaned);
    }
    return cleaned;
  }

  /// Writes a sanitised prediction text back to Hive so the decode path
  /// runs at most once per stored value. Non-fatal — caller still gets the
  /// cleaned string even if the write fails.
  static void _writeBackToHive(String cleaned) {
    try {
      MigratedKey.write('prediction_text', cleaned);
    } catch (_) {
      // Non-fatal — caller still gets the cleaned string.
    }
  }

  @override
  PredictionData build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    final rawText = MigratedKey.read<String>('prediction_text');
    final predText = _sanitisePredictionText(rawText);
    // _sanitisePredictionText calls _writeBackToHive internally when it
    // transforms the value, so we only need a fallback put here for the
    // case where predText != rawText but no write was done (shouldn't
    // happen, but kept for safety).
    if (predText != null && predText != rawText) {
      MigratedKey.write('prediction_text', predText);
    }
    final predDateRaw = MigratedKey.read<String>('prediction_date');
    final predDate =
        predDateRaw != null ? DateTime.tryParse(predDateRaw) : null;
    final isStale = MigratedKey.read<bool>('prediction_stale') == true;

    // A7 / B5 D9-D10 — canonical provider path.
    // OI-44 Unit 6 — PURE read: this is a Notifier build().
    final isPro = ref.read(subscriptionServiceProvider).proStateSnapshot();

    final canRefresh = PredictionService.refreshEnabled(
      isPro: isPro,
      generatedAt: predDate,
      isStale: isStale,
      now: DateTime.now(),
    );

    // Monthly auto-refresh for PRO: if prediction is >30 days old, trigger
    // regeneration in a post-frame callback so the UI renders first.
    final genAtRaw = MigratedKey.read<String>('prediction_generated_at');
    final genAt = genAtRaw != null ? DateTime.tryParse(genAtRaw) : predDate;
    if (isPro && genAt != null) {
      final daysSinceGen = DateTime.now().difference(genAt).inDays;
      if (daysSinceGen >= 30) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _autoRefresh();
        });
      }
    }

    return PredictionData(
      predictionText: predText,
      generatedAt: predDate,
      canRefresh: canRefresh,
      isStale: isStale,
    );
  }

  Future<void> _autoRefresh() async {
    // automatic: one attempt per IST day, shared with the goal-change
    // regenerate; a rebuild while it runs joins it (PredictionAttemptGate).
    final outcome = await PredictionService.instance
        .regeneratePrediction(automatic: true);
    if (outcome == PredictionRefreshOutcome.success) {
      ref.invalidateSelf();
    }
  }

  /// Test-only forwarder — exposes [_sanitisePredictionText] so that
  /// [PredictionNotifierTestExports] can unit-test the sanitiser without
  /// production code needing to know the forwarder exists.
  @visibleForTesting
  static String? sanitisePredictionTextForTest(String? raw) =>
      _sanitisePredictionText(raw);
}

final predictionProvider =
    NotifierProvider<PredictionNotifier, PredictionData>(
        PredictionNotifier.new);

// ── Contextual Quick Prompts ────────────────────────────────────

final contextualPromptsProvider = Provider<List<String>>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
  // It reads a box straight, and its watched chatHistoryProvider serves [] there.
  if (token == '<anon>') return const <String>[];
  // Watch chatHistory so prompts refresh after user sends a message (C5)
  ref.watch(chatHistoryProvider);
  return AiCoachRepository.instance.getContextualPrompts();
});

// ── Coach Insight ───────────────────────────────────────────────

final coachInsightProvider = Provider<String>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
  // A raw box read throws there; serve the empty value, and the token
  // flipping back re-runs this with the real data.
  if (token == '<anon>') return '';
  final insight = AiCoachRepository.instance.getLatestInsight();
  if (insight.isNotEmpty) return insight;
  return 'Start chatting with your AI coach to get personalised fitness insights and tips!';
});

// ── Conversational Logging: Pending Actions ─────────────────────

/// Types of instant log actions the AI can trigger.
enum LogActionType { water, weight, food, sleep, measurement }

/// A pending log action detected by the AI, awaiting user confirmation.
class PendingLogAction {
  final String id;
  final LogActionType type;
  final Map<String, dynamic> data;
  final String displayText;
  bool isLogged;
  bool isDismissed;

  /// When the card was created (OI-493): a food tag logs on this instant's
  /// IST day, because its card can be confirmed after midnight (a 5 s
  /// countdown before OI-348 Landing 3b; now a tap within the hour).
  final DateTime createdAt;

  /// OI-664: the coach reply (its Hive key) this card was made for, set by
  /// `addActions`. Null for a card made with no reply key.
  String? replyKey;

  /// OI-348 Landing 3b: how long a food card waits for CONFIRM, the coach
  /// tool's own intent TTL (`pending_tool_intents_provider.dart`).
  static const Duration foodCardTtl = Duration(hours: 1);

  /// Whether this is a food card past [foodCardTtl] at [now] (pass
  /// `nowWall()`, the clock [createdAt] is stamped with). DERIVED, never
  /// stored: a stale card shows `Expired` and its tap writes nothing
  /// (`LogConfirmCard`), and `addActions` drops it unless its save runs.
  /// Only with the meal card on: the kill switch keeps the 5 s card.
  bool isStaleFood(DateTime now) =>
      type == LogActionType.food &&
      coachMealItemsCardEnabled() &&
      now.difference(createdAt) > foodCardTtl;

  PendingLogAction({
    required this.id,
    required this.type,
    required this.data,
    required this.displayText,
    this.isLogged = false,
    this.isDismissed = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? nowWall();
}

class PendingLogActionsNotifier extends Notifier<List<PendingLogAction>> {
  /// Keeps ids unique inside one response: two actions of one type parsed in
  /// the same millisecond used to share an id, so confirming (or skipping) one
  /// card marked the other too.
  int _actionSeq = 0;

  @override
  List<PendingLogAction> build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    return [];
  }

  /// Parse raw actions from AI response and add to pending list.
  /// Routes `confirm_workout_log` to [WorkoutDraftNotifier] instead.
  ///
  /// audit-fixwave 2026-07-02 / F1 (+ B-pass fix) — [coverage] describes which
  /// legacy `actions[]` entries are already covered by a typed tool intent in
  /// the SAME response, so exactly ONE confirm affordance renders (the guarded
  /// typed ToolConfirmCard) instead of two that both write the same log — the
  /// coach double-log P1 (a "log 3 sets bench" response emitted both a
  /// `confirm_workout_log` legacy action AND a `log_set` typed intent; tapping
  /// both wrote 6 sets).
  ///
  /// WORKOUT is exercise-NAME aware (B-pass): `confirm_workout_log` carries an
  /// exercises[] ARRAY while `log_set` covers ONE exercise. The draft is
  /// suppressed ONLY when EVERY one of its exercises is covered by a log_set
  /// intent — a partially-covered multi-exercise draft is KEPT, because dropping
  /// it would silently LOSE the uncovered exercises (a double-log of the covered
  /// overlap is recoverable; loss is not). When an exercise can't be resolved we
  /// treat it as NOT covered → keep the draft (never suppress on uncertainty).
  /// Food (`log_meal_by_text`) has no array asymmetry (server emits one meal tag
  /// max), so a boolean suffices. Non-overlapping kinds (water/weight/sleep/
  /// measurement — no typed twin) are never suppressed. Kill-switch
  /// `disable_coach_log_dedup` reverts to the legacy dual-path.
  void addActions(
    List<Map<String, dynamic>> rawActions,
    Ref ref, {
    TypedLogCoverage coverage = TypedLogCoverage.empty,
    String? replyKey,
  }) {
    // OI-664: a tag action dropped because a typed card covers it is noted
    // per reply, so only then does a live typed card keep the tag sentence.
    void noteCovered() {
      if (replyKey == null) return;
      ref.read(coachTagCoveredProvider.notifier).add(replyKey);
    }

    var dedupOff = false;
    try {
      dedupOff =
          HiveService.instance.configBox.get('disable_coach_log_dedup') == true;
    } catch (_) {
      // configBox unavailable (e.g. unit tests) — dedup stays ON (fix-active).
    }
    final cov = dedupOff ? TypedLogCoverage.empty : coverage;
    dropStaleFood();
    for (final raw in rawActions) {
      if (raw['action'] == 'confirm_workout_log') {
        final data = raw['data'];
        if (data is Map<String, dynamic>) {
          final exs = (data['exercises'] as List?) ?? const [];
          final draftNames = exs
              .whereType<Map>()
              .map((e) => (e['name'] ?? '').toString().toLowerCase().trim())
              .where((s) => s.isNotEmpty)
              .toSet();
          // Suppress ONLY when EVERY draft exercise is covered by a log_set
          // intent; else KEEP the draft (no exercise is lost).
          final fullyCovered = draftNames.isNotEmpty &&
              draftNames.every(cov.workoutExerciseNames.contains);
          if (fullyCovered) {
            noteCovered();
            continue;
          }
          ref
              .read(workoutDraftProvider.notifier)
              .setDraft(data, replyKey: replyKey);
        }
        continue;
      }
      // Typed `log_meal_by_text` intent covers this food log — skip the legacy action.
      if (raw['action'] == 'log_food' && cov.foodCovered) {
        noteCovered();
        continue;
      }
      final action = _parse(raw);
      if (action != null) {
        action.replyKey = replyKey;
        state = [...state, action];
      }
    }
  }

  /// OI-348 Landing 3b: a food card waits for CONFIRM with no timer, so one
  /// left untapped would sit in the chat for the whole session. Each new
  /// reply removes the food cards past their hour (B-pass F1: called on
  /// EVERY reply by the three reply paths, with or without tags, and again
  /// by [addActions]), never one already logged or whose save is still
  /// running (`markLogged` must still find it). Removed, not dismissed:
  /// dismissed fades a mounted card to nothing and feeds [removeSettled].
  void dropStaleFood() {
    final now = nowWall();
    final kept = state
        .where((a) =>
            a.isLogged ||
            !a.isStaleFood(now) ||
            ConversationalLogHandler.isInFlight(a.id))
        .toList();
    if (kept.length != state.length) state = kept;
  }

  void markLogged(String id) {
    state = state.map((a) => a.id == id ? (a..isLogged = true) : a).toList();
  }

  void dismiss(String id) {
    state =
        state.map((a) => a.id == id ? (a..isDismissed = true) : a).toList();
  }

  void removeSettled() {
    state = state.where((a) => !a.isLogged && !a.isDismissed).toList();
  }

  PendingLogAction? _parse(Map<String, dynamic> raw) {
    final action = raw['action'] as String?;
    final data = raw['data'];
    if (action == null || data is! Map<String, dynamic>) return null;

    final id = '${DateTime.now().millisecondsSinceEpoch}_${_actionSeq++}_$action';

    switch (action) {
      case 'log_water':
        final ml = (data['ml'] as num?)?.toInt() ?? 0;
        if (ml <= 0 || ml > 5000) return null;
        return PendingLogAction(
          id: id,
          type: LogActionType.water,
          data: data,
          displayText: '${ml}ml water',
        );

      case 'log_weight':
        final kg = (data['weight_kg'] as num?)?.toDouble() ?? 0;
        if (kg < 20 || kg > 300) return null;
        return PendingLogAction(
          id: id,
          type: LogActionType.weight,
          data: data,
          displayText: '${kg.toStringAsFixed(1)} kg',
        );

      case 'log_food':
        // OI-493: the tag writes the coach's own estimate, so a tag with no
        // usable calories shows no card (it used to save a food-database
        // match or an invented 200 kcal). Counted, never silent.
        // OI-348 Landing 3b: usable items[] alone are enough (card ON).
        final items = coachItemsFromTag(data);
        if (items == null) {
          unawaited(ErrorTelemetry.logEvent(
              'coach_food_tag_dropped_no_calories'));
          return null;
        }
        // B-pass F3: a listed food the parse skipped is counted, never silent.
        final unusable = coachTagUnusableItemCount(data);
        if (unusable > 0) {
          unawaited(ErrorTelemetry.logEvent('coach_food_tag_items_partial',
              message: 'skipped=$unusable'));
        }
        final createdAt = nowWall();
        final meal = resolveCoachMealSlot(coachMealTypeOf(data), createdAt);
        final cap = meal[0].toUpperCase() + meal.substring(1);
        final flat = coachItemFromTag(data);
        final name = flat?.name ??
            NutritionReadService.shortMealDisplayName({
              'items': [
                for (final i in items) {'name': i.name},
              ],
            });
        return PendingLogAction(
          id: id,
          type: LogActionType.food,
          data: data,
          displayText: '$name — $cap',
          createdAt: createdAt,
        );

      case 'log_sleep':
        final hrs = (data['duration_hrs'] as num?)?.toDouble() ?? 0;
        if (hrs <= 0 || hrs > 24) return null;
        return PendingLogAction(
          id: id,
          type: LogActionType.sleep,
          data: data,
          displayText: '${hrs.toStringAsFixed(1)}h sleep',
        );

      case 'log_measurement':
        // L2b Landing A: `is` checks, never casts. The model's JSON can carry a
        // wrong-typed field ("82", true, []) and a String stays a String through
        // the proxy; a cast throws here inside send's try, the error bubble
        // replaces the reply that was shown, and the later actions and the typed
        // intents of that response are lost.
        final rawType = data['type'];
        final type = rawType is String ? rawType : '';
        final rawValue = data['value_cm'];
        final valueCm = rawValue is num ? rawValue.toDouble() : null;
        if (!isBodyMeasurementSite(type)) return null;
        if (valueCm == null || !isValidBodyMeasurementCm(type, valueCm)) {
          // The bounds are live with no lever, so a model that forgets to
          // convert inches, or writes the number as a string (which used to
          // throw and be logged by the send catch), would otherwise drop the
          // card silently. The event carries the site and below / above /
          // nonfinite / wrongtype, never the value; a missing or null value
          // stays silent (the message is null for it).
          final rejected = measurementRejectionMessage('chat', type, rawValue);
          if (rejected != null) {
            unawaited(ErrorTelemetry.logEvent('measurement_value_rejected',
                message: rejected));
          }
          return null;
        }
        final cap = type.isEmpty ? '' : type[0].toUpperCase() + type.substring(1);
        return PendingLogAction(
          id: id,
          type: LogActionType.measurement,
          data: data,
          displayText: '$cap: ${valueCm.toStringAsFixed(1)}cm',
        );

      default:
        return null;
    }
  }
}

/// audit-fixwave 2026-07-02 / F1 (+ B-pass) — coverage of legacy `actions[]`
/// entries by typed tool intents in the SAME AI response. Workout is
/// exercise-NAME aware: [workoutExerciseNames] holds the lowercased names of the
/// exercises the `log_set` intents cover (resolved from their `exerciseId` via
/// the local exercise library). A `confirm_workout_log` draft is suppressed by
/// [PendingLogActionsNotifier.addActions] ONLY when EVERY draft exercise is in
/// this set — a partially-covered multi-exercise draft is kept so no exercise is
/// lost. [foodCovered] is true when a `log_meal_by_text` intent is present (food
/// has no array asymmetry). Every other legacy action (water/weight/sleep/
/// measurement) has no typed twin and is never suppressed.
class TypedLogCoverage {
  final Set<String> workoutExerciseNames;
  final bool foodCovered;
  const TypedLogCoverage(this.workoutExerciseNames, this.foodCovered);
  static const TypedLogCoverage empty = TypedLogCoverage(<String>{}, false);
}

TypedLogCoverage typedLogCoverage(List<ToolIntent> intents) {
  final names = <String>{};
  var food = false;
  for (final i in intents) {
    if (i.type == 'log_set') {
      final id = (i.payload['exerciseId'] ?? '').toString();
      final n = _resolveExerciseNameForDedup(id);
      if (n != null && n.trim().isNotEmpty) names.add(n.toLowerCase().trim());
    } else if (i.type == 'log_meal_by_text') {
      food = true;
    }
  }
  return TypedLogCoverage(names, food);
}

/// Resolve a `log_set` exerciseId → exercise name via the local library (mirrors
/// ToolDispatcher._resolveExerciseName). Returns null when unresolved — the
/// caller then treats the exercise as NOT covered and KEEPS the draft (never
/// suppress on uncertainty).
String? _resolveExerciseNameForDedup(String exerciseId) {
  if (exerciseId.isEmpty) return null;
  try {
    final lib = HiveService.instance.exerciseBox.get(exerciseId);
    if (lib is Map && lib['name'] is String) return lib['name'] as String;
    final custom = HiveService.instance.customBox.get(exerciseId);
    if (custom is Map && custom['name'] is String) return custom['name'] as String;
  } catch (_) {
    // Hive unavailable (tests) — unresolved → keep the draft.
  }
  return null;
}

final pendingLogActionsProvider =
    NotifierProvider<PendingLogActionsNotifier, List<PendingLogAction>>(
        PendingLogActionsNotifier.new);

// ── Conversational Logging: Workout Draft ───────────────────────

/// A single set in a draft workout exercise.
class DraftSet {
  double? weightKg;
  int? reps;
  int? durationSecs;
  double? distanceKm;

  DraftSet({this.weightKg, this.reps, this.durationSecs, this.distanceKm});
}

/// A single exercise in a draft workout.
class DraftExercise {
  String name;
  String loggingType; // weight_reps, bodyweight_reps, timed, cardio
  List<DraftSet> sets;
  int? durationMins; // cardio only
  double? distanceKm; // cardio only

  DraftExercise({
    required this.name,
    required this.loggingType,
    required this.sets,
    this.durationMins,
    this.distanceKm,
  });
}

/// Where the chat workout card is after its last CONFIRM (B',
/// docs/plans/train-coach-log-refresh.md).
///
/// Coach workout parity 1b (OI-490): `savedAwaitingComplete` (a partial
/// planned day today: the completion tile is up) and `savedNotCounted` (a
/// rest / moved / no-plan day: saved, never a counted workout).
/// `savedDayNotMarked` is a failed mark or a partial PAST day.
enum DraftCardStatus {
  pending,
  saved,
  savedDayNotMarked,
  savedAwaitingComplete,
  savedNotCounted,
  partial,
  noneSaved,
}

/// What the coach-day rule did with the card's day (1b, OI-490;
/// `decideCoachDay`). `none`: nothing saved yet.
enum DraftDayState {
  completed,
  awaitingComplete,
  notCounted,
  pastNotMarked,
  markFailed,
  none,
}

/// The saved status a fully-saved card shows for [d].
DraftCardStatus savedStatusFor(DraftDayState d) {
  switch (d) {
    case DraftDayState.completed:
    case DraftDayState.none:
      return DraftCardStatus.saved;
    case DraftDayState.awaitingComplete:
      return DraftCardStatus.savedAwaitingComplete;
    case DraftDayState.notCounted:
      return DraftCardStatus.savedNotCounted;
    case DraftDayState.pastNotMarked:
    case DraftDayState.markFailed:
      return DraftCardStatus.savedDayNotMarked;
  }
}

/// True for every state that shows `Workout logged` (the sets were saved):
/// such a card can neither be re-submitted nor edited.
bool isSavedDraftStatus(DraftCardStatus s) =>
    s == DraftCardStatus.saved ||
    s == DraftCardStatus.savedDayNotMarked ||
    s == DraftCardStatus.savedAwaitingComplete ||
    s == DraftCardStatus.savedNotCounted;

/// A complete workout draft awaiting user confirmation. Immutable: every
/// change goes through [WorkoutDraftNotifier], which the card watches.
class WorkoutDraft {
  final String id;
  final List<DraftExercise> exercises;

  /// When the draft was created. The submit writes to [firstAttemptAt].
  final DateTime date;
  final bool isSubmitting;
  final DraftCardStatus status;

  /// Every exercise saved from this card, across attempts.
  final List<String> savedNames;

  /// Every exercise skipped for having no usable set, across attempts.
  final List<String> skippedNames;

  /// The partial / none-saved line, or null (an edit clears it).
  final String? note;
  final int failedAttempt;

  /// The date the first CONFIRM wrote to; every retry reuses it.
  final DateTime? firstAttemptAt;
  final bool hasHeldDraft;
  final bool appliedFromHold;

  /// OI-664: the coach reply (its Hive key) this draft was made for, and the
  /// reply of the card HELD behind it (derived by `_emit`, like
  /// [hasHeldDraft]). Both are state so the chat can read them.
  final String? replyKey;
  final String? heldReplyKey;

  /// What the coach-day rule did with the day (1b), and the counts the
  /// awaiting line shows.
  final DraftDayState dayState;
  final int dayPlannedCount;
  final int dayLoggedCount;

  /// The "Sets saved. Day not marked done." line applies: the mark failed,
  /// or the day is a partial PAST day (decision F).
  bool get dayNotMarked =>
      dayState == DraftDayState.markFailed ||
      dayState == DraftDayState.pastNotMarked;

  const WorkoutDraft({
    required this.id,
    required this.exercises,
    required this.date,
    this.isSubmitting = false,
    this.status = DraftCardStatus.pending,
    this.savedNames = const [],
    this.skippedNames = const [],
    this.note,
    this.failedAttempt = 0,
    this.firstAttemptAt,
    this.hasHeldDraft = false,
    this.appliedFromHold = false,
    this.dayState = DraftDayState.none,
    this.dayPlannedCount = 0,
    this.dayLoggedCount = 0,
    this.replyKey,
    this.heldReplyKey,
  });

  static const Object _keep = Object();

  WorkoutDraft copyWith({
    List<DraftExercise>? exercises,
    bool? isSubmitting,
    DraftCardStatus? status,
    List<String>? savedNames,
    List<String>? skippedNames,
    Object? note = _keep,
    int? failedAttempt,
    DateTime? firstAttemptAt,
    bool? hasHeldDraft,
    bool? appliedFromHold,
    DraftDayState? dayState,
    int? dayPlannedCount,
    int? dayLoggedCount,
    Object? heldReplyKey = _keep,
  }) =>
      WorkoutDraft(
        id: id,
        exercises: exercises ?? this.exercises,
        date: date,
        isSubmitting: isSubmitting ?? this.isSubmitting,
        status: status ?? this.status,
        savedNames: savedNames ?? this.savedNames,
        skippedNames: skippedNames ?? this.skippedNames,
        note: identical(note, _keep) ? this.note : note as String?,
        failedAttempt: failedAttempt ?? this.failedAttempt,
        firstAttemptAt: firstAttemptAt ?? this.firstAttemptAt,
        hasHeldDraft: hasHeldDraft ?? this.hasHeldDraft,
        appliedFromHold: appliedFromHold ?? this.appliedFromHold,
        dayState: dayState ?? this.dayState,
        dayPlannedCount: dayPlannedCount ?? this.dayPlannedCount,
        dayLoggedCount: dayLoggedCount ?? this.dayLoggedCount,
        replyKey: replyKey,
        heldReplyKey: identical(heldReplyKey, _keep)
            ? this.heldReplyKey
            : heldReplyKey as String?,
      );
}

List<String> _unionNames(List<String> a, List<String> b) =>
    [...a, ...b.where((n) => !a.contains(n))];

class WorkoutDraftNotifier extends Notifier<WorkoutDraft?> {
  static int _idSeq = 0;

  /// How long the saved card stays before it clears (or the held card shows).
  @visibleForTesting
  static Duration Function(bool hasNote) savedHoldFor = defaultSavedHoldFor;
  static Duration defaultSavedHoldFor(bool hasNote) =>
      Duration(milliseconds: hasNote ? 4000 : 1500);

  /// A coach card that arrived while this one was saving or had failed.
  Map<String, dynamic>? _heldDraftData;

  /// OI-664: the reply key of [_heldDraftData]; set, replaced and cleared with it.
  String? _heldReplyKey;
  Timer? _holdTimer;

  @override
  WorkoutDraft? build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // The instance is reused across rebuilds (riverpod 3.2.1), so private
    // state is reset here: a held card never crosses accounts. The hold
    // timer is cancelled by the dispose hook, which a rebuild runs first.
    _heldDraftData = null;
    _heldReplyKey = null;
    ref.onDispose(_cancelTimer);
    return null;
  }

  @visibleForTesting
  bool get hasPendingClear => _holdTimer?.isActive ?? false;

  void _cancelTimer() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  /// Every state write: the held-card flag is derived, so no transition can
  /// drop the notice.
  void _emit(WorkoutDraft? d) {
    state = d?.copyWith(
        hasHeldDraft: _heldDraftData != null,
        heldReplyKey: _heldDraftData == null ? null : _heldReplyKey);
  }

  WorkoutDraft? _parseDraft(Map<String, dynamic> data, {String? replyKey}) {
    final rawExercises = data['exercises'] as List? ?? [];
    final exercises =
        rawExercises.map(_parseExercise).whereType<DraftExercise>().toList();
    if (exercises.isEmpty) return null;
    final now = DateTime.now();
    return WorkoutDraft(
      // The counter keeps two drafts from one response distinct.
      id: 'wdraft_${now.millisecondsSinceEpoch}_${_idSeq++}',
      exercises: exercises,
      date: now,
      replyKey: replyKey,
    );
  }

  /// A new coach card. It replaces the current one only while that one is
  /// untouched (pending, never tried); otherwise it is HELD until the current
  /// card resolves (a later arrival replaces an earlier held one).
  void setDraft(Map<String, dynamic> data, {String? replyKey}) {
    final cur = state;
    final untouched = cur == null ||
        (cur.status == DraftCardStatus.pending &&
            cur.failedAttempt == 0 &&
            cur.savedNames.isEmpty &&
            !cur.isSubmitting);
    if (!untouched) {
      if (_parseDraft(data) == null) return;
      _heldDraftData = data;
      _heldReplyKey = replyKey;
      _emit(cur);
      return;
    }
    final d = _parseDraft(data, replyKey: replyKey);
    if (d == null) return;
    _emit(d);
  }

  /// Starts a submit of draft [id]. Returns the date to write to (the first
  /// attempt's date on a retry), or null when [id] is not the current draft,
  /// a submit is already running, or the card is saved.
  DateTime? beginSubmit(String id, DateTime now) {
    final cur = state;
    if (cur == null || cur.id != id || cur.isSubmitting) return null;
    if (isSavedDraftStatus(cur.status)) return null;
    final at = cur.firstAttemptAt ?? now;
    _emit(cur.copyWith(isSubmitting: true, firstAttemptAt: at));
    return at;
  }

  /// Clears the submitting flag if a submit ended without a result.
  void endSubmit(String id) {
    final cur = state;
    if (cur == null || cur.id != id || !cur.isSubmitting) return;
    _emit(cur.copyWith(isSubmitting: false));
  }

  /// Every exercise saved (or was skipped): the card shows `Workout logged`
  /// for the hold, then clears or shows the held card.
  void markSaved(
    String id, {
    required DraftDayState dayState,
    int plannedCount = 0,
    int loggedCount = 0,
    List<String> skippedNames = const [],
  }) {
    final cur = state;
    if (cur == null || cur.id != id) return;
    final skipped = _unionNames(cur.skippedNames, skippedNames);
    final status = savedStatusFor(dayState);
    _emit(cur.copyWith(
      isSubmitting: false,
      status: status,
      skippedNames: skipped,
      note: null,
      dayState: dayState,
      dayPlannedCount: plannedCount,
      dayLoggedCount: loggedCount,
    ));
    _cancelTimer();
    // Every state but a plain `saved` carries a line the user must read
    // (1b: the awaiting / not-counted / not-marked lines hold 4 s, not 1.5 s).
    final hasNote = status != DraftCardStatus.saved || skipped.isNotEmpty;
    _holdTimer = Timer(savedHoldFor(hasNote), () => _onHoldEnd(id));
  }

  /// Some exercises failed: the card keeps only those, by index, and names
  /// what was saved so far. [dayState] is what the coach-day rule did with
  /// the day for what DID save (the not-marked line shows only for a failed
  /// mark or a partial past day).
  void keepFailed(
    String id,
    List<int> failedIndices,
    List<String> savedThisAttempt, {
    required DraftDayState dayState,
    int plannedCount = 0,
    int loggedCount = 0,
    List<String> skippedNames = const [],
  }) {
    final cur = state;
    if (cur == null || cur.id != id) return;
    final kept = [
      for (final i in failedIndices)
        if (i >= 0 && i < cur.exercises.length) cur.exercises[i],
    ];
    final saved = _unionNames(cur.savedNames, savedThisAttempt);
    _emit(cur.copyWith(
      exercises: kept,
      isSubmitting: false,
      status: saved.isEmpty
          ? DraftCardStatus.noneSaved
          : DraftCardStatus.partial,
      savedNames: saved,
      skippedNames: _unionNames(cur.skippedNames, skippedNames),
      note: formatDraftNote(
        savedNames: saved,
        failedNames: [for (final e in kept) e.name],
      ),
      failedAttempt: cur.failedAttempt + 1,
      dayState: dayState,
      dayPlannedCount: plannedCount,
      dayLoggedCount: loggedCount,
    ));
  }

  void _onHoldEnd(String id) {
    if (!ref.mounted) return;
    final cur = state;
    if (cur == null || cur.id != id) return;
    _holdTimer = null;
    _applyHeldOrClear();
  }

  void _applyHeldOrClear() {
    final held = _heldDraftData;
    final heldKey = _heldReplyKey;
    _heldDraftData = null;
    _heldReplyKey = null;
    final next =
        held == null ? null : _parseDraft(held, replyKey: heldKey);
    _emit(next?.copyWith(appliedFromHold: true));
  }

  /// The card's announcement of a held card has been sent.
  void consumeHoldAnnouncement(String id) {
    final cur = state;
    if (cur == null || cur.id != id || !cur.appliedFromHold) return;
    _emit(cur.copyWith(appliedFromHold: false));
  }

  /// An edit from the sheet opened on draft [draftId]. A sheet left open
  /// across a new draft, a running submit, or a saved card changes nothing.
  void updateSet(
      String draftId, int exerciseIndex, int setIndex, DraftSet updated) {
    final cur = state;
    if (cur == null || cur.id != draftId) return;
    if (cur.isSubmitting || isSavedDraftStatus(cur.status)) return;
    final exercises = List<DraftExercise>.from(cur.exercises);
    if (exerciseIndex >= exercises.length) return;
    final sets = List<DraftSet>.from(exercises[exerciseIndex].sets);
    if (setIndex >= sets.length) return;
    sets[setIndex] = updated;
    exercises[exerciseIndex] = DraftExercise(
      name: exercises[exerciseIndex].name,
      loggingType: exercises[exerciseIndex].loggingType,
      sets: sets,
      durationMins: exercises[exerciseIndex].durationMins,
      distanceKm: exercises[exerciseIndex].distanceKm,
    );
    _emit(cur.copyWith(exercises: exercises, note: null));
  }

  /// DISCARD: drops the card, then shows the held card if one is waiting.
  void discard() {
    _cancelTimer();
    _applyHeldOrClear();
  }

  DraftExercise? _parseExercise(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final name = map['name'] as String?;
    final loggingType = map['logging_type'] as String? ?? 'weight_reps';
    if (name == null || name.isEmpty) return null;

    if (loggingType == 'cardio') {
      return DraftExercise(
        name: name,
        loggingType: loggingType,
        sets: [],
        durationMins: (map['duration_mins'] as num?)?.toInt(),
        distanceKm: (map['distance_km'] as num?)?.toDouble(),
      );
    }

    final rawSets = map['sets'] as List? ?? [];
    final sets = rawSets.map((s) {
      if (s is! Map) return DraftSet();
      final sm = Map<String, dynamic>.from(s);
      return DraftSet(
        weightKg: (sm['weight_kg'] as num?)?.toDouble(),
        reps: (sm['reps'] as num?)?.toInt(),
        durationSecs: (sm['duration_secs'] as num?)?.toInt(),
        distanceKm: (sm['distance_km'] as num?)?.toDouble(),
      );
    }).toList();

    return DraftExercise(
      name: name,
      loggingType: loggingType,
      sets: sets,
    );
  }
}

final workoutDraftProvider =
    NotifierProvider<WorkoutDraftNotifier, WorkoutDraft?>(
        WorkoutDraftNotifier.new);

// ── Test Exports (F4) ────────────────────────────────────────────

/// Exposes [PredictionNotifier.sanitisePredictionTextForTest] for unit tests.
/// Production code must never call this directly.
@visibleForTesting
class PredictionNotifierTestExports {
  static String? sanitise(String? raw) =>
      PredictionNotifier.sanitisePredictionTextForTest(raw);
}
