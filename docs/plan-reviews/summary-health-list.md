---
branch: summary-health-list
date: 2026-12-27
plan: docs/plans/summary-health-list.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: false
verdict: pending
bpass: pending
hermes: pending
---

# Plan-review record: health facts are a list that code carries over (OI-764)

**Ground truth.** `rolling-context` at ea79f4ed9; 173 answers of the live model of 2026-12-27 before the design, 115 after (plan, section 4).

## Round 1 (2026-12-27, a context-blind seat on the prose plan at ea79f4ed9): needs-changes, 6 P1, 6 P2, 1 P3

The first draft asked for everything in one answer and trusted an entry that quoted the user. The review showed that the quote refuses true facts and lets wrong ends pass, and named a smaller shape (its P8). The plan is rewritten on that shape: a request of its own for the health facts, which never sees an earlier text.

| Finding | Answer |
|---|---|
| 1 (P1): a quote does not stop a wrong end | The quote is gone. What ends a fact is the instruction's to say, and it is measured: a general "no injuries" and "forget the dumbbells" are cases now, nine runs each. |
| 2 (P1): a refused new fact is lost for good | No new fact is refused (rule 2). |
| 3 (P1): what a quote wrongly refuses | No quote. A wrong turn number costs a new fact nothing. |
| 4 (P1): "as a refused summary today" is wrong for a full batch | Said for A and for B apart; A has a second try and a state of its own. A short answer of its own cannot be cut off by the prose. |
| 5 (P1): a batch twice, an old end against a newer fact | `health_read_to`, `said_at` and rule 4. Another wording of the same injury months later can still stand twice: both are true, and one end may leave the other. Measured only by reading. |
| 6 (P1): the first night's rule fits no form | Gone: the list starts empty. |
| 7 (P2): the prose is unguarded | It is told the list and may name nothing else, and A never reads it, so what slips in stays prose for one night's reader and makes no fact. A filter by words was not taken: "no pain in the last session" and "back day" would go with it. |
| 8 (P2): checks and lengths | Each check reads the prose; the health line stands outside the limit. |
| 9 (P2): the log | Counts and state names only. |
| 10 (P2): `NIGHT_KEYS` | Right: the keys join it, `daily-snapshot` goes with the deploy; a value that is no list counts as empty; the prose has its own key; the switch clears them. |
| 11 (P2): other carriers | Said in section 3; OI-746. |
| 12 (P2): the bars | Numbers now; the eight worst cases nine times. |
| 13 (P3): sentences | Corrected. |

## Round 2 (2026-12-27, a context-blind seat on the rewritten plan at ea79f4ed9): needs-changes, 2 P1, 6 P2, 4 P3

The answer to the first group is to leave the bookkeeping out: A says what holds at the end of the turns, so reading them twice is harmless.

| Finding | Answer |
|---|---|
| 1 (P1): a time pointer skips a turn that a phone uploads late, and it is deleted unread | There is no pointer. A reads every turn of the batch. |
| 2 (P1): what B writes comes back to B every night | True, and the bound is said as it is: it never becomes a fact of the list, because A does not read it. B is told to claim neither presence nor absence nor an end, and is measured with a text that already holds such words. |
| 3 (P2): an outage of A must not delete | It does not, on a full batch either; tested. |
| 4 (P2): a fact told and corrected in the first batch | A answers for the end of the turns; cases `side_corrected_first`, `told_and_over`, `over_and_back`. |
| 5 (P2): the bars | Rewritten: the cases are named, the numbers are counted, temperature 0.2. The fallback model is not measured, and the plan does not claim it. |
| 6 (P2): switched off and on, the list is lost | It stays in its row; a value that is no list stops the night. |
| 7 (P2): doubles, the cut, cleaning, the length | 200 characters, cleaned; doubles in other words are named as not solved; the line has no limit, on purpose. |
| 8 (P3): B fails on a batch that is not full, A's list is lost | Asked again the next night from the same turns. |
| 9 (P3): a second try with the same answer | Gone. Limits of both requests stand in the golden file. |
| 10 (P3): the race with `daily-snapshot` | As today (OI-233). |
| 11 (P3): turns whose reply failed | As today. |
| 12: sentences and documents | Corrected; the snapshot contract and the register are part of the change. |

## After round 2: what the model said (2026-12-27)

The bar was missed: a general "no injuries" ended a true fact 5 times of 5. The design is the same; the model now names the reason and the code decides (plan, sections 3 and 4). Round 3 reads that text with the code.
