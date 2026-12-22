# AS2d3: a night synced while asleep gets its full hours (OI-695)

Part of AS2d (AS2d1 readiness line, AS2d2 steps, **AS2d3 this**, AS2d4 the bonus entries). Built on `as2d2-steps`. Status: v3.1, converged: round 2 and its confirming pass are folded in (v1 was one plan for steps, sleep and readiness; its round 1, two seats, is answered at the end). Tier: account by the classifier on the product files. No migration, no deploy, no server change.

## The fault

`HealthSyncService.fetchSleepHoursLastNight` sums the sleep sessions from 18:00 yesterday to now. Its two callers, `syncSleepOnly` and `_syncToHiveLocked`, store the sum only when `sleep_log_<today>` is absent (`shouldWriteSyncedSleep`). So an app open at 03:00, or before a watch has handed over the whole night, stores a short night and nothing replaces it. Readers: the readiness sheet's sleep axis (`HealthReadService.sleepHoursForDate`), `dailySleepProvider` and `BiometricNotifier`, the coach snapshot (`ai_snapshot_builder`), the cloud row and the server's callout after a bad night.

## D1. Which night a sleep belongs to

New file `lib/core/services/sleep_nights.dart`. `typedef SleepSession = ({DateTime from, DateTime to})`: the plugin's `HealthDataPoint` cannot be built in a test.

Pure `sleptHoursOfNight(sessions, dayEnd)`, `dayEnd` = 18:00 of the PHONE's calendar day of `wall`, in the phone's zone (for yesterday the calendar day before it, built from its date, never by taking 24 hours off). Not of the row's IST day: a phone in New York in the evening already has the next IST day.
- sessions with no length or ending before they start are left out; overlapping or touching ones are merged (two apps can report one night);
- a merged sleep belongs, WHOLE, to the day its middle falls in: after 18:00 the day before, up to and including 18:00. Nothing is cut.
- the sum; null when nothing belongs.

So 23:00 to 07:00 is this morning's; tonight's sleep from 21:00, read at 23:30, is tomorrow's and no longer added to today's; 09:00 to 17:00 and 14:00 to 22:00 (night workers) stay whole on their day; a nap in the afternoon is part of the day, as today when the first sync comes after it. The 18:00 is the phone's, as now, so a phone abroad reads the night it reads today; only the row's name is the IST day (`sleepRowDateFor`), as now.

## D2. What may replace what

`HealthWriteService.keepFullerSleep({dayKey, hours, owner, onlyRaise})`, hours in (0, 24] as in `logSleep`, a thrown error told and given back as `false`. In one synchronous stretch: the owner is still `owner`; reads the row NOW; then
- no row: writes it, unless `onlyRaise`;
- a row with `source == 'health_connect'` and fewer hours: replaced;
- anything else (more or equal hours, a manual or coach entry, a `cloud_restore` row, a row with no source): left alone.

It needs no lock, for the reason `raisePastSteps` gives: nothing is awaited between the check and the put, and a Hive put is readable at once. So of two syncs at once the fuller reading wins in either order, and a manual entry saved during the read wins. `logSleep` itself is unchanged for the manual and coach callers; the row's map is built by one private helper that both use. When it wrote, it starts `syncSleepNow` and `pushSnapshot` as `logSleep` does. The return says whether it wrote.

## D3. One pass for both callers, and yesterday

`syncSleepNights(read)` in the same file, `read` = `Future<List<SleepSession>?> Function(DateTime from, DateTime to)`; it holds everything but the plugin call and returns whether today's night was stored:
1. `owner` = the open Hive owner; null: return false, nothing is read. (The splash runs the health sync before a session is open; without this its closed box would throw at each cold start.)
2. one instant `wall = nowWall()`; ONE read, from 18:00 two days ago less 12 hours (so a sleep that began before is whole) to `wall`; null or empty: return false.
3. today's night: `keepFullerSleep(dayKey: sleepRowDateFor(wall), onlyRaise: false)`.
4. yesterday's night, `onlyRaise: true`, for the day before: a night stored short at 03:00 is put right even when the app was not opened again that day. Only when the phone's calendar day (`wall.toLocal()`) IS the IST day; abroad the two names differ for part of the day and the wrong night could be raised.

`fetchSleepHoursLastNight` becomes `fetchSleepSessions(from, to)`: the same silent permission check, no dialog, null on the web, on an error (told, as now) and without the permission. `syncSleepOnly()` is `syncSleepNights(fetchSleepSessions)` in its try/catch. `_syncToHiveLocked` awaits `syncSleepOnly()` in the place of its own copy, still before the steps permission, so neither can stop the other. `lastSyncWroteData` is not touched, as now. `shouldWriteSyncedSleep` goes away; its rules live in D2.

**Why a missing yesterday stays missing.** The health sync runs before the cloud restore at launch. On a phone where another account signs in, a hand-entered night of that account can still be only in the cloud; a health reading written first would make the restore skip it and then overwrite it. Raising an existing synced row cannot do that. Today's row has that exposure already; this plan does not change it.

## Stated limits

