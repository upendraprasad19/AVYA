// AS5c-2 (plan docs/plans/athlete-state-as5c2-volume-step.md, D1): what counts
// as planned and done, the bar, and the order, on plain values.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/train/services/volume_step.dart';

Map<String, dynamic> _p(
  Object? slot,
  Object? name,
  Object? sets, [
  String? id,
]) => {'slot': slot, 'name': name, 'exercise_id': id, 'sets': sets};
Map<String, dynamic> _f(
  Object? slot,
  String name,
  Object? sets,
  int checked, {
  int warmups = 0,
  String? id,
  bool failed = false,
  String chat = 'none',
}) => {
  'slot': slot,
  'name': name,
  'exercise_id': id,
  'sets': sets,
  'checked': checked,
  'warmups': warmups,
  'write_failed': failed,
  'chat': chat,
};

List<String> _sets(
  List<Object?> planned,
  List<Object?> finals, {
  Map<String, dynamic>? drop,
}) => [
  for (final l in liftSetsOf(
    {'planned': planned, 'final': finals, 'readiness_drop': drop},
    groupsOf: (l) => l.name == 'none' ? const {} : {'G'},
    same: (a, b) => a.name == b.name || a.id != null && a.id == b.id,
    noChat: 'none',
  ))
    '${l.name} ${l.done}/${l.planned}',
];

LiftSets _l(Set<String> groups, int done, int planned) =>
    (id: null, name: 'x', groups: groups, planned: planned, done: done);

/// [days] days with [done] of [planned] sets of Chest, and of Back.
Map<String, List<LiftSets>> _week(
  int days,
  int done,
  int planned, {
  int backDone = 10,
  int backPlanned = 10,
}) => {
  for (var i = 0; i < days; i++)
    '2027-01-0${i + 1}': [
      _l({'Chest'}, done, planned),
      if (backPlanned > 0) _l({'Back'}, backDone, backPlanned),
    ],
};
List<String> _short(
  Map<String, List<LiftSets>> byDay, [
  Map<String, String> answered = const {},
]) => [for (final g in groupsDoneShort(byDay, answered)) g.group];

void main() {
  group('liftSetsOf', () {
    test('done and planned per slot that ends with its own lift', () {
      expect(
        _sets(
          [_p(0, 'A', 3), _p(1, 'B', 4)],
          [_f(1, 'B', 4, 4), _f(0, 'A', 3, 2)],
        ),
        ['A 2/3', 'B 4/4'],
      );
      expect(_sets([_p(0, 'A', 3, 'E1')], [_f(0, 'A new', 3, 1, id: 'E1')]), [
        'A 1/3',
      ]);
    });

    test('not counted: swapped, removed, added, nothing done, not saved, '
        'chat, no number, no group', () {
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'B', 3, 2)]), isEmpty);
      expect(_sets([_p(0, 'A', 3)], []), isEmpty);
      expect(_sets([], [_f(null, 'A', 3, 2)]), isEmpty);
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 3, 0)]), isEmpty);
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 3, 2, failed: true)]), isEmpty);
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 3, 2, chat: 'done')]), isEmpty);
      expect(_sets([_p(0, 'A', null)], [_f(0, 'A', 3, 2)]), isEmpty);
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', null, 2)]), isEmpty);
      expect(_sets([_p(0, 'none', 3)], [_f(0, 'none', 3, 2)]), isEmpty);
      expect(
        _sets(
          [null, _p(null, 'A', 3), _p(1, ' ', 3), _p(2, 'C', 3)],
          [4, _f(1, ' ', 3, 1), _f(2, 'C', 3, 1)],
        ),
        ['C 1/3'],
      );
    });

    test('rows: an added set is extra, a removed one is not done', () {
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 4, 4)]), ['A 3/3']);
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 2, 2)]), ['A 2/3']);
    });

    test(
      'warm-ups: on a planned row it is done, on an added one it is extra',
      () {
        expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 3, 2, warmups: 1)]), [
          'A 3/3',
        ]);
        expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 5, 2, warmups: 2)]), [
          'A 2/3',
        ]);
        expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 4, 1, warmups: 2)]), [
          'A 2/3',
        ]);
        expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 2, 1, warmups: 1)]), [
          'A 2/3',
        ]);
      },
    );

    test('the Red-day drop is no longer planned, on its slot only', () {
      final drop = {'slot': 0, 'from': 3, 'to': 2};
      expect(
        _sets(
          [_p(0, 'A', 3), _p(1, 'B', 3)],
          [_f(0, 'A', 2, 2), _f(1, 'B', 3, 2)],
          drop: drop,
        ),
        ['A 2/2', 'B 2/3'],
      );
      // Two rows left, one added, a warm-up on it.
      expect(
        _sets([_p(0, 'A', 3)], [_f(0, 'A', 3, 1, warmups: 1)], drop: drop),
        ['A 1/2'],
      );
      expect(_sets([_p(0, 'A', 3)], [_f(0, 'A', 3, 2)], drop: {'slot': 0}), [
        'A 2/3',
      ]);
    });
  });

  group('groupsDoneShort', () {
    test('four days, and 30 percent of the sets', () {
      expect(_short(_week(4, 7, 10)), ['Chest']);
      expect(_short(_week(3, 7, 10)), isEmpty);
      expect(_short(_week(5, 71, 100)), isEmpty);
      final g = groupsDoneShort(_week(4, 7, 10), const {}).single;
      expect(g, (group: 'Chest', planned: 40, done: 28, days: 4));
    });

    test('two sessions of a day are one training day', () {
      final byDay = _week(3, 7, 10);
      byDay['2027-01-01']!.add(_l({'Chest'}, 7, 10));
      expect(_short(byDay), isEmpty);
    });

    test('at least twice the share of the others: short of everything is '
        'about time', () {
      expect(_short(_week(4, 6, 10, backDone: 8)), ['Chest']);
      expect(_short(_week(4, 61, 100, backDone: 8)), isEmpty);
      expect(_short(_week(4, 7, 10, backDone: 7)), isEmpty);
      expect(_short(_week(4, 7, 10, backPlanned: 0)), ['Chest']);
    });

    test('a lift of two groups counts for both and is not "the others"', () {
      final byDay = {
        for (var i = 1; i < 5; i++)
          '2027-01-0$i': [
            _l({'Chest', 'Triceps'}, 6, 10),
            _l({'Back'}, 10, 10),
          ],
      };
      expect(_short(byDay), ['Chest', 'Triceps']);
    });

    test('the order: never answered, the oldest answer, the largest share, '
        'the name', () {
      final byDay = {
        for (var i = 1; i < 5; i++)
          '2027-01-0$i': [
            _l({'Chest'}, 6, 10),
            _l({'Back'}, 5, 10),
            _l({'Arms'}, 6, 10),
            _l({'Legs'}, 100, 100),
          ],
      };
      expect(_short(byDay), ['Back', 'Arms', 'Chest']);
      expect(_short(byDay, {'Back': '2027-01-02'}), ['Arms', 'Chest', 'Back']);
      expect(
        _short(byDay, {
          'Back': '2027-01-02',
          'Arms': '2027-01-03',
          'Chest': '2027-01-01',
        }),
        ['Chest', 'Back', 'Arms'],
      );
    });
  });
}
