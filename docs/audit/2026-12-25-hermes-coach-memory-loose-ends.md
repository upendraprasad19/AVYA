---
hermes_pass_id: 2026-12-25-hermes-coach-memory-loose-ends
ran_at: 2026-12-25T18:45:31+05:30
batch_scope: branch coach-memory-loose-ends (a refused chat, what the coach says about forgetting, the night's keys, the phone's query), the staged tree b85ed1297 over e89a00346
lens_set: [L1, L11, L15, L16, L21, L22, L23, L29, L40]
agents_dispatched: 4
findings_total: 19
findings_by_severity: { P0: 0, P1: 0, P2: 7, P3: 12 }
verdict: accepted
---

# Hermes Pass: the chat memory, three loose ends (rolling-context, ai-proxy, daily-snapshot, the phone's query)

Two seats without context and, for each, a skeptic who had to refute its findings, all **Sonnet** (the founder's standing
Sonnet-only rule), after the full local suite had passed on the same tree (25,255 tests). None had the live database or a
model. The skeptics left no finding above P3. Accepted by the author under the founder's delegation (2026-12-16): every
finding below is terminal.

## Summary
- 0 P0, 0 P1. No path was found that deletes a turn whose words are not kept, and none that reaches another user's rows.
- Taken in code: a block without a named reason is no refusal, a night without one delete is failed, a push over a row that
  could not be read writes nothing, a summary that arrives after a switch of accounts is dropped, and four sentences of the
  paragraph about forgetting.

## Findings by lens
### Seat 1: L1 writer/reader drift, L21 function correctness, L22 schema, L11/L15/L16
- F1 P2 PARTIAL: one refusal decides a full batch, also for `OTHER`. `OTHER` fixed; a second try is not taken (plan, Risks).
  A model that is gone (404) and is left out of the second pass has read nothing: accepted, the other one is then the only
  model there is.
- F2 P2 REAL: a refused message that cannot be embedded either stops the summary for good. Accepted, rare on rare; the
  plan's Risks now say "for good", and both words stand in `error_summary`.
- F3 P3 PARTIAL: the longest chat first does not bring the short ones sooner. The comment and the plan say what it does; a
  limit on the length of a run is not taken, two accounts have a chat long enough.
- F4 P3 REAL: a night in which every delete is refused is a success. Fixed, with the code review's Finding 7. Embeddings
  that fail are not counted: that is the model's side.
- F5 P3 REAL, older than this change: a push over a row that could not be read replaces the night's keys. Fixed: it writes
  nothing. The path behind `DISABLE_SNAPSHOT_MERGE_SAFE_UPSERT` replaces the row by its purpose (it is the way back).
- F6 P3 PARTIAL: a phone whose clock is a day behind does not see tonight's summary. Accepted: it keeps the one before.
- F7 P3 REAL: the chat over a photo has no such paragraph. Written into OI-746, for that function's next deploy.
- F8 P3 REAL, older than this change: the summary is stored without asking whose session it is. Fixed, with a test.
- F9 P3 PARTIAL: other reasons for a missing answer still wait and alert every night. Written into OI-747.
### Seat 2: L23 reach, L29 cost and correctness, L40 privacy, planted instructions, the deploy
- F1 P2 REAL: "healed" and "forget" were one. Fixed in the paragraph; both are questions of the exit test.
- F2 P2 REAL: an allergy or a medical condition could be left alone. Fixed.
- F3 P2 REAL: "delete everything" got the answer about single things. Fixed: it names the account. "Reset" is not taken: a
  question more in a paragraph that both plan reviews kept short.
- F4 P2 PARTIAL: self-harm stood in the last line only. Fixed: it is in the first one too; two more questions of the exit test,
  one in Hinglish, one about an eating disorder.
- F5 P2 PARTIAL: see seat 1, F1.
- F6 P3 REAL: see seat 1, F7. The photo screens are not named: the paragraph is about what the user told the coach.
- F7 P3 REAL: a wrong weight has no line. It is news now ("the weight is another one now"); for a workout no screen deletes
  one, and the paragraph names no place for it.
- F8 P3 REAL: "from now on" is kept as long as the model sees the request. Accepted (plan, Risks).
- F9 P3 REAL: with one or two users, one error fails the night. Accepted, the rule of the other jobs; it is an error.
- F10 P3 PARTIAL: `answer_blocked` alerts nobody. Accepted (plan, Not chosen): the query stands in the plan of the deploys.

## Checked, none
- Another user's reach on the server: every read, write and delete carries `user_id`.
- With `DISABLE_COACH_FORGET_RULE` the prompt is byte for byte the one without the paragraph.

## Action items (all terminal)
- [x] ten fixed in code, tests or the paragraph (seat 1: F1, F4, F5, F8; seat 2: F1 to F5, F7) - coordinator
- [x] three written on the board (seat 1: F7, F9; seat 2: F6) - coordinator
- [x] six accepted with the reason above (seat 1: F2, F3, F6; seat 2: F8, F9, F10) - coordinator

## Self-evolution
- 2026-12-25 / the chat memory, three loose ends / 19 records, 7 P2 / 4 Sonnet seats. Signal: all three readers asked for the
  same list of reasons (what counts as a refusal), and a skeptic beside each reader took every P2 down to P3. Lesson: where
  code gives something up on a reason, name each reason it does so for, and let "unknown" be the one that waits.
