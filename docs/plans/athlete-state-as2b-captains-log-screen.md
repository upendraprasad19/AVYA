# AS2b1: the Captain's Log screen with its training and food entries (device half of OI-299)

Second AS2 landing, after AS2a (the dead cards). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, §2, §3, §5 AS2, decisions 13, 14, 25, 27. Status: v3.1 (review rounds 1 and 2 folded, converged in a confirming pass; the weight entry cut out to AS2b2 by CLAUDE.md §4.12.1).

## Goal

A screen under Profile, Reports, that shows what the user's own logs say about them, each entry with how much data stands behind it, or what is still needed. Free for everyone. Built switched off (`enable_captains_log`).

It computes no fact. Every number and every rule comes from a function that exists (design decision 25).

## Scope

In: four learned facts built by AS1: usual training days with the usual hour, good logging days, the protein-short meal, usual foods per meal.

Not in this landing, each a landing of its own:
- **AS2b2, the weight trend entry.** It is the one entry that touches the forecast files (`GoalForecastView` gains the trend; `goalForecastProvider` gains a reader outside its flag), follows the user's metric or imperial setting (`getUnitsMetric`), and is right after a goal change only once `enable_goal_change_stamp` is on (the stamp is written behind it). Its plan starts from the findings of this plan's two rounds. The ONE forecast sentence is decided there too; this landing neither shows it nor reads its flag.
- **AS2c** the Home card with its "first reached its bar" memory.
- **AS2d** the bonus signals of design §3 (sleep, steps, readiness, measurements).

Session changes have no derived rule yet (AS5, AS6). `enable_captains_log` flips only after AS2b2, AS2c and AS2d are merged and `enable_goal_change_stamp` is on. Design §5 AS2's landing line names all of them.

## Facts (read at `4775b4a5e`)

