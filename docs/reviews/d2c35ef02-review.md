---
reviewed_at: 2026-12-30T15:29:31+05:30
staged_against: d2c35ef024db7701e73d6cd3175e4abc9ca82652
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
---

# Code Review - d2c35ef02

Scope: `git diff origin/main...d2c35ef02`, code only (rating_ask.dart, rating_ask_gate.dart, hooks in
home_screen / train_provider / both paywall files / user_config_migrator, pubspec, test, registry entry).
Own run: `TZ=Asia/Kolkata flutter test test/contracts/rating_ask_behavioral_test.dart` = 9 passed.

## Finding 1 - P2 - guard_without_its_mirror (dropped once-only request)
- **file:line:** lib/features/home/widgets/rating_ask_gate.dart:25-41 (`didChangeDependencies`, `_ask`), lib/shared/widgets/route_on_top.dart:6-15
- **claim:** `_ask` returns on `!routeOnTop(context)` and nothing re-arms the timer. The only re-arm is
  `didChangeDependencies`, whose dependencies are the TickerMode above Home and `ModalRoute.of(context)` of
  the TAB navigator's route. A `showDialog` (default `useRootNavigator: true`) or any non-opaque root-navigator
  route changes neither, so when it is open at the 2 s mark the request is dropped, and when it closes nothing
  fires. `_finishedBy` stays set, so the box comes at the NEXT dependency change: the next tab switch, hours or
  days later (same process), unrelated to a workout. `routeOnTop` walks up to the root navigator at CHECK time
  only, it cannot wake the gate. (Opaque root pages such as the celebration do flip TickerMode, so those do re-arm.)
  The Home flow after a finish can open such dialogs (streak-freeze notice via `onClosed`, welcome and badge
  dialogs). The test covers only tab switches, never a root dialog.
- **related, same file:** `_finishedBy` has no day. A workout finished Monday and Home first reached Wednesday
  in the same process asks on Wednesday. Also a promotion celebration closed in under 2 s: the pop restarts
  the timer, `celebrationDue` is false by then, and the box comes right after the promotion although the
  design says the promotion has the moment (the test only covers a promotion still pending, not one already opened and closed).
- **verification:** in a test, push `showDialog(context: ..., useRootNavigator: true)` from Home 1 s after
  the finish, close it at 5 s, pump 3 s: `asked` stays 0 (and `waiting` stays true). Second: `workoutFinished()`, advance the test clock 2 days, switch tabs: it asks.
- **suggested-fix:** in `_ask`, when not on top and still `waiting`, re-arm (`_timer = Timer(pause, _ask)`, bounded
  retries, e.g. 5 x 2 s) instead of returning. Store the IST day in `workoutFinished()` and make `waiting`
  false when it is not today. In `_ask`, re-check `celebrationDue` AFTER the pause too (already done) and make
  `didChangeDependencies` skip arming when `celebrationDue` so a closed promotion never leads to a box.
- **status:** fixed

## Finding 2 - P2 - writer_reader_drift (second ask keyed to a start that is rewritten)
- **file:line:** lib/core/services/rating_ask.dart:36-40 reads `getPlanStartDate()`; writer lib/core/services/workout_schedule_read_service.dart:260 (`MigratedKey.write(_planStartKey, monday...)` on every generate with a `startDate`)
- **claim:** `plan_start_date` is overwritten by every caller that passes a `startDate` (onboarding, coach
  `regenerate_plan_diff` / `switch_goal_diff` / `hotel_workout_diff`, auth_session_bootstrapper, phase advance).
  After a rebuild in phase 1 the "fourth week" moves with the new Monday, while the AI end (plan, unit C1, decision A) is fixed at the FIRST plan. So the
  second ask can come days after the AI stopped, or (rebuild early) the first week-four Mon/Tue is a week later or never reached. Hold weeks do not
  shift the calendar day count either, so "week four" is the fourth calendar week, not week_in_phase 4.
  The pure rule has no test for any of this (all fixtures use one fixed Monday).
- **verification:** `grep -rn "startDate:" lib` (9 call sites); read workout_schedule_read_service.dart:255-262.
- **suggested-fix:** key the second ask to the same instant the AI end uses (the `free_ai_windows` / first-plan start, once unit C1 exists), or
  at minimum add a fixture row for "plan rebuilt in week 2" to the rule's test and state the accepted behaviour in the plan.
