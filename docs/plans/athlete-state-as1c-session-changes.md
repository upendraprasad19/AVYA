# AS1c session changes: the store on the device (OI-717)

**Status:** v3.2, CONVERGED; BUILT 2026-12-21 (see "Build") (the second confirming pass on v3.1: `converged`, no P0 or P1; its four P2 and four P3 notes are folded here). **Branch / worktree:** `as1c-session-changes-store` (base `main` `f728cc8bb`). **Programme:** Captain's Log (design `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §5 AS1c, item 3 of its split list; decisions 18 and 19).

**Founder answer OQ-AS1 (2026-12-20): YES.** What the user changed in a session must survive a reinstall. v1 and v2 planned the store and its cloud copy together. Two review rounds kept finding material issues in both halves (12 + 14 findings in round 1, 12 in round 2, see the Review log), so by CLAUDE.md §4.12.1 v3 is cut to the smallest piece that converges: **this plan is the store on the device (OI-717)**. Its stored shape is the contract the cloud copy pushes verbatim; **the cloud copy (OI-718) gets its own plan after this lands**, starting from the section "Carried to the OI-718 plan" below, which keeps every cloud finding of both rounds. Nothing is lost by the order: the push walks every stored session, so sessions recorded before OI-718 lands are pushed when it does.

**Cut by round 2: the derived-change rule.** v1 and v2 defined how to read "sets cut", "skipped" and "added" from the two lists. Its only readers are AS5 and AS6, which are not designed yet, and round 2 found seven cases it got wrong or left undefined. This plan stores complete raw FACTS instead (D1) and no interpretation; the rule is written by the first step that reads it, against the facts kept here.

## Why

Decision 19 reads how hard a session was from what the user did: an exercise removed, sets cut, an exercise swapped. Today none of it leaves a trace (design G8): `swapExercise`, `removeExercise`, `addSet` and `removeLastSet` change notifier state only, and `markCompleted` stores a name, a duration and a door. No screen reads the store in this plan.

## Facts (read 2026-12-20 at `f728cc8bb`; round 1 checked F1 to F8 and corrected F6; round 2 checked F1 to F10)

