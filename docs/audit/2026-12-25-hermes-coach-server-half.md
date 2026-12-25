---
hermes_pass_id: 2026-12-25-hermes-coach-server-half
ran_at: 2026-12-25T14:12:17+05:30
batch_scope: branch flip-coach-server (the summary that carries on, the weekly report beside the week before, the coach's texts), the staged tree 69930b468 over 0fb8002a4
lens_set: [L1, L11, L15, L16, L21, L22, L23, L29, L40]
agents_dispatched: 2
findings_total: 16
findings_by_severity: { P0: 0, P1: 0, P2: 5, P3: 11 }
verdict: accepted
---

# Hermes Pass: the coach's server half (rolling-context, weekly-report, ai-proxy)

Two seats without context, **Sonnet** (the founder's standing Sonnet-only rule), after the full local suite had passed on the
same tree. Neither had the live database or a model. Accepted by the author under the founder's delegation (2026-12-16):
every finding below is terminal.

## Summary
- 0 P0, 0 P1. No path was found that deletes a turn whose words are not kept, and none that reaches another user.
- Taken in code: an answer that refuses is no summary, no row of the future, room for Hindi in its own script, "each one,
  named once". Three things older than this change went to the board: OI-746, OI-747, OI-748.

## Findings by lens
### Seat 1: L1 writer/reader drift, L21 function correctness, L22 schema, L11/L15/L16
- F1 P2 PARTIAL: a refused text on a full batch lets the batch go. Accepted: as in v32, its turns are in `memory_embeddings`,
  and kept back it would be the same batch every night (Finding 1 of the review of 2026-12-24). Plan section 7.
- F2 P2 REAL: a chat the model refuses to answer stays the oldest batch for ever. Filed as OI-747; v32 does the same.
- F3 P2 PARTIAL: no line of the injuries is counted, the guard asks for a length. Accepted with the reason in plan section 7;
  against it stand the check with the real model before the deploy and the reading of every summary after the first night.
- F4 P3 REAL: "One of the earlier summary stays" reads as exactly one. Fixed: "Each one ... stays, named once".
- F5 P3 PARTIAL: an old build writes its own copy over the night's. Filed as OI-748, with seat 2's F5.
- F6 P3 REAL: rows that are nothing but apologies are not deleted, against the comment. The comment is corrected; no user's
  word is in them.
- F7 P3 REAL: two short turns with the same words share one entry of the memory. Accepted: words and user are right.
- F8 P3 REAL: users one after another. Written into OI-747; two accounts have a chat long enough today.
### Seat 2: L23 reach, L29 cost and correctness, L40 privacy, stored injection, the deploy
- F1 P2 REAL: "forget that" reaches the summary and nothing else, and the coach may say it forgot. Filed as OI-746.
- F2 P2 REAL: a stuck user raises the exhaustion alert every night, and a night's trouble is read by nobody. Filed as OI-747;
  the plan reads `error_summary` after the first night and a week later.
- F3 P3 REAL: a refusal of 300 characters could replace every injury. Fixed: `refusesToSummarise`, state `summary_refused`.
- F4 P3 REAL: planted text is carried on, own account only. The row of the future is closed; the rest accepted (plan section 7).
- F5 P3 PARTIAL: see seat 1, F5.
- F6 P3 REAL: the report compares an injury week too. Taken into the reads before the deploy: one account with an injury on
  file, one under 18.
- F7 P3 REAL: the way back overwrites the carried summary on its first night. Fixed in the plan: the copy taken before the
  deploy is what is put back.
- F8 P3 REAL: Hindi in its own script is cut at 600 tokens. Fixed: 1,200, and a chat in Hindi among the sixteen.

## Checked, none
- Another user's reach: every read, write and delete carries `user_id`.
- The prompt of an app that sends neither of the coach's two keys is byte for byte the one of v153.

## Action items (all terminal)
- [x] seven fixed in code, tests or the plan (seat 1: F4, F6; seat 2: F3, F4, F6, F7, F8) - coordinator
- [x] six filed on the board (seat 1: F2, F5, F8; seat 2: F1, F2, F5; OI-746 to OI-748) - coordinator
- [x] three accepted with the reason above (seat 1: F1, F3, F7) - coordinator

## Self-evolution
- 2026-12-25 / the coach's server half / 16 records, 5 P2 / 2 Sonnet seats. Signal: both seats and the code review asked what
  an answer may be that is no summary. Lesson: where a model's text replaces a stored one, ask three things of it (is it long
  enough, is it a refusal, is it in the right place) and read the length limit in the longest script the user writes.
