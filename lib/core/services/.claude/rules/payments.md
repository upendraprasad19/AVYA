---
paths:
  - "free_ai_window.dart"
  - "subscription_service.dart"
  - "razorpay_service.dart"
  - "razorpay_web_checkout.dart"
  - "razorpay_web_checkout_stub.dart"
  - "razorpay_web_checkout_web.dart"
  - "play_billing_service.dart"
  - "payment_end_estimate.dart"
  - "payment_retry_attempt.dart"
  - "referral_flags.dart"
  - "sync_service.dart"
---

# Subscription and payment

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `subscription_state` / `subscription_payment_grace_window` | `subscription_service.dart` `writeSubscriptionState` + Razorpay webhook handlers | `subscriptionInfoProvider`, `gate()` |
| `free_ai_window` | `free_ai_window.dart` `FreeAiWindow.refresh`: the server's `my_free_ai_ends_at` into userBox `free_ai_ends_at`; null deletes it, a failure changes nothing, of two calls the later wins. Asked at start, sign-in, after onboarding reached the server (also by its replay) and on resume after 6 h. The date itself is stored once by the server and never moves | `freeAiStateProvider` (open, endsSoon from Wednesday of the last week, ended; PRO always open), in `day_rollover_service`'s list. The server decides again on every call |
| `trial_stacking_client_estimate` (OI-341 B2b) | `razorpay_service.dart` `openCheckout` records `{plan, stacks_after}` per ORDER ID (`PendingCheckouts`, cleared on user change); `handlePaymentConfirmed` resolves its own order's record before its first await; every local end estimate is `estimatePaidEndDate` (`payment_end_estimate.dart`, pure). A 409 from a trial row keeps the heal, shows `PaymentCopy.trialUpgradeUnavailable` | the server's `end_date` replaces the estimate once the poll, verify-payment, a retry, `refreshFromSupabase` or the next launch reads it; `subscriptionInfoProvider` (`isReferralTrial`) feeds the paywall line. Merge only after the door opens. |
