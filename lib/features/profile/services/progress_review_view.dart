// AS6e-1c (OI-300): what the Progress Review screen shows and whether a review
// can be asked for. Pure; the ONE place with these rules. Plan
// docs/plans/athlete-state-as6e1b-review-app.md, section 4.

import '../providers/progress_review_inputs_provider.dart';
import 'progress_review_answer.dart';
import 'progress_review_findings.dart';

/// What is known of this user's reviews in this run of the app.
typedef ReviewState = ({
  /// The account everything here belongs to; null = nobody.
  String? owner,

  /// New with every sign-in, so that an answer to the last one is known.
  Object? run,

  /// Null until the server has said where the user stands.
  ReviewStanding? standing,

  /// The last answer that brought no review.
  ReviewProblem? problem,

  /// A review that was not stored: reduced for safety, or with a part left out.
  ReviewDoc? passing,

  /// Something is on its way to the server.
  bool busy,
});

enum ReviewStage {
  waiting,
  failed,
  problem,

  /// The server has not said yet where the user stands.
  checking,
  parts,

  /// A review that stays: no other one before the next period.
  done,

  /// An older stored review, and the parts for the next one.
  older,

  /// A review that was not stored.
  passing,
}

typedef ReviewView = ({
  ReviewStage stage,
  ReviewDoc? review,
  ReviewProblem? problem,

  /// No goal, weight and food: only [kReducedReviewParts] are named.
  bool reduced,

  /// The parts to name, and those of them that are ready. None before the server
  /// has said that this user gets goal and food talk.
  Set<ReviewPart> parts,
  Set<ReviewPart> ready,

  /// A part of the log could not be read.
  bool partFailed,

  /// The button that writes a review is there; it is off while [busy].
  bool canAsk,

  /// Asking spends the one review of a free user: the sheet comes first.
  bool asksFirst,
  bool busy,

  /// The way to all stored reviews is there.
  bool several,
});

/// The yes to the sheet: whose it was, and which parts were ready in it.
typedef FreeReviewYes = ({String owner, String parts});

/// The parts of a [FreeReviewYes], as text: two sets are never equal.
String readyPartsOf(ReviewView view) => [
      for (final p in ReviewPart.values)
        if (view.ready.contains(p)) p.name,
    ].join(' ');

/// The one rule for the button. A failed part would be a hole in the review of a
/// lifetime.
bool reviewCanBeAsked(ReviewInputsRead read, {required bool reduced}) =>
    !read.partFailed && reviewReady(read.material, reduced: reduced);

/// The first row that fits decides. A flag comes before everything the server
/// ever sent, so what it takes away is gone on the next frame.
ReviewView reviewViewOf(ReviewInputs inputs, ReviewState state) {
  ReviewView view(ReviewStage stage,
          {ReviewDoc? review,
          ReviewProblem? problem,
          bool reduced = false,
          Set<ReviewPart> ready = const {},
          bool partFailed = false,
          bool canAsk = false,
          bool asksFirst = false}) =>
      (
        stage: stage,
        review: review,
        problem: problem,
        reduced: reduced,
        parts: switch (stage) {
          ReviewStage.waiting ||
          ReviewStage.failed ||
          ReviewStage.checking =>
            const {},
          _ => reduced ? kReducedReviewParts : ReviewPart.values.toSet(),
        },
        ready: reduced ? ready.intersection(kReducedReviewParts) : ready,
        partFailed: partFailed,
        canAsk: canAsk,
        asksFirst: asksFirst,
        busy: state.busy,
        several: (stage == ReviewStage.done || stage == ReviewStage.older) &&
            state.standing!.several,
      );

  final ReviewInputsRead read;
  switch (inputs) {
    case ReviewInputsWaiting():
      return view(ReviewStage.waiting);
    case ReviewInputsFailed():
      return view(ReviewStage.failed);
    // The facts of whoever was signed in a moment ago.
    case ReviewInputsRead(:final owner) when owner != state.owner:
      return view(ReviewStage.waiting);
    case ReviewInputsRead():
      read = inputs;
  }
  final standing = state.standing;
  final reduced = read.flags.isNotEmpty || (standing?.reduced ?? false);
  // A review with goal, weight or food in it is not shown to somebody who is
  // flagged now, nor a reduced one to somebody who no longer is.
  final passing = state.passing?.reduced == reduced ? state.passing : null;
  final canAsk = reviewCanBeAsked(read, reduced: reduced);
  if (reduced) {
    final problem = state.problem;
    return problem != null
        ? view(ReviewStage.problem, problem: problem, reduced: true)
        : view(passing == null ? ReviewStage.parts : ReviewStage.passing,
            review: passing,
            reduced: true,
            ready: read.material.parts,
            partFailed: read.partFailed,
            canAsk: canAsk);
  }
  if (state.problem case final problem?) {
    return view(ReviewStage.problem, problem: problem);
  }
  if (standing == null) return view(ReviewStage.checking);
  final review = standing.review;
  if (passing != null) {
    return view(ReviewStage.passing,
        review: passing,
        ready: read.material.parts,
        partFailed: read.partFailed,
        canAsk: canAsk,
        asksFirst: !standing.pro);
  }
  if (standing.done) return view(ReviewStage.done, review: review);
  return view(review == null ? ReviewStage.parts : ReviewStage.older,
      review: review,
      ready: read.material.parts,
      partFailed: read.partFailed,
      canAsk: canAsk,
      asksFirst: !standing.pro);
}

enum ReviewListStage { waiting, failed, reduced, checking, problem, list }

typedef ReviewListView = ({
  ReviewListStage stage,
  ReviewProblem? problem,
  List<StoredReview> reviews,
});

/// What the page with all stored reviews shows (AS6e-2a). [account]: who is signed
/// in; [answer]: null while the server is asked. The first row that fits decides.
/// They were written before a flag and can talk of goal, weight and food, so none
/// is shown with one, nor before the phone has looked for one.
ReviewListView reviewListViewOf(ReviewInputs inputs,
    {required String? account, required ReviewAnswer? answer}) {
  ReviewListView view(ReviewListStage stage,
          {ReviewProblem? problem, List<StoredReview> reviews = const []}) =>
      (stage: stage, problem: problem, reviews: reviews);
  switch (inputs) {
    case ReviewInputsWaiting():
      return view(ReviewListStage.waiting);
    case ReviewInputsFailed():
      return view(ReviewListStage.failed);
    case ReviewInputsRead(:final owner) when owner != account:
      return view(ReviewListStage.waiting);
    case ReviewInputsRead(:final flags) when flags.isNotEmpty:
      return view(ReviewListStage.reduced);
    case ReviewInputsRead():
      break;
  }
  return switch (answer) {
    null => view(ReviewListStage.checking),
    ReviewStanding(reduced: true) => view(ReviewListStage.reduced),
    ReviewList(:final reviews) => view(ReviewListStage.list, reviews: reviews),
    ReviewNone(:final problem) =>
      view(ReviewListStage.problem, problem: problem),
    _ => view(ReviewListStage.problem, problem: ReviewProblem.unreachable),
  };
}
