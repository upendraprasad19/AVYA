# First month, piece 2a-2: one early message instead of the morning message

Tier L (migration + Edge Function). Inline, one worktree, branch `fm-early-message`, PR into `develop`.
Agreed by the founder 2026-12-28. Needs 2a-1 (`user_day_cards`). 2b (a tap opens its screen) and 2c
(quarter-hour times, the app-side reach function pinned to this rule, the reminder promise) follow.

## Today

`workout_reminder_open` (migration 220): `u` = usual time in minutes, `f` = the first quarter hour at or
after `u - 30`, `w` = wake-up time (07:00 when empty). A user has an early reminder (`has_early`) when
`f > floor15(w)` with the morning message on, `f >= w` with it off. Everybody else gets only the 21:00
nudge, so whoever trains by 7:30 AM hears nothing before training.

## The rule: a third kind, `morning`, inside `workout_reminder_open`

Open when: `u >= 30`; `NOT has_early`; `f` from 03:30 to 11:45 (the deliver jobs run 03:30 to 12:15 IST); now
at or after `f` and before `u`; and with the morning message on, the current quarter not after `floor15(w)`,
so it never follows the morning message. With the message off it also opens before the wake-up time: the
founder agreed "morning message off: the early message still goes", and the training time is the person's
own. The range stops at 11:45 because of "Good morning". `early` and `evening` answer what they answer today. Message off
and `f >= w`: the existing early reminder in its own words.

A person whose wake-up time is after 12:15 gets no morning message today and now gets this one.

## The claim

`workout_reminder_claim` (same signature): `evening` may take over a row of kind `morning` of the same day,
nothing else is claimed twice a day: `WHERE s.sent_day < excluded.sent_day OR (s.sent_day = excluded.sent_day
AND s.kind = 'morning' AND excluded.kind = 'evening')`. The dry branch asks the same question. After a
takeover the row is `evening`, so a second evening claim is `taken`, and its release opens only the evening
again (the morning window is over by then). So a person can get this message and the 21:00 nudge; a person
with the ordinary early reminder still gets no 21:00 nudge (unchanged).

## The pick

`workout_morning_due(p_offset, p_limit, p_now)`: users whose `user_day_cards` row has an entry for today
(their app shows a workout to do) and without a claim today, for whom `workout_reminder_open(..., true, 'morning', ...) OR workout_reminder_open(..., false,
'morning', ...)`: exactly what the claim can accept with either preference, and no second copy of the
arithmetic. Only the app builds that send day cards have a row (from 55 on), so nobody qualifies until that
build is out.

## Who sends it: `morning-alert`, deliver mode, before the morning messages

One run sends both, so the common case (wake 7:00, training 7:30, same quarter) cannot race.
`morning-alert/early_workout.ts`:

1. Every page of the pick, then: today `planned` on the strip with 4a's vetoes; nothing logged today;
   `workout_reminders` on (the detailed preference read: a failed one stops the step). The planned-day part
   of `workout-window-closing/index.ts` moves to `_shared/planned_today.ts` and both functions call it. A
   failed read sends no early message.
2. Twenty at a time: name, words, claim (database clock), push. `refused` releases the claim and the morning
   message goes. `unknown` keeps it: the person may have it. So a push lost without an answer can mean
   neither message: accepted, the early reminder's policy. A push is given 10 s (`timeoutMs` in
   `_shared/send_notification.ts`). A claim that answers an error is released once, best effort: it may have
   been written, and nothing was pushed.
3. The step races 45 s (`deps.earlyDeadlineMs` in tests); the timer is cleared and the losing promise has its
   catch. When time is up the run goes on at once, whatever hangs; a shared stop flag is read
   before each claim, so nothing is claimed later. Whoever was not claimed gets the morning message. (A
   claim already on its way when time runs out can still land: accepted.)
4. The step is wrapped: a throw anywhere is "no early message".
5. The morning messages skip every user with a claim of kind `morning` today, read per chunk from
   `workout_reminder_sends`, so an earlier quarter counts too; the Monday sentence alone is skipped with it.
   Another kind silences nothing. A read gets 5 s; if it
   fails or hangs twice, this run's own claims are skipped and the rest is
   sent: a second message rather than none.

