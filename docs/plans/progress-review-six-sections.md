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

**D5. One window: the last 56 days, up to yesterday for days that are judged.** It is the window lift progress has (`2 * kLiftHalfDays`), so "before" and "now" mean the same in every section. Muscle sets use the last 28 days (D8). Each section title says its days.

**D6. No second rule.** Every number comes from the app's one function:

| Section | Line (code) | Source |
|---|---|---|
| training | done of planned (`train_done`) | `WorkoutRepository.getWorkoutAdherence(days: 56)` (server twin `_shared/adherence.ts`, already pinned) |
| training | best week (`train_best_week`): its Monday, done, planned | the walk's own days: `getDayOfWeekCompletionStats(weeks: 8).days`, grouped by `weekMondayIstDate`. Most done; a tie goes to the higher share, then the later week. Only with two weeks or more |
| training | the day missed most (`train_missed_day`): weekday, missed, planned | the coach's own pick: `PatternDetector.dayOfWeekInsight`, its pure choice split out as `singledOutWeekday(...)` and used by both. No pick: no line |
| strength | one line per lift (`strength_lift`): name, before, now, record, record day | `liftsProgress` for `early` / `late`; `loadAllExercisePRs` for the record. Usable lifts that are compound (`isCompoundByExactName`), in the order `liftProgressEntry` has (its sort split out and shared), at most 8 |
| muscles | in range, below, above (`muscle_in`, `muscle_below`, `muscle_above`): groups with sets a week, and the range | new, D8 |
| body | weight before and now (`body_weight`) | `weightChangeOver(ins, from, to, keyLength: 10)`; the two weights are the ones it subtracts, their days stand in the line |
| body | body fat (`body_fat`): percent, day, source | profile + `bodyFatSourceOf`. ONE value: the phone keeps no history, and figures of two sources are not comparable. Unknown source: no line |
| body | tape (`body_tape`): site, first, latest, first day | `latestBySiteOf` / `firstBySiteOf`, sites with two days, at most 5 |
| body | photos (`body_photos`): two photo ids and days | `thenVsNowPair` over the photo index, D9 |
| food | calories (`food_kcal`): average, days, target | `averageOf(calories)` over the window's days; target D10 |
| food | protein (`food_protein`): the same | `averageOf(protein)` |
| food | weekday and weekend (`food_weekend`) | `weekdayWeekend`, with its screen's bar of `kPatternMinDays` on both sides |
| next | up to three steps with the reason | server, D7 |

**D7. What to do next** is written by the server from what the review already says: a step and its reason, at most three, in this order: the `next` sentences of the watch-outs; the missed day ("Move your {{weekday}} workout to a day that suits you better."); the muscle group furthest below its range; the `next` sentences of the wins. The reason is the text of the line it comes from. With `sections` in the review the app does not draw today's NEXT FOUR WEEKS card: the same steps would stand there twice. `next_four_weeks` stays in the stored review for older apps. The open diet suggestions (`ReviewCards`) stay as they are: they need the user's answer and are not stored.

**D8. Muscle balance (the one new number).** `lib/features/train/services/muscle_week_sets.dart`, pure core plus one reader.
- Logged sets of the last 28 days, up to yesterday, divided by four. The groups an exercise counts for: `budgetGroupsOf` (`volume_step_reader.dart`), the rule the volume suggestion has: ten groups, no timed or cardio work, a squat is not counted for the glutes.
- The range: `SessionBudget.weeklyBand(planGoal, effectiveLevel)`, resolved as `volumeStepCandidateProvider` does, for the CURRENT phase. In a lighter phase (archetype `deload`) the plan itself goes to the bottom of the range, so no group is called above or below: the line gives the sets only (`muscle_light`).
- Needs the first logged workout at least 28 days ago and sessions in at least three of the four weeks. Otherwise the section says what is missing.
- A row restored without its single sets counts by `sets_completed` when that is stored, else not at all.
- Sentence: "Below your range of {{bottom}} to {{top}} sets a week: Calves (4), Biceps (6)." A group with no set is in it as 0. The word is "your plan's range", never "optimal".

**D9. Photos.** The review stores the two ids and days, never a path or a picture. The app looks the ids up in the index of this phone and draws both with `progressPhotoBytesProvider`, side by side, as the then-and-now screen does. A photo that is deleted or not on this phone: a line says so, no other photo takes its place. Photos are drawn only for a review that is not reduced. The server takes an id only as a UUID.

