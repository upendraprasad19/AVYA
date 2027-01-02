---
reviewed_at: 2026-12-24T22:46:42+05:30
staged_against: a18c3a5d69e59bbd7951f408df987a4076bc0008
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [doc_vs_code, guard_without_its_mirror, silent_reader_of_moved_text, test_power, writer_reader_drift]
findings_count: 10
verdict: accepted
---

# Code Review - nutrition-rules-by-topic (pull request 651, head a18c3a5d6)

Summary: no P0, no P1. The move is clean: for each of the three folders every non-empty old line of `CLAUDE.md` (origin/main) is, with its multiplicity, in the new `CLAUDE.md` or in a topic file; the only
old line gone is each file's `updated:` date, and the only new lines are frontmatter, headings, table heads (duplicated per topic) and the index. 22 of the moved rules or claim groups I read against code
are true today. What I found: the new index check can stay green with a moved name missing from the index (P2), two of the new general-only reasons are not exact, nine carried-over rules or pointers are false
today (all pre-existing, listed so they get fixed or ledgered), and a few bookkeeping items in the ledger, OI-742 and the plan.

## Finding 1 - P2 - test_power
- **file:line:** test/scripts/rule_topic_files_test.dart:194-201 (the new bullet / paragraph loop), 187-192 (the row loop it copies)
- **claim:** "the index names every row, bullet and bold paragraph of every topic" is weaker than the plan (docs/plans/shorter-feature-rules.md, check 4) says. (a) `f.claudeMd.contains(name)` is a substring search over the WHOLE `CLAUDE.md`, not over the "Rules by topic" index or the topic's own row. Twelve moved names also occur elsewhere in their folder's `CLAUDE.md`, mostly as part of a test file name or a sentence, so deleting the name from the index leaves the test green: `coach_interactions` (`coach_interactions_writer_to_reader_test.dart` at ai_coach/CLAUDE.md:92), `coach_derived_completion` and `coach_swap_workout_days` and `coach_completion_tile_request` (ai_coach/CLAUDE.md:16, 23, 61, 87), `coach_chat_cleared_at`, `coach_media_consent`, `chat_media_signed_url`, `ai_snapshot_building`, `bodyweight_trend_nudge`, `weight_logs` (home/CLAUDE.md:51), `food_text_analysis` (nutrition/CLAUDE.md:67), `log_food_sheet.dart` (nutrition/CLAUDE.md:20). (b) A bullet that has neither a bold start nor a backticked name is skipped without a word: `home/.claude/rules/workout.md:10` ("- Calendar day detail sheet also shows ...") is such a line today (it is in the index only because the row carries its words). (c) The direction index to topic is only checked for the topic FILE names (line 224); a concept name left in an index row after its rule is removed is never flagged (today none: I split every row item and found each in its topic, except one split artefact in diet-strategy.md). The new fixture (`a paragraph that the index does not name`, line 318) has no case for (a), (b) or (c).
- **verification:** python port of the test's own regexes over the real tree (scratchpad `cov.py`, `cov3.py`, `cov4.py`): all 154 checked names are found in their own row today (so no live miss), 12 survive deleting their own row, 1 line is skipped. The real test is green (21 tests, 2 s). I did not run the 12 mutants in the real test (the worktree is not to be broken and a repository copy needs the whole package); the port uses the same regexes and `contains`, so I count it as a measured, not a run, result.
- **suggested-fix:** search only the index section (from `## Rules by topic` to the next `## `), or better the row of that topic, and add fixtures: a name that also occurs in a test file name elsewhere in `CLAUDE.md`; a bullet without a name (fail, or list it); an index item no topic has.
- **status:** fixed: the check reads the topic's own index row, a bullet without a code name is checked by its first words, two fixtures; two names removed from their rows on the real tree turned it red. An index item no topic has stays unchecked (harmless: it points at a topic that loads)

