# Deleting an account stops its subscription

Branch `delete-cancels-subscription` · tier L (Edge Function `delete-account`, catastrophic) · execution mode: inline · diagnose `9be2d6` · founder go 2027-01-02 ("Ok" to the version with "Delete anyway")

## 1. What is wrong, for a person

They delete their account and are told that it worked. If the one try to cancel their Google Play subscription failed, or if our table did not know the purchase yet, Google goes on charging them, and there is no account left to complain from. In the second case nobody hears of it: the RevenueCat customer, the handle for a cancel by hand, is deleted as well.

## 2. Facts (read 2027-01-02, `main` at 7ca8f8a6f)

| # | Fact | Where |
|---|---|---|
| F1 | One try per Play row of OUR table; a failure alerts and the erasure goes on; no row = no cancel, and the customer is deleted | `delete-account/revenuecat_leg.ts` (gone with this change) |
| F2 | The web sells single payments (Orders API). `razorpay_subscription_id` has no writer; live: 0 of 15 rows hold one | `create-razorpay-order/index.ts`, live table |
| F3 | `subscriptions` rows go by cascade, payment ids with them; the website says that payment records stay up to 8 years | live `pg_constraint`, icanbefitter.com/privacy |
| F4 | RevenueCat: the cancel stops the renewal, access stays until expiry; deleting a customer "WILL NOT cancel their subscription" | revenuecat.com/docs/api-v1/transactions, .../managing-subscriptions |
| F5 | Razorpay: a second cancel is a 400 "not cancellable in cancelled status" | razorpay.com/docs/api/payments/subscriptions/cancel-subscription |
| F6 | Google lets an app ask for a cancel first if it is clearly said; Apple (later) wants an immediate deletion to stay possible | support.google.com 13327111, developer.apple.com account deletion |
| F7 | RevenueCat does not say which form of the transaction id the cancel takes; its samples show `GPA....` with and without `..N`. We send what its own answer holds | same as F4 |
| F8 | No sign that the cancel has ever run live: no alert, and the only Play buyer (a tester, SANDBOX) still has the account | live tables |

## 3. The change

The course stands in `docs/architecture/payment.md` ("DPDP §17 erasure", step 4) and is not repeated here. The code is the mechanism: `_shared/stop_billing.ts`, `delete-account/index.ts` section 4 and 6b, `revenuecat-reconcile/billing_stop_jobs.ts`, `supabase/migrations/242_account_delete_billing.sql`.

Decisions:

- **Ask RevenueCat, not our table.** Our table only decides when RevenueCat gives no answer: a user with no trace of a purchase is deleted and looked at again by the hourly job; one with a trace is held up.
- **Our own row still counts** when RevenueCat answers and knows no Play purchase at all, but the row says that the plan renews: it is cancelled by the id of the row, and the store's answer stands.
- **The second look decides.** A lost answer and a double cancel both read right.
- **Held up, never locked in.** a2c8e6 let every failure through so that an outage cannot block a legal right. That stays true by `delete_anyway`. An app that cannot ask keeps the account, shows its general sentence with our address, and we are alerted.
- **What counts as able to bill:** no unsubscribe, and either not expired for more than three days, or paused or held (100 days). A refunded entry may still renew, so it is cancelled like any other.
- **The transaction id** goes as RevenueCat gives it, and after a 400, 404 or 422 once more without its renewal number (F7).
- **Time, at the very worst:** no request to cancel begins later than 60 seconds after billing began; the last one (6 s) and the second look (14 s) end by 80, the customer takes 13 more. Files and account have the rest of the 140. In the hourly job the 20 seconds end by about 55 in the same way, before the 60 of the older steps.
- **A job never ends by itself** while something may renew: a cancel that is taken but not shown, or refused for ever, is tried every hour; the alert after a day, then every week, says how to look and how to end it by hand. A rule that took a day of taken cancels for done was tried and removed: it would have dropped a running plan in silence.
- **The hourly job** lives in `revenuecat-reconcile`: same secret, same hour, no new cron job. Before the mirror switch, with a budget of its own. It looks for the account first: one whose deletion was refused after all keeps its plan. A fault counts as a try, so the alert after a day comes in any case.
- **The payment record** by a trigger, so that no way of deleting an account goes past it.
- **Flag (4.6):** `DISABLE_DELETE_BILLING_GATE`. The old cancel path is not kept: it is the defect.

**What this does not do.** Apple (no iPhone app yet). Renewing web plans (OI-213); their cancel, retry and alert are ready. A function killed for memory between the cancel and the deletion leaves an account whose renewal is off, as before. The user's id in alerts: OI-763. An account that is kept after one of two renewals was stopped, or whose deletion the sign-in service refuses, keeps PRO until its date and does not renew; only the dialog of the web part tells somebody with a Google Play plan that its renewal may be off. "Delete anyway" has five tries of its own beyond the five an hour.

## 4. Existing code checked

| Needed | Searched | Result |
|---|---|---|
| Reading a RevenueCat customer with a retry | `_shared/revenuecat_mirror.ts` | `fetchRevenueCatCustomer`, used |
| The cancel | `delete-account/revenuecat_leg.ts` | replaced: it read our table, tried once, and could not be used by the hourly job |
| Which entries bill | `mapCustomerToRows` | not fit: it drops products it does not know and says what grants PRO, not what bills |
| An alert that repeats at most once a day | `refused.ts` `write`, `payment_alert.ts`, `supabaseMirrorDb.alert` | none keyed by user and case without its own texts; `alertBilling` follows `refused.ts` |
| An hourly job | `revenuecat-reconcile` | extended |
| Exact-"true" switch, constant-time compare, uuid check | `isEnvExactlyTrue`, `timingSafeEqual`, `isUuid` | used |
| A dialog with three answers | `wardroom/ward_dialog.dart` | `showWardDialog` and `WardDialog` used; `wardConfirm` has two answers |
| Opening Google Play's page | `playManageOpenerProvider` | used |
| Token look-up for a script | `.claude/token_path.js` | used |

## 5. Order of going live (each step with its own go)

1. Migration. 2. `delete-account`, `revenuecat-reconcile`. 3. Web. 4. The next Android build. Steps 1 and 2 cover every app version. The wording comes with 3 and 4.
5. Proof with a license tester: buy in the internal track, WAIT FOR ONE RENEWAL (minutes in the sandbox; the id then ends in `..0`), delete the account, see "cancelled" in Google Play, no alert, no job, and in the function log which id was taken. It also proves the rights of our key at RevenueCat and how soon `unsubscribe_detected_at` stands.
