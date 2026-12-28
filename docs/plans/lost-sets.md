# A restored workout keeps its sets (OI-782)

## 1. What happened
A tester's web app, 2026-12-12. The database answered slowly (many timeouts of 10 to 45 s). A restore that began at 19:06 IST brought the workouts' summaries (one row per exercise: number of sets, the reps of all sets together, the top weight) without the rows of the single sets. At its end `ExlogKeyMigrator`, which runs once per device, made one set out of each summary: "70 kg, 3 sets, 20 reps in all" became one set of 20. The next push sent that as the truth: `set_number` 1. The server's trigger `workout_log_exercises_single_live` (migration 155) took it as an edit that removed sets: it put the true summary aside and deleted the sets above the first.

**Measured (read only):** 264 live summaries of that account carry the same `completed_at`, 19:16:16, the migrator's own stamp (`updated_at_ms = now`), written to the cloud 19:42 to 20:46, all with `set_number` 1; each has a tombstone beside it with the true count. No other account has such rows. Today 71 live summaries of 9 accounts have more than one set and none of them lacks a set row: in the cloud a summary with several sets always has them.

**Not known:** why the set rows did not come. A failed read is reported (`restore_exercise_log_sets_fetch`) and no such report exists; the report may have been lost when the page was loaded again at 19:18, or the read came back empty. So the fix does not depend on the reason.

## 2. The rule
**A log is restored with all its sets, or not at all.**

- A log that this device does not hold and that comes with fewer set rows than its `set_number` says (`lacksItsSets`; only above 1) is left out; every other log is stored. One event says how many were left out, `exlog_left_without_sets`.
- **Not one set row came at all** (the read failed, or it came back empty) and a log was left out: the part also counts as failed, `restore_exercise_logs`, so "the user's own logs are back" gets no mark for it.
- Only some lack sets: no failure, the marks are written. Another device may just be sending them (it sends the summary first), and one log whose sets never come must not keep the Captain's Log closed.
- The next restore brings what is missing, if the cloud has it by then. A log whose sets never reach the cloud (a push of the sets that fails for good, an old row without a list of sets) stays away, and only the event tells; before, it came back with wrong sets.
- While a log is missing, the record marks (`is_pr`) of the others are worked out without it; they are sent anew when it comes.
- It runs at every cold start of the app, every load of the web page and every sign-in; nothing tries it again in between.
- **An account whose logs have no set rows at all** would keep that failure and never see its logs of several sets. There is none: of 358 live summaries of 9 accounts, 71 with several sets, every one has all its set rows. A push writes them right after the summary and does not mark the log as sent when they fail.
- A log of one set needs no set row, and one with `set_number` 0 or null says nothing about sets: both as before.
- **Migrator and push: no change.** A row that does not exist cannot be misread by them, by the edit sheet, or by any other writer.
- **Switch** `configBox['disable_exlog_keep_sets']`: everything as before (CLAUDE.md 4.6). On by default: before the launch every account is a testing account, and the old path destroys data. It is a key of the device, so for users the way back is a revert.

## 3. Considered and not done
- *Store the totals, keep every writer from reading them as a set, and fill the sets in later.* This was the first version (e3e8f6ac8). The reviewers found two more writers that shrink such a row (`logExercise`, a join with some of the sets) and two ways in which the filling-in took back a user's own edit. Each needs its own guard; without the row none does.
- *The server refuses to shrink.* A user may delete sets; the server cannot tell the two apart.
- *Not store anything when no set came.* The second version (2add8498f). It kept whole logs away too, and spoke of a failure to a device that lacked nothing.
- **What stays:** a device that does not hold today's log yet, because the restore failed or another device just wrote it, and on which the user logs the same exercise again: its first push says one set, and the server deletes the others. That was so before, for every failed restore; it is written down in OI-393.

## 4. Bringing back what was lost
Not part of this change. The tester's phone shows the collapsed rows too and the oldest daily backup of the database is from after the loss, so the single sets are gone. The tombstones hold the count, the total and the top weight of all 264. A repair from them (sets split evenly, as an estimate) gets its own plan and its own go. A device that holds the collapsed rows keeps them (local wins) until its next sign-in after such a repair.

## 5. What a user sees
Normally nothing. When sets do not come: the history lacks those logs until the app is started again. The phone does not say so (as with any failed part that no streak hangs on). Before: a complete history with wrong sets, and the loss.

## 6. Tests
`test/contracts/restored_log_keeps_its_sets_writer_to_reader_test.dart`, on the real restore, migrator and push against the stub server: a failed and an empty read, each with the next restore; one log without all its sets between whole ones; a log of one set; deleted logs, under both restore rules; a log this device holds, with some and with no sets coming; switched off (reproduces the loss, `set_number` 1 is sent); the rule by itself.

The parity tests of the server's record and plateau rules (`server_pr_value_parity_test.dart`, `server_plateau_scan_parity_test.dart`) hold made-up logs with totals and too few set rows. They compare values, not the restore, and run with the rule off. `exlog_restore_u2_behavioral_test.dart` now gives its summaries their set rows. While such a log is left out on a device, the server still counts it by its totals; the live data has none.

## 7. Execution, tier
Inline, one worktree. Platform tier (sync): two plan reviews, a code review, all checks of GitHub. `reviewFirst` false: no open security weakness. No server part, no migration.
