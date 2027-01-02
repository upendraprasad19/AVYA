# Go-Live Checklist — Play Store (Android) + App Store (iOS)

> **Created 2026-08-24.** Until this file existed there was no artifact anywhere in `docs/`
> answering "what is left before we can launch" — no `*launch*`, `*go_live*`, `*release*` or
> `*playstore*` file. The 63-item OI board is a *backlog*, not a launch checklist, and the two
> sets barely overlap: roughly 45 board items are engineering process and tooling debt that
> block no user.
>
> **How to use it:** this is the trigger, the way the §5 per-batch row is the trigger for
> worktree retirement. An item here is DONE only when its Evidence column names something
> checkable — a version, a dashboard state, a passing gate. "Looks fine" is not evidence.
>
> **Owner column:** `FOUNDER` = requires an account, dashboard, payment or hardware the agent
> cannot reach. `AGENT` = code or config work.

---

## 0. THE BLOCKER THAT GATES EVERYTHING ELSE — store billing

**Status: OPEN — needs a founder commercial decision before any code.**

Verified against Google's own policy page
([Play Console Help 13306652](https://support.google.com/googleplay/android-developer/answer/13306652?hl=en)),
not from memory:

- An alternative billing system in India is permitted **only alongside** Google Play's billing,
  never instead of it.
- Eligibility requires **PCI DSS certification** and a **fraud-reporting mechanism**.
- Choosing alternative billing reduces the service fee by **4%** — so Razorpay's cost advantage
  over Play Billing is far smaller than ADR-0005 assumed.

Current state: `grep -rniE "play billing|in_app_purchase|billing_client"` across `docs/ lib/
android/ pubspec.yaml` returns **zero matches**. Razorpay WebView is the only purchase path.
ADR-0005 predicted this and deliberately left it open — *"Play Store distribution may require IAP
for digital goods; that's a policy-driven future decision."*

**The economics, corrected.** ADR-0005 feared "15-30%":

| Path | Rate |
|---|---|
| Google Play — auto-renewing subscriptions | **15% from day one**, regardless of the Small Business Program |
| Apple IAP — Small Business Program (<$1M/yr) | **15%** |
| Razorpay on web | ~2% |

Android IAP therefore costs ~₹52 of each ₹349, not ₹105.

**How the industry splits**, and the dividing line is brand pull:

- **No IAP, subscribe on the web** — Netflix, Spotify, Amazon Kindle. Works only because users
  already know the brand. External-link rules are also unsettled: US link-out is currently 0%
  after the Epic ruling, Apple filed on 2026-08-14 proposing 15% standard / 5% small-business,
  and SCOTUS agreed in June 2026 to hear the case. Treat 0% as a window, not a rate.
- **Full IAP on both stores** — Duolingo, Strava, MyFitnessPal, Calm, Headspace, and the Indian
  fitness players. They pay the 15% because in-app conversion is worth more than the fee.

**Recommendation: full IAP on both stores, Razorpay retained for web.** A launching app with no
brand recognition cannot use the Netflix model — nobody visits a website to subscribe to an app
they just found. Budget for one entitlement layer serving three purchase sources; this is the
problem RevenueCat exists to solve and is worth evaluating rather than hand-rolling.

**This does NOT affect the live Vercel web app.** Play policy governs apps distributed through
Play. Razorpay on web is unaffected, and live Razorpay keys are needed for web regardless.

| # | Item | Owner | Evidence when done |
|---|---|---|---|
| 0.1 | Decide the billing architecture | FOUNDER | **DONE 2026-11-20:** ADR-0022 (Play Billing via RevenueCat on Android; web stays Razorpay; amends ADR-0005) |
| 0.2 | If IAP: implement Play Billing + server receipt verification + Real-time Developer Notifications, reconciled with the existing `subscriptions` table | AGENT | Behavioral test + a real sandbox purchase |
| 0.3 | If IAP: same for Apple | AGENT | Sandbox purchase on a real device |
| 0.4 | ~~Before `+50` goes to a PRODUCTION track: decide the server-sent upgrade and price copy (the coach prompt `captain_manual.ts`, the canned replies, the expiry push)~~ **DECIDED 2026-11-20 (founder): accepted.** The coach and the expiry push may still say a price and "Renew" in the store build; no Edge Function change. Reopen if a store reviewer or a real user objects (closure ledger `SERVER-COPY`) | FOUNDER | Recorded decision |

---

## 1. Payments — cannot take money today

| # | Item | Owner | Evidence when done |
|---|---|---|---|
| 1.1 | Razorpay KYC / business verification → LIVE keys | FOUNDER | Live keys visible in the Razorpay dashboard |
| 1.2 | Set live `RAZORPAY_KEY_ID` + `RAZORPAY_KEY_SECRET` as Supabase Edge secrets | FOUNDER | Dashboard (the CLI is authenticated to the WRONG account — CLAUDE.md §2a) |
| 1.3 | Register the LIVE webhook: `https://dedsavbjuwgarrhphgnl.supabase.co/functions/v1/razorpay-webhook`, events `payment.captured` + `payment.authorized` | FOUNDER | A test event delivered and 200-acked |
| 1.4 | **Set the dashboard webhook secret to the live `RAZORPAY_KEY_SECRET`, byte-identical** | FOUNDER | See the warning below — get this wrong and every payment silently fails |
| 1.5 | Flip `.env.prod` `RAZORPAY_KEY_ID` to the `rzp_live_` key | AGENT (needs 1.1) | Gate 24 (`check_razorpay_key_flavor.dart`) turns green — it hard-fails today, correctly |
| 1.6 | One real ₹349 transaction end-to-end | FOUNDER | A `subscriptions` row (`status='active'`, `end_date` in the future) — that row alone IS the entitlement (the `users.subscription_*` mirror is dropped, OI-202) |

> ⚠ **1.4 is the trap.** `razorpay-webhook/index.ts` used to document a *separate*
> `RAZORPAY_WEBHOOK_SECRET` — *"NOT the Razorpay key secret; separate value"* — and list it under
> "Env secrets used". **That env var is read nowhere in the repo.** The code HMACs against
> `RAZORPAY_KEY_SECRET`. Prod worked only because the configured dashboard secret happened to
> equal the key secret. Creating the LIVE webhook prompts for a secret: enter the live key secret
> verbatim. A distinct value makes every live payment fail HMAC with a **400 — silently, no
> crash, no user ever upgraded**. The docstring was corrected 2026-08-24 (this batch); the
> underlying finding has been open since 2026-06-11
> (`docs/audit/2026_06_11_audit_closures.yaml:93`).

**Not a blocker today, book before recurring billing:** `razorpay_subscription_id` has readers
(`delete-account/index.ts:228,242,246`) and **zero writers**, so `delete-account`'s Razorpay-cancel
step is a permanent no-op. Harmless under one-time orders; a live-money defect the day autopay
ships.

---

## 2. Distribution — Play

| # | Item | Owner | Evidence when done |
|---|---|---|---|
| 2.1 | Create the Play Console app + developer account + merchant profile | FOUNDER | App entry exists |
| 2.2 | **Back up `android/app/release.jks` + `android/key.properties` offsite, TWICE — BEFORE first upload** | FOUNDER | Two copies in separate locations |
| 2.3 | Build an `.aab` | AGENT | `/build-apk --bundle` (added 2026-08-24); artifact at `build/app/outputs/bundle/prodRelease/app-prod-release.aab` |
| 2.4 | Decide the app name and make manifest + listing + policy pages agree (**founder decided 2026-11-20: the brand is "AVYA"**; the Console title and the manifest label both read "AVYA Fit" and stay so until BillDesk clears, since the BillDesk form must match the Console title exactly) | FOUNDER decides, AGENT applies | `AndroidManifest.xml:18` currently says `android:label="AVYA Fit"` while the package is `com.icanbefitter.icanbefitter` and every legal link points at `icanbefitter.com` |
| 2.5 | Store listing assets: short + full description, ≥2 screenshots, 512px icon, 1024×500 feature graphic | FOUNDER | Uploaded |
| 2.6 | Justify or prune the transitive `NFC` + `READ_BASIC_PHONE_STATE` permissions | AGENT | Neither is used by app code; both arrive via a plugin (likely Razorpay). Needs an SDK compatibility check before removal — Play flags unexplained phone-state access |

> Signing itself is already correct: `android/app/release.jks` exists, is untracked, and the build
> **hard-fails** rather than debug-signing if `key.properties` is missing.

---

## 3. Legal / review

| # | Item | Owner | Evidence when done |
|---|---|---|---|
| 3.1 | **Publish real `icanbefitter.com/privacy` and `/terms`** | FOUNDER | Both URLs return real DPDP-compliant documents (privacy: published and read 2026-10-16, "Last updated: October 2026"; terms: not re-read) |
| 3.2 | Play Data Safety form | FOUNDER | Submitted |
| 3.3 | **Health Connect / health-data declaration** (separate from 3.2) | FOUNDER | Submitted |
| 3.4 | Email sign-up consent | AGENT — **CHANGED 2026-10-16 (OI-305, founder decision)** | The checkbox is gone: "By tapping CREATE ACCOUNT, you agree to our Privacy Policy and Terms" (`_ConsentNotice` in `sign_in_screen.dart`), the tap stamps time + `v2` (or, when no stamp landed before the confirm link, `ensureTermsConsentFallback` stamps `created_at` + v1/v2). History: pre-ticked (Q2) -> unchecked 2026-08-25 (diagnose `d8f2c1`) -> notice 2026-10-16. DPDP section 6 commentary and Play's health-app policy lean toward a tick; counsel / Play review may ask for it back (local change, `test/auth/terms_skip_test.dart` and `sign_up_consent_notice_test.dart` flip with it). |
| 3.5 | Google-OAuth consent posture | FOUNDER (product/UX) — **NARROWED 2026-10-16, founder confirmed 2026-10-17 (Welcome footer is enough for Google for now)** | Email sign-up is a tap under a notice now; Google / phone still have no notice on their button (see the note below the table) |
| 3.6 | **Website privacy policy: add the microphone line** (voice input, 2026-11-14) | **DONE 2026-12-30** (the live page read; the walk of A19 and S6 is still open) | `icanbefitter.com/privacy` says the app uses the microphone only while the user taps the mic to dictate, that the recognizer is the device's or the browser's own speech service (it may send the audio to that service's servers), and that the words become ordinary typed text. The in-app privacy dialog already carries a `Microphone:` line (`privacy_dialog.dart`, pinned by `test/contracts/speech_privacy_copy_test.dart`). Also walk OI-348 rows A19 (phone) and S6 (browsers) |
| 3.7 | **Website privacy policy: the Progress Review** (with 3.6) | **DONE 2026-12-30** (the live page read) | `icanbefitter.com/privacy` no longer names Google Gemini as what powers the progress review (its text is our own sentences, no AI), and the list of what Supabase holds names "your written Progress Reviews". The in-app privacy dialog says it already (`privacy_dialog.dart`) |
| 3.8 | **Website privacy policy: missed workouts, sick days, injuries, typed answers** (first month; agreed 2026-12-28: before people get the new version, so before the merge of `develop` into `main`, which updates the web app) | **DONE 2026-12-30** (the live page read; the Play Console answers are still open (FOUNDER, at the upload)) | `icanbefitter.com/privacy` says, among the rows tagged Health data: "If you tell the app why you missed a workout, we store your answer: the reason, sick days, injuries or sore places, and any words you type. We use it to adjust your plan and to improve the app." The in-app privacy dialog says it already (`privacy_dialog.dart`). Play Console Data safety: Health and fitness > Health info, and App activity > Other user-generated content (the typed answers), both collected, linked to the account, not shared |

> ⚠ **3.1 is load-bearing.** Six in-app links already point at those two
> URLs (`privacy_dialog.dart:45,62`; `sign_in_screen.dart:1459,1463`;
> `welcome_screen.dart:334,338`), and **this repo does not serve them** — `vercel.json` deploys
> the Flutter app to `app.icanbefitter.com`, a *different host*, behind a catch-all rewrite. Play
> also requires the privacy URL in the Console listing. The privacy page was fetched and read on
> 2026-10-16 ("Last updated: October 2026"); the terms page was not re-read, and the repo cannot
> prove either stays published: open them in a browser.
>
> The in-app privacy dialog also lists only 4 permission categories (Camera, Microphone, Health
> Connect, Storage) while the merged manifest ships 34. Whatever is published at 3.1 must cover what is actually requested.

> **3.5 — Narrowed 2026-10-16 (OI-305); the founder decision covered the EMAIL path only.** Email: the tap on CREATE
> ACCOUNT under the notice. Google / phone: unchanged by this batch (plan section 6): no notice on the Google button
> (`sign_in_screen.dart`), only the Welcome footer "By continuing, you agree to our Privacy Policy and Terms" on a
> different screen, and `ensureTermsConsentFallback` stamps `created_at` automatically with no gesture (a brand-new
> Google sign-up still mid-onboarding is stamped on a later returning-user pass: the registry's residual gap). The
> explicit-tick-versus-no-gesture inconsistency is gone for email; whether the Welcome footer is enough for Google /
> phone is the founder's and counsel's call, as is the weaker DPDP reading of any tap. Existing accounts are not
> re-asked (OI-346).
>
> **Founder decision 2026-10-17:** the Welcome footer is enough for Google for now (phone is switched off in code, `_kEnablePhoneEnlist = false`); existing accounts are all testing accounts, so OI-346 waits for the store launch.

**Permissions the Data Safety form must cover** (from the merged prod-release manifest): health &
fitness (`READ_STEPS`, `READ_WEIGHT`, `ACTIVITY_RECOGNITION`), camera + photos (`CAMERA`,
`READ_MEDIA_IMAGES`, `READ_EXTERNAL_STORAGE`≤32), microphone (`RECORD_AUDIO`), notifications
(`POST_NOTIFICATIONS`), plus the plugin-merged `NFC` and `READ_BASIC_PHONE_STATE`, and (from the `+50` build, which carries the dormant `purchases_flutter`) `com.android.vending.BILLING`; read the merged manifest of the real AAB before filling the form.

---

## 4. iOS — not "nearly there", it is zero

**There is no `ios/` directory in the repo at all.** The Flutter iOS platform has never been
generated. HealthKit appears only in Dart comments, via the cross-platform `health: ^13.3.1`
plugin.

| # | Item | Owner |
|---|---|---|
| 4.1 | A Mac with Xcode, or macOS CI (Codemagic / Bitrise) — **hardware blocker; the dev machine is Windows 11** | FOUNDER |
| 4.2 | Apple Developer Program ($99/yr) | FOUNDER |
| 4.3 | `flutter create --platforms=ios .` + HealthKit entitlements + privacy usage strings | AGENT |
| 4.4 | Apple IAP (see §0) | AGENT |
| 4.5 | Re-validate 728 unit tests + 32 integration flows on iOS | AGENT |

**Recommendation: sequence it — Android first, iOS as its own project after.** Landing both at
once roughly doubles the surface while §0–§3 are still open.

---

## 5. Build health at launch

| # | Item | Owner | Evidence |
|---|---|---|---|
| 5.1 | `main` CI-green on the exact SHA being shipped | AGENT | `gh run list --branch main` — all 7 jobs `success` |
| 5.2 | Working tree clean (Gate 1 hard-fails otherwise) | AGENT | `git status --porcelain` empty |
| 5.3 | `pubspec.yaml` versionCode bumped vs last shipped | AGENT | `backups/apk_sizes.json` last entry vs `pubspec.yaml` — versionCode has NO other source (`build.gradle.kts:41` = `flutter.versionCode`) |
| 5.4 | Record the shipped artifact's size + commit it | AGENT | `+38`'s ledger entry sat UNCOMMITTED in the working tree; do not repeat that |
| 5.5 | **DONE 2026-12-24 (Pro, compute Micro; OI-444).** Supabase plan: Free to Pro before launch (design spec D10). The Free allowance of 1 GB storage and 5 GB uncached egress a month is shared by every bucket, and `exercise-media` alone is about 376.5 MB in the bucket once the 9 seed-32 objects are uploaded (869 animations by the upload records, canaries aside: the table's 868 and the unused 0284 object; 371.2 MB and 860 before them, once the 95 seed-31 objects were uploaded; 314.45 MB and 765 before them, once the four seed-30 objects were uploaded (765 animations by the upload records, canaries aside: the table's 764 and the unused 0284 object; 312.96 MB and 761 before them; 311.87 MB and 758 since Batch C2c of 2026-11-06; the table maps 764 (313.99 MB) since seed 30 of 2026-11-28, 760 (312.51 MB) at seed 29 of 2026-11-26, 757 since Library Batch S1b-3, which left the 0284 object in place; 310.03 MB at the OI-443 release, 253.55 MB at M1) | FOUNDER | Dashboard → Organization → Billing shows Pro; OI-444 |
| 5.6 | Spend Cap: OFF, with a usage alert on egress and storage. With the cap ON, going over the quota restricts the project (pausing, read-only or HTTP 402 on API requests) for every user; with it OFF the overage is billed, about $0.09 per GB uncached | FOUNDER | Dashboard → Billing → Spend Cap off; an alert rule exists; OI-444 |
| 5.7 | Auth CAPTCHA at sign-up. It is app work, not only a dashboard switch: once on, the Auth server rejects a sign-up without a token, so the sign-up and sign-in screens must obtain and send it | AGENT + FOUNDER | OI-445; a test that covers the absent-token path |
| 5.8 | Egress arithmetic for the exercise animations: one full-library download is 376.07 MB of uncached egress (868 animations since seed 32; 370.76 MB and 859 at seed 31; 313.99 MB and 764 at seed 30; 312.51 MB and 760 at seed 29; 311.41 MB and 757 since Library Batch S1b-3; 311.87 MB and 758 before it; 253.55 MB at M1), so Free covers about 16 a month and Pro's 250 GB about 800; Batch M2's Wi-Fi prefetch budget is the control | AGENT | OI-440; `docs/operations/EXERCISE_MEDIA.md` section 3 |
| 5.9 | On the first AAB built after PR #318, confirm the Play "Required hardware feature declarations" warning for `android.hardware.screen.portrait` is GONE. Merged-manifest check: `bundletool dump manifest --bundle <aab>` must show `android.hardware.screen.portrait` with `android:required="false"` (`/build-apk` has no merged-manifest step, so this is a hand check). If a library still forces it to required, name it and add `xmlns:tools` to the manifest root plus a `tools:node="replace"` override; reopen the change until the warning is gone | FOUNDER + AGENT | Console upload page, then `docs/plans/2026-11-22-manifest-portrait-optional.md` C2 |
| 5.10 | Load test on a copy of the server: 500, 2,000 and 10,000 simulated users; decide the server size to launch with and whether the single trip (PR 626) goes live | AGENT, FOUNDER decides size and cost | OI-743: the numbers and both decisions written there |

---

## 6. Pre-launch manual QA

Walk `docs/qa_checklist_template.md` (12 flows) on the real artifact. One flow is non-negotiable
for this launch because it covers a fix made in the `launch-blockers-1a` batch:

- **Flow 9** (tap GO PRO) — confirm the paywall headline names a real feature and never reads
  "PRO is a PRO feature" (diagnose `c2b8e5`).

⚠ **STILL OPEN — the bodyweight-plan defect is NOT fixed.** A user who selects the **Bodyweight**
equipment tier is still prescribed `Chin Up` (needs a pull-up bar) and `Standing Calf Raise` (needs
a barbell). A first attempt keyed the guard on `equipment_tier`, but `docs/sot_registry.yaml`
declares that field deliberately over-tagged (*"over-tags tolerated"*) — four bundled rows are
tiered `bodyweight` while `equipment_needed` names real kit. The durable fix keys on
`equipment_needed` via `EquipmentVocab.fromProfile`. Tracked separately; do NOT tick a
bodyweight-plan QA row until it lands.

Also verify on-device, since neither is provable from CI:

- Google sign-in completes and navigates (diagnose `d3a7c9`) — this was broken for **every** user
  on every build since Google OAuth went live, and the fix is in the repo but was in no shipped
  APK as of `+38`.
- Email sign-in releases within 40s under a degraded backend (diagnose `a9c4e2`).

---

## What is deliberately NOT on this list

Stated so it is a decision rather than an oversight: the ~45 OI-board items covering gate scripts,
worktree hygiene, CI timings, test-runtime budgets and doc-citation drift. They are real work and
they block no user. Burning them down before launch would cost weeks and move nothing a customer
can see. They stay on `docs/audit/open_issues.md`, which remains the source of truth for "what's
owed" — this file is only ever about "what stops us shipping".
