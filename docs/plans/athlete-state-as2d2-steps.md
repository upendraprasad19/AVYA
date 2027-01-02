# AS2d2: past days get their full step count (OI-724)

Part of AS2d (design §3 "bonus" row, §5 AS2). AS2d is four landings: **AS2d1** the Reports readiness line (OI-725), **AS2d2** steps (this), **AS2d3** sleep (OI-695), **AS2d4** the bonus entries of the Captain's Log, which need the three before them. Base: `main`. Status: v2.2, converged (one plan for all three was v1; round 1, two seats, said `needs-changes` and to split it; round 2, a fresh seat, `needs-changes` on v2; its confirming pass left one P2, folded here as it asked). Tier: account by the classifier on the product files. No migration, no deploy, no server change.

## The fault

`HealthSyncService._syncToHiveLocked` writes `step_<today>` with `fetchStepsToday()`, midnight to now. Nothing reads an earlier day again, so a day keeps the count of its last sync, on the phone and in `daily_steps`. The coach's `step_history_7d` (`ai_snapshot_builder.dart`, `_getStepHistory`) states those counts today.

## D1. One pass a day over the last 14 days

New file `lib/core/services/steps_reread.dart`, class `StepsReread`, one public function:

`Future<void> run(Future<int?> Function(DateTime from, DateTime to) read)`

1. `today` = `istDateStr(nowWall())`; `owner` = the open Hive owner. When `healthBox['steps_reread_on']` equals `today`, stop. A second call while one runs gets the same future. After a pass that did not finish, the next one of the same owner waits an hour (kept in memory, so an app start tries again).
2. For each of the 14 IST days before today, newest first: `read` its interval with a 5 second limit. The ends are `istMidnightUtc(utcDateOfIstDateStr(day))` of the day and of the day after (`ist_date.dart`), right in any zone; never `DateTime.parse`.
3. When an answer above 0 comes: `HealthWriteService.raisePastSteps(day, steps, owner)`. In one synchronous stretch it checks that the owner is still `owner`, reads the stored row NOW (not before the wait), and puts the new row only when the count is above the stored one. When the owner has changed the pass ends. The method takes no lock: nothing is awaited between the check and the put, and a Hive put is readable at once. It starts no sync and no snapshot push: the next full sync sends the row, as it sends today's. A box that is closed gives a failed `WriteResult`, never a throw.
4. A null answer, an error or a time-out is skipped and the older days are still read. Dart cannot cancel the plugin's call: a late answer is dropped.
5. When every day was answered (0 is an answer), `steps_reread_on` = today, by the same writer.

Written row: `{type: 'step_log', date, steps, source: 'health_connect', created_at}`, the shape of today's row. So:
- **Zero is never a count.** Android answers 0 for "no data" and for "no steps"; neither is written, and a stored 0 is replaced by any real count.
- **Never lowered.** The coach's history and Home only ever see a larger number. A second phone with an empty health store, a restored row, a partial answer: the larger count stays.
- **A late watch** is caught by the next days' passes, until the day is 14 days old.
- **No mark on the row.** `steps_reread_on` alone tells a reader (AS2d4) up to which day the counts were checked.

## D2. Who calls it

`HealthSyncService` gains `Future<int?> fetchStepsBetween(DateTime from, DateTime to)`: null on the web and without the permission; an error is told once a run and gives null. `_syncToHiveLocked` hands it to `StepsReread.run` after the weight step, behind the same permission, and does NOT wait: the splash awaits `syncToHive` and 14 reads must not hold the first screen. The future has its own error sink; it does not set `lastSyncWroteData` (nothing on Home shows a past day). At that point the user's box is open, because the sleep step above has already read it. `syncToHive()` itself is not changed.

`fetchStepsToday` reads from the IST midnight of `istTodayStr()` to `nowWall()`, one clock for both ends and for the key. In India nothing changes. East of India the row held steps of the evening before, too many, and the pass could never lower them. `sync_service.dart` and `sync_health.dart` are not touched: `_syncStepsLogs` already sends every `step_` row whose fingerprint changed, and names its columns.

## Stated limits

