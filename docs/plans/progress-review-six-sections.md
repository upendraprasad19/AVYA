# Progress Review: six sections (OI-793)

Tier L (Edge Function). Execution mode: inline, one worktree, branch `progress-review-six`. One web build. The deploy of `progress-review` needs the founder's own yes. No schema change, no AI call.

## 1. What the founder decided (2026-12-31)
- The review of today stays on top as the summary. Under it six sections: 1 training, 2 strength, 3 muscle balance, 4 body, 5 food, 6 what to do next.
- Our own fixed sentences. A section without data says what is missing.
- A safety flag hides weight, goal and food. One review ever for a free user, then PRO, one a month.

## 2. How it works today (read in the code)
- The phone collects facts (`reviewMaterial`), the server checks them (`contract.ts` `parseRequest`), writes the sentences (`compose.ts`), stores the review once per period (`index.ts`, `ignoreDuplicates`), and the phone draws what is stored (`ReviewDocView`). A stored review can never be changed.
- Old app + new key: `ReviewDoc.of` reads known keys only, so a new top-level key is invisible to it. New app + old server: `hasExactly` answers `bad_request` to an extra key. So the server goes live first.
- A finding with a bad value keeps the whole review from being stored. The body limit is 10,000 characters, the stored review's 20,000 bytes (migration 221).

## 3. Design
**D1. Stored, not live.** The sections are part of the stored review: a review of January still says January's numbers in March.

**D2. `contract_version` stays 1.** The request gets one OPTIONAL key `sections`; the review gets `sections`. An app without it gets the review of today. A bump would refuse every app that is out.

**D3. Shape.** Request: `sections: [{code, values}]`, a flat list, at most 40. Each code belongs to one section in `SECTION_CATALOGUE` (`sections.ts`, new). Review: `sections: [{id, lines: [{code, text, values}]}]`, always in the order of section 1, the ids `training`, `strength`, `muscles`, `body`, `food`, `next`. The server adds the "what is missing" line for a section of which nothing came. The lines have the shape `since` has today, so `reviewSentence` fills them.

**D4. A bad section line never costs the review.** It is left out and counted (`dropped_sections` in the log), and the review is stored. Reason: the findings carry the summary and keep their strict rule; one odd tape value must not block the review of a lifetime. An unknown section code is left out the same way, so a newer app does not fail on an older server that knows `sections`.

**D5. Each section says its own days; nothing claims one window for all.**
- Training: the 56 days before today. ALL its lines come from ONE walk, `getDayOfWeekCompletionStats(weeks: 8).days`, which never holds today, so the best week can never show more than the total. It is the walk of `getWorkoutAdherence`; today's workout is not in it yet.
- Strength: the rule of the Captain's Log (56 days, today included): the same two sets the Log shows.
- Muscles and food: the 28 days before today. Body: weigh-ins of the last 56 days; tape and photos carry their own days.

**D6. No second rule.** Every number comes from the app's one function:

| Section | Line (code) | Source |
|---|---|---|
| training | done of planned (`train_done`) | completed and all days of the walk in D5. The coach states the same rule over other windows; the line says "in the last eight weeks", and the row in `coach-one-rule.md` says so |
| training | best week (`train_best_week`): its Monday, done, planned | the same days, grouped by `weekMondayIstDate`. Most done; a tie goes to the higher share, then the later week. Only with two weeks or more |
| training | the day missed most (`train_missed_day`): weekday, missed, planned | the coach's own pick: `PatternDetector.dayOfWeekInsight`, its pure choice split out as `singledOutWeekday(...)` and used by both. No pick: no line |
| strength | one line per lift (`strength_lift`): name, before, now, record, record day | `liftsProgress` for `early` / `late`; `loadAllExercisePRs` for the record. Usable lifts that are compound (`isCompoundByExactName`), in the order `liftProgressEntry` has (its sort split out and shared), at most 8. The two are joined by `exerciseNameKey`. No record found: the line without it (`strength_lift` with the record optional) |
| muscles | one line (`muscle_sets`): each group with sets done and sets planned a week | new, D8 |
| body | weight before and now (`body_weight`), with both days | `weightChangeOver` over the weigh-ins of the last 56 days ONLY: an older one is never the start. Two weigh-ins at least 14 days apart. A loss faster than `kTrendMaxSharePerWeek` over those days: no line, as the Log prints no rate for it |
| body | body fat (`body_fat`): percent, day, source | profile + `bodyFatSourceOf`. ONE value: the phone keeps no history, and figures of two sources are not comparable. Unknown source, or older than 56 days: no line |
| body | tape (`body_tape`): site, first, latest, first day | `latestBySiteOf` / `firstBySiteOf`, sites with two days, at most 5 |
| body | photos (`body_photos`): two photo ids and days | `thenVsNowPair` over the photo index without chosen ids: the first and the latest photo of all, D9 |
| food | calories (`food_kcal`): average, days, target | `averageOf(calories)` over `recentDays`, the 28 days the food findings and the safety flag use; target and bars D10 |
| food | protein (`food_protein`): the same | `averageOf(protein)` |
| food | weekday and weekend (`food_weekend`) | `weekdayWeekend`, over the same days, with its screen's bar `kPatternMinDays` on both sides (the constant moves from the widget to `nutrition_history.dart`) |
| next | up to three steps with the reason | server, D7 |

