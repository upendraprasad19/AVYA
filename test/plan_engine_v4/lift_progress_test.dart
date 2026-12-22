// AS5a-2 (docs/plans/athlete-state-as5a2-lift-progress.md, D2): the ONE rule for
// how a lift moves, as literal cases.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress_reader.dart';

const _today = '2026-07-13';
String _day(int ago) =>
    dayKeyOf(parseDayKey(_today)!.subtract(Duration(days: ago)));

BestSet _set(double kg, int reps, {double? heaviest}) => (
      weight: kg,
      reps: reps,
      e1rm: reps > 0 ? kg * (1 + reps / 30) : kg,
      heaviest: heaviest ?? kg,
      fromSets: true,
    );

LiftProgress _of(Map<int, BestSet> byAgo, {bool plateaued = false}) =>
    liftProgressOf({for (final e in byAgo.entries) _day(e.key): e.value},
        _today, plateaued: plateaued);

/// [early] on days 30, 34, ... and [late] on days 2, 6, ...
LiftProgress _halves(List<BestSet> early, List<BestSet> late,
        {bool plateaued = false}) =>
    _of({
      for (final (i, s) in early.indexed) 30 + 3 * i: s,
      for (final (i, s) in late.indexed) 2 + 3 * i: s,
    }, plateaued: plateaued);

List<BestSet> _n(int n, BestSet s) => List.filled(n, s);