- F1. Fact functions and their confidence: `trainingPattern` / `sessionDaysOf` (`training_pattern.dart`), `usualTrainingHour` (`training_hour.dart:59`), `loggingConsistency` (`nutrition_history.dart:329`), `topFoods(slot:)` with `favouriteFoodsConfidence` (`:906`, `:792`), `proteinShortFact` and its sentence `slotProteinLine` (`nutrition_history_views.dart:211`, `:242`).
- F4. `nutritionHistoryProvider` gives the judged days and today's IST day key and rebuilds on a restore, a meal, a target, a water log, a weigh-in and the day rollover. It does not hand out the raw rows, which `topFoods(slot:)` needs; `NutritionRepository.loadHistoryInputs().rows` does.
- F5. Workout logs: `WorkoutRepository.getWorkoutLogs()` (raw `workout_log` rows) and `getRecentWorkoutCompletionHours()`. `streakProvider` is no signal: it holds an `int`, and a rebuild to the same number notifies nobody. `calendarWeekProvider` (`home_provider.dart:111`) hands out a new list on every rebuild and is invalidated by the workout doors (`workoutSurfaceProviders` for the coach, `train_provider.dart:2842` and `:3066`, `edit_workout_log_sheet.dart:155`) and the day rollover (`:382`); a restore moves `restoreCompletedTickProvider`.
- F6. The Profile tab stays mounted while the user trains or logs in another tab (the router's shell), so the screen must refresh by providers, not by being reopened.
- F7. `FactConfidence.usable` is `medium` or `high`. The registry says a fact below it is shown as "not enough data yet".
- F8. `test/contracts/athlete_state_registry_test.dart` holds that the logging facts, `topFoods(slot:)`, `TopFoods.favourites` and the training pattern have no reader yet. This landing is the first reader and changes those pins on purpose.
- F9. `profile_content.dart` has 633 lines (the limit for a screen file is 800).

## Design

**D1. One pure assembly.** `lib/features/profile/services/captains_log.dart`: `captainsLogOf({...}) -> CaptainsLog`, values in, values out, no clock, no Hive, no Flutter import. A `CaptainsLog` is an ordered list of `CaptainsLogEntry(kind, state, confidence, reading)`. The kinds, in order: `trainingDays`, `loggingDays`, `proteinMeal`, `favouriteFoods`. It takes the RESULTS of the fact functions, not raw rows; the provider calls the functions. AS2c and AS6a read the same `CaptainsLog`.

**D2. Four states.** `known`: a reading to show. `noPattern`: enough data, and the honest answer is that nothing has settled. `needsMore`: under the bar. `failed` (D5). An entry whose confidence is not `usable` is always `needsMore`.

| Kind | `known` | `noPattern` | `needsMore` |
|---|---|---|---|
| `trainingDays` | usable and `usualWeekdays` not empty | usable and empty | else; the idle line when the sessions and their span meet the usable bar (`kPatternUsableSessions`, `kPatternUsableSpanDays`), so that only the recency cap made it unusable |
| `loggingDays` | usable and 1 or more good days | usable and 0 good days | else |
| `proteinMeal` | usable (a short meal, or none short) | never | else |
| `favouriteFoods` | one or more meals that are usable AND have a favourite; the entry's confidence is the lowest among exactly those meals | one or more usable meals, none of them with a favourite | else |

**D3. Nothing of the forecast.** This landing imports no forecast file and creates no forecast provider (T5 holds it).

**D4. The provider.** `captainsLogProvider` (`lib/features/profile/providers/captains_log_provider.dart`), `Provider.autoDispose<CaptainsLog?>`: token first (`'<anon>'` is null), then the Hive owner, then watches `nutritionHistoryProvider`, `calendarWeekProvider` and `restoreCompletedTickProvider` (F5); reads the workout logs, the completion hours and the food rows from the repositories. Today's key is `nutritionHistoryProvider`'s, one day for all entries (it reads `DateTime.now()` where the calendar reads the app clock; the two differ only in a developer simulation, and one source keeps the entries on one day). Favourites are read over the window `loggingConsistency` reports (`fromDay` to `toDay`): up to 28 days, ending yesterday, so an old habit does not count as a present one; with no window there are none. The reading carries `windowDays`, and the text prints it.
**Cost.** A rebuild happens on each food, water, weight or workout write while the screen is mounted. Measured 2026-12-21 on the VPS (debug build, 2,920 meals over two years, 365 workouts; median of 12): 19 ms for this provider on top of 57 ms for the food history it follows, which the History screen already rebuilds the same way; AS2c, whose card keeps the provider alive on Home, decides on that number.
**No stored cache.** The design named a local cache like `pattern_insights`. The provider is the cache: it lives while a reader watches it, and nothing stored can go stale or cross accounts. The design line is amended.

**D5. A failure in one fact does not empty the screen.** Each fact is computed in its own guard; the repository read a fact needs is inside its guard. A throw is reported once per kind and app run (a static set, as `_sessionChangesNotPushed`; `ErrorTelemetry.recordNonFatal`, reason `captains_log_<kind>`) and the entry is `failed` (no chip), with one "Try again" for the screen, which invalidates the provider: it helps when the cause was passing (a box closing under a sign-in), and the words do not promise more. Hive reads are synchronous, so there is no loading state, as on the Nutrition history screen; a signed-out or closing session gives null, and the screen then shows the intro of an empty log and no entries (the router leaves the screen in the same moment).

**D6. The screen.** `lib/features/profile/screens/captains_log_screen.dart`, route `/profile/captains-log`, built like the Nutrition history screen (app bar with a back arrow to `/profile`). An intro line ("something known" = at least one entry in state `known`), then one `WardCard` per entry: eyebrow title, the reading, one detail line, and the confidence chip. Each card is one semantics node (title, reading, detail, chip text), and the chip carries words, not colour alone; TRY AGAIN is at least 48 dp high. Widgets of the entries live in `lib/features/profile/widgets/captains_log/`.

**D7. The Reports row and the route.** A fourth `ProfileRow` after Photos, shown only with the flag on; Photos then gets its lower border. Off, the card's three rows and their borders are what they are today. The route is `GoRoute(path: 'captains-log', redirect: ...)`: with the flag off it answers `/profile`.

**D8. The flag.** `CaptainsLogFlag` (`lib/features/profile/services/captains_log_flag.dart`), `configBox['enable_captains_log']`, default OFF, the shape of `OneForecastFlag` (only a stored `true` reads on; the developer panel is the one writer). With it off no provider of this landing is created.

**D9. The words** (`lib/core/copy/captains_log_copy.dart`; Wardroom voice, psychology pass below). Hours are IST, in 12-hour form.

| Place | Text |
|---|---|
| Reports row | `Captain's Log` / `What your own logs say about you` |
| Intro, something known | `What your logs show so far. More logging means surer entries.` |
| Intro, nothing known | `Your log opens here. Each entry fills in as you log.` |
| Chip `medium` / `high` / `needsMore` | `GOOD READING` / `STRONG READING` / `NOT ENOUGH DATA YET` |
| TRAINING DAYS `known` | `Mon, Wed and Fri` (all seven: `Every day`); detail `You usually log the finish around 7 pm.` (only with a usual hour: it is the hour of the stored completion, which a tap or the coach can stamp later than the training itself) |
| TRAINING DAYS `noPattern` | `No fixed days so far. Your sessions move around the week.` |
| TRAINING DAYS `needsMore`, idle | `No session in the last two weeks. This entry reads your recent weeks, so it fills in again as you train.` |
| TRAINING DAYS `needsMore` | `Shows from 6 training days spread over three weeks.` |
| FOOD LOGGING `known` | `11 good days out of 28`; detail `A good day has food at two or more different meals. Counted up to yesterday.` (`goodDays`, `windowDays`) |
| FOOD LOGGING `noPattern` | `No good days in the 28 days before today. Food at two different meals makes one.` (`windowDays`) |
| FOOD LOGGING `needsMore` | `Shows once you have two weeks of history.` |
| PROTEIN BY MEAL `known`, short | the sentence of `slotProteinLine`, unchanged; detail `From every full day of food you have logged.` |
| PROTEIN BY MEAL `known`, none short | `Across your full days, protein is close to target or above.`; the same detail |
| PROTEIN BY MEAL `needsMore` | `Needs three full days of food and a protein target.` |
| USUAL FOODS `known` | one line a meal, in the order of `kMealSlots` (Breakfast, Lunch, Dinner, Snacks): `Breakfast: Idli, Milk` (at most three foods); detail `Each logged on three or more of the 28 days before today.` (`windowDays`) |
| USUAL FOODS `noPattern` | `No usual foods so far. Your meals vary.` |
| USUAL FOODS `needsMore` | `Shows once one meal has a week of days with its foods logged.` |
| `failed` | `This entry could not be read.`; button `TRY AGAIN` |

Not one of these lines prints a rate for a user who has not logged. The weekly mean (`perWeek`) is not shown, so no rounding rule is needed. The protein sentence gives advice ("Adding 12 g there closes ..."); it is the History screen's own sentence and stays word for word.

**Psychology pass (retention).** Working: the user's own data is the hero (self-efficacy); each empty entry asks for one small act (ability); the chip says how sure the entry is, so nothing is overstated (ADR-0012, derive only). Avoided: praise or blame for a rate, a percentage of "profile complete", any PRO hint (free, decision 14). Voice: log, reading, entry; no exclamation marks. Highest leverage: the `needsMore` lines name what fills them, and `noPattern` never asks for what the user already did.

## Limits, stated

- The bars are the AS1 proposals (OQ-AS2). The founder confirms them with the screen's words before the flip.
- `noPattern` for training days needs a usable fact; a user under the bar sees `needsMore`.

## Tests (written first)

- T1 `test/features/profile/captains_log_test.dart`: every cell of D2's table, each kind given a DIFFERENT confidence and reading so that crossed kinds fail; the favourites minimum over exactly the listed meals (a usable meal with no favourite and a lower confidence does not lower it); the idle line at the bar, one session under it, and one day of span under it; the order.
- T2 `test/features/profile/captains_log_copy_test.dart`: each text; one weekday, two, seven; hours 0, 11, 12, 23; one and many; no text holds a rupee sign, the word `PRO` (whole word), "upgrade" or an exclamation mark.
- T3 `test/contracts/captains_log_provider_behavioral_test.dart`, real Hive, hand-built rows and LITERAL expected readings (never the fact function called again): among them a food habit that ended 40 days ago, a food logged only today, a workout-box row that is not a `workout_log`. Then, while the provider is watched: the test counts listener calls and reads the new value after a meal, a second workout on the same day, a coach-logged workout, a template or plan change (calls only), a restore and a day rollover, with the streak unchanged. Leaving the screen disposes the provider (a plain `Provider` fails this). Another account shows its own entries; `'<anon>'` and a closed session are null; one fact that throws leaves the other three and reports once over two rebuilds.
- T4 `test/profile/captains_log_screen_test.dart`: four distinct readings, each found on the card with its own title; each state; long food names, seven weekdays, text scale 2.0 at 320 px with no overflow; one semantics node a card; TRY AGAIN 48 dp and rebuilds; the back arrow.
- T5 through the app's real route table: flag off, `/profile/captains-log` lands on Profile, the Reports card has the three rows and borders of `main`, and no provider of this landing is created; flag on, the row opens the screen, and neither `goalForecastProvider` nor a forecast import exists in this landing's files. A cold deep link goes through the splash first and lands on Home whatever the flag says, so only the warm case is tested.
- T6 the pins of F8 moved in `athlete_state_registry_test.dart` (the logging-fact, `slot:`, `favourites` and pattern scans, with their import allow-lists): each names its new reader and still fails on another (acceptance 4). The usual hour's reader list gains the provider.
- T7 `signed_out_provider_rebuild_behavioral_test.dart` gains the provider (a case, and its token-watch count); the account switch is in T3; the rollover case is in T3 (the provider follows `dailyNutritionProvider` and the calendar, so `day_rollover_service.dart` does not change).
- Mutants for every condition of D2 to D5, D7 and D8, among them: `streakProvider` in place of `calendarWeekProvider`, today in place of the window's last day, the `<anon>` guard dropped, one guard around all facts. Run under the memory cap.

## Other files

`docs/architecture/athlete-state.md` (readers of five rows), `docs/naming_conventions.md`, `docs/ship_dark_pending_review.yaml` (the new flag, with the order of its flip), `docs/sot_registry.yaml` (reader rows of the facts' concepts), `docs/blast_radius.yaml` (the new files), `docs/architecture/functionality-flow.md`, `lib/features/profile/CLAUDE.md` and the "no reader until AS2" text in the nutrition and train ones (then the context budget), the design (landing line; cache line; the coach's links of decision 13 go to AS6a, where the coach first reads these facts), the developer panel (toggle), OI-299 (device half built; it stays open for AS6a).
Tests that pin the Reports card and move with the row: `reports_section_consolidated_test`, `profile_screen_layout_test`, `purchase_literal_inventory_test`, `server_constants_parity_test` (its count of `ref` reads in `profile_content.dart`).

## Tier and rollback

`account` or higher (classified on the real diff); two plan-review rounds, a code review. Rollback: the flag stays off, or revert. Nothing is stored or synced. Execution: inline, this worktree.

## Acceptance

1. Flag off: every surface is what it was.
2. Flag on, a user with eight weeks of logs: each entry shows the values of T3.
3. Flag on, a new user: four entries, each `needsMore` with what fills it.
4. A second function that computes any of these facts fails a test.

## Review log

**Round 1 (2026-12-21, two context-blind seats on v1, `as2b/review_r1A.md`, `review_r1B.md`).** Both `needs-changes`, no P0, six P1.

| Finding | Answer in v2 |
|---|---|
| A P1-1 a workout with an unchanged streak does not refresh | F5, D4: `calendarWeekProvider` and the restore tick; T3 |
| A P1-2, B F6 a reader of the forecast provider outside its flag | v2 kept it; since v3 no such reader (AS2b2) |
| B F1, F2 periods and rates that are not always true; "0 good days a week" | D9: counts with their window, the `noPattern` state |
| B F3 lines that ask for what the user already did | D2's table, one line per state |
| B F4 a redirect needs `redirect:` | D7, T5 |
| A favourites window, B F7 F8 tautological or crossed tests | T1, T3 with literal values |
| A, B "reports once", what a retry does | D5 |
| A rebuild cost | D4 Cost |
| A the app has a weight unit setting | v2 called this false and was wrong (`units_system`); corrected in round 2 |
| B F5, F15 pins and files that move | Other files |
| B F10, F11, F12, F13, F16 | D6, T2, D9, Other files |

**Round 2 (2026-12-21, one fresh seat on v2, `as2b/review_r2.md`).** `needs-changes`, no P0, two P1; the refresh answer of round 1 confirmed in code.

| Finding | Answer in v3 |
|---|---|
| P1 the forecast sentence is in the scope with no entry, words or test | out of this landing; decided in AS2b2 |
| P1 the trend ignores a goal change while `enable_goal_change_stamp` is off | AS2b2; the flip order is in Scope and the ledger |
| P2 the app does have a metric or imperial setting (v2's log called the finding false; the finding was right) | AS2b2 follows `getUnitsMetric` |
| P2 the unit is too large | cut: the weight entry is AS2b2; this landing touches no forecast file |
| P2 idle line, favourites window, "Usually around 7 pm" | D2, D4, D9 |
| P2 T3 names an unprovable delete | T3 |
| P3 intro, failed chip, two clocks, two meals, none-short words, promise, allow-lists, T7 files, autoDispose | D4, D5, D6, D9, T3, T6, T7 |

**Confirming pass (2026-12-21, the round 2 seat on v3, `as2b/review_r3.md`).** `converged`: every round 2 finding is answered in the text, no new false or unbuildable sentence, no P0 to P2. Three P3 notes folded into v3.1.

**After the code review.** The provider no longer watches `restoreCompletedTickProvider` itself (F5, D4 and the round 1 row above name it): `nutritionHistoryProvider`, which every entry reads, follows that tick. A deliberate breakage showed the second watch did nothing.
