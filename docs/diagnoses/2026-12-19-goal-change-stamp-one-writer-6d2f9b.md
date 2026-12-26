---
bug_id: 6d2f9b
date: 2026-12-19
batch: captains-log-as1b2 (OI-306, device half)
status: fixed_in_code
blast_radius: platform
symptom: >-
  The profile's "day the goal last changed" (goal_changed_at) was written by ONE of the doors that can change the goal, the coach's goal switch, as the phone's
  local time with no zone, and on every call of that switch, changed goal or not. A goal changed in Edit Profile, or by a restore from another device, left no
  date at all. So nothing could restart a weight trend at a goal change, and the coach's context carried a date that was missing, false ("now" after a
  same-goal call) or readable as the wrong day. FIXED IN CODE, DARK: the fix runs only with configBox['enable_goal_change_stamp'] on (default OFF, because the
  key reaches the model's prompt and a prompt-visible change ships off); until the flip commit the behaviour above is still what users get.
concept: goal_change_stamp
sot_registry_entry: goal_change_stamp (new concept, domain auth_profile)
writers:
  - { file: lib/features/profile/services/goal_change_stamp.dart, method: "withGoalChangeStamp (the one rule that decides the key)", line: 68 }
  - { file: lib/features/profile/services/profile_write_service.dart, method: "_stamped (applies the rule under the profile lock; flag OFF returns the map untouched)", line: 207 }
  - { file: lib/features/profile/services/profile_write_service.dart, method: "updateProfile (full replace; now reads the stored profile so the stamp survives)", line: 65 }
  - { file: lib/features/profile/services/profile_write_service.dart, method: patchProfile, line: 95 }
  - { file: lib/features/profile/services/profile_write_service.dart, method: patchProfileWith, line: 126 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_executeSwitchGoal build function (the old three keys only while the flag is OFF)", line: 1602 }
readers:
  - { file: lib/features/profile/services/goal_change_stamp.dart, method_or_widget: "goalChangeDayKey (the stamp as an IST day)", line: 108 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getGoalChangedAt (the coach snapshot key goal_changed_at)", line: 2001 }
hive_key_prefix: null
hive_key_formula: "userBox['profile']['goal_changed_at'] (a UTC instant ending in Z when written by the rule); the flag is configBox['enable_goal_change_stamp']"
sync_methods:
  - none changed (the profile push sends an explicit field map that does not carry the key; the coach snapshot carries what _getGoalChangedAt returns)
restore_methods:
  - "_restoreUserProfile and hydrateFromCloud are unchanged callers of updateProfile: with the flag on, a cloud goal that differs from the device's is stamped at restore time"
cloud_table: null
cloud_columns: null
contract_test_path: test/contracts/goal_change_stamp_writer_to_reader_test.dart
ist_handling:
  - "goal_changed_at is an INSTANT, stored as UTC with Z (utcInstantStamp, docs/naming_conventions.md: an _at field is an absolute UTC instant); the reader turns it into an IST day with istDateStr"
  - "a stamp with no zone (the old coach writer's, only on the phone that wrote it) is read as that phone's local time; a bare date is refused, because it would parse as local midnight"
  - "the stamp uses the app clock nowWall(), so the dev clock and the tests move it"
provider_invalidations:
  - none (the stamp has no provider; the callers' existing invalidations are unchanged)
telemetry_op_types:
  success: []
  failure: [profile_write_service_goal_stamp]
cross_account_guard: "unchanged: the rule runs inside ProfileWriteService's lock on the open user box; patchProfileWith still checks stillOwner() before the box is read"
forbidden_patterns_checked:
  - { pattern: "'goal_changed_at':\\s*DateTime\\.now\\(\\)\\.toIso8601String\\(\\)", absent: false, scope: "tool_dispatcher.dart keeps the old line inside its flag-OFF branch only, on purpose (the old path, deleted by the flip); no other file in lib/ has it" }
  - { pattern: "goal_changed_at", absent: true, scope: "supabase/functions/ (no server code names the key)" }
proposed_fix: >-
  One pure rule, withGoalChangeStamp(stored, next, now), applied by the one profile writer under its lock to the map of every profile write: a change of the
  user's goal stamps now as a UTC instant; otherwise a stored stamp is kept (a full replace cannot erase it); otherwise the caller's own non-empty string is
  kept and anything else under the key is removed. A change needs a goal on both sides after the legacy table: a first goal, the legacy heal and an unknown
  token are not changes. The coach's goal switch stops stamping and writes goal_changed_via / previous_goal only on a real change. goalChangeDayKey reads the
  stamp as an IST day, and the coach snapshot hands the model that day. Everything sits behind enable_goal_change_stamp (default OFF, three product reads,
  set only by the debug dev panel); with it off the three touched places run the code they ran before.
regression_test_planned:
  - test/contracts/goal_change_stamp_writer_to_reader_test.dart (flag ON; the rule's table, the real ProfileWriteService on real Hive through each of its four write methods, writer to reader, source scans)
  - test/contracts/goal_change_stamp_flag_off_identity_test.dart (flag absent, false and three non-bool values; each write equals a literal built the old way)
  - test/contracts/goal_target_weight_two_doors_behavioral_test.dart (the real coach tool, flag OFF and ON)
  - test/ai_coach/closeout_snapshot_keys_test.dart (the coach snapshot, flag OFF and ON)
  - test/contracts/legacy_goal_heal_behavioral_test.dart (the heal writes no stamp), test/sync/restore_write_if_changed_test.dart (a restore that changes the goal stamps once; an unchanged restore still skips its write)
  MUTATION PROOF (self-attested; driver in the session scratchpad, every replacement required to match exactly once, the file restored from memory, run with TZ=Asia/Kolkata because the
  "zone-less stamp read as UTC" mutant is invisible on a UTC machine): 49 mutants, each applied alone, 49 red, none survived, none failed to compile or to apply: the flag (polarity, an unopened box, non-bool values, the check removed from or forced in each of its three readers: 9), the service (the stamp step removed from each of the three methods, no read of the stored profile, the machine clock, the belt removed or silent: 8), the rule (stamp always / never, a first or an erased goal as a change, local time, the caller's stamp winning, no carry-forward, step 3, the legacy table missing or on one side only, isKnown, an empty stamp, the input modified: 15), the reader (UTC day, a zone-less stamp as UTC, a bare date accepted, the length test: 4), the coach tool with the flag on (4) and off (5), the snapshot reader on and off (4).
related_bugs:
  - 9c1e4b  # custom food created_at: a local time with no zone written into an _at field (OI-652); the fix helper utcInstantStamp is reused here
  - f3d704  # the completion tile's created_at: the same class, fixed by stamping UTC at the writer
recurrence: |
  Third instance of the class "DateTime.now().toIso8601String() into an _at field" (f3d704, 9c1e4b; memory feedback_local_time_stamp_into_an_at_field_recurs). The known-good fix is applied:
  stamp UTC with a Z at the ONE writer through the existing helper, and make the reader work on the instant. It is also an instance of writer/reader drift: four doors change the goal
  (Edit Profile, the coach switch, a restore, onboarding) and one of them wrote the key. The structural answer is that no door writes it any more: the single profile writer decides it
  from the stored and the new goal. OI-306's remaining halves (the flip of the flag; the cloud column and sync in AS6d) are recorded there.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "goal_change_stamp.dart, goal_change_stamp_flag.dart, profile_write_service.dart, tool_dispatcher.dart, ai_snapshot_builder.dart, dev_panel_screen.dart; flutter analyze --no-fatal-infos on the whole project: no warning or error." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "the behavioural tests write and read the real userBox profile through each ProfileWriteService method, the coach tool, the heal and the restore, with the flag off and on." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no user_profile column for the key (backups/live_schema_columns.json and supabase/migrations/: no hit); none added. The sync half is AS6d (OI-306)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "the key reaches the cloud only inside user_daily_snapshots.snapshot_json (read-only check for OI-306 on 2026-10-04: the key present with a null value in every row); no server code reads it; unchanged while the flag is off." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function changed; no file under supabase/functions/ names the key." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "docs/snapshot_contract.yaml: goal_changed_at is prompt_passthrough with no server reader; the snapshot test reads the value the coach functions would receive, flag off (the raw string, as before) and on (the IST day)." }
impact_analysis: >-
  With the flag off (every build until the flip commit): nothing changes for any user; the stored profile, the coach tool's write and the coach snapshot are what they were, which the
  flag-off tests compare against literals. With the flag on (debug builds through the dev panel, then everyone after the flip): a goal changed in Edit Profile or by a restore gets a date;
  a same-goal coach call no longer moves the date; the date is a UTC instant; the coach is told the India-time day. Old stamps stay as they are and are read as local time. No count,
  streak, price or target changes. The stamp is device-local: a reinstall or a sign-out loses it until AS6d. The first screen that uses the day is AS1b3's forecast (dark, OI-711).
---

# The goal-change date had one writer of four, wrote local time, and wrote when nothing changed (OI-306 device half, 6d2f9b)

**State: fixed in code, switched off.** The fix is active only with `configBox['enable_goal_change_stamp']` on. The default is OFF, the only way to turn it on is
the debug-only dev panel, and the flip is its own commit (`docs/ship_dark_pending_review.yaml`, OI-306, the plan's Design 6).

## Root cause
`goal_changed_at` was a by-product of one tool. `_executeSwitchGoal` (`tool_dispatcher.dart`) added three audit keys to the patch it handed
`ProfileWriteService.patchProfileWith`: `'goal_changed_at': DateTime.now().toIso8601String()`, `goal_changed_via`, `previous_goal`, outside any condition, so a
switch to the goal the profile already had stamped "now". The string has no zone. The other doors that change the stored goal never wrote the key: Edit Profile
(`edit_profile_screen.dart`, which sends `primary_goal` on every save), the restore and the first-sign-in merge (full replaces through `updateProfile`), and
onboarding. The one reader, the coach snapshot's `_getGoalChangedAt`, passed the raw string into the model's context.

The single profile writer existed (`ProfileWriteService`, one lock, every profile write except two key-preserving direct writers) but had no rule about the goal.

## Fix
The rule moved to the writer. `lib/features/profile/services/goal_change_stamp.dart` holds four pure functions: `storedGoalOf` (a known token, a legacy token read
as the goal it was renamed to, anything else no goal), `isGoalChange` (a goal on both sides, and they differ), `withGoalChangeStamp` (the three steps in
`proposed_fix`), `goalChangeDayKey` (the IST day). `ProfileWriteService._stamped` applies the rule to the map of every write, inside the lock; `updateProfile`
reads the stored profile for it, so a full replace keeps a stored stamp. The coach tool keeps its two coach-only keys, on a real change only. The snapshot hands
over the day.

Decisions that are easy to get wrong, each tested:
- **The legacy heal is not a change.** It is the app renaming a retired goal; after a failed push it repeats at every launch (the cloud brings the legacy token
  back, the heal moves it again), and Edit Profile opens an unhealed goal on its healed value. A stamp there would restart the trend window again and again.
- **A first goal is not a change**, and neither is a stored value that is not a known token (Edit Profile opens it on Maintain and writes it on every save).
- **`isGoalChange` is not `GoalChange.goalChanged`.** The second decides the target recompute and is true for a first goal and a legacy rename.
- **The stored stamp beats the caller's** when the goal did not change: the stored profile is read under the lock, the caller's map may be older.
- **The read of the stored profile is outside the belt**; only the pure rule is inside it. Where the read throws, the put would throw too, and the method reports once.
- **The coach is given a day, not an instant.** A model handed `2026-12-19T19:00:00.000Z` reads 19 December when it is 20 December in India.

Stated limits: a restore that changes the goal stamps restore time (later than the true change, never earlier); the stamp is device-local, so it is lost on a
reinstall or a sign-out until AS6d syncs it; a goal erased and set again is a first goal.

## Why it ships off
The coach snapshot key `goal_changed_at` goes into the model's prompt (`docs/snapshot_contract.yaml`, `prompt_passthrough: true`), and the programme's design
principle 6 ships every prompt-visible change switched off with the old path kept. With the flag off the service returns the caller's map before reading
anything, the coach tool writes its three old keys, and the snapshot reader runs its old body.

## Tests
See `regression_test_planned`. The flag-ON tests fail on the code before this fix (no stamp from Edit Profile's door, a stamp after a same-goal coach call, a
stamp with no `Z`); the flag-OFF tests pass on both. The zone-less reader case states its expectation by hand from the machine's offset, never with the reader's
own arithmetic.

## Code review (B-pass, 2026-12-20, `docs/reviews/ef3fff329-review.md`)
Two seats on commit `ef3fff329`, seven findings, all P3, all fixed in the next commit on the branch. The second seat ran only what the first had left
unrun (about twenty more mutants, a probe of the pure functions on inputs no test named, about seventy line cites by hand, the changed docs sentence by
sentence).

1. The flag-OFF snapshot body CASTS both keys, and no test stored a value that is not a String, so a body that stringified instead passed. Fixed: an OFF
   test in `test/ai_coach/closeout_snapshot_keys_test.dart` pins the throw of each cast (the behaviour before this landing).
2. and 7. `docs/snapshot_contract.yaml`: the `writer_line` hint of `goal_changed_at` was stale, and so were all 56 (on `main` already, by 6 to 27
   lines; no gate reads the hint). Every one re-derived from the builder; the header's dead test path repointed. One registry cite stale on `main`
   (`docs/sot_registry.yaml`, the coach's `current_plan` splice: line 1366 and "the second put at line 1581") now points at the two puts (1465, 1713).
3. The dev panel's new method had been inserted between `_toggleBodyMeasurements` and that function's doc comment. Moved above the comment.
4. A dev-panel toggle that stored the String `'true'` survived every test: the panel would show ON while every reader stayed OFF, and the device check
   before the flip would have tested nothing. Fixed by structure, not by a pattern on the panel's source: the write now sits beside the read
   (`GoalChangeStampFlag.debugSet`, `lib/features/profile/services/goal_change_stamp_flag.dart`), a round-trip test proves the two agree (ON stores the
   bool, OFF deletes the key), and source pins say the panel flips through that one write and nothing else in `lib/` writes the key.
5. "The read of the stored profile is outside the belt" had no test: moved inside, the failing read was reported twice. Fixed: a test closes the user box
   with the flag ON; `updateProfile` fails and the reports are exactly `['profile_write_service_update_profile']`.
6. `goalChangeDayKey` was not total: the last instant a `DateTime` holds parsed and then threw in the IST shift (into the coach snapshot build), and
   `9999-12-31T18:30Z` gave the key `10000-01-01`. No writer produces either. Fixed: an instant whose UTC year is outside 1 to 9998 is unreadable (null).
Also: `a patch that does not name the goal keeps the stamp` passed with the flag off too; it now has a step in which the patch carries its own stamp and
the stored one wins.

Mutation proof of these fixes (rule 21; each mutant alone, `TZ=Asia/Kolkata`): 13 new mutants, 13 red after one more test (the mutant "the year bound
read from the phone's calendar year" first SURVIVED: the bound was only tested with `Z` stamps; a zone-less case with a hand rule on the machine's
offset was added, run under IST, UTC and UTC+14). The 49 mutants of the build were run again on the fixed code (the reader mutant "UTC day" re-keyed to
the new return line): see the commit message for the counts.

With the flag forced ON in a separate copy, the tests that fail are the ones that hold the OFF path, listed on OI-306 for the flip.
