---
branch: weekly-report-line-by-code
date: 2026-12-26
plan: docs/plans/weekly-report-line-by-code.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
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
| P2-5 | Documents: the checklist of the switch-on plan, the ledger, `ai.md`, F3, the diagnosis | Corrected. The rule row in `supabase/functions` is corrected when the branch that moves it (`last-rules-by-topic`) is merged |
| P3-1 | Second clock reading, zone of the machine | Taken: one clock reading, zone named |
| P3-2 | "Sunday brief" on every day | Kept, in the plan |
| P3-3 | An answer of spaces becomes a report | Taken, and further: such an answer is an empty one, so nothing is stored or used up |
| P3-4 | Mixed line ends | Taken |
| P3-5, P3-6 | A summary with spaces around it; signs like `$&` | Nothing to change; tested |
| P3-7 | Tier in the record | `platform` is the tier the path has in `docs/blast_radius.yaml`; "L" is the size class of the work. Both are right |
| P3-8 | The file's header names an older plan | Taken |