- **status:** fixed in unit C1 (the end date does not exist before it; docs/plans/2026-12-30-free-ai-end-date.md, "The second rating request"). Until then nothing stops, so the request cannot come after the stop

## Finding 3 - P3 - guard_without_its_mirror (zone of the day arithmetic)
- **file:line:** lib/core/services/rating_ask.dart:36-39 vs :34 (`istDateStr(today)`)
- **claim:** the same function compares the first-ask day in IST (`istDateStr(today)`) and counts week-four days
  with the DEVICE-local `today.year/month/day` (`nowWall()` is the real instant, not IST). On a device not in IST,
  between local midnight and the IST shift the two disagree by one day: the Monday/Tuesday window is off by one, and
  a stamp written "today IST" is compared with a local day. The comment "whatever the zone of the two values" is true for the
  subtraction, not for which calendar day `today` is. Tests pin TZ=Asia/Kolkata so they cannot see it.
- **verification:** `TZ=America/Los_Angeles`, `today = DateTime(2031,3,24,23,0)` local: `istDateStr` = 03-25.
- **suggested-fix:** take components from `istDateOf(today)` for both.
- **status:** fixed

## Finding 4 - P3 - unawaited_no_error_sink (repeat on failure, noise)
- **file:line:** lib/core/services/rating_ask.dart:100-107
- **claim:** a throwing `request()` (Android `requestReview` returns a PlatformException "error" when the activity is gone, e.g. the app was sent to the background inside the 2 s window or
  during the awaited flow), or a failed `MigratedKey.write`, leaves no stamp. The next finished workout asks again and records a non-fatal each time.
  Not endless in time (one per finished workout) and no UI, but on a store-less or sideloaded device (`isAvailable` is
  `requestReviewFlow` on Android, false for an APK not installed from Play, so every test APK) it is a Play Core call per workout forever.
  By design ("a device without the box is asked again", tested), so only P3: cap it (stamp a `rating_*_tried_on` or give up after N tries) if the
  telemetry noise matters. A timer that fires while the app is paused is also not guarded (`WidgetsBinding.instance.lifecycleState`).
- **verification:** read in_app_review-2.0.12 InAppReviewPlugin.kt:72-93, 95-118.
- **suggested-fix:** skip `_ask` unless `lifecycleState == resumed`; optionally count tries.
- **status:** lifecycle fixed; the repeat on a failing store stays: one call per finished workout, no text on screen

