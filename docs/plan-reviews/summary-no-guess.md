---
branch: summary-no-guess
date: 2026-12-27
plan: docs/plans/summary-no-guess.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/9e035ed4d2a8-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-27-hermes-summary-no-guess.md
---

# Plan-review record: no injury out of a leftover note (OI-764)

**Ground truth.** Read at c87c2d395: the instruction, the 12 live summaries of 2026-12-27 and their earlier summaries, the way the coach reads a summary (fenced, as data).

## Round 1 (2026-12-27, a context-blind seat on the staged draft 8911323733ed): needs-changes, 1 P1, 2 P2, 3 P3

Answers 1 to 3 speak of a draft that round 2 threw away with its cases; they are kept as history.

| Finding | Answer |
|---|---|
| 1 (P1): "where one stands alone" can cost a true injury that has a note about the same part beside it; no case | Right. The sentence is new and says when an injury counts. The proposed wording ("add no injury that the earlier summary does not name") would have shut out an injury the user names in the new messages; ours names both. A case for the same part. |
| 2 (P2): "or from the coach's advice" can push out an injury named only inside an advice | Right, gone. Two cases: an advice alone, and an advice that names an injury. |
| 3 (P2): the patterns refuse right answers and pass wrong ones | Right. The injury is found by its part and its month; a line "Noted:", the words of a trace and any ailment with a month are wrong, each with an answer of its own. |
| 4 (P3): the example in brackets costs more than it teaches | Gone. |
| 5 (P3): the bars of section 4 | Said: what four runs prove, what a note that goes on means, what the way back takes with it. |
| 6 (P3): small false statements | Corrected. |

## Round 2 (2026-12-27, a context-blind seat on the staged draft 06d546a888ff): needs-changes, 4 P2, 2 P3

The answer to all of it is the same: the added words are gone, and so are the ones they were to repair. Two rounds had each found that a rule about a leftover note can cost a true health fact; what needs no rule is not to ask for the note's removal.

| Finding | Answer |
|---|---|
| 1 (P2): all cases with an earlier summary carry the new words, and most are not run | There are no new words. The line is that of v36 less one clause; four of the older cases are run. |
| 2 (P2): "it" is ambiguous, and only injuries are named | Gone. |
| 3 (P2): no case for a new injury beside an old note | The clause that could have dropped it is gone; the health line is as before. There is still no such case. |
| 4 (P2): the patterns pass wrong answers | The cases about advice are gone with the words. `trace_before` looks for a complaint of the knee before and after the word; the new case wants part, side and month. A person reads every answer, as before. |
| 5 (P3): the bars | One in the 12, whatever the case; what a trace means is said. |
| 6 (P3): stale sentences | Corrected; the table of breaks says what it shows. |

## The deep review and the code review (2026-12-27, three context-blind seats on the staged change after the full test run)

`docs/audit/2026-12-27-hermes-summary-no-guess.md` (0 P0, 1 P1 about the evidence, 6 P2, 8 P3) and `docs/reviews/9e035ed4d2a8-review.md` (2 P2, 4 P3). No fault in the code, which is unchanged since. Answered in the cases (two new ones beside `trace_beside_injury`, stricter judges) and in what the plan says of the cause, of a note that stays, of other accounts and of the way back.