- A short night that went through a reinstall comes back as `cloud_restore`: we no longer know who entered it, so it stays.
- Check-in answers already given are not changed: the sheet reads sleep when it opens.
- When both nights are written in one pass (rare), the sync and the snapshot push start twice; the push skips an unchanged row.
- Rare hours: a sleep from 15:00 to 22:00 is tomorrow's, so today's row is empty that evening; one with a long waking around 18:00 can fall on two days; one read before and after it crosses that middle leaves its first part on the first day.
- A raised row is not announced: an open Profile screen shows the old hours until it reads again, and a server callout that already went out is not sent again. As with the first write today.
- Nights older than yesterday keep what they have.
- The cloud row is last-writer-wins between two phones, as today.
- A nap counts toward that day's hours (D1), and a later sync can now raise a row to include it: a night of 7.5 h and a 40-minute nap read 8.2 h. Before, the first reading of the day stayed. On the founder's list with the other Captain's Log rules (code review of PR 594, finding 1).
- A `health_connect` row an older build wrote with two apps' sessions summed is never lowered: the pass only raises. Pre-launch rows only.
- A second fix rides in this landing: OI-726 (diagnose `9e47d1`), one row rule for every reader of a night's hours (`HealthReadService.sleepHoursOfRow`: the coach, Profile, the check-in and the coach's pattern finder). It was found while building and reviewed in the code review, not in the two plan rounds. The server's callout keeps its own reading until OI-727.

## No switch

It replaces only a synced row by a fuller reading from the same source. A switch could not undo a replaced row and the old path is the fault. A bad release is fixed forward. (Same decision as AS2d2.)

## Tests (each red before the code)

- `test/contracts/sleep_nights_behavioral_test.dart`, the rule: every case named in D1; both sides of 18:00; overlap, one inside another, touching, back to front, no length.
- The pass, over the real healthBox with an injected `read`: 03:00 stores 4 h, 08:00 raises it to 7; a shorter later reading changes nothing; manual, coach, restored and source-less rows stay; yesterday short is raised, missing stays missing, and is left alone when the phone's day is not the IST day (the phone's offset is a test seam, `debugPhoneUtcOffset`, so CI runs it); no open session: nothing read, nothing told; null and empty answers write nothing; a manual entry saved during the read stays; another account during the read: nothing written; two passes with 7 h and 5 h in both orders end at 7; the row has `duration_hrs` and `sleep_hours`; the read's two instants.
- The writer: 0 and above 24 hours refused; a closed box gives `false`, not a throw.
- Source pins for what the plugin hides: `_syncToHiveLocked` awaits `syncSleepOnly()` once, before the steps permission; `fetchSleepSessions` guards the web and never asks for permission.
- The row read back through `sleepHoursForDate`.
- `sleep_night_key_parity_test.dart` and `readiness_sleep_axis_test.dart` pin the old shape (two `logSleep(` calls, `shouldWriteSyncedSleep`): repointed to the new one, each rule kept.
- Mutants: each clause of D1, D2 and D3.

## Docs

`sot_registry.yaml` `sleep_logs`, `lib/core/services/CLAUDE.md`, `docs/naming_conventions.md` (`sleep_nights`, `keepFullerSleep`), a diagnose doc, OI-695 closed in the commit.

## Not in this landing

The Log entry for sleep (AS2d4), quality, bed and wake times.

## Review log

Round 1 (v1, both seats): sleep findings and their answers.

| Finding | Answer |
|---|---|
| A P1-3 the "fuller wins" check ran outside the write, so a shorter reading could land last | D2: check and put in one stretch |
| A P2-1 a source test counts the `logSleep(` calls | listed under Tests |
| B P2-1 naps, tonight's early sleep and overlapping apps make the sum too large | overlaps merged, tonight's sleep is tomorrow's; an afternoon nap is part of the row, said in D1 |
| B P2-2 a missing yesterday is the commonest late-watch case | not filled, with the reason in D3 |
| B P2-3 "once" was undefined for yesterday | no marker: one read covers both nights |
| both: raw device clock and device midnight | one `nowWall()`; the phone's 18:00 is kept on purpose (round 2) |

Round 2 (v2, `needs-changes`, no P0 or P1, two P2, seven P3):

| Finding | Answer |
|---|---|
| P2 with IST intervals a phone in New York loses the morning's sleep in the evening | the phone's own 18:00, as now; yesterday only when both calendars agree |
| P2 where `owner` is taken, and null at the splash | D3.1, before the read; the writer catches |
| P3 14:00 to 22:00 was split over two rows | D1: a sleep is whole, by its middle |
| P3 no test of the wiring; type of the sessions | the pass takes `read`; `SleepSession` |
| P3 wrong provider name; today's own exposure to the restore; two pushes; the hours guard | corrected or stated |
| P3 source tests and the registry's line range shift | Tests, Docs |

Confirming pass (same seat, on v3): one P2, four P3. P2 `dayEnd` still named the row's IST day: now the phone's day. P3: the rare hours and the unannounced raise are stated limits; `toLocal()`; tests for the hours guard and the error path; the doubled 24 hour rule dropped.
