// Diagnose `a4d6f1` (founder web check 2026-12-09): the chat list drew every
// message first and then EVERY card and result pill after the newest bubble, so
// the green "Logged" pill of the first card sat under the NEXT message
// ("log 1 marigold biscuit" -> "Dismissed.") and read as a false success.
//
// `layoutChatRows` is the one place that orders the list: each card or pill goes
// directly under the reply that links it (`ChatMessage.toolIntents`, written in
// the same put as the reply, OI-654); a card no reply links (a legacy log card,
// the workout draft, an intent whose reply left the list) stays after the
// messages, in the order it had before. Pure, so a test pins the order without a
// widget tree.
library;

import '../models/tool_intent.dart';
import '../providers/ai_coach_provider.dart' show ChatMessage;

/// One row of the chat list.
sealed class ChatRow {
  const ChatRow();
}

/// The chat message at [index] of the message list.
class ChatMessageRow extends ChatRow {
  final int index;
  const ChatMessageRow(this.index);
}

/// A typed tool card or its result pill.
class ChatIntentRow extends ChatRow {
  final ToolIntent intent;
  const ChatIntentRow(this.intent);
}

/// The legacy instant-log card at [index] of the pending actions.
class ChatLegacyActionRow extends ChatRow {
  final int index;
  const ChatLegacyActionRow(this.index);
}

/// The multi-turn workout draft card.
class ChatWorkoutDraftRow extends ChatRow {
  const ChatWorkoutDraftRow();
}

/// The coach's own first line of the day, after everything else.
class ChatOpeningRow extends ChatRow {
  const ChatOpeningRow();
}

/// The rows of the chat list, in order. [visibleIntents] is already filtered
/// (`AiCoachScreen.filterVisibleIntents`); it keeps its own order inside each
/// group and in the tail.
List<ChatRow> layoutChatRows({
  required List<ChatMessage> messages,
  required List<ToolIntent> visibleIntents,
  required int legacyActionCount,
  required bool hasWorkoutDraft,
  bool hasOpening = false,
}) {
  // The LAST message that links an intent owns it (an id is linked once in
  // practice; the 60-second dedup reuse can carry one id on two rows).
  final owner = <String, int>{};
  for (var i = 0; i < messages.length; i++) {
    for (final ref in messages[i].toolIntents) {
      owner[ref.id] = i;
    }
  }
  // One pass over the intents: group by owner message (keeping their order),
  // the rest are the tail. An id is drawn once.
  final byOwner = <int, List<ToolIntent>>{};
  final tail = <ToolIntent>[];
  final seen = <String>{};
  for (final intent in visibleIntents) {
    if (!seen.add(intent.id)) continue;
    final at = owner[intent.id];
    if (at == null) {
      tail.add(intent);
    } else {
      (byOwner[at] ??= <ToolIntent>[]).add(intent);
    }
  }
  final rows = <ChatRow>[];
  for (var i = 0; i < messages.length; i++) {
    rows.add(ChatMessageRow(i));
    final own = byOwner[i];
    if (own != null) {
      for (final intent in own) {
        rows.add(ChatIntentRow(intent));
      }
    }
  }
  for (var j = 0; j < legacyActionCount; j++) {
    rows.add(ChatLegacyActionRow(j));
  }
  if (hasWorkoutDraft) rows.add(const ChatWorkoutDraftRow());
  for (final intent in tail) {
    rows.add(ChatIntentRow(intent));
  }
  if (hasOpening) rows.add(const ChatOpeningRow());
  return rows;
}

/// Whether a change of the visible tool intents should scroll the chat to the
/// bottom: only when a NEW card arrived. A card now sits under its own reply,
/// possibly mid-list; tapping APPLY or Skip on it changes its status, and
/// scrolling away would take the user's own result pill off the screen
/// (plan review a4d6f1, round 1). A new reply's card arrives with its chat
/// message, which scrolls anyway.
bool toolIntentChangeScrolls(List<ToolIntent>? prev, List<ToolIntent> next) {
  if (prev == null) return next.isNotEmpty;
  final known = {for (final i in prev) i.id};
  return next.any((i) => !known.contains(i.id));
}
