// AS6e-1c (OI-300): what the server says about a Progress Review, typed. Pure.
// The answers: supabase/functions/progress-review/index.ts.

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

/// The version of the contract this app reads.
const int kReviewContractVersion = 1;

/// The period of the one review of a free user: their life.
const String kFreeReviewPeriod = 'free_lifetime';

final _period = RegExp(r'^(free_lifetime|pro_\d{4}-\d{2})$');

/// One sentence: [text] with `{{name}}` places, [values] what goes into them.
typedef ReviewLine = ({String code, String text, Map<String, Object?> values});

/// A review as the server wrote it.
class ReviewDoc {
  const ReviewDoc({
    required this.reduced,
    required this.wins,
    required this.watchouts,
    required this.notes,
    required this.next,
    this.periodKey,
    this.createdAt,
  });

  /// It leaves out goal, weight and food.
  final bool reduced;
  final List<ReviewLine> wins, watchouts, notes, next;

  /// Null for a review that was not stored, and for a period this app does not
  /// know.
  final String? periodKey;
  final DateTime? createdAt;

  /// Null for what is no review of [kReviewContractVersion].
  static ReviewDoc? of(Object? raw) {
    if (raw is! Map || raw['contract_version'] != kReviewContractVersion) {
      return null;
    }
    final findings = raw['findings'];
    if (findings is! List) return null;
    final byId = <Object?, (String, Map<String, Object?>)>{};
    for (final f in findings) {
      if (f is! Map || f['code'] is! String || f['values'] is! Map) return null;
      byId[f['id']] =
          (f['code'] as String, (f['values'] as Map).cast<String, Object?>());
    }
    List<ReviewLine>? lines(Object? list) {
      if (list is! List) return null;
      final out = <ReviewLine>[];
      for (final l in list) {
        final of = l is Map ? byId[l['finding_id']] : null;
        final text = l is Map ? l['text'] : null;
        if (of == null || text is! String) return null;
        out.add((code: of.$1, text: text, values: of.$2));
      }
      return out;
    }

    final wins = lines(raw['wins']), watchouts = lines(raw['watchouts']);
    final notes = lines(raw['notes']), next = lines(raw['next_four_weeks']);
    if (wins == null || watchouts == null || notes == null || next == null) {
      return null;
    }
    if (wins.isEmpty && watchouts.isEmpty) return null;
    final at = raw['created_at'], period = raw['period_key'];
    return ReviewDoc(
      reduced: raw['reduced'] == true,
      wins: wins,
      watchouts: watchouts,
      notes: notes,
      next: next,
      periodKey:
          period is String && _period.hasMatch(period) ? period : null,
      createdAt: at is String ? DateTime.tryParse(at) : null,
    );
  }
}

sealed class ReviewAnswer {
  const ReviewAnswer();
}

/// Where the user stands. [reduced]: no goal, weight and food talk for them, and
/// nothing else is said.
class ReviewStanding extends ReviewAnswer {
  const ReviewStanding(
      {this.reduced = false,
      this.period = kFreeReviewPeriod,
      this.done = false,
      this.review});
  final bool reduced;

  /// [kFreeReviewPeriod], or `pro_YYYY-MM`: the month of a PRO user.
  final String period;

  /// The review of [period] is written: [review]. Else [review] is the newest
  /// older one, or null.
  final bool done;
  final ReviewDoc? review;

  bool get pro => period != kFreeReviewPeriod;
}

/// A review; [stored] or for this moment only.
class ReviewWritten extends ReviewAnswer {
  const ReviewWritten(this.doc, {required this.stored});
  final ReviewDoc doc;
  final bool stored;
}

/// It would have been the free user's one, and they have not said yes.
class ReviewNeedsYes extends ReviewAnswer {
  const ReviewNeedsYes();
}

/// Nothing is left of a review that is reduced for safety.
class ReviewReducedToNothing extends ReviewAnswer {
  const ReviewReducedToNothing();
}

/// No review, and why.
enum ReviewProblem {
  /// Lost on the way: it can be written all the same.
  unreachable,
  signIn,
  update,

  /// The server does not take this request; asking again gives the same.
  refused,
  paused,
}

class ReviewNone extends ReviewAnswer {
  const ReviewNone(this.problem, {this.code});
  final ReviewProblem problem;

  /// The server's closed code, for the report.
  final String? code;
}

const _unreachable = ReviewNone(ReviewProblem.unreachable);

/// A gateway's "not now": too slow, too early, too many.
const _laterStatus = {408, 425, 429};

/// A 200 answer.
ReviewAnswer reviewAnswerOf(Object? data) {
  if (data is! Map) return _unreachable;
  ReviewAnswer? later(Object? raw) {
    final v = raw is Map ? raw['contract_version'] : null;
    return v is int && v > kReviewContractVersion
        ? const ReviewNone(ReviewProblem.update)
        : null;
  }

  switch (data['status']) {
    case 'disabled':
      return const ReviewNone(ReviewProblem.paused);
    case 'confirm_free':
      return const ReviewNeedsYes();
    case 'insufficient_data':
      return data['reduced'] == true
          ? const ReviewReducedToNothing()
          : const ReviewNone(ReviewProblem.refused, code: 'insufficient_data');
    case 'ready':
      final doc = ReviewDoc.of(data['review']);
      if (doc == null) return later(data['review']) ?? _unreachable;
      final stored = data['stored'] == true;
      // Stored, but for no period this app knows: where the user stands says it.
      if (stored && doc.periodKey == null) return _unreachable;
      return ReviewWritten(doc, stored: stored);
    case 'state':
      if (data['reduced'] == true) return const ReviewStanding(reduced: true);
      final raw = data['review'], period = data['period'];
      final doc = ReviewDoc.of(raw);
      if (raw != null && doc == null) return later(raw) ?? _unreachable;
      if (period is! String || !_period.hasMatch(period)) return _unreachable;
      return ReviewStanding(
          period: period, done: data['done'] == true && doc != null, review: doc);
  }
  return _unreachable;
}

/// Everything `callFunction` throws. [signedOut]: this phone holds no session any
/// more; the text of an error is the same for that and for a lost network.
ReviewAnswer reviewAnswerOfError(Object error, {required bool signedOut}) {
  if (error is TimeoutException) return _unreachable;
  if (error is FunctionException) {
    final details = error.details;
    final code = details is Map && details['error'] is String
        ? details['error'] as String
        : null;
    if (error.status == 401) return const ReviewNone(ReviewProblem.signIn);
    if (code == 'unsupported_version') {
      return const ReviewNone(ReviewProblem.update);
    }
    if (error.status >= 400 &&
        error.status < 500 &&
        !_laterStatus.contains(error.status)) {
      return ReviewNone(ReviewProblem.refused, code: code ?? '${error.status}');
    }
    return _unreachable;
  }
  return signedOut ? const ReviewNone(ReviewProblem.signIn) : _unreachable;
}
