# AS4b-1: the water target. Five live defects (landing 1), then the plan's days (landing 2, dark, waits for one answer)

Date: 2026-12-23 (v3, after round 2). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS4b (hydration), decisions 12 and 18, the "Hydration need" row of §3, acceptance 11. AS4b is split: this is the water; N3 and N4 (the diet plan) come after it.
**Landing 1 (D0, this branch): the five defects.** Live, no flag, feature tier by path. **Landing 2 (D1, D2): flag `enable_daily_water_target` (configBox, default OFF), its own branch, not started before the founder's answer to the question below.** Execution mode: inline, one worktree per landing. Two plan reviews on the whole; each landing gets a code-review seat.
No migration, no Edge Function, no sync file, `day_rollover_service.dart` not touched (the other session works in it).
Overlap the design asked to check: OI-329 (water rows re-sent) and OI-280 (drinks as entries) are about storing water, not the target; OI-651 is the diet strategy. None touches this.

## The question for the founder (asked before landing 2)
Decision 18 says "hydration that learns", and the design lists the training day, steps and the logged urine colour. Landing 2 would take the plan's training days only. For who trains 4 or more days a week it lowers the target by up to 500 ml on rest days (their week's average falls by about 7%); for who trains 3 or fewer it raises it on training days. Steps belong to AS8, which already names a high-step day; the colour is left out (reasons under D1).

