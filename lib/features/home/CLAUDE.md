---
scope: home
parent: ../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-24
status: active
---

# Home Dashboard — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/features/home/`.
> Root CLAUDE.md (../../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`lib/features/home/` owns the 🏠 Home tab — the user's daily dashboard. It is
**read-only with respect to data** (every card reads from a Riverpod provider
that wraps a ReadService) but it is the *primary entry point* into other
features (Start Workout → Train, Log Meal → Nutrition, Edit Goal → Profile).

Pieces:

- `screens/home_screen.dart` — orchestrates the priority-ordered card stack.
- `widgets/` — `weekly_calendar`, `today_workout_card`, `nutrition_ring`, `pr_snapshot`, `recent_food_logs`, `day_detail_sheet`; from elsewhere `streak_warning_banner` (`lib/shared/widgets/`) and `plan_expired_card` (`lib/features/train/widgets/`). (Weight trend uses the shared `lib/shared/widgets/weight_trend_chart.dart` — the old `weight_sparkline` was removed 2026-06-02, diagnose e1c6a9. `widgets/swap_sheet.dart` was removed in the day-swapper batch — the calendar day long-press now opens the shared `lib/features/train/widgets/swap_picker_sheet.dart` via `DaySwapController`, same engine as Train's drag/⇅ and the coach.)
- `providers/home_provider.dart` — `todayWorkoutProvider`, `nutritionSummaryProvider`, `streakWarningEligibilityProvider`.

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/weight.md` | `measurement_surface_hosts` (L2b Landing B); `weight_logs`; `widgets/measurement_due_slot.dart`; `widgets/body_fat_prompt_slot.dart`; `widgets/weight_photo_check_in_row.dart`; Weight field and SAVE; `widgets/goal_reached_slot.dart` |
| `.claude/rules/workout.md` | `workout_receipt_rendering`; `scheduled_workouts_mutations` (Home insight); `next_session` (OI-769, 8e2f51); `session_set_budget` Today-card minutes (B2, ON for every generation since 2026-11-02); `workout_completion_status` (completed row title, OI-284 / d4a7e1); `strip_training_day` (OI-538 Landing 3a, 5b8e3d); `phase_build_running_signal` (OI-646, a7c3d1); Plan expiry (free day 29); Day-swap mark (D8, day-swapper + sync-load batch; gold corner mark since 7eebe2, 2026-12-08); "A START button that only closes its sheet (the calendar day sheet, 2026-03-24 to 7c3e91)"; "Free user stuck on day 29 with empty schedule"; Today's Workout Card — Completed State; `_CtaPill`; `doneDayNumbers`; `WorkoutReceiptSheet`; Calendar day detail sheet also shows "View Workout Card" button for completed days |
| `.claude/rules/records.md` | `exercise_pr_series` (2026-11-25); "Home and Train PR cards disagree" |
| `.claude/rules/streak.md` | `streaks`; `streak_freeze_notice` (a5e3c7); "Streak banner fires at 3 PM for a morning lifter" |
| `.claude/rules/food-steps-water.md` | `nutrition_recent_logs_name`; `diet_strategy_targets` on Home (2026-11-25, diagnose `c2a4e8`); Home's numbers the coach repeats (OI-538 Landing 3b, c7d4e2); The STEPS row while the sync is off; "Steps/sleep showing stale data"; Today's Workout Card — macro column |
| `.claude/rules/notices.md` | `widgets/free_ai_ending_slot.dart`; "PRO-expiry banner never shows after expiry"; `widgets/first_week_card.dart`; `widgets/weekly_aim_card.dart`; `widgets/missed_question_card.dart`; `widgets/welcome_back_card.dart`; `widgets/sick_days_card.dart`; `widgets/captains_log_news_slot.dart`; `widgets/progress_review_news_slot.dart`; `widgets/rating_ask_gate.dart`; `ProposalCards`; `widgets/referral_credit_slot.dart` |

## Home Screen Layout (Priority Order)

```
1. Header (name + greeting + avatar + streak counter)
2. Weekly calendar strip (7 days, color-coded by completion)
3. Quick actions: Log Workout | Log Meal | Hydration | Sleep
4. Today's workout card → Start Workout (or DONE + View Card + stats if completed)
5. Nutrition snapshot (calories + protein vs target)
6. AI Coach insight (computed from local schedule data — next workout, consistency tips)
7. Weight trend chart (`shared/widgets/weight_trend_chart.dart` — range chips All/1Y/6M/3M/1M/1W, a dashed goal line when the goal lies on the fitted axis, else the legend-row note `GOAL 70 KG ↓` / `↑`, **date-proportional** x-axis + carry-forward anchor so a post-gap weigh-in always draws a connecting line, never a lone dot; **every range draws every real weigh-in** (no averaged point, OI-645), a **gold dot** per weigh-in and a **green dot** where the day has a progress photo, with a **photo lane** of camera chips above the plot (OI-648), drawn by the shared `WeightTrendGraph` and mounted through `widgets/home_weight_trend_card.dart`, see the `weight_logs` row; the footer "You've reached your goal weight!" asks the app's one rule `targetReached` (OI-638) with the profile's `primary_goal`, which the card watches and hands to the chart; the card also hands `reachedOverride: forecastReachedOverride(kind)` from `goalForecastProvider`, so a Cut / Build row follows the forecast, Maintain off target hides it and Maintain on target or no forecast keep the chart's rule: `lib/features/profile/.claude/rules/goal-targets.md`)
8. PR snapshot (the 4 most recently set PRs, newest first; the SAME `PrSnapshot` card is Train's PERSONAL RECORDS block with a `VIEW ALL EXERCISE PRS` button, 83e031; each tile and each see-all row carries a sparkline once the exercise has two logged days, and a tap opens the trend sheet `widgets/pr_trend_sheet.dart`)
9. Recent logged foods
10. Step counter (Health Connect)
```

## Single-source-of-truth contracts

| Concept | Writer | Reader (this dir) |
|---|---|---|
| `cold_start_restore_refresh` | `DayRolloverObserver.reckonAndNotifyAfterRestore` — the LAST step of the bg-restore heal (`healAfterRestoreWhenSucceeded` also attaches it for the CONTINUE escape) — reckons the streak decay, then bumps `restoreCompletedTick` LAST (b4e7a1; `restoreFromCloudForUser` itself no longer bumps it). A start the full reload does not cover: `SyncService._restoreIfNeeded` bumps it after its own restore (`b29c39`), never under `disable_streak_reckon_user_gate` | **`HiveTabScaffoldMixin` listens (b3c9d4, 2026-09-02) → each tab's own `invalidateOnBackgroundRestore`, which defaults to `invalidateOnRetry` (Home overrides it to ALSO call `_checkStreakFreezeUsed`, so a debit landed by the restore shows its notice on a mounted Home)** — so ALL FOUR tab screens refresh, not just Home. It lived in `home_screen` until b3c9d4, which is why Profile/Edit Profile served a pre-restore profile map for a whole session while Home self-healed. Home's set now also includes `userProfileProvider` (the omission that caused it). Nutrition overrides the background hook to EXCLUDE `aiBreakdownProvider`: `ai_mode_body.dart` reads that provider's non-null→null transition as a user commit/cancel and pops the Log Food sheet, which is right for a retry tap and wrong for a restore tick. Background-restore is now opt-OUT — returning users default to it; kill-switch `disable_bg_restore` (slow-boot guard c5a1f2, was opt-in `bg_restore_enabled`). Restore writers are additive/local-wins so a concurrent restore never overwrites a just-logged row. |
| `day_rollover_provider_invalidation` | `day_rollover_service.dart` (cold-start day-change tick + resume + a foreground midnight `Timer` backstop added 2026-09-28) | mount-time invalidation of `todayWorkoutProvider`, `nutritionSummaryProvider`, `streakProvider`, and (since bug 9c8958, 2026-09-28) `streakFreezeProvider` — was missing entirely, so the Monday refill landed in Hive on time but the streak-freeze badge stayed stale until an app restart. See `docs/diagnoses/2026-09-28-streak-freeze-provider-invalidation-9c8958.md`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A `NotifierProvider` reading a Hive value only ever rebuilds on `ref.watch(otherProvider)` dependencies — a raw Hive read has no automatic dependency tracking, so a value that changes OUTSIDE those watched providers (e.g. a weekly-refill write from `DayRolloverObserver`) leaves the cached provider stale until something explicitly `ref.invalidate`s it | Any new provider whose `build()` reads Hive directly (not just via `ref.watch`) needs an explicit `ref.invalidate(...)` at EVERY point its backing Hive value can change outside that provider's own watched dependencies — most commonly the list of `ref.invalidate` calls in `DayRolloverObserver._doRolloverWithRef` if the value is date/week-scoped. `streakFreezeProvider` and `weeklyNutritionProvider` were both missing from that list (bugs 9c8958 / bae4dd, 2026-09-28) — plain omissions, not stale-name drift. | `docs/diagnoses/2026-09-28-streak-freeze-provider-invalidation-9c8958.md` |

## Tests pinning the rules here

- `test/contracts/day_rollover_provider_invalidation_writer_to_reader_test.dart`
- `test/contracts/day_rollover_provider_invalidation_behavioral_test.dart` (Test D pins `streakFreezeProvider` invalidation on rollover)
- `test/contracts/day_rollover_midnight_timer_test.dart` (foreground midnight-timer backstop — a real Timer fires the rollover with no resume/cold-launch call)
- `test/contracts/cold_start_day_rollover_test.dart`

## See also

- `lib/features/train/CLAUDE.md` — Today's workout card targets the active workout flow.
- `lib/features/nutrition/CLAUDE.md` — nutrition snapshot card.
- `lib/features/profile/CLAUDE.md` — header avatar + streak chip.
- `lib/shared/widgets/wardroom/CLAUDE.md` — `WardTabHeader` unified tab header (Test #4 / U7).
