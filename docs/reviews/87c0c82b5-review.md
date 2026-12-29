---
reviewed_at: 2026-12-28T12:23:24+05:30
staged_against: 87c0c82b5075588d0844bb2d94b3c19a1e730e2f
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, stale_documentation, carry_took_back_newer, function_exception_swallow]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal
---

# Code Review — 87c0c82b5 (retire-predictions-app, diff 1a438fb38..87c0c82b5)

No P0, no P1, no P2. Seven P3 findings. Every hunk under `lib/` belongs to the old Predictions; nothing newer on main was taken back (diff taken against 1a438fb38, which holds 859e20951 and the ai-proxy v167 records; every hunk read).

## Finding 1 — P3 — stale_documentation
- **file:line:** docs/sot_registry.yaml:12838 (and test/contracts/singleton_lifecycle_registry_test.dart:2, :18)
- **claim:** the change took `PredictionService` out of the singleton family and wrote "seven" in the description (registry :12816, the test's group comment :129), but the registry's `key_formula` still says "the eight singletons re-register", and the test header still says "the 8 wired singletons" / "the 8 named singletons".
- **verification:** `grep -n "eight singletons" docs/sot_registry.yaml` -> 12838; `sed -n 1,20p test/contracts/singleton_lifecycle_registry_test.dart`; the `wired` list holds 7 entries.
- **suggested-fix:** "seven" in the registry line; "7" in the two header lines of the test.
- **status:** fixed: seven in both places

## Finding 2 — P3 — stale_documentation
- **file:line:** docs/architecture/ai.md:165
- **claim:** "Applied on EVERY AI call (`chat`, `chatWithMedia`, `predict`, direct-HTTP fallbacks)": `predict` is deleted by this change (the same file's row at :111 was updated, this line was missed).
- **verification:** `grep -n "predict" docs/architecture/ai.md`; `grep -n "predict(" lib/core/services/ai_service.dart` -> none.
- **suggested-fix:** drop `predict` from the list.
- **status:** fixed: `predict` is gone from the sentence

## Finding 3 — P3 — stale_documentation
- **file:line:** lib/features/profile/.claude/rules/edit-profile.md:36
- **claim:** the edit that removed "(the prediction card's refresh too)" left "after an await throughit;" (a missing space). A rules file that is loaded when `edit_profile_screen.dart` is opened.
- **verification:** `grep -c throughit lib/features/profile/.claude/rules/edit-profile.md` -> 1.
- **suggested-fix:** "through it".
- **status:** fixed

## Finding 4 — P3 — stale_documentation
- **file:line:** docs/audit/closed_issues.md:9640 and :9652
- **claim:** OI-430 is written as `Status: CLOSED` plus a separate `Closed: 2026-12-25`; the entries around it carry `CLOSED <date>` on the Status line, and the plan (section 9, G9) says the date is the day of the merge. 2026-12-25 is the day of the draft; the merge is on or after 2026-12-28. If the pull request merges as it stands, the ledger carries a date on which the app still asked for the text.
- **verification:** `grep -n "Status.*CLOSED" docs/audit/closed_issues.md | tail`; `sed -n 9636,9653p docs/audit/closed_issues.md`.
- **suggested-fix:** at the merge write the real day in IST, and the `CLOSED <date>` form on the Status line.
- **status:** fixed: the entry carries the day of the merge, written with the founder's answer

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** test/safety/config_to_user_migration_test.dart:119-121, lib/core/services/user_config_migrator.dart:73-75
- **claim:** the plan (P3, mutant 3) says the five stored keys stay in the list that moves old values out of the shared box; the test seeds four (`prediction_text`, `_date`, `_stale`, `_generated_at`), not `prediction_auto_attempt_day`. Mutation: delete `'prediction_auto_attempt_day',` from `userScopedKeys` -> `test/safety/config_to_user_migration_test.dart` stays green (3 tests pass). Harm today is nil (that key was only ever written by `MigratedKey.write`, which goes to the user box when a session is open), so it is a gap in the guard, not a leak.
- **verification:** break run in my own tree, then put back (`git status` clean).
- **suggested-fix:** seed the fifth key in the test, or say in the plan that four are pinned.
- **status:** fixed: the fifth key is seeded and asked for; the break goes red

## Finding 6 — P3 — guard_without_its_mirror
- **file:line:** lib/features/ai_coach/providers/ai_coach_provider.dart:1539, test/contracts/coach_chat_reply_sanitization_test.dart
- **claim:** the cleaner keeps the `'prediction'` JSON key (`['summary', 'tagline', 'text', 'prediction']`); no test reads it any more (the deleted `prediction_sanitiser_test.dart` did not either: it used `summary` and `predictions[0].summary`). Mutation: remove `'prediction'` from that list -> `coach_chat_reply_sanitization_test.dart` stays green (18 pass). The `tagline` key is equally unpinned. Chat shows a different text for `{"prediction":"..."}` after such a change. Pre-existing gap, not made worse here.
- **verification:** break run in my own tree, then put back.
- **suggested-fix:** one case `{"prediction": "..."}` and one `{"tagline": "..."}` in the pure group.
- **status:** fixed: one case for each of the four keys; both breaks go red

## Finding 7 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/edit_profile_screen.dart:2262 (BASE test removed: test/profile/edit_profile_save_closed_screen_test.dart, "a target change closed right after SAVE still refreshes the prediction card")
- **claim:** the removed test was the only one that read a provider through the `container` of a closed Edit Profile screen after a Save. The replacement ("... is stored") reads the stored profile only. Mutation: delete `invalidateProfileDerivedSurfaces(container.invalidate, source: 'edit_profile');` -> `edit_profile_save_closed_screen_test.dart` green (17), `profile_surface_invalidation_test.dart` green (2), `weekly_nutrition_follows_target_change_behavioral_test.dart` green (6). At BASE that line was no more guarded (the deleted test watched `predictionProvider`, not the list), so nothing is lost, but nothing holds it. A `ref.invalidate` instead of `container.invalidate` after the await IS caught (3 red).
- **verification:** break runs in my own tree, then put back.
- **suggested-fix:** in the replacement test listen to `userProfileProvider` or `profileCompletenessProvider` through the container before the Save and assert a rebuild after the closed Save.
- **status:** fixed: the closed-screen test now asks the calorie target a screen shows after the Save; the break goes red

## Seat notes

E1 Every `lib/` hunk read (35 files). All belong to the old Predictions: service, two Profile parts and the card with its share image, the notifier and provider, `AiService.predict` with the error `code` and its two helpers, the onboarding request, the two goal-change refreshes (Edit Profile, coach `switchGoal`), the poll and timer of the Profile screen, the day-rollover invalidate, two feature/function constants, `predictionLocked`, two `WardroomCopy` constants, the paywall case 'Monthly Prediction' (no caller at BASE), the phase paywall line, comments. Not Predictions: none. Newer-main taken back: none (no hunk touches the coach's own-weight, v167, or Captain's Log lines; registry line shifts, 66 of them, all in files this change edits, spot-checked 1469->1445 against `tool_dispatcher.dart`).
E2 Sign-up: only `_generatePrediction(profile)` is gone; sync, push snapshot, stat snapshot, referral stay. Edit Profile Save: only the prediction refresh and its two fields (`_originalTargetWeight`, `_initialHealedGoal`, read nowhere else) are gone; `invalidateProfileDerivedSurfaces(container.invalidate...)` and every other call stay. Coach `switchGoal`: `goalChanged`/`targetSeeded` locals and the refresh gone; the write, `invalidateProfileDerivedSurfaces(ref.invalidate, source: 'switch_goal')` (:1596) and the result data stay (`goalChange(...).goalChanged/.targetSeeded` stay for tests, G5). Day rollover: one line (`predictionProvider`); `aiInsightProvider` and `messageLimitProvider` stay. Sign-out: no hunk; `UserRepository.clearAllData` empties userBox and configBox wholesale. Every loss is the prediction alone.
E3 Reports card: Weekly Report, then one card with Progress Comparison, Photos, Progress Review, Captain's Log; borders right (last row `showBorder: false`); no gap, no empty card. No `Predictions`, `FORECAST`, `REFRESH`, "Fresh prediction", "Monthly Prediction" or `prediction_monthly` left in `lib/`, `assets/`, `android/`, `web/`, `ios/`; no route, deep link, notification text or share entry names it. Both paywalls name the written Progress Review (the flag it needs is gone; the screen and route stand). The word `forecast` that stays is the one goal forecast (`photo_viewer_prediction` key included), not the old text. Nothing left dead.
E4 Probe test of mine (BASE function with `allowYamlHeuristic: false` against the new one; deleted afterwards): 13 replies, identical output every time and identical identity for prose: summary JSON -> "Eat 150g protein today."; fenced `{"text"}` -> "Rest tomorrow."; list `["Sleep eight hours.","Hydrate."]` -> "Sleep eight hours."; macro lines `protein: 150g ...` -> unchanged; `outcome_3_months: ...\nconfidence: high` -> unchanged; `{"predictions":[{"summary"}]}` -> "Visible progress."; `{"error":"Gemini returned no content"}` -> "error: Gemini returned no content"; broken `{broken json, "a": ` -> "broken json · a:"; whitespace -> null; `rest: 90s between sets.` prose -> unchanged; fence around prose -> "plain text in fence"; null -> null; `weight: -3kg\nprotein:...` -> unchanged. All six chat call sites passed `allowYamlHeuristic: false` at BASE; no other caller used the default except the deleted `PredictionNotifier`. Nothing is shown differently.
E5 Six deleted files read: the gate (`PredictionAttemptGate`, `refreshEnabled`, `safeToWriteForTest`), outcomes, singleton lifecycle, card copy, the wiring pins and the sanitiser all test code that is deleted; the sanitiser's JSON/code-fence cases were moved to `coach_chat_reply_sanitization_test.dart` (summary, `predictions[0]`, fence with and without tag, bare list, error fallback, null, blank). The key:value cases (YAML) are now asserted as "unchanged". What stays guarded elsewhere: closed-screen target Save (stored), goal stamp, paywalls (`textContaining('rediction')` x3), Reports order, the AI-call re-send count 3, "no `'prediction'` literal but one". My breaks: (1) drop `'prediction'` key from the cleaner's key list: GREEN (finding 6); (2) drop the 5th old key from `userScopedKeys`: GREEN (finding 5); (3) delete `invalidateProfileDerivedSurfaces(container.invalidate...)` in Edit Profile: GREEN (finding 7); (4) drop the cleaner at the auth-retry chat site: RED (coach_chat_reply_sanitization, 1); (5) `ref.invalidate` instead of `container.invalidate` after the await in Edit Profile: RED (3). All put back; tree clean. 8 test runs.
E6 Keys `prediction_text`, `_date`, `_stale`, `_generated_at`, `_auto_attempt_day`: writers none (grep of `lib/` and `supabase/`; the app has no writer), readers none, movers: `UserConfigMigrator.userScopedKeys` (one run per install, flag-gated; still lists all five), erasers: `UserRepository.clearAllData` clears userBox and configBox at sign-out; the account-ownership path in `main.dart` too. A value already in the user box stays unread until then. No Supabase column carries them.
E7 Seven stale or false sentences, all P3 (findings 1 to 4; 5 to 7 are guards). Plan section 4 "six files deleted" is true; "eleven breaks" table not re-run by me (I ran two of my own). `docs/naming_conventions.md` lost the row for `prediction_auto_attempt_day` while the key is still in the migrator list (comment there says what it is). The moved OI-430 text is whole; OI-210 and OI-572 notes are true. `.claude/memory/feature_decisions.md` and `business-rules.md`/`subscription.md` lines removed correctly. Record `docs/plan-reviews/retire-predictions-app.md` says `bpass: pending` (right for now) and says the founder's look at the Captain's Log and Progress Review "is quoted here before the merge": it is not yet quoted. That is the plan's own "goes in only after" condition and must be filled before the merge.

Not done: no run of the full suite, `flutter analyze` or any gate script (not allowed); did not re-run the eleven breaks of the plan (two ran again in my form); did not read `supabase/` (OI-210, out of scope) beyond grep for push texts naming a prediction; did not check every one of the 66 registry line shifts, only the files they sit in and three values; compile-class matters (unused imports after the removals) not looked at.

## Founder triage notes
Accepted by the author under the founder's delegation of 2026-12-16. The merge itself waits for the founder's look at the web app.

## Tuning entry
- **2026-12-28** - blast-radius platform - 7 findings; 0 false_alarm; tuning: none (lens "carry took back newer" found nothing: compared every hunk against BASE 1a438fb38).
