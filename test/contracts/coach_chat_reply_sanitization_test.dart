// test/contracts/coach_chat_reply_sanitization_test.dart
//
// SoT contract for coach_chat_reply_sanitization (observation-batch-and-
// digest-redesign 2026-09-21 / A2a).
//
// THE BUG (founder Obs 2): AI Coach chat rendered a raw JSON-shaped Gemini
// reply instead of natural language — both live (right after sending) and,
// separately, on the NEXT app launch (the restore path re-rendering the same
// raw value from Hive on every cold boot until fixed).
//
// THE FIX: `detectAndStripJsonShapedReply` (pure, no Hive access) extracted
// from the text cleaner of the old Predictions, which wrote back to that
// card's own Hive key and so could not serve the chat (both are gone:
// docs/plans/retire-predictions-app.md). The pure function is
// wired into FIVE render sites in ai_coach_provider.dart: the live
// `SendMessageNotifier.send` (primary + auth-retry) and `.sendWithMedia`
// paths, AND `ChatHistoryNotifier.build()`'s restore-path render (both its
// success branch and its isFailed→aiResponse fallback branch) — the last of
// these is what the founder's "force-close, reopen" half of the report
// actually needed; a live-send-only fix would have left it reproducing on
// every relaunch.
//
// Run: flutter test test/contracts/coach_chat_reply_sanitization_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../helpers/hive_test_setup.dart';

String _stripComments(String src) {
  final noBlock = src.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
  return noBlock
      .split('\n')
      .map((l) {
        final i = l.indexOf('//');
        return i >= 0 ? l.substring(0, i) : l;
      })
      .join('\n');
}

