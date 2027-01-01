// Diagnose a4d6f1: a card or result pill sits directly under the reply that
// links it. The founder's web check (2026-12-09): "log 1 egg" -> Applied., then
// "log 1 marigold biscuit" -> Dismissed.; the first card's green "Logged" pill
// was drawn AFTER the second exchange and read as a false success.
//
// Mutants (each reddens a test below): the intents appended after all messages
// (the old order); an intent placed under the FIRST linking message instead of
// the last; an unlinked intent dropped; the tail order changed (legacy cards,
// draft, then orphan intents); `placed` not tracked (a card drawn twice).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent_ref.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart'
    show ChatMessage;
import 'package:icanbefitter/features/ai_coach/services/chat_row_layout.dart';

ToolIntent _intent(String id, ToolIntentStatus s) => ToolIntent(
      id: id,
      type: 'log_meal_by_text',
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.trivial,
      previewSummary: 'meal',
      createdAt: DateTime(2026, 12, 9, 10, 33),
      status: s,
    );

ChatMessage _user(String t) =>
    ChatMessage(text: t, isUser: true, timestamp: DateTime(2026, 12, 9, 10, 33));

ChatMessage _ai(String t, [List<String> links = const []]) => ChatMessage(
      text: t,
      isUser: false,
      timestamp: DateTime(2026, 12, 9, 10, 33),
      toolIntents: [
        for (final id in links) ToolIntentRef(id: id, type: 'log_meal_by_text'),
      ],
    );

/// A compact reading of the rows: `m<i>` a message, `i:<id>` an intent card,
/// `a<j>` a legacy card, `draft`.
String _read(List<ChatRow> rows) => rows.map((r) {
      if (r is ChatMessageRow) return 'm${r.index}';
      if (r is ChatIntentRow) return 'i:${r.intent.id}';
      if (r is ChatLegacyActionRow) return 'a${r.index}';
      return 'draft';
    }).join(' ');

