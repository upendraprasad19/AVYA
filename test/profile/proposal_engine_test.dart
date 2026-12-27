// AS3a: which proposals are open (plan
// docs/plans/athlete-state-as3a-proposals.md, D3).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';

const today = '2027-01-31';
String back(int days) =>
    dayKeyOf(parseDayKey(today)!.subtract(Duration(days: days)));
String ahead(int days) =>
    dayKeyOf(parseDayKey(today)!.add(Duration(days: days)));

Proposal p(ProposalCode c, [String key = 'k']) =>
    Proposal(code: c, key: key, reason: 'r ${c.name}', fullChange: 'f');

var _seq = 0;
ProposalDecision d(ProposalCode c, ProposalDecisionKind k, String day,
        {int? seq, String key = 'k'}) =>
    ProposalDecision(code: c, key: key, kind: k, day: day, seq: seq ?? ++_seq);

List<ProposalCode> open(List<Proposal> cands, List<ProposalDecision> ds,
        [String t = today]) =>
    openProposals(candidates: cands, decisions: ds, todayKey: t)
        .map((x) => x.code)
        .toList();

void main() {
  const n1 = ProposalCode.n1, n3 = ProposalCode.n3, t1 = ProposalCode.t1;
  const r1 = ProposalCode.r1, fx = ProposalCode.fixture;
  const acc = ProposalDecisionKind.accepted, notNow = ProposalDecisionKind.notNow;
  const tooMuch = ProposalDecisionKind.tooMuch, stop = ProposalDecisionKind.stop;
  const resume = ProposalDecisionKind.resume;

  test('stoppedProposals: the last word per code is a stop, in catalogue order',
      () {
    List<String> stopped(List<ProposalDecision> ds) =>
        [for (final x in stoppedProposals(ds)) '${x.code.name}:${x.key}'];
    expect(stopped([]), isEmpty);
    expect(stopped([d(t1, stop, today), d(n1, stop, today, key: 'a')]),
        ['n1:a', 't1:k']);
    expect(stopped([d(n1, stop, today), d(n1, resume, today)]), isEmpty);
    expect(
        stopped([
          d(n1, stop, today, key: 'a'),
          d(n1, resume, today, key: 'a'),
          d(n1, stop, today, key: 'b'),
        ]),
        ['n1:b']);
    // The seq decides, not the place in the list; on a tie the later one.
    expect(stopped([d(n1, stop, today, seq: 9), d(n1, notNow, today, seq: 8)]),
        ['n1:k']);
    expect(stopped([d(n1, stop, today, seq: 9), d(n1, resume, today, seq: 9)]),
        isEmpty);
    for (final k in [acc, notNow, tooMuch, resume]) {
      expect(stopped([d(n1, k, today)]), isEmpty, reason: '$k');
    }
  });

  test('the weekly check is PRO but for n5, n7, r1 and the fixture', () {
    expect([
      for (final c in ProposalCode.values)
        if (!needsWeeklyCheck(c)) c,
    ], [ProposalCode.n5, ProposalCode.n7, r1, fx]);
    for (final c in ProposalCode.values) {
      for (final pro in [true, false]) {
        for (final first in [true, false]) {
          for (final review in [true, false]) {
            final rights =
                (pro: pro, firstCorrectionFree: first, reviewOpen: review);
            // The first calorie correction is everyone's, and so is the ask for
            // the food log that leads to it; the free review opens the two of
            // the diet plan.
            final anyway = pro ||
                !needsWeeklyCheck(c) ||
                first &&
                    const {ProposalCode.n1, ProposalCode.n2, ProposalCode.n6}
                        .contains(c);
            final byReview =
                !anyway && review && const {n3, ProposalCode.n4}.contains(c);
            expect(availableTo(c, rights), anyway || byReview,
                reason: '$c $rights');
            expect(openedByReview(c, rights), byReview, reason: '$c $rights');
          }
        }
      }
    }
  });

  test('no decision: every candidate, in catalogue order, at most three', () {
    expect(open([p(r1), p(t1), p(n3), p(n1), p(fx)], []), [n1, n3, t1]);
    expect(kMaxOpenProposals, 3);
  });

  test('one per code, the first wins, before the order and the cap', () {
    final got = openProposals(
        candidates: [p(n3, 'a'), p(n3, 'b'), p(t1), p(r1)],
        decisions: const [],
        todayKey: today);
    expect(got.map((x) => '${x.code.name}:${x.key}'), ['n3:a', 't1:k', 'r1:k']);
  });

  test('notNow, tooMuch and accepted: away for the return days, back on the day',
      () {
    for (final k in [notNow, tooMuch, acc]) {
      // 28 days (n1).
      expect(open([p(n1)], [d(n1, k, back(27))]), isEmpty, reason: '$k 27');
      expect(open([p(n1)], [d(n1, k, back(28))]), [n1], reason: '$k 28');
      // 14 days (n3).
      expect(open([p(n3)], [d(n3, k, back(13))]), isEmpty, reason: '$k 13');
      expect(open([p(n3)], [d(n3, k, back(14))]), [n3], reason: '$k 14');
      // The day itself.
      expect(open([p(n3)], [d(n3, k, today)]), isEmpty, reason: '$k today');
    }
  });

  test('an open T2 is alone with the cause: no T3, before the cap; held back '
      'or stopped it hides nothing', () {
    const t2 = ProposalCode.t2, t3 = ProposalCode.t3, t4 = ProposalCode.t4;
    expect(open([p(t3), p(t2)], []), [t2]);
    expect(open([p(n1), p(t2), p(t3), p(t4)], []), [n1, t2, t4]);
    expect(open([p(t3)], []), [t3]);
    for (final k in [notNow, tooMuch, acc, stop]) {
      expect(open([p(t2), p(t3)], [d(t2, k, today)]), [t3], reason: '$k');
    }
    expect(open([p(t2), p(t3)], [d(t2, notNow, back(28))]), [t2]);
  });

  test('the latest accept of a code, whatever came after it', () {
    expect(lastAcceptedOn([], n1, today), isNull);
    expect(
        lastAcceptedOn([
          d(n1, acc, back(9)),
          d(n1, acc, back(3)),
          d(n1, acc, back(5)),
          d(n1, stop, back(1)),
          d(n3, acc, today),
        ], n1, today),
        back(3));
    expect(lastAcceptedOn([d(n1, notNow, today)], n1, today), isNull);
    expect(lastAcceptedOn([d(n1, acc, today)], n1, today), today);
    // A clock set back, an unreadable day: as the engine, nothing holds.
    expect(lastAcceptedOn([d(n1, acc, ahead(1))], n1, today), isNull);
    expect(lastAcceptedOn([d(n1, acc, '')], n1, today), isNull);
  });

  test('a card answered today, whatever the answer; turning one on is none', () {
    expect(answeredAnyOn([], today), isFalse);
    for (final k in ProposalDecisionKind.values) {
      expect(answeredAnyOn([d(n1, k, today)], today),
          k != ProposalDecisionKind.resume, reason: k.name);
      expect(answeredAnyOn([d(n1, k, back(1))], today), isFalse, reason: k.name);
      // A day after today comes from a clock that was ahead: it says nothing.
      expect(answeredAnyOn([d(n1, k, ahead(1))], today), isFalse, reason: k.name);
    }
    expect(
        answeredAnyOn([
          d(n1, notNow, today),
          d(n1, ProposalDecisionKind.resume, today),
        ], today),
        isTrue);
  });

  test('accepted holds back the code whatever the key', () {
    expect(open([p(n3, 'new')], [d(n3, acc, back(1), key: 'old')]), isEmpty);
  });

  test('a decision holds back only its own code', () {
    expect(open([p(n1), p(n3)], [d(n1, notNow, today)]), [n3]);
  });

  test('stop holds back for good; resume clears it and what came before', () {
    expect(open([p(n3)], [d(n3, stop, back(400))]), isEmpty);
    expect(open([p(n3)], [d(n3, stop, back(400)), d(n3, resume, back(1))]),
        [n3]);
    expect(open([p(n3)], [d(n3, notNow, today), d(n3, resume, today)]), [n3]);
    expect(open([p(n3)], [d(n3, resume, back(5))]), [n3]);
  });

  test('order by seq alone: a clock set back cannot reorder or end a stop', () {
    // The stop's day is AFTER today (the clock was set back since).
    expect(open([p(n3)], [d(n3, stop, ahead(3))]), isEmpty);
    // A resume tapped later but dated earlier still comes last.
    expect(
        open([p(n3)], [
          d(n3, stop, ahead(3), seq: 1),
          d(n3, resume, back(2), seq: 2),
        ]),
        [n3]);
    // Given out of order, sorted by seq.
    expect(
        open([p(n3)], [
          d(n3, resume, back(2), seq: 9),
          d(n3, stop, back(1), seq: 4),
        ]),
        [n3]);
    expect(
        open([p(n3)], [
          d(n3, stop, back(2), seq: 9),
          d(n3, resume, back(1), seq: 4),
        ]),
        isEmpty);
  });

  test('the last decision decides', () {
    expect(open([p(n3)], [d(n3, stop, back(30)), d(n3, notNow, back(20))]),
        [n3],
        reason: 'a notNow after a stop replaces it; 20 >= 14');
    expect(open([p(n3)], [d(n3, notNow, back(20)), d(n3, notNow, back(2))]),
        isEmpty);
  });

  test('an unreadable or future day holds nothing back', () {
    for (final k in [notNow, tooMuch, acc]) {
      expect(open([p(n3)], [d(n3, k, '2027-13-40')]), [n3], reason: '$k bad');
      expect(open([p(n3)], [d(n3, k, ahead(1))]), [n3], reason: '$k future');
    }
    // No readable today: a declined card is held back, never let through.
    expect(open([p(n3)], [d(n3, notNow, today)], 'not a day'), isEmpty);
    expect(open([p(n3)], [], 'not a day'), [n3]);
  });
}
