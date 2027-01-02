# Design — Athlete state on the device: learned facts, proposals and one forecast (continues the Progress Review programme)

**Version:** v3.1 (2026-12-19). v1 → round 1 (lenses A ground truth, B design soundness, C process and decisions) → v2 → round 2 (the same three lenses, fresh reviewers) → v3 → round 3 (a confirmation round, two fresh reviewers: facts and dispositions; consistency and hazard ownership) → **v3.1**. All eight reviews returned `needs-changes`; every finding is dispositioned in §11. Round 3 found no blocker and no design change: its findings were contradictions, missing lines and wrong citations, all corrected here. Because round 2 again found material issues, v3 applies §4.12.1: the umbrella no longer designs mechanisms. It fixes the decisions, the verified facts, the landing list, and the **requirements each landing plan must meet**; each mechanism converges in its own landing plan's ×2 review.
**Branch / worktree:** `athlete-state-design` (base `main` `649ec49c1`). Code facts are as of that commit; live facts are read-only SELECTs on project `dedsavbjuwgarrhphgnl` on 2026-12-19. Each landing plan re-verifies the lines it uses.
**What this document is:** the umbrella that continues `docs/superpowers/specs/2026-10-03-progress-review-design.md` (v3.2, "the October design"). It is NOT a landing plan. Each landing writes its own plan citing this document, with its own §4.12 ×2 review and record (`docs/plan-reviews/<branch>.md`); the umbrella rounds do not count toward any landing record's `review_rounds`.
**Relation to the October design:** L1 and L2 are finished (L2b's flag `enable_body_measurements` went default ON in `fa41470dc`). L3 and L4 have not started. This document re-scopes L3 and L4 (§9) and adds the proposal loop. Where the two differ on L3 or L4 this one wins.
**OIs:** existing OI-299, OI-300, OI-304, OI-306, OI-210 (mapped in §10, reworded on the board in the commit that lands this document); kept open by decision: OI-298; new OIs minted with `scripts/mint_oi.sh` in that same commit.
**Status:** umbrella design, nothing built.
**Blast radius:** every landing classifies its real diff with `scripts/blast_radius_from_diff.dart`.
**Format:** the founder's Feature Spec Template (`docs/superpowers/specs/2026-08-26-spec-template-brainstorm.md`), adapted for an umbrella: the interface and data-model detail live in the landing plans.

**Terms.** *Athlete state*: the code name for the set of learned facts (October §9). *Captain's Log*: the user-facing name of its screen and card (not the Captain's voice, and not a food or workout log). *Learned fact*: one computed value with a confidence (not the coach's "server-extracted facts"). *Proposal*: one suggested change from the catalogue. *Weekly check*: the device's weekly run of the proposal engine (not the weekly report). *Progress Review*: the written review of the October design. *Burn correction*: the one new input to the target derivation. *Session changes*: what the user removed, cut or swapped against the planned session (not the workout "summary rows", not `SessionBudget`). *Decision log*: the stored events of proposals. *Goal forecast*: the one goal-date rule (not the Predictions card's "90-day forecast").

---

## Founder decisions on record

Source key: a quote is the founder's words in chat; **(list)** means the item was in the step list or consolidated plan shown to the founder on 2026-12-19 and not objected to; no verbatim approval exists for those.

| # | Decision | Source |
|---|---|---|
| 11 | Continue the October programme. The facts are computed on the phone; "the server then follows the same rules instead of computing its own". | 2026-12-19: "let's go with it" |
| 12 | Every change is one tap to accept. Only small daily adjustments apply on their own. | 2026-12-17: "one tap everywhere auto-apply"; this reading was stated back and not corrected |
| 13 | The learned facts get their own screen under Profile → Reports, plus a Home card and links from the coach (AS6b-1: the coach names Home in words; AS6b-1b: the same card also stands under that reply). | 2026-12-17 |
| 14 | Free users see the facts and get ONE full review for life, with its changes applied; those changes stay. PRO: a weekly check on the device (a card only when something is worth changing) plus the monthly written review (October decision 8). | 2026-12-17; 2026-12-19: "weekly check for pro users is okay" |
| 15 | Sleep and steps are bonus signals. Missing data means "not enough data", never good or bad. | 2026-12-17 |
| 16 | Training changes need no revert ("existing exercise swap is enough"). Nutrition changes get a revert and a "back to the formula" switch. | 2026-12-17/19 |
| 17 | A declined proposal comes back after 4 weeks (calories, training volume) or 2 weeks (small ones); a decline asks a one-tap reason: not now / too much / don't suggest this (which stops it until the user turns it back on). | 2026-12-19: "4 weeks ... okay, and 2 weeks ... okay" |
| 18 | First facts: daily energy burn, weight trend against goal pace, logging consistency, favourite foods and the protein-short meal, progression rate per lift, real training days. Also in: one forecast, reminders at the usual training time ("remind at 6:30" for a 7 pm habit: "this is nice ... no UTC and IST issues"), hydration that learns ("Okay"). | 2026-12-19: "the 6 starting facts ... that is okay" |
| 19 | No post-session question. Session difficulty is read from what the user did. | 2026-12-19 |
| 20 | ONE forecast sentence on every surface; no second, competing date. When the user is behind, the app never proposes a steeper cut to catch up. | 2026-12-19: "Yeah, okay" |
| 21 | The 21:00 IST workout reminder moves to the user's usual training time. No new push. | 2026-12-19 |
| 22 | The plan generator file may be edited for exactly one purpose: favour lifts the user progresses on. | 2026-12-19: "Allow that one edit. Yeah, okay." Not used: the favour card was dropped on 2026-12-23, so the file stays closed (rule 14). |
| 23 | For free users, loads and nutrition are enough; no hold-week path. In this design: loads come from the Train-screen suggestion (free for everyone, with or without a review); the free review's cards are the nutrition proposals. | 2026-12-19: "Yes, it is enough" |
| 24 | The facts are recomputed on each device and never synced. The user's decisions and the learned-burn switch sync. (Clarification to confirm with the founder: a decision includes the value it set, so the burn correction value syncs with the profile.) | 2026-12-19 |
| 25 | Calculate once, use everywhere: one function per rule, no second copy. | 2026-12-19 |
| 26 | Parked until after the store launch: diet breaks, menstrual-cycle input. | 2026-12-19 |
| 27 | The user-facing name is **Captain's Log**. | 2026-12-19: "Use captain's log." |
| 28 | Delete the two unmounted insight widgets, `InsightCard` and `DeepAnalysisCard` (OI-304 decision D2). | 2026-12-19: "Yes, you can delete the two dead insight cards." |
| 29 | The work of the eight build steps (the design document is step 0): foundations; the screen; the suggestion card; the nutrition loop; the training loop (Train-screen weights from the built progression, preferences from full history, learned days and session length, small volume steps); the coach (facts in every message, the coach shows the card, cumulative chat memory, the weekly report compared with earlier weeks, the reviews); the reminder; cross-domain rules. | (list) |

Carried constraints: the post-workout completion screen takes no data collection; no new evening push; effort capture stays out (OI-298).

---

## Section 0 — Discovery pass (confirmed facts)

Verified at `649ec49c1` by the coordinator and by the ground-truth reviewers of rounds 1 and 2, unless marked "SQL" (a live read on 2026-12-19).

| # | Fact | Evidence |
|---|---|---|
| G1 | The calorie formula is one function, `BmrCalculator.calculateTargets` (`lib/core/utils/bmr_calculator.dart:181`). Five places in `lib/` assemble its inputs: the shared `recomputeDerivedTargets` (`lib/features/profile/services/profile_target_recompute.dart:93`; 7 callers: `profile_provider:269`, `profile_cloud_merge:52`, `edit_profile_screen:2185`, `weigh_in_target_refresh:145`, `goal_change_patch:201`, `legacy_goal_healer:48`, `sync_profile:989`); the screen fallback `resolveBaseMacroTargets` (`lib/core/utils/nutrition_targets_resolver.dart:85`, which returns the STORED four-pack first and recomputes only when it is missing); onboarding preview and save (`plan_screen.dart:708`, `onboarding_provider.dart:479`); and `UserRepository.ensureComputedTargets` (`user_repository.dart:1170`, no production caller; cited by `nutrition_target_carb_dualname_test.dart:79` and `diet_strategy_raw_target_reader_pin_test.dart:43`). Differences between the sites: activity (resolved from lifestyle and days vs the raw stored `activity_level`); age (skip vs fallback 25); goal default (`general_fitness` in the resolver and `ensureComputedTargets`); the `target_weight_kg > 0` guard; body fat (through `BmrCalculator.bodyFatForCalc`, which honours `disable_bodyfat_calc`, vs raw). A second profile map is built for the onboarding upload (`sync_service.dart:1721-1745`). | grep; reviewers |
| G2 | Formula order (`bmr_calculator.dart`): `tdee = bmr × multiplier + _tdeeOffset` (`:200`; the offset is −100, `:27`); the pace rate is clamped to 1% of body weight per week (`:205-206`), which never binds because the three paces are 0.25%, 0.5% and 0.75%; `dailyCalories = tdee + deltaMult × paceDelta`; the only output limit is the floor 1500 / 1200 and a 5000 cap (`:220`). Protein is weight-based and capped at 40% of calories; fat is a share of calories; carbs are the remainder, clamped 50 to 800 (`:224-240`). `toMap()` stores `tdee` and `bmr`. The weight constant 7700 kcal/kg is private (`_kcalPerKgBodyWeight`, `:38`). Stored `tdee` is read by at least `pattern_detector.dart:331`, `nutrition_screen.dart:1015`, `profile/screens/profile/nutrition_targets.dart:49`, `diet_plan_macro_cards.dart:42`, `nutrition_provider.dart:383`, `profile_content.dart:59`, the snapshot (`ai_snapshot_builder.dart:188`), the profile push (`sync_profile.dart:254`) and `weekly-report/index.ts:232` (the list is not exhaustive; AS4a greps it afresh). | file:line |
| G3 | Weight: the one weight-change rule is `weightChangeOver` (`lib/core/utils/weight_change.dart:80`) with the TS twin `_shared/weight_change.ts`; the one weigh-in list is `deviceWeighIns` (`:38`). `recentWeighInKgs` (`weigh_in_target_refresh.dart:66`) and `bodyweightTrendSignal` (`training_history_analyzer.dart:431`) answer other questions. No smoothed kg-per-week trend exists. The coach manual already quotes the snapshot's `weight_trend.change` (`captain_manual.ts:201,221`). | file:line |
| G4 | Goal date today: (a) `BmrCalculator.projectGoalDate` (`bmr_calculator.dart:306`; chosen pace, device clock), worded at `nutrition_screen.dart:521` and `profile/screens/profile/nutrition_targets.dart:19`, and for the chosen pace only in `pace_detail_sheet.dart:11` (corrected 2026-12-19 by the AS1b plan: the sheet has no per-option dates); (b) the Reports weight chart: `projectionCalloutKind` (`lib/features/onboarding/target_weight_check.dart:163`; kinds `adjust`, `reached`, `eta`, `onTarget`, `offTarget`, `none`; a two-point rate) with a month-and-year label computed inline in `weight_projection_callout.dart:186-193`; (c) `journeyTrajectory` (`target_weight_check.dart:234`; "At this rate: ~N weeks to goal" at `:268`) on `journey_timeline.dart:26` and `photo_timeline_viewer.dart:272`; (d) the PRO Predictions text written by the model. Rules already pinned by tests and server ports (`_shared/target_reached.ts`, `_shared/on_target.ts`, `test/contracts/journey_trajectory_test.dart`): the `weeksDiff < 0.5` gate, reached asked before the trend (OI-638), the maintain window of ±3.0 kg on the last weigh-in (OI-518), the 0.5 kg remaining rule, the 0.05 kg per week floor, `goalTargetAgree`. | file:line; reviewers |
| G5 | Nutrition history: `buildNutritionDays` (`:140`), `dayStatusOf` (`:254`, no meal count), `topFoods` (`:906`; no per-meal split until AS1b4 added `slot`), `mealSlotOf` (`:47`, maps an unknown or missing meal type to `snacks`) in `nutrition_history.dart`; `slotProteinAverages` (`:180`, needs `kSlotMinDays` = 3 complete days) and `slotProteinLine` (`:242`) in `nutrition_history_views.dart` (line numbers as of the AS1b4 landing; this row was first read at `:120`, `:227`, `:709`, `:46`, `:179`, `:195`). `NutritionDay.caloriesBySlot` keys are the slots that have a counted row. `topFoods` skips a row with no meal type, while the day builder counts it as a snack. A TS twin of the day builder exists (`_shared/on_target.ts:225`). **Settled by AS1b4 (`docs/plans/athlete-state-as1b4.md`, D1):** one rule, `mealRowSlot`: a row with no meal type is in no slot, for the good-day rule and the favourites alike; `caloriesBySlot` still sums it under snacks (a sum, not a logged snack), which is why its keys are not counted. | file:line |
| G6 | Logged food items carry no food id (0 of 462 live `nutrition_log_items` rows). The diet plan generator reads no food log; its seed is `dietPlanSeed` (`curated_diet_plan_generator.dart:554`). The legacy generator and `disable_curated_diet_plan` still exist (OI-508). | SQL; file |
| G7 | The Train screen suggests `lastWeight + 2.5` (`train_provider.dart:81-127`). `ProgressionResolver.resolve` returns nothing in phase 1 (`progression_resolver.dart:55`). | file:line |
| G8 | Only the coach swap records the original exercise (`swapped_from`, `swap_service.dart:868`), and it rewrites the schedule row. In-session `swapExercise` (`train_provider.dart:2092`), `removeExercise` (`:2245`) and `removeLastSet` (`:2344`) change only the notifier's state. `markCompleted` (`workout_write_service.dart:656`) takes only name, duration, rpe and door, and replaces the day's `wlog_` row. Schedule rows are rewritten by many writers (coach tools, swaps, templates, the deload evaluator, superset persistence), and `exlog_*` rows exist only for exercises with logged sets, so a planned-vs-done diff of stored rows cannot tell a removed exercise from one not reached, or a swap from a remove plus an add. Only the Active Workout notifier holds both the planned and the final lists. | file:line; reviewers |
| G9 | The usual training hour is computed in device time (`lib/features/train/repositories/workout_repository.dart:897`); its one reader is Home (`home_provider.dart:433`). `getDayOfWeekCompletionStats` exists (`:1169`). | file:line |
| G10 | `user_profile.preferred_workout_time` exists (TEXT; "HH:MM" per migration 063, and "HH:MM:SS" from `edit_profile_screen.dart:397`): user-set, synced, in the coach snapshot; 22 of 50 live profiles have it. `workout-window-closing` ignores it: one pg_cron run at `30 15 * * *` UTC = 21:00 IST (schedule in migration 031, command rewritten by migration 107; `CRON_REGISTRY.md:32`), a "window closing" nudge for a planned day with no log. `morning-alert` sends to every active user (a free template for non-PRO), keyed on `wake_up_time` through the RPC `morning_alert_pick_quarter`, with cron windows covering IST 03:30 to 12:29 only. `_shared/proactive_dedup.ts` (`:60-77`) is one `last_proactive_type` slot per user, same-type only, non-atomic and fail-open, so another proactive push in between re-allows a type. `streak-guardian` (20:00 IST) is another workout-related push. | SQL; file; reviewers |
| G11 | Exercise preferences read only the last 84 days (`training_history_analyzer.dart:42,372`). `preferred_training_days` is a userBox key that never syncs or restores. The generator is `lib/shared/repositories/plan_engine/plan_generator.dart` (496 lines; `lib/shared/repositories/plan_generator.dart` is a 5-line file); it calls `ExerciseSelector.pickV4` (`exercise_selector.dart:24`) at `:212`. Existing plan-engine flags are opt-out `disable_*`; the one live default-OFF precedent is `enable_logged_counts_as_phase_training_day` (`plan_engine_flags.dart:491`), a per-device `configBox` flag (two earlier `enable_*` flags were deleted at their flips). | file:line |
| G12 | Water target: 35 ml per kg plus fixed bonuses, clamped 2500 to 4000 ml, user override key `water_target_override_ml` (`water_target_service.dart`). | file |
| G13 | Profile sync: the push omits nulls and pushes a numeric 0 (`sync_profile.dart:244-272`); the restore merge lets a cloud non-null overwrite local (`:925-948`); the restore recompute runs only when a key in `derivedTargetInputKeys` changed. `target_history` syncs but a same-day change replaces the entry (`target_history_service.dart:215`); it records calorie and macro changes, and the diet-plan stale banner is keyed on the same stamp. | file:line |
| G14 | Coach snapshot: server cap 10000 chars, client budget 9500 (`ai_service.dart:169`), builder budget 8500 with a kept set limited to 7500 (`ai_snapshot_builder.dart:351-409`); a key in neither `trimKeepKeys` nor the client's named drop list is halved first. `PatternDetector` feeds `coach_notices` (`:257,1067`). Dead widgets (OI-304): `lib/features/home/widgets/insight_card.dart` and `lib/features/ai_coach/widgets/deep_analysis_card.dart`, cited by `purchase_literal_inventory_test.dart:55`, `signed_out_provider_rebuild_behavioral_test.dart:146`, `docs/sot_registry.yaml:10537` and `:13469` (the reader of concept `bodyweight_trend_nudge`), a comment in `ai_coach_repository.dart:20`, a comment in `auth_invalidation_contract_test.dart:51`, `lib/features/ai_coach/CLAUDE.md:43` and `docs/architecture/ai-coach-detail.md:45`. `CoachDeepAnalysisCard` is a different, live widget. | file:line |
| G15 | Gating: `gateAndVerify` (`subscription_service.dart:767`) verifies server-side only for keys in `_highValueFeatures` (`:695`) and falls back to the local PRO state when verification fails. The free lifetime weekly report is an advisory `usage_counters` key. The October `progress_reviews` table does not exist yet. `delete-account` relies on foreign-key cascades from `public.users`. | file:line |
| G16 | `_shared/` has no age rule and no BMI rule (the Dart age rule is `lib/core/utils/age_years.dart`). | ls |
| G17 | Restore reads full history (back to 2020, `sync_service.dart:2079`). Cloud nutrition can hold meals the device deleted until OI-281's device check closes it. | file; OI board |
| G18 | The coach-card outcome outbox (`coach_card_outcome_outbox.dart`, OI-663) is Hive-first with a first-write-wins push and an owner check: a pattern for one event. | file |
| G19 | Live usage (60 accounts, all testers): weight 44 users, food logs 23, readiness check-ins 22, workouts 11, steps 1, sleep 0. | SQL |

---

## Section 1 — Problem & goal

**User:** the Avya user (22–35, India), free and PRO.

**Problem.** The app keeps every log for ever, but nothing reads more than about 84 days back, the calorie target is a fixed formula, the diet plan ignores what the user eats, the Train screen adds a flat 2.5 kg, and the coach comments without changing anything. Separately, the same rule is assembled in several places (G1, G3, G4), which is where numbers drift.

**Goal.** One loop: the app learns a small set of facts from the user's own logs, proposes a small change with a one-line reason, the user accepts in one tap, and the app measures whether it worked. Each fact and each rule is computed in exactly one place and read by every surface, including the coach.

**Measurable outcomes.** (1) With a landing's flag OFF, each surface it touches is byte-identical to `main` before that landing. (2) Each learned fact has exactly one computing function, listed in a registry a contract test reads. (3) Every accepted or declined proposal has a decision event, and every accept an outcome event at or after 28 IST days. (4) After launch (targets set by the founder after 30 days): users with at least one fact at confidence `medium` or better; proposal accept rate; share of accepted calorie changes followed by the trend moving toward the goal.

---

## Section 2 — Principles and guardrails (binding on every landing)

1. **One function per rule** (decision 25). A landing that needs a rule another landing owns calls it; a second copy is a defect. The registry `docs/architecture/athlete-state.md` (created in AS1a) lists each fact's function, inputs and readers; a contract test fails on a second computing function.
2. **The device computes; the server relays or re-judges.** The server never produces its own version of a learned fact. It may (a) relay device-computed numbers verbatim, or (b) judge untrusted input it received (for example recompute a safety flag before spending a model call) through a `_shared/` port pinned by a fixture that a Deno test and a Dart test both read (rule 25). This widening of "no device in the loop" is a design choice shown to the founder in §8.
3. **The model never computes a number** (ADR-0012 stands for tools).
4. **Missing is unknown.** Nothing depends on sleep or steps. A fact below its bar shows "not enough data yet" and drives no proposal.
5. **Limits stay.** The calorie floors, the chosen pace, the water clamp and the user's water override are never crossed by a proposal. The app never proposes a faster pace, and never lowers calories because the user is merely behind: a calorie-lowering proposal needs evidence that the burn estimate is wrong (decision 20; AS4a item 6). No cold-start weight suggestion (OI-173).
6. **Dark by default.** Every user-visible or prompt-visible change ships switched off, with the old path kept until the flip: on the device an `enable_*` flag, default OFF (a per-device flag must never gate a value that syncs); on the server a code constant `false` plus an env `DISABLE_*` kill switch (October L3.9); a flag never flips before the flags it requires (§5); each flip is its own commit with full ×2 and B-pass and deletes the old path (§4.6.4); each dark flag is logged in `docs/ship_dark_pending_review.yaml`. Whether a landing may use the ship-dark tier is decided in its plan against §4.12.4.
7. **IST** for every day key, timer, window and hour.
8. **Accounts.** Every new device key is user-scoped; every new provider watches `authUserIdTokenProvider` and joins `user_scoped_provider_rebuilds_on_auth_change_test.dart`; every outbox has the OI-663 owner check; every new cloud table has own-row RLS and an `ON DELETE CASCADE` foreign key to `public.users`, and a restore method with a restore-completeness entry.
9. **Tiers.** Phase 1 stays free and ungated (rule 6). PRO gating goes through `gateAndVerify` only (rule 5). The "back to the formula" switch, revert, and any proposal that moves a correction back toward 0 are never locked.
10. **Must not touch:** payment, auth, `delete-account` (beyond the cascade), `admin-*`. The plan engine is edited only in AS5; `lib/shared/repositories/plan_engine/plan_generator.dart` only as AS5c states.
11. **Out of scope:** effort capture, any question on the post-workout screen, any additional push, diet breaks, cycle input, a typed calorie target, a revert for training changes, a hold-week path for free users.

---

## Section 3 — The learned facts

One pure Dart function per fact (values in, values out), one service that gathers inputs from Hive and holds a local, never-synced cache (the `pattern_insights` precedent), one shared confidence type (`not_enough_data` / `low` / `medium` / `high`). Bars are proposals; the owning landing's plan fixes them with evidence (OQ-AS2).

| Learned fact | From | Reuses | Bar (proposal) | Built in |
|---|---|---|---|---|
| Weight trend (smoothed kg per week) | weigh-ins | `deviceWeighIns` | weigh-ins on 4 or more days in each half of a 28-day window | AS1b |
| Goal forecast | trend, target, chosen pace | `projectGoalDate`, the pinned rules of G4 | plan date until the trend has its bar | AS1b (rules), AS1b3 (screens) |
| Good logging days per week | food logs | `buildNutritionDays`; a new function beside `dayStatusOf` counting the slots that hold a meal row (`NutritionDay.mealSlots`; a row with no meal type is in no slot, G5; amended by the AS1b4 plan, which found that the keys of `caloriesBySlot` also hold a non-meal row) | good day = 2 or more slots; the ask is 3 a week (a whole 7-day block, `meetsLoggingAsk`); confidence by days of history: 7 / 14 / 28 | AS1b4 |
| Favourite foods per meal; protein-short meal | food logs | `topFoods` gains a per-slot parameter; `slotProteinAverages` with its existing 3-complete-day rule, unchanged; the protein-short meal itself is `proteinShortFact`, the body of `slotProteinLine` moved | a favourite = logged on 3 or more distinct days, confidence by itemised days 3 / 7 / 14; protein-short: the existing rule (3 full days, and a target), with a new `high` step at 14 full days (AS1b4 plan; proposals under OQ-AS2) | AS1b4 |
| Usual training hour (IST) | completed workouts | its own function, `usualTrainingHour`, over the IST hours of the newest 10 workout logs (`recentCompletionHours`, `lib/features/train/services/training_hour.dart`); not `getDayOfWeekCompletionStats`, which walks planned days and a different set of sessions | 3 readable hours among the newest 10 | AS1c1 (OI-704) |
| Usual training weekdays | completed workouts | completed-session days (`wlog_` rows by their day key, `sessionDayOf`) through `trainingPattern` (`lib/features/train/services/training_pattern.dart`); NOT `getDayOfWeekCompletionStats`, which answers how often a SCHEDULED weekday is done and stays the skip-rate rule | PROPOSED, to be confirmed by the founder (OQ-AS2): shown from 6 session days covering 21 days; high from 12 covering 42; hidden once the last session is 14 or more days back | AS1c pattern (OI-719), built 2026-12-20 |
| Usual session length | completed workouts | not built: a workout log's `duration_seconds` has two meanings stored the same way (OI-721); it needs the door on the row first. T2 does not need it: it counts the sets left undone | to be set with OI-721 | OI-721 |
| Session changes | the Active Workout's planned and final lists | new store (G8) | from the store's landing onward | AS1c store (OI-717), its sync (OI-718) |
| Daily energy burn | mean intake on good days + trend weight change × the formula's own kcal-per-kg constant ÷ days | weight trend, good-day rule, the one exported constant (G2) | 14 good days (2 of them at a weekend) and 8 weigh-in days in up to 8 weeks; the range narrows from week 4 to week 8 (changed by AS4a-1 from "3 good days a week for 4 weeks"; who logs the 3 days the app asks for has it in the fifth week) | AS4a-1 |
| Hydration need | weight, gender, job, training day of the plan. **Built 2026-12-23 with the founder's numbers** (plan `docs/plans/athlete-state-as4b1-water-target.md`): urine colour is not in it; many steps raise today's since AS8a (`docs/plans/training-and-nutrition-rules.md`) | `WaterTargetService` | none (works from the profile and the schedule) | AS4b |
| Progression rate per lift | exercise logs | the estimated one-rep max history the plateau, deload and titration scans read (`e1rm_history.dart`), and the plateau rule; not the resolver's rule, which says what to do next (AS5a-2 plan, 2026-12-22) | PROPOSED: 2 days in each of the last two 4-week blocks, about even; `high` from 4 | AS5a-2 |
| Bonus, never required: sleep, steps, readiness taps, measurements | existing logs | existing readers (measurements through `HealthReadService`, which applies the L2b bounds) | shown when present. Built in AS2d4 (2026-12-22): sleep and steps are entries; readiness (`readinessOfLastDays`, the Reports card; the closed OI-725 still says the log will use it) and measurements (the Progress comparison card) are not, their cards show the same numbers | AS2 |

AS2's screen shows the facts built by then; each later landing adds its fact's row.

---

## Section 4 — The proposal catalogue

A pure engine (athlete state + decision log + today in IST → at most 3 open proposals from this closed, versioned catalogue) that never writes. Declines return after 28 IST days for N1, N2, N5, N7, T2 (AS5b-3) and T3 and 14 for the rest. Applying goes through existing write services, and the coach's "open this card" tool calls the same apply path (OI-365). One card widget: **Full**, **Gentle**, **Not now** (then one tap: not now / too much / don't suggest this); no typing; a one-line reason. A declined proposal returns only if the evidence still holds.

| Code | Proposal | Applied through | Applied marker (what proves it is in force) | Free review | Built in |
|---|---|---|---|---|---|
| N1 | NOT BUILT, the founder is asked to drop it (AS4a-5): burn correction from weight alone (trend not moving toward the goal for 28 days, and logging too thin for N2) | `burn_correction_pct` | the synced profile value | yes | AS4a |
| N2 | Burn correction from the learned daily burn | `burn_correction_pct` | the synced profile value | yes | AS4a |
| N5 | Move the burn correction back toward 0 (built from the food log, AS4a-4, and for someone no card may ask to eat less; the trend alone, faster than the chosen pace for 14 days, is not built, the founder is asked to drop it) | `burn_correction_pct` | the synced profile value | never locked, any tier | AS4a |
| N7 | One pace slower, when most lifts fell while the weight goes down in a deficit (AS8b, 2026-12-27) | `pace_preference` with the targets it gives | the synced profile value | never locked, any tier | AS8b |
| N6 | Ask for 3 good logging days a week, one at a weekend, so the app can learn the real burn (AS4a-5: when the weight does not move toward the goal and the log is too thin to say why) | nothing is written; the card is the ask | the decision log itself | yes | AS4a |
| N3 | More protein at the protein-short meal | a term for that meal in the generator's day score; the accept opens a new plan and saves none | the decision log itself, per meal (built so: `docs/plans/athlete-state-as4b3-protein-meal.md`) | yes | AS4b-3 |
| N4 | Diet plans from the foods the user often eats | generator candidates weighted by name-matched favourites; seed rule unchanged; the accept opens a new plan and saves none | the decision log itself (built so: `docs/plans/athlete-state-as4b2-usual-foods.md`) | yes | AS4b-2 |
| T1 | Train on the weekdays the user really trains | `preferred_training_days` (device-only, G11) | the device key; after a reinstall the proposal is raised again | no | AS5b |
| T2 | Shorter workouts when the last sets are not reached (from the session changes, no duration read) | `session_duration_minutes` | the synced profile value | no | AS5b-3 (`docs/plans/athlete-state-as5b3-session-length.md`) |
| T3 | One set fewer for a muscle ("one set more" dropped, founder 2026-12-23) | inside `VolumeTitration.resolveDeltas` (phase 2 and above, at the next regeneration) | the decision log itself | no | AS5c |
| T4 | Retire a lift the user keeps swapping away ("favour lifts the user progresses on" dropped, founder 2026-12-23) | the session changes and the exercise logs of the last 84 days | the decision log itself | no | AS5c |
| R1 | Set the usual training time from when the workouts really begin (not from `usualTrainingHour`, the hour they are finished); the reminder reads it, and the card names no reminder time (`docs/plans/athlete-state-r1-usual-start.md`) | `preferred_workout_time` | the synced profile value | ungated, any tier (decision 21 covers every user) | AS7 |

**Applied without a card (decision 12):** the Train screen's next-weight suggestion and the water target's daily movement inside its clamp.

**Tiers.** The Captain's Log screen, the forecast sentence, the next-weight suggestion and hydration are free. Proposal cards: PRO gets the weekly check (a new feature key in `allProFeatures`; a device card has no server cost, so the gate is `gateAndVerify` with the local PRO state offline, G15). A free user's cards unlock once, from the free Progress Review, for that review's "free" proposals; afterwards the next proposal is shown locked. One ledger: the October `progress_reviews` row `free_lifetime`, reserved on the server (keyed by `user_id`, so a reinstall grants nothing). AS6c creates the row dark; AS6e is what unlocks cards for a free user. As built (AS6e-3a, 2026-12-24): the review opens the two diet plan suggestions for 14 days, any that come up in that time; the first calorie correction is free without it (founder, 2026-12-23). Without a review a user without PRO can see N5, N7 and R1, and N1, N2 and N6 until their first correction is used.

---

## Section 5 — Landings and what each plan must settle

Each landing: own worktree, own plan with its own data model, interface and acceptance criteria, ×2 review, B-pass at account tier or above, mutation-proven tests, a declared execution mode (§4.12.7), a closure ledger `docs/audit/<branch>.closure.yaml` when it has 4 or more units, and its own founder go for every migration apply, cron change and Edge Function deploy. Each migration travels with the landing that first uses it (number from `scripts/mint_migration.sh`, rollback documented, `backups/applied_migrations.json` and `backups/live_schema_columns.json` in the same commit). OI-310's code half is a gate for every migration below that stores health-derived data (AS1c if it syncs, AS3b, AS4a, AS6c).

**Order:** AS1a → AS1b → AS1b2 → AS1b3 → AS1b4 → AS1c (four landings: AS1c1 the hour, the pattern, the store, its sync) → AS2 → AS3a → AS3b → AS4a → AS4b → AS5a → AS5b → AS5c → AS7 → AS6a → AS6b → AS6c → AS6d → AS6e → AS6f → AS8. Edge Function landings (AS7, AS6a to AS6f) are strictly sequential: deploys only from post-merge `main`.

### AS1a — One input assembly for the calorie formula
Scope: onboarding, the screen fallback and the shared recompute call one function; `ensureComputedTargets` is deleted with its two tests repointed; the stale comment of G1 fixed; the fact registry and its contract test. (The shared confidence type moved to AS1b, where its first reader lands: AS1a plan, 2026-12-19.)
The plan must: (1) be a behaviour-preserving refactor with **no runtime flag** (a per-device flag on a path that pushes targets would let two devices of one account compute different targets, round 2 B2-6): the one function takes explicit policy arguments (activity source, age fallback, goal default, target-weight guard, body-fat source) that reproduce each site exactly; (2) first land a characterisation matrix pinning today's output, which must pass unchanged (as built, AS1a plan 2026-12-19: the matrix pins the two profile-based sites by behaviour; the dead site is deleted; the two onboarding sites cannot be called from a pure test and are proven by composition, their nine argument expressions pinned as text plus a test that the shared wrapper forwards all nine unchanged); (3) list each difference of G1 and state that none is changed here (changing one is its own decision, raised with the founder); (4) pin the call-site gating as well as the inputs (`derivedTargetInputsChanged` on the restore path, `disable_bodyfat_calc`). **Deviation from §4.6, recorded here:** §4.6 asks for a gated new path on sync-adjacent changes; this landing has none, on purpose, because the gate itself would be the hazard and the change is proven output-identical. The founder acknowledges this in §8 point 6.
Flag: none. Requires: nothing.

### AS1b — One weight trend, one forecast, logging-day and food facts
Scope: the shared confidence type (`not_enough_data` / `low` / `medium` / `high`, moved here from AS1a with its first reader); `weightTrend`; `goalForecast` and its one sentence; the good-day function; the per-slot parameter of `topFoods`; the device half of OI-306 (one goal-change timestamp written from every goal-change path), which the trend window uses as its restart boundary because `target_history` loses same-day changes (G13).
The plan must: (1) keep every pinned rule of G4 bit for bit and name each test that pins it; (2) define the kinds (`none`, `plan_only`, `on_track`, `behind`, `not_moving`, `reached`, `maintain_on_target`, `maintain_off_target`; lose and gain mirrored) and map every existing kind and wording of G4 (a) to (c) onto them, including the "Lost / Gained" trajectory text, which is not an ETA and stays; (3) list every replaced site; (4) state the interim honestly: until AS6f retires Predictions, the model-written Predictions text remains a second forecast for PRO users, and the pace picker's per-option dates remain as plan arithmetic for a pace not yet chosen, labelled as such; (5) not add a second weight-change number to the coach's view (G3); (6) route `recentWeighInKgs` and `bodyweightTrendSignal` through `deviceWeighIns` only where a characterisation test shows identical output; (7) decide how the per-slot favourites treat a row with no meal type, so they agree with the day builder (G5).
Flag: `enable_one_forecast` (retired with its flip, `docs/plans/flip-one-forecast.md`). Requires: nothing.

**Split in four (2026-12-19, AS1b plan review #1, CLAUDE.md §4.12.1).** The first review found 20 problems in three unrelated places, so this block is now four landings, in this order. **AS1b** (OI-703): the pure rules only, `FactConfidence`, `weightTrend`, `forecastWeightKg`, `goalForecast`, `forecastSentence`, with their tests; no screen, no switch, no write. **AS1b2** (OI-306, device half): the goal-change timestamp written from every goal-change path, in `ProfileWriteService`. **AS1b3** (OI-711): the forecast provider, `enable_one_forecast` and the surfaces (six, not four: G4 names three rules on six screens), shipped dark; acceptance criteria 1 and 3 and items (3), (4), (5) are its. **AS1b4** (OI-712): the good-day function and the per-slot parameter of `topFoods`, with item (7). Item (6) was decided in AS1b: `recentWeighInKgs` is not re-routed (its admission rule differs, `test/contracts/weigh_in_admission_rules_test.dart`). Item (4)'s pace-picker clause has no object (G4 corrected). The table of every item's owner is in `docs/plans/athlete-state-as1b.md`; the rule's numbers and limits are in `docs/architecture/athlete-state.md`.

### AS1c — Session changes and the usual training hour
Scope: at the Active Workout save step, store the planned and final exercise lists with set counts (which yields removed exercises, cut sets and in-session swaps), merged, in the user-scoped workout box beside `wlog_<date>` (not a `userScopedKeys` literal); sessions completed through any other door are "not recorded", never inferred from rows (G8). The pure weekday and session-length functions of the training-pattern fact (as first scoped: the session length was cut by the pattern's plan review and is OI-721; item 2 below). The usual training hour in IST with Home's reader moved to it (a fix: diagnose doc, regression test; OI-397's inventory gains this site).
The plan must: (1) decide OQ-AS1 (whether the store syncs: a schema change with its own go, else learned exercise preferences restart after a reinstall) and, if it syncs, define push and restore; (2) define "planned" (before or after the Red-readiness set drop applied at session start, `train_provider.dart:1757`); (3) say what happens on a second completion of the same day, a deleted log, an account switch and a restore, given that `markCompleted` replaces the day's row (G8).
Flag: none for the write (no surface reads it yet) or the IST fix (identical on an IST device). Requires: nothing.

**Split in four (2026-12-20, §4.12.1: three review rounds of the one-landing plan kept finding material issues, and the pieces are of different tiers).** Each has its own plan and landing, in this order:
1. **AS1c1, the usual training hour in IST (OI-704, a fix, diagnose `c4d704`, plan `docs/plans/athlete-state-as1c1.md`).** The hour rules in one pure file, Home's streak warning on them and on the IST clock. Owns the last sentence of the scope above and OI-397's inventory line.
2. **The usual training weekdays (OI-719, built 2026-12-20, plan `docs/plans/athlete-state-as1c-pattern.md`).** One pure rule over completed-session days, `trainingPattern` (`lib/features/train/services/training_pattern.dart`). Owned no "plan must" item. The usual session LENGTH was cut by its plan review and is not built: a workout log does not say which door stored its duration (OI-721, before AS5b).
3. **The session-changes store (OI-717).** The planned and final lists at the Active Workout save step. Owns "plan must" items (2) and (3), and asks OQ-AS1. **Landed (plan `docs/plans/athlete-state-as1c-session-changes.md`):** the store on the device, facts only (no derived change rule; AS5 and AS6 write it); OQ-AS1 answered YES (2026-12-20), so the cloud copy is OI-718 with its own plan.
4. **Its sync (OI-718).** Owns "plan must" item (1) if OQ-AS1 is yes: push, restore, and a migration with its own go. **Built (plan `docs/plans/athlete-state-as1c-session-changes-sync.md`):** table `user_session_changes` (migration 216, applied 2026-12-21 with the founder's go).

### AS2 — The Captain's Log screen
Built in five landings (2026-12-21): **AS2a** the deletion of the two dead widgets (OI-304), **AS2b1** the provider and the screen with its Reports row and the training and food entries, **AS2b2** the weight trend entry (with AS2b1 the device half of OI-299), **AS2c** the Home card, **AS2d** the bonus signals of §3. No stored cache: the provider is the cache (AS2b1's plan, D4). The coach's links of decision 13 belong to AS6a.
Scope: the service, cache and provider; the screen (a fourth row in the Reports list card of `profile_content.dart`, a route, loading / error / empty states); a Home card in the mounted slot stack that appears when a fact first reaches its bar ("something new learned", decision 13); free for all. OI-304 (decision 28): delete the two dead widgets (never `CoachDeepAnalysisCard`), and repoint or remove every citation of G14 (the two tests, both `sot_registry.yaml` rows including the `bodyweight_trend_nudge` reader, the repository comment, `lib/features/ai_coach/CLAUDE.md:43`).
The plan must: take the copy through `psychology-pass-fitness` and the Wardroom soul; name the provider the Home card and screen read.
Flag: `enable_captains_log` (retired with its flip, `docs/plans/flip-captains-log.md`). Requires: nothing.

### AS3a — Proposal engine and card
Scope: the pure engine, the catalogue type, the card widget in its three places, timers; one no-op fixture proposal; the provider the Home card reads.
Flag: `enable_proposals` (retired with its flip, `docs/plans/flip-suggestions.md`). Requires: AS2 (on for everyone).

### AS3b — Decision log, outbox, table, PRO key
Two landings (plan `docs/plans/athlete-state-as3b1-decision-log.md`, 2026-12-22): 3b-1 the store, the table and the sync; 3b-2 the PRO key and the list of stopped proposals. That plan settles the nine points below and amends two: the sequence is one counter per user's device, not per key, and no catalogue version is stored (nothing defines one).
Scope: the append-only event log (Hive-first), its outbox and cloud table, the new feature key, and the list where a stopped ("don't suggest this") proposal is turned back on (added by the AS3a plan: AS3a's engine already reads a `resume`).
The plan must settle: (1) an accept event carries the **absolute resulting value** and the before-state, and applying sets that value, never adds a step; (2) the proposal key is (code, evidence window), so two devices raising "the same" proposal on different days produce one key; (3) event order is the server `created_at` where known, then a per-key sequence, then the event id; device clocks never decide; (4) the event id is the primary key, pushed with ignore-duplicates; (5) the outcome event is unique per accept and written at or after day 28; (6) for each catalogue row, the rule when the log and the applied marker (§4) disagree, in both directions: a logged accept whose marker is missing, and a marker already at the proposed value with no event (the proposal is moot); (7) the cascade, restore and owner-check items of §2.8; (8) whether the feature key joins `_highValueFeatures`; (9) that a goal or target change voids or re-bases a pending outcome.
Flag: `enable_proposals` (retired with its flip). Requires: AS3a.

### AS4a — Burn correction (N1, N2)
Built in four landings (founder, 2026-12-23: no fixed wait, the learning visible from day one, a list of what is coming, a free user's first correction free, once): **4a-1** the burn fact and its entry `DAILY BURN` (`docs/plans/athlete-state-as4a1-daily-burn.md`); **4a-2** "What's coming" in the log and one line on Home (`docs/plans/athlete-state-as4a2-whats-coming.md`); **4a-3** the input `burn_correction_pct` with the answers it was learned on, stored and synced (`docs/plans/athlete-state-as4a3-burn-correction-input.md`); **4a-4** the cards from the food log, N2 and N5, the way back to the formula, the safety limits and the free first correction (`docs/plans/athlete-state-as4a4-burn-cards.md`); **4a-5** the ask to log, N6 (`docs/plans/athlete-state-as4a5-ask-to-log.md`). Not built, and the founder is asked to drop them: N1, and N5 from the weight alone, because the weight alone cannot tell a burn that is off from food that is not what the target says; and the stored outcome of an accept (criterion 7), because nothing reads it and it follows from the accept and the weigh-ins, which sync. What 4a-4 settled: one cap of 20 with at most 10 a card (5); "revert restores the before-state" became USE THE FORMULA, which sets 0, and N5, which steps back; the 28 days of N1 (6) are too short by simulation (11 to 25% of people who lose as planned would be asked).
Scope: the daily-energy-burn fact; one new derivation input, `burn_correction_pct`, a signed percentage of the formula TDEE **after** its existing −100 offset; it scales `tdee` inside the one assembly of AS1a, before the unchanged pace delta and floor; set only by an accepted N1 or N2, cleared by "back to the formula" (an explicit 0, because the push omits nulls and a cloud non-null wins, G13); revert restores the before-state of the latest live nutrition decision only; an ADR-0012 amendment.
The plan must settle: (1) the accept writes the whole recomputed overlay through the profile writer, so the stored pack the screen fallback returns is current; the key joins `derivedTargetInputKeys` and the profile push; the onboarding upload map leaves it absent; (2) every reader of stored `tdee` (G2) is listed and judged; (3) macros: the correction moves fat and carbs, and protein only through its cap; (4) at the floor the planned deficit shrinks, the card says the target is at the minimum and nothing lower is proposed; (5) bounds: a cap on `|pct|` with a **lower cap for N1** than for N2 (proposal: 8 and 20); (6) **N1 and decision 20**: N1 is raised only for the forecast kind `not_moving` (no movement toward the goal for 28 days), never for `behind`; a user who is moving, only slower than planned, gets no cut and the date moves. N1 is an inference that the user eats near the target, so it never ratchets: a second N1 is never proposed while the previous accept has no outcome, and after an N1 whose outcome did not move the trend the next proposal is N6, not another cut; (7) N5, never locked for any tier; (8) the safety thresholds of §6, proposed here with sources and approved by the founder (OQ-L3b), then ported unchanged by AS6d; (9) the goal-change boundary: the device timestamp of AS1b, with the dated `target_history` entries as the fallback after a restore until AS6d syncs it; (10) the burn fact reuses the formula's one exported kcal-per-kg constant; (11) a round-trip test: set → push → restore → clear → restore; how an accept is pushed before a restore can overwrite it; the recorded tester-only risk that a pre-AS4a build pushes uncorrected calories which a later restore does not recompute; (12) the N2 flip waits on OI-281's device check (G17).
`revert` skips N3 and N4: they store nothing it could restore, and TURN OFF on the Diet Plan screen is their way back.
Flag: `enable_burn_correction`, retired by `docs/plans/flip-calorie-cards.md`. Requires: AS3a (on for everyone); AS1a, AS1b to AS1b3 and AS3b merged.

### AS4b — Hydration, and the diet plan from the user's foods (N3, N4)
Scope: the hydration fact and its bounded daily movement of the water target; N3 and N4 in the curated generator only (OI-508's legacy generator is not extended), by name matching (an unmatched food is not used).
The plan must: check OI-329, OI-280 (water entries) and OI-651 (diet strategy) for overlap; keep the seed stable per day.
Flags: `enable_learned_diet_plan` (retired with the flip of the suggestions; the water target is live, without a flag: the founder set its numbers on 2026-12-23). Requires: AS3a (on for everyone) for N3 and N4.

### AS5a — Next weight on the Train screen
Scope: a pure next-load function extracted from the resolver's graded rule, used by the Train screen in every phase; the resolver's own phase guard unchanged; the progression-rate fact.
The plan must: check OI-188 (returning-user deload) for overlap.
Flag: `enable_learned_next_load` (retired with its flip, `docs/plans/flip-learned-try.md`). Requires: nothing.

### AS5b — Preferences over full history; T1, T2
Scope: T1 and T2. (Amended 2026-12-22: "the analyzer windows read full history and session changes" moved to AS5c. Its only effect is T4's retire signal, and decision 12 lets nothing but the next weight and the water target apply without a tap. `weakMuscles` stays at 84 days: a weak point is about now.)
Flag: none of its own. Requires: AS3a (on for everyone); AS3b merged (an accept is stored by the decision log); T2 was thought to need OI-721; it does not (AS5b-3, 2026-12-23).

### AS5c — Volume step and the swap card (T3, T4)
Scope: T3 inside `resolveDeltas`, "one set fewer" only (founder 2026-12-23: "one set more" is dropped. The app already adds a set for a recovered user whose lifts hold, and for a stalled lift; the card would have asked nearly every steady user without check-ins, not knowing whether they recover. It may come back if real users ask); T4's retire signal: swaps made inside a workout, read from the session changes, raise a card, and only an accepted card moves the lift to the back of its slot (draft rule and two review rounds: `docs/plans/athlete-state-as5c-retire-signal.md`); a swap the coach makes keeps today's 84-day rule.
**Favouring the lifts the user progresses on is dropped** (founder, 2026-12-23, before any code). Measured with the real progress rule: 93% of the lifts that read `up` stay in the next phase without a card, and 13% of the cards would name a lift the next phase drops; a lift that variety takes out is in the plan too briefly to read as progress (`docs/plans/athlete-state-as5c3-keep-lifts.md`). `plan_generator.dart` is therefore not edited.
Flag: `enable_learned_volume_step` (retired with the flip of the suggestions; T4 has none of its own). Requires: AS3a (on for everyone); AS3b merged.

### AS7 — The reminder at the usual training time (R1)
Scope (decisions 18, 21): for a user with `preferred_workout_time`, the workout reminder is sent 30 minutes before that time on a planned day with no log, with new "time to train" copy (psychology pass, Wardroom soul), and the 21:00 push is not sent to that user that day; a user without the field keeps the 21:00 nudge unchanged. R1 proposes filling the field from the learned usual hour (`usualTrainingHour`, AS1c1; none under 3 readable completion hours).
The plan must settle: (1) its own atomic per-user, per-IST-day send record claimed in the pick RPC (`proactive_dedup` cannot guarantee it, G10), and the exact promise: "no 21:00 `workout_window` push on a day the early reminder was sent"; it does not change `streak-guardian`; (2) the midnight rule for times within 30 minutes after 00:00 IST; (3) the field is a wall-clock time read as IST, parsed in both stored formats; (4) that a user with the field set who is not reminded early (for example, the field set after the sweep) gets the 21:00 nudge; (5) the new pg_cron schedule and pick RPC as a migration, read against the live `cron.job` command, with the cron registry row, `_shared/cron_telemetry.ts`, `notification_prefs`, a skip when a quarter has no users; (6) OI-502 for overlap.
Flag: a server code constant `false` plus an env kill switch (OFF = the single 21:00 run). Requires: nothing in code.

### AS6a — The coach sees the athlete state
Scope: a compact `athlete_state` block in the snapshot and a Captain Manual passage behind its own `DISABLE_*` switch.
The plan must settle: a hard size; membership of `trimKeepKeys` and of the client trim order; a golden snapshot at the kept limit proving the block survives; which existing keys it replaces if there is no room, each with its manual text and parity tests named; absence when the flag is off or no fact has its bar (byte-identical prompts); injuries read from the profile, not `coach_memory` (OI-667); the October weekly-report prompt pin, because the manual is shared.
Flag: the server switch only; `enable_coach_athlete_state` went with `docs/plans/flip-coach-reads-log.md`. Requires: AS2 (on for everyone).
**Built 2026-12-24, plan `docs/plans/athlete-state-as6a-coach-reads-log.md`; on since `docs/plans/flip-coach-reads-log.md`.** The key is `captains_log`, not `athlete_state`: the entries' own titles and sentences. Four kinds, added after every trim and only as far as there is room, so it is not a kept key, no existing key gives way and the second half of criterion 10 does not apply; the first half holds by construction, because the sentences are the screen's.

### AS6b — The coach shows the card; memory; weekly comparison
**The memory half (2026-12-24, one branch, OI-738).** AS6b-2a (plan `docs/plans/athlete-state-as6b2a-chat-archive.md`, always on): the nightly job deletes only what it has kept, and keeps it once. AS6b-2b (plan `docs/plans/athlete-state-as6b2b-summary-carries-on.md`, on with the deploy of `docs/plans/flip-coach-server.md`): the summary carries on from the last one.
Scope (decision 29): a read-only coach tool that opens a device-computed card; a cumulative `rolling-context` summary; the weekly report's comparison with earlier weeks.
Flag: none of its own for the memory and the report since `docs/plans/flip-coach-server.md` (both constants are deleted; each half is live from the deploy of its function); the coach's two texts have an env kill switch each. Requires: AS3a (on for everyone).
**In four landings (2026-12-24).** **AS6b-1** (plan `docs/plans/athlete-state-as6b1-open-suggestion.md`, on since `docs/plans/flip-coach-reads-log.md`): the coach knows the open suggestion of Home and names the place; no tool, because a tool helps only when the model remembers to call it, while a key in the request is always read; its switch was the key in the request (`enable_coach_athlete_state`, gone since `docs/plans/flip-coach-reads-log.md`), with the env kill switch `DISABLE_COACH_OPEN_SUGGESTION_RULE` and no server constant. **AS6b-1b** (plan `docs/plans/athlete-state-as6b1b-card-under-reply.md`, on with it): the same card under the reply that says where it is; found by that fixed sentence and the suggestion the request carried, not by a tag or a tool. **AS6b-2a / 2b**: the nightly summary loses no words and stores no message twice; then it carries on from the last one. **AS6b-3** (plan `docs/plans/athlete-state-as6b3-week-before.md`, on with the deploy of `docs/plans/flip-coach-server.md`): planned sessions and average protein of the weekly report beside the same number for the 7 days before.

### AS6c, AS6d, AS6e — The written Progress Review (October L3, re-scoped per §9)
AS6c: the `progress_reviews` table, the `progress-review` Edge Function and the findings contract. AS6d: the safety ports and the sync half of OI-306. AS6e: the client screen and card, and the free unlock of §4.
The plans must settle: the trust model of §9; the reservation's reserve, complete or release steps (an outage never burns the free review, as designed in October); what "unlocked once" covers (proposal: the free proposals open at that review, actionable for 14 days); the server reads tier, goal, target and weigh-in count from the database, never from the request.
Flag: server constants (October L3.9); the app's `enable_progress_review` went with `docs/plans/flip-progress-review.md`. Requires: AS6d needs AS4a's approved thresholds; AS6e needs AS6c, AS6d and AS3a (on for everyone).

### AS6f — Predictions retirement
October L4-flip (the app: `docs/plans/retire-predictions-app.md`) and L4-server (open, OI-210: after most phones have that app version, the founder says when); OI-430 closes with the app's half. Requires: the Progress Review switched on. The app's half is a landing of its own right after it, into the same app version.

### AS8 — Cross-domain rules
Built from 2026-12-27 on, before the Android build (founder: they use the app themselves, so nothing waits for the launch). **AS8a** (plan `docs/plans/training-and-nutrition-rules.md`): a day of many steps raises the water target; a rule of the target, no card. **AS8b** (plan `docs/plans/slower-pace-card.md`, catalogue entry N7): a deficit with falling strength offers a slower pace; a card, and the correction stays what the logs say. Requires: the calorie cards (on) and the AS5 flags its rules read.

---

## Section 6 — Safety, edge cases and programme-level acceptance criteria

**Safety.** No calorie-lowering proposal for a user under 18, with no date of birth, underweight now or with an underweight target, losing faster than the chosen pace by a set margin (`rapid_loss`), or at the floor. The thresholds are the October L3.3 set; because AS4a needs them first, the AS4a plan proposes them with sources and the founder approves (OQ-L3b), and AS6d ports that same set to the server. Any such flag also makes the written review template-only.

**Edge cases every relevant landing plan must cover.** Sparse or bursty logging; only disciplined days logged; a reinstall (facts recompute from restored logs; decisions and the correction restore; T1 is raised again; session changes return only if synced); two devices with the same proposal open; an accept made offline; a lost event push or a lost profile push; a network failure or expired token on an outbox; account switch; a goal or target change mid-window; a future-dated or implausible weigh-in; maintain and gain goals; a user at the floor; a water override; a hold week, deload or streak freeze inside the training window; phase 1; a restored device with ghost meals (OI-281); a target-weight range (OI-688); IST midnight; flag OFF.

**Programme-level acceptance criteria** (each landing plan adds its own):
1. **Given** a landing's flag OFF, **when** any surface it touches is built, **then** the output is byte-identical to `main` before that landing.
2. **Given** AS1a's characterisation matrix, **when** the refactor lands, **then** every cell is unchanged and `grep` in `lib/` finds one caller of `calculateTargets`.
3. Every site listed in AS1b3's plan renders the sentence of the one function for the same inputs (a test that builds each).
4. **Given** a fact below its bar, **then** the screen shows "not enough data yet" and no proposal cites it.
5. **Given** `burn_correction_pct = p`, **then** the stored targets equal the derivation with the scaled `tdee`, are never below the floor, `|p|` never exceeds its cap, and after "back to the formula" the targets equal the formula's and stay so across a push and a restore.
6. **Given** the same proposal accepted on two devices, **then** the applied value is the accepted value once, not twice.
7. **Given** an accept, **then** exactly one outcome event exists at or after day 28. (Not built, the founder is asked to drop it: AS4a.)
8. **Given** a safety flag of this section, **then** no calorie-lowering proposal is raised.
9. **Given** a free user whose `free_lifetime` row exists, **then** the server refuses a further review after a reinstall and further proposals render locked.
10. **Given** the snapshot with its flag ON, **then** every number in the `athlete_state` block equals the screen's number for the same instant, and the block survives the trim at a full snapshot.
11. **Given** a user-set water override, **then** the water rule never changes the target; without one, the target stays inside 2000 to 5000 ml (founder, 2026-12-23; before: 2500 to 4000).
12. **Given** an early reminder sent to a user, **then** no 21:00 `workout_window` push is sent to that user that IST day.
13. **Given** AS2 merged, **then** neither dead widget file exists and a full-path `grep` for them over `lib/`, `test/`, `supabase/`, `docs/sot_registry.yaml`, the nested `CLAUDE.md` files and `docs/architecture/` finds nothing (historical records under `docs/diagnoses`, `docs/plans`, `docs/audit` and the specs are left as written).

---

## Section 7 — Open questions

| # | Question | Proposal |
|---|---|---|
| OQ-AS1 | Should session changes sync, so learned exercise preferences survive a reinstall? (A schema change with its own go.) | Yes; decided at the AS1c plan. **Answered YES by the founder 2026-12-20**: the store syncs (OI-718) |
| OQ-AS2 | Bars, correction caps, step sizes (Full / Gentle), the free unlock window | Each landing plan proposes with sources; founder approves |
| OQ-L3b | Safety thresholds (inherited from October) | Proposed and approved at the AS4a plan; ported at AS6d |
| OQ-L3c | Retention of stored reviews (inherited from October) | Decided at the AS6c plan |

## Section 8 — Points shown to the founder for confirmation (none blocks AS1a)

1. Decision 24's clarification: the burn correction value syncs with the profile, and the decision events sync in their own table.
2. Principle 2(b): the server may re-check a safety flag on input it received, by the same rule as the app.
3. Decision 23's reading: free users get loads from the Train-screen suggestion and nutrition from the one review.
4. The interim of AS1b: the Predictions text stays until AS6f; the pace sheet shows the chosen pace only (it has no per-option dates: G4 corrected 2026-12-19), and its line joins the one sentence in AS1b3.
5. N1's reading of decision 20: a calorie step from weight alone is offered only when weight has not moved toward the goal at all for 28 days, never when the user is moving but behind.
6. AS1a ships without an off switch, against the usual §4.6 pattern: a per-device switch on the calorie calculation could make two phones of one account disagree, and the change is proven to give identical numbers. Two narrowings were recorded when AS1a was planned (2026-12-19): the shared confidence type moved to AS1b, and "all five sites" is proven as described in AS1a item (2).
7. R1 (set the reminder to the usual training time) is offered to every user, free or PRO, so decision 21 reaches everyone.

---

## Section 9 — What changes in the October design

| October item | Now | Decision |
|---|---|---|
| §2 "must not touch `plan_generator.dart`, `plan_engine/**`" | That guardrail was the October initiative's. AS5 edits the plan engine; the generator file only as AS5c enumerates. | 29 (the training loop); 22 (the generator) |
| §2 "`weekly-report` behaviour is unchanged" | AS6b adds the comparison with earlier weeks. | 29 |
| §2 "ADR-0012: every new tool is read-only" | Unchanged for tools. The burn correction is a new derivation input set by the user's accept, with an ADR change in AS4a. | 12, 16, 24 |
| L3.1 athlete state as pure TS on the server over an `athlete_state_rows()` RPC | **Withdrawn.** The state is the Dart module of §3. No RPC, no `_shared/athlete_state/`. In L3.6's flow the "RPC → state" steps are removed. | 11 |
| L3.2, L3.4, L3.5, L3.6, L3.7, L3.9, L3.10 | **Kept**, in AS6c and AS6e, with these changes. The device builds the findings and sends them; they are untrusted input: capped (10000 chars, 20 findings), `code` and `kind` from closed enums, values typed, exercise names sanitised as designed. The device decides `insufficient_data` before calling (nothing is reserved); the server refuses an empty list. The model still never writes a number; the validator pins its text to the sent values. The stored review records that its numbers came from the device. | 11 |
| L3.3 safety flags | **Kept.** The device computes all flags. The server recomputes `rapid_loss` from synced weigh-ins with the existing `_shared/weight_change.ts`, and the age and underweight flags from `user_profile` through ports AS6d writes and pins by fixture (none exist today, G16). Any server flag, or a disagreement, means template-only. `very_low_intake` stays device-only and advisory. **Built in AS6d-1 (2026-12-24)**, `rapid_loss` over a port of the app's trend (`_shared/weight_trend.ts`), not over `weight_change.ts`, which gives a change and no rate. | 11 as read in principle 2(b) (§8 point 2) |
| L3.8 `getAthleteState` tool; October decision 8's "`getAthleteState` free" | **Replaced** by the snapshot block (AS6a), sent for free and PRO users alike. | 13, 25 |
| L3.11 OI-306 | Its device half moves to AS1b2 (first planned inside AS1b); its sync half stays with the review (AS6d). | — |
| L4-build: a TS forecast function plus a Dart twin; `projectGoalDate` kept as a separately labelled plan projection | One Dart function (AS1b). A TS port only if a server function must state the forecast itself. The plan date appears only inside the one sentence. | 20 |
| L4-flip, L4-server | Unchanged, in AS6f. | October 1, 9 |
| `progress_reviews` migration gate on OI-310 | OI-310's code half gates every migration here that stores health-derived data (§5). | October 10 |

**Rule 25 rows** each landing adds to `docs/architecture/coach-one-rule.md`: a server surface that relays device-computed numbers gets a `test:` row citing the parity test that builds both sides (criterion 10 for the snapshot block; its equivalent for the review); each server-recomputed safety rule is `pinned`; `own:` is used only for a number the server itself states, citing `docs/architecture/athlete-state.md`. If the coach ever states "good logging days" from the server's own day builder (G5), that rule needs a port or a row.

---

## Section 10 — Board mapping

| Landings | OIs |
|---|---|
| AS1a | new |
| AS1b | OI-703 (the rules). Split in four on 2026-12-19: AS1b2 = OI-306 (device half), AS1b3 = OI-711 (the screens), AS1b4 = OI-712 (logging-day and food facts). OI-210 (the forecast build: the rules in AS1b, the screens in AS1b3). OI-688 checked: a typed-range question, no input of the forecast |
| AS1c | OI-704 (the hour, AS1c1), OI-719 (the pattern), OI-717 (the store), OI-718 (its sync); OI-397 (its inventory gained `workout_repository.dart:897`, fixed by AS1c1; its stale "Blocked on OI-390" corrected) |
| AS2 | OI-299 (device half; its "Fix" text reworded from the withdrawn TS module; its L3-BOUNDS note is met by reading measurements through `HealthReadService`); OI-304 |
| AS3a, AS3b | new |
| AS4a, AS4b | new; OI-281 (the N2 flip waits on its device check); OI-508 untouched; check OI-329, OI-280, OI-651 |
| AS5a to AS5c | new; check OI-188, OI-487 |
| AS7 | new; check OI-502 |
| AS6a to AS6f | OI-299 (coach half), OI-300, OI-306 (sync half), OI-210 (flip, server), OI-430; OI-365 and OI-667 respected; OI-346 noted for the policy gate |
| AS8 | new |

Every landing plan prepends `docs/agent_brief_preamble.md` to subagent briefs, names its lenses, and runs the full gate loop before a review round that has a diff (§4.12.8). The landing that introduces a term appends it to `docs/naming_conventions.md` with the near-collisions noted in **Terms**.

---

## Section 11 — Review log

**Round 1 → v2.** A-1, B-1 (the weekly limit is input-side): formula order stated (G2). B-2 (a cleared correction never syncs): explicit 0 and a round-trip test. B-3 (fixed offset goes stale): a percentage. B-4 (decision log conflicts): event model. B-5, C-2c, C-7a, C-10 (ledger, gate): one server ledger; free column. B-6, A-8, A-9 (client-sent findings): trust model. B-7 (snapshot cap): kept key, size, test. B-8, A-6 (completion write): separate store. B-9, A-10 (assembly differences): matrix first. B-10: OI-281 dependency. A-2 (wordings): G4. A-3, C-9 (reminder facts): G10. A-4, A-5: G5, G6. A-7, C-2a: decision 28. C-1: sources. C-3, C-4: §9, AS5c. C-5: rule 25 rows. C-6, C-7: flags, migrations with consumers. C-8: landings split. C-11 to C-13: terms, overlaps, template.

**Round 2 → v3.**

| Finding(s) | Disposition in v3 |
|---|---|
| Structure: a second round of material findings | §4.12.1 applied: mechanisms moved out of the umbrella into "the plan must settle" lists; AS3 and the review landing split further (C-13). |
| B2-1, B2-2, B2-3, B2-12 (decision log: non-idempotent steps, clock order, marker rules, outbox scope) | AS3b items 1 to 7; the "applied marker" column in §4; criterion 6. |
| B2-4 (N1 ratchet; free users without a reversal) | AS4a items 5 to 7; principle 9. |
| B2-5, A-8 (macros, the stored pack, the floor, the −100 offset, `tdee` readers, the upload map, the restore gap) | G2; AS4a items 1 to 4 and 11. |
| A-3 (stale lines; the pace clamp never binds) | G2 corrected; the claim that a clamp limits the correction is removed; the correction's own caps are the limit. |
| B2-6, C-5, C-6 (a per-device flag on target assembly; flag dependency; deleting one of five kept paths) | AS1a is a no-flag, behaviour-preserving refactor; "Requires" lines per landing; principle 6. |
| A-4 (body-fat difference between sites) | G1. |
| B2-7, A-6 (the row diff cannot work) | G8; AS1c stores the two lists at the save step. |
| A-5 (`preferred_training_days` never syncs) | G11; T1's marker and restore rule in §4. |
| B2-8, A-1, A-7, C-9, C-18 (reminder: dedup, midnight, formats, semantics, placement) | G10; AS7 rewritten with its own send record and a narrowed promise (criterion 12); placed before AS6a; the 30-minute offset sourced in decision 18. |
| B2-9 (pinned forecast rules) | G4; AS1b items 1 and 2. |
| B2-10 (kept-set room; a second weight-change number) | G3; AS1b item 5; AS6a. |
| B2-11 (`_highValueFeatures`; reserve and release; "unlocked once"; server-read fields) | G15; AS3b item 8; the review landings' list. |
| A-2 (deletion citations) | G14; AS2; criterion 13. |
| A-9 (October status line; L3.6 residue) | The October header is corrected in the same commit; §9. |
| A-10 (trajectory text, label format, day-builder twin, slot rule) | G4, G5; §3; §9 rule 25 note. |
| C-1 (decision 23 vs the catalogue) | Decision 23 reworded to the founder's words with this design's reading; §8 point 3. |
| C-2, C-7, C-8 (uncited scope and wrong decision numbers) | Decision 29 with its honest source key; §9 citations corrected; §8. |
| C-3 (generator hunks) | AS5c. |
| C-4, C-10, C-20 (facts with no owner; hydration; the Home card's source) | "Built in" column of §3; the hydration fact; AS2's card defined. |
| C-11 (flag polarity; ship-dark claims) | `enable_*` everywhere (G11 precedent); principle 6. |
| C-12 (rule 25 row types) | §9. |
| C-14 (decision 24 widened; unquoted sources) | The source key; §8 point 1. |
| C-15 (OI-306 order) | Device half in AS1b2. |
| C-16, C-19 (board corrections; overlaps; naming near-collisions; the per-date key mechanism) | §10; Terms; AS1c. |
| C-17 (criteria coverage; vague words) | Criteria 3, 6, 7, 8, 13 added; bars are numbers or OQ-AS2; landing plans own their detailed criteria. |

**Round 3 (confirmation) → v3.1.** No P0. Every round-2 disposition checked was found in the text; all 17 named hazards have an owner.

| Finding(s) | Disposition in v3.1 |
|---|---|
| A-1 (two cited plan-engine flags were deleted) | G11 and AS5a cite the live precedent; principle 6 bars a per-device flag from gating a synced value. |
| A-2 (`morning-alert` is not PRO-only) | G10. |
| A-3, A-8 (more readers of stored `tdee`; the private 7700 constant) | G2; §3; AS4a item 10. |
| A-4, B-12 (deletion citations; criterion 13's scope; "nine steps"; the October cross-reference) | G14; criterion 13; decision 29; the October header now says §9. |
| A-6, B-8 (missing Requires lines) | AS3a, AS4a, AS5c, AS6c to AS6f, AS8. |
| A-7, B-7 (flag polarity on the server) | Principle 6; AS7. |
| A-9 (per-slot favourites vs the day builder) | G5; AS1b item 7 (now AS1b4). |
| B-1 (thresholds needed before the landing that fixed them) | §6; OQ-L3b; AS4a item 8; AS6d Requires. |
| B-2 (proposals outside the closed catalogue) | N5 and N6 rows. |
| B-3 (N1 against decision 20) | Principle 5; AS4a item 6; §8 point 5. |
| B-4 (the ask and the bar disagreed) | §3: 3 good days a week for 4 weeks. |
| B-5 (the free unlock in two landings) | §4 tiers. |
| B-6 (R1 narrower than decision 21) | R1 ungated; §8 point 7. |
| B-9, B-10, B-11 (goal change mid-window; second completion; the training-pattern functions) | AS3b item 9; AS4a item 9; AS1c scope and items 2, 3. |
| B-13 (AS1a and §4.6) | The deviation is recorded in AS1a and §8 point 6; the matrix pins call-site gating. |
| B-14 (the generator hunk check had no mechanism) | AS5c. |
| B-15 ("don't suggest this" unrecorded) | Decision 17 now carries the three reasons shown to the founder on 2026-12-19. |
