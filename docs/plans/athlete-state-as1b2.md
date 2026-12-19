# AS1b2 (OI-306, device half): the goal-change stamp, written in one place

Landing AS1b2 of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` (§5, the AS1b block as split on 2026-12-19; founder decisions 18 and 25). Branch / worktree `as1b2-goal-change-stamp` (base `main` `1496347fe`, AS1b merged). Execution mode: **inline**, one PR. Version: **v2.2** (v2.1 confirmed by a fifth seat, which wrote the record `docs/plan-reviews/as1b2-goal-change-stamp.md` and left two one-line P2, folded; plan review #1: seat A converged with four P2, seat B needs-changes with one P1 and six P2, answered in v2; plan review #2 on v2, two fresh seats: both converged, thirteen P2 and one note, folded here without changing a rule; every finding has a row in the review log).

## What this landing is, in plain words

The app keeps one date on the profile: "the day the goal last changed" (`goal_changed_at`). The weight trend of AS1b restarts its window on that day (`weightTrend(..., sinceKey:)`), so a Cut that became a Build is never read as "moving the wrong way".

Today that date is wrong in three ways (OI-306, each read again for this plan, F1 to F4):

1. Only the coach's goal switch writes it. A goal changed in Edit Profile, by the legacy goal heal or by a restore leaves no date.
2. The coach writes it even when the goal did not change.
3. The coach writes the phone's local time with no zone (`DateTime.now().toIso8601String()`), in a field whose name says "an absolute instant". This is the third time this defect class appears (diagnoses `9c1e4b`, `f3d704`; memory `feedback_local_time_stamp_into_an_at_field_recurs`).

The fix: the one profile writer (`ProfileWriteService`) compares the stored goal with the goal about to be stored, under its own lock, and stamps the date itself. No caller stamps. One pure function holds the rule; one pure function reads the stamp back as an IST day.

**It ships switched off.** The stamp is not only a device fact: the coach snapshot carries the key `goal_changed_at`, and both coach functions put the whole snapshot into the model's prompt (`docs/snapshot_contract.yaml:660-666`, `prompt_passthrough: true`). So this landing changes what the coach is told, and the design's principle 6 says every prompt-visible change ships off, with the old path kept until the flip. The whole change sits behind ONE device flag, `enable_goal_change_stamp`, default OFF. With the flag off the app writes and reads exactly what it does today (proved by tests, T0). The flip is its own commit with its own x2 review and B-pass, deletes the old path, and comes before the flip of `enable_one_forecast` (AS1b3), which needs the stamp.

Nothing a user sees changes in this landing, with the flag off or on. With it ON the stamp has two readers: the coach snapshot (Design 3b) and `goalChangeDayKey`, whose first caller in the app arrives with AS1b3 (OI-711, dark behind its own flag).

**Out of scope, each with its owner:** the cloud column and the push / restore of the stamp (AS6d, OI-306 stays open for it); the screens (AS1b3, OI-711); the flip of the flag (its own commit, tracked in `docs/ship_dark_pending_review.yaml` and on OI-306); `primary_goal_updated_at`, the zero-writer fallback key (it is read only as a fallback in `_getGoalChangedAt`; deleting the fallback changes the coach snapshot reader and belongs with the sync half, where the server-side name is chosen: stays on OI-306, said in its note).

## Facts (read 2026-12-19 at `1496347fe`)

| # | Fact |
|---|---|
| F1 | `ProfileWriteService` (`lib/features/profile/services/profile_write_service.dart`, 215 lines) is the one writer of `userBox['profile']`. Four public write methods, all under one lock (`_withLock`, `:200`): `updateProfile` (`:61`, a FULL REPLACE of the caller's map, does not read the stored profile), `patchProfile` (`:88`, merge `{...base, ...patch}` at `:96`, reads the stored profile inside the lock), `patchProfileWith` (`:119`, merge at `:137`, reads inside the lock after `stillOwner()`), `updateField` (`:156`, calls `patchProfile`). Each stamps `updated_at = nowWall().toUtc().toIso8601String()` and calls `_afterPut()`. |
| F2 | Two writers put the profile directly, outside the service: `auth_session_bootstrapper.dart:451` (`stampOnboardingCompletedAt`: spreads the stored map, sets one key; it writes through a local `profileBox`, which the gate's pattern `userBox.put('profile'` does not match) and `body_fat_default_healer.dart:73` (nulls one key; on the allow-list of the gate `scripts/check_profile_write_service_only.dart`, `:50-53`). `grep "put('profile'" lib/` finds no other. Neither can change the goal, and both keep every other key, so both keep a stored stamp. |
| F3 | The only writer of `goal_changed_at` is the coach's goal switch, `tool_dispatcher.dart:1593-1597`, inside its `patchProfileWith` build function: `'goal_changed_at': DateTime.now().toIso8601String()`, `'goal_changed_via': 'ai_coach'`, `'previous_goal': oldGoal`, all three UNCONDITIONAL (also when `change.goalChanged` is false). `goalChange` (`goal_change_patch.dart:174`) computes `goalChanged = stored['primary_goal'] != newGoal` (`:183`). |
| F4 | Readers of the stamp: `ai_snapshot_builder.dart:1994-1997` `_getGoalChangedAt` (`profile['goal_changed_at'] as String? ?? profile['primary_goal_updated_at'] as String?`, passed through unparsed into the coach snapshot at `:332`); `ai_coach_repository.dart:322` holds a null placeholder for the key. `goal_changed_via` and `previous_goal` have no reader in `lib/`. No file under `supabase/functions/` names any of the four keys; no `user_profile` column exists for them (`backups/live_schema_columns.json`, `supabase/migrations/`: no hit); the profile push sends an explicit field map (`sync/sync_profile.dart:176-260`) that does not carry them. So on the PROFILE the stamp is device-local: it is lost on a reinstall AND on a sign-out (the user boxes are wiped) until AS6d. It does leave the device by one road: the coach snapshot (`ai_snapshot_builder.dart:332`), which goes into the model prompt of `ai-proxy` / `ai-media-proxy` and is stored whole in `user_daily_snapshots.snapshot_json` by `daily-snapshot` (`docs/snapshot_contract.yaml:12-27`, key entry `:660-666`: `prompt_passthrough: true`, `readers: []`). No prompt text and no server code names the key. |
| F5 | Paths that can change the stored goal, with the method they use: Edit Profile `_save` (`edit_profile_screen.dart:2146` puts `'primary_goal': _goal` in `updates` on EVERY save, changed or not; written through the notifier's patch, `profile_provider.dart:107` -> `patchProfile`); the coach switch (`tool_dispatcher.dart:1576`, `patchProfileWith`); the legacy goal heal (`legacy_goal_healer.dart:86`, `patchProfileWith`; `strength` -> `build_muscle`, `recompose` -> `lose_fat`, with recomputed targets); the restore (`sync/sync_profile.dart:1023`, `updateProfile(merged, skipSync: true)`, `merged` spread from the stored map read at `:936`, outside the lock, cloud non-null wins); the first-sign-in merge (`auth_session_bootstrapper.dart:915`, the same shape); onboarding (`onboarding_provider.dart:586` -> `saveProfile` -> `updateProfile`, a FRESH literal map, `:537` sets the goal). The new-user stub (`auth_session_bootstrapper.dart:1122`, `{id, email, created_at}`) has no goal. |
| F6 | The restore's write-if-changed guard (`sync_profile.dart:1014-1021`) compares the stored map with `merged` (both without `updated_at`) and skips an identical write. `merged` is spread from the stored map, so a stored stamp is in both sides: the new stamp cannot make an unchanged restore write. |
| F7 | `utcInstantStamp(DateTime now)` (`lib/core/services/custom_food_rules.dart:481`) is the existing "UTC instant with a Z" stamp, written for OI-652. `istDateStr(DateTime t)` (`lib/core/utils/ist_date.dart:94`) gives the IST day of any instant (a UTC value is shifted, a local value is converted to UTC first). `DateTime.tryParse` reads a string with no zone as the READING phone's local time. |
| F8 | Tier (`docs/blast_radius.yaml`): `profile_write_service.dart` is **account** (`:447`); `lib/features/ai_coach/**` is account (`:443`); a new file under `lib/features/profile/services/` is feature by the generic rule (`:727`); `docs/blast_radius.yaml` itself is platform (`:421`). With the two exact-path rules this landing adds, the branch is **platform**: plan review x2 with a record, `bpass: accepted` before the merge. |
| F9 | Tests that name the keys: `test/ai_coach/closeout_snapshot_keys_test.dart:167-191` (the reader's fallback order and null when absent; fixtures put the profile straight into Hive) and `test/contracts/goal_target_weight_two_doors_behavioral_test.dart:208-209` (after a REAL coach switch: `previous_goal == 'lose_fat'`, `goal_changed_via == 'ai_coach'`). No test pins that a same-goal call leaves no stamp. Tests that compare a whole stored profile after a write: `weigh_in_target_refresh_behavioral_test.dart:222` and `legacy_goal_heal_behavioral_test.dart:178,189` (neither write changes the goal or writes at all, so no new key appears). |
| F11 | `FitnessGoals` (`lib/core/constants/fitness_goals.dart`): five known tokens (`isKnown`, `:138`), three selectable (`selectableTokens`, `:124`), two legacy with their targets (`legacyTargets`, `:132`: `strength` -> `build_muscle`, `recompose` -> `lose_fat`). Edit Profile opens a stored goal that is not selectable after the legacy map on `general_fitness` (`goalFormSeed`, `edit_profile_screen.dart:69-72`) and writes the form's goal on every Save (F5). The coach tool refuses a non-selectable NEW goal (`tool_dispatcher.dart:1527`). |
| F12 | Flag precedent: `lib/core/services/measurement_flags.dart` (a `configBox` flag read in one getter; an unopened box or no Hive reads OFF). Dark flags are logged in `docs/ship_dark_pending_review.yaml`. |
| F10 | Live, read-only (project `dedsavbjuwgarrhphgnl`, read for OI-306 on 2026-10-04): `user_daily_snapshots` rows carry the `goal_changed_at` key with a null value in every row. No server reader. The app is not live in any store (CLAUDE.md §1): every account is a testing account. |

## Design

### 1. The rule (`lib/features/profile/services/goal_change_stamp.dart`, new, pure)

```
const kGoalChangedAtKey = 'goal_changed_at';
const kGoalChangeStampFlag = 'enable_goal_change_stamp';   // the flag's key; the read is in the flag file (Design 2)

String? storedGoalOf(Map<dynamic, dynamic>? profile)
bool isGoalChange(Map<dynamic, dynamic>? stored, Map<dynamic, dynamic> next)
Map<String, dynamic> withGoalChangeStamp(Map<dynamic, dynamic>? stored, Map<String, dynamic> next, DateTime now)
String? goalChangeDayKey(Map<dynamic, dynamic>? profile)
```

- `storedGoalOf`: `profile['primary_goal']` when it is a `String` that `FitnessGoals.isKnown` accepts, mapped through the legacy table (`FitnessGoals.legacyTargets[g] ?? g`: `strength` reads as `build_muscle`, `recompose` as `lose_fat`); else null. So the function returns one of the three selectable tokens or null. A string that is not a known token (junk from the cloud, an empty string) counts as NO goal: Edit Profile opens such a profile on `general_fitness` and writes it on every Save (F11), and that must not read as the user changing a goal. Never throws.
- `isGoalChange(stored, next)`: both `storedGoalOf` values non-null and different. A first goal (no stored goal: onboarding, the new-user stub, a restore onto a fresh install) is NOT a change: there is no earlier goal whose weigh-ins could be misread. A legacy token replaced by its healed token is NOT a change either, for three reasons. (a) It is the app renaming a retired goal, not the user deciding. (b) It can repeat: the heal's own doc comment (`legacy_goal_healer.dart:58-59`) says a failed push leaves the cloud on the legacy value, the next restore merges it back and the heal moves it again; a stamp on each pass would restart the trend window at every launch. (c) Edit Profile opens an unhealed goal on its healed value (`goalFormSeed`), so an untouched Save would otherwise stamp. The legacy tokens are not selectable since Unit 3B (`FitnessGoals.selectableTokens`, `:124`).
- `withGoalChangeStamp(stored, next, now)` returns the map to write, a copy of `next` with one key decided:
  1. `isGoalChange` -> `goal_changed_at = utcInstantStamp(now)`. A value the caller put in `next` is replaced.
  2. otherwise, the stored profile holds a non-empty `String` stamp -> that stored stamp. The stored profile is read under the lock, so it is the truth; a caller's map built from an older read (F5: the restore reads outside the lock) or a fresh literal (onboarding) cannot erase or roll back the stamp.
  3. otherwise the caller's own value is kept when it is a non-empty `String`; any other value under the key (null, an empty string, a number) is REMOVED from the result. So in what the service writes the key is always a non-empty string or absent.
  It reads only the two goals and the one key; it never throws (a non-Map value, a non-String goal or stamp count as absent).
  Stated edges, each a choice and each in T1: (i) a goal erased or replaced by junk and set again later is a first goal, so that re-set is not stamped (no caller in `lib/` erases a goal; the stored stamp of the earlier change stays). (ii) With no stored stamp and no change, a stamp the caller sends is kept: this is the door AS6d's restore will use. (iii) A stored stamp that is a non-empty string but not a readable time is carried like any other; the reader answers null for it and the next real change replaces it. (iv) A stored stamp that is not a string is not carried: it is dropped by step 3. (v) Step 2 lets a stored stamp beat a caller's stamp even when the caller's is newer, so edge (ii) serves a restore only on a device with no stamp: AS6d must change this step (a rule for two stamps) when it syncs the stamp; said on OI-306.
- `goalChangeDayKey(profile)`: the stamp when a `String` longer than a bare date (more than 10 characters) -> `DateTime.tryParse` -> `istDateStr`. Null for a missing, non-String, empty or unparsable stamp, and for a bare date (`2026-12-19` would parse as LOCAL midnight and could land on the day before in IST; no writer produces one, so it is refused rather than guessed). A date and time separated by a space (the form a Postgres text cast gives) is read like the `T` form; T3 pins what `DateTime.tryParse` does with it, so the plan does not rest on memory of the SDK. A stamp with no zone (written by the coach before this landing, only on the phone that reads it) parses as that phone's local time, which is what it was written as (F7). The function does not clamp a future day; its caller decides (AS1b's `weightTrend` already treats a `sinceKey` after today as "no window", pinned there). It is total (B-pass finding 6): an instant whose UTC year is outside 1 to 9998 is unreadable too, because the IST shift of a later instant gives a five-digit year and, at the last instant a `DateTime` holds, throws; no writer produces such a stamp, and a corrupted one must not throw into the coach snapshot.

### 2. The flag and the one place (`ProfileWriteService`)

The flag: `lib/features/profile/services/goal_change_stamp_flag.dart`, one getter in the shape of F12:

```
class GoalChangeStampFlag {
  static bool get enabled {
    try { return HiveService.instance.configBox.get(kGoalChangeStampFlag) == true; }
    catch (_) { return false; }   // no Hive, unopened box: OFF
  }
}
```

Default OFF: an absent key, a non-bool and a stored `false` all read OFF. Product code reads it in exactly three places, pinned by a count test (T6): the service's `_stamped`, the coach tool's build function, the snapshot reader. **Who can turn it on:** only the debug-only dev panel (`lib/features/dev/dev_panel_screen.dart`, a new row and toggle in the shape of `_toggleBodyMeasurements`, `:298`), so a release build cannot turn it on before the flip. The toggle writes through `GoalChangeStampFlag.debugSet`, which sits beside the flag's read and is proved against it (ON stores the bool `true`, OFF deletes the key; B-pass finding 4: a toggle that stored the String `'true'` would show ON and leave every reader OFF). `configBox` is cleared at sign-out (`user_repository.dart:1235`), so the flag falls back to OFF there, at the same moment the user boxes and the stamp are wiped. The device check of the ON path before the flip is therefore a debug build with the dev-panel toggle; said in the PR. The stamp does not sync as a profile field (F4), so a per-device flag cannot make two phones of one account disagree about a synced value.

A private step in the service:

```
Map<String, dynamic> _stamped(Map<String, dynamic> next, Object? Function() readStored) {
  if (!GoalChangeStampFlag.enabled) return next;          // OFF: today's map, and no extra read
  final stored = readStored();                            // outside the belt, see below
  try {
    final injected = debugFailNextGoalStamp;              // test seam, the shape of debugFailNextPatchWith
    if (injected != null) { debugFailNextGoalStamp = null; throw injected; }
    return withGoalChangeStamp(stored is Map ? stored : null, next, nowWall());
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'profile_write_service_goal_stamp'));
    return next;
  }
}
```

The rule is total, so the `catch` is a second belt: a failure of the stamp RULE can never fail a profile write. No input reaches it, so it has a test seam (`debugFailNextGoalStamp`, `@visibleForTesting`) and a test (T2: the write lands with the caller's map, one report). Its stated cost: in that case a full replace whose map lacks the stamp loses the stored stamp, which is today's behaviour of a full replace.

The READ of the stored profile is deliberately outside the belt. In the two patch methods it is the read they already make. In `updateProfile` it is new (flag ON only) and uses the getter the put uses (`userBoxGuarded.rawBox`, `hive_service.dart:278-286`): where it throws (no session, an owner disagreement, a sign-out wipe: the empty stub's `rawBox` throws a `StateError`, `guarded_box.dart:169-176`) the put would throw too, and the method's existing `catch` reports once (`profile_write_service_update_profile`) and rethrows, exactly as today.

The flag is read once per write by each of its readers, and a write cannot see two values of it: the coach tool's build function, the null-patch check, the merge and `_stamped` run with no `await` between them and `configBox.get` is synchronous.

- `patchProfile`: `merged = _stamped({...base, ...patch}, () => existing)` before `updated_at`.
- `patchProfileWith`: the same on its `merged`, placed AFTER `if (patch == null) return;` (`:136`), with `existing` (`:133`), so a refused or null write still writes nothing. `debugFailNextPatchWith` and `stillOwner()` run before it, unchanged.
- `updateProfile`: `stamped = _stamped(Map.from(profile), () => HiveService.instance.userBox.get('profile'))`. The closure is never called with the flag OFF; with it ON it runs inside the lock and inside the method's existing `try` (above).
- `updateField` goes through `patchProfile`.
- The method's doc comment ("written verbatim except for the `updated_at` stamp") is corrected.

`utcInstantStamp` is imported from `lib/core/services/custom_food_rules.dart` although that file is about food: it is the one existing "UTC instant with a Z" helper (`docs/naming_conventions.md:893`), and a second copy of a one-line rule is how this defect class came back three times.

### 3. The coach tool (`tool_dispatcher.dart:1593-1597`)

```
return <String, dynamic>{
  ...change.patch,
  if (!GoalChangeStampFlag.enabled) ...{            // OFF: today's three lines, verbatim
    'goal_changed_at': DateTime.now().toIso8601String(),
    'goal_changed_via': 'ai_coach',
    'previous_goal': oldGoal,
  } else if (isGoalChange(current, change.patch)) ...{   // ON: the service stamps; these two only on a real change
    'goal_changed_via': 'ai_coach',
    'previous_goal': oldGoal,
  },
};
```

`goal_changed_via` and `previous_goal` stay coach-only. They have no reader in `lib/` or `supabase/`; they are kept because deleting stored keys is a separate decision, and with the flag ON they are written by the same rule as the stamp. Stated: after a later change through another door (Edit Profile) the stamp is newer than these two, which still describe the last COACH change.

**Two rules that both say "changed", on purpose.** (They differ for a legacy rename and for a first or junk stored goal; T4 pins the rename through the tool, T1 the other two.) `GoalChange.goalChanged` (`goal_change_patch.dart:183`, raw `!=`) answers "does this write change the stored goal, so the targets must be recomputed"; it is true for a legacy token becoming its healed token and for a first goal. `isGoalChange` answers "did the user's goal change, so the weight trend must restart"; it is false for both. The tool keeps using `goalChanged || targetSeeded` for the recompute, the prediction refresh and its reply. Both doc comments get one sentence naming the other rule and the difference; T4 pins one input where they differ (stored `strength`, switch to `build_muscle`: targets recomputed, no stamp, no `via`).

### 3b. The coach snapshot reader (`ai_snapshot_builder.dart:1994-1998`)

```
String? _getGoalChangedAt() {
  final profile = _hive.userBox.get('profile') as Map?;
  if (!GoalChangeStampFlag.enabled) {
    return profile?['goal_changed_at'] as String? ?? profile?['primary_goal_updated_at'] as String?;   // today's body, verbatim
  }
  return goalChangeDayKey(profile);
}
```

With the flag ON the coach is given the IST DAY (`2026-12-20`) or null, never the raw instant: a model handed `2026-12-19T19:00:00.000Z` can read it as 19 December when it is 20 December in India (every change between 00:00 and 05:30 IST). The fallback to `primary_goal_updated_at` is NOT in the ON path: that key has no writer anywhere (`grep` over `lib/`, `supabase/`, `scripts/`, `backups/live_schema_columns.json`: its only hit is this reader), and keeping it would let one key carry two shapes (a day, or a raw timestamp). So the flip, which deletes the OFF body, removes the last reader of the zero-writer key: that closes the "delete the zero-writer field and its readers" half of OI-306. `docs/snapshot_contract.yaml`'s note for the key is updated ("the IST day, `YYYY-MM-DD`, with the flag on; the raw stored string with it off").

Rule 25 (coach and app use one rule): the server computes nothing about this day, and the device hands the coach the value of the app's own function. The registry already records such snapshot values (`docs/architecture/coach-one-rule.md:139`, the age in the snapshot, App rule `ageYearsOn`, status `test:`). This landing adds a row in the same shape for every coach function the age row exists for: "the day the goal last changed, in the coach snapshot (`goal_changed_at`, with `enable_goal_change_stamp` on)", App rule `lib/features/profile/services/goal_change_stamp.dart` `goalChangeDayKey`, `test: test/ai_coach/closeout_snapshot_keys_test.dart`.

### 4. What each path does with the flag ON (with it OFF: exactly today)

| Path | Stored goal vs next | Result |
|---|---|---|
| Edit Profile, goal changed | different | stamped now (UTC) |
| Edit Profile, goal untouched (it still sends the goal, F5) | same | stored stamp kept |
| Coach switch to a different goal | different | stamped now; `goal_changed_via`, `previous_goal` written |
| Coach switch to the same goal | same | nothing new (today: a false stamp of "now") |
| Legacy heal (`strength` -> Build, `recompose` -> Cut), and a restore that brings the legacy token back | the same goal after the legacy table | nothing new; a stored stamp is kept |
| Edit Profile Save on a profile whose stored goal is junk (opens on Maintain, F11) | no stored goal | no stamp |
| Restore / first-sign-in merge, cloud goal differs from the device's | different | stamped at restore time. This is LATER than the true change (made on another device). The trend then restarts late, never early: it can only hide a trend for a while, not mix two goals. Stated limit until AS6d syncs the stamp. |
| Restore onto a fresh install or after a sign-out (the boxes were wiped) | no stored goal | no stamp, and the earlier one is gone (device-local until AS6d: stated limit). `goalChangeDayKey` then answers null, which a consumer must read as "no restart day", never as an error (said on OI-711 for AS1b3). |
| Onboarding (fresh literal, full replace) | no stored goal | no stamp. If a goal was stored (a re-run), the rule applies like any other write: a different goal stamps, the same goal keeps the stored stamp. Onboarding's "clean slate" comment (`onboarding_provider.dart:583-586`) is about stale profile fields; keeping an older stamp only makes the trend window start where the weigh-ins that also remain begin. A stated choice; onboarding is not special-cased. |
| Any write that does not touch the goal (weigh-in, units, avatar ...) | same | stored stamp kept (a merge keeps it already; the full-replace callers of F5 now keep it too) |
| The two direct writers (F2) | not through the service | keep every key, cannot change the goal: unchanged, no stamp logic needed |

### 5. The meaning of the stored value changes (CLAUDE.md §4.1.5 point 3)

With the flag ON `goal_changed_at` stops being "the phone's local time of the last coach goal-switch call" and becomes "the UTC instant of the last change of the stored goal by any door". Swept for this plan: `lib/` (F3, F4), `test/` (F9), `supabase/functions/` (no hit), `docs/snapshot_contract.yaml` (F4). Old stamps on a device stay as they are (no heal): `goalChangeDayKey` reads them as local time, which is what they were written as on that phone (a stamp cannot travel between phones today, F4), and the next real change overwrites them.

### 6. The flip (not in this landing)

One commit turns the behaviour on by deleting the flag. Its deletion list, so nothing of the OFF path is left behind: the flag file; `kGoalChangeStampFlag`; the three product reads and the dev-panel row and toggle; the coach tool's old three lines (its `else if` becomes a plain `if`); the reader's old body, and with it the last reader of `primary_goal_updated_at`; T0 whole (it tests the OFF path) and T6(b); every `configBox.put('enable_goal_change_stamp', true)` and its tear-down in T1 to T7; the existing flag-OFF assertions this landing leaves in `goal_target_weight_two_doors_behavioral_test.dart` (the group "goal-change stamp, flag OFF", three tests) and `closeout_snapshot_keys_test.dart` (three tests: the raw string, the fallback, and the B-pass's "a stamp or a fallback that is not a String throws"), rewritten to the ON behaviour or deleted; `GoalChangeStampFlag.debugSet` and its tests go with the flag file and T0; the "off until the flip" sentences in `docs/architecture/athlete-state.md`, the nested CLAUDE.md rows, the snapshot-contract note, the coach-one-rule row and `docs/naming_conventions.md`; the ledger entry moves to `resolved:` with its `flip_review_record`; the two exact-path tier rules of the deleted flag file. The belt in `_stamped` and its seam stay.

The flip takes the full x2 review and a B-pass (design principle 6, CLAUDE.md §4.12.4) and a debug-build device check with the toggle ON before it. It must land before `enable_one_forecast` flips (AS1b3). Until it lands the defect of OI-306 is still live for users; the app is not in any store (F10), and the founder is shown the flip on the task board. OI-306 carries the flip as its next step.

## Bug history (CLAUDE.md §4.1.5)

Recurrence. Class: a device-local time written into an `_at` field. Prior instances: `docs/diagnoses/2026-12-07-custom-food-created-at-local-time-9c1e4b.md` (OI-652), `docs/diagnoses/2026-11-11-completion-tile-created-at-local-time-f3d704.md`. Known-good fix, applied here: stamp with `utcInstantStamp` and make the one reader compare or convert INSTANTS. Second class: writer/reader drift (one of four goal-changing doors wrote the key). The diagnose doc uses the FULL template, cites both prior docs in `related_bugs:` and `recurrence:`, and is validated with `scripts/validate_diagnose_doc.dart`. Its id (`6d2f9b`, grepped across `docs/`, `lib/`, `test/` and `scripts/`: unused) is checked again before the commit. `status: fixed_in_code`, and the doc says in its first lines that the fix is active only with `enable_goal_change_stamp` ON and where the flip is tracked. Rule 21: the regression tests (T1 to T7, flag ON) fail on `main`'s code and pass with the fix; T0 proves the flag-off path is `main`'s.

## Registry, docs

- `docs/sot_registry.yaml`: new concept `goal_change_stamp` (writers: the three service methods and the rule file; readers: `_getGoalChangedAt`, `goalChangeDayKey`; `behavioral_test_path: test/contracts/goal_change_stamp_writer_to_reader_test.dart`). Every structured `line_range:` / `line:` cite of `profile_write_service.dart` and `tool_dispatcher.dart` is mapped through `git diff -U0` and re-cited (the `.dart` and every other extension; bare single-line cites too).
- `docs/architecture/athlete-state.md`: the "Interim" sentence about the single writer is replaced by the rule, the flag (off until the flip) and its stated limits (restore time; lost on a reinstall or a sign-out; the legacy rename is not a change).
- Nested CLAUDE.md: `lib/features/profile/CLAUDE.md` (a row `goal_change_stamp`), `lib/features/ai_coach/CLAUDE.md` (the tool no longer stamps), `lib/core/services/CLAUDE.md` only if a sentence there names the old behaviour (grep first).
- `docs/naming_conventions.md`: glossary rows for `goal_changed_at` ("UTC instant of the last change of the stored goal; written only by `ProfileWriteService` once `enable_goal_change_stamp` is on"), `goal_change_stamp` (the concept and the rule file), `enable_goal_change_stamp` / `GoalChangeStampFlag`, and `kGoalChangedAtKey`. The existing legacy-heal row (`:447`, "no goal_changed_* stamp") stays true.
- `docs/audit/open_issues.md`: OI-306 gets a "device half built, dark" note naming the flip as its next step and stays OPEN (flip, then AS6d); OI-711's "Blocked on" becomes the flip of `enable_goal_change_stamp` before its own flip, with the sentence that a null day means no restart day. No `closes-oi` trailer.
- `docs/ship_dark_pending_review.yaml`: an entry for `enable_goal_change_stamp`. The file's header describes one-round builds, so the entry says in words that this build took the FULL x2 review and a B-pass, that the flip needs its own, and that it flips before `enable_one_forecast`.
- `docs/blast_radius.yaml`: exact-path **account** rules for `lib/features/profile/services/goal_change_stamp.dart` and `goal_change_stamp_flag.dart` (they decide what the account-tier `profile_write_service.dart` writes; the generic rule would call them feature). `docs/blast_radius.yaml` is itself platform tier (`:421`), so this branch is graded **platform**.
- `docs/architecture/coach-one-rule.md`: the row of Design 3b.
- `docs/snapshot_contract.yaml`: the note of the key `goal_changed_at`.
- Doc comments that describe the old behaviour: `ProfileWriteService.updateProfile` ("written verbatim"), the header of `_executeSwitchGoal` (`tool_dispatcher.dart:~1500`), `GoalChange.goalChanged`. `lib/features/ai_coach/CLAUDE.md:48` ("plus the audit stamps"). `docs/plans/weight-photo-goal-reached.md:215` is history and is left.
- No new gate, so GATE_INDEX and the gate ledger are unchanged; the context-artifact budget is re-checked at the end.

## Tests

| # | File | What it proves |
|---|---|---|
| T0 | `test/contracts/goal_change_stamp_flag_off_identity_test.dart` (new) | With the flag absent, `false` or a non-bool: each service method stores exactly the map it stores on `main` (compared whole against a literal built the old way, `updated_at` removed), including a goal change (no stamp) and a full replace over a stored stamp (the stamp is erased, as today); a caller's own value under the key is stored as sent; the key order of the stored map is the caller's. The snapshot reader returns the raw stored string (here) and the raw fallback (the three long-standing cases of `closeout_snapshot_keys_test.dart`). No Hive at all reads OFF. The coach tool's flag-off cases need its planner harness and are a group of `goal_target_weight_two_doors_behavioral_test.dart`: the three old keys on a real switch AND on a same-goal switch, the stamp without a `Z`, after the patch in the old order. |
| T1 | `test/contracts/goal_change_stamp_writer_to_reader_test.dart` (new; every group below sets the flag ON), group "rule" | The pure table: change / first goal / same goal / next without a goal / legacy token to its healed token and back (no change) / legacy token to the OTHER direction (`strength` -> `lose_fat`: a change) / non-String, empty or unknown-token goal (counts as no goal, both sides) / a null, empty or non-String stamp in `next` or in the stored profile (removed from the result when nothing is carried) / null stored; the four stated edges of Design 1 (goal erased then set again, caller's stamp kept when none is stored and nothing changed, a garbage stored stamp carried on no change and replaced on a change, a goal-only patch over a garbage stamp); the stamp is `utcInstantStamp(now)` (ends in `Z`, equals the instant for a local and for a UTC `now`); the caller's own value is replaced on a change and the stored one wins when unchanged; the input maps are not mutated. |
| T2 | same file, group "service" (real `ProfileWriteService` on a temp Hive box, fixed clock through the wall-clock seam) | Each of `updateProfile`, `patchProfile`, `patchProfileWith`, `updateField`: a different goal stamps; the same goal keeps the stored stamp; a first goal stamps nothing. `updateProfile` with a fresh map that has no stamp keeps the stored one (finding (a)); the belt (`debugFailNextGoalStamp`: the write lands with the caller's map and one report is made); with a stale older stamp in the caller's map the stored one wins. A patch without the goal keeps the stamp. A null patch and a refused owner write nothing. The stored map equals today's map plus at most the one key (compared whole, `updated_at` removed). |
| T3 | same file, group "reader" | Writer to reader through the box: a change at `2026-12-19T19:00:00.000Z` reads back as day `2026-12-20` (IST); at `18:30:00.000Z` as `2026-12-20`; at `18:29:59.999Z` as `2026-12-19`; a `+05:30` string by its instant. The zone-less case (`2026-12-19T23:45:00.000`) has a HAND-WRITTEN expectation, never the reader's own arithmetic: 23:45 local is before midnight IST only on a machine more than 5 h 15 min ahead of UTC, so the day is `2026-12-19` when `DateTime(2026, 12, 19, 23, 45).timeZoneOffset` is greater than 5:15 and `2026-12-20` otherwise (IST -> 19; UTC -> 20; UTC-8 -> 20). It holds in every zone; the "read as UTC" mutant is visible only where the offset is greater than 5:15, so the mutation run is under `TZ=Asia/Kolkata` (CI pins IST). A date and time separated by a space: the test first asserts what `DateTime.tryParse` returns for it on this SDK, then the reader's day. Missing, empty, non-String, garbage, a bare date (10 characters) -> null. |
| T4 | `test/contracts/goal_target_weight_two_doors_behavioral_test.dart` (extended) | Through the real coach tool: flag ON: a real switch leaves the stamp (UTC, `Z`), `goal_changed_via`, `previous_goal`; a same-goal switch on a profile with NO stored stamp leaves none of the three (this is the fixture that catches a tool writing its own stamp: with a stored stamp the stored one would win and hide it); a same-goal switch on a profile with a stored stamp keeps it byte-identical; a switch from a stored `strength` to `build_muscle` recomputes the targets and writes none of the three (the two "changed" rules of Design 3). The existing flag-OFF assertions at `:208-209` stay. |
| T5 | `test/contracts/legacy_goal_heal_behavioral_test.dart` (extended) and `test/sync/restore_write_if_changed_test.dart` (extended; it already drives `_restoreUserProfile`, `:142`) | The heal writes no stamp and keeps a stored one; a restore whose cloud goal differs stamps; a restore with the same goal keeps the stamp and, with nothing else changed, still skips the write (F6). |
| T6 | same file, group "names" (source scans on comment-stripped source; PRESENCE only, said in the test) | (a) The files under `lib/` that contain the literal `goal_changed_at` or the name `kGoalChangedAtKey` are exactly the allow-list (the rule file, the service, the coach tool's flag-off branch, the snapshot reader, the repository placeholder). (b) `GoalChangeStampFlag.enabled` is read in exactly three product files, once each, plus the debug-only dev panel. A scan cannot see a second writer that spreads a map built elsewhere; the behavioural guard for that is T2's whole-map comparison ("today's map plus at most the one key"). |
| T7 | `test/ai_coach/closeout_snapshot_keys_test.dart` (extended) | Flag ON: the snapshot carries the IST day for a `Z` stamp (`2026-04-22T10:30:00.000Z` -> `2026-04-22`; `2026-04-22T19:00:00.000Z` -> `2026-04-23`), null when the stamp is absent, unreadable or not a string (no throw), and null when only `primary_goal_updated_at` is stored (the fallback is not in the ON path). The three existing flag-OFF cases stay as they are. |

Every test that sets the flag does it with `addTearDown(() => configBox.delete(kGoalChangeStampFlag))` (the precedent of `legacy_goal_heal_behavioral_test.dart:254`), because T4, T5 and T7 keep flag-OFF assertions in the same files.

Mutation list (each applied once, the driver refuses a replacement that does not match exactly once, a compile failure is not a proof; run with `TZ=Asia/Kolkata` and recorded so, because the zone-less mutant is invisible on a UTC machine): the flag's polarity inverted in the getter; the flag check removed from each of its three readers (three mutants: T0 must redden); the flag reading ON for an unopened box; `storedGoalOf` without `isKnown`; `goalChangeDayKey` accepting a date-only string; the snapshot reader returning the raw stamp with the flag ON; the snapshot reader keeping the fallback with the flag ON; the legacy table applied to the stored side only, and to the next side only; `isKnown` applied to one side only; `nowWall()` replaced by `DateTime.now()` in `_stamped`; step 3 keeping a null stamp; the belt removed (the seam test reddens); the coach tool's flag-off branch losing one of its three lines; drop the stamp in each of the three service methods (three mutants); stamp unconditionally; stamp on a first goal; local time instead of UTC (`now.toIso8601String()`); caller's value wins over the stored one when unchanged; no carry-forward in `updateProfile` (read removed); `isGoalChange` comparing the raw tokens (no legacy table); the coach tool writing `goal_changed_via` unconditionally with the flag ON; the coach tool writing its own stamp with the flag ON; reader using the UTC day instead of the IST day; reader treating a zone-less stamp as UTC. A surviving mutant is a hole and is closed before review.

Ripple run before the code review: every test file naming `ProfileWriteService` (22 files, listed in the PR), `test/profile/`, `test/ai_coach/`, the `test/sync/` files that restore or push a profile (among them `unit_preference_push_restore_test.dart`, `target_history_cloud_sync_test.dart`, `restore_write_if_changed_test.dart`, `edit_profile_sync_test.dart`), with `TZ=Asia/Kolkata`; then the same set once more with the flag forced ON in a scratch copy of the tree (never in the shared worktree), to find tests the flip will touch: each is listed in the PR and on OI-306 for the flip. The new rule file must not use `istNow` (`ist_now_double_shift` scans `lib/`).

## Questions round 1 answered, and what round 2 should attack

Round 1's five questions are closed in the review log (the heal does not stamp; a restore that changes the goal stamps "now"; the stored stamp wins; the flag replaces "no kill switch"; the two coach-only keys stay). For round 2: (1) is the flag-off path really byte-identical in all three places, and is T0 able to fail if it is not; (2) the snapshot reader with the flag ON: the IST day, the fallback, old zone-less stamps; (3) anything the flag design adds that the first design did not have (three reads, an unopened config box, tests that run with the flag in both states, the flip's deletion list).

## Tier, reviews, landing

Platform by path (F8; account by what the code touches). The build is dark, but it takes the FULL review (not the one-round ship-dark tier), because the first round found a P1 and the write path is shared by every profile save. M-tier pipeline: this plan reviewed twice by context-blind seats (the second on the post-review-#1 text), record `docs/plan-reviews/as1b2-goal-change-stamp.md` written by the review seat; then code, the local gate loop and whole-project analyze, the PR with CI (`land_pr.sh --ci-only`), the B-pass on the CI-green head, fixes, `land_pr.sh`. Lenses: L1, L25, L26, L37, L39, L45. Commit type `fix(profile): ... (dark behind enable_goal_change_stamp)` with `closes-diagnose: 6d2f9b`; the flip commit cites the same doc. No migration, no Edge Function, no cron: nothing to apply live.

## Rollback

The flag is off, so there is nothing to turn off: with it off the three touched places run today's code. A revert of the PR's merge commit removes the dark code; no stored data and no cloud state was written by it.

## Review log

| Round | Seat | Finding | Disposition |
|---|---|---|---|
| 1 | A | P2-1: a stored goal that is not a known token counts as a goal, so an untouched Edit Profile Save (which opens junk on Maintain) would stamp | fixed: `storedGoalOf` returns null unless `FitnessGoals.isKnown` (Design 1, F11, T1, table row) |
| 1 | A | P2-2: the stamp is lost on a sign-out too, not only a reinstall; a null day must mean "no restart day" | fixed: F4, the table row, the registry sentence, OI-711's note |
| 1 | A | P2-3: the `catch` fallback returns the caller's map, which for a full replace loses the stored stamp | stated as the accepted cost (Design 2): it is today's behaviour, on a path no known input reaches |
| 1 | A | P2-4: onboarding is a deliberate clean slate; a re-run keeps an old stamp | stated choice, in the table |
| 1 | A | Q2 keep "restore stamps now"; Q3 stored stamp wins is right for every full-replace caller; Q4 no kill switch is sound; Q5 keep the two coach keys | Q2, Q3, Q5 adopted; Q4 superseded by seat B's P1 (the flag) |
| 1 | A | two more restore tests compare whole profiles; the new file must not use `istNow`; call `_stamped` after the null-patch return with `existing` | added to the ripple run and Design 2 |
| 1 | B | P1-1: the key is prompt-visible (`snapshot_contract.yaml`, both proxies stringify the snapshot) and reaches `user_daily_snapshots`; a raw UTC string can be read as the wrong day between 00:00 and 05:30 IST; principle 6 wants prompt-visible changes dark | verified against the contract file and the design; fixed: the whole landing ships behind `enable_goal_change_stamp` (default OFF, old path verbatim, T0), the snapshot carries the IST day with the flag ON (Design 3b, T7), F4 rewritten, rule-25 statement added |
| 1 | B | P2-2: every neighbour has a switch; the try/catch contains a throw only | fixed by the flag (Design 2) |
| 1 | B | P2-3: a date-only stamp parses as local midnight; add the 18:30:00.000Z boundary | fixed: the reader refuses a string with no time part; boundary added to T3 |
| 1 | B | P2-4: the "zone-less read as UTC" mutant survives on a UTC machine; an expectation built with the reader's arithmetic is partly tautological | fixed: hand-written expectations per zone, the mutation run recorded under `TZ=Asia/Kolkata` (T3, mutation list) |
| 1 | B | P2-5: `goalChange.goalChanged` and `isGoalChange` disagree (first goal, legacy rename); stale `previous_goal` / `via` beside a newer stamp | stated as two rules with two meanings, a doc sentence on each side, one pinned input (Design 3, T4) |
| 1 | B | P2-6: a goal erased then re-set; a caller's stamp kept when none is stored; a garbage stamp carried; the UTC helper lives in a food file | the three edges stated and tested (Design 1, T1); the import is kept with its reason (Design 2) |
| 1 | B | P2-7: docs list incomplete (snapshot contract, three doc comments, the ai_coach CLAUDE.md row, the closeout test) | added (Registry, docs; T7) |
| 1 | B | T6 is thin: scan the constant's name too; a spread is invisible to a scan | fixed: T6 scans both names and is marked presence-only; T2's whole-map comparison is named as the behavioural guard |
| 1 | B | missing cases: a goal-only patch over a garbage stamp, a goal erased then re-set, a null stamp key in `next` | added to T1 |
| 1 | B | Q1: no stamp for `recompose` -> Cut is right (readers already read it as Cut); Q5: keep the two keys, do not call them a history | adopted; the "history" wording removed |
| 2 | A | P2-1: the read inside `_stamped`'s try would be swallowed and reported twice; the plan's sentence about it was false | fixed: the read is outside the belt, so a failing read reports once and rethrows as today's put does (Design 2) |
| 2 | A | P2-2: nothing can set the flag; sign-out clears it | fixed: a debug-only dev-panel toggle; the sign-out reset and the device check stated (Design 2) |
| 2 | A | P2-3: the flip's deletion list is incomplete | fixed: the full list (Design 6) |
| 2 | A | P2-4: how tests reset the flag | fixed: `addTearDown` in every test that sets it (Tests) |
| 2 | A | P2-5: the two new files would grade as feature although they decide an account-tier write | fixed: exact-path account rules; the branch is platform by path (F8, Registry) |
| 2 | A | note: a stored stamp beats a newer caller's stamp, so edge (ii) does not serve AS6d on a device that holds one | stated as edge (v), carried to OI-306 |
| 2 | B | R2B-1: the coach-one-rule registry already records device-supplied snapshot values (the age row) | fixed: a row in that shape (Design 3b, Registry) |
| 2 | B | R2B-2: with the flag ON the key could carry two shapes; the fallback key has no writer | fixed: the ON path returns the day only; the flip removes the last reader of the zero-writer key (Design 3b, T7) |
| 2 | B | R2B-3: rule step 3 against edge (iv) left a null or empty stamp undecided; a non-String stored stamp | fixed: step 3 keeps only a non-empty string and removes anything else (Design 1, T1) |
| 2 | B | R2B-4: the zone-less test would fail for a correct reader in any zone but IST and UTC | fixed: one hand-written rule on the offset (T3) |
| 2 | B | R2B-5: "contains a T" refuses the space form | fixed: the test is "longer than a bare date"; the space form is read, and T3 pins what the SDK does with it |
| 2 | B | R2B-6: the belt has no test; the "tool writes its own stamp" mutant dies only with no stored stamp | fixed: a seam and a T2 case; T4's fixture stated |
| 2 | B | R2B-7: missing mutants (fallback kept, legacy table one side, `DateTime.now()`); who turns the flag on | fixed: added to the list; the dev-panel toggle |
| 2 | B | R2B-8: naming rows for the flag and the concept; the ledger header describes one-round builds | fixed (Registry, docs) |
| 2 | confirmation | P2-1: during a sign-out wipe the stored-profile read THROWS (the empty stub's `rawBox`), it does not read as empty; still safe, the put throws the same way | fixed: the sentence (Design 2) |
| 2 | confirmation | P2-2: two tests read `dev_panel_screen.dart`'s source (`measurement_flag_off_identity_test.dart:425`, `log_exercise_screen_flip_test.dart:97`) | both run after the toggle is added (build step, recorded in the PR) |
| 2 | confirmation | every round-2 row present and correct in the body and against the code; the record written by that seat | none needed |
| B-pass | seat 1 | F1 (P3): the flag-OFF snapshot body is not pinned against a stored value that is not a String (a `?.toString()` body survived) | fixed: one OFF test pins the throw of each cast; three mutants red |
| B-pass | seat 1 | F2 (P3): `docs/snapshot_contract.yaml` `writer_line` of `goal_changed_at` stale | fixed wider: all 56 `writer_line` hints had drifted on `main`; every one re-derived from the builder, and the header's dead test path repointed |
| B-pass | seat 2 | F3 (P3): the new dev-panel method sat between `_toggleBodyMeasurements` and its doc comment | fixed: moved above that comment |
| B-pass | seat 2 | F4 (P3): a toggle storing the String `'true'` survived | fixed: the write moved beside the read (`GoalChangeStampFlag.debugSet`), a round-trip test and source pins; five mutants red |
| B-pass | seat 2 | F5 (P3): "the read of the stored profile is outside the belt" was unpinned | fixed: a test closes the user box with the flag ON; the write fails with exactly one report, the method's own |
| B-pass | seat 2 | F6 (P3): `goalChangeDayKey` threw at the last instant a `DateTime` holds and gave a five-digit year for 9999 | fixed: a UTC-year bound of 1 to 9998 (Design 1); four mutants red |
| B-pass | seat 2 | F7 (P3): every `writer_line` hint stale; `docs/sot_registry.yaml`'s `current_plan` coach-writer cite and its "second put at line 1581" stale on `main` | fixed: see F2; the cite now points at the first put (`:1465`) and names the second (`:1713`) |
| B-pass | seat 2 | E: `a patch that does not name the goal keeps the stamp` also passes with the flag off | fixed: a step where the patch carries its own stamp and the stored one wins |
| B-pass | delta seat | accepted on `d530f898f` (all seven closed by mutation, 14 new mutants); three P3 notes: the toggle's toast and trailing statements unpinned, an alias of the key name unpinned, the belt test pins the report count only, the `:284` cite stale | closed in the next commit, tests and this cite only: the toggle's whole body pinned, every use of `kGoalChangeStampFlag` in `lib/` counted, the belt test says what it pins |
