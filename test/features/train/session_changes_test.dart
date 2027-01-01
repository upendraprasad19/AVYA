// AS1c session changes (OI-717) T1: the pure shape
// (lib/features/train/services/session_changes.dart).
// Plan: docs/plans/athlete-state-as1c-session-changes.md (D1, T1).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';

Map<String, dynamic> _session(String id, String completedAt,
        {Map<String, dynamic> extra = const {}}) =>
    {
      ...buildSession(
        id: id,
        startedAt: '2026-12-20T04:00:00.000Z',
        completedAt: completedAt,
        readiness: null,
        planned: [
          plannedEntry(slot: 0, name: 'Squat', exerciseId: 'E1', setsText: '3'),
        ],
        readinessDrop: null,
        finals: const [],
      ),
      ...extra,
    };

String _at(int minute) =>
    '2026-12-20T05:${minute.toString().padLeft(2, '0')}:00.000Z';

void main() {
  group('builders', () {
    test('key, planned and final entries hold the facts exactly', () {
      expect(sessionChangesKey('2026-12-20'), 'session_changes_2026-12-20');
      expect(
          plannedEntry(slot: 2, name: 'Row', exerciseId: null, setsText: '4'),
          {'slot': 2, 'name': 'Row', 'exercise_id': null, 'sets': 4});
      expect(
        finalEntry(
          slot: null,
          name: 'Curl',
          exerciseId: 'E9',
          setsText: '2',
          checked: 1,
          warmups: 1,
          warmupRows: 2,
          sent: 1,
          writeFailed: true,
          chat: kChatReopened,
          chatSets: 2,
          chatPlanned: 3,
        ),
        {
          'slot': null,
          'name': 'Curl',
          'exercise_id': 'E9',
          'sets': 2,
          'checked': 1,
          'warmups': 1,
          'warmup_rows': 2,
          'sent': 1,
          'write_failed': true,
          'chat': 'reopened',
          'chat_sets': 2,
          'chat_planned': 3,
        },
      );
      final f = finalEntry(
          slot: 0,
          name: 'A',
          exerciseId: null,
          setsText: '3',
          checked: 1,
          warmups: 0,
          warmupRows: 0,
          sent: 1,
          writeFailed: false,
          chat: kChatNone,
          chatSets: null,
          chatPlanned: null);
      expect(finalEntryWithWriteFailed(f), {...f, 'write_failed': true});
      expect(f['write_failed'], isFalse, reason: 'a copy, never a change');
      expect(readinessDropEntry(slot: 1, from: 3, to: 2),
          {'slot': 1, 'from': 3, 'to': 2});
    });

    test('a sets text that does not parse is stored as null, never 3', () {
      expect(storedSetCount('3-4'), isNull);
      expect(storedSetCount('AMRAP'), isNull);
      expect(storedSetCount('5'), 5);
      expect(storedSetCount(' 3 '), 3, reason: 'as the app itself parses it');
      expect(
          plannedEntry(slot: 0, name: 'X', exerciseId: null, setsText: 'max')['sets'],
          isNull);
    });

    test('rowCountsOf: checked excludes warm-ups; warmup_rows counts unchecked ones',
        () {
      final checked = {'0-0': true, '0-1': true, '0-2': true, '1-0': true, '10-0': true};
      final warm = {'0-0': true, '0-3': true, '1-1': true};
      final c = rowCountsOf(0, checked, warm);
      expect(c.checked, 2); // 0-1, 0-2
      expect(c.warmups, 1); // 0-0
      expect(c.warmupRows, 2); // 0-0 checked, 0-3 unchecked
      // '10-0' is not exercise 1's row.
      final c1 = rowCountsOf(1, checked, warm);
      expect((c1.checked, c1.warmups, c1.warmupRows), (1, 0, 1));
    });

    test('the value never carries a top-level date or status', () {
      final v = withSession(null, _session('a', _at(1)));
      expect(v.containsKey('date'), isFalse);
      expect(v.containsKey('status'), isFalse);
      expect(v['type'], 'session_changes');
      expect(v['v'], 1);
    });
  });

  group('readSessions (tolerant)', () {
    test('round-trips a built value', () {
      final s = _session('a', _at(1));
      final v = withSession(null, s);
      expect(readSessions(v), [s]);
    });

    test('malformed values read as no sessions and never throw', () {
      for (final raw in <Object?>[
        null,
        'x',
        42,
        const [1, 2],
        {'type': 'session_changes', 'v': 1},
        {'type': 'session_changes', 'v': 1, 'sessions': 'x'},
        {'type': 'workout_log', 'v': 1, 'sessions': []},
        {'type': 'session_changes', 'v': 2, 'sessions': [_session('a', _at(1))]},
        {'type': 'session_changes', 'sessions': [_session('a', _at(1))]},
      ]) {
        expect(readSessions(raw), isEmpty, reason: '$raw');
      }
    });

    test('an entry with missing or bad fields is skipped, the rest read', () {
      final good = _session('g', _at(5));
      final v = {
        'type': 'session_changes',
        'v': 1,
        'sessions': [
          'junk',
          {'id': 'no-time', 'planned': [], 'final': []},
          {'id': '', 'completed_at': _at(1), 'planned': [], 'final': []},
          {'id': 'bad-time', 'completed_at': 'yesterday', 'planned': [], 'final': []},
          {'id': 'no-lists', 'completed_at': _at(2)},
          good,
        ],
      };
      expect(readSessions(v), [good]);
    });
  });

  group('withSession (add, replace, order, cap)', () {
    test('a new id adds; the same id replaces', () {
      var v = withSession(null, _session('a', _at(1)));
      v = withSession(v, _session('b', _at(2)));
      expect(readSessions(v).map((s) => s['id']), ['a', 'b']);
      final again = _session('a', _at(3), extra: {'readiness': 'red'});
      v = withSession(v, again);
      final ids = readSessions(v).map((s) => s['id']).toList();
      expect(ids, ['b', 'a']);
      expect(readSessions(v).last['readiness'], 'red');
      expect((v['sessions'] as List).length, 2);
    });

    test('order is by completed_at instant, then id; never by string', () {
      // 05:30Z is 11:00+05:30; as strings "2026-12-20T11:00..." sorts after
      // "2026-12-20T06:00:00.000Z" although it is earlier.
      final early = _session('z', '2026-12-20T11:00:00.000+05:30'); // 05:30Z
      final late = _session('a', '2026-12-20T06:00:00.000Z');
      var v = withSession(null, late);
      v = withSession(v, early);
      expect(readSessions(v).map((s) => s['id']), ['z', 'a']);
      expect((v['sessions'] as List).map((s) => (s as Map)['id']), ['z', 'a']);
      // The same instant in two forms: the id decides.
      final same1 = _session('y', '2026-12-20T05:00:00.000Z');
      final same2 = _session('x', '2026-12-20T10:30:00.000+05:30');
      var w = withSession(null, same1);
      w = withSession(w, same2);
      expect(readSessions(w).map((s) => s['id']), ['x', 'y']);
    });

    test('keeps the newest 10; the 11th drops the oldest', () {
      Map<String, dynamic>? v;
      for (var i = 0; i < 11; i++) {
        v = withSession(v, _session('s$i', _at(i)));
      }
      final ids = readSessions(v).map((s) => s['id']).toList();
      expect(ids.length, 10);
      expect(ids.first, 's1');
      expect(ids.last, 's10');
      // A late arrival that is older than all ten is the one dropped.
      final w = withSession(v, _session('old', '2026-12-20T04:59:00.000Z'));
      expect(readSessions(w).map((s) => s['id']), ids);
    });

    test('unreadable entries are carried unchanged and not counted', () {
      final junk = {'id': 'broken', 'note': 'kept'};
      Object? v = {
        'type': 'session_changes',
        'v': 1,
        'sessions': [junk, 7],
      };
      for (var i = 0; i < 10; i++) {
        v = withSession(v, _session('s$i', _at(i)));
      }
      final sessions = (v! as Map)['sessions'] as List;
      expect(sessions.length, 12);
      expect(sessions.take(2), [junk, 7]);
      expect(readSessions(v).length, 10);
    });

    test('unknown keys are kept at the top level and in a replaced session', () {
      Object? v = {
        'type': 'session_changes',
        'v': 1,
        'future_top': 'x',
        'sessions': [_session('a', _at(1), extra: {'future_s': 1})],
      };
      v = withSession(v, _session('a', _at(2)));
      expect((v as Map)['future_top'], 'x');
      expect(readSessions(v).single['future_s'], 1);
      expect(readSessions(v).single['completed_at'], _at(2));
      // Unknown keys inside a planned / final entry survive a read.
      final s = _session('b', _at(3));
      (s['planned'] as List).add({'slot': 1, 'name': 'Y', 'extra_k': true});
      final r = readSessions(withSession(null, s)).single;
      expect(((r['planned'] as List)[1] as Map)['extra_k'], isTrue);
    });

    test('two stored copies of the added id become one', () {
      final v = withSession({
        'type': 'session_changes',
        'v': 1,
        'sessions': [
          _session('a', _at(1), extra: {'first': 1}),
          _session('b', _at(2)),
          _session('a', _at(3)),
        ],
      }, _session('a', _at(4)));
      expect(readSessions(v).map((s) => s['id']), ['b', 'a']);
      expect(readSessions(v).last['completed_at'], _at(4));
      expect(readSessions(v).last['first'], 1);
    });

    test('a non-String key: the entry is carried and hides no other session; '
        'at the top level it never throws', () {
      final bad = <Object, Object?>{..._session('bad', _at(1)), 7: 1};
      final stored = <Object, Object?>{
        'type': 'session_changes',
        'v': 1,
        'kept': 'x',
        9: 'dropped',
        'sessions': [bad, _session('good', _at(2))],
      };
      expect(readSessions(stored).map((s) => s['id']), ['good']);
      final v = withSession(stored, _session('new', _at(3)));
      expect(readSessions(v).map((s) => s['id']), ['good', 'new']);
      expect((v['sessions'] as List).first, bad);
      expect(v['kept'], 'x');
    });

    test('a newer version is detected so the writer never rewrites it', () {
      expect(isNewerVersion({'v': 2}), isTrue);
      expect(isNewerVersion({'v': 2.0}), isTrue);
      expect(isNewerVersion({'v': 1}), isFalse);
      expect(isNewerVersion({'v': '2'}), isFalse);
      expect(isNewerVersion(null), isFalse);
      expect(isNewerVersion('x'), isFalse);
    });

    test('a non-Map stored value starts a fresh value', () {
      final v = withSession('garbage', _session('a', _at(1)));
      expect(readSessions(v).map((s) => s['id']), ['a']);
    });
  });
  _cloudCopyTests();
}

