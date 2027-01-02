---
branch: summary-health-list
date: 2026-12-27
plan: docs/plans/summary-health-list.md
blast_radius: catastrophic
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/8f1565a8f-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-28-hermes-summary-health-list.md
---

# Plan-review record: health facts are a list that code carries over (OI-764)

**Ground truth.** `rolling-context` at ea79f4ed9; 173 answers of the live model of 2026-12-27 before the design, 130 after (plan, section 4).

## Round 1 (2026-12-27, a context-blind seat on the prose plan at ea79f4ed9): needs-changes, 6 P1, 6 P2, 1 P3

The first draft asked for everything in one answer and trusted an entry that quoted the user. The review showed that the quote refuses true facts and lets wrong ends pass, and named a smaller shape (its P8). The plan is rewritten on that shape: a request of its own for the health facts, which never sees an earlier text.

| Finding | Answer |
|---|---|
| 1 (P1): a quote does not stop a wrong end | The quote is gone. What ends a fact is the instruction's to say, and it is measured: a general "no injuries" and "forget the dumbbells" are cases now (how often each was asked: plan, section 4). |
| 2 (P1): a refused new fact is lost for good | No new fact is refused (rule 2). |
| 3 (P1): what a quote wrongly refuses | No quote. A wrong turn number costs a new fact nothing. |
| 4 (P1): "as a refused summary today" is wrong for a full batch | Said for A and for B apart; A has a second try and a state of its own. A short answer of its own cannot be cut off by the prose. |
| 5 (P1): a batch twice, an old end against a newer fact | `health_read_to`, `said_at` and rule 4. Another wording of the same injury months later can still stand twice: both are true, and one end may leave the other. Measured only by reading. |
| 6 (P1): the first night's rule fits no form | Gone: the list starts empty. |
| 7 (P2): the prose is unguarded | It is told the list and may name nothing else, and A never reads it, so what slips in makes no fact of the list. (Not "for one night": round 2, finding 2.) A filter by words was not taken: "no pain in the last session" and "back day" would go with it. |
| 8 (P2): checks and lengths | Each check reads the prose; the health line stands outside the limit. |
| 9 (P2): the log | Counts and state names only. |
| 10 (P2): `NIGHT_KEYS` | Right: the keys join it, a value that is no list is passed over (round 3); the prose has its own key; the switch leaves them in the row (round 2, finding 6). |
| 11 (P2): other carriers | Said in section 3; OI-746. |
| 12 (P2): the bars | Numbers now (plan, section 4). |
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
| 6 (P2): switched off and on, the list is lost | It stays in its row. (A value that is no list stopped the night until round 3.) |
| 7 (P2): doubles, the cut, cleaning, the length | 200 characters, cleaned; doubles in other words are named as not solved; the line has no limit, on purpose. |
| 8 (P3): B fails on a batch that is not full, A's list is lost | Asked again the next night from the same turns. |
| 9 (P3): a second try with the same answer | Gone. Limits of both requests stand in the golden file. |
| 10 (P3): the race with `daily-snapshot` | As today (OI-233). |
| 11 (P3): turns whose reply failed | As today. |
| 12: sentences and documents | Corrected; the snapshot contract and the register are part of the change. |

## After round 2: what the model said (2026-12-27)

The bar was missed: a general "no injuries" ended a true fact 5 times of 5. The design is the same; the model now names the reason and the code decides (plan, sections 3 and 4). Round 3 reads that text with the code.

## Round 3 (2026-12-27, on the code at cef369b50, all checks of GitHub green): needs-changes, 7 P2, 6 P3

Read together with the code review (9 findings) and two Hermes seats (8 and 15) of the same commit. What two or more of them found:

