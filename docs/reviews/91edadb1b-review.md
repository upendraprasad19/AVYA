---
reviewed_at: 2026-12-24T13:53:08+05:30
staged_against: 91edadb1b
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror, moved_reads, doc_claims]
findings_count: 9
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), 2026-12-24T13:56:41+05:30; GitHub's checks were green for the head 6b45d5eee; six findings are fixed, three are accepted with a reason below
---

# Code Review: 91edadb1b (AS6d-1, the Progress Review's own safety check)

Counts: P0 0, P1 0, P2 2, P3 7. No differences between the two rules over 145,000 random profiles that look like the app's own data (see C1); every difference found needs an input the app or the database does not produce today.

## Finding 1 - P2 - doc_claims
- **file:line:** docs/plans/athlete-state-as6d-review-safety.md:39
- **claim:** The simulation row "holds it, and typed 15 kg too much once: 0 to 1%" is false for the people the drop rule exists for. I ran the full TS rule on 4,000 users each at 80 kg, scatter 0.5 and 0.8 kg, a weigh-in on 30% of days: 8.3% and 9.1% flagged; at 70% of days 0.0% and 0.6%, at every day 0.0% and 0.3%. With few weigh-ins the "median of 5 to 14 days before" is one or two values, so one typed value is the median (or half of it).
- **verification:** `~/.deno/bin/deno run --no-check seat_cr/cmp/sim.ts` (rows "holds, typo +15 once"). The other five rows reproduce (holds 0 to 0.5%, 1% a week 0.7 to 11.8%, 6 kg in two weeks 85 to 100%; 1.5% a week gives 26 to 60%, higher than the plan's 7 to 23%, the safe way).
- **suggested-fix:** Correct the row (about 9% for somebody who weighs on 3 days in 10) and say that the median needs three or more days before to be robust; or require at least 3 weigh-ins in the 5 to 14 day window for the drop. Over-flagging is the safe side, but the plan's number was the reason the median was chosen.
- **status:** fixed in the plan. Measured again with 20,000 users per cell: 0% nearly daily, 1 to 2% every second day, 8 to 9% on 3 days in 10, 15 to 16% once a week, 13 to 14% three times a month. The rule stays: a minimum of two or three weigh-ins would switch it off for the people it is for, and a wrong flag costs a review without weight talk for up to two weeks.

## Finding 2 - P2 - guard_without_its_mirror (who should be flagged and is not)
- **file:line:** supabase/functions/_shared/review_safety.ts:50 (Dart twin review_safety.dart:67-72), fixture case "an underweight target, goal build_muscle" (capture_review_safety_fixture.ts:88)
- **claim:** `underweight_target` is switched off for any gain goal, whatever the current weight. A user at 80 kg and 170 cm whose goal is Build with a target of 50 kg (a cut target left over after a goal change; the fixture row pins `[]` for exactly this) gets no flag, so goal talk can speak of a target 30 kg below the weight and below the underweight line. A gain goal only makes a target under the line harmless when the target is above the current weight.
- **verification:** fixture row 63 of `review_safety_fixture.json`: weight 80, target 50, `build_muscle`, expected `[]`. The plan (section 2) says "wider on purpose" for the other goals but does not say this case is left out.
- **suggested-fix:** Flag when the target is under the line and (the goal is not a gain goal OR the target is below the current weight); add a fixture row; or write the gap into the plan and the OI as accepted.
- **status:** accepted, now said in the plan: an underweight person who wants to gain is caught by `underweight_now`; an old target far below the weight, which Edit Profile refuses since OI-191, can only read as reached, never as something to lose.

## Finding 3 - P3 - writer_reader_drift
- **file:line:** lib/core/utils/weight_change.dart:22-29 against supabase/functions/_shared/weight_change.ts:34; Dart review_safety.dart:78-90
- **claim:** The Dart `weighIns` keeps a weight of 0 or less (it drops only non-finite), the TS one drops it (`kg <= 0`), and the Dart comment says "as the TS port does". `_dropped` in Dart does not look at the sign: weigh-ins [100 on day -12, 0 on day -2] give `rapid_loss` in Dart and `[]` on the server; a same-day pair (80, then -5) lets the bad value win in Dart. The parity test hides it by filtering `> 0` before calling `weighIns` (review_safety_parity_test.dart:`rows`). Not reachable from the app today (`weightEntriesOf` drops weights <= 0, weight_entries.dart:36) and nothing in lib/ calls the rule yet.
- **verification:** `seat_cr/cmp/b.ts`: `dart(0 kept) [ "rapid_loss" ] ts []`.
- **suggested-fix:** Make `reviewSafetyFlags` ignore a weight <= 0 in `_dropped`, or tighten `weighIns`; fix the comment.
- **status:** accepted: a stated difference (header of `_shared/weight_change.ts`): the app's own list `weightEntriesOf` drops such a weight before `weighIns` sees it.

## Finding 4 - P3 - guard_without_its_mirror
- **file:line:** supabase/functions/_shared/age_years.ts:16-21, review_safety.ts:36-40
- **claim:** With a `today` that is no day key the Dart rule answers `['age_unknown','safety_unknown']` (review_safety.dart:38-39, tested in the Dart parity test); the TS rule answers NaN for the age and raises no age flag: for `today = "today"` and a child born 2015, flags are `["underweight_now"]` and no `minor`. The Deno test has no such case. The handler always passes `istDateStr`, so today it cannot happen; the shared rule is still fail-open in the one place where the Dart one is fail-closed, and `ageYearsOn` is typed `number | null` but returns NaN.
- **verification:** `seat_cr/cmp/badtoday.ts`: `"today" [ "underweight_now" ] NaN`.
- **suggested-fix:** `if (!isRealCalendarDate(today)) return ["age_unknown","safety_unknown"]` and a fixture row for it.
- **status:** fixed: a `today` that is no day gives `age_unknown` and `safety_unknown`, as the phone; new Deno test.

## Finding 5 - P3 - guard_without_its_mirror (test gaps; a row name that is false)
- **file:line:** capture_review_safety_fixture.ts:155; weight_trend.ts:83, 113; age_years.ts:18
- **claim:** The row "a goal change 12 days ago: too short" does not test the 14-day minimum: it has no weigh-ins before the change, so `early.length < 2` already gives null. With `MIN_WINDOW_DAYS = 0` all 133 tests stay green; with 13 too (mutants 1). Two more mutants survive: no `isRealCalendarDate(since)` (an invalid `since` becomes NaN; mutant 2), and a date of birth with a space instead of T (mutant 8, Dart accepts it). All three are unreachable from the handler (`since` is null, the column is a `date`), but the Dart side carries the same untested lines and AS6d-2 will make the first one reachable.
- **verification:** mutants below.
- **suggested-fix:** A row with weigh-ins on both sides of a change 12 and 13 days ago (13 days gives length 14 and a trend); a row with `since: "bad"`; rename the existing row to what it shows.
- **status:** fixed: a row whose early weigh-ins are there (13 days: a rate; 12 days: none), one with a day of change that is none, one with a space behind the date of birth. The three mutants are red now, and so is taking out the fix of finding 4.

## Finding 6 - P3 - doc_claims
- **file:line:** supabase/functions/_shared/review_safety.ts:18-21, 69; docs/naming_conventions.md (the line added), plan section 2
- **claim:** "more than 3% under the median" is decided by floating point at the edge: a drop of exactly 3% flags 80 to 77.6 and 90 to 87.3 but not 70 to 67.9, 110 to 106.7 or 60 to 58.2 (both languages alike, since both do `was - last > was * 0.03`). The fixture's "exactly 3%" row (100 to 97) is one of the few pairs where the arithmetic is exact. Harmless in size, but the stated boundary is not the real one.
- **verification:** `seat_cr/cmp/edge.ts`.
- **suggested-fix:** Compare in tenths of a kg (round both sides) or say "about 3%".
- **status:** fixed: said in the plan.

## Finding 7 - P3 - writer_reader_drift
- **file:line:** lib/core/utils/age_years.dart:39 (`dob.trim()`), lib/core/utils/day_key.dart:11-19
- **claim:** Two inputs the Dart rule accepts and the server refuses (read from the Dart sources; I could not run Dart, so these are by reading): Dart `trim()` removes U+0085, JavaScript `trim()` does not, so a date of birth "U+0085 1990-01-01" is an adult in the app and `age_unknown` on the server; and Dart's `parseDayKey` takes `int.tryParse("+9")`, so a weigh-in dated "2026-12-+9" is a real day in the app and not on the server. My random comparison (1,209 + 4 differences in 30,000 odd profiles) found exactly these two classes and no other. The database cannot hold either (`date` column), so this only matters for the claim "one rule".
- **verification:** `seat_cr/cmp/cmp2.ts` with the `odd` argument.
- **suggested-fix:** None needed for safety (the server is the stricter side); write it into the plan's list of known differences, or add the two rows to the fixture and align the TS port.
- **status:** accepted, now said in the plan: neither text can stand in a `date` column.

## Finding 8 - P3 - doc_claims
- **file:line:** docs/architecture/athlete-state.md:12 (test cell), docs/ship_dark_pending_review.yaml:89-91
- **claim:** The weight-trend row now says THREE readers but its test cell still says "its two readers". And the deploy of `progress-review` now imports `_shared/tools/iso_date.ts` through `weight_change.ts` and `review_safety.ts`; root CLAUDE.md section 0 sends a function with a nested `_shared/tools/...` import through the host-shell deploy (`emit_payload.js` + `deploy_via_api.js`), and the ship-dark row ("the deploy of it") does not say so.
- **verification:** `grep -n "tools/" supabase/functions/_shared/weight_change.ts`; before this commit `progress-review/index.ts` imported nothing nested.
- **suggested-fix:** "its three readers"; add the deploy route to the row.
- **status:** fixed, both.

## Finding 9 - P3 - blast_radius_mismatch
- **file:line:** docs/sot_registry.yaml (concept `server_progress_reviews`, `also_reads`)
- **claim:** The new server reads of `user_profile` (five columns) and `weight_logs` (two) are written as free text in `also_reads` only; they are not entries under `readers:` of the concepts that own those tables, so a later change of a column's meaning does not find this reader by the registry. I did not run the registry gates (no dart), so whether one demands more is open.
- **verification:** reading the registry entry; CI is green for the head, so no gate demands it today.
- **suggested-fix:** Add `serverSafety` as a reader of the profile and weigh-in concepts.
- **status:** accepted: `also_reads` is the registry's field for reads beside the concept's own table (other concepts of this file use it the same way); the gates passed.

## Founder triage notes
See `verdict_note` and each finding's status.

## Tuning entry
- **2026-12-24** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none. A rule ported into two languages is best checked by a random comparison over generated inputs and by mutants on rows whose NAME claims a boundary (12 days ago: too short did not test the length).

## Seat notes

**Result lines**
- C1: 0 differences in 145,000 random profiles (valid-looking data: 5 seeds, 20,000 to 25,000 each; dates of birth near the 18th birthday, 29 February, today across leap days; weigh-ins out of order, doubled, of tomorrow, 28 days old, text, NaN, 0, negative, a goal change today, in the past, in the future, invalid). With deliberately odd inputs (30,000): differences only in U+0085 in the date of birth (1,213) and the day "2026-12-+9" (4), see finding 7; weights <= 0 passed to the Dart `weighIns` and a bad `today` differ too (findings 3 and 4). The Dart rule was ported by reading into `seat_cr/cmp/cmp.ts` (parseDayKey, ageYearsOn, weighIns, weightTrend, forecastWeightKg, `_dropped`), not run.
- C2: nobody who should be flagged is missed apart from finding 2 (gain goal) and the known limits of the plan (loss just over 1.5% a week for seldom weighers; goal change not known to the server, OI-306). Flagged for good without a repair: a minor until 18 (right), a height outside 100 to 250 cm (the editor does not take it, rare), a real BMI under 18.5; everything else is repaired by editing the profile or the weigh-in, or by waiting (drop 7 days, trend 28). Drop edges: 4 days no, 5 yes, 14 yes, 15 no, newest 7 days yes, 8 no, 3% exactly depends on floating point (finding 6). Simulation: two rows repeated, one does not reproduce (finding 1).
- C3: Order is right (disabled before any read; safety before the tier and the stored review). Every ending: error object -> 503 `try_later` with `safety read <code>`; a throw -> 503 `safety read failed`; no row -> `unknown` -> reduced, not stored; an odd return value from a replaced `deps.safety` -> not `clear` -> reduced. The log holds `server_safety` (one of three words) and no flag name or id (mutant 5 made the test fail). Columns exist in `backups/live_schema_columns.json` (`user_profile` 5, `weight_logs` date and weight_kg); both reads filter on `user_id` (mutant 4 failed); `user_profile` has UNIQUE (user_id), `weight_logs` has the unique index (migration 082), the window is the 28 days from today minus 27 to today, `limit(100)`. A stored review cannot reach a flagged user through this function. Found nothing in the handler.
- C4: `calorie_safety.dart` split is semantically identical (`heightCmOf` NaN and range, `thinUnderKgAt` same multiplication order, `kAdultYears` renamed); `_median` -> `medianOf` has no other definition in lib/test. `review_safety.dart` is imported by nothing in lib/ (only the parity test); athlete-state.md ("none in the app yet"), coach-one-rule.md and plan section 2 say so honestly.
- C5: 25+ rows checked by hand, among them all 18 `drop:` rows and the trend rows 2, 3, 6, 7, 11, 13, 15, 17, 19, 21: expected answers are right. A wrong rule does not pass except in the three places of finding 5. One name is false: "a goal change 12 days ago: too short" (finding 5).
- C6: false or stale statements: findings 1, 6, 8; the rest of the diff's documents is true as far as I could check (the 63 of 151 heights claim is right: computed; `enable_goal_change_stamp` exists and is off; the registry/ledger lines contain no line cites that the diff moved).

**Mutants (seat copy of supabase/functions only; each restored)**
1. `weight_trend.ts` `MIN_WINDOW_DAYS = 14` -> `13`: all 133 pass (survived); `= 0` also passes.
2. `weight_trend.ts` `since !== null && isRealCalendarDate(since)` -> `since !== null`: pass (survived).
3. `review_safety.ts` `was * DROP_SHARE` -> `last[1] * DROP_SHARE`: failed.
4. `progress-review/index.ts` profile read without `.eq("user_id", userId)`: failed.
5. same file `"safety read failed"` -> `String(e)`: failed.
6. same file the failed read `throw` -> `return "unknown"`: failed.
7. `weight_trend.ts` `lastAge <= 7` -> `< 7`: failed.
8. `age_years.ts` date regex `[T ]` -> `[T]`: pass (survived).
9. `review_safety.ts` `18.5 * (cm / 100) * (cm / 100)` -> `18.5 * ((cm / 100) * (cm / 100))`: failed.
10. `review_safety.ts` `above0` without `Number.isFinite`: pass (equivalent: JSON cannot carry Infinity).

**Not done:** no Dart, so nothing of the Dart side was run (its `trim()` and `int.tryParse` behaviour is from the language documentation and the sources); the parity test and the registry tests were not run. No Supabase or network: the "live, 51 profiles" figures, the live column types (I used the migrations: `numeric` and `date`) and PostgREST's JSON of `numeric` as a number were not checked live. The plan's "61 deliberate mistakes, 58 reddened" was not repeated; I ran 10 of my own. The Deno `capture_review_safety_fixture.ts` equality test passes in my copy (it ran in the 133). I did not read `progress-review/compose.ts` or `contract.ts`, so what a `reduced` review drops is as the existing tests say. I did not check the plan-review record's claims beyond its text, and did not check docs/audit/open_issues.md OI-300 beyond the changed paragraph.
