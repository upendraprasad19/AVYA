# Switch on: the day the goal last changed (flip of `enable_goal_change_stamp`)

Programme: Captain's Log, wave 1, first of its switch-ons (OI-306). Built dark by `docs/plans/athlete-state-as1b2.md` (whose Design 6 holds the first deletion list) and `docs/plans/athlete-state-as6d2-goal-stamp-sync.md` (the sync half). Status: v3 (reviews 1 and 2 taken in, sections 7 and 8). Tier platform by path. App only: no server change, no migration of its own. Execution: inline, one worktree, after pull request 643 is merged.

**In one sentence.** Whenever the user's goal changes, by any door and on any phone, the app remembers the day, sends it to the cloud, and the weight trend, the daily burn and the coach count from it; the switch and every branch without it are deleted.

**Goes in only after** 643 is merged and its column `user_profile.goal_changed_at` is live. A push that names a column the server does not have fails for the whole profile: nothing of the profile reaches the cloud, and the queue repeats the refused push until it gives up. A merge to `main` puts the web app live within minutes (`vercel.json`). So these are read right before the merge and written into the review record; **with one of them missing the pull request is not merged** (no script enforces it):
1. on the live project, as the owner: `public.user_profile` has `goal_changed_at`, `timestamp with time zone`; `has_column_privilege('authenticated', 'public.user_profile', 'goal_changed_at', p)` is true for `INSERT` and `UPDATE` (the push is an upsert); no policy and no trigger of the table names its columns one by one in a way that refuses it;
2. on the live project, through the API with the token of a test account: `goal_changed_at` of its own row written, read back, and set back. This is the path of the app, and it proves the rights, the row rules, the triggers and that the API knows the column. It is a case of `test/supabase/sync_service_test.dart` (T2b: the app's own profile push with the day, read back, a second change, and the account's rows cleared by the suite). GitHub runs it on the throwaway database for every pull request, and on the live project by hand for this branch (`Live Integration`), then every night;
3. on `main`: the numbered migration is in `supabase/migrations/`, its draft is gone from `supabase/local/drafts/`, and `backups/applied_migrations.json` and `backups/live_schema_columns.json` hold it.

Checked: no restore names its columns. `restore_bundle()` and `restore-user-snapshot` hand over the whole row (`SELECT *`).
After the merge the first profile push of a test account from the web app is looked up in the table. If it is not there, the first act is the revert of the one commit; the queue holds the refused push for about two and a half hours.

