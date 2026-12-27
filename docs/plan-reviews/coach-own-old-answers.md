---
branch: coach-own-old-answers
date: 2026-12-27
plan: docs/plans/coach-own-old-answers.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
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
