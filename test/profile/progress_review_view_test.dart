// AS6e-1c (plan docs/plans/athlete-state-as6e1b-review-app.md, section 4): what
// the Progress Review shows, and when one can be asked for.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/profile/services/progress_review_view.dart';

const _all = {...ReviewPart.values};
const _three = {ReviewPart.goal, ReviewPart.foodLog, ReviewPart.lifts};

ReviewInputsRead _facts({
  Set<ReviewPart> parts = _three,
  bool strong = false,
  List<String> flags = const [],
  bool partFailed = false,
  String owner = 'u',
}) =>
    ReviewInputsRead(
        owner: owner,
        material: (findings: const [], parts: parts, strong: strong),
        flags: flags,
        profileGap: false,
        partFailed: partFailed);

ReviewDoc _doc({bool reduced = false, String? period}) => ReviewDoc(
    reduced: reduced,
    wins: const [(code: 'x', text: 'x', values: {})],
    watchouts: const [],
    notes: const [],
    next: const [],
    periodKey: period);

ReviewState _state({
  ReviewStanding? standing,
  ReviewProblem? problem,
  ReviewDoc? passing,
  bool busy = false,
}) =>
    (
      owner: 'u',
      run: null,
      standing: standing,
      problem: problem,
      passing: passing,
      busy: busy,
    );

