# Bringing back the lost sets of one tester (OI-782, second part)

## 1. The state
On 2026-12-12 a restore and the migrator after it turned 264 logs of one account (23 September to 12 December) into one set each; the push that followed made the server delete the real sets (`docs/plans/lost-sets.md`). The account's phone and web app show the collapsed logs, and the oldest daily backup of the database (21 December) is from after the loss. What is left are the tombstones of the 264 summaries: number of sets (763 in all), total reps, total seconds, top weight, the original time. 165 are weight, 39 bodyweight, 60 timed logs. Read only on 2026-12-28: each collapsed row has exactly one tombstone with the same type, reps and top weight; no notes, no distance, no difference in the warm-up mark; no trigger beyond the four of the migrations, no publication.

## 2. The repair: `docs/plans/lost-sets-repair.sql`
One `DO` statement, so all of it or nothing, whatever runs it. The account's id is filled in at run time and is not in the repository. It
1. locks both tables (5 s limit; writes of all accounts wait for the run, the tables hold 705 and 592 rows), pairs each collapsed row with its tombstone, and stops unless there are 264 logs, 763 sets and 165, 39 and 60 of the three types, and unless each log still holds the one set made of its total;
2. updates the 264 summaries by id (count, seconds, warm-up mark, original time), deletes the 264 collapsed sets and writes 763: reps or seconds split evenly (20 becomes 7, 7, 6), each with the top weight, in the shape the app writes;
3. counts every step, then checks counts, sums, weights and times of all 264, and by a hash that every other row of both tables is the same: other accounts, this account's other logs, all tombstones; else it raises an error and nothing stays.
`dry run` as the mode does all of it, then raises an error that says so.

## 3. What is exact, what is an estimate
Exact: sets, total reps, total time, top weight, day. Estimate: the split, and the weight of the lighter sets. So the volume is an upper bound, as it is now; the best set by reps of a bodyweight log and the longest hold of a timed one read too low; the strength of a weight log ("7 reps at 70 kg" instead of 20) reads close to the truth. Nothing in the app marks a log as an estimate; the tombstone beside it does, as long as the log is not edited.
The daily snapshots of the coach were looked at: they hold the same totals, and the best set of a few records, no list of sets.

## 4. The order
A device that holds the collapsed rows can push one again: after an edit, and also when a new workout moves the record mark of an old log, because the mark is part of what is compared. The server would then delete the rebuilt sets. Sign-out itself pushes once more before it empties the device. And a phone without the fix (pull request 723) can lose sets again at every sign-in: sign-out clears the mark that its migrator has run (`configBox`), so the migrator runs again after the restore. So:
1. **Not before the phone has the Android build with the fix.** The web app has it since 2026-12-28.
2. The founder gives their go, after examples of before and after.
3. The tester signs out everywhere: the phone, and each browser they use the app in. The sessions of the last 30 days show the Android app, a Windows browser and an iPhone browser. Other tabs are closed first.
4. One read: no session of the account was used in the last minutes, and the 264 rows are as they were. Old sessions that were never signed out stay in `auth.sessions` (67), so "none" cannot be asked for.
5. Dry run, then the repair.
6. The tester signs in again; the restore brings the whole logs. They open 26 November: three sets of Lat Pulldown.
7. The next day one read: the 264 logs still have their sets. A browser that was forgotten would show here, by its logs of one set; the script finds 264 or nothing, so for a few logs it needs other numbers.
If the old logs still show in step 6, the device was not emptied: sign out again before anything is logged.

## 5. The way back: `docs/plans/lost-sets-repair-back.sql`
Makes the 264 logs one set of their totals again, times to the second. It finds them by their tombstones, and stops as a whole when one was edited since. A device that has restored the repaired logs would have to sign out first.

## 6. Rehearsal
Local Postgres with both tables, the unique indexes and the functions of migration 155: 264 made-up logs of all three types lost the same way, beside another account with the very same log and loss, a real one-set log of that minute with two older versions, a log on either side of both time windows, and a later log. Dry run: nothing changed. Run: 264 logs and 763 sets, the neighbours untouched. Again: stops. Way back: as before, times to the second; forward again: works. Ten breaks of the script (each filter, both windows, the match, the split, the update, a stray write), a log without a type and two edited logs: each stops it.

## 7. Execution, tier
Inline. Live data of one testing account: its own go of the founder, who sees before and after of some logs first. Two reviews (2026-12-28): 3 P1, 5 P2 and 3 P3, then 1 P1, 2 P2 and 5 P3; all answered here and in the scripts: the order, the way back, one statement, the shape, the checks, the phone without the fix. The changed parts get one more look before the run.
