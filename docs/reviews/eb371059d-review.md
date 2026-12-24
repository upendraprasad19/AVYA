---
reviewed_at: 2026-12-24T11:39:00+05:30
staged_against: eb371059d (branch as6-coach-reads-log, PR 632, checks green on a66e27d2d)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, guard_without_its_mirror, clock_zone_dependence, prompt_contradiction, doc_drift, off_path_byte_identity]
findings_count: 4
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), every finding terminal
---

# Code Review — AS6b-3 (eb371059d), the weekly report beside the 7 days before, dark

Counts: P0 0, P1 0, P2 0, P3 4. The numbers (C1) are right in every case I counted by hand; the dark path (C2) is byte for byte the old one by my reading of the diff; the 14-date reads (C3) change nothing in the report's own window.

## Finding 1 — P3 — function_exception_swallow
- **file:line:** supabase/functions/weekly-report/index.ts:341 and :388
- **claim:** Both new calls (`proteinBeforeText`, `sessionsBeforeText`) run outside any try. The comment at :387 says the placement means "nothing here can cost this window's own number", which is true of the number, but a throw would reach the handler's outer catch and cost the whole report (HTTP 500, every retry the same), not just the added text. Today it cannot throw: the rows are normalised to string-or-null (`schedule_rows.ts:163-165`), `rowAsShown` and `dartTryParseIstDate` are total, and `mealEntriesOfCloudRows` guards every field. Off, nothing new can throw (`isWeekBeforeOn` short-circuits before reading the env; `istDatesEnding(7, now)` cannot fail).
- **verification:** `sed -n 330,345p` and `sed -n 372,390p` of index.ts; `sed -n 150,170p _shared/schedule_rows.ts`.
- **suggested-fix:** wrap each call in the same kind of try as the fold (`""` on a throw, one `console.error` with `e.name` only), or reword the comment. Either belongs in the switch-on review.
- **status:** fixed. Each addition is worked out inside its own guard: a fault leaves it out and logs its kind (test, two mutants, red).

## Finding 2 — P3 — prompt_contradiction
- **file:line:** supabase/functions/weekly-report/index.ts:447 (and :435, :452)
- **claim:** With the comparison on, the format rule for Volume still says "(the user data holds no earlier week to compare with)", a blanket statement the data now contradicts (sessions and protein do hold an earlier week). It is attached to Volume, so a careful reader takes it as about volume, but the model gets two statements about "an earlier week" in one prompt. Two smaller points in the new sentence at :435: "Give that number beside the report's own" has no antecedent (the sentence before it defines the window, not a number); and the Risk-factors rule at :452 lists "planned sessions missed" as a pattern, while the new sentence exempts only "the difference", so a missed session inside the earlier window can still be read as a risk pattern. None of this shows with the constant false.
- **verification:** `grep -n "no earlier week\|Risk factors\|7 days before" supabase/functions/weekly-report/index.ts`; the plan's own D2 says "Everything else in both prompts stays" and leaves the read with the real model to the switch-on review.
- **suggested-fix:** at switch-on, say "(the user data holds no earlier week of sets to compare with)", name the number ("Give the number of the 7 days before beside the report's own"), and decide in words whether the earlier window's missed sessions may count as a risk factor.
- **status:** fixed. The sentence names the number in the brackets, says that volume and top lift have none for the 7 days before, and that a session missed in those days is no risk factor.

