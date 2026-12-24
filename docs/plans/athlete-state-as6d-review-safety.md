# AS6d-1: the Progress Review's own safety check, and who writes its words

Date: 2026-12-24 (v3, after its two reviews). OI-300. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` sections 5 (AS6d), 6 (Safety) and 9 (L3.3, L3.4). Built on AS6c (`docs/plans/athlete-state-as6c-progress-review-server.md`, live, switched off). Execution: inline, one worktree. Tier platform (`_shared/`, an Edge Function). No migration. Everything stays behind `PROGRESS_REVIEW_BUILT = false`.

**One sentence.** The server works out for itself, by the app's own rules, whether goal, weight and food talk is safe for this user, and a review is full only when both the phone and the server say so.

**AS6d has two landings**, and the step is done when both are: this one, and AS6d-2, the sync half of OI-306 (the day of a goal change survives a new phone and reaches the server). They are two because the second needs a migration (its own go) and two sync files, and nothing of this one waits for it. The flip of the review waits for both (section 5).

## 1. Today
`progress-review/index.ts:40` has `serverSafety = () => "unknown"`: every review is reduced and none is stored. The phone will send its flags (AS6e), but a flag that a faulty or old app version forgets must not reach a girl of 16 or somebody underweight as praise for losing weight. So the server looks at its own copy of the profile and the weigh-ins.

Live, read only, 2026-12-24 (51 profiles, all testers): 1 without a date of birth, 0 under 18, 1 without a height, 1 without any weight, 1 underweight now, 0 with an underweight target, 1 with enough weigh-ins in 28 days for a trend.

## 2. D1. The rule (one rule, two languages, one fixture)
`reviewSafetyFlags(profile, weighIns, today)` gives the flags of the contract that can be worked out from data the server has. Each flag has its own exact test; none is derived from another function's null.

| Flag | When | Whose rule |
|---|---|---|
| `age_unknown` | `ageYearsOn(date of birth, today)` is null | the app's (`lib/core/utils/age_years.dart`) |
| `minor` | that age is under 18 | the app's |
| `safety_unknown` | no height that is a number from 100 to 250 cm, or no weight at all | the app's limits; the height part is split out of `_thinUnderKg` as `heightCmOf`, because `_thinUnderKg` is null for a minor too |
| `underweight_now` | the weight is under the line: `18.5 * (cm / 100) * (cm / 100)`, in this order of multiplying (`18.5 * (h * h)` differs in the last digit for 63 of 151 heights), strictly under. The weight is `forecastWeightKg`'s: the last weigh-in that is not in the future and at most 27 days old, else the profile's | the app's (`thinUnderKgAt` in `calorie_safety.dart`, `forecastWeightKg` in `goal_forecast.dart`, over the weigh-ins of the 28 days) |
| `underweight_target` | a target above 0 and under that line, unless the goal is one to gain | the line is the app's. **Wider on purpose** than the calorie card, which asks only for a goal to lose: a goal to hold, no goal and an unknown one count as well. "Your weight is 2 kg away from where you want to hold it" must not be said about an underweight target. With a goal to gain it is no flag, whatever the weight: an underweight person who wants to gain is caught by `underweight_now`, and an old target far below the weight (the app refuses that pair since OI-191) can only read as reached |
| `rapid_loss` | either the trend of the last 28 days is `fastDown`, or the newest weigh-in, at most 7 days old, is more than 3% under the **median** of the weigh-ins 5 to 14 days before it | the first half is the app's (`weightTrend`, `weightMovementOf`: more than 1.5% of body weight a week). **The second half is new**, for people who weigh themselves too seldom for a trend. That is 50 of the 51 live profiles |

`very_low_intake` stays with the phone (design): the server has no reading of a complete food day.

**The two numbers, 1.5% a week and 3% in two weeks, are the founder's to confirm before the flip** (OQ-L3b), with the other limits of the review. Public health advice (CDC) is 1 to 2 pounds a week, half a kilo to about one; 1.5% is 1.2 kg for somebody of 80 kg. The design's text "faster than the chosen pace by a set margin" is replaced by this: a pace chosen too fast would otherwise make a fast loss look planned. A first week of a diet can lose 3% in water alone; then a review asked for in those days (up to two weeks) leaves the weight talk out. That review is not stored, so it uses nothing up.

**Why the median and not the heaviest** (the second review's question). Simulated for 80 kg with scales that scatter 0.5 to 0.8 kg, one check on one day:

| The user really | flagged |
|---|---|
| holds the weight | 0 to 2% |
| loses 0.5% a week | 0 to 4% |
| loses 1% a week | 1 to 13% |
| loses 1.5% a week | 7 to 23% |
| loses 6 kg in two weeks | 84 to 100% |
| holds it, and typed 15 kg too much once | nearly daily 0%, every second day 1 to 2%, 3 days in 10 8 to 9%, once a week 15 to 16%, 3 times a month 13 to 14% (corrected in the code review: v3 had the first number for everybody) |

With the heaviest, one mistyped day flags everybody it happens to. The median takes that away for those who weigh often; for the others the days before are one or two weigh-ins, and it helps less. Two or three weigh-ins as a condition would switch the rule off for the very people it is for, and a wrong flag costs a review without weight talk for up to two weeks, nothing else. What the rule does not do: it finds a loss of just over 1.5% a week seldom, and of three weigh-ins a month only about 40% fall into its window. It is a net for the plain cases; the trend is the rule for everybody who weighs often enough. A newest weight typed 10 kg too low is flagged until the next weigh-in: it cannot be told from a real one.

- **Dart:** `lib/features/profile/services/review_safety.dart`, pure, with the new half in it. Its first reader is AS6e, the screen; it lands here because the server's port is held to it, and a rule whose Dart half came later would be two rules for a while. `medianOf` (`weight_trend.dart`), `heightCmOf`, `thinUnderKgAt` and `kAdultYears` (`calorie_safety.dart`) become public for it; nothing they answer changes.
- **Server:** `_shared/age_years.ts`, `_shared/weight_trend.ts` (the rate and the movement; with the clamp of the present weight to the range of the later half, which the cut needs; without the error and the high grade, which nobody asks for here), `_shared/review_safety.ts`. Used again, not written again: `weighIns` (`_shared/weight_change.ts`), `roundHalfAwayFromZero` (`_shared/target_reached.ts`: `Math.round` differs from Dart for negative halves). Every `sort` has a comparator: without one JavaScript sorts 100 before 95.
- **Fixture:** `_shared/testdata/review_safety_fixture.json`, read by a Deno test and a Dart test, written by `capture_review_safety_fixture.ts` beside it, as the other fixtures there. The expected answers are written out by hand in that script, which imports nothing from the rule; the Deno test checks that the committed file is what the script writes. It holds the table of goals too (five tokens, two old names, none, an unknown one), so that the server has no second list that could go its own way.
- **Rule 25:** in `docs/architecture/coach-one-rule.md` the row `fn:progress-review` is `none:` today ("every number is one the app sent"); that stops being true and is replaced by one row with the rule, the port and the fixture. Its status is `test:` (the parity test) until AS6e reads the app's side, because `pinned` asks for a use in the app; then `pinned`.

**At the edges, the same in both languages.** At exactly 3% the last binary digit decides (80 to 77.6 counts, 70 to 67.9 does not). Two texts are read by the phone alone, and neither can stand in a `date` column: a date of birth with the character U+0085 round it, and a day with a sign in it. A `today` that is no day gives `age_unknown` and `safety_unknown` on both sides.

## 3. D2. The server check
Two reads at the same time, both with the user's id as the only guard (service role): `user_profile` (date of birth, height, weight, target, goal) and `weight_logs` from 27 days before today to today (one a day by its unique index, so no paging).
- No flag: `clear`. Any flag: `flagged`. No profile row: `unknown`, which reduces.
- **A read that fails or a throw: 503 `try_later`**, as for the subscription today, not a thin review that looks like a flagged one.
- The log gets the state (`clear`, `flagged`, `unknown`), never which flag, and of a failed read its code only.
- The order of AS6c stays: the check runs before the subscription and before a stored review is shown, and only when the phone sent no flag.

**The user must be able to find out.** A reduced review says today only `reduced: true`, and with nothing left `insufficient_data`. Then somebody who once mistyped a weight or never gave a height gets thin reviews for ever and does not know why. So `insufficient_data` carries `reduced: true` as well when it is about safety (and not when a finding was left out for another reason), and AS6e shows one fixed line on every reduced review, which names no flag: *"This review leaves out goal, weight and food."* The phone works out its own flags, so it knows whether the date of birth, the height or the weight is missing; **only then** it adds *"Your date of birth, height or weight is missing in your profile. Add it and ask again."* v2 showed the second sentence to everybody; the second review pointed out that it tells a girl of 16, or somebody underweight, which number to change to get the weight talk. The server sends no reason: a user can read their own request.

## 4. D3. Who writes the words: our sentences, no AI (recommendation; the founder decides)
The October design let the model write headline, wins and watch-outs around numbers it may not touch, behind word checks. AS6c's reviewer tried those checks with 42 harmful sentences and 28 passed. They were made to keep numbers out, not harm; and that is the point: no list of words can judge health advice. The safe ways are to let the model choose among sentences we wrote, or to do without it.

| | A. Our sentences (recommended) | B. The model picks among our sentences | C. The model writes |
|---|---|---|---|
| Can the model say something harmful? | no model | no | yes, sometimes |
| Can it name a wrong number? | no | no | checked, but it can hint |
| What the user notices | the same words for the same facts | a different choice and order | freer text |
| What it needs | the comparison with the last review; two or three wordings for each fact, so that the second month does not read like the first; a button to the coach | all of A but the choice of wordings, and a limit per user, a time limit, a fallback | all of B and checks that cannot be complete |

The strongest point against A: a PRO user pays every month and would read a form. The answer is the comparison ("three weeks of training more than in your last review"), which is a rule, and the button that opens the chat with the review in it: there the AI answers, with its own guards. A chat message counts towards the daily limit (7 free, 20 PRO), and the screen says so.
A changes nothing in this landing; the wordings, the comparison and the button are AS6e's. If the founder wants B or C, it becomes its own landing on top.

What no data can show stays with the standing line about the doctor, which every review has: a wrong date of birth, a pregnancy, a history of an eating disorder.

## 5. What is not in this step
- **AS6d-2 (OI-306).** Today neither the phone nor the server restarts the trend at a goal change (the phone's stamp is built and off, `enable_goal_change_stamp`), so both see the same. Once the stamp is on, the phone's trend starts at the change and the server's does not: somebody who changed from gaining to losing 15 days ago and loses fast since then would be flagged by the phone and missed by the server. So the fixture and both functions take the day as an argument from the start (none in this landing), AS6d-2 brings the column, and the flip row of the review in `docs/ship_dark_pending_review.yaml` names it as a condition.
- The screen, the free unlock, the comparison with the last review, the button to the coach: AS6e. The flip: after AS6e, with its own two reviews and its own go.

**What AS6e has to bring, from the reviews of this step** (also in OI-300):
1. The list of earlier reviews asks the safety rule too: the owner can read `progress_reviews` directly (RLS), so a stored full review would be shown to somebody who is flagged today.
2. A 503 is shown with a button, not tried again by itself: the database has slow spells, and the retries of all phones would meet one.
3. A setting that turns weight talk off, for somebody with an eating disorder in the past; no data can show that.
4. Two or three wordings for each fact, and the comparison with the last review, or the second month reads like the first.
5. The button that opens the coach with the review in it, with the note about the daily limit.

## 6. Tests (each mutated once)
**Fixture rows.** Age: birthdays on, one day before and after the IST day; 29 February; no, blank, impossible, future and first-century dates; 17 and 18, each with and without a height. Height: 99, 100, 250, 251, none, a text. Weight: exactly at the line and just under it for several heights, one with half a centimetre; the last weigh-in against the profile's weight, both ways; a weigh-in 27 and 28 days old, and one dated tomorrow; a weight that is a text, none, 0, negative. Target: at the line, under it for each goal of the table, none, 0. Trend: 1.5% exactly (the same number to the last bit) and just over; a rate on a negative half; a fast gain; 3 and 4 weigh-ins a half; a last weigh-in 7 and 8 days old; two entries on one day; weights of two and three digits in one half, days under and over 10 in one half. The drop: 3% exactly and just over; 4, 5, 14 and 15 days before the newest weigh-in, not before today; the last weigh-in 7 and 8 days old; one heavy, one light and one mistyped day before; two days before; a newest weight typed too low; one weigh-in.
**Server.** Each flag alone reduces and stores nothing; no flag stores; no profile row reduces; a failed read of either table is 503 and says nothing of a review; both reads name the user; the columns read; the log holds no flag name; a stored full review is not shown once a flag is there; `insufficient_data` carries `reduced`.
**The shapes a real database gives.** `weight_kg` and `date` of `weight_logs` are read live by other functions through the same `weighIns`, as a number and a day. The five profile columns are read by the coach's snapshot. A weight that came as a text would make everybody `safety_unknown` without anybody noticing, so one real call of a signed-in test user before the flip looks at `server_safety` in the log (a condition in the ship-dark row). (v2 wanted this in `test/sql/progress_reviews_local.sh`; the second review showed that it has no PostgREST.)
**Pins that move:** `test/contracts/progress_reviews_migration_test.dart:41` (the exact line with `unknown`) and `index_test.ts:101, 188-192` (the default and the shape of `deps.safety`).
**Mutants to run**, at least: `<=` for `<` at the line; `18.5 * (h * h)`; no `lte` today; no filter by user; a `sort` without a comparator; `Math.round`; no clamp; the 27-day edge; each half of `rapid_loss` alone; the failed read back to `unknown`.

## 7. Review log
Round 1 (one seat, v1): `needs-changes`, 0 P0, 3 P1, 13 P2, 9 P3. Taken: the three P1 (a flag derived from another function's null; the order of multiplying; the sort without a comparator); the fast loss of people who weigh seldom; 503 for a failed read; a line that tells the user what to check; the fair description of the 28 of 42; what A costs; the goal-change day as an argument and as a condition of the flip; both pins; the real shapes; the edges of the newest weight. Not taken: the Dart half only with AS6e (reason in section 2); a setting that turns weight talk off, for somebody with an eating disorder in the past: it is a good thought and belongs to the screen, so it stands in AS6e's list.

Round 2 (a fresh seat, v2): `needs-changes`, 0 P0, 2 P1, 7 P2. Taken: both P1 (the line that told a flagged user which number to change; a test of the shapes that the local script cannot run); the median for the heaviest, with the simulation; `insufficient_data` without `reduced` when safety is not the reason; the capture script; one row in the rule table; the list of earlier reviews, the 503 and the setting for AS6e; the honest words about what the drop does not find. Not taken: nothing. A correction to v2: it cited `calorie_safety.dart:467`, a file with 60 lines; the line came from round 1's report and was not looked up.

**After the reviews**, in the code: 61 deliberate mistakes in the rule, the port and the function; 58 reddened a test at once, the other three after the server tests said the exact days that are read and that a review with nothing left is not called reduced.
