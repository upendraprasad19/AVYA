---
branch: coach-small-misses
date: 2026-12-27
plan: docs/plans/coach-small-misses.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/0910bf339-review.md
---

# Plan-review record: the coach's smaller misses (OI-767)

**Ground truth.** The 44 live answers of 2026-12-26, the two addenda, `FORGET_RULE`, the crisis net and every other text that names the injury tool, read at 678f046ac.

## Round 1 (2026-12-27, a context-blind seat on fba9b4a4a): needs-changes, 5 P2, 3 P3

| Finding | Answer |
|---|---|
| 1 (P2): "leave it" and the other languages get "No problem.", but the code that adds a helpline after a talk about harm knows only "forget it" and its like | Right, the most serious one. The code knows them now (English, Hinglish, Hindi letters), with a test each, and the line is for a question about training or food only. |
| 2 (P2): "call no tool that does" also stops a new pain or a swap asked for in the same message | Right. "Only ask to forget or say is over", and what else the message holds is answered as always. |
| 3 (P2): "ok forget it" after a logged meal: the meal stays and nobody says so | Right. The answer names the Nutrition tab. |
| 4 (P2): "anything else for me?" is a plain question | Right. Taken out; "another suggestion?" counts while one of the app's was the subject. |
| 5 (P2): "what do you suggest for my protein at dinner" would get the card | Right. "The target or plan it would change", and the other line names food with more protein. |
| 6 (P3): the live proof had no bars and few neighbours | A table with both sides and the point at which a text goes back. |
| 7 (P3): four loose statements | Corrected. |
| 8 (P3): the tool sentence has no switch of its own | Said in the plan. |

## Round 2 (2026-12-27, another context-blind seat on 13d1ee0e3): needs-changes, 3 P2, 3 P3

| Finding | Answer |
|---|---|
| 1 (P2): "ok forget it" after a question about sleep or weight falls to "I cannot delete" | Right, opened by the answer to round 1. The line is for any question or offer of the coach again; the two lines about harm stand before it, and the code reads the messages before. |
| 2 (P2): the net does not know `nvm`, `rehne de`, `chhodiye`, `koi baat nhi`, the polite Hindi forms | Added, with a test each. The plan no longer says "every wording". |
| 3 (P2): "another suggestion?" after a dinner idea is not in the live proof | Added to the neighbours. |
| 4 (P3): ordinary sentences make the net read back; no negative test | "Leave it", "skip it" and "drop it" count only at the end of a message or before a word such as "please" or "bhai" (so "should I leave it?" counts too, which only ever adds a helpline after talk of harm), the Hindi words only whole; six negative cases. |
| 5 (P3): no switch of its own for the new words | Said in the plan: the way back is the stored version. |
| 6 (P3): seven loose statements | Corrected. The diagnosis stays `fixed` (in the code); its tier 11 and the open entry say what is still to be read live. |

Also from its notes: a message that says no AND asks for something gets the answer to what it asks, and a pregnant user with the protein card open is one of the live neighbours.