## Finding 3 — P3 — clock_zone_dependence
- **file:line:** supabase/functions/weekly-report/week_before_test.ts:12 (`NOW = 2026-12-24T04:00:00Z`) against week_before.ts:47 and :63
- **claim:** The tests use a fixed NOW whose IST date is 2026-12-24, which is also the real date on the day of this review. A mutant that ignores the `now` argument (`istDatesEnding(14, now)` to `istDatesEnding(14)`) in `proteinBeforeText` or in `sessionsBeforeText` stays green today (mutants 8 and 11 below) and would go red from 25 December. A mutation run on the commit's own date therefore cannot prove those two lines. The tests are otherwise deterministic: no `Date.now()`, no `new Date()` without an argument, no TZ read; they pass for the 00:10 and 23:50 IST cases I added.
- **verification:** `grep -n "new Date()\|Date.now" supabase/functions/weekly-report/week_before_test.ts` finds nothing; mutants 8 and 11 below.
- **suggested-fix:** put NOW in a month that is never the real date of a run (for example 2026-03-10T04:00:00Z) so a `now`-ignoring mutant is red on any day. The seeded test's `"2026-11-30T05:00:00Z"` early-completion stamp would have to move with it.
- **status:** fixed. A test with a clock on 2026-03-04; both mutants that ignore the clock are red.

## Finding 4 — P3 — doc_drift
- **file:line:** docs/sot_registry.yaml:21504 and :21798
- **claim:** The same diff moves the registry's `line_range` entries of weekly-report/index.ts (all six checked, each now starts and ends on the same statement as before), but two prose notes of the same file keep old numbers: "Called from weekly-report/index.ts 335" (the `weeklyNutritionReadsOf` call is at :340) and "Called from weekly-report/index.ts 406-416 (the scan inside the plateauTone thunk at 409-415...)" (now 413-423 and 416-422). No gate reads them.
- **verification:** `grep -n "weeklyNutritionReadsOf\|plateauTone: async" supabase/functions/weekly-report/index.ts`.
- **suggested-fix:** shift the two notes by +5 and +7.
- **status:** fixed. The two notes name the function and carry no line number any more.

## Founder triage notes
Triage by the author under the founder's delegation: 4 fixed.

## Tuning entry
- **2026-12-24** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none. A test whose fixed clock sits on the real date of the run cannot kill a `now`-ignoring mutant that day: a mutation run on the commit's own day needs a NOW that is not that day.

## Seat notes

Result lines (one per item):
- C1 PASS. Six cases of my own, by hand, then run in `seat_3/functions/weekly-report/c1_test.ts` at 09:30, 00:10 IST and 23:50 IST (today = 2026-12-24 in all three): a session missed on the last earlier day with today open and with today done (1 of 2 both ways, as counted by hand); a break (planned, none done: nothing said); the user's first week (anchor one day into the 14 dates: nothing; on the first date: said); a hold week (earlier window with only one done and the rest dropped, rest or moved: "1 of 1"; none done: nothing; this window all rest: nothing); a row completed before its own date (counts as planned, not done: "1 of 2"); protein with a partial day (499 kcal of a 2000 target left out: 100g over 3 days; 500 kcal is complete: 83g over 4 days, 82.5 rounded up, as `Math.round` in both the block and the new text), a window with only 2 complete days (nothing), and the boundary date between the windows (dates[6] belongs before, dates[7] now). All equal my hand counts. Against `adherence.ts:140-168` (a sum over days, so both minus this window is the earlier window) and `on_target.ts:420-443` (days judged per date by the target in force that day; today never complete).
- C2 PASS. Off: `isWeekBeforeOn` short-circuits (`on && ...`) so no env read; `weekReads(now,false)` gives `{from: weekDates[0], days: 7}`; `readAdherenceInputs` and the nutrition `.gte` get the same values; `weeklyNutritionBlock(..., "")` equals the default; `weekBeforeRule` and `sessionsBefore` are `""`, so the template text is byte for byte the old text (`do not invent.${""}\n` and `...${weekAdherenceText(adherence)}${""}\n`); no await was added or moved (the only new statements are synchronous). The off prompt is proven only by source pins plus the block compared as a value; no test runs the handler, so CLAUDE.md 4.12.4's "behavioral test of byte-identical output" is met for the block and by reading for the prompt (not a finding by itself: the plan says so). Throw cost on and off: Finding 1.
- C3 PASS. With true: `loadCompletionInputs` gets `ceil(14/7)=2` weeks (span 15 days, one slice, one page of 1000); `daysToAsk` asks at most 15 dates in one `.in()` request (limit 100 per request); the nutrition table is unique per (user, date, meal_type) so at most 56 rows for 14 days against `max_rows = 1000` (config.toml:18; the read is ordered ascending, so a cut would take the newest days, but 56 is far from 1000); same number of requests, same 10000 ms deadline, no new await. The report's own numbers do not move: `workoutAdherence` walks only its own dates, `anchorKeyOf` reads only the profile and the earliest-log query (independent of the window), `mealEntriesOfCloudRows` keys winners by date. The seat's own test "the same with 14 days read as with 7" agrees.
- C4 findings in Finding 2 (P3). The window itself is stated well enough: "the 7 days BEFORE the 7 days this report covers", "last week is the report's own 7 days" agrees with the format's "LAST WEEK VERDICT"; the data headers say "THIS WEEK'S ..." for the same window, so the model sees three names, but the sentence names the one it must use. Today: the sessions line stays "completed of planned" with today left out unless done, and each half shows what it is out of.
- C5 Findings in Finding 3 (P3). Tests are not vacuous (11 of 13 mutants red, the two survivors are the clock ones) and not zone-dependent; the 400-fortnight test is a true second count (one day at a time, with `to` one day later), with a null anchor only (the anchor cases are single tests).
- C6 Finding 4 (P3) only. Checked against the code and found true: the six sot_registry line ranges; "month arrow asks for 3 days and a difference of 5 g" (`nutrition_history_views.dart:354-355, 486-488`); "This Week / Last Week" on the Reports screen (`reports_screen.dart:474, 538-540`); `server_text_snapshot_paths_test.dart:80` reads weekly-report/index.ts; refresh-on-open once per IST day for PRO (`reports_screen.dart:93`); the ai.md, naming, SECRET_INVENTORY and functions CLAUDE.md rows; the design's AS6b row; `docs/plan-reviews/as6-coach-reads-log.md` exists.

