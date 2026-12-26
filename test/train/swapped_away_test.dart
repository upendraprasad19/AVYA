// AS5c-1 (plan docs/plans/athlete-state-as5c1-swap-card.md, D1, D3): what
// counts as swapped out, the bar, and which lift is asked about, on plain
// values.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/features/train/services/swapped_away.dart';

const _today = '2027-03-01';
String _ago(int days) => DaySwapRules.addDays(_today, -days);
Set<String> _days(Iterable<int> ago) => {for (final a in ago) _ago(a)};

Map<String, dynamic> _e(Object? slot, Object? name, [Object? id]) => {
  'slot': slot,
  'name': name,
  'exercise_id': id,
};
Map<String, dynamic> _session(List<Object?> planned, List<Object?> finals) => {
  'planned': planned,
  'final': finals,
};

List<String> _swaps(List<Map<String, dynamic>> sessions) => [
  for (final s in sessionSwaps(sessions)) '${s.out.name}>${s.to.name}',
];

void main() {
  group('sessionSwaps', () {
    final planned = [_e(0, 'A', 'E1'), _e(1, 'B', 'E2')];

    test('another lift in the slot; the slot decides, not the place', () {
      expect(
        _swaps([
          _session(planned, [_e(0, 'X'), _e(1, 'B')]),
        ]),
        ['A>X'],
      );
      expect(
        _swaps([
          _session(planned, [_e(1, 'B'), _e(0, 'A')]),
        ]),
        isEmpty,
      );
      expect(
        sessionSwaps([
          _session(planned, [_e(0, 'X', 'E9')]),
        ]).single,
        (out: (id: 'E1', name: 'A'), to: (id: 'E9', name: 'X')),
      );
    });

    test('a removed exercise, an added one, nothing changed: no swap', () {
      expect(
        _swaps([
          _session(planned, [_e(1, 'B')]),
        ]),
        isEmpty,
      );
      expect(
        _swaps([
          _session(planned, [_e(1, 'B'), _e(null, 'X')]),
        ]),
        isEmpty,
      );
      expect(_swaps([_session(planned, planned)]), isEmpty);
    });

    test('the lift still ends the day somewhere: not swapped out', () {
      // A to C, then B to A.
      expect(
        _swaps([
          _session(planned, [_e(0, 'C'), _e(1, 'A')]),
        ]),
        ['B>A'],
      );
      expect(
        _swaps([
          _session(planned, [_e(0, 'X'), _e(1, 'B'), _e(null, 'a ')]),
        ]),
        isEmpty,
      );
      // The second session of the day has it.
      expect(
        _swaps([
          _session(planned, [_e(0, 'X'), _e(1, 'B')]),
          _session([_e(0, 'A')], [_e(0, 'A')]),
        ]),
        isEmpty,
      );
    });

    test('one lift under another spelling, or a new name with its id', () {
      expect(
        _swaps([
          _session([_e(0, 'A')], [_e(0, ' a')]),
        ]),
        isEmpty,
      );
      expect(
        _swaps([
          _session([_e(0, 'A', 'E1')], [_e(0, 'A new', 'E1')]),
        ]),
        isEmpty,
      );
      expect(
        _swaps([
          _session([_e(0, 'A')], [_e(0, 'B')]),
        ]),
        ['A>B'],
        reason: 'two missing ids are not one id',
      );
      expect(
        _swaps([
          _session([_e(0, 'A', '')], [_e(0, 'B', '')]),
        ]),
        ['A>B'],
      );
    });

    test('broken entries are skipped, the others stay', () {
      expect(
        _swaps([
          {'planned': 'x', 'final': []},
          _session(
            [
              null, 3, _e(0, null), _e(0, ' '), _e('0', 'S'), _e(null, 'N'), //
              _e(1, 'B', 7),
            ],
            [
              null, _e(1, 'X'), _e(0, 'Y'), //
            ],
          ),
        ]),
        ['B>X'],
      );
    });
  });

  group('keptSwappingAway', () {
    List<SwappedLift> kept(
      Iterable<int> swaps, [
      Iterable<int> done = const [],
    ]) => keptSwappingAway(
      swapDays: {'E1': _days(swaps)},
      doneDays: {
        'E1': _days(done),
        'E2': _days([1, 2, 3]),
      },
      todayKey: _today,
    );

    test('three swap days, and more than twice the done days', () {
      for (var s = 0; s <= 6; s++) {
        for (var d = 0; d <= 3; d++) {
          final got = kept(
            [for (var i = 0; i < s; i++) i],
            [for (var i = 0; i < d; i++) 40 + i],
          );
          expect(
            got,
            s >= 3 && s > 2 * d ? [(id: 'E1', swaps: s, done: d)] : [],
            reason: '$s swaps, $d done',
          );
        }
      }
    });

    test('the window: today and the 83 days before it, for both', () {
      expect(kept([0, 1, 83]), hasLength(1));
      expect(kept([0, 1, 84]), isEmpty);
      expect(kept([0, 1, -1]), isEmpty, reason: 'tomorrow');
      expect(kept([0, 1, 2, 3], [83, 82]), isEmpty);
      expect(kept([0, 1, 2, 3], [83, 84]).single.done, 1);
      expect(kept([0, 1, 2, 3], [5, -1]).single.done, 1);
    });

    test('a day it was done after all is a done day', () {
      expect(kept([0, 1, 2], [2]), isEmpty);
      expect(kept([0, 1, 2, 3], [3]), [(id: 'E1', swaps: 3, done: 1)]);
    });

    test('keys that are no days do not count; no readable today: nothing', () {
      expect(
        keptSwappingAway(
          swapDays: {
            'E1': {
              ..._days([0, 1]),
              'x',
            },
          },
          doneDays: const {},
          todayKey: _today,
        ),
        isEmpty,
      );
      expect(
        keptSwappingAway(
          swapDays: {
            'E1': _days([0, 1, 2]),
          },
          doneDays: const {},
          todayKey: 'x',
        ),
        isEmpty,
      );
    });
  });

  test('nextToAsk: never answered, then the oldest answer, then the most swap '
      'days, then the id', () {
    SwappedLift l(String id, int swaps) => (id: id, swaps: swaps, done: 0);
    String? next(
      List<SwappedLift> lifts, [
      Map<String, String> on = const {},
    ]) => nextToAsk(lifts, on)?.id;
    expect(next([]), isNull);
    expect(next([l('A', 3), l('B', 5)]), 'B');
    expect(next([l('B', 4), l('A', 4)]), 'A');
    expect(next([l('A', 3), l('B', 5)], {'B': '2027-02-01'}), 'A');
    expect(
      next([l('A', 3), l('B', 5)], {'A': '2027-02-01', 'B': '2027-02-20'}),
      'A',
    );
    expect(
      next([l('A', 3), l('B', 5)], {'A': '2027-02-20', 'B': '2027-02-01'}),
      'B',
    );
    final given = List<SwappedLift>.unmodifiable([l('A', 3), l('B', 5)]);
    expect(next(given), 'B', reason: 'the given list is not sorted in place');
  });
}
