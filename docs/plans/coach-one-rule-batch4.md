# Coach one-rule, Batch 4: the weekly report's own numbers, the sleep night, and push copy

Plan v3 (review #1: 5 P1, 11 P2, 3 P3; review #2: 2 P1, 6 P2, 6 P3; all taken; review #3: converged, 5 P2 and 3 P3, all taken).

Branch `coach-one-rule-b4`. Rule: root `CLAUDE.md` §4.4 rule 25. Board items: OI-592, OI-595, OI-607 (each re-read
against `main` at `6a9bab15c` on 2026-12-17 by a read-only seat: each still true; the seat's corrections to the board
text are folded into the units below; line numbers are that tree's).

Execution mode: **inline** (one session, one worktree, one PR). Tier: **L** (Edge Functions and an AI prompt). Three
items: no closure ledger is required (fewer than four); one diagnose doc per item.

Bug history (§4.1.5): `docs/diagnoses/INDEX.md` searched for weekly-report adherence, sleep night, push milestone,
top 5%. OI-595 corrects a choice made in the 4e-i-a B-pass (seat C finding 1 read the key convention the wrong way
round; ledgers `docs/audit/l4e1-pr-flag.closure.yaml:94`, `coach-parity-l4f.closure.yaml:40` are history and stay);
its doc cites that diagnose in `related_bugs`. The other two are the rule-25 class, not a recurrence.

Founder choice (asked in chat 2026-12-17, built as recommended, one sentence each to change before merge): OI-607 =
remove the invented statistics and state only the user's own fact; keep the milestone moments and the near-goal
nudge. "That's elite." and "You're built different." are praise with no number and no named group; they stay unless
the founder says otherwise.

Feature flag (§4.6): none added. Precedent: the three earlier changes of this prompt and its tone shipped without one
(`499802b04`, `4f84a0ea3`, `0949ff47f`); the file's only switches gate manual text. Rollback is a redeploy of the
previous version, read and recorded before each deploy.

Deploys after merge (no schema change, no migration): `weekly-report`, `i-see-you-callout`, `streak-guardian`,
`morning-alert`, `ai-proxy` (the only importer of the tool whose loader moves, through `tool-loop.ts`), plus any
other function whose bundle holds a changed `_shared/` file (found at deploy time by emitting every payload).

---

## Unit A. OI-595: the callout reads the night before the workout, not the one before that

**Writer / reader (measured).** Every app writer stores a night's sleep under the IST date of the MORNING it ended:
`HealthSyncService.syncSleepOnly` (`lib/core/services/health_sync_service.dart:204-217`) and `_syncToHiveLocked`
(`:357-376`) read `fetchSleepHoursLastNight()` (window 18:00 yesterday to now) and call
`HealthWriteService.logSleep(date: nowWall())`; the manual sheet (`profile_provider.dart:788-795`) and the coach chat
(`conversational_log_handler.dart:206`) pass `DateTime.now()`. `logSleep` keys `sleep_log_<IST date>`
(`health_write_service.dart:78-79`) and the push (`sync/sync_health.dart:337-352`) sends the same date to
`sleep_logs.date`; `sleep_logs` has no server writer. App readers: `readiness_sheet.dart:164` and
`profile_provider.dart:726-727` read TODAY's key as last night's sleep. Server: `sleepNightOf`
(`supabase/functions/i-see-you-callout/pr_moment.ts:34-37`) returns `istDatePlus(day, -1)`, so for a PR on day D it
reads the row dated D-1, which is the night before D-1. The callout cron runs 19:30 IST (`CRON_REGISTRY.md:34`).

**Fix.**
1. App: one pure top-level function `sleepRowDateFor(DateTime wall)` in `health_write_service.dart` (the IST date
   a night that has just ended is stored under: `istDateStr(wall)`, with the convention written in its doc). It is
   the single place a WRITE key's date is built (`profile_provider.dart:727` and the restore at
   `sync_health.dart:566` read a key from a date they already hold and are left unchanged; the dev simulator's
   `logSleep(date: day)` goes through the same function): `HealthWriteService.logSleep` (`'sleep_log_${sleepRowDateFor(date)}'`
   and the payload's `date`), `HealthReadService.sleepHoursForDate` (`health_read_service.dart:43-49`), and the two
   sync writers' guard keys (one local `final wall = nowWall();` each, passed to both the guard and `logSleep`;
   `_syncToHiveLocked` keeps its own `now` for `created_at`). The readiness sheet reads through `sleepHoursForDate`
   and is not edited. No behaviour change (`hive_key_contracts_test.dart:218` still finds `'sleep_log_$`).
2. Server: `sleepNightOf` becomes `sleepRowDateOf` and returns the resolved workout day itself (the row dated D
   holds the night before D); `prAfterBadSleep` says "last night" when that date is IST today, else "the night
   before" (`lastNightKey` becomes `istDateStr(now)`). The file header (`pr_moment.ts:1-8`), the function doc,
   `supabase/functions/CLAUDE.md:234` (it states the old convention) and `docs/sot_registry.yaml:21599` are
   corrected.
3. Fixture `_shared/testdata/sleep_night_fixture.json`, two lists: `mornings` `{wall_utc, row_date}` (incl. 00:30,
   02:00, 05:29, 23:59 IST and the UTC day boundary) and `workouts` `{workout_day, row_date, today, wording}`.
   Deno (`pr_moment_test.ts`): `sleepRowDateOf` and the wording over `workouts`. Dart
   `test/contracts/sleep_night_key_parity_test.dart`: `sleepRowDateFor` over `mornings`; then for each `workouts`
   case a real-Hive round trip (`logSleep` at an instant whose `sleepRowDateFor` is `row_date`, read with
   `HealthReadService.sleepHoursForDate(DateTime.utc(y, m, d, 6))`, never a local-midnight parse); a source pin that
   `logSleep`, `sleepHoursForDate` and both sync writers call `sleepRowDateFor`, and that each sync writer passes the
   same `wall` to its guard and to `logSleep`.
4. Every test in `pr_moment_test.ts` that keys sleep by a night (`:34-43`, `:57-123`, with their `sleep({...})`
   fixtures and `asked` order) is rewritten to D.
5. Registry row 109: `fn:i-see-you-callout | which row (date) holds last night's sleep |
   lib/core/services/health_write_service.dart sleepRowDateFor | - |
   supabase/functions/_shared/testdata/sleep_night_fixture.json | test: test/contracts/sleep_night_key_parity_test.dart`
   (a `test:` row: the Dart test holds the App symbol on a code line and names the fixture as one quoted path; a
   `pinned` row would need the function's `index.ts` to import the port symbol, which it does not). OI-595 moves to
   `closed_issues.md` in the same commit (T7).

**Stated.** (i) A manual or chat entry made late in the day is stored under that day and read as the night before
it, as the app's own readiness sheet reads it. (ii) The callout for a PR today needs the row dated today, which
exists once the app synced or the user logged sleep that day; a user whose phone never synced before 19:30 gets no
callout (before the fix they got one about the wrong night). (iii) A sync that runs before the user wakes stores a
partial night and `shouldWriteSyncedSleep` never replaces it that day: an app-side writer weakness older than this
batch, verified in the code at build time and then filed as its own OI (it is not a coach/app difference: both read
the same row). (iv) A workout done before that morning's sync or entry can be followed by a callout that reads the
row written later that day: `workout_exercise_logs.completed_at` is the write time and the callout runs at 19:30, so
the row it reads is the night before that workout either way.
**Mutation.** `sleepRowDateOf` back to minus one; the wording key back to yesterday; `sleepRowDateFor` returning
yesterday (the Dart parity test and the existing sleep key tests red); a sync writer passing another instant to
`logSleep` than to its guard (the source pin red).

## Unit B. OI-592: the weekly report states the app's adherence and never an invented default

**Writer / reader (measured).** `supabase/functions/weekly-report/index.ts`: window = the 7 IST dates ending today
(`istDatesEnding(7, now)`, `:187-189`; the comment `:179-181` wrongly says Mon-Sun); `workoutDays` = distinct days
with an exercise row (`:320`); `plannedDays = days_per_week || 4` (`:350`); `adherencePct = round(workoutDays /
plannedDays * 100)`, uncapped (`:351`), read only by `toneInstructionFor` (`plateau_tone.ts:27`, `< 80` = MIRROR);
the SYSTEM prompt's format template says `Sessions: X/${plannedDays} completed` (`:398`) and `Sessions scheduled: X
days` (`:403`); the user data says `Workout days: ${workoutDays}/${days_per_week ?? 4} planned` (`:469`); `tdee ||
2000` (`:341`, printed `:462`); `current_weight_kg || 70` (`:343`, printed `:433`); `goal || "general_fitness"`
(`:342`); an activity level fallback "moderate" (`:446-448`); `Target weight: ${… ?? "not set"} kg` prints "not set
kg" (`:434`); `current_phase ?? 1`, `current_streak_weeks ?? 0`, `total_workouts_done ?? 0` (`:478-481`) with the
progress read's error ignored (`:241-245`); a failed exercise read leaves `workoutDays = 0` (`workoutError`, `:315`,
is computed and unused); "receives on Sunday at 21:00 IST" (`:391`) while the push cron is Sunday 20:00 IST and the
report is made on demand; the promotion read is bounded by `weekStart + "T00:00:00Z"` (`:360`), which is 05:30 IST.
App rule: `WorkoutRepository.getWorkoutAdherence` (`workout_repository.dart:1150`), ported as `_shared/adherence.ts`
`workoutAdherence` (fixture `adherence_fixture.json`), loaded today only by the coach tool's private
`readAdherenceInputs` (`getProgressSummary.ts:201-257`).

**Fix.**
1. The loader moves, unchanged in behaviour, to `_shared/adherence_reads.ts`:
   `readAdherenceInputs(sb, userId, fromIST, todayIST, periodDays, opts: {label, retryDelayMs?, deadlineMs?})`, the
   two defaults applied inside with `??` (a 0 survives), the constants and the `cancelled` flag moving with it.
   `getProgressSummary.ts` calls it as `const adherenceP = readAdherenceInputs(` (the text
   `get_progress_summary_parallel_queries_test.dart:69` pins) with `label: "getProgressSummary"`, `retryDelayMs:
   ctx.readRetryDelayMs`, `deadlineMs: ctx.softDeadlineMs?.adherence`. Its tests
   (`getProgressSummary_adherence_test.ts`, `getProgressSummary_test.ts`) pass untouched: the proof nothing changed.
   `docs/sot_registry.yaml:21038-21044` is updated in the same commit.
2. `weekly-report/week_facts.ts` (new, pure; its strings are not scanned by the snake_case prose test):
   - `weekAdherenceText(a)`: planned above 0 gives `"<completed> of <planned>"`; planned 0 gives `"none planned in
     these 7 days"`; unavailable gives `"unavailable (could not be read)"` (the sibling wording,
     `nutrition_block.ts:111`).
   - `adherencePctForTone(a)`: the rule's `ratePercent`, or null when there is none or it is unavailable.
   - `storedNumberText(value, unit, readFailed)`: a failed read gives `"unavailable (could not be read)"`; a finite
     number above 0 gives `"<n> <unit>"` (unit may be empty); anything else `"not set"`. The callers drop their
     trailing literal units.
   - `storedCountText(value, readFailed)`: failed gives the unavailable text; a finite number at or above 0 gives
     the number; else `"not set"`.
   - `storedWordText(value, readFailed, format)`: failed gives the unavailable text; a non-blank string gives
     `format(value)`; else `"not set"`. The two fixed texts are never passed through `format` (the goal's format is
     underscore to space plus the sanitizer; the activity level's is the sanitizer).
3. `index.ts`:
   - starts the adherence read right after `weekDates` is built and awaits it with the other reads
     (`readAdherenceInputs(supabase, targetUserId, weekDates[0], todayStr, 7, {label: "weekly-report", deadlineMs:
     10000})`; `onboarding_completed_at` added to the profile select; `profileError`, a null loader result, or a
     throw from `anchorKeyOf` / `workoutAdherence` all mean unavailable, as in `getProgressSummary.ts:380-383`);
   - the progress read becomes `.maybeSingle()` and its error is kept as `progressFailed` (no row is "not set", a
     failed read is unavailable); the profile read stays `.single()`;
   - `istDateWindow` is added to the named import from `_shared/exercise_day.ts` (the file imports other names from
     it today, not this one);
   - `plannedDays` and both `4` defaults go. User data block: `- Days trained: ${workoutDays}` (or the unavailable
     text when the exercise read failed), `- Planned sessions completed: ${weekAdherenceText(a)}`, `- Plan days per
     week: ${storedNumberText(days_per_week, "", profileFailed)}`. System template `:398`: `— Sessions: the Planned
     sessions completed line, as written. [One-word verdict …; when none were planned or it is unavailable, give no
     verdict and say so]`; `:403`: `— Sessions scheduled: the Plan days per week line, as written (when it says not
     set, say so)`;
   - TDEE, current weight and target weight print through `storedNumberText`; goal and activity level through
     `storedWordText` (the sanitizer still runs on a real value); phase, streak weeks and total workouts through
     `storedCountText` with `progressFailed`;
   - a failed or page-cut exercise read (`exerciseError`, or `fetchWleWindow(...).truncated`; not `summaryError`,
     which is another read): the workout lines of the prompt say unavailable and the response OMITS
     `workout_summary`. The app's report card already hides its workout tiles for a null summary, so there is no
     app change and old builds behave the same way;
   - the clause "the user receives on Sunday at 21:00 IST" is removed (the brief's name and section titles stay:
     they are names, not a schedule);
   - the promotion bound is `istDateWindow([weekStart]).start` (`_shared/exercise_day.ts:53-60`:
     the UTC instant of that IST midnight in `Z` form); its ignored error stays "no promotion" (quieter);
   - the window comment is corrected.
4. `plateau_tone.ts` `toneInstructionFor`: `adherencePct: number | null`; null never selects MIRROR. The variable in
   `index.ts` keeps its name, so the shorthand pins in `plateau_tone_test.ts:41-44` hold; the pin of the old formula
   (`:33-36`) is rewritten on purpose; the byte-pinned TONE_MIRROR text is not touched.
5. Registry: row `:121` becomes three rows: adherence `pinned` (App
   `lib/features/train/repositories/workout_repository.dart` `getWorkoutAdherence`, Port
   `supabase/functions/_shared/adherence.ts` `workoutAdherence`, the fixture; `index.ts` imports the port symbol);
   `own:` citing this plan for "the stored TDEE, weights, goal, activity level, plan days and phase, quoted or said
   to be not set / unavailable: the report derives nothing from them" (streak weeks and total workouts stay on
   their existing row `:205`); `own:` citing
   this plan for "the promotion read's lower bound: the IST start of the report's window, a bound only the server
   needs". No send-time row (nothing is stated). This plan names `weekly-report` (it does).

**Stated.** The count is the app's: planned training days of the 7 IST dates ending today, today only once
completed, days before the anchor not counted (the app's `getWorkoutAdherence(days: 6)`). So: a report taken on a
training day before the workout no longer counts today as missed; a deload week is judged against its own planned
days; and a user who trained on unplanned days but missed planned ones reads "Days trained: 4" beside "Planned
sessions completed: 2 of 3" and can get the MIRROR tone (floor 66). A user with no plan rows in the window gets no
MIRROR tone from adherence. Old app builds render the response as before (a missing `workout_summary` already hides
the tiles).
**Tests.** `week_facts_test.ts` (every state of every function, incl. no progress row = "not set" and a failed read
= unavailable, and a fixed text never formatted); `plateau_tone_test.ts` (null never MIRROR; 79 MIRROR; 80 not); a
Deno source test over `index.ts` with comments stripped, scoped to the exact expressions: none of `days_per_week ??
4`, `current_phase ?? 1`, `current_streak_weeks ?? 0`, `total_workouts_done ?? 0`, `|| 2000`, `|| 70`, `|| 4`,
`"moderate"`, `"general_fitness"`, `"general fitness"` (the sanitizer fallback at `:436`), `21:00`, `T00:00:00Z` (the quota's `(freeReportQuota?.used ?? 0)` at `:166` is
a real count and is not in the list), and the promotion read uses `istDateWindow(`; a test of the bound's value
(`…T18:30:00.000Z` of the day before); a test that a failed and a page-cut exercise read both leave
`workout_summary` out of the response; the adherence fixture already binds the port;
`server_text_snapshot_paths_test.dart` stays green.
**Mutation.** null treated as 0 in the tone; `storedNumberText` returning a default number; `?? 0` back on the
streak line; the bound back to `Z` midnight; a page-cut read still sending `workout_summary`; the loader's failure
path returning an empty map instead of null (the tool's existing tests redden); `weekAdherenceText` printing days
trained, on a case where days trained and planned sessions completed differ.

## Unit C. OI-607: push copy states only what is true of the user

**Writer / reader (measured).** `supabase/functions/streak-guardian/message.ts`: day 14 "Most people quit by now —
you didn't." (`:34`, pinned verbatim by `index_test.ts:10-14`); day 30 "You're in the top 5% of users." (`:37`).
`supabase/functions/morning-alert/message.ts`: day 30 "You're in the top 5% of AVYA users." (`:82`); day 100 "You've
done what 99% of people only dream about." (`:88`). No data backs any of the four, and they are the only claims
about other people in any push text (every `message.ts` and inline push body searched). Milestones: streak days 7 /
14 / 30 / 50 / 100 and every tenth day above 10 (streak-guardian), 7 / 30 / 50 / 100 (morning-alert), workout counts
10 / 50 / 100 from the stored `total_workouts_done` (morning-alert `:63,91-100`). App: badges at workouts 10 and 50
counted as distinct completed days (`badge_service.dart:50-51,113-114`) and streak WEEKS 4 / 8 / 12 (`:55-57`); no
streak-day moment. Near goal: `abs(weight - target) < 2` and not `targetReached` (both files); the app's only goal
rule is `targetReached` (0.5 kg, `target_weight_check.dart:97-120`), already ported and pinned (rows `:202-203`).

**Fix.**
1. The four sentences are removed; nothing replaces them:
   - streak-guardian day 14: `"14 days of consistency. Keep going!"`
   - streak-guardian day 30: `"A full month of training. Log today to keep it alive!"`
   - morning-alert day 30: `` `30 DAYS, ${firstName}! A full month of consistency. ${…}` `` (rest unchanged)
   - morning-alert day 100: `` `${firstName}, 100 DAYS! Triple digits. ${…}` `` (rest unchanged)
2. `supabase/functions/_shared/push_copy_claims_test.ts` (it imports both functions' `message.ts`): (a) every
   quote or backtick literal of the two files, comments stripped, found by one regex (no TS lexer helper exists in
   the tree): `` /`(?:[^`\\]|\\.)*`|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'/g ``, with an assertion that it finds
   `A full month of consistency.`, `Triple digits.` and the two streak-guardian strings (so an empty scan cannot
   pass; text nested inside a `${…}` of a template is not seen by the regex and is covered by (b)), and (b) the outputs of `pickStreakMessage`,
   `selectStreakMessage`, `generateFreeAlert` and `generateProLightAlert` over streak 1..120, workout counts 1..120,
   every goal string `generateProLightAlert` branches on, near goal on and off, a recent PR on and off, today's
   workout and rest, yesterday on target, a null snapshot:
   none matches `/\d+\s*%/`, `/percent/i`, `/\b(most|other|many|few|all) (people|users|sailors|athletes)\b/i`,
   `/of (AVYA )?users/i`, `/of people/i`, `/\btop (\d+|five|ten)\b/i`, `/\b(everyone|nobody)\b/i`. The verbatim pin
   of day 14 (`streak-guardian/index_test.ts:10-14`) is rewritten.
3. Registry, all four OI rows change in the commit that closes OI-607: rows `:94` and `:96` become `own:` citing
   this plan: "streak-day and workout-count moments: the push quotes the user's stored streak days and stored total
   workouts; the app marks no streak-day moment, and its workout badges count distinct completed days, a count the
   server's snapshot does not carry". Rows `:200` and `:201` become `own:` citing this plan: "a 2 kg nudge threshold
   only the server states; reached is the app's rule (pinned rows)".
4. The badge count against the stored total (workouts 10 and 50) is an app-side difference (two app numbers), read
   in the code at build time and then filed as its own OI; it is outside what a push can close.
5. OI-607's stale evidence (the 0.2 kg chart rule; "no app counterpart" for workouts 10 and 50) is corrected in its
   closing text.

**Stated.** Old app builds are unaffected (server text only). The four resulting strings were read in both branches
of each ternary: spacing and punctuation hold.
**Mutation.** Each of the four sentences restored in turn (each red through the literal scan and the output sweep);
the literal scan removed (the sweep alone must still catch a reachable sentence).

## Cross-cutting

- Board: OI-592, OI-595 and OI-607 move to `docs/audit/closed_issues.md` in the closing commit (`closes-oi:`
  trailers); the two new OIs are minted with `scripts/mint_oi.sh` after their claims are read in the code.
- Diagnose docs: one per unit (`…-b4e595`, `…-b4e592`, `…-b4e607`; ids grepped free before use), tier 6 names the
  deploys.
- SoT registry: `server_adherence_rule` gains the weekly-report reader and the new loader file; a sleep concept, if
  one exists, gains `sleepRowDateFor`; cites remapped once.
- `dart run scripts/check_context_artifact_budget.dart` after the doc edits (`supabase/functions/CLAUDE.md` changes).
- Gate loop, whole-project analyze, the whole Deno suite, `deno check` of every touched function, both test folders
  of each touched app feature, then PR, CI, an independent B-pass, the plan-review record, merge, deploy, verify,
  records.