void main() {
  group('detectAndStripJsonShapedReply (pure)', () {
    test('JSON object with a summary key → the summary prose', () {
      final result = detectAndStripJsonShapedReply(
          jsonEncode({'summary': 'You are on track for your goal.'}));
      expect(result, 'You are on track for your goal.');
    });

    test('JSON with a predictions array of maps → first entry\'s prose key',
        () {
      final result = detectAndStripJsonShapedReply(jsonEncode({
        'predictions': [
          {'timeframe': 'In 3 months you should see visible progress.'}
        ]
      }));
      expect(result, 'In 3 months you should see visible progress.');
    });

    test('a code fence, with and without its tag, around JSON or around prose',
        () {
      const said = 'Three sets are enough for today.';
      expect(detectAndStripJsonShapedReply('```json\n{"summary": "$said"}\n```'), said);
      expect(detectAndStripJsonShapedReply('```\n{"text": "$said"}\n```'), said);
      expect(detectAndStripJsonShapedReply('```\n$said\n```'), said);
      expect(
          detectAndStripJsonShapedReply(jsonEncode({
            'predictions': [
              {'timeframe': '3 months', 'summary': said},
            ],
          })),
          said);
    });

    test('one sentence under any key a reply may use', () {
      const said = 'Three sets are enough for today.';
      for (final key in ['summary', 'tagline', 'text', 'prediction']) {
        expect(detectAndStripJsonShapedReply(jsonEncode({key: said})), said, reason: key);
      }
    });

    test('a bare JSON list → its first sentence', () {
      const said = 'Three sets are enough for today.';
      expect(detectAndStripJsonShapedReply(jsonEncode([said, 'And sleep.'])), said);
    });

    test('malformed / unrecognised JSON shape → artefact-stripped fallback',
        () {
      final result = detectAndStripJsonShapedReply('{"error":"Gemini returned no content"}');
      expect(result, isNotNull);
      expect(result!.contains('{'), isFalse,
          reason: 'the fallback must strip JSON syntax characters');
      expect(result.contains('error'), isTrue);
    });

    test('flat key: value lines are an answer → returned unchanged', () {
      const lines = 'outcome_3_months: You will likely gain 2-3kg of lean mass '
          'with consistent training.\nconfidence: high';
      expect(identical(detectAndStripJsonShapedReply(lines), lines), isTrue);
    });

    test('plain prose → returned unchanged (identity, no cleaning)', () {
      const prose = 'Great question! Based on your recent logs, keep pushing.';
      final result = detectAndStripJsonShapedReply(prose);
      expect(identical(result, prose), isTrue,
          reason: 'plain prose must be the SAME instance — callers use '
              'identity to decide whether cleaning happened.');
    });

    test('null → null', () {
      expect(detectAndStripJsonShapedReply(null), isNull);
    });

    test('empty/whitespace-only → null', () {
      expect(detectAndStripJsonShapedReply('   '), isNull);
    });
  });

  group('a `label: value` line is prose (Hermes L1, 2026-09-21)', () {
    test('a real macro-breakdown chat reply is returned UNCHANGED, not '
        'shredded into "150g · 200g · 60g" — THE BUG, fixed', () {
      const reply = "Here's the breakdown for today:\n"
          'protein: 150g\n'
          'carbs: 200g\n'
          'fats: 60g\n'
          'Keep it up, Recruit.';
      final result =
          detectAndStripJsonShapedReply(reply);
      expect(identical(result, reply), isTrue,
          reason: 'a chat reply with normal label:value coaching lines must '
              'pass through unchanged — the pre-fix regex matched every one '
              'of these lines and rebuilt the message from fragments, '
              'dropping "Here\'s the breakdown for today:" and "Keep it up, '
              'Recruit." entirely.');
    });

    test('a second real shape: "Quick answer: yes." + a rest-interval line '
        'is also left unchanged', () {
      const reply = 'Quick answer: yes.\nrest: 90s between sets';
      final result =
          detectAndStripJsonShapedReply(reply);
      expect(identical(result, reply), isTrue);
    });

    test('a JSON-shaped reply is still cleaned', () {
      final result = detectAndStripJsonShapedReply(
        jsonEncode({'summary': 'You are on track for your goal.'}),
      );
      expect(result, 'You are on track for your goal.',
          reason: 'a genuinely JSON-shaped reply must still be cleaned');
    });

  });

  group('ChatHistoryNotifier.build() — restore-path render is cleaned '
      '(integration)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await setUpHiveForTests();
    });

    tearDown(() async {
      await tearDownHiveForTests(tempDir);
    });

    test('a JSON-shaped stored ai_response renders as cleaned prose, not '
        'raw JSON — THE FOUNDER BUG (restore half), fixed', () async {
      final box = HiveService.instance.coachBox;
      await box.put('coach_1', {
        'id': 'coach_1',
        'user_message': 'how is my progress',
        'ai_response': jsonEncode({'summary': 'You are progressing well.'}),
        'created_at': DateTime(2026, 9, 20).toIso8601String(),
        'model_used': 'gemini-2.5-flash',
        'pending': false,
        'failed': false,
      });

      final container = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(container.dispose);

      final messages = container.read(chatHistoryProvider);
      final aiBubble = messages.firstWhere((m) => !m.isUser);

      expect(aiBubble.text, 'You are progressing well.',
          reason: 'THE FOUNDER BUG — pre-fix this rendered the raw '
              '\'{"summary":"..."}\' string on every relaunch, because '
              'build() reads straight from Hive with no sanitization.');
      expect(aiBubble.text.startsWith('{'), isFalse);
    });

    test('a JSON-shaped isFailed fallback (no error_text) also renders '
        'cleaned', () async {
      final box = HiveService.instance.coachBox;
      await box.put('coach_2', {
        'id': 'coach_2',
        'user_message': 'log curd',
        'ai_response': '{"error":"Gemini returned no content"}',
        'created_at': DateTime(2026, 9, 20).toIso8601String(),
        'model_used': 'gemini-2.5-flash',
        'pending': false,
        'failed': true,
        // error_text deliberately absent — forces the aiResponse fallback.
      });

      final container = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(container.dispose);

      final messages = container.read(chatHistoryProvider);
      final errorBubble = messages.firstWhere((m) => m.isError);

      expect(errorBubble.text.startsWith('{'), isFalse,
          reason: 'the isFailed fallback must also be cleaned, not just the '
              'success-path render.');
    });

    test('plain-prose stored ai_response is untouched', () async {
      final box = HiveService.instance.coachBox;
      await box.put('coach_3', {
        'id': 'coach_3',
        'user_message': 'hi',
        'ai_response': 'Hey! How can I help with your training today?',
        'created_at': DateTime(2026, 9, 20).toIso8601String(),
        'model_used': 'gemini-2.5-flash',
        'pending': false,
        'failed': false,
      });

      final container = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(container.dispose);

      final messages = container.read(chatHistoryProvider);
      final aiBubble = messages.firstWhere((m) => !m.isUser);
      expect(aiBubble.text, 'Hey! How can I help with your training today?');
    });
  });

  group('ai_coach_provider.dart source — the fix is wired at every render '
      'site', () {
    late String source;

    setUpAll(() {
      source = _stripComments(File(
        'lib/features/ai_coach/providers/ai_coach_provider.dart',
      ).readAsStringSync());
    });

    // Position-based, per-site checks — NOT a whole-file occurrence count.
    // A raw total count is structurally blind to WHICH site is covered: it
    // was first written as `allMatches(source).length >= 5` and stayed
    // green after a mutation that deleted the build()-success call, because
    // the total still included the function's own definition, another
    // wrapper's call, AND the untouched
    // isFailed-fallback call in the SAME method — 4 unrelated matches
    // papering over exactly the 1 that was removed. Each site is now
    // isolated by slicing the source between named anchors before counting.
    int _indexOfOrFail(String marker, [int start = 0]) {
      final i = source.indexOf(marker, start);
      expect(i, greaterThanOrEqualTo(0),
          reason: 'could not locate anchor "$marker" in ai_coach_provider.dart');
      return i;
    }

    test('sendWithMedia\'s success render calls the sanitizer', () {
      final start = _indexOfOrFail('Future<void> sendWithMedia(');
      final end = _indexOfOrFail('Future<void> send(', start);
      final body = source.substring(start, end);
      expect(body.contains('detectAndStripJsonShapedReply('), isTrue,
          reason: 'sendWithMedia must sanitize aiResponse.reply before '
              'rendering it.');
    });

    test('send() sanitizes BOTH the primary AND the auth-retry render — '
        'exactly 2 call sites in this method, not 1', () {
      final start = _indexOfOrFail('Future<void> send(');
      // OI-466: this slice used to end at the NEXT `\nclass ` (a notifier of the
      // retired channel). Deleting that block moved the next class further down
      // and the slice swallowed the top-level definition of the very function
      // being counted (2 -> 3). End it at the provider declaration that closes
      // SendMessageNotifier instead: the same content as before.
      final classEnd = _indexOfOrFail('\nfinal sendMessageProvider', start);
      final body = source.substring(start, classEnd);
      final count =
          'detectAndStripJsonShapedReply('.allMatches(body).length;
      expect(count, 2,
          reason: 'found $count call site(s) inside send() — expected '
              'exactly 2 (primary success + auth-retry success). A missed '
              'site (esp. the auth-retry path, easy to overlook) '
              'reintroduces this bug on that path alone.');
    });

    test('ChatHistoryNotifier.build() sanitizes BOTH the success render AND '
        'the isFailed aiResponse-fallback render — exactly 2 call sites, '
        'not 1', () {
      final start = _indexOfOrFail('List<ChatMessage> build() {');
      final end = _indexOfOrFail('void refreshFromHive()', start);
      final body = source.substring(start, end);
      final count =
          'detectAndStripJsonShapedReply('.allMatches(body).length;
      expect(count, 2,
          reason: 'found $count call site(s) inside build() — expected '
              'exactly 2. THIS is the restore-path method: a missed site '
              'here means a JSON-shaped reply keeps reappearing raw on '
              'every relaunch even after the live-send paths are fixed.');
    });
  });
}