**D7. What to do next** is written by the server from what the review already says: a step and its reason, at most three, in this order: the `next` sentences of the watch-outs; the missed day ("Move your {{weekday}} workout to a day that suits you better."); the muscle group furthest behind its plan (D8); the `next` sentences of the wins. The reason is the text of the line it comes from. With `sections` in the review the app does not draw today's NEXT FOUR WEEKS card: the same steps would stand there twice. `next_four_weeks` stays in the stored review for older apps. The open diet suggestions (`ReviewCards`) stay as they are: they need the user's answer and are not stored.

**D8. Muscle balance (the one new number): sets done beside sets PLANNED, never beside a range.** `lib/features/train/services/muscle_week_sets.dart`, pure core plus one reader.
- Why not `weeklyBand`: it changes with the phase, a lighter phase and a hold week go below it on purpose, and a focus muscle may go to 25. Somebody who did all their plan asked would be told "below".
- Days: those of the walk in D5, the last 28. Planned: the sets of the plan rows' `exercises` on those days. Done: the logged sets of all workouts in the 28 days, also extra ones. Both by four, rounded to whole sets.
- Groups: `budgetGroupsOf` (`volume_step_reader.dart`, made public) for both sides: ten groups, no timed or cardio work, a squat is not counted for the glutes.
- A logged set is a logged set: the log keeps no warm-up mark (the write path was searched), and the plan's own count lets a warm-up on a planned row do that row (`doneOfPlanned`). The help line says "all sets you logged".
- `muscleDoneShort` (the suggestion about volume) reads stored sessions, slot by slot, over 35 days, to change the plan; it does not count extra or swapped lifts. This section says what was trained. Both rows stand in `coach-one-rule.md` with that difference. The step "furthest behind" needs done under two thirds of planned with four or more planned sets a week, and is left out for a group of which a volume suggestion is open: that card asks already.
- A row restored without its single sets counts by its stored set count, else not at all.
- Needs planned days in at least three of the four weeks, else the section says what is missing. A group with neither planned nor done sets is not named.
- Sentence: "Sets a week, done and planned: Chest 11 of 12, Calves 4 of 8." drawn as rows.

**D9. Photos.** The review stores the two ids and days, never a path or a picture. The app looks the ids up in the index of this phone and draws both with `progressPhotoBytesProvider`, side by side, as the then-and-now screen does. A photo that is deleted or not on this phone: a line says so, no other photo takes its place. Photos are drawn only for a review that is not reduced. The server takes an id only as a UUID.

**D10. Food: what was LOGGED, on full days.**
- Which days count: `countsFor`, as on the History screen, over the last 28 days. The unanswered low days of O3 concern the burn estimate only; a second rule here would make the review and the History screen disagree. The line says "On the {{days}} full days you logged", never "you eat".
- The target can change inside the window. The line gives the average of the targets in force on the SAME days (`JudgedDay.target`). Days without a target are in neither number. New pure function `averageWithTarget` next to `averageOf`; equal to it whenever every day has a target (tested).
- Bars: seven full days, AND the summary's own `logging_good`; with thin logging the section says what is missing. No line gives the gap as a number or calls it good or bad, and no step speaks of calories.
- Under the share of the least the app plans that `veryLowIntake` uses (`kLowIntakeShareOfFloor`), the calorie, protein and weekend lines are not made, also when the flag is not up.

**D11. Safety, both sides.** Reduced: only `training`, `strength`, `muscles` and `next` are left, by an ALLOW list on the server (`SECTIONS_WHEN_REDUCED`), so a section somebody adds later is hidden until it is allowed. The app sends only those codes when the phone has a flag, and draws only those when `reduced`. The steps of `next` are made after the cut, so none can speak of food. A reduced review is not stored, as today.

**D12. Off switch.** `DISABLE_REVIEW_SECTIONS` = `true`: the server ignores the key and takes `sections` out of every answer (as `since` has it). With the switch on, the key is still accepted. Default on: the review is written only on a tap, and the function is deployed on the founder's yes.

**D13. When a review opens** does not change (`reviewReady`): it is about the summary, and the sections say themselves what they lack. The subtitle of the row, "Your last four weeks, written up", becomes "Your last eight weeks, written up".

**D14. Size.** Request limit 10,000 becomes 20,000 characters. The largest possible review (every line at its limits, names of 60 characters in Devanagari) is measured in a test against 20,000 bytes; if it does not fit, the lifts go down from 8 until it does. Beside that a guard: a review over 19,000 bytes as Postgres writes it (`jsonb` adds spaces) is stored without its sections and counted, never answered with an error. A list of 24 reviews is then at most about 480 KB.

**D15. `since`** compares findings only and stays as it is.

