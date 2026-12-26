# A changed weight is a weigh-in, and an imported weigh-in is the profile's weight (OI-713)

Execution mode: inline. Blast radius: account. App code only: no Edge Function, no migration.

## 1. What is wrong

The current weight stands in two places: the profile (`current_weight_kg`: Nutrition, MY TARGETS, the calorie targets, the coach) and the list of weigh-ins (`weight_<IST day>`: the charts, the Reports, the trend, the forecast). Three writers write only one of them, or the wrong day:

1. Edit Profile writes the profile and no weigh-in.
2. The import from the phone's health app (Android; the web app has none) writes a weigh-in and not the profile.
3. The same import takes the last reading of the last seven days and stores it as TODAY's weigh-in when today has none. One reading of Monday is a weigh-in of Monday, Tuesday, Wednesday and so on: the chart shows a flat line nobody measured, and a weight typed yesterday is followed by the older reading today.

## 2. The change

- **Edit Profile.** After the Save has written the profile and recalculated the targets, a weight that is not the stored one is logged through `HealthWriteService.logWeight`, the one writer of a weigh-in. An untouched field gives back the stored number itself (`resolveFieldKg`), so it logs nothing. Not through `WeightLogNotifier.logWeight`: that one decides about the targets by the seven-day mean, and this Save has just set them from the number typed.
- **The import** (`storeImportedWeighIn`). The reading goes under the day it was measured on. A day that has a weigh-in keeps it. When no later weigh-in exists, the weight goes into the profile by the same function the app's own weigh-in uses (`writeWeighInToProfile`, moved out of `WeightLogNotifier` word for word): the raw weight, and new targets only when the seven-day mean has moved more than 2 kg.
- **Before a restore** the import writes nothing: the sync runs ahead of it, and a row stored for a past day would go up over the row the account has for that day. The next launch reads the same seven days.
- **Home** refreshes the profile's surfaces after a health sync that wrote something.

## 3. What a user sees

- Changes the weight in Edit Profile: the Home chart has a point for today, and the "log weight" row is done for today.
- Has a scale that writes to Health Connect: the profile follows it; a reading shows once, on its day.
- Typed a wrong weight in Edit Profile: typing the right one the same day replaces it (one weigh-in a day).

## 4. Not changed

The rule of the forecast (`forecastWeightKg`: the last weigh-in up to 27 days old, else the profile), for data from before. Old repeated rows of the import stay: nobody can tell them from real ones, and every account is a test account. Onboarding writes both already.

## 5. Tests

`imported_weigh_in_behavioral_test.dart`: a reading of five days ago, once, with the profile; an older one under a later weigh-in; a taken day; past the band; before the restore; refused values. `edit_profile_target_impact_test.dart`: the real screen, a changed weight logs one weigh-in of today, an unrelated Save none.

Breaks to run: today's key instead of the day of measuring; the profile written under a later weigh-in; the profile not written; a taken day overwritten; the guard before the restore; the future allowed; Edit Profile not logging; Edit Profile logging always.
