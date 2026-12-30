# Plan v3, piece 1: one free photo estimate

Branch `body-fat-updates`. Founder decisions and go, 2026-12-29.

## The whole feature, and the split

Founder rules: free users get ONE AI photo analysis ever (offered at the end of
week 4, usable earlier); after that, on hold weeks, tape measurements (typing a
known figure stays); PRO every 30 days; every ask skippable; source and date
shown; never derived from weight.

Two reviews did not converge on the whole (CLAUDE.md 4.12.1: split). Order:
**1 (this plan)** the free photo estimate; **2** tape measurements plus source
and date; **3** the Home reminder. Pieces 2 and 3 get their own plan.

## Server

1. Migration, additive: `public.body_fat_scans(user_id uuid primary key
   references public.users(id) on delete cascade, free_used_at timestamptz,
   last_scan_at timestamptz, last_result jsonb, reserved_token uuid,
   reserved_at timestamptz, attempt_day date, attempts int not null default 0, free_attempts int not null
   default 0)`.
   RLS: owner SELECT; `service_role` writes; grants checked as in migration 221.
2. Two SQL functions, EXECUTE for `service_role` only:
   - `body_fat_scan_reserve(p_uid, p_pro, p_legacy_last) returns table(outcome
     text, token uuid, result jsonb, counted_at timestamptz)` (`counted_at`: the
     scan the 30 days count from, for `next_allowed_at`). Insert-if-absent, lock the row, then in
     this order: live reservation (younger than 5 min) → `in_progress`; not PRO
     and `free_used_at` set → `free_used` + `last_result`; PRO and
     `greatest(last_scan_at, p_legacy_last)` younger than 30 days →
     `rate_limited` + `last_result`; 5 attempts already this IST day →
     `too_many` (also for a non-PRO after
     15 tries in all, so failed photos cannot be sent without end); else count the attempt, set a new token → `ok`.
     `p_legacy_last` matters only for PRO.
   - `body_fat_scan_finish(p_uid, p_token, p_pro, p_result) returns boolean`.
     Matches the token. `p_result` null releases. Else stores `last_result`,
     `last_scan_at`, and `free_used_at` when not `p_pro`. BOTH clear
     `reserved_token` and `reserved_at`. False = 0 rows.
   A lapsed PRO who never used a free one gets one (the rule is per free user).
3. Function `assess-body-composition`: PRO check as today. Non-PRO without
   `use_free: true` answers 403 `pro_required` as today (old apps keep their
   paywall; a phone that wrongly thinks it is PRO cannot spend it). Non-PRO
   under 18 or without a usable date of birth: 403 `not_available`
   (`_shared/age_years.ts`). `image_base64` over 3,000,000 characters is refused
   before reserving. Every failure after reserving releases. `finish` returning
   false or erroring after a good AI answer is answered 502, never a free
   success. `index.ts` keeps `geminiChat`, the `!rawText` branch and the
   `coaching_notes.last_bf_assessed_at` read and upsert (rollback path).
4. The 30-day CHECK moves into SQL (`index.ts` keeps only the
   `next_allowed_at` arithmetic); the `coaching_notes` stamp is written only
   after `finish` returns true; `server_constants_parity_test.dart` `kBodyComp` pins
   and `coach-one-rule.md:196-197` move with it. The age limit of 18 is a number only
   the server states: its own `own:` row.

## App

1. `_assessBodyFat`: `gateAndVerify('ai_body_composition')`; `onPro` runs the
   scan as today; `onFree` shows one confirm ("Your one free photo estimate. The
   photo goes to our AI and is not saved.") and runs the same scan with
   `use_free: true`. Same save path, same box update, same snackbar.
2. New codes `free_used`, `in_progress`, `too_many`, `not_available`, each with
   its own message. `free_used` for a free user: "You've used your free photo
   estimate. Type your body fat, or go PRO for one every 30 days." with the
   paywall.
3. A lost answer: `free_used` and `rate_limited` carry `last_result`. The app
   applies it only if it is younger than 24 hours and newer than the stored
   `body_fat_assessed_at`; otherwise it shows the message above.
4. Copy that says PRO only is corrected: the field's caption, the paywall
   sheet line, `_shared/captain_manual.ts` (so an `ai-proxy` deploy too),
   `coach-one-rule.md`.

Accepted until piece 2 gives typed values a date: a figure typed after a lost
answer can be replaced by a retry within 24 hours.

## Order of going live

Migration, then `assess-body-composition`, then the merge (web), then
`ai-proxy`. An old app is unaffected at every step.

## Tests

SQL rehearsal in local docker: every outcome, stale token, new IST day, finish
false. Deno: the function's branches with a fake database. Dart: routing (PRO,
free, confirm declined), each code's message, the lost-answer rule as a pure
function. `applied_migrations.json`, `live_schema_columns.json`, SoT entry.

## Change after review (founder, 2026-12-30)

PRO is **up to 3 estimates a day** (IST), no longer one per 30 days; the app
asks a PRO user once a month (step C's reminder). This also lets a new PRO user
scan at once after spending the free one. Free stays one ever; the tries cap
stays 5 a day and 15 for a free account. Migration 238 replaces the two
functions (same signatures) and adds `pro_day`, `pro_results`;
`p_legacy_last` and the 30-day stamp are no longer read.
A rollback takes the previous function AND the two SQL functions of 237
together.