Mutants (own copy, `seat_3/functions/weekly-report/`, run: `deno test --no-check --allow-all --node-modules-dir=none week_before_test.ts`; the file restored after each):
1. week_before.ts:48 `anchorKey > dates[0]` to `>=`: RED (1: first-day test).
2. week_before.ts:52 `completed < 1` to `completed < 0`: RED (2: break test, seeded test).
3. week_before.ts:49 end date `dates[13]` to `dates[6]`: RED (7).
4. week_before.ts:27 `PROTEIN_MIN_DAYS = 3` to `2`: RED (1).
5. week_before.ts:69 this window's 3-day check replaced by `false`: RED (1).
6. week_before.ts:71 `Math.round` to `Math.floor`: RED (3).
7. week_before.ts:20 kill switch compared with `"1"` instead of `"true"`: RED (1).
8. week_before.ts:63 `istDatesEnding(14, now)` to `istDatesEnding(14)` in `proteinBeforeText`: SURVIVED (12 pass; real date = test date).
Extra, beyond the 8 (kept in the list so the counts are honest; the brief allows 8, so these are marked as over the limit): 9. nutritionWindow `todayKey` `dates[13]` to `dates[6]`: RED (3). 10. index.ts:388 anchor passed as `null`: RED (1, source pin). 11. week_before.ts:47 `istDatesEnding(14, now)` to `(14)` in `sessionsBeforeText`: SURVIVED (same cause as 8).

Not done:
- No `deno check` (not allowed in this seat); the types of the new call sites were read by eye only (`WeeklyNutritionReads` fits `proteinBeforeText`'s parameter; `adherenceInputs` fits `sessionsBeforeText`'s). CI is green on a66e27d2d per the brief.
- No Dart test run (not allowed); I did not read `server_text_snapshot_paths_test.dart` beyond the line that names the file, so I did not check how its lexer treats the new `weekBeforeRule` template literal; the green checks on the PR are all I have.
- No real model run; the sentence for the model was judged by reading against the rest of the prompt only.
- The plan's "What exists" claim that a free user's report is "one for life, by a tap" was not re-read in the app.
- Mutants 9-11 exceed the limit of 8 set in the brief.