## 1. What a user notices
| Who | What |
|---|---|
| Everybody, on the day | nothing new on any screen, because the three things that read the day (the trend of the forecast, the daily burn, the Captain's Log) are still switched off |
| Somebody who changes from Cut to Build | the coach is told the right day, also when the change was made in Edit Profile (today only the coach's own change is remembered, as a local time without a zone) |
| The same user, with the later switch-ons | the trend, the forecast and the daily burn start again on that day, not on weigh-ins of the old goal |
| Somebody with two phones | the second phone knows the day after its next start |

Free and PRO alike. A first goal, the app's renaming of a retired goal and an unknown value are not changes.

## 2. Facts (643's head c8feff740; merged as 2c8fb6246)
- G1 The switch is read in six files: `profile_write_service.dart` (the stamp), `tool_dispatcher.dart` (the coach's change of goal), `ai_snapshot_builder.dart` (the coach's snapshot), `sync_profile.dart` twice (push and reload), `auth_session_bootstrapper.dart` (first sign-in, handed on as `goalStampOn`) and `burn_correction_flag.dart` (the calorie card needs the day). `dev_panel_screen.dart` shows and sets it. Three readers of the day never asked the switch: `goal_forecast_view.dart` (the trend), `daily_burn_provider.dart`, and the safety check of a Progress Review (`review_safety.dart` on the phone; its port on the server is given the day since 643's second commit); each runs only behind a switch of its own.
- G2 `primary_goal_updated_at` has no writer; its one reader is the snapshot's branch without the switch; three rows of `backups/gate19_drift_baseline.txt` name that reader.
- G3 The key can hold three things on a phone today: nothing; a UTC instant (switch on, debug builds only); a local time without a zone: the coach's old line wrote the time of every goal call, also when the goal stayed the same. The reader takes that one as the phone's local time; the push does not send it.
- G4 The snapshot key goes into the coach's prompt. Its value changes from the raw string to the day `YYYY-MM-DD`, or null.
- G5 Nobody but testing accounts uses the app (founder, 2026-10-17).

## 3. What is changed
**E1** `goal_change_stamp_flag.dart` goes, with `kGoalChangeStampFlag`, the panel's row, button and method.
**E2** `_stamped` always applies the rule. The read of the stored profile stays outside the try/catch that keeps a failure of the rule from failing a profile write.
**E3** The coach's change of goal writes `goal_changed_via` and `previous_goal` only on a real change, and no stamp of its own.
**E4** The snapshot hands over `goalRestartDayKey(profile, todayKey: ...)` (E7).
**E5** `mergeGoalStamp` loses `stampOn`, `mergeCloudProfileWithTargets` loses `goalStampOn`, the push entry stands without a condition.
**E6** `BurnCorrectionFlag.enabled` is its own switch and the suggestions' switch.
**E7** A stored day after today counts as none for whoever counts from it. A wrong clock can store one, and today it would switch the trend off until that day comes, also years. `goalChangeDayKey` stays what the server's `goalChangeDay` is, the plain day; the cut is one function, `dayUpTo`, used by `goalRestartDayKey` (the forecast and the coach's snapshot), by the daily burn with the day of its own food history, and by `reviewSafetyFlags`, which had the same line of its own. The server's `reviewSafetyFlags` does the same, and the fixture both sides read holds the row for it.
**E8** The rule that stamps is not touched. `sync_service.dart` loses an import that no line uses any more. The merge of the first sign-in used to drop the cloud's day while the switch was off; now it takes it, before it compares the targets.

## 4. Tests
Deleted: `goal_change_stamp_flag_off_identity_test.dart`; the cases of the state without the switch in `goal_target_weight_two_doors_behavioral_test.dart`, `closeout_snapshot_keys_test.dart` and `goal_change_stamp_sync_writer_to_reader_test.dart`. The registry test loses its pin on the retired switch's words, the blast-radius test the entry of the deleted file. Everything else keeps its assertions and loses the line that turned the switch on. New: no file under `lib/` names the switch; both merges and the push take the rule without a condition (source pins; a guarded block or an early return passes such a pin, and the behavioural tests that run all three catch it); today counts, tomorrow does not (the rule itself, the forecast and the coach, at midnight IST), and a day far ahead cuts nothing off the daily burn.
Mutants on a copy: the writer without the rule, the coach's own stamp back, the snapshot's raw string back, each merge without the rule, the reload's merge inside a block that never runs, the push without the entry or with the raw string, the card's flag without the suggestions', today's bound gone, off by one, and gone at each of its four users.

## 5. Documents
Ledger entry to `resolved:` with its review record; `sot_registry.yaml` (concept `goal_change_stamp`), `snapshot_contract.yaml`, `athlete-state.md`, `sync.md`, `coach-one-rule.md`, `naming_conventions.md` (the retired name is not reused), `blast_radius.yaml`, the CLAUDE.md files of profile and coach; OI-306 closed; OI-711 without its precondition; the three rows of `gate19_drift_baseline.txt` go (`--update-baseline`); the line in the profile CLAUDE.md that names this flip as still to come; `athlete-state.md` (the paragraph "Interim") and `PROF-25`, which still name the switch. The ledger says `flip_reviewed: true` only in the commit that also holds the accepted review. The look at two phones joins the phone checks for the next app version on the board: a goal changed on one, the day on the other after its next start.

## 6. Risks and the way back
- A wrong clock: a day more than one day ahead is neither sent nor taken from the cloud, and one after today is not read (E7). The next change of goal on the same phone writes over it. With two phones, one with its clock ahead by hours: its day stays the later of the two until real time has passed it, so a change made on the other phone meanwhile is dated by the wrong clock, and until that day comes neither phone counts from it. Less than a day in all, and only with a wrong clock.
- An old app version leaves the older day in the cloud; the later one wins on every newer phone.
- A day the coach's old line wrote without a change of goal stays on that phone until the next real change. For 28 days after it the trend sees fewer weigh-ins than it could, and the coach is told a day on which nothing changed. Only testing accounts can hold one (G5), it is never sent, and only some can be told apart from a real one (`previous_goal` equal to the goal), so nothing is built for it.
- The way back is a revert of the one commit. A stamp already stored stays; the code before it reads it as a string.

## 7. Review 1 (7 points: 0 P0, 1 P1, 3 P2, 3 P3)
| Point | Answer |
|---|---|
| P1-1 what "live" means | three checks before the merge, named above |
| P2-1 a day without a change of goal | section 6 says what it does and why nothing is built |
| P2-2 readers left out | G1, G2, section 1 |
| P2-3 a day in the future | E7, tested at all three readers |
| P3-1 leftovers | section 5 |
| P3-2 a source pin can be passed | section 4 says so; one more mutant |
| P3-3 words | E2, G3 |

## 8. Review 2 (8 points: 0 P0, 1 P1, 3 P2, 4 P3)
| Point | Answer |
|---|---|
| P1-1 three red tests | gone with E7's new shape: `goalChangeDayKey` is the plain day again, and the parity test calls it as before |
| P2-1 one rule for app and server | E7: the same two steps on both sides, the cut once in the app |
| P2-2 documents that speak of the switch | section 5; done in the draft |
| P2-3 what the checks prove | the checks above: rights, one real write through the API, no merge without them, what to look at after it |
| P3-1 two phones, one wrong clock | section 6 |
| P3-2 tests at the boundary | section 4: today and tomorrow, at the rule, the forecast and the coach; the test that said the opposite is gone |
| P3-3 two clocks in the daily burn | E7: the day of its own food history |
| P3-4 leftovers | section 3 (E8), section 5; the draft SQL's sentence is reworded before the migration is applied |
