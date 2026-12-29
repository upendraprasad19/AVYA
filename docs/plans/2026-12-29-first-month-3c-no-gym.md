# First month, piece 3c: no gym

Tier L (schedule writes, plan rebuild). Inline, branch `fm-no-gym` on top of 3b, PR into `develop`. Agreed by the
founder 2026-12-28. No migration of its own.

## What the person sees

Missed-workout card, "Another reason", "No gym" (not offered with a bodyweight plan, while such days run, or switched
off): "Travelling? How long are you without a gym?" 1 day / 3 days / A week / From now on.

- 1 day, 3 days, A week: "Want bodyweight workouts for that time?" with every changed day written out. "Yes, switch" /
  "No, keep my plan" (nothing changes). Asked in the evening it starts tomorrow, else today. The missed workout first
  moves to that free day as 3a moves it, then becomes a bodyweight one. No workout there: it says so.
- Home: "Until {day}", I HAVE A GYM AGAIN; on the last day "Still no gym?" / 3 MORE DAYS (not after a single day).
- From now on: Bodyweight in the profile (the exclusions and extras pruned as Edit Profile does) and the plan built
  again from the next possible day, by `changePlanProfile` (`features/profile/services/plan_change.dart`), which does
  what Edit Profile's Save and Reschedule do for the field.

Free for everybody.

## How it works

- **The period** `{from, until, ask}` is stored beside the sick days, under the key `gym` of the same value
  (`SickDaysStore.noGym`, `user_sick_days.days`): one row, one sync, the later word on each wins (3b).
- **The rows follow the date.** `NoGymService.bring()`: a planned row from today on, inside the period, that needs
  equipment gets the bodyweight workout of the same day of the split and keeps its own inside (`gym_day`, content, so a
  day swap takes it along); outside the period a row with `gym_day` gets it back. So the end of the period, "I have a
  gym again", a swap over its edge, a restore and a crash all end right. `SickDaysService.reconcile()` runs it after the
  sick days, on every change and at every return to the app, and then sends the week rows the server reads.
- `WorkoutWriteService.upsertScheduled` asks the same rule, so a rebuild or a new phase during the period is right at
  once. A restore writes as it is; the next `bring` follows.
- Left alone: rest days, the user's own templates, done days, sick days (`better` brings the bodyweight workout), the
  coach's hotel workouts, and workouts that need nothing already.
- The bodyweight workouts are the plan generator's own, phase 1, as the coach's travel workout; what needs a bar the
  person has at home is taken out. The generator is not changed.
- Whoever copies a past day into a later week reads it through `asPlanned`: the gym workout, with how the day went.
- The coach's travel workout (`HotelWorkoutPlanner`) wrote a workout on every day of its range. Over several days a
  planned rest day now stays one; a single asked day still gets its workout.

## Risk

Switch `configBox['disable_no_gym']`: no way in, nothing new is changed, and what was changed goes back. Edits a person
makes to a bodyweight workout go with it when the gym workout returns.

## Tests

`test/services/no_gym/no_gym_test.dart` (real library, generator, swap, sick days, rebuild, extra week, travel tool),
`test/home/no_gym_card_test.dart` (every step, the switch for good, narrow phone), the cloud exchange and the sign-out
windows in their files. Breaks of each rule.
