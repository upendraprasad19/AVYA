# A restored workout keeps its sets (OI-782)

## 1. What happened
A tester's web app, 2026-12-12. The database answered slowly (many timeouts of 10 to 45 s). A restore that began at 19:06 IST brought the workouts' summaries (one row per exercise: number of sets, the reps of all sets together, the top weight) without the rows of the single sets. At its end `ExlogKeyMigrator`, which runs once per device, made one set out of each summary: "70 kg, 3 sets, 20 reps in all" became one set of 20. The next push sent that as the truth: `set_number` 1. The server's trigger `workout_log_exercises_single_live` (migration 155) took it as an edit that removed sets: it put the true summary aside and deleted the sets above the first.

**Measured (read only):** 264 live summaries of that account carry the same `completed_at`, 19:16:16, the migrator's own stamp (`updated_at_ms = now`), written to the cloud 19:42 to 20:46, all with `set_number` 1; each has a tombstone beside it with the true count. No other account has such rows. Today 71 live summaries have more than one set and none of them lacks a set row: in the cloud a summary with several sets always has them.

**Not known:** why the set rows did not come. A failed read is reported (`restore_exercise_log_sets_fetch`) and no such report exists; the report may have been lost when the page was loaded again at 19:18, or the read came back empty. So the fix does not depend on the reason.

## 2. The rule
A log the restore wrote that says it has several sets and holds none is **totals, not a set**. Nobody makes a set out of it, and the next restore that has the sets puts them in.

- `isRestoredWithoutItsSets(row)` (`sync/exlog_restore_rules.dart`): `set_number` > 1, neither `sets` nor `sets_detail`, and a `workout_log_id` that is the cloud's UUID (one logged on the device carries `wlog_<date>`; old rows with one row per set, where `set_number` is the set's ordinal, are therefore not meant).
- **Migrator:** such a row is moved to its key if it has an old one, otherwise untouched, without a new time stamp. Beside another row of the same exercise and day the whole group stays as it is. Everything else is migrated as before, a summary of ONE set too.
- **Push:** no change. For a row without sets it already sends the row's own `set_number` and no set rows, so the server deletes nothing.
- **Restore:** local still wins, with one exception, `cloudHasItsSets(local, cloud, restoredSets)`: the local row is the same log (same `workout_log_id`, reps, top weight), all sets of the summary came, and the local one either has none or has the one set an older build made out of the totals (no number of its own, no seconds, no distance). Then the cloud's row is written over it and its fingerprint recorded, as for a row that was absent.
- One event, `exlog_restored_without_sets`, from both places (how many came without, how many got them back): the next time the reason can be found.
- **Switch** `configBox['disable_exlog_keep_sets']`: both paths as before (CLAUDE.md 4.6). On by default: before the launch every account is a testing account, and the old path destroys data.

## 3. Considered and not done
- *The restore of the logs fails when the sets did not come* (first idea; OI-279 asks it of a later resume pull). It covers a failed read and not an empty one, it hides a history the user could see as totals, and a summary whose sets were never uploaded would fail every restore for good.
- *The server refuses to shrink.* A user may delete sets; the server cannot tell the two apart.
- *Logging a set on top of such a row on the same day* still starts from that set alone: OI-393, open, unchanged by this.

## 4. Bringing back what was lost
Not part of this change. The device that logged the workouts may still hold the sets; whether it does is asked. The tombstones hold count, total and top weight, not the single sets. Any repair of stored data needs the founder's own go. With this change, a device with the collapsed rows takes the sets over once the cloud has them again.

## 5. Tests
`test/contracts/restored_log_keeps_its_sets_writer_to_reader_test.dart`, on the real restore, migrator and push against the stub server: a failed and an empty read of the sets; the next restore; a row an older build collapsed; sets that came in part; six rows that are not that log any more, or the user's own change; a log of one set; an old key; beside another row; switched off (reproduces the loss, `set_number` 1 is sent); the two rules by themselves. The existing pins of the migrator (`exlog_migrator_keeps_restored_fingerprints_test.dart`, summaries of one set) stay as they are.

## 6. Execution, tier, way back
Inline, one worktree. Platform tier (sync): two plan reviews, a code review, all checks of GitHub. `reviewFirst` false: no open security weakness. Way back: the switch, or a revert; no server part, no migration.
