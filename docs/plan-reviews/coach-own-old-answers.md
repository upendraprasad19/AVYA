---
branch: coach-own-old-answers
date: 2026-12-27
plan: docs/plans/coach-own-old-answers.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/7b6bcaafc-review.md
---

# Plan-review record: the coach does not give its own older answer again (OI-775)

**Ground truth.** The 57 live answers of 2026-12-27, the writers of `memory_embeddings`, `retrieveRelevantMemories` and where its answer enters the instruction, read at 45b7691ab; the kinds and shapes of the rows on the live project.

## Round 1 (2026-12-27, a context-blind seat on c7f2e3b7f, all checks green): needs-changes, 1 P1, 4 P2, 4 P3

| Finding | Answer |
|---|---|
| 1 (P1): "yes" to the coach's question loses the fact, which stood in the coach's words | Measured live: 1 of 251 kept turns is a bare answer. The nightly jobs read both parts, so the fact can still reach the summary and the notes. Accepted, and the plan says why the coach's sentence does not come back for them. |
| 2 (P2): the rule runs after the nearest five are fetched, so repeats empty the block | Right. Fifteen are asked for, five shown; a test with five repeats before the pregnancy. |
| 3 (P2): a pasted chat with a trainer loses the injury in it | Right. The last label ends the user's part; the test is turned round. |
| 4 (P2): nothing tells the coach that its answers are not there; two sentences of the plan are too strong | Right. The title of the block says it, only when such lines stand in it. Both sentences corrected. |
| 5 (P2): the live check cannot tell the fault gone from nothing found | The same questions with the same `history` were asked on v159: that is the run without the change. The log line is read for each message, and a message with nothing near is asked again. |
| 6 (P3): all left out looks like nothing found | A log line with both counts. |
| 7 (P3): three breaks stay green | A test for each: the switch as the live function reads it, numbers, blanks. |
| 8 (P3): the line is cut at 200 as before | 400 for a user's words. |
| 9 (P3): ai.md names a fallback that does not exist | Corrected, and the comment in `ai-proxy/index.ts` too. |

## Round 2 (2026-12-27, a context-blind seat on 6cdcc34a4, all checks green): needs-changes, 3 P2, 6 P3

| Finding | Answer |
|---|---|
| 1 (P2): "the nightly jobs read both parts" holds only half, and only the bare yes was measured | Right. The turns of up to six words were read on the live table (153, without greetings, "log ..." and plain questions): none names a fact. The plan says what holds such a fact and what does not. |
| 2 (P2): the live check cannot show the fault gone | Right. Ten times where the fault is, one message at a time, the bar written before; v159's numbers show that the fault was there, no more. |
| 3 (P2): the title stands inside the fence that is not to be followed, and is false beside a day's summary | Right. The old title is back; one sentence before the fence says as a fact what the marked lines hold. |
| 4 (P3): near repeats stay; the older of two equal days can stand | The plan says the first; the newer day stands now, with a test. |
| 5 (P3): an answer that holds a coach's label leaves its beginning | In the plan and in a test. |
| 6 (P3): the log line comes with the switch on, which is read twice | None with it on; read once. |
| 7 (P3): 400 is 385 | 400 of the user's own. |
| 8 (P3): four breaks stay green | Each is red now, the use in `ai-proxy` too. |
| 9 (P3): sentences in the documents | Corrected. |

Found while reading the rows: events of the app are kept as if the user had said them; they go.