- West of India today's row starts at the IST midnight, in the phone's afternoon or evening: it shows part of the phone's own day. The app's days are IST days everywhere.
- The cloud row is last-writer-wins on (user, day). A second phone with a lower count can lower it; the first phone keeps its own number and only a reinstall would read the lower one. As today.
- Days older than 14 days keep what they have. Health Connect gives an app without the history permission the 30 days before its first grant, so 14 are inside it.
- A count that Health Connect itself later lowers (a deleted record) stays at the higher number.

## No switch

The change writes only a larger count from the source the row already has, on days already over, and the marker. A switch could stop the pass but not undo a row already raised, and the old path is "wrong for good". A bad release is fixed forward.

## Tests (each red before the code)

`test/contracts/steps_reread_behavioral_test.dart`, over the real healthBox with an injected `read`, the test clock and `setUpHiveForTests` (owner changes by opening another user's session):
- the 14 intervals, exactly, as instants; not today, not day 15; on a machine in another time zone;
- a low row is raised, a missing one filled, a higher one kept, a stored 0 replaced, an answer of 0 or null writes nothing;
- a restore that writes the row during the wait is respected;
- a second call the same day reads nothing; the next day reads again; two calls at once read once;
- an error, a null and a time-out (a read that never answers, under a fake clock) are skipped, the older days are still read, the marker stays off; the next call within the hour reads nothing, after it everything;
- a late answer after the time-out writes nothing;
- a sign-out, and another account, during a wait: nothing written, no marker, no further read;
- the row then goes through the real `_syncStepsLogs` payload unchanged in shape (or, if that needs the network, `todayStepLogOf` and `_getStepHistory` read it).
`fetchStepsToday`'s interval is a pure function with its own test. Source pins: the one call, not awaited, after the weight step; `fetchStepsBetween` guards the web. Mutants: each clause of D1.

## Docs

`sot_registry.yaml` `daily_steps` (the two writers it lacks, its wrong `key_prefix` `steps_`, the marker), `naming_conventions.md` (`StepsReread`, `steps_reread_on`), `lib/core/services/CLAUDE.md`, the diagnose doc, OI-724 closed in the commit.

## Not in this landing

The Log entry, sleep, `avg_steps_7d` (`stat_snapshot_service.dart`: nothing reads it), any judgement on steps.

## Review log

Round 1 (v1, both seats `needs-changes`, no P0). Steps findings and their answers:

| Finding | Answer |
|---|---|
| A, B `final` at 00:05 freezes a day before a watch has synced | no `final`; 14 days are read every day |
| B a stored 0 became a settled "0 steps" | zero is never written, a stored 0 is replaced |
| A the stored row was read before the wait | read after it, D1.3 |
| A no way to test it: the plugin is private | `read` is injected into a class of its own |
| A no owner check; a sign-out would loop 13 failing reads | D1.3 ends the pass |
| A up to 14 reads on the splash, no time limit | not awaited, 5 seconds each |
| A the push can lower the cloud's count | stated limit |
| A today's read from IST midnight needs a clamp | today's read is not changed |
| A the switch lacked a removal item and a row | no switch, with the reason |
| A registry: missing writer, wrong prefix | Docs |
| B too large | split in four |

Round 2 (v2, `needs-changes`, no P0, one P1):

| Finding | Answer |
|---|---|
| P1 a gate allows `healthBox.put` only in the named writers | the two writes are `HealthWriteService`'s |
| P2 one bad day would block all older ones, and every sync would start again | skipped, and an hour between tries |
| P2 no method supplies `read`; no permission, an error and no answer look alike | `fetchStepsBetween`, D2 |
| P2 a time-out does not cancel the plugin's call | said; the late answer is dropped |
| P2 east of India today's row is too high and never lowered | today's read starts at the IST midnight |
| P3 name the interval helpers; `lastSyncWroteData`; the wrong test seam | D1.2, D2, Tests |

Confirming pass (same seat, on v2.1): every round 2 finding closed; one new P2: the writer's lock and sync behaviour were not said. Folded in D1.3 and D1.1. The seat asked for the lock of the other methods; the answer is the synchronous stretch, which needs none.
