---
source: CLAUDE.md §10
migrated: 2026-05-18
status: scaffold
---

# Subscription Gate Pattern — Reference

> PRO feature keys, gate() pattern, _highValueFeatures set, server verification.
> Fetch via Read when adding/modifying subscription-gated features.

## PRO Feature Keys
```
phases_2_to_12         → auto-generate new 4-week plan after Week 4
ai_coach_unlimited     → dedicated coaching + higher daily limit (free = 7/day forever, no trial; PRO = 20/day). Gate id is internal and NOT renamed (rule 19).
weekly_ai_report       → weekly nutrition report ongoing (free = first report only)
progress_photos        → uploads beyond the free photo of the IST week (free: 1 per IST week; viewing free for all)
scan_meal_pro          → 3 scans/day (free = 3/month)
cart_auditor_pro       → 3 scans/day (free = 1/month)
ai_text_log_pro        → 10 text logs/day (free = 3/day)
morning_alert_pro      → AI-personalised morning message (free = generic push)
prediction_monthly     → fresh prediction card every month (free = once at onboarding)
adaptive_workouts      → AI workout adjustments from biometrics (Phase 2)
weekly_check           → the suggestion cards of the user's own log (free = the two open ones: calories back toward the formula, workout reminder time). Local PRO check; dark behind enable_proposals
```

**Q6 / APK Test #2 (2026-04-25):** `active_workout_mode` was REMOVED from PRO. Active workout logging is always free for everyone — table-stakes for any fitness app, gating it killed the entry-level experience without driving conversions. The `featureActiveWorkoutMode` constant is kept as `@Deprecated` so legacy callers don't break, but `_highValueFeatures` now contains exactly 3 features: `phases_2_to_12`, `ai_coach_unlimited`, `progress_photos`. Lock-down test in `test/subscription/high_value_features_test.dart`.

**`_highValueFeatures` exact set (server-verified via `verifyFromServer()`):**
```dart
static const Set<String> _highValueFeatures = {
  AppConstants.featurePhases2To12,
  AppConstants.featureAiCoachUnlimited,
  AppConstants.featureProgressPhotos,
};
```

## Purchase mode and the PRO surfaces (ADR-0022)

In a binary whose `PurchaseMode` is not `razorpay`, no surface names a price or offers to buy: `ProPillButton` reads `PRO`, the Profile UPGRADE chip, the expiry banner, the coach overflow item and the website row are hidden, and a locked feature opens `PaywallSheet` as the neutral body ("WHAT PRO INCLUDES", `CHECK MY PRO STATUS`, `CLOSE`). `gate()` and `verifyFromServer()` are unchanged: the `subscriptions` table stays the entitlement source, so an account that is PRO from the web keeps every feature on Android. See `docs/architecture/payment.md` (Purchase mode).

### Google Play build (`play_billing`, OI-519)

