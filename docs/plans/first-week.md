# The first week of a new user (OI-769)

Execution mode: inline. App code only: no Edge Function, no migration. No kill switch: rows are written differently only for an account that finishes its onboarding, in its first four weeks. What reads them changes for everybody: the count of past phases, the words on Home and Train.

## 1. What is wrong

`completeOnboarding` asks `resolveStartDate` for the plan's start. The one choice a screen of the app leads to is `this_monday` (the old chat onboarding, kept for a rollback, still knows two others), and it answered with the Monday of the current week. `generateAndSchedule` then wrote an ordinary workout on every training day from there on, also on days before the account existed.

- Joined on Saturday 26 December, three days a week: Monday, Wednesday and Friday stand red as missed on Home and Train. The completion rate of the phase begins at 0 of 3.
- The next session is Monday, in week 2 of the plan. Week 1 is the light one (Baseline): a beginner starts with the harder week.
- Home says "Rest day! You have earned it! 🎉" to somebody who has done nothing yet, and does not say when it starts.

The "Joined later" row (`reason: 'pre_onboarding'`, 2026-05-01) was made for this, but only in the re-generation path (`generateAndScheduleFromDate`), which a new user does not go through.

## 2. The change

1. **Where the plan starts** (`WorkoutScheduleReadService.firstPlanStart`): this week's Monday while a training day of the pattern is left in the week, today included; else next Monday. With three days a week (Mon, Wed, Fri) that moves the plan for a sign-up on Saturday or Sunday, with four to six days (they train on Saturday) for one on Sunday.
2. **The days before the sign-up** (`generateAndSchedule(joinedOn:)`): the "Joined later" row, built in one place for both writers. A session keeps its weekday: who joins on Wednesday starts with the week's second session, on the same weekday as in every later week, and as a re-generation in the middle of a week leaves it.
3. **Before a plan that starts next Monday no row is written.** Every reader takes a row before `plan_start_date` for a past phase.
4. **Week 3 stands in** where a repeated phase or the variety list asks week 1 for a session of a day before the sign-up (weeks 1 and 3 have the same exercises). A session of week 1 that was moved or replaced has no stand-in, as before.
5. **Home**: `nextPlannedSession` finds the next session. The rest card says "NEXT · MON · FULL BODY A". The sentence above it is "Your first workout is on Monday: Full Body A." before the first workout, and after it "Rest day! You have earned it! 🎉 Next: Full Body A, on Monday."

6. **A plan that begins later** (`CurrentPlanData.startsLater`): Train offers no START for Monday's session on Saturday; its card says when it begins. A session put on that Saturday by hand (template, coach) is shown, by its date, as in a hold week.
7. **Training before the plan begins is no finished phase**: `pastPhaseBlocks` answers none when nothing lies more than seven days before the plan's start. Without this the reconciler would raise the phase to 2 for good. Rows that came back from the cloud carry no phase and are counted in windows of 28 days; the count begins on the Monday of the first plan, not on a workout of the weekend before it, else a finished phase would count twice.
8. **A sign-up that failed after its plan was written and is tried again later**, in the same week or weeks after: the first try's days before the new start become "Joined later" days, and days that are all of that kind are no finished phase. A trained day and a day of a template stay.
9. **A second phone** (`PlanIntegrityReconciler.mergeScheduleEntry`): the sign-in there writes the plan anew and does not know the joining day, so it has sessions on the days before it. The "Joined later" day from the cloud takes their place; a trained, swapped or template day stays.

Later phases (`autoGenerateNextPhaseIfNeeded`, the graduation) pass no `joinedOn` and are written as before; the founder's rule for a gap stands (its days show as missed).

## 3. What a user sees

- **Day 1, Saturday:** an empty week, "Your first workout is on Monday: Full Body A." on Home, "NEXT · MON · FULL BODY A" on Train.
- **Day 1, Wednesday:** Monday and Tuesday faint as "Joined later", today's workout to start.
- **Week 1:** the plan's light week, whole or from the day they joined. Who joins on its last training day has one session in it.
- **Week 4:** the phase ends four full weeks after its start; a weekend joiner's a week later than before.
- Free and PRO alike.

## 4. Looked at and left

- Letting somebody who joins on a Saturday train the same day. The coach, a template and the day swap can do it; a first session on a day of the user's choice is a question for the founder, not part of a repair.
- `phase_started_at` is the plan's start, as before, so for a weekend joiner it lies up to two days ahead. Its readers: the re-generation after a lost plan (it needs exactly this Monday), the coach's `phase_started_on` (from the plan's start), the cloud column.
- `_autoGeneratePlan` (Train without any plan) and the re-generation at a sign-in name no joining day, because no field holds it. The days before a sign-up come right with the restore that follows (item 9); without a network they show as missed until it runs.

- The coach's snapshot says week 1 at the weekend before the plan begins; it sees the coming days with their dates.
- A phone far from IST: Home's today is the phone's, the plan's days are IST, as everywhere in the app.

## 5. Tests

`test/contracts/first_week_of_a_new_user_behavioral_test.dart` (real library, real boxes, the clock of a week in July 2032, a second phone), `test/contracts/ai_insight_follows_today_row_test.dart`, `test/widgets/today_workout_card_next_session_test.dart`. The breaks are in the diagnosis.