It runs also when nobody has a morning message this quarter. `DISABLE_WORKOUT_REMINDER_TIMING` = `true` switches
steps 1 to 4 off, dry or not, never step 5. Dry run: claims dry (kept in memory, no rows), sends and writes nothing, counts `would_send_early`, leaves
those users out of the morning count. `error_summary` names `early_due_read_failed`,
`early_schedule_read_failed`, `early_prefs_read_failed`, `early_step_failed`, `early_deadline`,
`claims_read_failed`; the row ends `failed` for the failed whole reads, a throw, the deadline
(`early_deadline`), all claims failed (`early_claims_failed`) or all pushes refused (`early_pushes_refused`).
Whoever was surely not told (a refused push, a claim that answered an error) gets the morning message even when the
release fails.

Accepted as rare: a claim that was written while its answer was an error, or a refused push, AND a release that
fails too: this run still sends the morning message, but a person whose morning quarter comes later gets
neither. A wake-up time or the morning switch changed within the same quarter can bring both.

The deliver jobs need no longer timeout: `pg_net` only stops waiting for the answer after its default, the
function runs on; nothing reads that answer (`cron_call_log` is written by the function).

`clock12`, the claim, the release and the paged pick move to `_shared/workout_reminder.ts` (the pick takes the
function's name); `workout-window-closing` keeps exporting them from the same two files, behaves the same, and
is deployed together with `morning-alert`.

Order: 2a-1's migration live, then this one (its pick is checked against the table), then both functions.
A function deployed first would end `failed` every quarter; the morning messages would still go.

New deps of the handler: `loadScheduleDays`, `loadPartialDays`, `sendDetailed`, `timingOn`, `earlyDeadlineMs`,
`skipReadTimeoutMs`.

## Words

Title `{Workout} at {6:00 AM}` (`Workout` without a name). Body: `Good morning, {name}. {N} minutes
today, {first exercise} first. Don't overthink it, just show up.`

- The middle sentence comes from today's entry in `user_day_cards`, only when its `w` equals today's stored
  `workout_name`. All three are the user's text: `w` compared only, `m` a whole number 1 to 300, `x` through
  `sanitizeIdentifier` with an empty fallback (80 characters, the app's own cut), as the name: what is left
  empty is left out, never "there".
- IST Monday, weekly reminder on, its kill switch off: the last sentence is `MONDAY_REMINDER_TEXT`.
- No name: `Good morning.` No minutes: `{First exercise} first today.` No exercise: `{N} minutes
  today.` Neither: left out.
- Partial day: the existing partial line; on such a Monday the weekly sentence follows it. It opens `/train`, as that
  line does today ("tap Complete"); every other one opens `/home`. The line's builder moves to `_shared` with
  `clock12`.
- Private mode: no name from memory.

## Migration

Draft, then minted and applied: `kind` also allows `morning` (`workout_reminder_sends_kind_check` is swapped
under a 5 s lock timeout); the two functions re-created; `workout_morning_due`. Functions for the service role only, caller's
rights. No row changed or deleted. Rollback block: `morning` rows become `early`, then 220's check and bodies,
then the drop.

## Tests

- SQL (docker, mutants, on 220's grid, which has uneven wake minutes): `early` and `evening` equal 220's
  answers cell by cell; `early` and `morning` never both open; never after the morning message's quarter; the
  pick contains every claim that answers `ok`, for on and off; the 03:30 and 11:45 edges; no entry for today = not
  picked; `anon` and `authenticated` refused on the new function. Claims: evening after morning `ok` then `taken`; after early `taken`; the same dry; two sessions at
  once; release. Grants; the rollback run with a `morning` row.
- Deno, on the real handler: every sentence, on 2a-1's fixture; a name that differs; same quarter = one
  message; an earlier quarter's `morning` claim silences the morning message, an `early` one does not; the
  Monday sentence alone; rest day, reminders off, trained already, each failed read = morning message; message
  off with `f` before, at and after the wake-up time; refused, unknown, a claim error, an unknown claim answer; a hung push and a hung read = the morning messages still go, no
  later claim; a hung skip read; a name and an exercise of only refused characters, and a Hindi name; the kill
  switch with a `morning` row of before; a throw; empty and failed morning pick; the claims read failing once and twice; all pages
  before the first claim; dry run; kill switch; summaries.
- Pins that move: `workout_reminder_sends_migration_test.dart` (the `.rpc` calls, the files scanned for a copy
  of the rule, the claim's `WHERE` in the newest migration), the registry's "at most one a day",
  the preference guard's list of readers, the unbounded-read gate.

## Proof before a 55 build exists

Local SQL and Deno, then after apply and deploy a live dry run (nobody qualifies). No real send.

## Records

`docs/sot_registry.yaml`, push.md, `docs/architecture/coach-one-rule.md` (both sentences `test:` the fixture),
`backups/` ledger with the apply, PROGRESS.
