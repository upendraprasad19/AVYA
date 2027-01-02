// AS5b-3 (plan docs/plans/athlete-state-as5b3-session-length.md, D1, D4): when
// the workouts are planned longer than the user trains, and what to offer.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';
import 'package:icanbefitter/features/train/services/session_length.dart';

/// A lift as it stood at the end: [slot] null for one the user added, [rows]
/// the sets on the screen (the planned three when not given).
Map<String, dynamic> lift(
  int? slot,
  int checked, {
  int rows = 3,
  int warmups = 0,
  bool failed = false,
  String chat = kChatNone,
  String name = 'x',
}) => finalEntry(
  slot: slot,
  name: name,
  exerciseId: null,
  setsText: '$rows',
  checked: checked,
  warmups: warmups,
  warmupRows: warmups,
  sent: checked,
  writeFailed: failed,
  chat: chat,
  chatSets: null,
  chatPlanned: null,
);

/// A session of [planned] sets per slot that ended with [finals].
Map<String, dynamic> session(
  List<Object?> planned,
  List<Object?> finals, {
  String? readiness = 'green',
}) => {
  'id': 'a',
  'started_at': '2027-01-01T05:00:00.000Z',
  'completed_at': '2027-01-01T06:00:00.000Z',
  'readiness': readiness,
  'planned': [
    for (final (i, n) in planned.indexed)
      {'slot': i, 'name': 'L$i', 'exercise_id': null, 'sets': n},
  ],
  'readiness_drop': null,
  'final': finals,
};

(int, int, int)? sets(Map<String, dynamic> s) {
  final r = sessionSetsOf(s);
  return r == null ? null : (r.planned, r.done, r.atEnd);
}