void main() {
  test('a review can be asked for: the bar, and nothing of the log unread', () {
    bool can(ReviewInputsRead f, {bool reduced = false}) =>
        reviewCanBeAsked(f, reduced: reduced);
    expect(can(_facts()), isTrue);
    expect(can(_facts(partFailed: true)), isFalse);
    expect(can(_facts(parts: const {ReviewPart.goal, ReviewPart.lifts})),
        isFalse);
    expect(
        can(_facts(
            parts: const {ReviewPart.goal, ReviewPart.lifts}, strong: true)),
        isTrue);
    expect(can(_facts(parts: const {ReviewPart.goal, ReviewPart.foodLog}),
        reduced: true), isFalse);
  });

  final stored = _doc(period: 'free_lifetime');
  final left = _doc();
  final reducedDoc = _doc(reduced: true);
  const free = ReviewStanding();
  const pro = ReviewStanding(period: 'pro_2027-01');
  const flagged = ReviewStanding(reduced: true);

  /// Everything the server can have said.
  final states = <String, ReviewState>{
    for (final (name, standing) in [
      ('nothing', null), ('free', free), ('pro', pro), ('flagged', flagged), //
      ('done', ReviewStanding(done: true, review: stored)),
      ('older', ReviewStanding(period: 'pro_2027-01', review: stored)),
    ])
      for (final problem in [null, ...ReviewProblem.values])
        for (final (kind, passing) in [
          ('', null), ('left', left), ('reduced', reducedDoc), //
        ])
          for (final busy in [false, true])
            '$name ${problem?.name} $kind $busy': _state(
                standing: standing,
                problem: problem,
                passing: passing,
                busy: busy),
  };

  test('the facts of somebody else: as if there were none', () {
    for (final MapEntry(key: name, value: state) in states.entries) {
      final v = reviewViewOf(_facts(owner: 'somebody else'), state);
      expect((v.stage, v.review, v.canAsk), (ReviewStage.waiting, null, false),
          reason: name);
    }
  });

  test('the logs are not back, or cannot be read: nothing the server sent, no '
      'button', () {
    for (final MapEntry(key: name, value: state) in states.entries) {
      for (final (inputs, stage) in [
        (const ReviewInputsWaiting(), ReviewStage.waiting),
        (const ReviewInputsFailed(), ReviewStage.failed),
      ]) {
        final v = reviewViewOf(inputs, state);
        expect((v.stage, v.review, v.problem, v.canAsk, v.busy),
            (stage, null, null, false, state.busy),
            reason: name);
        expect(v.parts, isEmpty);
      }
    }
  });

  test('a flagged user, by the phone or by the server: no review that talks of '
      'goal, weight and food in any state, and only the two parts', () {
    for (final MapEntry(key: name, value: state) in states.entries) {
      final byPhone = reviewViewOf(_facts(parts: _all, flags: ['minor']), state);
      final views = [
        byPhone,
        if (state.standing?.reduced ?? false)
          reviewViewOf(_facts(parts: _all), state),
      ];
      for (final v in views) {
        expect(v.reduced, isTrue, reason: name);
        expect(v.review == null || v.review!.reduced, isTrue, reason: name);
        expect(v.parts, kReducedReviewParts);
        expect(v.asksFirst, isFalse, reason: 'it uses nothing up');
        expect(v.stage,
            isIn([ReviewStage.problem, ReviewStage.parts, ReviewStage.passing]));
        if (v.stage != ReviewStage.problem) {
          expect(v.ready, kReducedReviewParts);
          expect(v.canAsk, isTrue);
        }
      }
    }
    expect(
        reviewViewOf(_facts(flags: ['minor']), _state(passing: reducedDoc))
            .stage,
        ReviewStage.passing);
  });

  test('nobody else sees a reduced review', () {
    for (final MapEntry(key: name, value: state) in states.entries) {
      if (state.standing?.reduced ?? false) continue;
      final v = reviewViewOf(_facts(), state);
      expect(v.reduced, isFalse);
      expect(v.review?.reduced ?? false, isFalse, reason: name);
      expect(v.parts, v.stage == ReviewStage.checking ? isEmpty : _all);
    }
  });

  test('a flagged user: one of the two parts opens it, the others do not', () {
    bool ask(Set<ReviewPart> parts) =>
        reviewViewOf(_facts(parts: parts, strong: true, flags: ['minor']),
                _state())
            .canAsk;
    expect(ask({ReviewPart.lifts}), isTrue);
    expect(ask({ReviewPart.trainingDays}), isTrue);
    expect(ask({ReviewPart.goal, ReviewPart.foodLog, ReviewPart.protein}),
        isFalse);
  });

  test('before the server has said where the user stands: no button, and no '
      'word of goal or food, which it may not want said', () {
    for (final busy in [false, true]) {
      final v = reviewViewOf(_facts(parts: _all, strong: true), _state(busy: busy));
      expect((v.stage, v.canAsk, v.busy), (ReviewStage.checking, false, busy));
      expect([v.parts, v.ready], everyElement(isEmpty));
    }
  });

  test('a problem comes before everything that is no flag', () {
    for (final p in ReviewProblem.values) {
      for (final standing in [null, free, pro]) {
        final v = reviewViewOf(_facts(),
            _state(standing: standing, problem: p, passing: left));
        expect((v.stage, v.problem, v.canAsk, v.review),
            (ReviewStage.problem, p, false, null));
      }
    }
  });

  test('nothing written yet: the parts, a button from three on, the sheet for a '
      'free user', () {
    ReviewView of(Set<ReviewPart> parts,
            {ReviewStanding standing = free, bool strong = false}) =>
        reviewViewOf(
            _facts(parts: parts, strong: strong), _state(standing: standing));
    final v = of(_three);
    expect((v.stage, v.canAsk, v.asksFirst), (ReviewStage.parts, true, true));
    expect(v.ready, _three);
    expect(of(_three, standing: pro).asksFirst, isFalse);
    expect(of({ReviewPart.goal, ReviewPart.protein}).canAsk, isFalse);
    expect(of({ReviewPart.goal, ReviewPart.protein}, strong: true).canAsk,
        isTrue);
  });

  test('a part of the log that cannot be read: no button, it would be the one '
      'for life', () {
    for (final (standing, flags) in [
      (free, const <String>[]),
      (pro, const <String>[]),
      (ReviewStanding(period: 'pro_2027-01', review: stored), const <String>[]),
      (free, const ['minor']),
    ]) {
      final v = reviewViewOf(_facts(parts: _all, partFailed: true, flags: flags),
          _state(standing: standing));
      expect((v.canAsk, v.partFailed), (false, true));
    }
  });

  test('the review of this period: it stays, and no button', () {
    final v = reviewViewOf(_facts(parts: _all, strong: true),
        _state(standing: ReviewStanding(done: true, review: stored)));
    expect((v.stage, v.review, v.canAsk), (ReviewStage.done, stored, false));
  });

  test('an older one: it is read, and the next one can be written', () {
    ReviewView of(ReviewStanding s, [Set<ReviewPart> parts = _three]) =>
        reviewViewOf(_facts(parts: parts), _state(standing: s));
    final v = of(ReviewStanding(period: 'pro_2027-01', review: stored));
    expect((v.stage, v.review, v.canAsk, v.asksFirst),
        (ReviewStage.older, stored, true, false));
    // PRO ended, and the free one was never used.
    expect(of(ReviewStanding(review: stored)).asksFirst, isTrue);
    expect(of(ReviewStanding(period: 'pro_2027-01', review: stored), {}).canAsk, isFalse);
  });

  test('a review that was not saved: shown, and it can be asked for again', () {
    final v = reviewViewOf(_facts(), _state(standing: free, passing: left));
    expect((v.stage, v.review, v.canAsk, v.asksFirst),
        (ReviewStage.passing, left, true, true));
  });

  test('the way to all reviews: under one that stays or an older one, and only '
      'when the server says there are more', () {
    ReviewView of(ReviewStanding? s, {List<String> flags = const []}) =>
        reviewViewOf(_facts(flags: flags), _state(standing: s));
    for (final done in [true, false]) {
      expect(of(ReviewStanding(done: done, review: stored, several: true)).several,
          isTrue);
      expect(of(ReviewStanding(done: done, review: stored)).several, isFalse);
    }
    expect(
        of(ReviewStanding(done: true, review: stored, several: true),
            flags: ['minor']).several,
        isFalse);
    expect(of(null).several, isFalse);
    expect(
        reviewViewOf(
            _facts(),
            _state(
                standing: ReviewStanding(review: stored, several: true),
                passing: left)).several,
        isFalse);
  });

  test('the page of all reviews: nothing of them with a flag, before the phone '
      'has looked for one, or for another account', () {
    final list = ReviewList([(at: DateTime.utc(2026, 12, 1), doc: stored)]);
    String of(ReviewInputs i, ReviewAnswer? a, {String? account = 'u'}) {
      final v = reviewListViewOf(i, account: account, answer: a);
      expect(v.reviews.isNotEmpty, v.stage == ReviewListStage.list);
      expect(v.problem != null, v.stage == ReviewListStage.problem);
      return '${v.stage.name}${v.problem == null ? '' : ' ${v.problem!.name}'}';
    }

    expect(of(_facts(), list), 'list');
    for (final answer in [list, null]) {
      expect(of(const ReviewInputsWaiting(), answer), 'waiting');
      expect(of(const ReviewInputsFailed(), answer), 'failed');
      expect(of(_facts(), answer, account: 'w'), 'waiting');
      expect(of(_facts(), answer, account: null), 'waiting');
      expect(of(_facts(owner: 'w', flags: ['minor']), answer), 'waiting');
      for (final flag in ['very_low_intake', 'minor']) {
        expect(of(_facts(flags: [flag]), answer), 'reduced');
      }
    }
    expect(of(_facts(), null), 'checking');
    expect(of(_facts(), const ReviewStanding(reduced: true)), 'reduced');
    for (final p in ReviewProblem.values) {
      expect(of(_facts(), ReviewNone(p)), 'problem ${p.name}');
    }
    // No answer to this question.
    expect(of(_facts(), const ReviewStanding()), 'problem unreachable');
    expect(of(_facts(), const ReviewNeedsYes()), 'problem unreachable');
    // A part of the log that cannot be read hides no flag the phone found, and
    // says nothing about a stored review.
    expect(of(_facts(partFailed: true), list), 'list');
  });
}
