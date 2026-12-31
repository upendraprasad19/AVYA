// push-lands (docs/plans/push-lands.md, diagnose d4b7e9): what a tapped
// notification said stands in the coach's chat, the coach knows it, and nothing
// that reads turns takes it for one.
// Writer: CoachInteractionRepository.addPushNote. Readers:
// ChatHistoryNotifier.build, recentHistoryExchanges.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/coach_chat_clear.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';

import '../helpers/hive_test_setup.dart';

const _ask = '40g short on protein today. Want a dinner suggestion?';

void main() {
  late Directory dir;
  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));
  setUp(() async {
    await HiveService.instance.coachBox.clear();
    await HiveService.instance.userBox.clear();
  });

  final repo = CoachInteractionRepository.instance;
  Map<dynamic, dynamic> box() => HiveService.instance.coachBox.toMap();

  /// A finished exchange, [ago] before now.
  Future<void> exchange(String key, String user, String ai,
          {Duration ago = const Duration(minutes: 5), String? channel}) =>
      HiveService.instance.coachBox.put(key, {
        'id': key,
        'user_message': user,
        'ai_response': ai,
        'channel': ?channel,
        'created_at': DateTime.now().toUtc().subtract(ago).toIso8601String(),
      });

  List<ChatMessage> thread() {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue(kTestUserId),
    ]);
    addTearDown(c.dispose);
    return c.read(chatHistoryProvider);
  }

  List<String> texts() => [for (final m in thread()) m.text];

  test('the note is the coach\'s own line, after what was said before', () async {
    await exchange('coach_1', 'hi', 'hello');
    await repo.addPushNote(id: 'n1', text: _ask);
    expect(texts(), ['hi', 'hello', _ask]);
    expect(thread().last.isUser, isFalse);
    expect(thread().last.isError, isFalse);
  });

  test('two taps on one notification are one line; two notifications are two', () async {
    await repo.addPushNote(id: 'n1', text: _ask);
    final first = Map.of(box()['push_note_n1'] as Map);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await repo.addPushNote(id: 'n1', text: _ask);
    expect(texts(), [_ask]);
    expect(box()['push_note_n1'], first, reason: 'it keeps its place');
    await repo.addPushNote(id: 'n2', text: 'Still happening?');
    expect(texts(), [_ask, 'Still happening?']);
  });

  test('a restored promotion with the same words is not said twice; another line may be', () async {
    await exchange('restored', '', 'Well earned.', channel: 'in_app');
    await repo.addPushNote(id: 'n1', text: 'Well earned.', rank: 'SD1');
    expect(texts(), ['Well earned.']);
    await exchange('other', '', 'Just checking in.', channel: 'in_app');
    await repo.addPushNote(id: 'n2', text: 'Just checking in.');
    expect(texts().where((t) => t == 'Just checking in.'), hasLength(2));
  });

  test('clearing the chat hides a note; a hidden row does not hide a new one', () async {
    await exchange('restored', '', 'Well earned.', channel: 'in_app');
    await repo.addPushNote(id: 'n0', text: 'old');
    await HiveService.instance.userBox.put(CoachChatClear.markerKey,
        DateTime.now().toUtc().toIso8601String());
    expect(texts(), isNot(contains('old')));
    expect(repo.recentHistoryExchanges(), isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await repo.addPushNote(id: 'n1', text: 'Well earned.');
    expect(texts(), ['Well earned.']);
  });

  group('what the coach is told', () {
    test('with nothing said before, the note answers a made-up turn', () async {
      await repo.addPushNote(id: 'n1', text: _ask);
      expect(repo.recentHistoryExchanges(), [
        {'role': 'user', 'text': '(I opened your notification.)'},
        {'role': 'model', 'text': _ask},
      ]);
    });

    test('behind an exchange it is the end of that reply: the user\'s last turn stays his own', () async {
      await exchange('coach_1', 'I have chest pain', 'Call 112.');
      await repo.addPushNote(id: 'n1', text: _ask);
      expect(repo.recentHistoryExchanges(), [
        {'role': 'user', 'text': 'I have chest pain'},
        {'role': 'model', 'text': 'Call 112.\n\n$_ask'},
      ]);
    });

    test('it stands where it was said, not after a later exchange', () async {
      await exchange('coach_1', 'a', 'A', ago: const Duration(hours: 2));
      await repo.addPushNote(id: 'n1', text: _ask);
      await HiveService.instance.coachBox.put('push_note_n1', {
        ...box()['push_note_n1'] as Map,
        'created_at': DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 1))
            .toIso8601String(),
      });
      await exchange('coach_2', 'b', 'B');
      expect([for (final t in repo.recentHistoryExchanges()) t['text']],
          ['a', 'A\n\n$_ask', 'b', 'B']);
      // Older than what is kept: gone with it.
      expect([for (final t in repo.recentHistoryExchanges(limit: 1)) t['text']],
          ['b', 'B']);
    });

    test('two notes in a row are both told, the newest whole', () async {
      await repo.addPushNote(id: 'n1', text: _ask);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await repo.addPushNote(id: 'n2', text: 'Still happening?');
      expect(repo.recentHistoryExchanges().last['text'],
          '$_ask\n\nStill happening?');
      await exchange('coach_1', 'a', 'A');
      expect(repo.recentHistoryExchanges().last['text'],
          'A\n\n$_ask\n\nStill happening?');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final long = 'y' * 1990;
      await repo.addPushNote(id: 'n3', text: long);
      expect(repo.recentHistoryExchanges().last['text'], endsWith(long));
      expect((repo.recentHistoryExchanges().last['text'] as String).length,
          lessThanOrEqualTo(2000));
    });

    test('a long reply gives way, the note stays whole', () async {
      await exchange('coach_1', 'a', 'x' * 5000);
      await repo.addPushNote(id: 'n1', text: _ask);
      final told = repo.recentHistoryExchanges().last['text'] as String;
      expect(told.length, 2000);
      expect(told, endsWith('x\n\n$_ask'));
    });
  });

  test('no counter, no badge and no sync takes it for a turn', () async {
    await repo.addPushNote(id: 'n1', text: 'My knee hurts');
    expect(repo.getTodayUserMessageCount(), 0);
    expect(repo.getLatestInsight(), isNot(contains('knee')));
    final row = box()['push_note_n1'] as Map;
    // The badge, the memory and the snapshot read these; the sync pushes
    // `coach_` keys without a `kind`.
    expect(row.keys.toSet(), {'kind', 'text', 'created_at'});
    expect(row['created_at'], endsWith('Z'));
  });
}
