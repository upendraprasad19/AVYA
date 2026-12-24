// AS6e-3b (OI-300): Home's notice that a Progress Review can be written. Plan
// docs/plans/athlete-state-as6e3b-review-news.md, D3.

import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../repositories/progress_review_repository.dart';
import '../services/progress_review_answer.dart';
import '../services/progress_review_findings.dart';
import '../services/progress_review_flag.dart';
import '../services/progress_review_view.dart';
import '../services/review_news.dart';
import 'card_rights_provider.dart';
import 'profile_provider.dart' show subscriptionInfoProvider;
import 'progress_review_inputs_provider.dart';

/// Whether the notice stands. It watches the account alone: Home is always
/// alive, and the facts of a review are worked out from four weeks of logs.
class ProgressReviewNewsNotifier extends Notifier<bool> {
  /// The account this build answered for.
  String? _token;

  /// The IST day of the last look.
  String? _lookedOn;

  /// How often [markRead] ran: who saw the review while the server was asked is
  /// not told about it.
  int _reads = 0;

  @override
  bool build() {
    _token = ref.watch(authUserIdTokenProvider);
    _lookedOn = null;
    return false;
  }

  /// The switch, one account for this build, the token and the open boxes, and
  /// that account's logs are back.
  bool get _mayTouch {
    if (!ProgressReviewFlag.enabled || !ref.mounted) return false;
    if (_token != ref.read(authUserIdTokenProvider) ||
        _token != HiveUserSession.currentOwnerFullId) {
      return false;
    }
    try {
      return SyncService.instance.restoreSettledForCurrentUser;
    } catch (_) {
      return false; // no sync service
    }
  }

  /// At most one look in a run of the app and IST day; it also judges a notice
  /// that stands since yesterday again.
  Future<void> check() async {
    try {
      await _look();
    } catch (e, st) {
      debugPrint('[progressReviewNewsProvider] $e');
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'progress_review_news'));
    }
  }

  Future<void> _look() async {
    if (!_mayTouch) return;
    final today = istTodayStr();
    if (_lookedOn == today) return;
    final (:readable, :news) = ReviewNewsStore.read();
    final stands = reviewNewsShows(news, today);
    final covered = reviewNewsCovers(news,
        pro: ref.read(subscriptionInfoProvider).isPro, todayKey: today);
    state = false; // until the facts say otherwise
    if (!readable || (covered && !stands)) return;
    final facts = ref.read(progressReviewInputsProvider);
    if (facts is ReviewInputsWaiting) return; // the next trigger looks again
    // Before anything is awaited: ten resumes are one request.
    _lookedOn = today;
    // Nobody whose weight or eating worries us is called to a review.
    if (facts is! ReviewInputsRead ||
        facts.owner != _token ||
        facts.flags.isNotEmpty ||
        !reviewCanBeAsked(facts, reduced: false)) {
      return;
    }
    if (covered) {
      state = stands;
      return;
    }
    final owner = _token!;
    final reads = _reads;
    final answer = await ref
        .read(progressReviewRepositoryProvider)
        .send(reviewRequest(ReviewAsk.status, owner, const [], const []));
    // Riverpod keeps this object when another account signs in.
    if (!_mayTouch || _token != owner) return;
    if (answer is! ReviewStanding || answer.reduced) return;
    ref.read(freeReviewOnProvider.notifier).learn(answer.review);
    if (answer.done || _reads != reads) {
      _write((period: answer.period, on: kReviewNewsRead));
    } else if (news?.period != answer.period) {
      _write((period: answer.period, on: istTodayStr()));
    } else {
      // The phone holds the tier behind the server's: the record was right.
      state = reviewNewsShows(news, istTodayStr());
    }
  }

  /// The X, a tap on the notice, or the review's screen in any other way.
  void markRead() {
    if (!_mayTouch) return;
    _reads++;
    final news = ReviewNewsStore.read().news;
    if (news != null) _write((period: news.period, on: kReviewNewsRead));
  }

  void _write(ReviewNews news) {
    unawaited(ReviewNewsStore.write(news)); // readable at once
    state = reviewNewsShows(news, istTodayStr());
  }
}

final progressReviewNewsProvider =
    NotifierProvider<ProgressReviewNewsNotifier, bool>(
        ProgressReviewNewsNotifier.new);
