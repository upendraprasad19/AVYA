// AS6e-1c (OI-300): a user's Progress Review: where they stand, and asking for
// one. Plan docs/plans/athlete-state-as6e1b-review-app.md, section 3.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../repositories/progress_review_repository.dart';
import '../services/progress_review_answer.dart';
import '../services/progress_review_findings.dart';
import '../services/progress_review_sections.dart';
import '../services/progress_review_view.dart';
import 'card_rights_provider.dart';
import 'progress_review_inputs_provider.dart';

/// Everything it knows is in [state]: Riverpod keeps this object, its fields and
/// `ref.mounted` when another account signs in. It lives on when the screen
/// closes, so a request that runs is not sent a second time.
class ProgressReviewNotifier extends Notifier<ReviewState> {
  @override
  ReviewState build() {
    final token = ref.watch(authUserIdTokenProvider);
    final owner = HiveUserSession.currentOwnerFullId;
    return (
      owner: owner == token ? owner : null,
      run: Object(),
      standing: null,
      problem: null,
      passing: null,
      busy: false,
    );
  }

  /// Whether what began in [was] may still speak: the same sign-in (reading
  /// [state] runs [build] first when the token has changed), and the open boxes
  /// are of its owner.
  bool _isStill(ReviewState was) =>
      ref.mounted &&
      was.owner != null &&
      identical(state.run, was.run) &&
      HiveUserSession.currentOwnerFullId == was.owner;

  /// Asks where the user stands: when the screen opens, when they come back from
  /// their profile, whenever [ReviewStage.checking] shows, and after an answer
  /// that was lost. A flag of the phone needs no question: nothing the server
  /// holds may be shown. What it said before is not shown while it is asked: it
  /// may say less now.
  Future<void> open(ReviewInputs inputs) async {
    final was = state;
    if (!_isStill(was) || was.busy || inputs is! ReviewInputsRead) return;
    if (inputs.owner != was.owner) return;
    if (inputs.flags.isNotEmpty) {
      _set(standing: was.standing, passing: was.passing);
      return;
    }
    await _send(ReviewAsk.status, const [], const []);
  }

  /// Asks for a review from [inputs], the facts of this very frame. False when it
  /// was not sent: there is no button, or it would be the free user's one review
  /// and [yes] is missing, another account's, or to other parts.
  Future<bool> ask(ReviewInputs inputs, {FreeReviewYes? yes}) async {
    if (!_isStill(state)) return false;
    final view = reviewViewOf(inputs, state);
    if (view.busy || !view.canAsk || inputs is! ReviewInputsRead) return false;
    if (view.asksFirst &&
        yes != (owner: state.owner!, parts: readyPartsOf(view))) {
      return false;
    }
    // Only for a flag of the phone: one of the server's own can be gone by now,
    // and it reduces a review itself.
    final answer = await _send(
        view.asksFirst ? ReviewAsk.freeReview : ReviewAsk.review,
        inputs.flags.isEmpty
            ? inputs.material.findings
            : findingsWhenReduced(inputs.material),
        inputs.flags,
        sections: sectionsToSend(inputs.sections,
            reduced: inputs.flags.isNotEmpty));
    if (answer != null) {
      unawaited(ErrorTelemetry.logEvent('progress_review_asked',
          message: _outcome(answer)));
    }
    return true;
  }

  /// Null when somebody else is signed in by the time the answer is there.
  Future<ReviewAnswer?> _send(
      ReviewAsk ask, List<ReviewFinding> findings, List<String> flags,
      {List<ReviewFinding>? sections}) async {
    final was = state;
    state = (
      owner: was.owner,
      run: was.run,
      standing: ask == ReviewAsk.status ? null : was.standing,
      problem: null,
      passing: was.passing,
      busy: true,
    );
    final answer = await ref
        .read(progressReviewRepositoryProvider)
        .send(reviewRequest(ask, was.owner!, findings, flags,
            sections: sections));
    if (!_isStill(was)) {
      // The same sign-in, its boxes closed for a moment: it is asked anew.
      if (ref.mounted && identical(state.run, was.run)) _set();
      return null;
    }
    final standing = was.standing;
    ref.read(freeReviewOnProvider.notifier).learn(switch (answer) {
          ReviewStanding(:final review) => review,
          ReviewWritten(:final doc, stored: true) => doc,
          _ => null,
        });
    switch (answer) {
      case ReviewStanding():
        _set(standing: answer, passing: answer.done ? null : was.passing);
      case ReviewWritten(:final doc, stored: true, :final several):
        _set(
            standing: ReviewStanding(
                period: doc.periodKey ?? kFreeReviewPeriod,
                done: true,
                review: doc,
                several: several));
      case ReviewWritten(:final doc):
        _set(
            standing: doc.reduced ? const ReviewStanding(reduced: true) : standing,
            passing: doc);
      // PRO ended since the screen was opened; or the server flags this user no
      // more, and what they have is asked again before any sheet.
      case ReviewNeedsYes():
        _set(
            standing: standing == null || standing.reduced
                ? null
                : ReviewStanding(
                    review: standing.review, several: standing.several));
      case ReviewReducedToNothing():
        _set(
            standing: const ReviewStanding(reduced: true),
            problem: ReviewProblem.refused);
      case ReviewNone(:final problem):
        _set(standing: standing, passing: was.passing, problem: problem);
      // No answer to anything asked here: progressReviewListProvider asks for it.
      case ReviewList():
        _set(standing: standing, problem: ReviewProblem.unreachable);
    }
    return answer;
  }

  void _set(
          {ReviewStanding? standing,
          ReviewProblem? problem,
          ReviewDoc? passing}) =>
      state = (
        owner: state.owner,
        run: state.run,
        standing: standing,
        problem: problem,
        passing: passing,
        busy: false,
      );

  /// A closed list, the same for everybody: neither a word nor a number in it
  /// tells that somebody is flagged.
  static String _outcome(ReviewAnswer a) => switch (a) {
        ReviewNone(:final problem) => problem.name,
        ReviewReducedToNothing() => ReviewProblem.refused.name,
        ReviewNeedsYes() => 'confirm_free',
        ReviewWritten() || ReviewStanding() || ReviewList() => 'ready',
      };
}

final progressReviewProvider =
    NotifierProvider<ProgressReviewNotifier, ReviewState>(
        ProgressReviewNotifier.new);

/// All stored reviews (AS6e-2a), asked for each time their page opens, and again
/// for another account or after a flag that went; kept nowhere. Null without
/// somebody to ask for: the facts of the phone, which are there only for whoever
/// is signed in, say first that nothing is flagged.
final progressReviewListProvider =
    FutureProvider.autoDispose<ReviewAnswer?>((ref) async {
  final owner = ref.watch(progressReviewInputsProvider.select((i) =>
      i is ReviewInputsRead && i.flags.isEmpty ? i.owner : null));
  if (owner == null) return null;
  return ref
      .read(progressReviewRepositoryProvider)
      .send(reviewRequest(ReviewAsk.list, owner, const [], const []));
});
