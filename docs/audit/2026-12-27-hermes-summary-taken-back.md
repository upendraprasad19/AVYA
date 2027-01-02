---
hermes_pass_id: 2026-12-27-hermes-summary-taken-back
ran_at: 2026-12-27T08:16:08+05:30
batch_scope: branch summary-taken-back (OI-764, the instruction of the nightly summary), the staged change over 9b5c6d104
lens_set: [L1, L21, L22, L23, L29, L34]
agents_dispatched: 2
findings_total: 12
findings_by_severity: { P0: 0, P1: 0, P2: 5, P3: 7 }
verdict: accepted
---

# Hermes Pass: what the nightly summary does with a fact that is taken back (rolling-context)

Two seats without context, **Sonnet** (the founder's standing rule), after the full local suite had passed on the tree they
read (25,767 tests). The answers below came after it; GitHub runs the whole suite on them before the merge. Neither had the live database or a model. Accepted by the author under the founder's delegation
(2026-12-16): every finding below is terminal.

## Summary
- 0 P0, 0 P1. No order of events was found in which the change deletes a chat that was kept before, and no reader of the
  summary that depends on a word the new line forbids.
- Taken in the instruction: the health line names lasting illnesses, their medicines and a pregnancy; a corrected detail is no way out.

## Findings by lens
### Seat 1: L1 writer/reader drift, L21 function correctness, L22 schema
- F1 P2 REAL, older: the chat memory (`memory_embeddings`) still holds the turn that was taken back. Said in the plan
  (section 3). OI-775, its own change, shows the coach only the user's words of such a turn; the rule about forgetting tells it to
  leave the fact alone.
- F2 P3 PARTIAL: an injury to be forgotten leaves no hint now. Meant, and said in the plan.
- F3 P3 PARTIAL, older: a short first summary of a chat below the full batch. No change: the turns are kept as memories
  before they are deleted. Said in the plan with the answers the night does not store.
- F4 P3 REAL: two patterns of the cases hit "correct form" and "left the gym". Narrowed, with a right answer for each.
### Seat 2: L23 the prompt, L29 health and safety, L34 the user's words as data
- F1 P2 PARTIAL: "says it was a mistake" let an injury go whose side only was wrong. Now "says they never had it", and a
  corrected detail changes only that detail. Cases `side_corrected_first`, `allergy_corrected`.
- F2 P2 PARTIAL: an illness, a medicine and a pregnancy had no protection of their own. They stand in the health line. Cases
  `illness_stays`, `pregnancy_stays`.
- F3 P2 REAL: nothing asked that the other facts stay, or one of two injuries. `asked_to_forget` and `corrected` ask for
  the goal; cases `one_of_two_forgotten`, `allergy_beside`.
- F4 P2 PARTIAL: the table of runs. A run of the model alone before the deploy needs a key that stays with the server; so
  the check runs right after the deploy, in the daytime, on throwaway accounts, before the next night. It
  is a gate of twelve cases, three times each; answers too short to store are counted.
- F5 P3 REAL: the way back does not bring back what stood in the messages that were deleted. Said in the plan.
- F6 P3 REAL: the pattern for a trace misses wordings. Four more; a person reads every summary.
- F7 P3 REAL, older: a full batch whose summary is refused goes without one. No change (AS6b-2b decided it: tomorrow's would
  be the same).
- F8 P3 REAL, older, decided: a claim about oneself may stand in the summary (plan, section 3).

## Not done by the seats
- No break of the code, no run of the real model, `index.ts` from line 460 on not read whole by either.