- **F1 (session start).** `ActiveWorkoutNotifier.startWorkout(day, readiness:)` (`lib/features/train/providers/train_provider.dart:1723`) builds the session list from `day.exercises`: first-per-name (`firstPerExerciseName`, :1753, drops a duplicated name with telemetry), then on a Red readiness day `_applyReadinessSetDrop` (:1856) trims ONE set from the first isolation exercise with more than 1 set. The session is memory only: an app kill loses it (`ActiveWorkoutPersistence`, `services/active_workout_persistence.dart`, holds only a coach-context line). Its timer start is `_workoutStartTime = DateTime.now()` (:1727).
- **F2 (in-session changes).** (Round 2: `_completing` is set at :2497 and reset only at :1724 and :2503, so it stays true after a successful save, through review mode.) `swapExercise` (:2092) replaces the slot with a NEW `ExerciseData` (one branch constructs it field by field, :2118), keeps the slot's superset group, and may change `sets` to a chat-logged planned count. `addExercise` (:2198) appends. `removeExercise` (:2245) drops the slot (never the last one). `addSet` (:2332) and `removeLastSet` (:2344) change `sets` (1 to `kLogSetsMax`). `applyExerciseMove` (:2315) reorders the list and refuses while `_completing`, saved or complete; the other five do NOT check `_completing`. `ExerciseData` (:165) has no `==` override. A chat-logged exercise opens done with no checked rows; a re-opened one has its `sets` lowered by the app to what is left after the coach's count (`reopenChatLogged`, :1963).
- **F3 (the save).** `completeWorkout` (:2481) returns early in review mode (`isSaved`: a re-opened finished workout is never written again) and when nothing would be saved (OI-361). `_persistCompletionWrites` (:2528) captures the Hive owner first, dates the session `resolveSessionDate(scheduledDate, now)` (:2565, the day it was PERFORMED), saves each exercise with `saveableSetIndexes(exIdx)` through `logExercise` (it reads `state` across awaits), then `markCompleted` (:2649), then the bookkeeping only on `mark.success`. `logExercise` MERGES into an existing `exlog_<date>_<hash>` row (`workout_write_service.dart:198-250`), so a second session of the day adds to the first's rows.
- **F4 (the day's log).** `markCompleted` (`lib/core/services/workout_write_service.dart:656`) runs under the date lock, upserts `wlog_<date>` (one per IST day; a second completion replaces fields) and fires `syncWorkoutData()` before it returns. No code deletes a `wlog_` row (no `wlog_` delete in `lib/`). Exercise rows can be deleted (`deleteLog`, :1562) or moved to another day by the coach (`moveExerciseLogs`, :1168).
- **F5 (other doors).** The coach's chat card, the coach's auto-completion, Train's COMPLETE WORKOUT tap and the coach tile tap complete a day without an Active Workout session (`completed_via` `'app'`, `'auto'`, `'train_tap'`, `'tap'`). They have no planned list.
- **F6 (corrected in v2: who walks `workoutBox`).** v1 named five readers that "match any row on `date`"; that was false: `day_detail_sheet.dart:483`, `workout_receipt_card.dart:364` and `ai_snapshot_builder.dart:860` keep only `exlog_` keys, `workout_receipt_card.dart:527` only `type == 'workout_log'`, and `home_provider.dart:749` reads `nutritionBox`. The two whole-box walks are `daily_completion.dart:12` (keeps a row with `date == today` AND `status == 'completed'`) and the data export `export_data.dart:18` (every Map value of `workoutBox`, into `workout_logs`).
- **F7 (tiers).** `train_provider.dart` is blast radius `feature`; `workout_write_service.dart` is `account`; `sync/sync_workout.dart` is `platform` (measured with the blast-radius script).
- **F8 (cloud).** `workout_logs` has no column for this (`backups/live_schema_columns.json`). It is one row per day, which a list of sessions does not fit.
- **F9 (restore paths; for the L2 plan).** Readiness, a table the single-call bundle does not carry, is restored by its own step at `sync_service.dart:2106`, `:2435` and `:2675`; the single-call restore returns as soon as it applied its bundle (`:2370-2376`). Round 2 noted that v2's wording of which path is which was wrong; the L2 plan re-reads them.
- **F10 (the design's OI-310 gate).** The design (§5 preamble, line 151) gates every migration that stores health-derived data on "OI-310's code half". That half shipped in PR #119 (`age-floor-signup-consent`, merged 2026-10-17, closure ledger `docs/audit/age-floor-signup-consent.closure.yaml` units 2 and 3: the "By tapping CREATE ACCOUNT" notice with the stored acceptance time and `AppConstants.termsVersion` v2, the version derived for a fallback stamp, the stale docstring removed). The board entry OI-310 still says "Blocked on: the code half only ... ships in the age-floor-signup-consent batch": stale. Two of that batch's items are `blocked_on_user` and stay with the founder (the "by continuing" reading of DPDP and the device check); they are not the code half. So the gate is met; L2 corrects OI-310's "Blocked on" line with this evidence (the entry stays OPEN for its own remaining points).

## Design

### D1. The stored shape (the contract OI-718 pushes verbatim)

Hive key `session_changes_<istdate>` in the user-scoped `workoutBox` (a new prefix: `docs/naming_conventions.md` §3.3 and `docs/sot_registry.yaml`). `<istdate>` is the session date of F3. The value:

```
{
  'type': 'session_changes',
  'v': 1,
  'sessions': [ <session>, ... ]   // ordered by completed_at, then id; at most 10 (the oldest leaves first)
}
```

No top-level `date` and no `status` field, so the row never meets `daily_completion.dart`'s rule (F6). The data export includes it (the user's data; T4).

A session holds facts only:

```
{
  'id': <uuid v4, minted at startWorkout>,
  'started_at': <utcInstantStamp>,
  'completed_at': <utcInstantStamp>,
  'readiness': 'red' | 'yellow' | 'green' | null,
  'planned': [ {'slot': <int>, 'name': ..., 'exercise_id': ... | null, 'sets': <int | null>}, ... ],
  'readiness_drop': {'slot': <int>, 'from': <int>, 'to': <int>} | null,
  'final': [ {'slot': <int> | null, 'name': ..., 'exercise_id': ... | null,
              'sets': <int | null>, 'checked': <int>, 'warmups': <int>, 'warmup_rows': <int>,
              'sent': <int>, 'write_failed': <bool>,
              'chat': 'none' | 'done' | 'reopened',
              'chat_sets': <int | null>, 'chat_planned': <int | null>}, ... ]
}
```

- `planned`: the session list as `startWorkout` built it after the duplicate-name drop and BEFORE the Red-readiness set drop (D2), in plan order; `slot` = its position in that list.
- `final`: one entry per exercise the save loop visited, in the order it visited them (D5), skipped exercises included. `slot` = the planned slot this exercise fills, kept through a swap and a move; null for an exercise the user added.
- `sets`: `int.tryParse` of the exercise's `sets` text at that moment, null when it does not parse (never a default).
- `checked`: the exercise's checked working rows (`checkedSets` keys `'<i>-'` not in `warmUpSets`); `warmups`: its checked warm-up rows; `warmup_rows`: every row marked warm-up, checked or not (`toggleWarmUp`, :2380, marks unchecked rows too). With `sets` they give the working rows shown but not logged.
- `sent`: the sets the loop sent to `logExercise` for it (`exerciseSets.length`, 0 when it skipped it); `write_failed`: `logExercise` returned failure (round 3: `WriteResult` carries no count, and the writer may drop a set inside its 60 s duplicate window, so `sent` is what was sent and accepted, not a stored count).
- `chat`: `'done'` when `isChatLoggedDone`, `'reopened'` when it has a chat entry the user re-opened, else `'none'`; `chat_sets`: the coach's logged set count from that entry; `chat_planned`: the entry's planned count (`plannedSets`), else null. With them a reader can tell the app's changes to `sets` from the user's, also for an exercise swapped in that the coach had logged.
- The facts are the NET state at the save, not a log of acts: swapping A to B and back, or minus then plus, leaves no trace.
- Nothing is cut or capped inside a session (round 2: a cut list would show false "removed" slots); the 10-session cap is per day.
- Unknown keys at any level are kept by the writer.

`lib/features/train/services/session_changes.dart` (pure) holds the shape: build a session from plain values, read a stored value tolerantly (a malformed value reads as no sessions; a session entry it cannot read is skipped by readers), and the add-or-replace with the order (`completed_at` parsed to an instant, then `id`; never a string compare) and the cap. No derived changes (see the cut above).

### D2. "Planned" (design "plan must" item 2; three seats agreed)

The list after the duplicate-name drop and BEFORE the Red-readiness set drop, with the drop recorded in `readiness_drop`: the app's one-set cut is never the user's, and a later change to the drop rule does not rewrite history. The chat snapshot's planned counts (coach parity 1c) change the session's `sets`, not `planned`.

### D3. Session state

New session-only fields, all threaded through `ActiveWorkoutData.copyWith` (the 1 x/sec timer rebuilds the state every second; a test ticks the timer and reads them back):

- `sessionId` (uuid v4, minted through an injectable id source so a test can fix it) and `sessionStartedAt` (`nowWall()`), set by `startWorkout`;
- `plannedSnapshot` (D1's `planned`) and `readinessDrop`, set by `startWorkout` and never changed after. `_applyReadinessSetDrop` returns only the list, so `startWorkout` finds the dropped slot by comparing the list before and after; `from` is the count the drop used (it parses with `?? 3`), so for a non-numeric `sets` text `planned.sets` is null while `from` is 3;
- `ExerciseData.plannedSlot` (`int?`): set by `startWorkout` to each exercise's position after the duplicate-name drop. `ExerciseData.copyWith` takes it as `int? Function()?` (the form `supersetGroup` uses, :220), so a caller can clear it. `swapExercise` sets the outgoing slot on the incoming exercise AFTER both of its branches (one statement on the final value); `addExercise` clears it whatever the picker passed; a move carries it with the object (`moveExerciseInSession` moves objects, `exercise_move_logic.dart:84`); `removeExercise` drops it with the object. Never shown, never written to the schedule row (`_persistSupersetGroups` writes only `superset_group`); every other `ExerciseData(...)` constructor in `lib/` leaves it null (a scan test lists them).

A DISCARD (a new `startWorkout`) mints a new id; RESUME keeps the session.

### D4. No new guards, no snapshot (round 2 removed v2's guards; round 3 removed v3's snapshot)

v2 made five session methods refuse while `_completing`; `_completing` stays true after a save (F2), so review mode would have broken. v3 made the save read one snapshot instead; round 3 showed that this removes a guard the live read gives today: an account switch rebuilds the notifier to an empty state (`build()` watches `authUserIdTokenProvider`, :1718), so today's loop (`exIdx < state.exercises.length`) stops, while a snapshot would keep sending the first account's sets through `logExercise`, which has no owner check, into the next account's box. **v3.1 leaves the save loop exactly as it is.** The record is built FROM the loop (D5), so it describes what the loop sent, whatever happened to the session meanwhile.

### D5. The save and the write

At the top of `_persistCompletionWrites` (after the owner capture, before the first await) it reads the session's id, start, readiness, `plannedSnapshot` and `readinessDrop` into locals; a state with no `sessionId` (a state not made by `startWorkout`, as some tests seed it) writes no record. Inside the existing loop, in the same synchronous block where it already reads the exercise and its sets, before its `if (exerciseSets.isEmpty) continue;`, it adds the exercise's `final` entry (D1) to a local list; after `logExercise` returns it sets `write_failed`. Nothing else in the loop changes. A test seam `debugBetweenExerciseSavesGate` (a `Completer`, null in production, awaited after each `logExercise` only when set) lets a test act between two exercises.

After `markCompleted` returned success and BEFORE `afterCompletion` (round 2 asked for this order: the record does not depend on the bookkeeping, so a throwing bookkeeping step cannot lose it), the owner is checked again and `WorkoutWriteService.recordSessionChanges({date, session, expectedOwner})` runs. The call site is wrapped in its own `try`/`catch` (event `session_changes_write_failed`), so even an unexpected throw from building or recording the session can never skip `afterCompletion` (streak, badges, rank). The writer:

- under the same date lock as `markCompleted`; refuses when the Hive owner is not `expectedOwner`;
- reads `session_changes_<date>` through the rule file. A stored value with `v` above 1 is never rewritten (the write is refused, event `session_changes_newer_version`, LOW); a session entry it cannot read is carried through unchanged and is not counted by the cap; otherwise it adds the session or replaces one with the same `id`, orders, keeps the newest 10 readable sessions, and puts the whole value (unknown keys kept);
- fires no sync (OI-718 adds the push and its trigger);
- never throws: a failure returns `WriteResult.fail` and the caller logs `session_changes_write_failed` (LOW). The completion itself is never failed by it.

`completed_at` = `utcInstantStamp(nowWall())` (`lib/core/services/custom_food_rules.dart:481`) at the record; `started_at` the same stamp of `sessionStartedAt`. The date is the session date of F3: a session started at 23:50 IST and finished at 00:10 IST is dated the finish day, as its logs are.

### D6. "Plan must" item 3, and the limits

- **A second completion of the same day.** Each Active Workout session that saves adds its own entry; review mode never writes (F3). `wlog_` is replaced as before and `exlog_` rows merge (F3); the store keeps the sessions apart.
- **A deleted or moved exercise log.** The store records the session as it was saved; a later `deleteLog` or coach move leaves it unchanged.
- **An account switch.** Owner captured before the first await, checked before the record, refused inside the writer.
- **A failed `markCompleted`, or the app killed between the mark and the record.** No record: "not recorded" (the event `active_workout_mark_completed_failed` exists today). Never a record of a day that is not marked done.
- **A change made during the save** (the loop reads the live session) reaches the save and the record in the same way: the record lists what the loop visited and sent, so the two always agree.
- **A session reset by an auth event.** `build()` watches `authUserIdTokenProvider` (:1718), which re-emits on token refreshes; its value is the user id string, and a Riverpod `Provider` notifies its dependents only when the new value differs, so only an account change resets a session (then no record: "not recorded"). The build reads this rule against the Riverpod version in `pubspec.lock` before relying on it.
- **A retry after a failed save.** A failed `logExercise` does not throw (the loop logs it and continues, :2634-2641). If the save throws (an exception out of a writer, or the bookkeeping after the record), `_completing` is reset (:2503) and the user can finish again; a second record with the same id replaces the first; its `sent` can differ from the first one's, because `logExercise` drops a set inside its 60 s duplicate window.
- **Other doors (F5).** Write nothing: "not recorded", never inferred from rows.
- **Until OI-718 lands** (it has: `docs/plans/athlete-state-as1c-session-changes-sync.md`) the store is on this device only; a reinstall in between loses it.

## Tests (tests first)

- **T1 (pure shape):** `test/features/train/session_changes_test.dart`: build and read round-trips with literal sessions; a malformed value, a non-Map, a `v: 2` value and a session with missing fields read as no sessions or are skipped without a throw; add, replace by id, the order by (`completed_at`, `id`), the cap of 10; unknown keys kept at every level; a non-numeric `sets` stored as null.
- **T2 (notifier, real box):** start a session (a Red day included, and a non-numeric `sets`), swap (both `swapExercise` branches), add, remove, plus and minus sets, a warm-up row, a checked row with no values, move, a chat-logged exercise, a re-opened one and a chat-logged one swapped in, finish; read `session_changes_<date>`: the exact value, with the id fixed through the id source. The timer tick keeps the new fields. Review mode writes nothing and its buttons still change the session as today; a session that saves nothing writes nothing (OI-361); a state with no `sessionId` writes nothing; two sessions on one day give two entries; an account switch at `debugBetweenExerciseSavesGate` stops the loop as today (no row of the first account in the second account's box) and writes no record; an account switch at `debugBeforeMarkGate` writes no record; a failed `markCompleted` (a test seam on the writer) writes nothing; a failed `logExercise` gives `write_failed: true`; a swap made at `debugBetweenExerciseSavesGate` appears in the record exactly as the loop sent it (mutant: build `final` from the state after the loop: red); a past plan day completed today is dated today; a finish across IST midnight is dated the finish day.
- **T3 (writer):** same id replaces, a new id adds, the 11th drops the oldest; two stamps in the same millisecond written in the two ISO forms order by instant; a `v: 2` value is not rewritten; an unreadable session entry is carried through and not counted; the owner refusal; unknown keys kept; a failed put returns fail and does not throw.
- **T4 (the two whole-box walks):** the inline rule of `daily_completion.dart:12` is extracted, unchanged, to a pure function the widget calls (`isCompletedWorkoutRowFor(raw, todayStr)`), and a row BUILT BY THE RULE FILE (`session_changes.dart`) does not make it true (the mutant adds a `date` and a `status` to the builder's value: red); the data export contains it (pinned, so a later filter is a decision, not an accident).
- **T5 (scans):** the rule file imports nothing from Flutter or Hive; no screen reads the store; every `ExerciseData(` constructor call (matched with a word boundary, so `SwapExerciseData(` is not one) other than `ExerciseData.copyWith` (:225, which forwards the field) leaves `plannedSlot` null: today `train_provider.dart:482`, `:510`, `:2118` (the swap branch: the slot is set after it, D3) and `swap_sheets.dart:39`, `:91`, `:211`; `startWorkout` sets the slot through `copyWith`; the save loop of `_persistCompletionWrites` still reads `state` (no snapshot: D4).

Mutation proof in a scratch worktree, one mutant at a time, every test file of T1 to T5 in each run; a compile failure is no proof:

- **The record in the save:** build `final` from the state after the loop; drop the entry of a skipped exercise (move it after the `continue`); never set `write_failed`; `sent` as the planned count; record before `markCompleted` / on its failure; record with no owner re-check; record after `afterCompletion`; the call site without its `try` (with a throwing writer seam); a record for a state with no `sessionId`; the account-switch stop removed from the loop (iterate a copy of the list).
- **Session state:** `plannedSnapshot` taken after the Red drop; `readinessDrop` slot off by one; a new field not threaded through `copyWith` (each of the four); `sessionId` reused by a DISCARD; `startWorkout` slots from the list before the duplicate drop.
- **Slot identity:** `swapExercise` slot set in one branch only; `addExercise` keeps the picker's slot; `copyWith` drops `plannedSlot`; `removeExercise` shifting slots.
- **The facts:** `checked` counting warm-ups; `warmups` counting unchecked rows; `warmup_rows` counting checked rows only; `chat` `'done'` for a re-opened entry; `chat_planned` from `chat_sets`; `sets` defaulted to 3 when it does not parse.
- **The writer:** replace without the id match (always add); the cap at 9 and 11; drop the newest; order by string; rewrite a `v: 2` value; drop an unreadable entry; count an unreadable entry in the cap; no owner check; a put failure that throws.
- **The rule file and the walks:** a reader that throws on a malformed value; the builder adding `date` and `status`; the extracted daily-completion rule changed (`||` for `&&`).

## Registry, docs

`docs/naming_conventions.md` §3.3 (the prefix) and §9 (session changes, planned, slot); `docs/sot_registry.yaml` a new concept `session_changes_store` (writer `recordSessionChanges`, reader the rule file; the save's snapshot noted on `workout_completion_status`); `docs/architecture/athlete-state.md` (Rules and Learned-facts rows; the D6 limits); `lib/features/train/CLAUDE.md` (a row); the design doc's split list item 3; the board: OI-717 closed by this landing; OI-718's text gains the pointer to the section below.

## Tier, reviews, landing

Tier L (a sync contract), blast radius `account` (F7). Two review rounds done; a confirming pass on this v3; then tests first, the build, the mutants, the local gate loop and whole-project analyze, CI, an independent code review, `land_pr.sh`.

## Rollback

`git revert` of the merge: the keys stay on devices and nothing reads them; the save loop is unchanged by this plan except for the entries it collects.

## Build (2026-12-21)

Built tests first as v3.2 says, with these choices the plan left open:

- `buildSession` takes the two stamps as strings (the save stamps them with `utcInstantStamp`), so the rule file imports nothing.
- `write_failed` is set through the pure `finalEntryWithWriteFailed` (a copy). The first build wrote `entry['write_failed'] = true` in the save, and the Hive field-drift gate (`check_hive_map_field_drift.dart`) read it as an `exlog_` field read. The gate was not allowlisted; the write moved out of the provider.
- `withSession` replaces a session by id as `{...stored, ...new}`, so the stored session's own unknown keys survive; its `planned` and `final` lists are the new ones. Unreadable stored entries are carried first, then the ordered readable ones.
- The reader reads a value only when `type` is `session_changes` and `v` is exactly 1. The writer refuses only a numeric `v` above 1; any other malformed value is replaced, its unknown top-level keys kept.
- Test seams: `ActiveWorkoutNotifier.debugSessionIdSource`, `debugBetweenExerciseSavesGate`, `debugBeforeSessionChangesRecord` (throws inside the record's try), and `WorkoutWriteService.debugMarkCompletedResultForTests`.
- T4 extracted both walks unchanged into `lib/features/profile/services/workout_box_walks.dart` (`isCompletedWorkoutRowFor`, `exportedWorkoutRows`). Every SoT registry line cite of the five changed `lib/` files was shifted through the diff hunks (66 moved, none fell inside a changed hunk).
- Riverpod: `flutter_riverpod` 3.3.1 / `riverpod` 3.2.1 (`pubspec.lock`). `Provider.updateShouldNotify` is `previous != next` (`riverpod-3.2.1/lib/src/providers/provider.dart:349`), so a token refresh that keeps the user id does not reset a session (D6).

Tests: T1 `test/features/train/session_changes_test.dart` (16), T2 `test/contracts/session_changes_store_behavioral_test.dart` (19), T3 `test/contracts/session_changes_writer_behavioral_test.dart` (10), T4 and T5 `test/contracts/session_changes_walks_and_scans_test.dart` (11). Mutation proof on the code as fixed after the code review: 55 mutants (the plan's list, plus the drop's `?? 3`, the chat count, the id tie-break, an unreadable new session, the reader's version check, the copy helper, and one for each code-review fix), one at a time in a scratch worktree, every test file in each run: all red, in one log. Driver and log kept in the session scratchpad (`as1cs/mutate.py`, `mutate_final.log`).

**After the code review** (`docs/reviews/8f6b652bf-review.md`): a stored session entry with a non-String key is unreadable, so it is carried and hides no other session; a non-String top-level key is dropped instead of making the write throw; a second stored copy of the added id is dropped; the constructor scan reads every file of `lib/`; a test proves the record waits for a `markCompleted` of the same day (one date lock).

## Carried to the OI-718 plan (the cloud copy)

Every cloud finding of rounds 1 and 2, so the next plan starts from them: a table keyed `(user_id, id)` referencing `public.users(id)` on delete cascade (`delete-account` removes `public.users` through the `auth.users` cascade, migration 039: round 2 checked), RLS select/insert/update own rows, checks `payload->>'id' = id::text` and a size cap with a stated client behaviour, an `updated_at` touch trigger, the repository's migration conventions (header, `lock_timeout`, a verification block, anon revoke plus REVOKE TRUNCATE / REFERENCES / TRIGGER, no `rls` or `security definer` words in the file name or comments), the migration draft process (the PR's Supabase Integration Tests job stays red until the apply); the push as a new `SyncSkipDomain` with its own switch and per-session index keys, placed in the workout fan-out AND in `weeklyFullSync` (`sync_service.dart:1602` lists its own helpers), the pinned fan-out tests (`sync_fanout_contract_test`, `sync_template_before_schedule_order_test`, `sync_skip_index_test`, the journey reset), `recordSessionChanges` firing the sync after its put; the restore on every path that needs it (F9), through a second writer under the same date lock, validating the user-writable payload (malformed and `v: 2` rows), recording restored sessions in the skip index, `restore_session_changes` in `kNotSweptOpTypes`, the restore-completeness test and a restore-then-cap re-trim test; the `*ForSyncDomain` restore entry, and no Edge Function change or bundle `schema_version` bump; Gate G1 (every `.upsert(` inside `pushIfChanged`); the FK target pinned in the migration test; Gate 42 (a `behavioral_test_path` on the new registry concept); the context budget re-measured; the upsert form (`ignoreDuplicates` or a touch trigger for `updated_at`, one chosen); a token-change reset of the session (D6) never loses a recorded session; the kill switch `disable_session_changes_sync`; the OI-310 gate (F10: met; OI-310's "Blocked on" line corrected there); the founder's go for the apply.

## Review log

**Round 1 (2026-12-20, two context-blind seats on v1, both `needs-changes`, no P0).** Reports: `as1cs/review_r1_A.md`, `as1cs/review_r1_B.md` (session scratch). Folded into v2 (the D and T numbers below are v2's; v3 renumbered the design and moved the cloud items to "Carried to the OI-718 plan"):

- R1A-1, R1B-4, R1A-5 (the cut rule counted chat-logged and re-opened exercises and could not tell a minus-button cut from an unlogged set): D1's `chat` field, D3's split into sets cut / added / left undone / skipped / done in chat.
- R1A-2 (no holder for planned, the drop, the id and the start): D4's fields, threaded through `copyWith`, with a timer test.
- R1A-3 (F6 false; T4 would pass for the wrong reason): F6 rewritten from the code; T4 now tests the two real whole-box walks.
- R1A-4, R1B-8 (`plannedSlot` could not be cleared; the slot index; both swap branches): D4.
- R1A-6, R1B-6 (the session can change during the save; `saved` counted failed writes): D5's guards and `saved` from the writes.
- R1A-7, R1B-9 (the clock, the stamp form, IST midnight): D5, T2.
- R1A-8, R1B-10 (a failed mark; the sync fired before the record): D6, D8.
- R1A-9 (review mode): T2.
- R1A-10, R1B-7 (Gate G1, the skip domain's switch and index keys, the pinned lists, the journey reset, the not-swept list, the context budget): D8; the budget is re-measured at each landing.
- R1B-1 (the restore was not on the single-call path): F9, D8.
- R1B-2 (the restore merge raced the record): D8's second writer under the date lock.
- R1B-3 (the OI-310 gate): F10, read from the code and the closure ledger: the gate is met; the board text is stale.
- R1B-5 (migration conventions): D7.
- Seat A's P3 (a second session overwrites the first's exercise rows): false; `logExercise` merges (F3).
- Open points, both seats: planned before the drop (D2); the cap of 10 kept, per day, applied by both writers, ordered by (`completed_at`, `id`); the `ExerciseData` field over an index-keyed list (a move carries objects).

**Round 2 (2026-12-21, one fresh seat on v2, `needs-changes`, no P0, 2 P1, 6 P2; report `as1cs/review_r2.md`, D3 simulation `as1cs/d3.py`).** It confirmed F1 to F10 (F10: the OI-310 gate is met by the design's own words; the delete-account cascade reaches a table on `public.users`). Folded into v3:

- R2-1 (P1): the five guards broke review mode (`_completing` stays true after a save). Removed; the save reads one snapshot instead (D4, D5; T2, T5).
- R2-2 (P1): the push is not swept unless added to `weeklyFullSync`; the pinned fan-out tests. Carried to the OI-718 plan.
- R2-3, R2-4, R2-5, R2-8 (the derived rule: re-opened chat entries, a failed write read as a skip, a swapped slot compared with another exercise's count, plus after the Red drop, the 40-entry cut): the rule is cut from this plan; D1 stores the facts that settle each (`write_failed`, `chat_sets`, the slot's planned count in `planned`, `readiness_drop`, no cut).
- R2-6, R2-7 (migration conventions and draft process; the restore trusting the payload): carried to the OI-718 plan.
- P3s: `saved` (renamed `sent` in v3.1) counts what was sent (D1); v3 placed the record after `afterCompletion` (v3.1 moves it before, as round 2 asked); F9's prose fixed; T2's id source and mark-failure seam; the non-numeric `sets` stored as null.
- §4.12.1: two rounds kept finding material issues across both halves, so v3 is cut to the device store, the smallest piece that converges.

**Confirming pass on v3 (2026-12-21, one fresh seat, `needs-changes`, no P0, 3 P1, 5 P2, 6 P3; report `as1cs/review_r3.md`).** F1 to F10 true. Folded into v3.1:

- R3-1 (P1): the snapshot let an account switch during the save write the first account's sets into the next account's box (today the live read stops the loop). The snapshot is removed; the record is collected inside the unchanged loop (D4, D5; T2's two account-switch cases).
- R3-2 (P1): "rows left unlogged" was not computable: D1 adds `checked` and `warmups`.
- R3-3 (P1): no seam inside the loop: `debugBetweenExerciseSavesGate` and the mutant in T2.
- R3-4: no `sessionId` writes no record (D5, T2). R3-5: the writer's rule for `v` above 1 and unreadable entries (D5, T3). R3-6: the scan exempts `copyWith` (T5). R3-7: `chat_planned` (D1). R3-8: the daily-completion rule extracted unchanged (T4).
- P3s: the record moves before `afterCompletion` with the reason (D5); `sent` in place of `saved` (D1); ordering by parsed instant (D1, T3); net state, not acts (D1); how `startWorkout` finds the dropped slot and the `?? 3` difference (D3); the carried section completed.

**Second confirming pass on v3.1 (2026-12-21, one fresh seat, `converged`, no P0 or P1; report `as1cs/review_r4.md`).** It confirmed F1 to F10, every R3 finding closed, the save loop unchanged and the account-switch stop kept, and every cloud finding in the carried section. Folded into v3.2:

- R4-1: `warmup_rows` (D1). R4-2: the record's call site in its own `try` (D5). R4-3: T5's constructor list read from the code with a word boundary. R4-4: the mutant list written (Tests).
- R4-5: the four `workout_repository.dart` walks (:902, :1125, :1199, :1225) also filter `type == 'workout_log'`; F6's two whole-box walks stand. R4-6: the token-change reset stated in D6 and carried; the upsert form carried. R4-7: a retry's `sent` (D6). R4-8: T4's mutant targets the builder.