Upgrade affordances show again (`showsPurchaseUi`); prices, promo and website stay behind `showsRazorpay` / `showsWebLinks`. Three user-scoped Hive keys carry the Play display state, written only by `writeSubscriptionState` (a `null` argument DELETES the key, so every non-Play write clears them) and deleted by `_downgradeLocally`: `pro_store` (`'play'`), `pro_auto_renews`, `pro_store_expires_at`. Gating never reads them. They drive: no amber expiry banner for a renewing Play row, Profile `RENEWS` (only when it renews) / `EXPIRES`, the shown date (the store's own expiry, as the IST day), MANAGE IN GOOGLE PLAY for a Play row, and the paywall's "PRO until" view (an active paid plan of any store shows no buy button; referral days may buy). `SubscriptionInfoData` exposes `store`, `autoRenews`, `displayExpiresAt`, `isPlayStore`, `hasActivePaidPlan`.

## Shareable Cards (ALL FREE — growth engine)
```
workout_receipt        → PNG after every completed workout + viewable later via "View Card"
future_prediction      → AI forecast card (once free, monthly PRO)
video_share            → Remotion/Lambda video render (DEFERRED — hidden until post-launch)
```
All shareable cards include: ICANBEFITTER wordmark + QR code → www.icanbefitter.com
Packages: share_plus (native share sheet) + qr_flutter (client-side QR, zero server cost)

**Workout Receipt — View Past Cards:**
- Receipt data reconstructed on-the-fly from Hive exercise logs (`exercise_log_index_YYYY-MM-DD`)
- `WorkoutReceiptData.fromExerciseLogs(date)` — static factory, returns null if no logs
- `WorkoutReceiptSheet` — reusable bottom sheet (`lib/features/train/widgets/workout_receipt_sheet.dart`)
- Access points: Home screen completed card "View Card" button, Calendar day detail "View Workout Card" button
- Exercise logs store `volume_kg` field for exact volume reconstruction (falls back to `weight_kg × reps` for old logs); every writer and both lifetime totals use one rule (`exercise_volume.dart` `volumeOfSetMaps` / `exlogRowVolume`, OI-538 4e-ii-a1)

## Correct Usage (ALWAYS use this)
```dart
await subscriptionService.gate(
  'ai_food_analysis',
  onPro: () => analyseFood(),
  onFree: () => showPaywallSheet(context, feature: 'AI Food Analysis'),
);
```

## WRONG (never do this)
```dart
if (isPro) { analyseFood(); }  // ❌ NEVER
```

## isPro() Implementation
- Reads from Hive configBox: `{isPro: bool, expiresAt: DateTime, plan: String}`
- Checks local expiry date
- **kDebugMode guard:** If `expiresAt` is null, returns `true` only in debug mode (`kDebugMode`). In release builds, null expiry = free. Prevents rooted-device Hive tampering from granting PRO.
- Refreshes from Supabase on app launch (if online)
- If expired and offline → downgrade to free immediately (no grace period)
- Downgrade = soft lock: keep all data, show paywall on PRO features, read-only on PRO content. Progress photos (OI-348 Landing 3c, founder calls 2026-11-26): a lapsed PRO is treated as FREE: they keep, view and delete every photo and may add one photo per IST week, like any free user (the earlier lock, then the read-only gallery of OI-314, are superseded).
- **Phantom PRO fix:** `localActivationAt` is force-cleared after grace period expires on network error. Prevents stale local timestamp from keeping users in PRO after subscription lapses.
- **Grace window is DERIVED (OI-182):** `kPaymentGraceWindow` in `lib/core/constants/payment_timing.dart` = last verify retry (15 m) + `kActivationPhasesBudget` (225 s) + one bounded retry attempt (60 s) + 2 m margin ≈ 21 m 45 s; every network call in the activation flow is wrapped in `boundedAttempt`. A retry that verifies runs write-PRO-state → clear grace → refresh → clear `localActivationAt` in that order (`payment_retry_attempt.dart`). Retries are in-memory timers: best-effort under suspend / app kill.
- **No `users.subscription_*` mirror (OI-202, migration 152):** entitlement is derived from `public.subscriptions` only (`status='active' AND end_date > now()`); server-side expiry windows use `fetchLatestActiveEndByUser` (`_shared/subscription.ts`). razorpay-webhook and verify-payment write the `subscriptions` row and nothing else.
- **JWT refresh:** `razorpay_service` refreshes JWT before each verify-payment retry to prevent 401 errors during polling.
- **Server-side verification:** `gate()` calls `verifyFromServer()` (5-min cache TTL) for high-value features (`phases_2_to_12`, `ai_coach_unlimited`, `progress_photos`). Other features use local check only for low latency.

## gate() High-Value Features
```dart
static const Set<String> _highValueFeatures = {
  AppConstants.featurePhases2To12,
  AppConstants.featureAiCoachUnlimited,
  AppConstants.featureProgressPhotos,  // photo writes to user-scoped Storage bucket
};
// gate() checks server for these features, local-only for others
```

**Why `progress_photos` is high-value:** It triggers Supabase Storage writes to a user-scoped bucket. Since OI-348 Landing 3c the feature means "uploads beyond the free photo of the IST week": the screen's server-verified verdict picks the uncapped path or the free path (a weekly slot check before the picker), and the database enforces the free cap at both doors whatever a spoofed local flag says (the progress-photos free weekly cap migration, see below). Any feature that writes to Storage or spends cloud compute/storage on behalf of the user MUST be server-verified.

**A PRO-only screen gates ITSELF, and a lapsed user keeps their data (2026-10-05, R1-04; reworked 2026-10-08, OI-314).** *SUPERSEDED for progress photos by the next paragraph (OI-348 Landing 3c): the read-only gallery, the locked card and the `subscriptions` conjunct in the INSERT policy described below are gone; the self-gating principle still holds. Kept as history.* A gate on the door (a row, a button) is bypassed by any way in that does not go through it: on web, `#/profile/progress-photos` edited into an app that is already open (a fresh load goes through `/restoring` and lands on Home, so only a warm tab reaches it). So `ProgressPhotosScreen` decides for itself, and the Photos hub no longer gates the Progress row (a hub gate that showed a free user the paywall also locked a LAPSED user out of the photos they already held, which founder decision 6 of 2026-10-06 forbids). The screen runs `gateAndVerify(featureProgressPhotos)` through its single writer `_reload` (entry, Retry, the upgrade listener) and again on its Storage-writing action (`_onAddPhoto`, which waits on the server for up to 10 s when the 5-minute verify cache is stale, shows the busy spinner and ignores a second tap meanwhile). PRO → gallery and Add; not PRO with photos held → a read-only gallery (view, long-press delete; Add leads to the paywall and never to a picker); not PRO with none → a locked card (`ProLockedOverlay`); a user who upgrades gets the screen re-decided (`ref.listen` on `subscriptionInfoProvider`, with at most one re-run if the flip lands mid-reload). Client gates stop honest users and typed addresses; the enforcement a determined client cannot skip is a server rule (RLS or a BEFORE INSERT check, modelled on the AI-coach daily-cap trigger), which `progress_photos` has since migration 154 (`progress_photos_pro_insert_rls_rule`, row C5 of `docs/plans/progress-screen-pro-gate.md`): the Storage INSERT policy `progress_photos_insert_own` on the `progress-photos` bucket and a BEFORE INSERT trigger on `public.progress_photos` both require an active, unexpired `public.subscriptions` row (`status = 'active' AND end_date > now()`, the predicate `verify-subscription` reads). INSERT only: the SELECT and DELETE policies are untouched, so a lapsed user can still view and delete what they have (an `INSERT ... ON CONFLICT` by a lapsed user is refused too, so an existing row is edited with a plain UPDATE). Because `capture` uploads first, the refusal a client is expected to see is the Storage refusal (a `StorageException` whose message says "row-level security"; its `statusCode` is '403', taken from the response body, the HTTP status itself can be 400 or 403; expected, not yet verified against the live Storage API); the trigger's PostgREST `P0001` `progress_photo_pro_required` is the second line of defence. The client reads a refusal with `isProgressPhotoProRefusal` (conservative on purpose: a payer must never be sent to a paywall by a misread error) and the screen answers it per `PROF-09` (in `docs/architecture/functionality-flow.md`). Named residuals the rule does not close: the 5/day cap is client-side only, a signed upload URL minted while PRO stays usable until it expires, an object whose row insert then fails is an orphan, and a user who has JUST paid is refused until the `subscriptions` row exists (seconds, up to about 20 minutes in the worst realistic case: the client stops believing PRO at about 21 m 45 s, `kPaymentGraceWindow` in `lib/core/constants/payment_timing.dart`; the row can arrive later still if only Razorpay's own webhook retries deliver it, and the refusal is permanent if the webhook and every retry fail; the screen shows "still activating" while a payment is in flight and never the paywall); the retired chat bot (code deleted, OI-683) was not checked for progress-photo inserts.

