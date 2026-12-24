# Plan: the launch restore tells the screens when it is over (OI-728)

Version 4 (both plan reviews and the code review answered, sections 8, 9 and 11), 2026-12-24, branch `launch-restore-tick`, base `origin/main` af7ee1143. Tier L (a sync file), measured `platform`. App only: no migration, no Edge Function, no live test. Execution: inline, one coordinator. Diagnose `b29c39`.

## 1. What is wrong

A screen that has read the phone's data reads it again when `SyncService.restoreCompletedTick` goes up. At an ordinary start the full reload behind `/restoring` runs, and its heal bumps the tick as its last step (`day_rollover_service.dart`, `reckonAndNotifyAfterRestore`). The start check has a restore of its own, `_restoreIfNeeded` (`sync_service.dart`). Since scale phase 4a-2 it runs only when that full reload does not cover it, and it bumps nothing.

So on a phone without workout history, when this restore is the one that brings the rows, a lift whose LAST was read before keeps showing no LAST until the next finished workout, another bump or a restart. The same holds for the other screens that read the tick. One reader keeps waiting on purpose: what speaks of the whole log (the Captain's Log, the suggestions, the Progress Review) asks for `restoreSettledForCurrentUser` besides, which only the full reload sets. Found by reading (AS5a-0), never seen on a phone.

**Who meets it.** Only a start that the full reload does not cover:
- a new user, or one in the middle of the sign-up, whose reload `/restoring` cancels (the commonest case, and nearly empty: there is little to bring back). During the sign-up nothing hears the bump: no tab and no chat is built yet, and the answers typed so far do not read the tick. A cancelled reload ends only at its next step, which can take up to about two minutes, so the bump may come when Home is already open;
- password recovery in an app that was signed in already (else no account is open and the start check does not run);
- a full reload that did not begin within 15 seconds or runs over 5 minutes;
- one of two emergency switches: `disable_single_launch_restore`, or `disable_restore_honest_result` with an incomplete reload.

An ordinary start, a web page opened deep in the app, `/admin` and a start without internet are covered; a sign-in inside the app runs no start check. Nothing changes for them, except with the first of the two switches: it turns the waiting off, so every start is uncovered and an ordinary one is told twice, by the start check and by the full reload.

## 2. The change

In `_restoreIfNeeded`, after the restore and the goal heal, one bump (`_tellScreensOfLaunchRestore`), when these four conditions hold (five checks in the code, the third condition is two of them):

1. **`!covered`**: the full reload tells the screens itself; a second bump would only rebuild them twice.
2. **`SyncFlags.streakReckonUserGateEnabled`** (the normal state). With `disable_streak_reckon_user_gate` set, three places read "tick above 0" as "the completed workouts are restored" and let the streak debit run (`workout_repository.dart` `reckonStreakDecayAndPersist`, `workout_completion_bookkeeping.dart`, `streak_settle.dart` `historyReady`). The light restore brings no completed workouts, so there the bump would cost a user streak freezes for days trained on another phone. (The full one does bring them; it stays silent too, so that the switch gives back exactly the old behaviour.) This is the fault for which plan round 1 of `swap-title-and-launch-refresh` refused the same bump on 2026-10-04; since diagnose `b4e7a1` the marker decides, and the tick only under that switch. Under the switch this path stays as it is today.
3. **The boxes of this account are open and it is still signed in** (`currentOwnerFullId == userId`, `!ownerChangedSince(userId)`): after a sign-out or a change of account its rows are not on the screens, and nobody is sent to read closed boxes.
4. **`SyncFlags.launchRestoreTellsScreensEnabled`**: the way back, `disable_launch_restore_tells_screens` (CLAUDE.md 4.6: sync). Off, this restore ends in silence as before.

Both kinds of restore bump: the full one (`restoreFromCloud`, no local history) and the light one (`restoreLightweightAlways`: profile, progress, custom exercises and foods, templates, preferences, the plan's rows). OI-728 names only the first; the second writes what Home, Train and Profile show, and was silent for the same reason.

**Why here and not once at the end of `checkAndSync`,** which would take in the weights of the last day too (section 3): that end comes after everything the start check pushes and its weekly full sync, so LAST would stay empty for minutes on the very phones this is for.

## 3. What the extra bump makes run

Once per start, and only in the starts of section 1. A full reload that begins or ends late (after 15 seconds, or 5 minutes), or that nobody waits for (`disable_single_launch_restore`), still tells the screens itself, so there it is twice. A second time does no harm: the freeze notice is taken once, the referral check asks once more, Train goes back to the current week and closes an opened past week, the chat goes to its end again. Every reader was looked up (`grep -rn "restoreCompletedTick" lib`):

- **Home, Train, Nutrition, Profile.** `HiveTabScaffoldMixin._onRestoreCompleted` runs each mounted tab's `invalidateOnBackgroundRestore`; no skeleton is shown. Train goes back to the current week, and an opened past week closes. Nutrition leaves out the AI breakdown, so an open Log Food sheet stays; Profile does not touch a units switch that is being written, and reads the subscription again, which writes one log line for a free user with a payment under way.
- **The coach screen** has its own listener: it reads its chat again and goes to its end, so somebody reading older messages in that moment is moved down. A reply under way keeps its dots since `6f1d28` (section 11).
- **Home**, besides its providers: a waiting freeze notice (it is taken once) and the referral credit check (one small request).
- **22 `ref.watch` lines** in Home, Train, Nutrition and Profile providers and widgets: they read the phone again.
- **Two `ref.listen` lines** (the Captain's Log line and the Progress Review line on Home): they check again; both are still switched off.
- **The urine colour on Nutrition:** a tap whose write is not finished at that moment is dropped (the provider says so itself).
- **During a workout:** LAST, TRY and the arrow move only if a row changed; the numbers already typed or prefilled stay (read once, when the card is built). As with the bumps of the day change, the streak answer and the next phase, which can come then too.

Nothing in this list writes the user's data to the server (the one log line above is all it sends); the referral check reads from it. Every one of these happens today at each ordinary start, when the full reload tells the screens.

**What comes after it in the start check, as before.** The meals of other devices tell their own screens; the swap count has its own signal. The weights and body measurements of the last 24 hours (`pullRecentCrossChannelLogs`) are written in silence: at an ordinary start the full reload brought them already, in the starts of section 1 they show at the next refresh. That gap was there before; it goes to OI-294, which asks for one signal of its own kind.

## 4. Tests

`test/contracts/launch_restore_tells_screens_behavioral_test.dart`, the real `SyncService` over the stub server and real Hive:

1. A phone without history: LAST is read (empty), the restore brings a bench press, LAST shows 60 kg, one bump.
2. A phone with history: the light restore bumps once.
3. A new user: the full reload is cancelled and says nothing, the start check bumps once.
4. After a full reload that covers it: no bump.
5. With `disable_streak_reckon_user_gate`: no bump.
6. Another account by the end: no bump.
7. The boxes closed while the restore waits, the account the same: no bump.
8. The boxes of another account open, the live account the same: no bump.
9. With `disable_launch_restore_tells_screens`: no bump, and the rows are restored as before.
10. An old goal in the cloud: at the bump the stored profile holds the healed one.
11. Started in the background line of requests (as the app starts it): what the screens ask for at the bump goes in the front one.

`legacy_goal_heal_behavioral_test.dart` pins the end of `_restoreIfNeeded` by its text; it now names the one new statement (review 1 found it red).

**Broken on purpose:** the bump removed; each of the five checks removed; any open boxes instead of this account's; a cancelled reload counted as covering; the bump only with history; only without history; the bump before the heal; the heal not awaited (the text pin catches it); the bump before the restore; the tick counted up without `bumpRestoreCompleted`. Fourteen of fourteen red. A bump in the `finally` block would be the same thing today: neither restore nor the heal throws.

Neighbours to run before the push: `test/sync/`, every test file that names the tick or `_restoreIfNeeded` (46, of them 34 under `test/contracts/`).

## 5. Documents

`docs/sot_registry.yaml` (concept of the tick: who bumps it, and the new condition; `workout_surface_invalidation`: the sentence naming OI-728), `lib/features/train/CLAUDE.md` (one clause) and `lib/features/home/CLAUDE.md` (the restore row and the insight row, which said that this restore refreshes nothing), `docs/naming_conventions.md` (the row that names who bumps the tick), OI-294 and OI-376 (a dated line each), OI-281 (the meal identity compared between the phone build and the web build, section 10), diagnose `b29c39`, OI-728 moved to `closed_issues.md`. The comment in `restoreFromCloud` that said "no UI refresh is needed here" is corrected with the code.

## 6. Not part of it

OI-294, a restore that never returns. It needs a refresh at a step boundary and has its own entry. This change narrows it: when the full reload hangs, the start check stops waiting after 5 minutes, restores by itself and now tells the screens. A restore of its own that hangs still never reaches the bump. The same holds for a full reload that ended as failed: this path counts it as covered, and the banner on Home with its Retry owns it.

## 7. Landing

Docs and plan first (the pull request opens with them), then the code. Two plan reviews, GitHub's checks, one code review (`platform`), merge, live in the web app at once. Pull request 643 changes other lines of `sync_service.dart` and pull request 648 the same table row of `lib/features/train/CLAUDE.md`: whichever lands second takes the merge.

## 8. Review 1 (one independent seat, 2026-12-24): what was done with each point
1 P1, 4 P2, 5 P3. **Taken:** a test that my change turned red (F1); who meets the fault, `/admin` was wrong and the new user was missing (F2); the open boxes as a condition (F3); two breaks that no test caught, and a number in the diagnose document that belonged to another break (F4); the switch (F5); what the bump sets in motion in the chat, on Nutrition and on Profile (F6); what the start check writes after it (F7); the reason of the second condition (F8); the documents (F9, F10).
**Not taken:** nothing.

## 9. Review 2 (another seat, 2026-12-24): what was done with each point
0 P0, 0 P1, 1 P2, 6 P3; nine breaks of its own, no input found on which the bump does harm. **Taken:** the insight row of Home's rules, which became false with this change (F1); the first switch, password recovery, the log line and what somebody in the middle of the sign-up meets (F2); a test for the cancelled reload of a new user and one for the open boxes of another account (F3); the wording in Train's rules, at OI-376 and in the registry, where "the launch restore" read as every launch (F4); why not at the end of `checkAndSync` (F5, asked by review 1 already); four conditions, five checks (F6).
**Not taken:** a test for a switch box that cannot be read: nothing else works in that state either.

## 10. Taken along: OI-281, a note and no code
While this was in review, tests ran in a real Chrome on the VPS for the first time. 4,000 made-up meals got the same signature, synthetic id and place key in the web build as in the VM. The note at OI-281 says how it was measured and what it does not replace.

## 11. Code review (a third seat, 2026-12-24, on 29a72207f): what was done with each point
0 P0, 0 P1, 0 P2, 7 P3; eight breaks of its own, two of them green. **Fixed:** the chat (finding 2, diagnose `6f1d28`): its listener for the restore's word threw away the dots of a reply under way, since 2026-09-21; it now uses `refreshFromHive`, as every other refresh does. The stub answer of one test stayed for the tests after it (finding 3); the file is green in twelve orders now. A test for the front line of requests (finding 4, first half). The past week that closes (finding 1), the prefill (finding 5) and one old range in the registry (finding 7) are said right.
**Accepted:** the switch box that cannot be read (finding 4, second half; section 9). The note at OI-281 stays in this pull request (finding 6): the numbers were measured in this session, section 10 and the note say how, and nobody else has to rely on them before the two-device check.
