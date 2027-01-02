/// Copy for the purchase surfaces of a build with NO purchase UI
/// (`PurchaseMode.none`, ADR-0022, plan sections 4 and 5.2).
///
/// Const-only. New copy has no em dashes; the purchase-mode strings returned by
/// the functions below are the ORIGINAL texts, kept byte for byte. No price, no website, no store name: Play's
/// steering rules. DRAFT wording: the Wardroom voice and psychology pass
/// (board card p06) runs before the no-purchase build ships. The card sentence
/// and the CLOSE word are the founder's (Q4b, 2026-11-20).
library;

import 'package:icanbefitter/core/constants/app_constants.dart';

class PurchaseCopy {
  PurchaseCopy._();

  /// Paywall letterhead eyebrow when nothing can be bought (the purchase build
  /// says `GO PRO`).
  static const String eyebrow = 'PRO';

  /// Label above the benefit list (the purchase build says `WHAT YOU UNLOCK`).
  static const String benefitsLabel = 'WHAT PRO INCLUDES';

  /// Subtitle for the generic paywall (the purchase build says "Upgrade to PRO
  /// and unlock your full potential."). Per-feature subtitles are descriptive
  /// and stay.
  static const String defaultSubtitle = 'Here is what PRO includes.';

  /// The neutral card (founder wording, Q4b).
  static const String card =
      "PRO isn't available to buy in this app yet. Already PRO? Sign in with the same account.";

  /// Re-reads the server-verified subscription (the old RESTORE).
  static const String checkStatusButton = 'CHECK MY PRO STATUS';

  /// Body of the Profile "MANAGE SUBSCRIPTION" sheet. It names no payment
  /// provider and promises no renewal: the same words are true for a web
  /// purchase, a free-days code and a store purchase (ADR-0022, U4a).
  static const String manageSubscription =
      'Your PRO plan is managed by our team. To cancel, change plans, or '
      'request a refund, reach out to us and we\'ll sort it within 24 hours.';

  /// Dismiss (the old MAYBE LATER implied a later purchase).
  static const String closeButton = 'CLOSE';

  /// Screen-reader label of the free user's PRO pill in a no-purchase build
  /// (the pill reads the same word as a PRO user's).
  static const String proPillFreeLabel = 'PRO plan details, not active';

  /// Shown INSIDE the neutral card when CHECK MY PRO STATUS cannot reach the
  /// server. A snackbar would render behind the modal sheet, and this button
  /// is the card's only action, so the failure has to be visible in place.
  static const String checkStatusFailed =
      "Couldn't check your PRO status. Check your connection and try again.";

  /// A free user's entry pill (Profile, AI Coach) when nothing can be bought:
  /// information, not a call to action. The purchase build says `GO PRO` /
  /// `UPGRADE`.
  static const String proInfo = 'PRO';

  /// The locked-content overlay button (the purchase build says
  /// `Upgrade to PRO`).
  static const String seeWhatProIncludes = 'See what PRO includes';

  /// The phase roadmap and workout preview buttons (the purchase build says
  /// `UPGRADE TO PRO  →`). They open the neutral sheet.
  static const String seeWhatProIncludesCta = 'SEE WHAT PRO INCLUDES  →';

  /// The coach composer hint at the daily limit (the purchase build says
  /// `Daily limit reached — Go PRO`).
  static const String dailyLimitReached = 'Daily limit reached';

  /// The PRO sheet when a free user is at the template limit.
  static String templateLimit({required bool purchaseUi}) {
    const room = 'Free keeps ${AppConstants.freeTemplateLimit} templates. '
        'Delete one to make room';
    return purchaseUi ? '$room, or go PRO for as many as you like.' : '$room.';
  }

  // ── The free weeks of AI are over ──
  // One wording for every build: it names what stays and sells nothing.

  /// The PRO sheet's feature: "AI coaching is a PRO feature".
  static const String freeAiEndedFeature = 'AI coaching';
  static const String freeAiEnded = 'Your free weeks of AI are over. '
      'Workouts, food search and your history stay free.';
  static const String freeAiEndsSoon = 'Your free weeks of AI end on Sunday. '
      'Workouts, food search and your history stay free.';
  /// In place of a daily count, which counts nothing any more.
  static const String freeAiEndedShort = 'AI IS PART OF PRO';
  static const String freeAiEndedChat =
      'Your free weeks of AI are over. Your old chats stay here.';

  /// Home, from the Wednesday of week 4. [meals] is null when the number would
  /// be small or too low.
  static const String freeAiEndsTitle = 'Free AI ends on Sunday';
  static String freeAiEndsBody(int? meals) =>
      '${meals == null ? '' : 'You logged $meals meals with AI in these weeks. '}'
      'Workouts, food search and your history stay free.';

  /// Weekly report card, locked (the purchase build says
  /// `Upgrade for weekly reports` / `Upgrade for Reports`).
  static const String weeklyReportsLocked = 'Weekly reports are a PRO feature';

  static String foodAnalysisLimit({required bool purchaseUi}) => purchaseUi
      ? 'Daily food analysis limit reached. Try again tomorrow or upgrade to PRO.'
      : 'Daily food analysis limit reached. Try again tomorrow.';

  static String photoAnalysisProRequired({required bool purchaseUi}) =>
      purchaseUi
          ? 'Photo analysis is a PRO feature. Upgrade to unlock it.'
          : 'Photo analysis is a PRO feature.';

