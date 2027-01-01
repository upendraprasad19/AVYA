// What the app says to somebody who leaves (docs/plans/leaving-the-service.md).

import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/constants/subscription_plans.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_rules.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../providers/profile_provider.dart' show SubscriptionInfoData;

/// What is known of the record that would be erased. Null = not known, which is
/// never said as nothing or as the first rank.
typedef LeavingFacts = ({String? rankName, int? workouts, int? weeks});

const LeavingFacts kNoLeavingFacts = (rankName: null, workouts: null, weeks: null);

/// The stored values themselves: `getCurrentRank()` answers the first rank and
/// `totalWorkoutsDone()` answers 0 when there is nothing to read.
LeavingFacts leavingFactsOf(
    Map<dynamic, dynamic>? profile, Map<dynamic, dynamic>? progress, DateTime now) {
  final code = profile?['current_rank_code'];
  String? rank;
  for (final e in kRankLadder) {
    if (e.code == code) rank = e.displayName;
  }
  final done = progress?['total_workouts_done'];
  final days = rankServiceDaysOf(profile?['onboarding_completed_at'], null, now);
  return (
    rankName: rank,
    workouts: done is num ? done.toInt() : null,
    weeks: days == null ? null : days ~/ 7,
  );
}

/// The farewell. [bodyTalk]: nothing speaks against talk of the body
/// (`reviewFlags`); without it nobody is asked about their physique.
({String title, String body}) leavingWords(LeavingFacts facts,
    {required bool bodyTalk}) {
  final done = facts.workouts;
  final (question, answer) = done == 0
      ? (WardroomCopy.leavingAlready, WardroomCopy.leavingAlreadyAnswer)
      : done != null && bodyTalk
          ? (WardroomCopy.leavingPhysique, WardroomCopy.leavingPhysiqueAnswer)
          : (WardroomCopy.leavingHeading, WardroomCopy.leavingAnswer);
  final rank = facts.rankName;
  return (
    title: rank == null
        ? question
        : '$rank, ${question[0].toLowerCase()}${question.substring(1)}',
    body: '$answer ${WardroomCopy.leavingBreak}',
  );
}

/// The day PRO runs until as the app shows it: `14 Sep 2027`, the IST day.
String? proUntilText(SubscriptionInfoData info) {
  final until = info.displayExpiresAt ?? info.expiresAt;
  if (until == null) return null;
  final d = istDateOf(until);
  return '${d.day} ${kMonthNames[d.month - 1]} ${d.year}';
}

const kMonthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// What a deletion ends of PRO; null where there is none. It never says "paid":
/// a granted plan was not, and hears nothing of a refund. No store is named in a build that sells nothing
/// through it.
({String title, String body})? proLossWords(
    SubscriptionInfoData info, PurchaseMode mode) {
  if (!info.isPro) {
    return info.isVerifying
        ? (
            title: PurchaseCopy.deleteEndsNewPro,
            body: PurchaseCopy.deletePaymentPending
          )
        : null;
  }
  final date = proUntilText(info);
  final (title, rest) = info.isReferralTrial
      ? (
          PurchaseCopy.deleteEndsFreePro,
          // Bought during the free days, and not confirmed yet.
          info.isVerifying ? PurchaseCopy.deletePaymentPending : ''
        )
      : info.isPlayStore
          ? (
              PurchaseCopy.deleteEndsPro,
              mode.showsPlayBilling ? PurchaseCopy.deletePlayRefund : ''
            )
          : (
              PurchaseCopy.deleteEndsPro,
              kBoughtPlans.contains(info.plan)
                  ? PurchaseCopy.deleteNoRefund
                  : ''
            );
  return (
    title: title,
    body: [
      if (date != null)
        info.isReferralTrial ? 'They would run until $date.' : 'It would run until $date.',
      if (rest.isNotEmpty) rest,
    ].join(' '),
  );
}