| Finding | Answer |
|---|---|
| Another shape of answer passes for "nothing new", and the turns are deleted (all four) | It cannot be read now; asked twice, then nothing is stored or deleted. (What round 4 found of it: below.) |
| A refused by every model, B answers, the turns go unread (all four) | The turns stay, B is not asked. A full batch goes on, as it would be refused every night. |
| The last fact ends in a full batch without a summary: the day has no text, and the fact comes back (three) | The day has a text. |
| A day whose list is none stops the user's night for ever (three) | It is passed over. |
| A number can end another fact, and no code sees it; no case with three facts (three) | The words are copied instead; cases `first_of_three_over`, `two_of_three_left`. |
| An answer that can never be read: a full batch for ever (three) | Asked twice (every answer has more room now); a night in which it happens to everybody is failed. It stays: losing the facts is worse. |
| Medicine alone, operation, breastfeeding in neither request; a medicine stopped; the baby born; a food that is "forgotten" (one Hermes seat) | In both instructions; seven cases. |
| A batch read twice makes a new fact of "it is healed" (round 3) | Case `healed_read_again`; the delete stops at the first failure. |
| Five breaks stayed green (code review) | A test for each. |
| No limit on the list, words of the user inside a fact, the switch off and on | Said in the plan, with what happens. |
| B's request has no repeatable check; no raw answers in the repo | `summary_model_test.ts` asks B too; the answers of the next measuring are kept beside the cases. |
| Documents (all) | Corrected: plan, this record, diagnosis, snapshot contract, register, OI-764. `daily-snapshot` need not be deployed. |

What the model said to the new text: 14 of 15; the miss and its answer are in the plan, section 4.

The coach's own look for health (`healthSaidBefore`) reads the memories of 270 days, not this list; an injury is no part of it. Left as it is.

## Round 4 (2026-12-28, on 039c509d4, all checks of GitHub green): needs-changes, 3 P2, 6 P3

A fresh seat, and the three seats of round 3 again at the new head (code review: 1 P2, 4 P3; Hermes: 1 P2, 4 P3 and 2 P2, 4 P3).

| Finding | Answer |
|---|---|
| A fact copied wrong, a reason that is none, a bare text: read as nothing, no trace (all four) | Asked once more; then the rest counts, a changed one comes in as new, and the log counts it. |
| A list under another name beside one of the three (Hermes) | Cannot be read. |
| `changed` to the words of another fact makes a double | Passed over. |
| "None" as a new fact | Passed over. |
| `never` on a general word; a pregnancy that ended otherwise | In the text; case `never_injured_in_general`. |
| A chat of little but health waits every night (two) | Its facts are stored, its turns stay. |
| A full batch that no model will read loses its facts; the reason given was false for injuries and allergies | The reason is corrected. The loss stays: the same turns would be refused every night. |
| Three breaks stayed green: the stored date after 2026, the month of the run, the last of two equal facts | Two have a test; the third needs two facts of the same words, which code never writes on its own. |
| One user whose answers can never be read: no alarm of their own | The count stands in the log of every night. Accepted. |
| Asked twice with the same request, up to 12 calls | Accepted: at 0.2 an answer can still differ, and only one that is unreadable or names a fact in other words is asked again. |
| The delete that stops could pin a user whose first batch always fails | A delete by id that fails for one user every night is not known; it is counted (`delete_failed`). |
| Words of the user inside a fact, near doubles, the switch off and on, no limit | As in round 3. |
| Documents | Corrected. |

## After the measuring of 2026-12-28 (5 answers, plan, section 4)

The reason `other` did not keep the allergy of who wants no peanut chutney (wrong in 1 of 2). The code keeps it now (plan, rule 3a). The two accepted reviews were on deeacb621, so both look again at the new head.

**That look, on ff702a1be (all checks of GitHub green):** code review converged (3 P3), Hermes one P2 and one converged.

| Finding | Answer |
|---|---|
| P2: a question of the coach that names the allergy freed it for the next reply, also for "forget the peanut chutney" | What the coach says no longer counts. |
| `sensitiv` took "my knee is still sensitive" for an allergy | Only "sensitive to" and "sensitivity". |
| "alerji", "aleji", "एलेर्जी" unseen; no test in capitals | Seen, each with a test. |
| No test for `forMemory`: a turn with a failed reply would free it | A whole night tests it. |
| An allergy of somebody else frees it; "the reaction is over" does not | Accepted: the first needs a wrong answer of the model beside it, the second costs a peanut. |
| "Asthma, allergic to dust" is held whole, a change stands beside it | Accepted: nothing is lost. |

**The last look, on 8f1565a8f (all checks of GitHub green):** code review and both Hermes seats converged, 5 P3 between them, all about words like "gluten sensitive" (not held) and "sensitive to cold" (counts as an allergy word). Accepted: either needs a wrong answer of the model beside it. No code changed after it.