**Free weekly photo (OI-348 Landing 3c, 2026-11-26; supersedes the PRO-only rule above for progress photos).** Founder calls: a free or lapsed user may HOLD one progress photo per IST week (Monday 00:00 IST), PRO has no cap, viewing is free, photos are resized to 2048 px. The screen no longer has a locked card: everyone gets the gallery and Add; the verified verdict picks PRO (uncapped) or free (`ensureFreeSlotOpen` before the picker; a used slot shows the weekly-used snackbar, GO PRO only when `showsUpgradeAffordance()`). Server (migration 193, `supabase/migrations/193_progress_photos_free_weekly_cap.sql`, applied live 2026-11-29): a BEFORE INSERT trigger on `storage.objects` for the bucket (`trg_progress_photo_object_cap`, `WHEN` on the bucket, SECURITY DEFINER, advisory lock per owner) caps a non-PRO folder owner at one object per IST week, because a policy conjunct is checked when a signed upload URL is MINTED and not when it lands; the INSERT policy goes back to own-folder; the row trigger counts rows in their OBJECT's week; an UPDATE cannot move `created_at`. Both refusals carry `progress_photo_pro_required` (42501 at Storage, P0001 at the row). The rule FAILS OPEN if the storage trigger is dropped (154's conjunct failed closed): accepted, named on OI-316. Plan `docs/plans/oi348-landing3c.md`, diagnose `f3c9a1`.