**D16. Values the server takes** (each with a limit and a test): muscle group = one of the ten names; tape site = one of the five; body fat source = `photo`, `tape`, `typed`, percent 3 to 60; sets 0 to 100; weights as today; kcal 1 to 20,000, protein 1 to 1,000 g; a past day = real, at most ten years old, not after tomorrow; photo id = UUID; weekday 1 to 7; done never above planned in `train_done` and `train_best_week`. `sections` that is no list, or longer than 40, is treated as absent and counted. The counter is its own, never part of `Dropped`: that one keeps a review from being stored (`index.ts:188`).

**D17. New app, old server.** An old server answers `bad_request` to the extra key. The app then asks once more without `sections` and gets the review of today. So a roll back of the function breaks nothing. Nothing is spent by the refused request: it is refused before anything is read.

**D18. The one free review.** The sheet that asks for the yes also says how many of the six sections have something to say today ("4 of 6 sections have data today"), beside the parts it names already. The bar itself is the founder's and stays.

**D19. A phone that is not fully restored.** `ownLogsAreBack` guards the whole review; its parts (`kOwnLogsParts`) cover workouts, plan rows, sets, food and weigh-ins, NOT tape measurements, the photo index and the target history. For these three a line is made only from what is there, and an empty one says "on this phone" ("No tape measurements on this phone yet."). Without a target history the food lines give the average without a target. Plan rows that came back without `exercises` count as no planned day in D8, so the section says what is missing and shows no wrong share.

## 4. Screen
Below the summary, each section is a `WardCard` with its heading, in the order of section 1. Strength: one row per lift, name above, "before → now" and the record below. Muscles: three lines. Body: lines, then the two photos side by side with their days. Next: the step in normal text, the reason under it in dim text. A missing line is dim. Large text and a 320 px screen: no row may overflow. All words through `ProgressReviewCopy` / the server's catalogue; the psychology pass runs over them before the code review: no blame, no "you failed"; a break reads as days, not as failure. A user with bodyweight lifts only reads that this section follows lifts with weight, not that they log too little.

## 5. Files
- Server: `progress-review/sections.ts` (catalogue, cleaning, composing) + tests; `contract.ts` (optional key), `compose.ts`, `index.ts` (switch, limit), fixture `_shared/testdata/progress_review_contract.json` and `progress_review_requests.json`.
- App: `services/progress_review_sections.dart` (facts to codes, pure), `providers/progress_review_inputs_provider.dart`, `services/progress_review_{answer,text,findings}.dart`, `widgets/progress_review/review_sections_view.dart`, `muscle_week_sets.dart`, `nutrition_history.dart` (`averageWithTarget`), `pattern_detector.dart` and `captains_log.dart` (two splits without a change of behaviour).
- Documents: `docs/sot_registry.yaml`, `docs/architecture/coach-one-rule.md` rows, the two rule files, `docs/architecture/athlete-state.md`, `docs/naming_conventions.md`, `docs/plan-reviews/progress-review-six.md`, OI-793.

## 6. Tests (each new protection is broken once and must turn one red)
1. Server: every code, its limits, a bad line is left out and the review still stored, no `sections` key = today's review byte for byte, reduced shows only the allowed ones also when the app sent all, the off switch, the size and its guard, a bad section beside good findings is still stored, no digit in our sentences.
2. App: each source to its code with real writers (not hand-made maps), empty data = the missing line, day edges at 28, 29, 55, 56 and 57 days for each source, a workout done today, a hold week, a first weigh-in eight months old, a loss that has stopped, two logged meals a day, a lift name in other case and spacing, a week with moved, dropped, rest and pre-join days, a lighter phase, a focus muscle, a target change inside the window.
3. Both: the shared fixture (codes, values, sentences).
4. Old app: today's `ReviewDoc.of` reads a review with `sections`.
5. Screen: each section, each missing line, a deleted photo, large text at 320 px.
6. The coach's missed-day sentence and the Captain's Log lifts are unchanged (existing tests stay as they are).
7. Browser check on the local rig before the code review: a full user, a new user, a flagged user, a review stored before this change.

## 7. Order
Server and app in one branch; two plan reviews; build; CI; browser check; code review. Then the founder's yes, the server deploy, a live check, the merge (the web build). Roll back: the off switch, or the archived payload of the version before (D17: the new app works with it).

## 8. Review 1 (needs-changes: 4 P1, 6 P2, 7 P3), and what became of it
| Point | Answer |
|---|---|
| P1-1 the windows differ | D5: one walk for training, each section names its days; edge tests |
| P1-2 muscle sets against the wrong band | D8: beside the plan's own sets, no band |
| P1-3 food can mislead and hurt | D10: 28 days, full days named, two bars, no gap, no step |
| P1-4 an old weigh-in as the start, a fast loss | D6: only inside the window, no line for a fast loss |
| P2-1 size | D14: guard |
| P2-2 the one free review | D18 |
| P2-3 restore | D19 |
| P2-4 join of names, bodyweight only | D6, section 4 |
| P2-5 value rules | D16 |
| P2-6 old body fat, which photos | D6 |
| P3 constant in a widget, visibility, retry, hold week, documents | D6, D17, sections 5 and 6. `dayOfWeekInsight` stays as it is: its choice is split out |
