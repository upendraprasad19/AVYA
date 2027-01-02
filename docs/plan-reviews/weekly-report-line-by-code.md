---
branch: weekly-report-line-by-code
date: 2026-12-26
plan: docs/plans/weekly-report-line-by-code.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/fbf68c77c-review.md
---

# Plan-review record: the code writes the weekly report's line about the week before

**Ground truth.** Four live reports of 2026-12-25 read word by word; the function, its tests and the app's screen read at 97b7b1752.

## Round 1 (2026-12-26, context-blind seat, on the first draft c4a54e02d)

Verdict needs-changes: P0 0, P1 0, P2 5, P3 8. Every point was checked against the code before it was answered.

| # | Point | Answer |
|---|---|---|
| P2-1 | Correcting the date inside the model's first line can swallow a promotion or leave signs behind | Taken in its second form: the code writes the whole headline, the model is asked for none. A first line of the model goes only when every word of it is a word of a headline; anything else stays whole |
| P2-2 | The place is a search for the word "nutrition", six shapes land oddly | Taken: no search. The line stands at the end |
| P2-3 | The words: which 7 days, "completed", an average that reads like a target, "complete days", a reproach inside the verdict | Taken: the line names its dates and says "completed", "on average", "full days"; it stands apart from the verdict. That it also stands after a worse week is on purpose and in the plan |
| P2-4 | Three conditions had no test | Two are gone with the search; the clock is now `briefHeadline(now)` with tests on both sides of midnight; the check for text moved into the tested function. 28 breaks, all red |
| P2-5 | Documents: the checklist of the switch-on plan, the ledger, `ai.md`, F3, the diagnosis | Corrected. The rule row in `supabase/functions/CLAUDE.md` was left for later in this round; round 2 (F1) was right that it must not be, and it is corrected in this branch |
| P3-1 | Second clock reading, zone of the machine | Taken: one clock reading, zone named |
| P3-2 | "Sunday brief" on every day | Kept, in the plan |
| P3-3 | An answer of spaces becomes a report | Taken, and further: such an answer is an empty one, so nothing is stored or used up. For a JSON answer with an empty summary that was true only after round 2 (F4) |
| P3-4 | Mixed line ends | Taken |
| P3-5, P3-6 | A summary with spaces around it; signs like `$&` | Nothing to change; tested |
| P3-7 | Tier in the record | `platform` is the tier the path has in `docs/blast_radius.yaml`; "L" is the size class of the work. Both are right |
| P3-8 | The file's header names an older plan | Taken |

## Round 2 (2026-12-26, a new context-blind seat, with the finished diff at a699f35cc)

Verdict needs-changes: P0 0, P1 0, P2 1, P3 9; "no third round is needed" once they are answered.

| # | Point | Answer |
|---|---|---|
| F1 (P2) | The rule row `weekly_report_week_before` still told of two additions and a rule sentence | Corrected here. The branch that moves the row takes these words over when the two meet |
| F2 | A first line of headline words alone loses real words ("3 of 4") | Taken, a little wider than proposed: a line goes when one of its words is the brief's name, a day or a month. Then "26 December 2026" under "Sunday brief" goes too, and "3 of 4" stays |
| F3 | Line ends other than the usual two hide a headline | Taken: five kinds, each with a test |
| F4 | An answer of only a headline, or a JSON answer with an empty summary, is stored and uses up the free report; a refusal looks like a report | The first two taken: the handler sends the same "please try again" and stores nothing. The refusal is accepted: only another call to a model could tell it from a report, and it was stored before too |
| F5 | The list of the format began with an item that asks for nothing | Taken: the sentence stands above the list |
| F6 | "No earlier week" beside a line about the earlier week | Taken: "of sets" stays |
| F7 | The date's form hangs on the server's locale data | Taken: own names for days and months, compared with the calendar over 400 days |
| F8 | "Seven first lines" were eight | Corrected with the new counts |
| F9 | The live check leaves things out | Taken in the plan, section 5 |
| F10 | "Full days" in the line, "complete days" in the model's data | Accepted: "full days" is the word the app shows, and the model's own words are not the app's |

From its result lines: a test now ties the printed dates to the days that are counted. The breaks were made again on the new code: 48, all caught, one of them only after a new test (a word that ends like a month).

## Code review (2026-12-26, at fbf68c77c)

P0 0, P1 0, P2 0, P3 7; every point with its answer in `docs/reviews/fbf68c77c-review.md`.