## Finding 5 - P3 - guard_without_its_mirror (paywall memory)
- **file:line:** lib/core/services/rating_ask.dart:62, 77-79; hooks paywall_sheet.dart:36, paywall_sheet_phase_variant.dart:30
- **claim:** `_paywallSeenOn` is in memory only (a restart forgets it, accepted in the plan), is not per account (account B inherits A's "PRO sheet seen today"), and compares IST days, so a sheet at 23:59 allows a box at 00:01 (the 2 s pause plus a finish near midnight). Also it is set when the sheet is
  requested, not when it was shown. All PRO surfaces go through the two hooked functions (grep: no other `PaywallSheet(` constructor use), so coverage is complete today; a new direct caller silently bypasses it and the hook test is a string grep.
- **verification:** `grep -rn "PaywallSheet(" lib`.
- **suggested-fix:** store `(owner, day)`; accept the midnight case or use a 12 h window.
- **status:** fixed: owner and day; a restart forgets it (accepted)

## Finding 6 - P2 - tests stay green with the feature broken
- **file:line:** test/contracts/rating_ask_behavioral_test.dart:218-232 and 118-235
- **claim:** (a) The three hooks are PRESENCE grep only: `workoutFinished()` could sit in a branch that never runs (the assertion is one exact string), `RatingAskGate(` could sit under a widget
  `HomeScreen` does not render, a `showPaywallSheet` early return before the call. No test finishes a workout through `completeWorkout` (a P1 if the `completedNow` line is wrong, e.g. `newlyCompleted` false for a first-day-of-week row, resumed or
  past-day finish). (b) Not covered by any test: the stamp key chosen by `due` (`third ? firstKey : secondKey` swapped stays green), the week-four ask end to end through `askIfDue`, the owner re-check after `request()` (account switch during the Play dialog), a throwing `request()`,
  the midnight/restart paywall cases, the stamped value. (c) Mutations I judge survivors: swap the two keys; delete `if (HiveUserSession.currentOwnerFullId != owner) return;`; delete the `try/catch`; stamp `istDateStr(today)` -> `''`. I did NOT run them (read-only brief). (d) The widget test uses `shown = false`, so the stamp write inside the gate path is never run.
- **verification:** mutate each line above and run the file; expected: 9 passed.
- **suggested-fix:** add tests for each survivor: `askIfDue` with `RatingAsk.request` that switches the owner / throws, week-four stamping `secondKey` with the day; a `completeWorkout` test (existing active-workout harness) asserting `RatingAsk.instance.waiting` after a new completion and NOT after a re-finish.
- **status:** fixed: week four through askIfDue, FINISH through completeWorkout, owner change, failing store, window over Home, background; 12 breaks run, all red. The two paywall hooks and the Home mount stay presence only

## Finding 7 - P3 - design / scope
- **file:line:** docs/plans/2026-12-30-ai-stops-after-week-four.md (unit A), lib/features/train/providers/train_provider.dart:3407
- **claim:** (1) Only the Active Workout door marks a finish. The other completion doors (coach, `CompletionDoor.*`) never ask, yet their days count toward the third-day total, so a user who logs by coach never gets the first box until a manual finish. (2) "Home, not the finish screen" is sound for the system back button and the promotion, but means the box can arrive long after the finish if the user stays on Train (no expiry, Finding 1). (3) `askIfDue` counts the workout day just finished plus every older day: an existing account with many days gets its first box on its first finish after the update, with nothing about week four having been reached. All accepted for test accounts. (4) The stamp means "asked": on Android the quota can make the box not show and the stamp is still written, so the
  single week-four box can be the one the store swallowed; it cannot be known.
- **status:** accepted as designed: the box belongs to a workout done in the app

## Checked and found correct
- Router/shell: `StatefulShellRoute.indexedStack` keeps Home mounted; `router.go('/train')` then post-frame `go('/home')` (completion_sheet.dart:107-108) flips TickerMode, so `didChangeDependencies` fires and the timer arms; an opaque root page (celebration) also flips TickerMode. Mirrors `PendingPromotionGate`.
- Finish door: `completedNow` requires `mark.success && newlyCompleted && owner unchanged`, so an edit of a done day and a failed mark do not ask; a resumed draft and a past-day finish do (the same method).
- Account switch: `_finishedBy` is the full owner id; `waiting` compares to the current owner; the owner is re-checked after the awaited request before stamping; the stamp keys are in `userScopedKeys`.
- Web: `onWeb` blocks every call; `in_app_review` imports only flutter + its platform interface (no `dart:io`), no web registrant, so the web compile is unaffected (not built here). Android plugin minSdk 21 vs app 26, compileSdk 35: fine on paper.
- `nowWall()` is the real instant, so `istDateStr(nowWall())` is correct (not the double shift).
- Plan start is Monday-normalised (workout_schedule_read_service.dart:259), so day 21/22 = Monday/Tuesday of calendar week four for an unrebuilt plan; `phase != 1` and a missing start return null.
- Registry line numbers (3407, askIfDue 83-108, reader 23-113) match the file; the paywall hooks sit before `showModalBottomSheet`.

## Could not check
- A real device: Play Core and StoreKit behaviour, the Gradle/Pod build with the new plugin, the web build.
- Whether the registered `sot_registry.yaml` shifts and the `train_provider.dart` +2 lines pass the parity gates (gates not run).
- The mutations above (read-only brief).

## Founder triage notes
Triaged by the coordinator session under the standing authorisation, 2026-12-30: findings 1, 3, 5 and 6 fixed in the
next commit (diff read again after the fix: 17 tests green), 2 and 4 as noted, 7 accepted.

## Tuning entry
- **2026-12-30** - blast-radius account - 7 findings; 0 false_alarm; tuning: none (first review of this unit; the dropped-request sub-check of the skill applied to Finding 1, with the new mirror "root-navigator dialog does not wake a gate that only watches the tab route").
