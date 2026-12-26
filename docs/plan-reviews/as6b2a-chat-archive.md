---
branch: as6b2a-chat-archive
date: 2026-12-24
plan: docs/plans/athlete-state-as6b2a-chat-archive.md
blast_radius: catastrophic
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/46a0faf99c0a-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-24-hermes-nightly-chat-archive.md
---

# Plan-review record: AS6b-2a and AS6b-2b, the nightly chat memory (OI-398, OI-738)

Two plans, one Edge Function, one deploy: `docs/plans/athlete-state-as6b2a-chat-archive.md` (always on) and `docs/plans/athlete-state-as6b2b-summary-carries-on.md` (dark by the constant `CUMULATIVE_SUMMARY_ON`). They were one plan until round 2.

**Round 1 (one seat, on v1 of the joint plan).** `needs-changes`: the text cut from the end while its rows are deleted, the ignored read error, a floor for a summary, a seam to test through. All taken.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 0 P1, 9 P2, all taken, the first of them the split; the coordinator added "delete only what is kept" and the match by text after reading the live data.
**Round 3 (a fresh seat, on both v3 plans).** `needs-changes`: 0 P0, 1 P1, 7 P2. The P1 (a turn too long for the embedding model would stay in the chat for ever) and six P2 taken; what was not taken, and why, stands at the end of the first plan. No finding questions the design, and each fix has a test that was mutated, so no fourth round: the staged review and the hermes seats read the result again.

**Live data (read only, 2026-12-24).** 1,527 archived memories hold 187 texts, 60 of them also live copies; the fullest user has 48 messages of the 50 that start the job; the longest message has 4,238 characters; 14 summaries, two of 40 and 54 characters.
**Mutants.** 36 of the first part and 29 of the second, each applied once and restored, all red. The code-review seat ran 46 of its own (three stayed green: one closed by a test, one is a count nobody keeps, one is held by a Dart gate). Of what the reviews changed 15: 13 red, two only change the words of a log line.
**Code review and hermes** (on the staged diff, after a full local suite of 24,240 tests): one seat and two seats, 0 P0, 0 P1. The point all three circled: a batch that is full and gets a short summary came back every night. It moves on now; what was not taken, and why, stands at the end of the first plan.
**Deploy.** Not part of this branch: `rolling-context` waits for the founder's own go. Until then the old job runs.
