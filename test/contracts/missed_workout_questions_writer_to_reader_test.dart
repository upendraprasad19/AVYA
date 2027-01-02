// First month 3a (plan docs/plans/2026-12-29-first-month-3a-missed-card.md):
// the week's question and its answer live on the phone and reach
// public.missed_workout_questions; what the server holds already wins. The real
// store over real Hive against the stub PostgREST server.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/home/services/missed_question.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _otherUserId = '6a1b24c3-eeee-ffff-0000-111111111111';
const mon = '2031-03-10', tue = '2031-03-11', wed = '2031-03-12';

String _session(String uid) {
  final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expiry, 'sub': uid})}.sig',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expiry,
    'refresh_token': 'refresh-1',
    'user': {
      'id': uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

/// `record_missed_question` as migration 233 writes it: the first day, answer
/// and outcome of a week win; an answer takes the week of a day only asked about.
class _Server {
  final rows = <String, Map<String, dynamic>>{};
  Map<String, dynamic> call(Map<String, dynamic> p) {
    final week = p['p_week_start'] as String;
    final had = rows[week];
    if (had == null) {
      rows[week] = {
        for (final k in ['missed_on', 'part_of_day', 'answer', 'note', 'outcome']) k: p['p_$k'],
      };
    } else if (had['missed_on'] == p['p_missed_on'] ||
        had['answer'] == null && had['outcome'] == null && (p['p_answer'] ?? p['p_outcome']) != null) {
      had['missed_on'] = p['p_missed_on'];
      final first = had['answer'] == null;
      if (first || had['answer'] == p['p_answer']) had['outcome'] ??= p['p_outcome'];
      if (first) had['note'] = p['p_note'];
      had['answer'] ??= p['p_answer'];
      had['part_of_day'] ??= p['p_part_of_day'];
    }
    final parts = [for (final w in rows.keys.toList()..sort()) ?rows[w]!['part_of_day']];
    return {...rows[week]!, 'part_of_day': parts.isEmpty ? null : parts.last};
  }
}

void main() {
  test('3e: the server asks the same people in the evening as the card does', () {
    final cases = (jsonDecode(File('supabase/functions/_shared/testdata/missed_question_person_fixture.json')
        .readAsStringSync()) as Map)['cases'] as List;
    expect(cases.length, greaterThan(10));
    for (final c in cases.cast<Map>()) {
      final usual = clockOf(c['usual']);
      expect(
          isMorningPerson(
                  usualMinute: usual == null ? null : minuteOfClock(usual), partOfDay: c['said'] as String?) ==
              true,
          c['evening'],
          reason: '$c');
    }
    // The evening message goes at 20:00 IST (job 20, docs/operations/CRON_REGISTRY.md), when the card appears.
    expect(kMissedEveningFrom, 20 * 60);
    expect(File('docs/operations/CRON_REGISTRY.md').readAsStringSync(),
        contains('| `streak-guardian-daily` (20) | `30 14 * * *` | 20:00 |'));
  });

  final h = SyncHarness();
  late SupabaseClient client;
  late _Server server;
  late FutureOr<StubRpcReply> Function(StubRequest) reply;
  final store = MissedQuestionStore.instance;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));
  List<Map<String, dynamic>> sent() => [
        for (final r in h.server.requests)
          if (r.rpcName == 'record_missed_question') Map<String, dynamic>.from(r.body! as Map),
      ];

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..rpcResponders.clear();
    server = _Server();
    reply = (r) => StubRpcReply(200, server.call(Map<String, dynamic>.from(r.body! as Map)));
    h.server.rpcResponders['record_missed_question'] = (r) => reply(r);
    client = h.server.client();
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.instance.markInitializedForTest();
    HiveUserSession.debugCurrentUidResolverForTests = () => client.auth.currentSession?.user.id;
    debugAuthUidResolverForTests = () => client.auth.currentSession?.user.id;
    store.debugReset();
    await signIn(kTestUserId);
    setTestClockTo(DateTime.utc(2031, 3, 11, 5)); // Tuesday, 10:30 IST
  });

  tearDown(() async {
    resetTestClock();
    AuthNotifier.signOutInProgress = false;
    store.debugReset();
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  test('a note is stored as the server takes it: clean, and 200 code points at most', () {
    store.answer(mon, MissedAnswer.other, note: ' a\u0000b${String.fromCharCode(0xD83D)} ${'की' * 150}');
    final note = store.week(mon)!.note!;
    expect(note.startsWith('ab की'), isTrue);
    expect(note.runes.length, 200);
    expect(missedNote('  '), isNull);
    expect(missedNote('exam'), 'exam');
  });

  test('asked, answered, finished: each step reaches the server once', () async {
    store.asked(mon);
    expect(store.week(mon)!.missedOn, mon, reason: 'on the phone at once');
    await store.sync();
    store.answer(mon, MissedAnswer.other, note: 'exam');
    await store.sync();
    store.finish(mon, MissedOutcome.done);
    await store.sync();
    await store.sync();
    expect(server.rows, {
      mon: {'missed_on': mon, 'part_of_day': null, 'answer': 'other', 'note': 'exam', 'outcome': 'done'}
    });
    expect(store.week(mon)!.sent, isTrue);
    final n = sent().length;
    await store.sync();
    store.asked(mon);
    await store.sync();
    expect(sent(), hasLength(n), reason: 'nothing new, nothing sent');
  });

  test('the first answer and outcome stand on the phone too', () async {
    store.answer(mon, MissedAnswer.noTime);
    store.answer(mon, MissedAnswer.forgot);
    store.finish(mon, MissedOutcome.moved);
    store.finish(mon, MissedOutcome.notNow);
    expect((store.week(mon)!.answer, store.week(mon)!.outcome), ('no_time', 'moved'));
  });

  test('a week belongs to its first day', () async {
    store.asked(mon);
    store.asked(tue);
    store.answer(tue, MissedAnswer.noTime);
    expect((store.week(mon)!.missedOn, store.week(mon)!.answer), (mon, null));
  });

  test('from the welcome-back card: a week only asked about is taken, an answered or closed one never', () async {
    store.asked(mon);
    await store.sync();
    store.takeWeek(tue);
    store.answer(tue, 'no_time', outcome: 'done');
    await store.sync();
    expect((store.week(mon)!.missedOn, server.rows[mon]!['missed_on'], server.rows[mon]!['answer']), (tue, tue, 'no_time'));
    store.takeWeek(mon);
    expect((store.week(mon)!.missedOn, store.week(mon)!.answer), (tue, 'no_time'));
  });

  test('another phone asked about another day: its row is taken over', () async {
    server.rows[mon] = {'missed_on': wed, 'part_of_day': 'evening', 'answer': 'closed', 'note': null, 'outcome': 'done'};
    store.asked(mon);
    var changes = 0;
    void count() => changes++;
    store.revision.addListener(count);
    await store.sync();
    store.revision.removeListener(count);
    expect((store.week(mon)!.missedOn, store.week(mon)!.outcome), (wed, 'done'));
    expect(changes, greaterThan(0), reason: 'the card hears of it');
    expect(store.partOfDay, 'evening');
  });

  test('the server asked by a message about another day: the answer given here takes the week', () async {
    server.rows[mon] = {'missed_on': mon, 'part_of_day': null, 'answer': null, 'note': null, 'outcome': null};
    store.asked(tue);
    await store.sync();
    expect((store.week(mon)!.missedOn, store.week(mon)!.sent), (tue, true), reason: 'the card stays, nothing to send');
    expect(server.rows[mon]!['missed_on'], mon);
    store.answer(tue, MissedAnswer.noTime);
    store.finish(tue, MissedOutcome.moved);
    await store.sync();
    expect((store.week(mon)!.answer, store.week(mon)!.outcome), ('no_time', 'moved'));
    expect(server.rows[mon]!['missed_on'], tue);
    expect((server.rows[mon]!['answer'], server.rows[mon]!['outcome']), ('no_time', 'moved'));
  });

  test('and when the person trains comes from the server all the same', () async {
    server.rows[mon] = {'missed_on': mon, 'part_of_day': 'evening', 'answer': null, 'note': null, 'outcome': null};
    store.asked(tue);
    await store.sync();
    expect((store.week(mon)!.missedOn, store.partOfDay), (tue, 'evening'));
  });

  test('another phone answered the same day first', () async {
    server.rows[mon] = {'missed_on': mon, 'part_of_day': null, 'answer': 'forgot', 'note': null, 'outcome': null};
    store.answer(mon, MissedAnswer.other, note: 'mine', outcome: MissedOutcome.done);
    await store.sync();
    final r = store.week(mon)!;
    expect((r.answer, r.note, r.outcome, r.sent), ('forgot', null, null, true));
  });

  test('an answer given during the send is kept and sent', () async {
    final gate = Completer<void>();
    final real = reply;
    var first = true;
    reply = (r) async {
      final out = await real(r);
      if (first) {
        first = false;
        await gate.future;
      }
      return out;
    };
    store.asked(mon);
    final run = store.sync();
    while (sent().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    store.answer(mon, MissedAnswer.tooTired);
    gate.complete();
    await run;
    expect(store.week(mon)!.answer, 'too_tired');
    expect(server.rows[mon]!['answer'], 'too_tired');
    expect(store.week(mon)!.sent, isTrue);
  });

  test('what the reply does not hold yet is still to be sent', () {
    const mine = MissedQuestionRecord(
        missedOn: mon, partOfDay: 'morning', answer: 'no_time', outcome: 'moved');
    MissedQuestionRecord merged({String? part = 'morning', String? answer = 'no_time', String? outcome = 'moved'}) =>
        mine.mergedWith(MissedQuestionRecord(
            missedOn: mon, partOfDay: part, answer: answer, outcome: outcome));
    expect(merged().sent, isTrue);
    for (final m in [merged(part: null), merged(answer: null, outcome: null), merged(outcome: null)]) {
      expect((m.sent, m.partOfDay, m.answer, m.outcome), (false, 'morning', 'no_time', 'moved'));
    }
  });

  test('offline: it goes at a later call, a week later too', () async {
    reply = (_) => StubRpcReply(500, {'message': 'down'});
    store.answer(mon, MissedAnswer.noTime, outcome: MissedOutcome.notNow);
    await store.sync();
    final tries = sent().length;
    await store.sync();
    expect(sent(), hasLength(tries), reason: 'not again within a minute');
    reply = (r) => StubRpcReply(200, server.call(Map<String, dynamic>.from(r.body! as Map)));
    setTestClockTo(DateTime.utc(2031, 3, 18, 5));
    store.asked('2031-03-17');
    await store.sync();
    expect(server.rows.keys, [mon, '2031-03-17']);
    expect(server.rows[mon]!['outcome'], 'not_now');
    store.answer('2031-03-17', MissedAnswer.noTime);
    expect(store.week(mon), isNull, reason: 'an old week the server has is dropped');
  });

  test('a day the server refuses is not sent again', () async {
    reply = (_) => StubRpcReply(400, {'code': '22023', 'message': 'missed_on out of range'});
    store.asked(mon);
    await store.sync();
    setTestClockTo(DateTime.utc(2031, 3, 11, 6)); // past the wait after a failure
    await store.sync();
    expect(sent(), hasLength(1));
    expect(store.week(mon)!.missedOn, mon);
  });

  test('a server without the function is asked once', () async {
    reply = (_) => StubRpcReply(404, {'code': 'PGRST202', 'message': 'no function'});
    store.asked(mon);
    await store.sync();
    setTestClockTo(DateTime.utc(2031, 3, 11, 6));
    await store.sync();
    expect(sent(), hasLength(1));
    expect(store.week(mon)!.sent, isFalse);
  });

  test('mornings or evenings is remembered for the next week', () async {
    store.answerPartOfDay(mon, 'morning');
    await store.sync();
    setTestClockTo(DateTime.utc(2031, 3, 18, 5));
    expect(store.week('2031-03-17'), isNull);
    expect(store.partOfDay, 'morning');
    store.asked('2031-03-17');
    expect(store.partOfDay, 'morning');
    await store.sync();
    expect(store.partOfDay, 'morning');
  });

  test('never for another account', () async {
    store.asked(mon);
    await signIn(_otherUserId);
    await store.sync();
    expect(sent(), isEmpty, reason: 'the boxes are still the first account\'s');
    await signIn(kTestUserId);
    AuthNotifier.signOutInProgress = true;
    await store.sync();
    expect(sent(), isEmpty);
  });

  test('a reply after a sign-out writes nothing', () async {
    final gate = Completer<void>();
    reply = (r) async {
      await gate.future;
      return StubRpcReply(200, {'missed_on': wed, 'answer': 'closed', 'outcome': 'done'});
    };
    store.asked(mon);
    final run = store.sync();
    while (sent().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    AuthNotifier.signOutInProgress = true;
    gate.complete();
    await run;
    expect(store.week(mon)!.missedOn, mon);
  });

  test('one string in the box, unreadable content reads as never asked', () async {
    store.asked(mon);
    expect(HiveService.instance.workoutBox.get(MissedQuestionStore.key), isA<String>());
    for (final bad in ['{', '[]', 7, {'weeks': 1}]) {
      await HiveService.instance.workoutBox.put(MissedQuestionStore.key, bad);
      expect(store.week(mon), isNull);
      expect(store.partOfDay, isNull);
    }
  });
}