// AS1c session changes sync (OI-718), T1: the pure cloud rules.
// Plan: docs/plans/athlete-state-as1c-session-changes-sync.md (D2, D3).
const _u1 = '3f2b8c1e-0a4d-4e6f-9b7a-1c2d3e4f5a01';
const _u2 = '3f2b8c1e-0a4d-4e6f-9b7a-1c2d3e4f5a02';
const _day = '2026-12-20';

({Map<String, dynamic>? row, String? refusal}) _row(
        Map<String, dynamic> session,
        {String istDate = _day}) =>
    sessionChangesRow(userId: 'u', istDate: istDate, session: session);

Map<String, dynamic> _cloudRow(Map<String, dynamic> session,
        {Map<String, dynamic> over = const {}}) =>
    {
      'user_id': 'u',
      'id': session['id'],
      'session_date': _day,
      'shape_version': 1,
      'payload': session,
      'created_at': '2026-12-20T06:00:00+00:00',
      ...over,
    };

void _cloudCopyTests() {
  group('sessionChangesRow (the pushed row)', () {
    test('exact keys, no created_at; the payload is the session', () {
      final s = _session(_u1, _at(1));
      final r = _row(s);
      expect(r.refusal, isNull);
      expect(r.row, {
        'user_id': 'u',
        'id': _u1,
        'session_date': _day,
        'shape_version': 1,
        'payload': s,
      });
    });

    test('refuses an id that is not a lower-case uuid', () {
      for (final id in ['a', _u1.toUpperCase(), '$_u1\n', ' $_u1']) {
        final r = _row(_session(id, _at(1)));
        expect(r.row, isNull, reason: id);
        expect(r.refusal, 'id', reason: id);
      }
    });

    test('refuses a date that is not a real yyyy-MM-dd day', () {
      for (final d in [
        '2026-02-30', '2026-13-01', '2026-1-05', '20261220', '', 'x',
        '2026-12-20T00:00', '2026-00-10', 'x2026-12-20', '2026-12-20x',
        '0000-01-01',
      ]) {
        final r = _row(_session(_u1, _at(1)), istDate: d);
        expect(r.row, isNull, reason: d);
        expect(r.refusal, 'date', reason: d);
      }
      expect(_row(_session(_u1, _at(1)), istDate: '2028-02-29').refusal, isNull);
    });

    test('refuses what JSON or jsonb cannot carry', () {
      for (final bad in <Object?>[
        Object(), DateTime.utc(2026), double.nan, double.infinity, 5e-324,
        1e21, {1: 'a'}, {'deep': [Object()]},
      ]) {
        final r = _row(_session(_u1, _at(1), extra: {'x': bad}));
        expect(r.row, isNull, reason: '$bad');
        expect(r.refusal, 'encode', reason: '$bad');
      }
      expect(_row(_session(_u1, _at(1), extra: {'x': 2.5})).refusal, isNull);
    });

    test('size: exactly the limit is sent, one byte more is not (bytes, not '
        'characters)', () {
      Map<String, dynamic> sized(int bytes) {
        final base = _session(_u1, _at(1), extra: {'pad': 'é'});
        final left = bytes - utf8.encode(jsonEncode(base)).length;
        return {...base, 'pad': 'é${'a' * left}'};
      }

      final fits = sized(kSessionChangesMaxPayloadBytes);
      expect(utf8.encode(jsonEncode(fits)).length, 32000);
      expect(_row(fits).refusal, isNull);
      final over = _row(sized(kSessionChangesMaxPayloadBytes + 1));
      expect(over.row, isNull);
      expect(over.refusal, 'size');
    });

    test('text jsonb refuses is replaced in the copy, in values and keys; '
        'the stored session is not touched', () {
      final nul = String.fromCharCode(0);
      final high = String.fromCharCode(0xD83D);
      final low = String.fromCharCode(0xDE00);
      final rep = String.fromCharCode(0xFFFD);
      final emoji = '$high$low';
      final literal = r'\u0000 \ud83d';
      final s = _session(_u1, _at(1), extra: {
        'nul': 'a${nul}b',
        'high': 'a${high}b',
        'highEnd': 'a$high',
        'low': 'a${low}b',
        'twoHigh': '$high$emoji',
        'emoji': emoji,
        'literal': literal,
        'k$nul': [
          {'n$low': nul}
        ],
      });
      final before = jsonEncode(s);
      final p = _row(s).row!['payload'] as Map;
      expect(p['nul'], 'a${rep}b');
      expect(p['high'], 'a${rep}b');
      expect(p['highEnd'], 'a$rep');
      expect(p['low'], 'a${rep}b');
      expect(p['twoHigh'], '$rep$emoji');
      expect(p['emoji'], emoji);
      expect(p['literal'], literal);
      expect(p['k$rep'], [
        {'n$rep': rep}
      ]);
      expect(jsonEncode(s), before);
    });
  });

  group('restoredSessionOf (a cloud row read back)', () {
    test('a good row gives its date string and session', () {
      final s = _session(_u1, _at(1));
      final r = restoredSessionOf(_cloudRow(s))!;
      expect(r.istDate, _day);
      expect(r.session, s);
    });

    test('a row this build cannot trust gives null', () {
      final s = _session(_u1, _at(1));
      final bad = <String, Object?>{
        'version 2': _cloudRow(s, over: {'shape_version': 2}),
        'no version': _cloudRow(s, over: {'shape_version': null}),
        'another id': _cloudRow(s, over: {'id': _u2}),
        'no id': _cloudRow(s, over: {'id': null}),
        'payload without id': _cloudRow(s, over: {
          'payload': {...s}..remove('id')
        }),
        'payload not a map': _cloudRow(s, over: {'payload': 'x'}),
        'unreadable payload': _cloudRow(s, over: {
          'payload': {'id': _u1}
        }),
        'impossible date': _cloudRow(s, over: {'session_date': '2026-02-30'}),
        'text before the date': _cloudRow(s, over: {'session_date': 'x$_day'}),
        'no date': _cloudRow(s, over: {'session_date': null}),
        'not a map': 'x',
        'null': null,
      };
      bad.forEach((why, row) => expect(restoredSessionOf(row), isNull, reason: why));
    });
  });

  test('the kill switch: a read that throws keeps the copy ON (no Hive here)',
      () {
    expect(() => HiveService.instance.configBox, throwsA(anything));
    expect(SyncFlags.sessionChangesSyncEnabled, isTrue);
  });

  group('withRestoredSessions (a restore never replaces or evicts)', () {
    List<String> idsOf(Object? v) =>
        readSessions(v).map((s) => s['id'] as String).toList();

    test('adds the absent ones, in order, to an empty day', () {
      final r = withRestoredSessions(
          null, [_session('b', _at(2)), _session('a', _at(1))]);
      expect(r.addedIds.toSet(), {'a', 'b'});
      expect(idsOf(r.value), ['a', 'b']);
      expect(r.value!['type'], kSessionChangesType);
      expect(r.value!['v'], kSessionChangesVersion);
    });

    test('a held session with other content is left exactly as it is', () {
      final held = _session('a', _at(1), extra: {'readiness': 'red'});
      final stored = withSession(null, held);
      final r = withRestoredSessions(
          stored, [_session('a', _at(9)), _session('b', _at(2))]);
      expect(r.addedIds, ['b']);
      expect(readSessions(r.value).first, held);
      expect(idsOf(r.value), ['a', 'b']);
    });

    test('the stored list itself is in order, an unreadable incoming one is '
        'ignored, and a non-String top-level key is dropped', () {
      final r = withRestoredSessions({
        'type': kSessionChangesType,
        'v': 1,
        7: 'x',
        'sessions': [_session('b', _at(5))],
      }, [
        {'completed_at': _at(1)},
        _session('c', _at(9)),
        _session('a', _at(1)),
      ]);
      expect((r.value!['sessions'] as List).map((s) => (s as Map)['id']),
          ['a', 'b', 'c']);
      expect(r.value!.keys.toSet(), {'type', 'v', 'sessions'});
    });

    test('an unreadable entry with the incoming id stays, beside the good copy',
        () {
      const junk = {'id': 'a'};
      final r = withRestoredSessions({
        'type': kSessionChangesType,
        'v': 1,
        'sessions': [junk],
      }, [_session('a', _at(1))]);
      expect(r.addedIds, ['a']);
      expect((r.value!['sessions'] as List).first, junk);
      expect(idsOf(r.value), ['a']);
    });

    test('two incoming of one id add one', () {
      final r = withRestoredSessions(
          null, [_session('a', _at(1)), _session('a', _at(2))]);
      expect(r.addedIds, ['a']);
      expect((r.value!['sessions'] as List), hasLength(1));
    });

    test('a full day gets nothing; 8 held and 5 incoming adds the newest 2',
        () {
      Object? day(int n) {
        Object? v;
        for (var i = 0; i < n; i++) {
          v = withSession(v, _session('h$i', _at(i)));
        }
        return v;
      }

      final full = day(10);
      final none = withRestoredSessions(full, [_session('new', _at(50))]);
      expect(none.addedIds, isEmpty);
      expect(none.value, same(full));

      final r = withRestoredSessions(
          day(8), [for (var i = 0; i < 5; i++) _session('c$i', _at(20 + i))]);
      expect(r.addedIds.toSet(), {'c3', 'c4'});
      expect(idsOf(r.value),
          [for (var i = 0; i < 8; i++) 'h$i', 'c3', 'c4']);
    });

    test('an unreadable local entry is carried and not counted; unknown '
        'top-level keys are kept; nothing to add changes nothing', () {
      const junk = {'id': 'broken'};
      final stored = {
        'type': kSessionChangesType,
        'v': 1,
        'top_x': 1,
        'sessions': [junk, _session('a', _at(1))],
      };
      final r = withRestoredSessions(stored, [
        for (var i = 0; i < 12; i++) _session('c$i', _at(10 + i)),
      ]);
      expect(r.addedIds, hasLength(9));
      expect((r.value!['sessions'] as List).first, junk);
      expect(r.value!['top_x'], 1);
      expect(withRestoredSessions(stored, const []).value, same(stored));
      expect(withRestoredSessions(stored, [_session('a', _at(5))]).value,
          same(stored));
      expect(withRestoredSessions(null, const []).value, isNull);
    });
  });
}
