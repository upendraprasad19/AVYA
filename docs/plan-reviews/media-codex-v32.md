---
branch: media-codex-v32
date: 2026-12-05
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: pending
bpass: pending
bpass_review: docs/reviews/media-codex-v32-bpass.md
---

# Plan-review record - library v32 (9 Codex animations; E282 / E283 out of automatic picks; E254 on the core list)

Keystone record for the 4.12 merge gate. Account tier (`blast_radius_from_diff.dart` on the branch diff), so it carries a B-pass (`bpass:` is set to `accepted` only after the
B-pass file exists with a bare `verdict: accepted`). Not catastrophic, so no Hermes.
Plan: `docs/plans/2026-12-05-media-codex-v32.md` (r1 + r2 + r3 amendments). Diagnose: `docs/diagnoses/2026-12-05-media-codex-v32-a9dcc7.md`.

## Rounds
- **Round 1** (two context-blind Sonnet seats): not converged. Seat B (plan engine) found the P0 that shaped the batch: taking E282
  off the core list alone leaves it a same-family FILL pick (measured on the real generator). Put to the founder: "Block both" (E282 and
  E283 lose their family). Seat A: P3 / P7 test repoints, the core-count pin, the 91xx/92xx set test, the digest helper must undo
  E282's core change. All verified against the files; folded as r2 (K1 to K8).
- **Round 2** (context-blind Sonnet, on the r2 plan, with a trial tree): not converged. With both blocked, the bodyweight core Biceps
  pool holds two rows and a third Biceps slot drops (114 golden keys). Put to the founder: E254 Doorframe Curl takes E282's place
  ("Should Doorframe Curl take its place : ok"). The re-record list and recorders were incomplete; folded as r3 (K9 to K12).
- **Round 3** (context-blind Sonnet, on the r3 plan AND the built diff, after CI round 1 and the K13 fix): not converged. Verified clean: the
  library diff is exactly the 12 rows; `beforeV32` returns the v31 rows byte for byte; the oi489 box reaches the generator (no cache); SoT
  cites and doc figures (one wrong: "245 files" is 242, fixed). P1: the Biceps-at-0 cost was pinned without the founder's acceptance (now
  `D1-BICEPS-AT-ZERO`, blocked on the founder). P2: the 5c test had no precondition (added, mirror-proven); no ledger items for K13 and
  the cost (added); this record said converged and platform before round 3 reported (fixed). P3: the oi489 tear-down now registers
  before the puts. `verdict:` stays `pending` until the founder answers D1.

## Found by the build
In two 30-minute bodyweight plans of the goal-training grid Biceps sits at 0 in weeks 1-3: E282 was a timed hold (unbudgeted, it only
spends time), E254 is a rep curl that does not fit the minutes. Pinned as `_v32BicepsAtZero` and reported to the founder.

## Live steps
- **Storage upload**: 9 objects, 5,315,824 bytes, then `--verify --only`; only on the founder's explicit go, after CI is green and the
  B-pass is accepted.
- **Merge**: its own go, after the upload is verified (the web build ships the library).
- No cloud migration.
