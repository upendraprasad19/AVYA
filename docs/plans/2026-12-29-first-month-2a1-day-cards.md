# First month, piece 2a-1: the app tells the server what Home shows for the coming days

Tier L (new table). Inline, one worktree, branch `fm-day-cards`, PR into `develop`. Agreed by the founder
2026-12-28 as part of piece 2: the early message says "{N} minutes today, {first exercise} first". This
slice stores those facts; 2a-2 (the message) reads them. Split from one plan after two reviews.

## Why the app sends them

Home's minutes come from the app's session estimate over the shown warm-up, injuries and finisher. A
server copy would be a second rule (CLAUDE.md rule 25).

## Table `user_day_cards`

`user_id` (primary key, references `users`, cascade), `days jsonb`, `updated_at`. `days`: today and the
next 13 IST days that `calendarDayStatusOf` draws as `planned` on the row `getScheduleForDate` returns, the
pair Home's strip uses: `{"2026-12-30": {"w": "Push", "m": 48, "x": "Bench Press"}}`. No such day: `{}`.

- `w`: the row's `workout_name` as stored. 2a-2 uses an entry only when it equals today's stored name.
- `m`: Home's minutes; left out unless 1 to 300.
- `x`: `exercise_name` (else `name`) of the first exercise that is a map; left out when blank.
- `w` and `x` pass `pgSafeText`, control characters become blanks, and they are cut by `cutText` at 80 characters; a changed `w` matches nothing.
  Fourteen such days fit the check (`octet_length(days::text) <= 8192`).

Written through `record_day_cards(p_days jsonb)`, caller's rights, account from `auth.uid()`. A user can
also write their own row directly, so 2a-2 treats every value, `updated_at` included, as the user's text.
Policies: own row for select, insert and update; column grants without `user_id` on update; no delete;
`anon` nothing.

## Writer: `lib/core/services/day_card_recorder.dart`

`DayCardRecorder.refresh()`, shaped like `OpenDayRecorder`. Sends nothing: on web; with
`configBox['disable_day_cards']`; signed out or while a sign-out or account deletion runs; before this run's
restore came back (`restoreSettledForCurrentUser`, which also says the open boxes are this account's), so an
old copy never replaces another phone's (a new account's restore is cancelled and never settles, so
onboarding says `planMadeHere()` for the open boxes instead); while a phase is being built; when the profile cannot be read (that
counts as every injury and would shorten the days). What was confirmed is kept in memory for this
opening of the account's boxes, compared before any network: every start and every sign-in sends once,
later only a change does. The account is checked
again after the token; the request carries that token.

Called from `app.dart`: on resume, on leaving the screen, and at the end of a restore (the cold start); and
from onboarding once its first cloud write is over, whichever way it ended.
Leaving the screen is best effort (the system may cut the request); the next open sends it. Until then the
message can name an exercise swapped away or old minutes: accepted, as the week row lags the same way. Two more, accepted: a request that timed
out can still land after a newer one, and leaving the app while a plan is being repaired can send half of
it; the next open or change sends the right days.

`homeShownMinutes(row, context)` in `session_estimate.dart` now holds Home's two inputs; Home calls it.

## Tests

`test/contracts/user_day_cards_writer_to_reader_test.dart` (the real recorder over real Hive and a stub
server), the shared fixture `supabase/functions/_shared/testdata/day_cards_fixture.json` (2a-2's Deno test reads
it too), `test/sql/user_day_cards_local.sh`. Two source pins on Home's minutes follow the shared function.

Breaks: 31 in Dart, each red (two more showed a doubled owner check, removed: the app's boxes answer
nothing while the session and the open account differ); 13 in SQL, 12 red, the
last is no break (Postgres checks the size before it compresses).
