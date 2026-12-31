---
paths:
  - "models/referrer_summary.dart"
  - "providers/referral_eligibility_provider.dart"
  - "providers/referral_summary_provider.dart"
  - "repositories/referral_repository.dart"
  - "screens/apply_referral_sheet.dart"
  - "screens/invite_friends_sheet.dart"
  - "screens/profile/screen.dart"
  - "screens/profile/subscription_section.dart"
  - "services/est_seal_date.dart"
  - "services/referral_credit_notice_rules.dart"
  - "widgets/referrer_counters_block.dart"
---

# Referral and the PRO seal date

## What lives here

- `invite_friends_sheet.dart` + `apply_referral_sheet.dart` — 7-day PRO referral promo (APK Test #2). The user's own code comes from the server (`issue_referral_code`, migration 186, OI-348 B2, SoT `referral_code_issue`): no client code writes `referral_codes`, and since migration 189 (PR C) no client role can (no INSERT policy; `authenticated` holds SELECT only, `anon` nothing); a load or REGENERATE with no code shows `ReferralCopy.codeIssueFailed` + Retry. Since migration 159 (2026-10-12) the FRIEND gets the 7 days at redemption and the REFERRER is rewarded by an hourly server job when that friend pays (7 days monthly, 30 yearly, no cap); unit C (OI-336, `docs/plans/referral-unit-c-client.md`) ships the sheet's copy (`ReferralCopy.inviteDescription`), the referrer counters (`ReferralRepository.referrerSummary` -> `referrerSummaryProvider` -> `ReferrerCountersBlock`, hidden when unknown or when no friend joined) and the Home credit notice (`ReferralCreditNoticeNotifier`, Hive scalar `referral_credit_seen_days`, first run silent; `creditNoticeFor` is the pure decision). `_applyCode` goes through `ReferralRepository.redeem` (a paid friend sees the server's reason; `alreadyRedeemed` says so; success verifies with `force: true`). `referrer_rewarded` true with `referrer_reward_days` NULL is a row credited under migration 158: tolerate it. **Migration 160: `referral_redemptions` payment-status columns are NOT client-readable (column-level SELECT on six columns; `select *` fails 42501): the counts line reads `public.referrer_summary()` only, and no client file may name `converted_at`, `referrer_reward_days`, `referrer_credited_at`, `referrer_rewarded` or `referee_rewarded` (pinned by `test/contracts/referral_pay_on_conversion_migration_test.dart`).**

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `referral_invite_message` (OI-686, plan `docs/plans/referral-invite-message-paste.md`) | `referralInviteMessage` at the end of `invite_friends_sheet.dart` (called by `_share`): the code alone on its own line as `*CODE*` (WhatsApp bold), a line saying the whole message can be pasted, the Play link. The text stays in the sheet file: `server_constants_parity_test` pins its two "7 days" hits and mutates `within 7 days → 7 days of PRO` there. | The four code fields (this sheet's GOT A CODE, `apply_referral_sheet`, the Welcome field, the sign-up field) carry `ReferralCodeInputFormatter` (`lib/core/utils/referral_code_input.dart`) FIRST in `inputFormatters`: only text just INSERTED is reduced to its code (three readings of the edit: the old selection's, prefix-first, suffix-first); typing and deleting pass through unchanged and no code is ever read out of text the field already held; a paste that holds a code REPLACES the whole field text with that code. A NEW code field takes the formatter first; a message change keeps the code free of a letter or digit on both sides. Tests `test/core/referral_code_input_test.dart`, `test/contracts/referral_invite_message_test.dart`, the OI-686 group of `referral_unit_c_surfaces_test.dart`. **Web only (diagnose `7e3b9d`):** WhatsApp on an iPhone keeps only the link of a text that arrives through the browser share sheet, so on `kIsWeb` the sheet also shows "Share on WhatsApp" (`_shareOnWhatsApp`, no `await` before the launch), which opens `referralWhatsAppUri` (`https://api.whatsapp.com/send?text=` plus the whole message, percent-encoded; never the short `wa.me`, whose redirect corrupts emoji). **The Play link in the message has NO scheme** (`referralPlayLink`, diagnose `a91d4c`, measured on an iPhone): with `https://` in front WhatsApp keeps the link alone and the code is lost; never add the scheme or `www.` back. The universal link is OI-682 (parked until the iOS launch). |
| `referral_redemption` | `apply_referral_sheet` / `invite_friends_sheet` → `ReferralRepository.redeem` → server-side `redeem-referral` edge function (the writer name `validate-referral` in older text is wrong) | `subscription_service.isPro()` (7-day PRO grant). ⚠ **Bug 4018b3 (2026-09-28):** the SEPARATE `referralEligibilityProvider` (the "N DAYS LEFT" CTA countdown, `referral_eligibility_provider.dart`) had a working write-time invalidation (on redemption) but no day-rollover invalidation — fixed; `presence_only: true` regression coverage (no Hive-mutable proxy to simulate staleness with — it derives from `SupabaseService.instance.currentUser.createdAt`). |
| EST seal date (OI-341 B2b) | nothing stored: `services/est_seal_date.dart` `estSealDate` back-computes `min(expiresAt - planDays, now)` | `screens/profile/screen.dart` `_estSealDate` -> the PRO card corner, as `SEP 26`. A stacked purchase shows today until the trial ends. Test `test/features/profile/est_seal_date_test.dart`. |

## Tests pinning the rules here

- `test/contracts/referral_unit_c_{pure,surfaces,lifecycle_and_pins}_test.dart` + `referral_credit_notice_behavioral_test.dart` (unit C: the model/decision tables and the repository seams; the counters block, invite/apply sheets, Home slot and the four friend-disclosure surfaces; the per-user key's sign-out lifecycle and presence pins; the notice notifier's single-flight, throttle, account swaps and write guards)
