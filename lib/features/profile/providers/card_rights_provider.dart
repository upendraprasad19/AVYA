// AS6e-3a (OI-300): what this user may get of the suggestions, worked out once.
// Plan docs/plans/athlete-state-as6e3-review-opens.md, D1 and D4.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show calendarWeekProvider;

import '../services/burn_correction_accepts.dart';
import '../services/free_review_window.dart';
import '../services/progress_review_answer.dart';
import '../services/progress_review_flag.dart';
import '../services/proposal_catalogue.dart';
import 'profile_provider.dart' show subscriptionInfoProvider;
import 'proposal_decisions_provider.dart';

/// The IST day the free review was written; null when none is known.
class FreeReviewOnNotifier extends Notifier<String?> {
  @override
  String? build() {
    final token = ref.watch(authUserIdTokenProvider);
    if (!ProgressReviewFlag.enabled ||
        HiveUserSession.currentOwnerFullId != token) {
      return null;
    }
    return FreeReviewDay.read();
  }

  /// [doc] as the server sent it for the user whose boxes are open now: the
  /// caller has checked that in the same synchronous stretch.
  void learn(ReviewDoc? doc) {
    final at = doc?.createdAt;
    if (at == null || doc?.periodKey != kFreeReviewPeriod) return;
    final day = istDateStr(at);
    if (day == state) return;
    state = day;
    unawaited(FreeReviewDay.write(day));
  }
}

final freeReviewOnProvider = NotifierProvider<FreeReviewOnNotifier, String?>(
    FreeReviewOnNotifier.new);

final cardRightsProvider = Provider.autoDispose<CardRights>((ref) {
  final writtenOn = ref.watch(freeReviewOnProvider);
  // The day, for a window that ends at midnight.
  if (writtenOn != null) ref.watch(calendarWeekProvider);
  return (
    pro: ref.watch(subscriptionInfoProvider.select((s) => s.isPro)),
    firstCorrectionFree:
        ref.watch(proposalDecisionsProvider.select(firstCorrectionIsFree)),
    reviewOpen: reviewStillOpens(writtenOn, istTodayStr()),
  );
});
