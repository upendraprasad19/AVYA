# AS6b-3: the weekly report knows the 7 days before (dark)

Date: 2026-12-24 (v4, after three independent reviews; the third read the draft code too). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6b, decision 29 ("the weekly report compared with earlier weeks"). OI-738. Tier `platform`. One Edge Function changes (`weekly-report`); its deploy waits for the founder's own go. No migration, no app change.

**One sentence.** Two lines the report already gives the model, planned sessions and average protein, also hold the same number for the 7 days before.

## What exists (read 2026-12-24)
- PRO: a report is made on the first opening of Reports each IST day; free: one for life, by a tap. It covers the 7 IST dates ending today, so it rolls every day; "Sunday brief" is its name only.
- `- Planned sessions completed: 4 of 4` is `workoutAdherence` over those dates; today counts only once it is done. `- Average daily protein over complete days: 102g (today's target: 130g)` is over complete days, never today.
- Two reads feed them: `readAdherenceInputs(from, today, 7)` and `nutrition_logs` from the window's first date. Both rules take only the dates they are asked about out of what was read (`workoutAdherence` walks from..today, `nutritionDays` from..to), so more days in the answer change nothing.
- The Reports screen draws "This Week" and "Last Week" as Monday-to-Sunday days trained; Nutrition History compares months of protein, from 3 full days in both.

## D1. The two numbers
- **Sessions**: `workoutAdherence(rows, anchor, first of 14 dates, today)` minus `workoutAdherence(rows, anchor, first of 7 dates, today)`, planned and completed. The rule is a sum over days, so this is the earlier window counted by the same rule. (Its fourth argument is today, not an end date; asking it for the earlier window directly would drop a session missed on that window's last day.)
  Printed only when: at least one of them was done (a break or an illness is never "up from 0"), this window has a planned one, and the user's first day is not after the first of the 14 dates (half a first week says nothing).
- **Protein**: `nutritionWindow` over the earlier dates. Printed only with 3 or more complete days in both windows, the app's own minimum.
Not compared: sets and days trained (today is half done, so "down" would be the usual answer until the evening, and the screen beside it counts days trained by Monday weeks); calories (a lower number is not good news for someone under 18 or underweight, whom this function cannot see); weight (has its line).
With today not done yet, this window has at most 6 days that count and the earlier one 7: "3 of 3 (the 7 days before: 4 of 4)". Both halves show what they are out of.

## D2. The text
> - Planned sessions completed: 4 of 4 (the 7 days before: 3 of 4)
> - Average daily protein over complete days: 102g (today's target: 130g) (the 7 days before: 96g over 5 complete days)
and, only when one of the two is there, one line under HARD RULES:
> - "The 7 days before" are the 7 days BEFORE the 7 days this report covers. Call them that; "last week" in this report is the report's own 7 days. Give that number beside the report's own and do not judge the difference; the difference is not a risk factor.
Everything else in both prompts stays. The format's Sessions line already says "the Planned sessions completed line, as written".

## D3. The reads
With the switch on, the two reads ask for 14 dates instead of 7: `weekReads(now, on)`, one place. The same number of requests, the same limits, the same failure: unavailable means both halves are.

## D4. Switch
`WEEK_BEFORE_ON = false` in `week_before.ts` and the kill switch `DISABLE_WEEKLY_REPORT_COMPARISON` exactly "true": the design's form. Off: `weekReads` gives today's values, both additions are the empty string: the prompt and the requests are today's. The nutrition block is compared as a value; the prompt's two places are source pins, because the handler builds it inline (review 3D compared the whole span: byte for byte the same). Turning it on is a commit with its own two reviews and a deploy.

## Rule 25
Both numbers come from the ports the report already uses. The subtraction has no counterpart in the app and states no new rule: a Deno test shows that it equals a day-by-day count. `coach-one-rule.md` gets two rows: the planned sessions of the 7 days before (`test:`, that Deno test) and the 3 complete days a protein comparison needs (`own:`: the app compares no weeks; its month arrow asks for 3 days and a difference of 5 g, which a line that judges nothing does not need).

## What a user sees
Nothing until the switch. Then: PRO, from their third week, in each day's report. A free user only if they keep their one report until then; most do not.

## Limits
If a stored week of the plan is missing in the cloud, its days are not counted, for the earlier window as for this one today: "1 of 1" is then possible for a user who had 3 planned. The manual's line for questions about earlier months ("coming in the next release") is about chat; the report has no question to answer. Both are read again with the real model before the switch.

## Files
New: `weekly-report/week_before.ts` + `week_before_test.ts`. Changed: `weekly-report/index.ts`, `nutrition_block.ts` (one optional argument). Pins: `week_facts_test.ts` (the adherence read's literal 7 and first date become `reads.days`, `reads.from`), `week_rows_test.ts` (two literal `.gte("date", sevenDaysAgoStr)`; one becomes `reads.from`). The rule's sentence stands in `index.ts`, the file `server_text_snapshot_paths_test.dart` reads. Docs: `ai.md`, `coach-one-rule.md`, functions `CLAUDE.md`, `ship_dark_pending_review.yaml`, SECRET_INVENTORY, naming, the sot_registry's line ranges of `weekly-report/index.ts`, the design's AS6b row; the plan-review record and the code review of tier `platform`.

## Tests (each mutated once)
- Sessions: over 400 seeded fortnights of plan days (due, done, moved, rest, held, vetoed in the cloud) the subtraction equals the count of the seven days one by one; a session missed on the last day of the earlier window; today open and today done; nothing done; this window with none planned; the anchor on the first of the 14 dates and one day later; either count unavailable.
- Protein: 3 and 2 complete days in each window; a partial day; the profile read failed; the rows of the earlier days change no line of this window's block.
- The switch: constant off; on; on with the kill switch; the two read values in each.
- Source pins on comment-free `index.ts`: both reads take `reads.from`; the two additions, the first after the fold's catch; the whole rule sentence, only with one of them.
- A brief to the model for each of the three shapes is part of the switch-on review, not of this landing.

## Review log
v1 (seat 3A): changes needed (the wrong fourth argument, today unfinished, a second "days trained", the switch, calories). v2 (seat 3C): changes needed: the instruction builder, the block with three shapes and the extraction of the prompt were more than the two numbers need. v3 prints them in the lines that exist and widens the reads instead of adding some.
v3 with the draft code (seat 3D): 0 P0, 0 P1, 2 P2, 6 P3, all taken: the sentence says which window is which and that the DIFFERENCE is no risk factor; the two rows of rule 25; the whole sentence pinned; the comparison computed after the fold. The seat ran 17 mutants, 15 red; the two that lived were in that sentence.
