// Weight photo timeline, slice 3a (docs/plans/weight-photo-then-vs-now.md):
// the then-vs-now screen's pure rules.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/services/photo_then_vs_now.dart';

PhotoTimelineEntry _p(String id, DateTime takenAt, {double? kg}) {
  final ist = takenAt.add(const Duration(hours: 5, minutes: 30));
  return PhotoTimelineEntry(
    id: id,
    storagePath: 'u/$id.jpg',
    day: DateTime.utc(ist.year, ist.month, ist.day),
    takenAt: takenAt,
    weightKg: kg,
  );
}

final _a = _p('a', DateTime.utc(2026, 10, 1, 4));
final _b = _p('b', DateTime.utc(2026, 10, 20, 4));
final _c = _p('c', DateTime.utc(2026, 11, 10, 4));
final _d = _p('d', DateTime.utc(2026, 11, 24, 4));
final _all = [_a, _b, _c, _d];

String? _ids(ThenVsNowPair? p) => p == null ? null : '${p.then.id}>${p.now.id}';

void main() {
  group('thenVsNowPair', () {
    test('fewer than two photos: null', () {
      expect(thenVsNowPair(const []), isNull);
      expect(thenVsNowPair([_a]), isNull);
      expect(thenVsNowPair([_a], thenId: 'a', nowId: 'a'), isNull);
    });

    test('no ids: the oldest and the newest', () {
      expect(_ids(thenVsNowPair(_all)), 'a>d');
      expect(_ids(thenVsNowPair([_a, _b])), 'a>b');
    });

    test('both ids exist: those two, the older first in either order', () {
      expect(_ids(thenVsNowPair(_all, thenId: 'b', nowId: 'c')), 'b>c');
      expect(_ids(thenVsNowPair(_all, thenId: 'c', nowId: 'b')), 'b>c');
      expect(_ids(thenVsNowPair(_all, thenId: 'd', nowId: 'a')), 'a>d');
    });

    test('THEN gone: NOW is kept, THEN is the oldest that is not it', () {
      expect(_ids(thenVsNowPair(_all, thenId: 'x', nowId: 'c')), 'a>c');
      expect(_ids(thenVsNowPair(_all, nowId: 'c')), 'a>c');
      // The survivor IS the oldest: the next oldest joins it, sorted.
      expect(_ids(thenVsNowPair(_all, thenId: 'x', nowId: 'a')), 'a>b');
    });

    test('NOW gone: THEN is kept, NOW is the newest that is not it', () {
      expect(_ids(thenVsNowPair(_all, thenId: 'b', nowId: 'x')), 'b>d');
      expect(_ids(thenVsNowPair(_all, thenId: 'b')), 'b>d');
      // The survivor IS the newest: the next newest joins it, sorted.
      expect(_ids(thenVsNowPair(_all, thenId: 'd', nowId: 'x')), 'c>d');
    });

    test('both gone, or the same id twice: the oldest and the newest', () {
      expect(_ids(thenVsNowPair(_all, thenId: 'x', nowId: 'y')), 'a>d');
      expect(_ids(thenVsNowPair(_all, thenId: 'b', nowId: 'b')), 'a>d');
    });

    test('exactly two photos: always those two', () {
      final two = [_b, _c];
      for (final t in [null, 'b', 'c', 'x']) {
        for (final n in [null, 'b', 'c', 'x']) {
          expect(_ids(thenVsNowPair(two, thenId: t, nowId: n)), 'b>c',
              reason: 'then=$t now=$n');
        }
      }
    });

    test('two photos of one day keep the list order', () {
      final m = _p('m', DateTime.utc(2026, 12, 1, 4), kg: 80);
      final n = _p('n', DateTime.utc(2026, 12, 1, 9), kg: 79);
      expect(m.day, n.day);
      expect(_ids(thenVsNowPair([_a, m, n], thenId: 'n', nowId: 'm')), 'm>n');
    });
  });

  group('thenVsNowPick', () {
    test('a pick replaces its slot and keeps the other photo on screen', () {
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'a', nowId: 'd', forThen: true, id: 'b')),
          'b>d');
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'a', nowId: 'd', forThen: false, id: 'c')),
          'a>c');
    });

    test('a THEN newer than NOW swaps the sides', () {
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'a', nowId: 'b', forThen: true, id: 'd')),
          'b>d');
    });

    test('it starts from the RESOLVED pair, not from a stale stored id', () {
      // Stored: then=x (deleted), now=b. On screen: a > b. Picking c for the
      // THEN slot must keep b (the photo shown as NOW): b > c.
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'x', nowId: 'b', forThen: true, id: 'c')),
          'b>c');
      // Stored ids in the swapped order (then=d, now=b): on screen b > d.
      // Picking a for the left (THEN) slot keeps d on the right.
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'd', nowId: 'b', forThen: true, id: 'a')),
          'a>d');
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'd', nowId: 'b', forThen: false, id: 'c')),
          'b>c');
    });

    test('choosing the other slot\'s own photo changes nothing', () {
      expect(
          _ids(thenVsNowPick(_all,
              thenId: 'a', nowId: 'd', forThen: true, id: 'd')),
          'a>d');
    });

    test('fewer than two photos: null', () {
      expect(thenVsNowPick([_a], forThen: true, id: 'a'), isNull);
    });
  });

  group('thenVsNowSplit', () {
    test('inside, clamped at both ends, and a frame with no width', () {
      expect(thenVsNowSplit(90, 360), 0.25);
      expect(thenVsNowSplit(-5, 360), 0.0);
      expect(thenVsNowSplit(400, 360), 1.0);
      expect(thenVsNowSplit(10, 0), 0.5);
      expect(thenVsNowSplit(10, -3), 0.5);
      expect(thenVsNowSplit(double.nan, 360), 0.5);
    });
  });

  group('thenVsNowHandleX', () {
    test('follows the divider but keeps 30 px from each edge', () {
      expect(thenVsNowHandleX(0.5, 360), 180);
      expect(thenVsNowHandleX(0.0, 360), 30);
      expect(thenVsNowHandleX(1.0, 360), 330);
      expect(thenVsNowHandleX(0.05, 360), 30);
      expect(thenVsNowHandleX(0.0, 60), 30);
      expect(thenVsNowHandleX(1.0, 60), 30);
    });

    test('a frame narrower than 60 px: the middle', () {
      expect(thenVsNowHandleX(0.0, 59), 29.5);
      expect(thenVsNowHandleX(1.0, 0), 0);
    });
  });

  group('thenVsNowDays', () {
    test('by the IST calendar day, never by elapsed time', () {
      // 2 hours apart across an IST midnight: 1 day (0 by elapsed time).
      final x = _p('x', DateTime.utc(2026, 12, 1, 17, 30)); // 23:00 IST
      final y = _p('y', DateTime.utc(2026, 12, 1, 19, 30)); // 01:00 IST next
      expect(thenVsNowDays(x, y), 1);
      // 30 hours apart across two IST midnights: 2 days (1 by elapsed time).
      final z = _p('z', DateTime.utc(2026, 12, 2, 23, 30)); // 05:00 IST, +2
      expect(thenVsNowDays(x, z), 2);
    });

    test('the same day, a month, and never negative', () {
      expect(thenVsNowDays(_a, _a), 0);
      expect(thenVsNowDays(_a, _c), 40);
      expect(thenVsNowDays(_c, _a), 0);
    });
  });

  group('thenVsNowDifference', () {
    test('both weights', () {
      expect(thenVsNowDifference(thenKg: 86.4, nowKg: 83.2, days: 54),
          '−3.2 kg in 54 days');
      expect(thenVsNowDifference(thenKg: 80, nowKg: 81.5, days: 1),
          '+1.5 kg in 1 day');
      expect(thenVsNowDifference(thenKg: 80, nowKg: 80, days: 7),
          '0.0 kg in 7 days');
      expect(thenVsNowDifference(thenKg: 80, nowKg: 79, days: 0),
          '−1.0 kg, same day');
    });

    test('the change is rounded once, from the raw weights', () {
      // 83.26 - 86.44 = -3.18 -> -3.2 (the displayed 83.3 - 86.4 = -3.1).
      expect(thenVsNowDifference(thenKg: 86.44, nowKg: 83.26, days: 10),
          '−3.2 kg in 10 days');
    });

    test('a weight missing: only the days', () {
      expect(thenVsNowDifference(thenKg: null, nowKg: 80, days: 54),
          '54 days apart');
      expect(thenVsNowDifference(thenKg: 80, nowKg: null, days: 1),
          '1 day apart');
      expect(thenVsNowDifference(thenKg: null, nowKg: null, days: 0),
          'Same day');
      expect(
          thenVsNowDifference(thenKg: 80, nowKg: null, days: 0), 'Same day');
    });
  });
}
