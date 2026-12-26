# A template keeps what the cloud does not hold (OI-771)

Execution mode: inline. App code only: no Edge Function, no migration. Kill switch: `configBox['disable_template_keeps_held']`, for the two restores (their old mapping stays reachable, word for word); the Builder and the day taken off have none.

## 1. What is wrong

The app sends the cloud an exercise's name, order, sets, reps and type. It stopped sending the rest with migration 067, which should have taken the other columns away; on the live database they are still there, empty (OI-732). `_restoreWorkoutTemplates` and `_restoreScheduledWorkouts` run at every start and wrote exactly that over what stands on the phone:

- **The rest between sets.** The running workout then takes 60 seconds. The library says 90 for a bench press, 45 for a lateral raise.
- **A day planned with a template.** A swap or a superset made for that day was undone at the next start; so was the warm-up's knowledge of category and equipment.
- **The template's days of the week** (`assigned_days`). Opened after a restart, the Builder shows none; saving a new name then takes the template off the whole calendar.

A second fault next to it, in the Builder: a save takes the template off every coming day and puts it back on its days of the week only. A date planned one by one (SCHEDULE) was lost at every edit.

## 2. The change

1. **The template** (`_restoreWorkoutTemplates`): the row on the phone is the base, the cloud's fields go over it. Of an exercise the cloud's four win, the rest stays (`templateExercisesFromCloud`, matched by name). Where nothing stands (a new phone) the rest, category, type and equipment come from the exercise itself: the user's own, then the library's, then the community's (the order of the swap picker).
2. **The planned day** (`_restoreScheduledWorkouts`): the day's own list stays while the template is the one it was. `template_mark` on the day remembers what the cloud's template said; another text means it was changed on another phone, and the day takes it (keeping the rest of what is the same). The day gets the mark when it is planned (`assignTemplateToDate`, from the phone's own rows, by the same function the push uses), so a change made on another phone right after is seen. A template that arrives without a single exercise is one that another phone is just sending: what is held stays. A completed day stays as it was done. While a workout change of this phone is not sent, the day stays and gets no mark.
3. **The Builder**: `assigned_days` is stored also when empty; every date from today to the plan's end that holds the template is planned again with the new content, unless it lies on a day of the week that was taken away (`TemplateService.datesForSave`, which now also holds the four weeks the screen worked out itself). The line under a save that no picked day could be planned counts the picked days only, not a single date planned beside them.
4. **A day taken off** (`unscheduleTemplateFromDate`) becomes a rest day when nothing stood there before. The row was deleted, the cloud kept the day, and the next start brought the template back.

## 3. Looked at and left

- Sending the rest time to the cloud again. The live column stands against the migration record (OI-732 decides whether it stays), a database built from the migrations does not have it, and a superset has no column. Without it a new phone has the exercise's own rest; the Builder has no field to change it; the swap of one day already travels with the week rows (OI-530).
- A day without a mark (planned before this version) keeps its list and takes the mark. A template changed on another phone in exactly that time reaches the day with its next change.
- The mark and the filled fields stand on the day row, so they travel with the week rows: the first start of this version sends each week that holds a template day, and each template that had a field filled, once more, then nothing.
- A save in the Builder writes the days it keeps over in place; only those it no longer has are taken off. A day of the template that the coach moved or dropped stays as the coach left it, unless its day of the week is picked anew.
- A template deleted on another phone is taken off the calendar after the last row of a reload. The two restores run beside each other at a sign-in, so in that one second a change to another template may wait for the next start.
- An exercise without a number of sets, or one the cloud refuses, reads differently in the phone's mark and the cloud's: the day is built from the cloud once, then the two are equal. The Builder always writes sets.
- A day planned from a template whose rest was already lost holds a written 60 and keeps it until it is planned again; nobody can tell it from a chosen 60. A day that came through a restore holds none and gets the exercise's own.

## 4. Tests

`test/sync/template_day_survives_a_restart_test.dart` runs the real restore over real boxes; `test/train/template_builder_single_dates_test.dart` saves in the real Builder. The breaks are in the diagnosis.
