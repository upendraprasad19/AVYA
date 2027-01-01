# A changed weight is a weigh-in, and an imported weigh-in is the profile's weight (OI-713)

Execution mode: inline. Blast radius: account. App code only: no Edge Function, no migration.

## 1. What is wrong

The current weight stands in two places: the profile (`current_weight_kg`: Nutrition, MY TARGETS, the calorie targets, the coach) and the list of weigh-ins (`weight_<IST day>`: the charts, the Reports, the trend, the forecast). Three writers write only one of them, or the wrong day:

1. Edit Profile writes the profile and no weigh-in.
2. The import from the phone's health app (Android; the web app has none) writes a weigh-in and not the profile.
3. The same import takes the last reading of the last seven days and stores it as TODAY's weigh-in when today has none. One reading of Monday is a weigh-in of Monday, Tuesday, Wednesday and so on: the chart shows a flat line nobody measured, and a weight typed yesterday is followed by the older reading today.

## 2. The change

- **Edit Profile.** Before the Save writes the profile, a weight that is not the stored one is logged through `HealthWriteService.logWeight`, the one writer of a weigh-in: an import of an older weight that lands during the Save sees a later weigh-in and leaves the profile alone. An untouched field gives back the stored number itself (`resolveFieldKg`), so it logs nothing. Not through `WeightLogNotifier.logWeight`: that one decides about the targets by the seven-day mean, and this Save sets them from the number typed.
- An untouched weight is not written at all: the import may have moved the profile's weight while the form was open.
- **The import** (`ImportedWeighIns`). The reading goes under the day it was measured on. A day that has a weigh-in keeps it; only an earlier reading of the same day gives way to a later one. The reading is at most six days old: an older one would stand outside the seven-day mean and move the targets alone. When no later weigh-in exists, the weight goes into the profile by the same function the app's own weigh-in uses (`writeWeighInToProfile`, moved out of `WeightLogNotifier`, with two questions more: whose weigh-in it is, and whether it is still the newest): the raw weight, and new targets only when the seven-day mean lies more than 2 kg from the weight the targets stand on. A weigh-in typed meanwhile has the last word: the patch asks under the profile's lock whether its row is still the newest. When the profile cannot be written, the new row is taken back (an earlier reading of that day is put back), so the next start tries both again. A reading that waits is dropped once somebody else is signed in.
- **The import waits for the user's own logs.** The health sync runs before this start's restore. A phone whose last restore lost the weigh-ins, or one that lay in a drawer, holds a profile and still lacks the rows another phone wrote; a row stored now would go up over the account's own one, and the profile push would send the old profile. So the reading waits in memory until `ownLogsBackForCurrentUser` (this start's restore is over, and every part came back within seven days), and is stored then. Without a network the restore gives up and the marks of the last days answer. A reading that never gets its turn is read again at the next start.
- **The screens** hear of a stored weigh-in through one callback set in `lib/app.dart`, from the start, from the switch in Profile and from the end of the restore alike: charts, profile and targets are read again, and moved targets are said with their numbers, as after a weigh-in in the app. The row and the snapshot are pushed, the badges counted.

## 3. What a user sees

- Changes the weight in Edit Profile: the Home chart has a point for today, and the "log weight" row is done for today.
- Has a scale that writes to Health Connect: the profile follows it; a reading shows once, on its day.
- Typed a wrong weight in Edit Profile: typing the right one the same day replaces it (one weigh-in a day). A weight typed there also replaces one logged on Home that day: the last word of the day counts, as with two weigh-ins on Home.
- A scale reading that moves the targets: "New weight from your health app. Targets updated: 1,900 kcal, 144 g protein (was 2,000 kcal, 150 g)".

## 4. Not changed

Named, not changed:

- A profile weight changed in Edit Profile before this version has no weigh-in. An older reading of the scale can then replace it once; every account is a test account.
- After a start without a network the import can store a weigh-in for a day that another phone has filled meanwhile; one weigh-in a day, the last push counts, as for every weigh-in.
- A restore that ends without a network error but loses some other part sends no signal; the reading is then taken at the next start.
- The health app belongs to the phone. Whoever is signed in there gets its reading, as before.

The rule of the forecast (`forecastWeightKg`: the last weigh-in up to 27 days old, else the profile), for data from before. Old repeated rows of the import stay: nobody can tell them from real ones, and every account is a test account. Onboarding writes both already.

## 5. Tests

`imported_weigh_in_behavioral_test.dart`: a reading of five days ago, once, with the profile; the day in India; an older one under a later weigh-in; a taken day; past the band; the wait for the restore, with another phone's row and profile arriving in it; a restore that lost the weigh-ins; a start without a network; no profile; refused values; a weigh-in typed meanwhile; a later reading of the same day; two readings that wait; the next account on the phone; a profile that cannot be written; the badge; the newest reading of a list. `imported_weigh_in_shown_test.dart`: what is read again and what is said. `edit_profile_target_impact_test.dart`: the real screen; a changed weight logs one weigh-in of today, an unrelated Save none, and an unrelated Save keeps a weight an import wrote meanwhile.

Breaks: the table in the diagnosis.
