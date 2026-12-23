# Scale Phase 2b: push later, never lose an edit (app only)

Status: draft after review round 1 of the combined plan; to be reviewed again before it is built, after 2a. Founder's outline: sync 30 s after the last write (60 s at most), at once on finishing a workout or leaving; the daily summary at launch and on
leaving; midnight requests spread over 10 minutes.

## Found in round 1 (seat B; the first two confirmed in the code)
1. `checkAndSync` restores before it pushes, and `_restoreWorkoutTemplates` always takes the cloud copy (`sync_workout.dart:2276`). An edit still unsent at a relaunch would be overwritten and the old copy pushed. So: owed domains push FIRST,
   awaited, before `_restoreIfNeeded`; the template and streak restore skip while their domain is owed.
2. Flutter web sends `hidden`, never `paused`; `hive_service.dart` listens for `paused` only. Leaving a web tab sends nothing today.
3. Sign-out: flush in the foreground, bounded, with the existing pushes in one `Future.wait`; its own case in `_stepMayRun`; a teardown epoch that stops a pass abandoned at the limit; no arming while `signOutInProgress`; timers cancelled in
   delete-account and every `clearAllData` path; the uid captured when the timer is armed.
4. The coach's tools read cloud rows (`getProgressSummary`, `getNutritionHistory`): flush what is waiting, at most 3 s, before a chat turn.
5. A summary marked at 23:50 and sent after midnight is filed under the new day; an app left open sends none for the night's alerts (02:00, 02:30, 20:00 IST). So a long idle timer (5 min, 15 min at most) and one send just before midnight.
6. Its own owed flag, never `sync_sweep_owed` (that one forces the first sweep).
7. Midnight: delaying the PRO ensure or the streak settle shows a wrong plan or freeze count. Only the rank catch-up may wait up to 10 min; the settle at most a minute.