void main() {
  final a = _set(60, 10); // estimate 80
  const no = FactConfidence.notEnoughData;
  const medium = FactConfidence.medium;
  const high = FactConfidence.high;

  test('the bars: days in each half, and how even they are', () {
    for (final (early, late, want) in [
      (0, 4, no), (4, 0, no), (1, 1, no), (1, 2, no), (2, 1, no), //
      (2, 2, medium), (2, 4, medium), (4, 2, medium), (3, 3, medium),
      (3, 6, medium), (2, 5, no), (5, 2, no), (3, 7, no),
      (4, 4, high), (4, 8, high), (8, 4, high), (4, 9, no),
    ]) {
      final got = _halves(_n(early, a), _n(late, a));
      expect(got.confidence, want, reason: '$early and $late days');
      expect(got.loggedDays, early + late);
      expect(got.movement, want == no ? isNull : LiftMovement.steady);
      expect(got.change, want == no ? isNull : 0);
    }
  });

  test('the window: 28 days and the 28 before, today counted, no day after',
      () {
    // Day 27 is late, 28 early, 55 early, 56 out.
    expect(_of({0: a, 27: a, 28: a, 55: a}).confidence, medium);
    expect(_of({0: a, 27: a, 28: a, 56: a}).confidence, no);
    expect(_of({0: a, 28: a, 29: a, 55: a}).confidence, no);
    expect(_of({-1: a, 5: a, 28: a, 55: a}).loggedDays, 3);
    final odd = liftProgressOf(
        {'2026-07-10T09:00': a, 'soon': a, _day(1): a}, _today,
        plateaued: false);
    expect((odd.loggedDays, odd.lastDay), (1, _day(1)));
    expect(_of({3: a, 1: a, 40: a}).lastDay, _day(1));
    final none = _of(const {});
    expect((none.loggedDays, none.lastDay, none.early, none.late),
        (0, null, null, null));
  });

  test('up and down past 4%, both edges open', () {
    LiftMovement? move(double from, double to) =>
        _halves(_n(2, _set(from, 0)), _n(2, _set(to, 0))).movement;
    expect(move(50, 52), LiftMovement.steady, reason: 'exactly 4%');
    expect(move(50, 52.001), LiftMovement.up);
    expect(move(100, 96), LiftMovement.steady, reason: 'exactly 4%');
    expect(move(100, 95.999), LiftMovement.down);
    expect(move(60, 62.5), LiftMovement.up);
    // One more rep is 2.5%, two are 5%.
    expect(_halves(_n(2, a), _n(2, _set(60, 11))).movement, LiftMovement.steady);
    expect(_halves(_n(2, a), _n(2, _set(60, 12))).movement, LiftMovement.up);
  });

  test('6% when the day counts are more than one apart', () {
    final up5 = _set(105, 0), down5 = _set(95, 0), b = _set(100, 0);
    for (final (early, late, bar4) in [
      (2, 2, true), (2, 3, true), (3, 2, true), (8, 9, true), //
      (2, 4, false), (4, 2, false), (4, 6, false),
    ]) {
      expect(_halves(_n(early, b), _n(late, up5)).movement,
          bar4 ? LiftMovement.up : LiftMovement.steady,
          reason: '$early, $late');
      expect(_halves(_n(early, b), _n(late, down5)).movement,
          bar4 ? LiftMovement.down : LiftMovement.steady,
          reason: '$early, $late');
    }
    expect(_halves(_n(2, b), _n(4, _set(106.1, 0))).movement, LiftMovement.up);
    expect(_halves(_n(4, b), _n(2, _set(93.9, 0))).movement, LiftMovement.down);
  });

  test('the best of a half counts: a deload or a bad day changes nothing', () {
    final deload = _set(48, 8);
    final up = _set(65, 10);
    for (final p in [
      _halves([a, deload, a], [up, up, up]),
      _halves([a, a, a], [deload, up, deload]),
      _halves([deload, a, deload], [deload, deload, up]),
    ]) {
      expect((p.early, p.late, p.movement), (a, up, LiftMovement.up));
      expect(p.change, closeTo(65 / 60 - 1, 1e-9));
    }
  });

  test('an equal estimate keeps the heavier set', () {
    final heavy = _set(80, 0);
    expect(_halves([a, heavy], [heavy, a]).early, heavy);
    expect(_halves([heavy, a], [a, heavy]).late, heavy);
  });

  test('weight and estimate apart: no "up" on a lighter set, no "down" beside '
      'a heavier one', () {
    // 100 x 3 is 110, 80 x 15 is 120.
    expect(_halves(_n(2, _set(100, 3)), _n(2, _set(80, 15))).movement,
        LiftMovement.steady);
    // 90 x 10 is 120, 85 x 10 is 113.3; the 105 x 1 day is a weight record.
    final early = _n(2, _set(90, 10));
    expect(_halves(early, [_set(85, 10), _set(85, 9)]).movement,
        LiftMovement.down);
    for (final late in [
      [_set(85, 10), _set(105, 1)],
      [_set(105, 1), _set(85, 10)],
    ]) {
      expect(_halves(early, late).movement, LiftMovement.steady);
    }
    // ... also when the heavy set was not that day's best.
    expect(
        _halves(early, [_set(85, 10), _set(80, 10, heaviest: 91)]).movement,
        LiftMovement.steady);
    // A heavier day in the early half too: down again.
    expect(
        _halves([_set(90, 10), _set(80, 10, heaviest: 106)],
            [_set(85, 10), _set(105, 1)]).movement,
        LiftMovement.down);
    // The early single does not stop an "up" of the working sets.
    expect(
        _halves([_set(60, 10), _set(70, 1)], _n(2, _set(65, 10))).movement,
        LiftMovement.up);
  });

  test('a lift the plateau rule calls flat is steady, its sets kept', () {
    final p = _halves(_n(2, a), _n(2, _set(80, 10)), plateaued: true);
    expect((p.movement, p.late!.weight), (LiftMovement.steady, 80));
  });

  test('assisted: the whole word, any case', () {
    for (final n in ['Assisted Pull Up', 'Band assisted dip', 'ASSISTED X']) {
      expect(isAssistedLift(n), isTrue, reason: n);
    }
    for (final n in ['Unassisted Pull Up', 'Bench Press', 'Assist Row']) {
      expect(isAssistedLift(n), isFalse, reason: n);
    }
  });
}
