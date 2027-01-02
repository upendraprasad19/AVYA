---
scope: profile
parent: ../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-26
status: active
---

# Profile — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/features/profile/`.
> Root CLAUDE.md (../../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`lib/features/profile/` owns the 👤 Profile tab and the suite of settings
screens hanging off it. Two of its screens (the others stand in the topics below):

- `screens/profile/screen.dart` — top-of-tab rank pill + bio stats + goal card + targets + ladder + edit / photos (one row, opens the hub) / reports / settings / AVYA / share & grow (referrals, submissions, rate) / subscription / logout.
- `settings_screen.dart` — notifications toggle, health-sync toggle, theme (locked dark), DPDP delete account, sign out, build info.

Service layer: `lib/features/profile/services/profile_write_service.dart` and
`notification_inbox_service.dart`. Models in `models/`, providers in `providers/`.

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/goal-targets.md` | `goal_reached_seen` (weight photo timeline, slice 3b;, founder D14); `goal_target_weight_agreement` (OI-191, diagnose `b5d2e8`); `weigh_in_target_refresh` (goal-change-targets B2, 2026-11-18); `burn_correction` (AS4a-3); `edit_profile_target_impact` (goal-change-targets B3); "Edit Profile silently recomputes calories from a fabricated body-fat"; `services/goal_change_stamp.dart`; `services/goal_forecast.dart` |
| `.claude/rules/edit-profile.md` | `sore_parts`; `equipment_access` / `equipment_exclusions` / `equipment_owned`; `session_duration_minutes` (B2, ON since 2026-11-02); `coach_extraction_locked_fields` (a2b-2, 2026-09-27); `unit_preference_sync` (OI-348 B9, `e9a6c1`); "Edit Profile Save fails with "Using ref when a widget is about to or has been unmounted""; `edit_profile_screen.dart`; Number fields; Body fat and its source; "A picked list told by its length in the Reschedule question, or an order alone read as a change" |
| `.claude/rules/measurements.md` | `measurement_card_rows` (L2b Landing C); `measurement_prompt_state` / body-measurements sheet (L2b Landing B, OI-297); `progress_comparison_screen.dart`; `widgets/body_measurements_sheet.dart`; Tape estimate; Body fat card |
| `.claude/rules/captains-log.md` | `captains_log_screen.dart`; `providers/captains_log_news_provider.dart` |
| `.claude/rules/suggestions.md` | `services/proposal_catalogue.dart`; `services/proposal_decision_store.dart`; `providers/own_logs_back.dart` |
| `.claude/rules/progress-review.md` | `services/review_safety.dart`; `providers/progress_review_inputs_provider.dart`; `screens/progress_review_screen.dart`; `services/free_review_window.dart`; `providers/progress_review_news_provider.dart`; `services/progress_review_sections.dart` |
| `.claude/rules/progress-photos.md` | Progress photos (free 1 per IST week, PRO unlimited); ""This week's free photo is in" (PhotoQuotaException)"; Progress-photo upload fails with a Storage "row-level security" error, `progress_photo_pro_required`, or `P0001 progress_photo_pro_required`; `progress_photos_screen.dart`; `user_photos_screen.dart`; `services/photo_crop.dart` |
| `.claude/rules/photo-timeline.md` | `progress_photo_index` (weight photo timeline, slice 1); `services/progress_photo_index.dart` |
| `.claude/rules/reports.md` | `weight_logs`; "Weekly Report sparkline dips to 0 between weigh-ins"; "Reports and Home weight graphs differ (points, range, dots, labels)"; `reports_screen.dart`; `week_recap_screen.dart`; `user_weekly_aims` |
| `.claude/rules/health-notifications.md` | `notification_preferences`; `widgets/health_sync_sheet.dart`; The sync after a new install; `notifications_screen.dart`; A reminder is promised only through `workoutReminderReaching`; A tap on a push opens the screen it names; It lands on the thing |
| `.claude/rules/referral.md` | `referral_invite_message` (OI-686); `referral_redemption`; EST seal date (OI-341 B2b); `invite_friends_sheet.dart` |
| `.claude/rules/rank.md` | `rank_promotion_log`; `rank_ladder_screen.dart`; `promotion_celebration_screen.dart` |
| `.claude/rules/account-submissions.md` | `submissions`; "Delete account leaves orphan rows"; "Community review vote refused by the server (`submissions_screen.dart` `_vote`)"; `delete_account_screen.dart`; `services/account_deletion.dart`; `widgets/leaving_section.dart`; `submissions_screen.dart` |

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| user_profile fields (goal, weight, height, body fat, etc.) | `profile_write_service.dart` updates `userBox['profile']` map then fires `unawaited(SyncService.instance.syncProfileNow(userId))` | `userProfileProvider` reads `userBox['profile']`. Every screen reads via the provider, never raw Hive. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Edit Profile saves but home doesn't refresh | `invalidateProfileDerivedSurfaces` after the save refreshes every surface that reads the profile: `userProfileProvider`, `nutritionSummaryProvider`, `macroTargetsProvider` and the rest of `profileDerivedSurfaceProviders`. `dietPlanProvider` is not in it: it watches the targets itself. Missing any one = stale UI. | `user_full_name` SoT |
| Profile screen `usageWeeks` counter reads dead Hive key | Fixed 2026-05-20 (commit `00c36cc`). `usageWeeks` now reads `users.created_at` from Supabase, NOT the dead `configBox['signup_at']` key. Don't reintroduce a Hive-side counter — Supabase signup date is canonical. | `feedback_writer_reader_field_drift_recurring.md` |
| `usageWeeksProvider`'s only invalidation was a user retry-tap/background-restore, never the week boundary itself | Bug ff3131 (2026-09-28) — fixed via `DayRolloverObserver._doRolloverWithRef`. Same `presence_only: true` shape as bug 4018b3 (referralEligibilityProvider) — derives from `SupabaseService.instance.currentUser.createdAt`, no Hive-mutable proxy to test staleness with. | `docs/diagnoses/2026-09-28-usage-weeks-provider-invalidation-ff3131.md` |

## Tests pinning the rules here

- `test/contracts/full_name_backfill_test.dart`
- `test/contracts/usage_weeks_uses_supabase_signup_test.dart` (commit `00c36cc`)

## See also

- `lib/features/auth/CLAUDE.md` — sign-out + cross-account guard; signing out itself: `lib/core/services/.claude/rules/sign-out.md`.
- `lib/features/onboarding/CLAUDE.md` — initial profile capture.
- `docs/architecture/subscription.md` — PRO gate pattern.
- `docs/architecture/payment.md` — Razorpay + delete-account DPDP flow.
