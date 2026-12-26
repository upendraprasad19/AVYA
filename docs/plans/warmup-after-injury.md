# The warm-up follows an injury at once (OI-770)

Execution mode: inline. App code only: no Edge Function, no migration, no write. Tier M, blast radius: account. Diagnose `5e8c31`.

## 1. What is wrong, for a person

Somebody tells the coach that their knee hurts. The coach swaps the exercises of the coming days. The same days still open with Jumping Jacks and High Knees and close with a quad stretch, until the next plan is made (up to four weeks, for PRO up to twelve). The same after an injury is ticked in Edit Profile for the days that are not planned again.

## 2. Facts (read 2026-12-27, `main` at eaafe3596)

| # | Fact | Where |
|---|---|---|
| F1 | A new plan leaves out every warm-up and cool-down move that loads an injury, by one map of 26 moves | `warmup_cooldown.dart`, `attach`, `_moveInjuries` |
| F2 | The moves are written into each `schedule_<date>` row as `warmup` and `cooldown`; the coach's swap changes `exercises` only | `workout_schedule_read_service.dart`, `injury_swap_planner.dart` |
| F3 | Readers of the two keys: Train's two builders of a day, and the count of a day's minutes (Train, Home, the coach's `shortenDay`) | `train_provider.dart`, `session_budget.dart` |
| F4 | The finisher of such a day already follows the profile when it is read | `FinisherSafety`, `FinisherShowContextReader` |
| F5 | The coach writes the injury to the profile and then refreshes Train | `tool_dispatcher.dart` |

## 3. What changes

1. `WarmupCooldownSelector.shownDay(row, injuries)`: the stored day without the moves that load an injury, by F1's map. A lead-in that goes is replaced by Slow Walking for the same time, as the plan does when no cardio move is left; Deep Breathing stands where nothing else would. The row is not written: when the injury is taken out of the profile, the day is as it was planned.
2. `FinisherShowContext` carries the injuries, not only whether there is one. A profile that cannot be read counts as every injury, as before for the finisher.
3. Train's two builders, Home's minutes and `shortenDay` take the shown day. The minutes are those of what is shown.
4. Off switch: the filter's own, `disable_warmup_injury_filter`.

## 4. What a user sees

Free and PRO alike, from day 1: after an injury is reported, the next look at Train shows the warm-up without the moves that load it, and the day reads a minute or two shorter, about four at most (258 seconds, over every set of injuries). The same after a tick in Edit Profile, also when the user keeps the current plan. Without an injury nothing changes, but for the seconds in which a new phone has the days and not yet the profile: then the day shows only the moves that load nothing, and a workout started in those seconds keeps that warm-up.

## 5. Looked at and left

- A new plan picks another safe cardio move for the lead-in (it also knows the equipment); the shown day takes the walk. Both are safe.
- A session that is running keeps the day it was started with.
- Finished and past days are shown by the same rule, as their finisher is.
- A move whose name no map knows stays. Two names left the plans on 4 November 2026 (Side Bend Stretch, Wrist Rotations) and still stand in days planned before; `_formerMoves` holds what they load.
- Two tags of the library read thin beside their neighbours (Spot Jogging without the hip, Push Up without the elbow). A new plan follows the same tags; OI-774 holds it, for a library change needs a migration.
- A day the coach shortened while an injury was set is up to those minutes longer once the injury is over: the moves come back.
- The preview of a locked week builds a new plan from the profile and needs nothing.

## 6. Tests

`test/contracts/warmup_shown_after_injury_behavioral_test.dart`: the rule, the same moves as a new plan leaves out for every injury, kind of day and level; the readers over real boxes. `session_estimate_display_test.dart` pins Home's and Train's calls by their source: for Home that is the only guard (Train's also run).
