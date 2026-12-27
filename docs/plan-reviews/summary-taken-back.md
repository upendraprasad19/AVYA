---
branch: summary-taken-back
date: 2026-12-27
plan: docs/plans/summary-taken-back.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/e979fafc4ae2-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-27-hermes-summary-taken-back.md
---

# Plan-review record: the summary and what was taken back (OI-764)

**Ground truth.** Read at 678f046ac: the instruction, the path from the messages to the stored summary and the deletion, how the coach reads the summary (fenced, as data), the 32 live summaries of 2026-12-26.

## Round 1 (2026-12-27, a context-blind seat on the uncommitted draft): needs-changes, 5 P2, 2 P3

| Finding | Answer |
|---|---|
| 1 (P2): the new sentence can be read as a wider way out for an injury, above all in a first summary | Right. It ends by pointing back to the first line, which alone says when an injury goes, with and without an earlier summary; a case for "forget it" in a first summary. |
| 2 (P2): the rule on dictated sentences loses facts ("note down: I weigh 82") | Right. The rule is gone; the plan says why. |
| 3 (P2): the pattern for a trace misses ten of fourteen wordings and flags "form correction" | Thirteen wordings, each with a wrong answer, and the coaching words pass. |
| 4 (P2): "6am" fails, "6 pm" and "non-vegetarian" pass | Corrected, with an answer for each. |
| 5 (P2): the live proof has no bar for the fault itself, and too few runs | A table with runs and bars, and the new cases run on the version before as well. |
| 6 (P3): a trace in the earlier summary goes on for ever; the sentence stands in the list of contents | It stands beside the other "Leave out" line and names the earlier summary; a case for it. |
| 7 (P3): three false statements | Corrected. |

## Round 2 (2026-12-27, a context-blind seat on the changed draft): needs-changes, 1 P2, 5 P3

| Finding | Answer |
|---|---|
| 1 (P2): "leave out every trace of a fact the user corrected" can be read as leaving out the corrected value, and no case shows it | Right. The two jobs stand apart now: what is taken back is not mentioned, what is corrected is kept with its new value. Two cases: a goal, and a training time in a first summary. |
| 2 (P3): "until the next night" is wrong: a summary stays until its user has 50 messages again | Corrected, in the plan and the diagnosis. |
| 3 (P3): the way back restores the code only, and `--rollback` would ask for a login | The command stands in the plan, and what to do with a summary that went wrong. |
| 4 (P3): OI-764 would close its second fault unsaid; "verified" is said too early | The entry says that the dictated sentence was looked at and left, and why; tier 11 says what is not known yet. |
| 5 (P3): the check of the real model cannot run the plan's table | Cases and runs can be chosen, and each case says how many were right. |
| 6 (P3): four shapes without a case | Each has one: Hinglish, Hindi, a note inside the line of an injury, a new injury beside a fact taken back. `knee` and `clarif` are two patterns now, each with a wrong answer of its own. |

## The deep review (2026-12-27, two context-blind seats on the staged change after the full test run)

`docs/audit/2026-12-27-hermes-summary-taken-back.md`: no fault in the code, 5 P2, 7 P3. Answered: the health line names lasting illnesses, their medicines and a pregnancy; a corrected detail is no way out for it; six more cases; the check is a gate of twelve accounts, not a table nobody would run; the plan says that the chat memory still holds the turn.

## The code reviews (2026-12-27, a context-blind seat each)

The first, on the draft the full local suite had passed (25,767 tests): 2 P2, 5 P3. The second, on the text after the deep review: 2 P2, 7 P3. All are answered in `docs/reviews/e979fafc4ae2-review.md`. After the second only its answers changed; nine breaks of the final text are red.
