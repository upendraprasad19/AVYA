---
branch: template-rest
date: 2026-12-26
plan: docs/plans/template-rest.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/57ff07b86-review.md
---

# Plan-review record: a template keeps what the cloud does not hold

**Ground truth.** Read at 5bba203d4: migration 067 and the live columns, both restores and the pushes beside them, every reader of a day's exercises that asks for the rest, the Builder's save, `cleanSyncTemplateSchedule`, the unsent-push marker. Seen in a local web build with a new account.

## Round 1 (2026-12-26, a context-blind seat on b7482f3af): needs-changes, 3 P2, 6 P3

| Finding | Answer |
|---|---|
| 1 (P2): an own exercise has fields that stay empty, so each of its days searched the whole library at every start (6 ms each, measured) | Right. One lookup per restore, each name once. |
| 2 (P2): every day planned here had no mark, so a change made on another phone right after was taken for seen | Right. The day gets the mark when it is planned, from the phone's own rows through the function the push uses. |
| 3 (P2): six breaks no test saw | Each has a test, but the last: the line under a save counts refused days first, so the added condition could never decide anything. It is taken out. |
| 4 (P3): a template that arrives without exercises empties the phone's | Right: another phone sends the name first and the exercises after. What is held stays, and the day gets no mark. |
| 5 (P3): the mark and the filled fields go to the cloud | Right, and said now, with the one time every week and template is sent again. |
| 6 (P3): a day with a written 60 keeps it | Right, and said now. |
| 7 (P3): a day taken off the calendar comes back at the next start, because the cloud never hears of it | Right, and repaired here, not filed: the day becomes a rest day, which is sent. |
| 8 (P3): the switch covers the restores only | Said in the plan and the rule row. |
| 9 (P3): statements and register ranges | Corrected; `template_mark` stands in the register entry of the templates. |

## Round 2 (2026-12-27, a context-blind seat on a60a132f9): converged, 7 P3

| Finding | Answer |
|---|---|
| 1: the line that no picked day could be planned stays away when a single date was planned beside them | Right. The screen counts the picked days apart. |
| 2: no test asks for the rest day's `day_of_week` | It does now. |
| 3: no test protects a day that was moved away | It does now. |
| 4: no test says which of two rows of one name wins | It does now: the first. |
| 5: the lookup asks the library before the user's own exercise, the swap picker the other way round; an exercise without a name could find an own one without a name | Right, both. One order now: own, library, community; no name finds nothing. |
| 6: three statements wider than the code, and `sync.md` silent on what the restore keeps | Corrected. |
| 7: three edges (a rest day for a moment during a save; an exercise without sets; one the cloud refuses) | Said in the plan, §3. The first is gone since the code review: a save writes the day over in place. |
