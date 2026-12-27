// AS4a-4, D3 and D5: what the decision log says of the calorie target. Plan
// docs/plans/athlete-state-as4a4-burn-cards.md.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/features/profile/services/burn_correction_accepts.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';

const _today = '2027-01-31';
const _basis = 'desk_job|moderate|mifflin';
const _n1 = ProposalCode.n1, _n2 = ProposalCode.n2, _n5 = ProposalCode.n5;
const _accepted = ProposalDecisionKind.accepted;
const _notNow = ProposalDecisionKind.notNow;

var _seq = 0;

/// [code] answered with [kind], [ago] days before today; a negative one is a day
/// to come (a clock set back).
ProposalDecision _d(ProposalCode code, ProposalDecisionKind kind, int ago,
        {Map<String, dynamic> payload = const {}, int? seq}) =>
    ProposalDecision(
      code: code,
      key: '${code.name}:k',
      kind: kind,
      day: dayKeyOf(parseDayKey(_today)!.subtract(Duration(days: ago))),
      seq: seq ?? ++_seq,
      payload: payload,
    );

ProposalDecision _set(ProposalCode code, int pct,
        {int was = 0, int ago = 3, String basis = _basis, int? seq}) =>
    _d(code, _accepted, ago, seq: seq, payload: {
      'value': pct,
      if (pct != 0) 'basis': basis,
      'was_pct': was,
      if (was != 0) 'was_basis': basis,
    });

void main() {
  bool rests(ProposalCode code, List<ProposalDecision> log,
          [String today = _today]) =>
      calorieCardRests(code, log, today);

  test('after a step: 14 days to the way back, 28 to the next step', () {
    for (final step in [_n1, _n2]) {
      for (final next in [_n1, _n2]) {
        expect(rests(next, [_set(step, -10, ago: 27)]), isTrue);
        expect(rests(next, [_set(step, -10, ago: 28)]), isFalse);
      }
      expect(rests(_n5, [_set(step, -10, ago: 13)]), isTrue);
      expect(rests(_n5, [_set(step, -10, ago: 14)]), isFalse);
    }
  });

  test('after a way back by card: 28 days for every one', () {
    for (final next in [_n1, _n2, _n5]) {
      expect(rests(next, [_set(_n5, 0, was: -10, ago: 27)]), isTrue);
      expect(rests(next, [_set(_n5, 0, was: -10, ago: 28)]), isFalse);
    }
  });

  test('a slower pace moves the target too: it rests the others, and they '
      'rest it', () {
    const n7 = ProposalCode.n7;
    final slower = [_d(n7, _accepted, 13, payload: {'value': 'slow'})];
    for (final next in [_n1, _n2, _n5, n7]) {
      expect(rests(next, slower), isTrue, reason: next.name);
    }
    final older = [_d(n7, _accepted, 27, payload: {'value': 'slow'})];
    expect(rests(_n5, older), isFalse);
    expect(rests(_n2, older), isTrue);
    expect(rests(n7, [_set(_n2, -10, ago: 27)]), isTrue);
    expect(rests(n7, [_set(_n2, -10, ago: 28)]), isFalse);
    // It is no correction of the burn.
    expect(firstCorrectionIsFree(slower), isTrue);
    expect(lastCalorieAccept(slower), isNull);
  });

  test('a way back by hand counts as a change, a plain "not now" does not', () {
    final back = _d(_n2, _notNow, 5, payload: {kWayBackKey: true});
    expect(rests(_n1, [back]), isTrue);
    expect(rests(_n2, [back]), isTrue);
    expect(rests(_n5, [back]), isTrue);
    final late = _d(_n2, _notNow, 14, payload: {kWayBackKey: true});
    expect(rests(_n5, [late]), isFalse);
    expect(rests(_n2, [late]), isTrue);
    expect(rests(_n2, [_d(_n2, _notNow, 5), _d(_n5, _notNow, 5)]), isFalse);
    expect(rests(_n2, [_d(_n2, ProposalDecisionKind.stop, 5)]), isFalse);
  });

  test('whatever was answered after it, and only the calorie cards', () {
    expect(
        rests(_n2, [
          _set(_n2, -10, ago: 20),
          _d(_n2, ProposalDecisionKind.stop, 10),
          _d(_n2, ProposalDecisionKind.resume, 1),
        ]),
        isTrue);
    expect(rests(_n2, [_d(ProposalCode.t2, _accepted, 1)]), isFalse);
    expect(rests(_n2, []), isFalse);
  });

  test('a day to come or no day holds nothing; no today holds everything', () {
    expect(rests(_n2, [_set(_n2, -10, ago: -1)]), isFalse);
    expect(
        rests(_n2, [
          const ProposalDecision(
              code: _n2, key: 'k', kind: _accepted, day: 'soon', seq: 1),
        ]),
        isFalse);
    expect(rests(_n2, [], 'today'), isTrue);
  });

  test('the first correction is free until one was accepted', () {
    expect(firstCorrectionIsFree([]), isTrue);
    expect(
        firstCorrectionIsFree([
          for (final k in ProposalDecisionKind.values)
            if (k != _accepted) _d(_n2, k, 1),
          _set(_n5, 0, was: 5),
          _d(ProposalCode.n4, _accepted, 1),
        ]),
        isTrue);
    // Used is used, also after it was taken back.
    expect(firstCorrectionIsFree([_set(_n1, -4, ago: 300)]), isFalse);
    expect(
        firstCorrectionIsFree([
          _set(_n2, -10),
          _d(_n2, _notNow, 1, payload: {kWayBackKey: true}),
        ]),
        isFalse);
  });

  test('the last accept: the place in the log decides, not the list', () {
    final log = [
      _set(_n2, -8, seq: 4),
      _set(_n5, -3, was: -8, seq: 9),
      _set(_n1, -4, seq: 6),
      _d(_n2, _notNow, 0, seq: 12),
      _d(ProposalCode.t2, _accepted, 0, seq: 13, payload: {'value': 45}),
    ];
    expect(lastCalorieAccept(log), same(log[1]));
    expect(lastCalorieAccept([]), isNull);
  });
}