## What exists (read 2026-12-23, `f3ed583d1`)
- `WaterTargetService.currentTargetMl()`: the user's own target (`water_target_override_ml`) if set, else `computeFromProfile`: 35 ml per kg, +500 ml for a plan of 4 or more days a week, +300 for an active lifestyle, held to 2500 to 4000. One number for every day.
- Readers: `waterTargetProvider` (Home's button, the water sheet, the hydration card, the Nutrition ring, Nutrition History; the Profile dot through `waterGoalMetProvider`), and the edit sheet inside the water sheet, which starts from the service.
- Nutrition History judges every day against that one number and says so in two places; its bar chart draws one line; its day sheet shows it.
- `profile['water_target_ml']` (cloud `user_profile`) is written from `computeFromProfile`; nothing reads it. The coach states no target. `PatternDetector`'s 2000 ml for 3 days is an alarm for drinking far too little, not a copy of the target.
- `calendarDayStatusOf` and `isStripTrainingDay` (`calendar_day_status.dart`) say from a schedule row whether the week strip draws a day as a training day (done, planned or missed). `calendarWeekProvider` is invalidated by every workout write, plan change and the midnight rollover, and by a restore only while Home is mounted.

## D0. Five defects (landing 1; diagnose `c8e4f1`)
1. `waterTargetProvider` watched the auth token only: after a weigh-in, an Edit Profile save or a restore every screen kept the old target until a restart. It watches the three fields the rule reads, through `userProfileProvider.select`, and `restoreCompletedTickProvider` (a restore does not touch the profile provider).
2. A weigh-in by chat did not refresh `userProfileProvider` unless it also recomputed the diet targets; the weight sheet did it itself. `logWeight` does it when it wrote, for both; the sheet's own line goes.
3. `urineColorProvider` read "today" once: yesterday's colour stood as today's after midnight, and a restored one did not show. It watches the day of the week strip's "today" cell (not the week, which every workout write rebuilds: a rebuild between a tap and its queued write would drop the tap) and the restore tick (once a start, so its window is accepted).
4. The rest-day sheet said `Drink at least 3L of water` whatever the user's target. It says `Drink about 2.6 L of water` from the target.
5. The edit sheet: SAVE without a change stored the worked-out number as the user's own target. It closes and writes nothing.
Known effect: the target follows the weight as weighed (35 ml per kg), as it did at every start before; the calorie targets use the 7-day mean.
Tests: `water_target_refresh_behavioral_test.dart` (new), `water_target_typing_test.dart`, `train_logged_so_far_behavioral_test.dart`. 12 mutants, all red.

## D1. The rule (landing 2; D1 to D3 are replaced by `athlete-state-as4b1-water-target.md`, 2026-12-23)
`computeFromProfile(profile, {bool? trainingDay})`: the +500 is given on a training day instead of for 4 or more days a week; `null` (every caller of today) is the rule as it is. One function, no second copy.
`targetOn(istDayKey)` gives `(ml, extraMl)`: the user's own target if set (every day, as today; acceptance 11), extra 0; OFF: `computeFromProfile(profile)`; ON: by the schedule row of that day. Done, planned or missed: with it. Rest: without. **A row the coach moved away or dropped: without** (its session is elsewhere; read from the raw row, because the schedule reader answers null for it). **A day with no row: the rule of today** (a new user, an ended plan, a restored phone without the rows).
The day is an IST day key, turned into a day with `utcDateOfIstDateStr`; not the strip's local midnight, which lands on the day before on a phone east of India. The flag read and the row read fail to OFF.
AS8's high-step day adds to this same function, so there is no second one.

| 4 or more days a week | today, every day | training day | rest day |
|---|---|---|---|
| 60 kg | 2600 | 2600 | 2500 |
| 75 kg | 3125 | 3125 | 2625 |
| 90 kg, active | 3950 | 3950 | 3450 |

| 3 days a week or fewer | today, every day | training day | rest day |
|---|---|---|---|
| 60 kg | 2500 | 2600 | 2500 |
| 75 kg | 2625 | 3125 | 2625 |

The number is known in the morning. It changes during the day only when the plan or the profile does: a swap, a move, a coach reschedule, a weigh-in, or a workout finished on a day without a planned one.
**Left out after round 1** (v1 had the first two): the logged urine colour (a goal that was met would open again in the evening; a user who logs each morning would get it for good; brown means a doctor, not a bottle; the card already says "drink now"); workouts outside the plan before they are saved; steps (AS8); the weather (no source). The Captain's Log gets no entry: the number comes from the plan, not from the user's data, and its reason stands where it is used.

## D2. Where it is shown (landing 2)
- **One provider** holds `(ml, extraMl)`; `waterTargetProvider` keeps its name and type and reads `ml` from it. ON it also watches `calendarWeekProvider`. The line and the number come from one build; signed out it is the floor and 0.
- **The reason**, one line under the bar of the hydration card and the water sheet: on a training day `Training day: 500 ml more than a rest day`, on a rest day `Rest day: 500 ml less than a training day`; the amount is what the clamp left of it. Nothing at 0, with the user's own target, or without a plan row.
- **The edit sheet** says, ON: `Your own target counts every day, training or rest.`
- **The rest-day sheet** opens for any rest row, past or coming: it takes the row's day and states that day's target.
- **Nutrition History**: the provider works out one map of day to target and passes it to the pure builder; ON it also watches `calendarWeekProvider` (a past row can change). OFF or with an own target the map is empty and the one number stands. `hitStats` (with `hitOf`), `buildTrendSeries` and the day sheet take the map as an optional argument beside the number, so no existing call or test changes. A weekly bar takes the mean of the targets of the days it averages. The two sentences read `days at your water target` and `Water is compared with the target of each day.` when the map is there. The weight is today's for every day, as now.
- **The dev panel**: the toggle, which also refreshes `waterTargetProvider`.

## D3. Not touched
`profile['water_target_ml']` stays the flat number (a value that depends on the day has no place in a profile). The coach: AS6a hands it the day's facts, from `targetOn`.

## Files
Landing 1: `nutrition_provider.dart`, `home_provider.dart` (`logWeight`), `weight_log_sheet.dart`, `water_quick_sheet.dart`, `rest_day_sheet.dart` with its library file; SoT `water_target` and `health_write_service`, `functionality-flow.md` NUT-16, nutrition CLAUDE.md, the diagnose doc.
Landing 2: `water_target_service.dart`, a flag file and the words beside it, `nutrition_provider.dart`, `nutrition_history_provider.dart`, `nutrition_history.dart`, `history_trend_chart.dart`, `history_sections.dart`, `history_day_sheet.dart`, `nutrition_history_screen.dart`, `hydration_card.dart`, `water_quick_sheet.dart`, `rest_day_sheet.dart`, `dev_panel_screen.dart`. Pins: `athlete_state_registry_test.dart:794` (the scan of `computeFromProfile`), `water_target_writer_to_reader_test.dart` (no literal 3000 in three files), `signed_out_provider_rebuild_behavioral_test.dart` (an ON case), `log_action_row_and_hydration_sheet_test.dart` (its override list), `hydration_card_layout_test.dart`, the history tests, the flag lists. Docs: SoT, NUT-15 / NUT-16, naming, the ship-dark entry, the design (§3 row, AS4b, the flag's name), athlete-state.md, OI-706.

## Tests of landing 2 (each mutated once)
Pure: both tables, `null`, each clamp. Real Hive and the real providers: planned, done, missed, rest, moved, dropped, no row, own target, midnight, signed out, a phone in Singapore; the line and its number in each; a past training day and a rest day judged each by its own; a week's bar; OFF: every reader gives what it gives after landing 1.

## Limits, stated
Who trains outside the plan on a rest day is asked for less than today (75 kg, 4 or more days: 2625 instead of 3125) until the day shows as done. A light user's extra is partly or wholly under the 2500 minimum. Two sessions on one day add once. Turning the switch changes the past days' hit rate and runs in History once. History's calorie split calls a day a training day when a workout was logged; the water line goes by the plan. The hydration card's eight glasses are 3 L whatever the target is, as now.

## Reviews
**Round 1 (two seats, on v1): needs-changes.** A: 3 P1, 8 P2, 1 P3. B: 4 P1, 7 P2, 1 P3. Both: the colour was never reset at midnight (D0.3), and brown urine must not read "drink more". A: a chat weigh-in did not refresh the profile (D0.2); two hard-coded numbers elsewhere (D0.4, and the alarm, named above). B: an untouched SAVE froze the number (D0.5); nothing signalled an unplanned workout; B's simpler rule, the plan's day only, was taken, and with it the reopened goal, the combined words and the past day without a colour are gone. Folded too: one function instead of a copy, the week's mean, the optional argument, the toggle's refresh.
**Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 0 P1, 8 P2, 6 P3.** For landing 1: the restore (F1), the narrow watch (F11), "about" (F4), the raw weigh-in stated (F12): folded and built. For landing 2: the IST day key (F2), moved and dropped rows (F3), the day of the rest sheet (F4), one provider (F5), the rest-day line (F6), the edit sheet's line (F7), the founder's answer first (F8, hence the split), the limits (F9, F10), the map as a parameter and the fail-OFF reads (F13), the week watched by History (F14).