void main() {
  group('one workout', () {
    test('finished early: the planned sets, those done, those left at the end', () {
      const plan = [3, 3, 3];
      expect(sets(session(plan, [lift(0, 3), lift(1, 3), lift(2, 3)])), (9, 9, 0));
      expect(sets(session(plan, [lift(0, 3), lift(1, 3), lift(2, 0)])), (9, 6, 3));
      expect(sets(session(plan, [lift(0, 3), lift(1, 1), lift(2, 0)])), (9, 4, 5));
      // The open set of a lift before the last one done was skipped, not lost.
      expect(sets(session(plan, [lift(0, 2), lift(1, 0), lift(2, 2)])), (9, 4, 1));
    });

    test('a swapped lift is done; a moved one counts where it stood at the end; '
        'an added one counts for nothing', () {
      expect(sets(session([3, 3], [lift(0, 3, name: 'other'), lift(1, 1)])), (6, 4, 2));
      expect(sets(session([3, 3, 3], [lift(1, 3), lift(2, 3), lift(0, 0)])), (9, 6, 3));
      expect(sets(session([3, 3, 3], [lift(1, 0), lift(0, 3), lift(2, 3)])), (9, 6, 0));
      expect(sets(session([3, 3], [lift(0, 3), lift(1, 1), lift(null, 3)])), (6, 4, 2));
      expect(sets(session([3, 3], [lift(0, 3), lift(null, 0), lift(1, 0)])), (6, 3, 3));
    });

    test('OI-762: another exercise with fewer sets of its own leaves none open; the '
        'planned one with fewer does', () {
      expect(sets(session([4, 3], [lift(0, 1, rows: 1, name: 'run'), lift(1, 3)])), (4, 4, 0));
      expect(sets(session([4, 3], [lift(0, 1, rows: 1, name: 'L0'), lift(1, 3)])), (7, 4, 0));
      expect(sets(session([4, 3], [lift(0, 2, rows: 4, name: 'other'), lift(1, 3)])), (7, 5, 0));
    });

    test('a removed lift is not done, and stands after the one planned before it', () {
      expect(sets(session([3, 3, 3], [lift(0, 3), lift(1, 3)])), (9, 6, 3));
      expect(sets(session([3, 3, 3], [lift(0, 3), lift(2, 3)])), (9, 6, 0));
      expect(sets(session([3, 3, 3], [lift(1, 3), lift(2, 3)])), (9, 6, 0));
      expect(sets(session([3, 3, 3], [lift(2, 3), lift(0, 3)])), (9, 6, 3),
          reason: 'after the first one, which the user did last');
      expect(sets(session([3, 3, 3, 3], [lift(0, 3), lift(3, 0)])), (12, 3, 9),
          reason: 'two in a row');
      expect(sets(session([3, 3], [lift(0, 0), lift(1, 0)])), isNull);
    });

    test('warm-ups: one on a planned row does that row, one on a row of the '
        "user's own does not", () {
      expect(sets(session([3], [lift(0, 2, warmups: 1)])), (3, 3, 0));
      expect(sets(session([3], [lift(0, 2, rows: 4, warmups: 1)])), (3, 2, 1));
      expect(sets(session([3], [lift(0, 2, rows: 4, warmups: 2)])), (3, 3, 0));
      expect(sets(session([3], [lift(0, 5, rows: 5)])), (3, 3, 0), reason: 'more than planned');
    });

    test('left out: a Red day, a lift told to the coach, a failed write, an '
        'unreadable count, nothing done', () {
      Map<String, dynamic> of(Map<String, dynamic> second, {String? readiness}) =>
          session([3, 3], [lift(0, 3), second], readiness: readiness);
      expect(sets(of(lift(1, 0))), (6, 3, 3), reason: 'no check-in');
      expect(sets(of(lift(1, 0), readiness: 'yellow')), (6, 3, 3));
      expect(sets(of(lift(1, 0), readiness: 'red')), isNull);
      expect(sets(of(lift(1, 0, chat: kChatDone))), isNull);
      expect(sets(of(lift(1, 0, chat: kChatReopened))), isNull);
      expect(sets(of(lift(null, 0, chat: kChatDone))), isNull);
      expect(sets(of(lift(1, 3, failed: true))), isNull);
      expect(sets(of({...lift(1, 0), 'write_failed': null})), (6, 3, 3),
          reason: 'failed only when it says so, as the rule about one muscle reads it');
      for (final key in ['sets', 'checked', 'warmups']) {
        expect(sets(of({...lift(1, 0), key: null})), isNull, reason: key);
      }
      expect(sets(session([3, null], [lift(0, 3), lift(1, 0)])), isNull);
      expect(sets({...session([3], [lift(0, 3)]), 'planned': null}), isNull);
      expect(sets({...session([3], [lift(0, 3)]), 'final': null}), isNull);
      expect(sets({...session([3], [lift(0, 3)]), 'planned': ['x']}), isNull);
      expect(sets(session([3], [lift(0, 3), 'x'])), isNull);
      expect(sets(session([3], [lift(0, 0)])), isNull);
      expect(sets(session([], [lift(null, 3)])), isNull, reason: 'nothing planned');
    });

    test('another workout in its place: an added lift done and a planned one '
        'not touched, removed or still there', () {
      const plan = [3, 3];
      expect(sets(session(plan, [lift(0, 3), lift(null, 3)])), isNull);
      expect(sets(session(plan, [lift(0, 3), lift(1, 0), lift(null, 1)])), isNull);
      expect(sets(session(plan, [lift(0, 3), lift(1, 0), lift(null, 0, warmups: 1)])), (6, 3, 3),
          reason: 'only warmed up');
      expect(sets(session(plan, [lift(0, 3), lift(1, 1), lift(null, 3)])), (6, 4, 2));
      expect(sets(session([3, 0], [lift(0, 2), lift(null, 3)])), (3, 2, 1),
          reason: 'a lift of no sets cannot be left out');
    });
  });

  group('the offer', () {
    /// [n] workouts of [planned] sets in all, [done] of them done.
    List<SessionSets> phase(int planned, int done, {int? atEnd, int n = 6}) => [
      (planned: planned, done: done, atEnd: atEnd ?? planned - done),
      for (var i = 1; i < n; i++) (planned: 0, done: 0, atEnd: 0),
    ];
    int? offer(List<SessionSets> s, int minutes) =>
        shorterPlan(s, minutes: minutes)?.offer;

    test('six workouts, summed over all of them', () {
      expect(offer(phase(100, 70, n: 5), 60), isNull);
      expect(offer(phase(100, 70), 60), 45);
      expect(
        shorterPlan(
          [for (var i = 0; i < 7; i++) (planned: 20, done: 14, atEnd: 5)],
          minutes: 60,
        ),
        (sessions: 7, planned: 140, done: 98, offer: 45),
      );
      expect(offer(const [], 60), isNull);
    });

    test('the bar follows the first step down', () {
      for (final (minutes, percent, to) in [
        (60, 20, 45), (45, 30, 30), (90, 25, 60), //
        (50, 20, 45), (75, 25, 60), (120, 25, 90),
      ]) {
        expect(offer(phase(100, 100 - percent), minutes), to, reason: '$minutes');
        expect(offer(phase(100, 101 - percent), minutes), isNull, reason: '$minutes');
      }
    });

    test('more than half of what is not done is at the end', () {
      expect(offer(phase(100, 60, atEnd: 20), 60), isNull);
      expect(offer(phase(100, 60, atEnd: 21), 60), 45);
    });

    test('half or more not done: two steps, where there are two', () {
      expect(offer(phase(100, 51), 60), 45);
      expect(offer(phase(100, 50), 60), 30);
      expect(offer(phase(100, 50), 90), 45);
      expect(offer(phase(100, 10), 45), 30);
    });

    test('at the shortest: nothing', () {
      expect(offer(phase(100, 10), 30), isNull);
      expect(offer(phase(100, 10), 20), isNull);
    });
  });

  test("the muscle rule after an accepted shorter plan: silent while the longer "
      'one runs, then from the new phase on, all days again on day 63', () {
    ({bool wait, String? from}) at(String? accepted, String? start, String today) =>
        afterShorterPlan(accepted, planStart: start, todayKey: today);
    const free = (wait: false, from: null), wait = (wait: true, from: null);
    expect(at(null, '2027-01-04', '2027-01-20'), free);
    expect(at('2027-01-20', '2027-01-04', '2027-01-20'), wait);
    expect(at('2027-01-04', '2027-01-04', '2027-01-20'), wait, reason: 'its first day');
    expect(at('2027-01-03', '2027-01-04', '2027-01-20'), (wait: false, from: '2027-01-04'));
    expect(at('2027-01-20', null, '2027-01-20'), wait);
    expect(at('2027-01-20', '2027-02-01', '2027-03-23'), (wait: false, from: '2027-02-01'),
        reason: 'day 62');
    expect(at('2027-01-20', '2027-02-01', '2027-03-24'), free, reason: 'day 63');
    expect(at('2027-01-20', '2027-01-04', '2027-04-24'), wait, reason: 'never built');
    expect(at('garbage', '2027-01-04', '2027-01-20'), free);
  });
}