## Finding 2 - P3 - doc_vs_code (the new general-only reasons)
- **file:line:** test/scripts/rule_topic_files_test.dart:34-55 (`_generalOnly`, the three new folders)
- **claim:** I checked each of the 17 new entries: no rule of the folder names any of them (grep of the file name and its first three classes over CLAUDE.md and the topics: no hit), and the "looks only" files (`quick_action_button`, `quote_card`, `context_chip`, `macro_bar`, `calorie_ring_painter`, `status_pill`'s sibling widgets) read no provider and write nothing. Two reasons are not exact. `screens/ai_coach/status_pill.dart` is called "looks only" but holds the purchase-mode rule of ADR-0022: `showsUpgradeAffordance()` decides between the gold UPGRADE pill and a grey "PRO" outline with no arrow and a Semantics label (status_pill.dart:60-103), and the tap opens the paywall (line 48). No topic or `CLAUDE.md` row mentions it, so a change there loads no rule and nothing says the grey variant is a rule. `widgets/compass_tools_sheet.dart` ("no topic rule names it") is the launcher of the forms that goals.md and workouts.md govern (`/SWITCH`, `/SCHEDULE`, `/LOG`, `/INJURY`, `/HISTORY`: lines 59-71); it is imported only by `compass_form_sheet.dart` (a goals file) and by `screen.dart` / `input_bar.dart` (chat, measurements). A command added or renamed there loads neither topic. Not wrong today, but the reason overstates.
- **verification:** `sed` of both files, `grep -rn "CompassToolsSheet\|status_pill" lib`, grep of the rule files.
- **suggested-fix:** change the reasons to "purchase-mode look, ADR-0022" and "launcher of the compass forms"; or add both files to the `paths:` of `goals.md` (and the pill to `chat.md`) so they load a rule.
- **status:** fixed: both reasons rewritten

## Finding 3 - P3 - doc_vs_code (pre-existing, carried over)
- **file:line:** lib/features/ai_coach/.claude/rules/chat.md:25 (was CLAUDE.md on origin/main); also docs/architecture/functionality-flow.md:244 (COACH-02)
- **claim:** the `coach_interactions` writer is named `ai_coach_repository.dart` `appendInteraction`, and the reader "chat thread renderer in `ai_coach_screen.dart`". `appendInteraction` exists nowhere in `lib/` or `test/`; the writer is `saveInteraction` (`lib/features/ai_coach/repositories/ai_coach_repository.dart:71`, a facade over `CoachInteractionRepository.saveInteraction`, coach_interaction_repository.dart:81). `ai_coach_screen.dart` does not exist; the screen is `screens/ai_coach/screen.dart` (the topic's own `paths:` list says so). A session that greps the writer from the rule finds nothing.
- **verification:** `grep -rn "appendInteraction" lib test docs/sot_registry.yaml` (only the rule and functionality-flow.md); `ls lib/features/ai_coach/screens/ai_coach`.
- **suggested-fix:** `saveInteraction`, `screens/ai_coach/screen.dart` in both places (a word change in a moved row: say so in the plan, as the services PR did for `setPro`).
- **status:** fixed: `saveInteraction`, `screens/ai_coach/chat_area.dart` (it draws the bubbles), also in COACH-02

## Finding 4 - P3 - doc_vs_code (pre-existing, carried over)
- **file:line:** lib/features/ai_coach/CLAUDE.md:77-79 and :86
- **claim:** the "new tool" checklist says step 3 "fire-and-forget `unawaited(syncDomain())`" and step 4 "return a structured `ToolResult`". Neither name exists in `lib/` or `supabase/functions`: the dispatcher returns `ToolExecutionResult` (tool_dispatcher.dart:328, 381, 669) and syncs with `unawaited(SyncService.instance.syncNutritionData())` / `syncWorkoutData()` (lines 262, 265). Line 86: "Canonical patterns: `scan_meal_section.dart`, `food_search_sheet.dart`": `food_search_sheet.dart` does not exist (nutrition has `diet_plan_food_search_sheet.dart` and `log_food_modes/search_mode_body.dart`). Both are in the part that STAYS in `CLAUDE.md`, so they load on every edit in the folder.
- **verification:** `grep -rn "ToolResult\|syncDomain" lib supabase/functions` (none); `ls lib/features/nutrition/widgets | grep search`.
- **suggested-fix:** name `ToolExecutionResult`, the two `SyncService` calls and `search_mode_body.dart`.
- **status:** fixed, also in COACH-05

## Finding 5 - P3 - doc_vs_code (pre-existing, carried over)
- **file:line:** lib/features/home/CLAUDE.md:24-25, 62, 69
- **claim:** the "Pieces" list names `weekly_calendar_strip` (the file is `weekly_calendar.dart`), `nutrition_snapshot` (no such widget; `nutrition_ring.dart` / `recent_food_logs.dart`), `step_counter` (no widget of that name in `lib/features/home/widgets`), `plan_expired_card` (lives in `lib/features/train/widgets/plan_expired_card.dart`), `homeNutritionProvider` (no such provider: line 25 and the day-rollover row at line 62; the rollover invalidates `nutritionSummaryProvider`, day_rollover_service.dart:402) and `streakWarningEligibilityNotifier` (class `StreakWarningEligibilityNotifier`, provider `streakWarningEligibilityProvider`, home_provider.dart:402, 455). Line 69: "`_doRolloverWithRef`'s 27-provider list": the method now holds 30 `ref.invalidate` calls (day_rollover_service.dart:386-488 and the three at 279-281 are another method), a stale count, not a rule.
- **verification:** `ls lib/features/home/widgets`; `grep -rn "homeNutrition" lib` (only the two doc lines); `awk 'NR>=300 && NR<=500' lib/core/services/day_rollover_service.dart | grep -c "ref.invalidate("` = 30.
- **suggested-fix:** correct the names; for the count write "see the method" instead of a number.
- **status:** fixed; the count is gone from the core services topic too

## Finding 6 - P3 - doc_vs_code (pre-existing, carried over)
- **file:line:** lib/features/nutrition/CLAUDE.md:20, 46, 53
- **claim:** line 20 describes the screen as "2-tab Log Food (AI text + Scan meal)"; the sheet has five modes (`enum LogFoodMode { ai, scan, cart, barcode, search }`, log_food_sheet.dart:16) and meals.md:31 of the same PR says "5 tabs". Line 46: reader "home `TodayMacrosCard`": no such class in `lib/`. Line 53: "`profile_screen._buildNutritionTargets`": the symbol is `_buildNutritionTargetsInner` (profile_content.dart:273, subscription_section.dart:257), not on `profile_screen`.
- **verification:** `grep -rn "TodayMacrosCard\|_buildNutritionTargets\b" lib`; `sed -n 16p lib/features/nutrition/widgets/log_food_sheet.dart`.
- **suggested-fix:** "5-mode Log Food sheet", `NutritionSummaryNotifier` / the real card, `_buildNutritionTargetsInner`.
- **status:** fixed; `_buildProjectionSubtitle` was also gone, now `_projectionLine`

## Finding 7 - P3 - doc_vs_code (pre-existing, imprecise)
- **file:line:** lib/features/nutrition/.claude/rules/ai-logging.md:14
- **claim:** "`scan_meal` ... server cap combined with cart_auditor: free 4/day, PRO 20/day since migration 153". True as the combined server ceiling (`FREE_VISION_DAILY_CAP = 4`, `PRO_VISION_DAILY_CAP = 20`, ai_limits.ts:26-27), but the numbers the app shows and stops at, and the coach states (OI-593), are per feature: scan 3 / 10 and cart 1 / 10 (`AppConstants.freeScanMealPerDay` 3, `proScanMealPerDay` 10, `freeCartAuditorPerDay` 1, `proCartAuditorPerDay` 10; ai_limits.ts:36-39). A session that writes limit copy from this line puts 4 / 20 on the scan screen. CLAUDE.md rule 25 (coach and app one rule) names exactly this pair.
- **verification:** `sed -n 18,40p supabase/functions/_shared/ai_limits.ts`; `grep -n "PerDay" lib/core/constants/app_constants.dart`.
- **suggested-fix:** one sentence: "the app's own per-feature numbers are 3 / 10 (scan) and 1 / 10 (cart); 4 / 20 is the shared ceiling".
- **status:** fixed: per-feature numbers added

## Finding 8 - P3 - silent_reader_of_moved_text
- **file:line:** test/contracts/graduation_stats_provider_field_test.dart:16, test/contracts/food_type_no_workout_reader_test.dart:5, docs/architecture/functions-detail.md:66, docs/architecture/ai.md:46 and 243, lib/features/home/CLAUDE.md:81 / nutrition:65 / ai_coach:101 ("See also" pointers)
- **claim:** nothing reads the moved text by content (no test, script, skill, hook or yaml parses these three files; the budget list and its pinned test read the name and size only; Gate 26 passes on the real tree over 54 files, Gate 40 on the ledger, Gate 44 and the deferral sweep pass). A few comments and docs still say "see `lib/features/<folder>/CLAUDE.md`" for text that is now in a topic: the PR rule of Home (`graduation_stats...:16`, now `records.md`), the food-type rule ("stated in `lib/features/nutrition/CLAUDE.md`", now `diet-strategy.md`), `coach_swap_workout_days` ("`lib/features/ai_coach/CLAUDE.md` `coach_swap_workout_days`", now `workouts.md`). They still land, because the index names the concept, but not from the sentence. The comments at `chat_bubble.dart:84, 554` and `screen.dart:159` point at the common-pitfalls table that STAYED in `CLAUDE.md`: those are still true. `docs/architecture/hooks.md:872-874` is the "Original text" copy of the old root table (history, left alone on purpose).
- **verification:** `grep -rnE "features/(nutrition|ai_coach|home)/CLAUDE\.md" test scripts .claude docs lib supabase`; then each hit against the new file layout.
- **suggested-fix:** change the three comments and the three doc lines to "the topic named in the index of ..."; or accept and say so (nothing reads them).
- **status:** fixed in part: the two test comments and ai.md:46 name the topic; the other pointers land through the index

## Finding 9 - P3 - bookkeeping (ledger, OI-742, record)
- **file:line:** docs/audit/shorter-feature-rules.closure.yaml:14-28, docs/audit/open_issues.md:8078-8081 (OI-742), docs/plans/shorter-feature-rules.md:99-100
- **claim:** (a) the ledger's three `closed_in_commit` entries carry `commit: "nutrition-rules-by-topic (branch of the features pull request)"`, a branch name, not a commit: Gate 40 passes (it is a string) but the branch is deleted when the worktree is retired, so the entry points at nothing; the services entry carries `af7ee1143`, the merge commit of 649, which is right. Put the merge commit of 651 in a follow-up line, or the final head. (b) OI-742 still says, in "Sooner than it looks", that `lib/core/services/CLAUDE.md` "stands at +41.5% over its recorded size (70,971 bytes) ... 6 KB away": false since 649 (the file is 22,102 bytes and its baseline is 22,102). (c) OI-742 "Done" lists `nutrition`, `ai_coach`, `home` while 651 is still open; the ledger marks them `closed_in_commit` before the merge: true only once 651 lands. (d) The record `docs/plan-reviews/nutrition-rules-by-topic.md` (`review_rounds: 2`, `bpass: accepted`, `bpass_review:`) is not in the diff; the plan (line 99-100) says it is made, CI demands it at the merge (`check_plan_review_record_exists.dart`). (e) The ledger numbers check out: migrations 32,895, auth 27,888 (16 code files), onboarding 25,383 (13), wardroom 13,637, admin 10,318, lib 5,831 bytes; PRs 635, 643, 648 are open and each edits exactly the file the ledger says (`gh pr view`); `validate_audit_closure.dart` PASS; `closed_count: 14` equals the entries.
- **verification:** `wc -c`, `find ... | wc -l`, `gh pr view 635 643 648 651 --json files`, `dart run scripts/validate_audit_closure.dart docs/audit/shorter-feature-rules.closure.yaml`.
- **suggested-fix:** rewrite (b) in the OI as a past-tense line; fix `commit:` at merge time; make sure the record file lands before `land_pr`.
- **status:** fixed: OI-742 rewritten, record added; the ledger keeps the branch name until the next pull request of the plan edits it

## Finding 10 - P3 - blast_radius_mismatch (accepted in the plan, measured here)
- **file:line:** docs/plans/shorter-feature-rules.md:79-87 (the table of bytes), backups/context_artifact_sizes.json
- **claim:** the plan's numbers are right (I recomputed: `nutrition` median 29,775 and largest 86,241 for `providers/nutrition_provider.dart` with all 7 topics; `ai_coach` 28,240 and 74,285 for `ai_coach_provider.dart`; `home` 13,695 and 47,770 for `home_provider.dart`). They also say the hubs now load MORE than the whole old file (86,241 vs 78,314; 74,285 vs 67,177; 47,770 vs 42,688: the index and the duplicated headings, about 8 KB, 7 KB and 5 KB). The budget gate tracks only the three `CLAUDE.md` files (now 9.9 / 15.1 / 9.8 KB, so +50% is a long way off) and the test bounds each topic at 25,000; nothing watches the hub load, as in the services pull request (its finding 3, accepted). The `ai_coach` baseline was 51,175 against a real 67,177 before the move (a 31% gap hidden from the gate); now exact (15,148).
- **verification:** scratchpad `load.py` over the `paths:` lists and `wc -c`; `dart run scripts/check_context_artifact_budget.dart` PASS (4 soft warnings, none of these files).
- **suggested-fix:** none beyond the plan's statement; if wanted, one number "largest loaded size of any code file" in the test per folder.
- **status:** accepted: stated in the plan

## What was clean (no finding)
- Move, all three folders: every non-empty old line is in the new `CLAUDE.md` or in exactly the topic files, same multiplicity (script `mv.py`: the only old line without a counterpart is `updated:`); new lines are headings and table heads only. `lib/core/services/CLAUDE.md` gained one sentence (+121 bytes, baseline 22,102 is exact).
- Index: every table row, bullet and bold paragraph of every topic is named in its own topic's row (154 names, none only in another row); the topic list in each index matches the files both ways (the test and my script).
- Rules read against code, all true today: water glass 375 ml (hydration_card.dart:109), training-day +500 ml (`WaterTargetService.trainingDayMl`), floor 2500 / ceiling 5000, `waterGoalMetProvider` read by Home and Profile; food-text cap 10 free / 200 PRO (migration 129:196, `freeAiTextLogsPerDay` 10), `trg_food_text_rate_limit` (026), chat 7 / 20 (`FREE_CHAT_DAILY_CAP`), `refund_quota` 3 refunds per IST day (153), `capCoachHistory` 16 / 2000 / 12000 (tool-loop.ts:308-310), migrations 177 and 178 exist, `pauseFor` 5 s / `listenFor` 60 s (speech_input_service.dart:98-99), `CoachActionLog` 3 entries / 1,200 chars / 24 h, snapshot `keptSetLimit` 7500, `kQueuedVariantMaxLength` 160, the six `kToolDoneListKey` types, `kDietStrategyDefaultOn = true`, `F0823` / `F0831`, migration 180, adult 18 (`kSupplementsMinAgeYears`), fallback targets 2400 / 184 / 280 / 80, streak warning `[18, 23]` and +3 h (training_hour.dart:75-101), referral resume throttle 6 h, expiry banner amber under 7 days, freeze cap 3 / 1, weight range chips All/1Y/6M/3M/1M/1W, `PrSeeAll`, `weekIndexOfDateKey`, `TargetHistoryService.boxKey`, the five Log Food modes. Every `disable_*` / `enable_*` name in the three folders exists in `lib/`, `supabase/functions` or a migration (30 names); every `AppConstants.x` exists; every test path named in a topic exists except `streak_warning_banner_threshold_test.dart`, which the text itself says never existed.
- Script and test edits: `kTrackedArtifacts` and the pinned list agree (run: 21 tests green, including `context_artifact_tracked_list_test`); the baseline bytes are exact for all four tracked files; the roster assertion `containsAll(_generalOnly.keys)` now also protects the three new folders.
- Gates run on the head: Gate 26 (54 files), Gate 40, Gate 44, the deferral sweep: PASS. `.claude/skills/update-docs/references/path-mappings.md` matches the new layout.
- Plan: the table of median and largest loads is right; the caller of `tool_dispatcher.dart` loads `cards` as the plan says.

## What I did NOT check
- Claude Code's own loading of a nested `.claude/rules` file by `paths:` (literal files and `dir/**`) for these folders: no `InstructionsLoaded` log was read; the plan's item 3 is still open.
- The other roughly 120 moved rules (22 groups read in depth, a name / file / flag / constant scan over all of them); `diet-plan.md`, `custom-foods.md`, `workouts.md` (16 KB) and `weight.md` (14 KB) only by the scan and a few rows, not line by line.
- Finding 1 was measured with a port of the test's regexes, not by editing the real tree (the brief forbids it); the 12 survivors should be run by the coordinator, for example with `scripts/remote_mutants.sh`.
- No full suite or gate loop (CI green on the head is taken as given); only the two test files above and Gates 26, 40, 44 and the deferral sweep were run.
- That the topic `paths:` lists include every CALLER the rules govern (the plan says so by its own rule; the test cannot see it); code outside the folder (`water_target_service.dart` in `lib/core/services`, `daily_completion.dart` in profile) can never load a topic of these folders, as in the services review.
- `origin/main` movement after this head (a sentence added to one of the three old files by another session would be lost: the plan says the script runs again).

## Triage
Eight fixed, one fixed in part (8), one accepted (10); no P0 or P1. Each claimed false name was checked against the code before it was changed. Coordinator, 2026-12-24.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-24** - blast-radius account - 10 findings (0 P0, 0 P1, 1 P2, 9 P3); 0 false_alarm; tuning: when a test claims "the index names every X", measure which of the names also occur in the rest of the file (a substring over a whole file is not an index lookup) and which lines the name-finder skips; and when a pull request moves rules verbatim, list the false names it carries over (a names-versus-code scan of backticked identifiers finds them in minutes) so they are fixed or ledgered in the same pull request.