  static String featureProRequired({required bool purchaseUi}) => purchaseUi
      ? 'This feature requires PRO. Upgrade to unlock it.'
      : 'This feature requires PRO.';

  /// Edit Profile: a free account asks for a second AI body fat estimate.
  static String freeBodyFatUsed({required bool purchaseUi}) => purchaseUi
      ? 'You\'ve used your free photo estimate. Type your body fat, or go PRO '
          'for up to 3 a day.'
      : 'You\'ve used your free photo estimate. Type your body fat. PRO '
          'includes up to 3 a day.';

  /// The plan-expired card's button.
  static String deployToPhase(int nextPhase, {required bool purchaseUi}) =>
      purchaseUi
          ? 'Deploy to Phase $nextPhase \u2014 go PRO \u2192'
          : 'Deploy to Phase $nextPhase \u2192';

  // ── Google Play build (`PurchaseMode.playBilling`, OI-519, +51) ──────────
  // Plan section 5. No website, no outside price: every price shown comes
  // from Google Play. No em dashes.

  /// The Play body's buy button (same words as the web build's button).
  static const String playBuyButton = 'UPGRADE TO PRO';

  /// Plan card labels.
  static const String playMonthly = 'MONTHLY';
  static const String playYearly = 'YEARLY';
  static const String playPerMonth = 'PER MONTH';
  static const String playPerYear = 'PER YEAR';

  /// The yearly card's saving line, computed from the two Play prices.
  static String playYearlySaving(int percent) => 'SAVE $percent%';

  /// Subscription terms under the buy button (Play subscriptions policy).
  static const String playRenewalTerms =
      'Renews automatically until you cancel. Cancel anytime in Google Play.';

  /// A referral-days user buying: Play starts a subscription today.
  static const String playReferralStartsToday =
      'Your paid plan starts the day you buy. Your free days end then.';

  static const String playLoading = 'Loading plans';
  static const String playConfirming = 'Confirming your PRO with Google Play';
  static const String playLoadFailed =
      "Couldn't load the plans. Check your connection and try again.";
  static const String playRetry = 'TRY AGAIN';

  /// Google `PENDING` (e.g. a cash payment not yet made).
  static const String playPending =
      'Payment pending. PRO unlocks once Google confirms it.';

  /// Google says this Google account already owns PRO and one check of THIS
  /// account found none: either this account's purchase is still being
  /// confirmed, or the subscription belongs to another AVYA account.
  static const String playOwnedByOtherAccount =
      'This Google account already has PRO. If you just bought it here, tap '
      'RESTORE in a minute. If not, it is on another AVYA account: sign in '
      'with that one, or manage it in Google Play.';

  /// The store's user is not (yet) the signed-in user: nothing was charged.
  static const String playAccountNotReady =
      'Your account is still loading. Try again in a moment.';

  static const String playPurchaseFailed =
      "The purchase didn't go through. Try again.";

  /// Google took the order but our server has not confirmed PRO yet.
  static const String playConfirmSlow =
      'Google took your order. PRO is still being confirmed: tap '
      'RESTORE in a minute.';

  /// RESTORE when the store check itself failed (503, rate limit, network):
  /// never "no PRO found" for a payer.
  static const String playCheckFailed =
      "Couldn't check your PRO right now. Try again in a few minutes.";

  static const String playRestored = 'PRO restored.';
  static const String playWelcome = 'You are PRO. Every feature is unlocked.';
  static const String playNothingToRestore =
      'No active PRO found for this account.';

  /// Already PRO: no plan cards, no buy button.
  static String proUntil(String date) => 'PRO until $date';

  static const String playManageButton = 'MANAGE IN GOOGLE PLAY';

  /// Delete account: what ends of PRO (`proLossWords`).
  static const String deleteEndsPro = 'Your PRO ends today';
  static const String deleteEndsFreePro = 'Your free PRO days end today';
  static const String deleteEndsNewPro = 'Your new PRO ends too';
  static const String deletePaymentPending =
      'Your payment is still being confirmed. '
      'Write to support before you delete.';
  static const String deleteNoRefund =
      'It does not renew, and deleting does not refund it. '
      'To ask for a refund, write to support first.';
  static const String deleteStopsPlay =
      'We stop the Google Play renewal before we delete your account. If we '
      "can't stop it, we ask you first. This does not refund past payments.";
  static const String deletePaymentRecordKept =
      'If you ever paid: a record of your payments, without your name, for up '
      'to 8 years. Indian tax law requires it.';

  /// Delete account: the renewal could not be stopped, and nothing is erased.
  static const String billingNotStoppedTitle = 'Your account is not deleted yet';
  static const String billingNotStoppedPlay =
      "We couldn't stop your Google Play subscription. Nothing was erased.\n\n"
      'Cancel it in Google Play, try again, or delete anyway. If you delete '
      'anyway, Google may keep charging you until the subscription is '
      'cancelled. We will keep trying to cancel it.';
  static const String billingNotStoppedWeb =
      "We couldn't confirm that no subscription is running. Nothing was "
      'erased.\n\n'
      'Try again, or delete anyway. If you delete anyway, you may be charged '
      'until the subscription is cancelled. If that happens, write to '
      'upendra@icanbefitter.com';
  static const String billingPlayMayBeStopped =
      'Your Google Play renewal may already be stopped.';
  static const String billingTryAgain = 'TRY AGAIN';
  static const String billingDeleteAnyway = 'DELETE ANYWAY';

  /// Delete account, Play variant of the receipts line.
  static const String playReceiptsKept =
      'Google Play keeps your purchase receipts.';
}
