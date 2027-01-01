---
paths:
  - "providers/home_provider.dart"
  - "screens/home_screen.dart"
  - "widgets/captains_log_news_slot.dart"
  - "providers/free_ai_ending_provider.dart"
  - "widgets/free_ai_ending_slot.dart"
  - "widgets/goal_reached_slot.dart"
  - "widgets/home_notice_card.dart"
  - "widgets/missed_question_card.dart"
  - "widgets/home_question_box.dart"
  - "widgets/welcome_back_card.dart"
  - "providers/welcome_back_provider.dart"
  - "services/welcome_back.dart"
  - "providers/missed_question_provider.dart"
  - "providers/sick_days_provider.dart"
  - "widgets/sick_days_card.dart"
  - "widgets/days_away_card.dart"
  - "services/missed_question.dart"
  - "services/move_missed_workout.dart"
  - "services/first_week.dart"
  - "providers/first_week_provider.dart"
  - "widgets/first_week_card.dart"
  - "widgets/first_week_sheets.dart"
  - "widgets/weekly_aim_card.dart"
  - "widgets/profile_nudge_card.dart"
  - "widgets/session_length_question.dart"
  - "widgets/progress_review_news_slot.dart"
  - "widgets/rating_ask_gate.dart"
  - "widgets/referral_credit_slot.dart"
  - "widgets/restore_issue_banner.dart"
---

# Notices: news, suggestions, referral, expiry

## What lives here

