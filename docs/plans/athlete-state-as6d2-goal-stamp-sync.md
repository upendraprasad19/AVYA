# AS6d-2: the day the goal last changed reaches the server and a new phone (OI-306, the sync half)

Date: 2026-12-24 (v3, after reviews A and B). OI-306, OI-300. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` sections 5 (AS6d) and 9 (L3.11). Device half: `docs/plans/athlete-state-as1b2.md`. Built on AS6d-1 (`docs/plans/athlete-state-as6d-review-safety.md`): its branch is merged first. Precedent for a profile key that syncs: AS4a-3 (`docs/plans/athlete-state-as4a3-burn-correction-input.md`, D4). Execution: inline, one worktree. Tier platform (a migration, the sync engine). **One migration, applied only with the founder's own go, before the server half is committed and before the merge.**

**One sentence.** `user_profile` gets a column for the instant the goal last changed, the phone sends it with the goal and takes the later of two when it reloads, and the review's safety check starts its trend on that day.

## 1. Today
- The stamp `goal_changed_at` lives in the phone's profile only, written by one rule (`withGoalChangeStamp`, `lib/features/profile/services/goal_change_stamp.dart`) under the profile lock, behind `enable_goal_change_stamp` (off everywhere). It is lost with a new phone, a reinstall and a sign-out.
- The push names its columns (`_syncUserProfile`, `lib/core/services/sync/sync_profile.dart`) and does not name this one. Both merges of the cloud row (`_restoreUserProfile`, on every start; `mergeCloudProfileWithTargets`, the first sign-in) take every column that is not null, so a column that exists would arrive by itself, whatever the flag says.
- The rule has no answer for two stamps: a stored one beats the caller's, and a goal that differs in a reload is stamped with the time of the reload (`athlete-state-as1b2.md`, edge v; said on OI-306).
- The server's trend (`_shared/weight_trend.ts`) takes the day as an argument since AS6d-1; `serverSafety` hands in none.

**What is wrong without it, once the stamp is on.** Somebody who changed from gaining to losing 15 days ago and loses fast since then: the phone's trend starts at the change and says so, the server's mixes the two phases and does not. And on a new phone the forecast, the daily burn and the calorie card read the weigh-ins across the change until 28 days are over.

## 2. D1. The column
`goal_changed_at timestamptz`, nullable, no default, no CHECK, a comment, `lock_timeout` 5 s, like migration 222 (draft: `supabase/local/drafts/user_profile_goal_changed_at.sql`). Row security and grants are by row and by table: nothing to do. `restore_bundle()` and `restore-user-snapshot` hand over the whole row. The number comes from `sh scripts/mint_migration.sh user_profile_goal_changed_at`.
**Order.** Two commits. First the app's half, the rule in both languages, the tests and the SQL as a draft. Then the founder's go and the apply. Then, in one commit, the server's read of the column (`progress-review/index.ts`), the file under its number, the ledger and `backups/live_schema_columns.json`: the gate `check_schema_column_refs.dart` refuses a read of a column that file does not hold, so the read cannot be committed earlier. Then GitHub's checks, the code review, the merge. PostgREST refuses the whole profile for a column it does not know, so never the other way round.

## 3. D2. One rule for two stamps
**A sound instant** (`_soundInstantOf`): a text longer than a bare date that `DateTime.tryParse` reads, in the years 1 to 9998, not later than a day after now (a phone whose clock is wrong by more writes a stamp nobody takes over). The reader `goalChangeDayKey` keeps its answers, a future day included (`weightTrend` gives no trend for it); it shares only the first two conditions (`_instantOf`).

`withGoalChangeStamp(stored, next, now)`:
1. **`next` holds a sound instant later than the stored one, or the stored one is not sound:** it is kept, in our form (`utcInstantStamp`), also when the goal changes with it: another phone changed the goal, and its day is the true one. Only a cloud row can bring one: every caller in the app builds its map from the stored profile.
2. **A goal change without one:** now, as today (the user changed it here, or an app too old for the stamp changed it there).
3. **Otherwise** as today: the stored text word for word; without one the caller's non-empty text; anything else under the key goes.

**The merges decide the key before they compare** (`mergeGoalStamp(existing, merged, now, stampOn:)`): a later sound instant of the cloud in our form, else what the phone holds word for word, or nothing. The reload writes the profile only when the merge changed something, and the cloud writes one instant in another form (`+00:00` for `Z`, microseconds): without this every start would write the profile once more. The sign-in merge writes always; there it only decides the value.

**Not changed:** which goal wins in a reload (the cloud's, per key, as for every answer).

## 4. D3. The push
`goalStampPushEntry(profile, now)`: a sound instant whose text carries a zone, as UTC. Not sent: one nobody can read (the server would refuse the whole profile for it, on every push), a wrong clock's, and one without a zone (the coach's old line wrote it on this phone, whether or not the goal changed: OI-306 c).

## 5. D4. One flag for all of it
With `enable_goal_change_stamp` off the push sends nothing, neither merge takes the cloud's stamp (it would reach the coach's snapshot, which hands the stored text over raw while the flag is off), and the profile stays what it is today, byte for byte. The flag's readers grow by two files (`sync_profile.dart`, `auth_session_bootstrapper.dart`); the sign-in merge gets the flag as an argument, as its two kill switches. The flip deletes these reads with the others.

## 6. D5. The server
`serverSafety` reads `goal_changed_at` with the other columns and hands `reviewSafetyFlags` its IST day: `goalChangeDay(value)` in `_shared/review_safety.ts`, null for nothing, a bare date, an unreadable text or one outside the years 1 to 9998. **In both languages `reviewSafetyFlags` sets a day after today aside** (the app's one gets its first caller with AS6e): `weightTrend` gives no trend for it, and a wrong clock must not switch a safety check off. The two languages are held to the same days by a `days` list in `review_safety_fixture.json`, read by the Deno test and by the Dart parity test over the app's own `goalChangeDayKey`. The only difference is a text without a zone, which the column never holds and the phone reads in its own time (said in the fixture's script and in the `fn:progress-review` row of `coach-one-rule.md`).
**The deploy of `progress-review` comes after the migration.** AS6d-1's deploy waits for it, so the function goes out once.

## 7. What a user sees
Nothing, until the stamp is on. Then a new phone, a reinstall and a second device know the day as the first phone does.

## 8. Limits, said and kept
- **A goal changed offline and lost.** At a start the reload comes before the profile's push (`checkAndSync`: `_pushOwedFirst` carries workouts and meals only), so the cloud's older goal replaces one that was changed offline. That is so today for every answer (OI-256, which gets this case as evidence). The stamp becomes the time of the reload, and now other phones take it over: up to 28 days with a shorter window or no trend, never a mixed one.
- **An app too old for the stamp** changes the goal and leaves the old stamp in the cloud: a phone that has a stamp puts now (rule 2); a new phone takes the older day over and can read across the change. Test accounts only until the launch, and no such build is in a store. `athlete-state.md` says "never earlier than the true change" today; the sentence gets this exception.
- **A clock wrong by up to a day** moves the day by one. A stamp that is further ahead, or that nobody can read, stays on its phone until the next goal change or a later stamp from the cloud; it is never sent.
- **Goal changes from before the flip have no day**, and are not made up afterwards.
- **A developer's phone that turns the switch on and off again** can change the goal without its day; the cloud then holds the older day. Turning it on before the migration would make every profile push fail; the switch's own comment says so. Only the debug build has the switch.

## 9. Not here
The flip of `enable_goal_change_stamp` (its own commit, two reviews; it also deletes the reader of `primary_goal_updated_at`). Its conditions in `docs/ship_dark_pending_review.yaml`: this landing done, then a look on a device. OI-306 stays open for the flip.

## 10. Tests (each mutated once)
- **Rule** (`goal_change_stamp_writer_to_reader_test.dart`): later, same, earlier, unreadable, a wrong clock's on either side, with and without a goal change; two texts that sort the other way round than their instants; exactly a day ahead and a second more.
- **End to end** (`goal_change_stamp_sync_writer_to_reader_test.dart`, new; real Hive, the real push, the real reload): changed on one phone, known on a new phone and on three states of a second one, with the day of the change; a second start writes nothing; microseconds; an older, a missing and a wrong clock's stamp in the cloud write nothing; another goal without a later stamp; thirteen values and what is sent for each; the flag off: nothing sent, nothing taken, nothing in the coach's snapshot.
- **The first sign-in** (`bootstrapper_profile_merge_recompute_test.dart`): later, earlier, none, with and without the flag, with and without a recompute.
- **Server**: the day turns `clear` into `flagged` for the case of section 1; a null, garbage and tomorrow do not; the `days` and the two new `trends` rows in both languages.
- **Pins that move**: the files that read the flag, and the exact lines that hand it to the push and to both merges; the fixture; the migration's own pin (`goal_changed_at_migration_pin_test.dart`).

## 11. Documents
The headers of `goal_change_stamp.dart` and `goal_change_stamp_flag.dart`, `lib/features/profile/CLAUDE.md` (the row of the stamp), `docs/blast_radius.yaml` (its comment); `docs/naming_conventions.md` (the key is a column too), `docs/architecture/athlete-state.md` (the two places that say it does not sync), `docs/architecture/sync.md` and `docs/reference/database-schema.md` where they list the profile's columns, `docs/sot_registry.yaml` `goal_change_stamp` (the push, the merges, the server as readers and writers), `docs/snapshot_contract.yaml` if it describes the source of the key, `docs/architecture/coach-one-rule.md`, OI-306, OI-256, `docs/ship_dark_pending_review.yaml`.
