# AS2d4: usual sleep and usual steps in the Captain's Log

Last part of AS2d (design §3, row "Bonus, never required: sleep, steps, readiness taps, measurements", "shown when present"; founder decision 15: missing data means "not enough data", never good or bad). Built on `as2d3-sleep` and `as2c-home-news`. Status: v3.1, converged: review rounds 1 and 2 and the confirming pass are folded in (answers at the end). Dark: everything is behind `enable_captains_log` (OFF). No migration, no deploy, no server change, nothing stored, nothing sent.

**Two entries, not four.** Readiness has its card on Reports, one tap away, with the same counts, and a chip that says GOOD READING under "7 green, 2 red" would read as praise. Measurements have the Progress comparison card. A second place for the same numbers needs its own rules and can only disagree. The design row says "never required"; no founder decision asks for them. Sleep and steps have no view over days anywhere in the app.

## D1. Present or not there

`CaptainsLogKind` gains, at the end, `usualSleep`, `usualSteps`. `captainsLogOf`'s builder may answer null, and the entry is then left out. The two answer null only when the user has NO counting row in the window: no watch, no card (the design's "shown when present"). With one or more they behave like the others: `needsMore` under the bar (decision 15), `known` at it; `noPattern` does not occur; a throw is `failed` and reported once, as for the others.

They take their day from `istTodayStr()`, not from the food history: when that cannot be read they still stand.

## D2. The facts

New pure file `lib/features/profile/services/health_habits.dart` (its own small median; values in, a result with days, middle and `FactConfidence` out). It joins the importers of `fact_confidence.dart` in `athlete_state_registry_test.dart` and gets that test's purity check.

`usualOf(byDay, {last, days, medium, high})`: the values of the `days` IST days that end on `last`, both ends counted. In this order: none, or the newest of them more than 28 days before today: null; the newest more than 7 days before today, or fewer than `medium`: `notEnoughData`; else medium or high.

| Kind | `last` | `days` | medium / high |
|---|---|---|---|
| sleep | today (the night that ended this morning) | 28 | 14 / 21 |
| steps | the day before the marker `steps_reread_on` | 14 (`StepsReread.kDays`) | 10 / 12 |

- **Recency** (7 days: still counts, 8: not). Steps end the day before the marker, so a marker of 7 days ago is already too old. A user who stopped reads "not enough data yet", and after four weeks nothing: the steps window stands still with its marker, so the 28 days are a rule of their own and not the edge of a window.
- **Steps up to the marker.** A pass on day M has checked exactly M-14 to M-1; a later day may hold a morning's count. When the marker is absent, not a day, or after today (a restored phone, no permission, a clock set back), `last` is yesterday and the result is `notEnoughData` at best: nothing states a middle of unchecked days.
- Today's steps are left out, they still run. Last night may still be short at 03:00; one night does not move a middle of 14.
- A row counts when its key ends in a real day (`parseDayKey`) and its value is a number: hours in (0, 24], steps above 0. Anything else is skipped, never thrown on.
- The bars are proposals (OQ-AS2), constants in one place, listed for the founder with the other bars: half of the days for medium, three quarters or more for high.

## D3. Where the values come from

`HealthReadService.sleepHoursByDay()` comes with `as2d3-sleep` (there the coach and Profile read a restored night by the same row rule). This landing adds `stepsByDay()` at the end of the class: one pass over `step_<day>`, rows of type `step_log`.

`captainsLogProvider` gets no new signal: it is made anew each time the log opens, and Home looks once a day. A night stored while the log is open shows the next time; stated limit.

## D4. Words

| Kind | Title | Known | Detail | Under the bar |
|---|---|---|---|---|
| sleep | USUAL SLEEP | About 6h 50m | The middle of 19 nights in the last 28 days. | Shows from 14 nights in four weeks, one of them in the last 7 days. |
| steps | USUAL STEPS | About 7,400 a day | The middle of 12 days with steps, out of 14. | Shows from 10 days with steps in two weeks, one of them in the last 7 days, once those days have been read again from your phone. |

Hours and minutes as the readiness sheet prints them, to the nearest ten minutes from ten, below ten as they are. Steps to the nearest hundred from 1,000, below it as they are. That sheet's `_sleepHoursLabel` stays private: it prints to the minute. The counts are never 1 in a known line. No target, no "good", no advice, no word about a watch. The chip is the shared rule; under a number of hours it speaks of the reading, as for weight.