**D10. The target beside an average.** The target can change inside the window. The line gives the average of the targets that were in force on the SAME days the average is made of (`JudgedDay.target`), so both numbers speak of the same days. Days without a target are in neither. New pure function `averageWithTarget` next to `averageOf`, used here only; the History screen's `avg` is unchanged and equal to it whenever every day has a target (tested).
- Which days count: `countsFor`, as on the History screen. The unanswered low days of O3 concern the burn estimate only; a second day rule here would make the review and the History screen disagree.
- At least 7 full days, else the section says what is missing.

**D11. Safety, both sides.** Reduced: only `training`, `strength`, `muscles` and `next` are left, by an ALLOW list on the server (`SECTIONS_WHEN_REDUCED`), so a section somebody adds later is hidden until it is allowed. The app sends only those codes when the phone has a flag, and draws only those when `reduced`. The steps of `next` are made after the cut, so none can speak of food. A reduced review is not stored, as today.

**D12. Off switch.** `DISABLE_REVIEW_SECTIONS` = `true`: the server ignores the key and takes `sections` out of every answer (as `since` has it). Default on: the review is written only on a tap, and the function is deployed on the founder's yes.

**D13. When a review opens** does not change (`reviewReady`): it is about the summary, and the sections say themselves what they lack. The subtitle of the row, "Your last four weeks, written up", becomes "Your last eight weeks, written up".

**D14. Size.** Request limit 10,000 becomes 20,000 characters. The largest possible review (every line at its limits, names of 60 characters in Devanagari) is measured in a test against 20,000 bytes; if it does not fit, the lifts go down from 8 until it does.

**D15. `since`** compares findings only and stays as it is.

## 4. Screen
Below the summary, each section is a `WardCard` with its heading, in the order of section 1. Strength: one row per lift, name above, "before → now" and the record below. Muscles: three lines. Body: lines, then the two photos side by side with their days. Next: the step in normal text, the reason under it in dim text. A missing line is dim. Large text and a 320 px screen: no row may overflow. All words through `ProgressReviewCopy` / the server's catalogue; the psychology pass runs over them before the code review: no blame, no "you failed".

## 5. Files
- Server: `progress-review/sections.ts` (catalogue, cleaning, composing) + tests; `contract.ts` (optional key), `compose.ts`, `index.ts` (switch, limit), fixture `_shared/testdata/progress_review_contract.json` and `progress_review_requests.json`.
- App: `services/progress_review_sections.dart` (facts to codes, pure), `providers/progress_review_inputs_provider.dart`, `services/progress_review_{answer,text,findings}.dart`, `widgets/progress_review/review_sections_view.dart`, `muscle_week_sets.dart`, `nutrition_history.dart` (`averageWithTarget`), `pattern_detector.dart` and `captains_log.dart` (two splits without a change of behaviour).
- Documents: `docs/sot_registry.yaml`, `docs/architecture/coach-one-rule.md` rows, the two rule files, `docs/architecture/athlete-state.md`, OI-793.

## 6. Tests (each new protection is broken once and must turn one red)
1. Server: every code, its limits, a bad line is left out and the review still stored, no `sections` key = today's review byte for byte, reduced shows only the allowed ones also when the app sent all, the off switch, the size.
2. App: each source to its code with real writers (not hand-made maps), empty data = the missing line, day edges at 55, 56 and 57 days, a week with moved, dropped, rest and pre-join days, a lighter phase, a target change inside the window.
3. Both: the shared fixture (codes, values, sentences).
4. Old app: today's `ReviewDoc.of` reads a review with `sections`.
5. Screen: each section, each missing line, a deleted photo, large text at 320 px.
6. The coach's missed-day sentence and the Captain's Log lifts are unchanged (existing tests stay as they are).
7. Browser check on the local rig before the code review: a full user, a new user, a flagged user, a review stored before this change.

## 7. Order
Server and app in one branch; two plan reviews; build; CI; browser check; code review. Then the founder's yes, the server deploy, a live check, the merge (the web build). Roll back: the archived payload of the version before; the new app then gets `bad_request`, so the web goes back too, or the off switch is used instead, which needs no roll back.