void main() {
  test("the founder's order: each pill under its own reply, none after a "
      'later message', () {
    final rows = layoutChatRows(
      messages: [
        _user('log 1 egg'),
        _ai('Applied.', ['egg']),
        _user('log 1 marigold biscuit'),
        _ai('Dismissed.', ['biscuit']),
      ],
      visibleIntents: [
        _intent('egg', ToolIntentStatus.executed),
        _intent('biscuit', ToolIntentStatus.rejected),
      ],
      legacyActionCount: 0,
      hasWorkoutDraft: false,
    );
    expect(_read(rows), 'm0 m1 i:egg m2 m3 i:biscuit');
  });

  test('a live card waits right under its reply while the user types on', () {
    final rows = layoutChatRows(
      messages: [
        _user('log 1 egg'),
        _ai('Queued. Tap APPLY to log it.', ['egg']),
        _user('and a tea'),
      ],
      visibleIntents: [_intent('egg', ToolIntentStatus.pending)],
      legacyActionCount: 0,
      hasWorkoutDraft: false,
    );
    expect(_read(rows), 'm0 m1 i:egg m2');
  });

  test('two cards of one reply keep their order under it', () {
    final rows = layoutChatRows(
      messages: [
        _user('log curd and whey'),
        _ai('Queued. Tap APPLY on each card.', ['b', 'a']),
      ],
      visibleIntents: [
        _intent('a', ToolIntentStatus.pending),
        _intent('b', ToolIntentStatus.pending),
      ],
      legacyActionCount: 0,
      hasWorkoutDraft: false,
    );
    // The order of the filtered intent list, as before.
    expect(_read(rows), 'm0 m1 i:a i:b');
  });

  test('a card no reply links stays after the messages, after the legacy '
      'cards and the draft (the old tail order)', () {
    final rows = layoutChatRows(
      messages: [_user('hi'), _ai('Aye.')],
      visibleIntents: [_intent('orphan', ToolIntentStatus.pending)],
      legacyActionCount: 2,
      hasWorkoutDraft: true,
    );
    expect(_read(rows), 'm0 m1 a0 a1 draft i:orphan');
  });

  test('an id linked by two rows is drawn once, under the LAST one', () {
    final rows = layoutChatRows(
      messages: [
        _user('log 1 egg'),
        _ai('Queued. Tap APPLY to log it.', ['egg']),
        _ai('Queued. Tap APPLY to log it.', ['egg']),
      ],
      visibleIntents: [_intent('egg', ToolIntentStatus.pending)],
      legacyActionCount: 0,
      hasWorkoutDraft: false,
    );
    expect(_read(rows), 'm0 m1 m2 i:egg');
  });

  test('a link to an intent that is not visible draws nothing; no messages '
      'and no cards is an empty list', () {
    expect(
        _read(layoutChatRows(
          messages: [_user('x'), _ai('y', ['gone'])],
          visibleIntents: const [],
          legacyActionCount: 0,
          hasWorkoutDraft: false,
        )),
        'm0 m1');
    expect(
        layoutChatRows(
          messages: const [],
          visibleIntents: const [],
          legacyActionCount: 0,
          hasWorkoutDraft: false,
        ),
        isEmpty);
  });

  test('a duplicate id inside the visible list is drawn once; a legacy card '
      'does not move a linked card', () {
    final rows = layoutChatRows(
      messages: [_user('x'), _ai('Applied.', ['a'])],
      visibleIntents: [
        _intent('a', ToolIntentStatus.executed),
        _intent('a', ToolIntentStatus.executed),
        _intent('tail', ToolIntentStatus.pending),
      ],
      legacyActionCount: 1,
      hasWorkoutDraft: false,
    );
    expect(_read(rows), 'm0 m1 i:a a0 i:tail');
  });

  // Plan review a4d6f1 round 1 (MATERIAL): a card is mid-list now, so a status
  // change (APPLY, Skip, a prune) must NOT scroll the chat to the bottom and
  // take the user's own result pill off the screen; only a NEW card scrolls.
  group('toolIntentChangeScrolls', () {
    final a = _intent('a', ToolIntentStatus.pending);
    final aDone = _intent('a', ToolIntentStatus.executed);
    final b = _intent('b', ToolIntentStatus.pending);

    test('a new card scrolls', () {
      expect(toolIntentChangeScrolls([a], [a, b]), isTrue);
      expect(toolIntentChangeScrolls(const [], [a]), isTrue);
      expect(toolIntentChangeScrolls(null, [a]), isTrue);
    });

    test('a status change, a removal and no change do not scroll', () {
      expect(toolIntentChangeScrolls([a], [aDone]), isFalse);
      expect(toolIntentChangeScrolls([a, b], [a]), isFalse);
      expect(toolIntentChangeScrolls([a], [a]), isFalse);
      expect(toolIntentChangeScrolls(null, const []), isFalse);
    });
  });

  // The wiring (presence only; the order itself is the behavioural tests above).
  group('chat_area.dart wiring', () {
    final src = File('lib/features/ai_coach/screens/ai_coach/chat_area.dart')
        .readAsStringSync()
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');

    test('the list is built from layoutChatRows, not from message-count math',
        () {
      expect(RegExp(r'layoutChatRows\(').allMatches(src).length, 1);
      expect(src.contains('itemCount: rows.length'), isTrue);
      expect(src.contains('index < messages.length'), isFalse);
      expect(src.contains('totalItems'), isFalse);
    });

    test('every row kind is drawn, and the reply stamp reaches the settle', () {
      for (final k in [
        'ChatIntentRow',
        'ChatLegacyActionRow',
        'ChatWorkoutDraftRow',
        'ChatMessageRow',
      ]) {
        expect(RegExp('row is $k').allMatches(src).length, 1, reason: k);
      }
      // The stamp reaches the settle through the one bubble-text function
      // (B-pass d4bdf2a91: chat_area.dart only calls it).
      expect('final text = coachBubbleText('.allMatches(src).length, 1);
      expect(
          RegExp(r'ChatBubble\(\s*helpful: marked,\s*text: text,').hasMatch(src),
          isTrue,
          reason: 'the bubble shows those words');
      expect(
          File('lib/features/ai_coach/services/coach_tag_live.dart')
              .readAsStringSync()
              .contains('repliedAt: message.timestamp'),
          isTrue);
      // The row index reaches the right list, with no offset (an off-by-one
      // here would draw the wrong message or card).
      expect(src.contains('messages[row.index]'), isTrue);
      expect(src.contains('pendingActions[row.index]'), isTrue);
      expect(src.contains('row.index +'), isFalse);
      expect(src.contains('row.index -'), isFalse);
      expect(src.contains('ConfirmationClass.destructive'), isTrue);
    });

    test('the screen scrolls on a NEW card only', () {
      final screen = File('lib/features/ai_coach/screens/ai_coach/screen.dart')
          .readAsStringSync()
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      // The whole statement, so a negated condition or an empty body is red.
      expect(
          RegExp(r'if \(toolIntentChangeScrolls\(prev, next\)\) _scrollToBottom\(\);')
              .hasMatch(screen),
          isTrue);
      expect(
          screen.contains(
              'ref.listen(pendingToolIntentsProvider, (_, _) => _scrollToBottom())'),
          isFalse);
    });
  });
}
