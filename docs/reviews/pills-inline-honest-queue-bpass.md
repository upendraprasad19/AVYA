---
reviewed_at: 2026-12-09T06:13:42+00:00
staged_against: 731ac0203
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, time_and_timestamps, test_mutation_survivors, performance_in_build]
findings_count: 6
verdict: accepted
---

# Code Review (B-pass) - pills-inline-honest-queue (diagnose a4d6f1)

One fresh, context-blind Sonnet reviewer on `origin/main...731ac0203`, then a confirming reviewer on the fold (round 2: converged). Scratch copies only; no file of the tree edited.

## Finding 1 - P2 - writer_reader_drift (claimed)
- **claim:** a cloud-restored reply has no card link, so the new "I couldn't queue that" line would show for a card that existed (the nested CLAUDE.md said the link is "never restored").
- **verification:** false for the current code: `coachRowFromCloud` spreads `coachRestoredCardLink` (OI-663), a restored reply with a card gets its link; a test pins it. The stale CLAUDE.md sentence that misled the reviewer was corrected.
- **status:** accepted as a doc fix plus a test; two real residues (kill switch ON, row from before ai-proxy v138) added to the plan's stated limits.

## Finding 2 - P2 - time_and_timestamps
- **claim:** the freshness stamp is the user-send time + 1 s for a restored row, not the reply time; timezone handling.
- **status:** verified clean (stored `Z` instants, `difference` is instant-based, a future stamp is not fresh); conservative at the one-hour edge. A UTC-stamp-against-local-clock test added.

## Finding 3 - P2 - test_mutation_survivors
- **claim:** the chat_area wiring is pinned by source greps only (off-by-one indexes, the destructive branch).
- **status:** accepted: the pins now fix `messages[row.index]`, `pendingActions[row.index]`, no offset and the destructive branch; the real render is the founder's web check (stated).

## Finding 4 - P3 - guard_without_its_mirror
- **claim:** none new; every layout case checked (loading bubble, error, completion_prompt, destructive, retry, dedup, cleared chat). **status:** verified clean.

## Finding 5 - P3 - performance_in_build
- **claim:** `layoutChatRows` was O(messages x intents) per build (0.72 ms for 500 x 50). **status:** accepted, one pass grouped by owner.

## Finding 6 - P3
- **claim:** two clock reads in `settledReplyText`. **status:** accepted, one read.

## Round 2 (confirming review on the fold): CONVERGED
- P3: the scroll wiring pin was presence-only: accepted, the whole statement is matched. P3: a local pending row completed from the cloud has no link (stated in the plan as harmless, fix would be in the sync engine). Nit: the one-pass layout differs from the two-loop one only for a duplicate unlinked id (never real input).

## Founder triage notes
Not applicable (agent-run review, all findings folded).

## Tuning entry
- **2026-12-09** - blast-radius account - 6 findings (+3 in the confirming round); 1 false_alarm; tuning: verify a reviewer's claim about restore behaviour against the code before folding (one finding rested on a stale doc sentence); a mid-list card needs its scroll listener checked.
