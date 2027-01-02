# A second device adds to the workout, and Home sees the weight (OI-393 in part, OI-784)

## 1. What happens today
**The workout.** The phone logs three sets of Lat Pulldown and sends them. The web app is open since the morning, or its restore failed, so it does not hold that log. A set logged there makes a new log of one set, and the push says `set_number` 1. The server's trigger `workout_log_exercises_single_live` (migration 155) takes that as an edit: it puts the phone's summary aside and deletes the sets above the first. Two sets are gone for good, the first is overwritten. Not seen in the live data (no way to tell such a loss from an edit); reproduced in the test with the switch off. The same with a log that is moved onto a day the device does not know, and, the other way round, with a new log that is deleted or moved away before it was sent: the delete goes to the other device's sets.

**The weight.** Weight logged on the phone, the web app opened the same day: the launch pull writes `weight_<today>` into the box and tells no one. Home's Weight button stays grey until a reload; the founder saw it on 2026-12-28.

## 2. The rule for the workout
**A log this device made is not pushed before the cloud's log of that day was read. What the cloud holds is added to it.**

- `logExercise` puts the mark `cloud_unread` on a log it creates (one that exists keeps what it has), `moveExerciseLogs` on one that lands on a new day. Hive only, never sent.
- The push, after the queued deletes and before its snapshot (`_addCloudSetsToNewLogs`): two small reads per DAY that has marked logs, none when there is no mark. The sets are read first: a set the other device adds in between is then missing under a larger count, which waits. The cloud's live sets go in front of the log's own; totals are worked out anew; the mark goes in the same write (`WorkoutWriteService.addCloudSets`, nothing awaited between its read and its put).
- From then on the log is pushed whole, as before.
- **The day cannot be read:** the log stays on the device, marked, and waits for the next push (an outage starts the retry sweep). Before, the push itself would have failed the same way.
- **A log that waits is unsent.** The pass does not count as complete, so the next flush tries again and a sign-out says that something is unsent, instead of wiping it (both reviews of round 1).
- **The other device is still sending** (the summary comes first, `lacksItsSets`): wait too. A summary older than a day, or dated more than a day ahead, waits for nobody: what is there counts, or a log whose sets never come would block this one for good. Until then (a day at most, from the other device's last write) this log stays unsent and a sign-out asks; the user can do nothing else about it.
- **Deleted stays deleted:** tombstones are not read as sets, nor is a row that a still queued delete is about (the drain's own time rule).
- **Deleting or moving away a log that is still marked** queues no delete: this device never sent it, so what the cloud holds is not its own.
- A restore that runs beside it writes only logs the device does not hold, so the two never meet on one log.
- A log made between the read and the snapshot is not pushed in that pass; its writer started another.
- When sets came in, the workout screens read again (`invalidateWorkoutSurfaces`, as after a log from the chat), and one event says so, `exlog_cloud_sets_added`.
- **An edit sheet that was open meanwhile** holds the list from before; saving it would delete the sets that came in. `editLog` takes the number of sets the sheet read (`setsWhenRead`) and refuses another one: "Not saved. More sets came in for this exercise. Close this and open it again." The same for a set logged in the chat.
- **A move** puts the log on its new day and then takes it off the old one. In between no sets come into the old copy; they wait for the next pass.
- **Switch** `configBox['disable_exlog_add_to_cloud']`: no log is marked, the push and the queued deletes are as before; marks that stand are taken off, so turning it back on reads no old logs. The refusal of a stale edit has no switch.

**Cost.** Each exercise's first set of the day: two reads, usually answered with a handful of rows. A workout of six exercises: at most twelve, more only while a log waits (two per pass).

## 3. The rule for the weight
`todayWeightLoggedProvider` listens to its own key in the box. Whoever writes or deletes it (a sheet, the coach, a health app, the launch pull, a restore), the button follows. The other three buttons of Home, looked at: Workout and Water are not touched by the launch pull; Meals has its own signal (`pullNutritionSlots`).

## 4. What stays
- **A device that holds the log** and does not know that another one added a set since: its next set still sends its own list, and the last write wins (founder rule "last sync or write wins"). Closing that needs the reload of a device that comes back to the front, OI-279, or a merge per set on the server.
- **Two devices within the same moment:** a push of the other one between our read and our push is overwritten; a delete the other one has not sent yet comes back with our set. Both were wider before.
- **An exercise of one's own whose type differs** on the two devices: the joined sets are kept as they came until the next set is logged, which shapes them to this device's type.
- **The same sets logged by hand on both devices** are now six sets, not three. Nothing in the cloud says that two equal sets are one.
- The rest of OI-393 (totals of a log restored without sets, also when such a log is moved and sets come into it, the km of a joined log) is as it was.
- Another spelling of the exercise's name on the other device is another row in the cloud, as before; `storedExerciseNameFor` makes that rare.

## 5. Considered and not done
- *Read the cloud whenever a log has no recorded fingerprint.* A failed push drops the fingerprint too; the read would bring back a set the user just deleted.
- *The server adds instead of replacing.* It cannot tell a new log from one whose sets the user deleted.
- *Read at the moment of logging.* The set would wait for the network; Hive first (rule 1).

## 6. Tests
`test/contracts/new_log_adds_to_the_clouds_writer_to_reader_test.dart` on the real writer and push against the stub server; `test/contracts/home_weight_button_follows_the_pull_behavioral_test.dart` on the real pull and provider; `test/features/train/edit_sheet_sets_came_in_test.dart` on the real sheet. Breaks: the diagnose-docs.

## 7. What a user sees
Someone who uses one device: nothing to see; the first set of an exercise costs two short reads more, also within the seconds the coach (3) and a sign-out (10) wait for a push. Someone who logs on phone and web: the sets of both. Who saves an edit sheet that was open while sets came in: the sentence above. Who signs out while a log waits: the question that something is unsent. Free and PRO alike.

## 8. Execution, tier
Inline, one worktree. Platform tier (sync): two plan reviews, a code review, all checks of GitHub. No server part, no migration.