Titles on Home, lower-cased: "usual sleep", "usual steps", beside "usual foods".

## D5. Home's card

An entry known at the first look is part of the silent baseline. A tester's map from before this landing lacks the two kinds: they are announced once; no user has that map. The daily look's stop ("every kind in the map") is never reached by a user without a watch: one look a day, as for anyone with an open entry. A kind that falls under its bar on the day it was announced stays on the card until midnight, as the others do.

## Tests (each red before the code)

- `test/profile/health_habits_test.dart`: each bar on both sides; both ends of each window; recency at 7 and 8 days; forgotten at 28 and 29 days, also with the count of a high reading (a marker 30 days old); the marker absent, broken, in the future, today, 6 and 7 days old; `kDays` is the steps window; even and odd counts; the texts' rounding at 999, 1,000, 1,049 and 1,050 steps, 4 and 5 minutes; strings, zero, 25 hours, a broken key.
- Log: null leaves the entry out and the order holds; one row gives `needsMore` with its words; a throw gives `failed` and one report; an unreadable food history leaves the two standing.
- Behavioural, real healthBox: rows written by `logSleep`, `keepFullerSleep`, `raisePastSteps` with `markStepsReread`; a restore-shaped row by hand; read through `captainsLogProvider`; an account switch.
- Home: baseline silent, a later one named, a map of the five old kinds.
- Tests that list or count kinds are extended: `captains_log_test.dart`, `captains_log_screen_test.dart`, `captains_log_announced_test.dart`, `captains_log_news_slot_test.dart`, `captains_log_announced_behavioral_test.dart`, `captains_log_provider_behavioral_test.dart`, `athlete_state_registry_test.dart`.
- Mutants: every clause of D1 and D2.

## Docs

`docs/architecture/athlete-state.md` (two facts; its sentence on what the log holds), the design's §3 row (what became an entry, and why two did not; the closed OI-725 still says the log will use `readinessOfLastDays`, it does not), `sot_registry.yaml` (readers of `sleep_logs` and `daily_steps`; shifted cites), `naming_conventions.md`, profile and services `CLAUDE.md` with the context budget checked, the ship-dark entry, functionality-flow.

## Not in this landing

Any use of these facts by the forecast, the plan or the coach; targets. The coach states its own series of the last seven days, named as such: the same rows, another window.

## Review log

Round 1 (v1, seats A and B, both `needs-changes`, no P0, three P1):

| Finding | Answer |
|---|---|
| A P1 the registry test allows only named importers | D2: a small median of its own; the list extended for `fact_confidence.dart` |
| B P1, A P2 the steps window against a late marker | anchored to the marker |
| A, B P2 hiding under the bar departs from decision 15 | D1: hidden only without any row |
| B P2 no recency rule | D2 |
| A, B P2 measurements: unit, age, a stale provider, no chip, a third renderer | not an entry |
| A P2 exhaustive switches; B P2 confidence never set | D2, D4 |
| A, B P2 the coach reads a restored night as 0 hours | a live defect, fixed with its own issue in `as2d3-sleep` |
| A P2 bounds, strings, types | D2, D3 |
| A P2 announced, then gone | stated in D5 |
| B P2 14 of 14 out of reach | 12 |
| A, B P3 words, own day, tests that count kinds, no restore seam | D1, D4, Tests |

Round 2 (v2, a fresh seat, `needs-changes`, no P0 or P1, five P2):

| Finding | Answer |
|---|---|
| P2 no rule for an absent, broken or future marker | D2 |
| P2 steps had two windows | one helper, one window |
| P2 last night was left out for a false reason | sleep ends today |
| P2 the move of `readinessOfLastDays` was under-listed; P2 the chip under the colours reads as a verdict | readiness is not an entry |
| P3 borders, `kDays`, "About 0", the hint to sync, the sleep format, unlisted tests, bars as proposals | D2, D4, Tests |
| P3 a private median, no singular tests | taken |

Confirming pass (the round 2 seat, on v3): one P2, six P3. P2: with the sync off the steps window never empties and the entry would say "not enough data yet" for good: the 28 days in D2. P3: minutes under ten; a wrong function name; a marker 7 days old; the order inside `usualOf`; OI-725's sentence: taken. Kept as it is: a read fault shows "could not be read" also to a user without data (rare, and hiding it would hide a fault); the chip under a number of hours, as under the weight rate. The seat calls the plan converged with the P2 and the minutes fixed; it did not read v3.1.