- `widgets/welcome_back_card.dart` (plan `docs/plans/2026-12-30-welcome-back.md`): "Good to see you" from two missed workouts in a row on (`SwapService.missedRun`, up to the last trained day), once per break (`WelcomeBackStore.doneOn`), in the place of the missed question and the streak warning. Today's workout is the button; the first missed one of this week can be done instead (`DaySwapOrigin.welcomeBack`); "What got in the way?" opens the question about the last missed one, kept as `ask` for that day. Hidden while a draft, sick days, no-gym days or an untrained first week speak. Tests `test/home/welcome_back_card_test.dart`, `welcome_back_rule_test.dart`.
- `widgets/first_week_card.dart` (first month 4, plan `docs/plans/2026-12-29-first-month-4-first-week.md`): "Your first week" under the day's workout for an account whose sign-up ended on a build with it, seven days or until the day after its last step; ticks come from what is there, not from taps. It also asks the questions of the first visit, one sheet at a time (`services/first_week.dart`): "Want to start today?" on a rest day of the sign-up (`DaySwapOrigin.firstDay`, no free move spent), then the workout time, and only after a time is picked the phone's permission to notify. What it says after that is `workoutReminderReaching`, never a guess. Tests `test/home/first_week_card_test.dart`, `first_week_rule_test.dart`.
- `widgets/weekly_aim_card.dart` (first month 5): "This week's aim", under the first-week card, from the Monday after a free user took one in the Sunday recap. What it counts is `homeAimProvider` (`lib/features/profile/.claude/rules/reports.md`). Test `test/profile/week_recap_test.dart`.
- `widgets/sick_days_card.dart`, the weekly "Is your {part} still sore?" (first month 3d, rules in the Profile topic `edit-profile.md`, `sore_parts`): under the no-gym card, never on sick days. Test `test/home/sore_part_card_test.dart`.
- `widgets/sick_days_card.dart`, days without a gym (first month 3c): "No gym", until when, I HAVE A GYM AGAIN; on the last day "Still no gym?" with three more, not after a single day. While sick days show, only that question shows, below them; the streak warning stays. Both draw `widgets/days_away_card.dart`. Test `test/home/no_gym_card_test.dart`.
- `widgets/sick_days_card.dart` (first month 3b): "Sick days", until when, I'M BETTER; on the last day "Still unwell?" with three more. The streak warning is hidden while it shows. The only way in is the missed-workout card ("Sick or hurt"), which says before the tap whether the streak is protected (`SickDaysCopy.offer`). A sick day is a grey-blue S on the strip and in Train's week, never red. Rules: `lib/core/services/.claude/rules/schedule.md` `user_sick_days`. Test `test/home/sick_days_card_test.dart`.
- `widgets/missed_question_card.dart` (first month 3a, plan `docs/plans/2026-12-29-first-month-3a-missed-card.md`): "What got in the way?" after a missed workout, in the place of the streak warning, which `_buildStreakWarning` hides while `missedQuestionProvider` is not null. WHEN is the pure `services/missed_question.dart` (the day after; the same evening from 8 PM IST for whoever trains before noon; never about a Sunday; one missed day a week, the first one shown). The steps come from `MissedQuestionStore`, so a closed app resumes. It moves the missed workout alone, onto a rest day, through `daySwapControllerProvider` with `DaySwapOrigin.missedCard` (no free move asked or spent): `services/move_missed_workout.dart`, which the coach's "Aye, today" calls too. It promises a reminder only through `workoutReminderReaching`. Tests `test/home/missed_question_card_test.dart`, `test/home/missed_question_rule_test.dart`.
- `widgets/captains_log_news_slot.dart` (AS2c, plan `docs/plans/athlete-state-as2c-home-news.md`) — "new in your Captain's Log": names the entries that became known today, never a value, or once introduces a log that is still empty (AS4a-2). One line in `home_screen.dart`, without a condition: directly after `GoalReachedSlot` and `ProgressReviewNewsSlot` (Home's list is lazy: a slot far below would never look). It owns its triggers: first frame, app resume, the restore tick. The body marks it read, then goes to `/profile/captains-log`; the X only marks. Not a modal, no push, free. Tests `test/home/captains_log_news_slot_test.dart`.
- `widgets/progress_review_news_slot.dart` (AS6e-3b, plan `docs/plans/athlete-state-as6e3b-review-news.md`; on since `docs/plans/flip-progress-review.md`) — says once that a Progress Review can be written. One line in `home_screen.dart`, between `GoalReachedSlot` and `CaptainsLogNewsSlot`; the triggers and the box are the log card's (`widgets/home_notice_card.dart`, one box for both). It says nothing of what is in the review and no word about a tier. Tests `test/contracts/progress_review_news_behavioral_test.dart`.
- Suggestion card `ProposalCards` (AS3a, for everyone since `docs/plans/flip-suggestions.md`): `const ProposalCards(limit: 1, oneADay: true, ...)`, nothing while no suggestion is open or once one was answered today (`answeredOn`; the Captain's Log still lists the others), sits after `_buildQuickActions(context)` and before `ProfileNudgeCard`, so the week, TODAY and the quick actions keep their place; the widget lives in `lib/features/profile/widgets/proposal_cards.dart` (`lib/features/profile/.claude/rules/suggestions.md`). Pinned by `test/contracts/proposal_cards_mounts_test.dart`.
- `widgets/free_ai_ending_slot.dart` (plan `docs/plans/2026-12-30-free-ai-screens.md`): "Free AI ends on Sunday", from Wednesday of week 4, with the number of meals logged with AI (`aiMealsInFreeWeeks`: left out under 3, and when a row of those weeks lost its source in a restore). Never beside `WeekOfferCard`; the X closes it for this end date (`free_ai_card_closed_for`)
- `widgets/rating_ask_gate.dart` (plan `docs/plans/2026-12-30-ai-stops-after-week-four.md`, unit A): the store's own rating box, two seconds after Home is in front following a finished workout. The rule is `ratingAskDue` (`lib/core/services/rating_ask.dart`): after the third workout day, and on Monday or Tuesday of phase 1's fourth week. A due promotion takes the moment; no question or button ever comes before the box. Test `test/contracts/rating_ask_behavioral_test.dart`.
- `widgets/referral_credit_slot.dart` (unit C, OI-336) — the in-app referral credit notice card: the slot asks `referralCreditNoticeProvider` for ONE check on mount and renders nothing unless a credit is waiting; the other triggers are `home_screen` resume (throttled to 6 hours inside the notifier) and `invalidateOnBackgroundRestore`. Tapping the card body dismisses AND opens the Invite Friends sheet; the X only dismisses. Not a modal, no push.

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| PRO-expiry banner never shows after expiry | The Home expiry banner's `lapsed` state relies on `SubscriptionService.proLapsedAt` because `_downgradeLocally` **deletes** `expiresAt` on expiry. `isPro()` must keep stamping `pro_lapsed_at` on the genuine-expiry downgrade (NOT cross-account); `writeSubscriptionState` clears it on renewal. Banner = pure `SubscriptionService.expiryBannerSeverity` (amber `<7d` / red lapsed) via `subscriptionExpiryBannerProvider` → `_buildExpiryBanner`; once-per-day dismiss (`expiry_banner_dismissed_date`, IST; re-shown via the day-rollover invalidation set) + kill-switch `configBox['disable_expiry_banner']`. **Cross-account:** both keys are registered in `UserConfigMigrator.userScopedKeys` AND the stamp is session-gated (`HiveUserSession.currentOwnerFullId != null`) — without both they leak the banner to another account on the same device (review P0). Diagnose 2026-06-06. | `subscription_expiry_banner_behavioral_test.dart` |

## Tests pinning the rules here

- `test/contracts/subscription_expiry_banner_test.dart`
- `ProfileNudgeCard` asks for the workout length in the card itself (`session_length_question.dart`, web check O14): one tap stores it; another length than the plan's asks once whether to rebuild (`changePlanProfile`). Other missing fields open the profile form with `push`, which returns here (`_leave` of the form pops).
