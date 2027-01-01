---
branch: custom-food-slot-carry
plan: docs/plans/custom-food-slot-carry.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-slot-carry-bpass.md
---

# Plan Review - programme step 6d-ii: the slot sync carries a logged entry's unknown marker (OI-587)

- **Scope of this merge:** the two optional cloud entry keys `u` (the entry's set) and `ui` (the per-item sets by position within the entry), written by `NslotEngine.buildPayload` and rebuilt by `NslotCloudRow.toLocalEntries` exactly as sent, both sets part of the signature (`nslotCanonicalText`), one constant per key in `logged_unknown_rules.dart`; the fake server's own deep copy; the harness, two-device, signature, round-trip and convergence tests; a docker rehearsal; diagnose `5d8e2a`, bug class 2.190 (second instance).
- **Not in this merge:** the coach `meals_today` key and the manual sentence (6d-iii, whose `ai-proxy` deploy needs the founder's own go), the unit (step 7), the removal of the creation switch (OI-617), the device check. No migration, no Edge Function change, no live write.
- **Founder decisions:** the programme of 2026-12-01; decision 1 ("a blank value is shown as unknown, never as zero").
- **Blast radius:** platform, by the classifier on the real file list (the three slot-sync engine files under `lib/core/services/sync/`). No new switch, on purpose (plan 2.6): the old path is the existing `disable_nutrition_slot_sync`, the creation switch is never read on the sync path, and the unmarked payload and signature are byte-identical to the previous main (pinned with a captured literal). The full x2 review applied (not the ship-dark tier).
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-slot-carry`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (two seats on the first draft, 0 P0, 5 P1, 10 P2); round 2 (two seats on the post-round-1 plan, 0 P0, 3 P1, 8 P2: no defect in the mechanism, three holes in the test spec, and a lossless alternative to the item-marker rule, adopted); a one-seat delta round on the changed design (3 P1, 6 P2, 4 P3: unsigned item markers could not be delivered or reconciled, which led to SIGNING item markers; the alignment tests missed a two-entry shuffled slot; the pull-side regression of the rejected copy rule had no mutant); a final mechanical seat on the folded plan (converged, 1 P2 and 4 P3 folded). The size rule (4.12.1) did not fire: every round's new material was test spec and wording, not scope.
- **Ground truth:** `nutrition_slot_put` and `nutrition_slot_state` (migration 181: validates only `id k s la ca src n t`, stores `p_entries` verbatim; the LIVE `prosrc` md5 of both equals the file's, read-only catalog select on `dedsavbjuwgarrhphgnl`), `NslotEngine.buildPayload` / `NslotCloudRow.toLocalEntries` / `nslotCanonicalText` read in full, the RPC's `item_index` (slot-global, hence per-entry `ui`), merge rules 1-5 and the version-skew walk, the signature of the unmarked fixture captured at 95701aa09 (`c34d210e-33e8-55e5-bc7d-ed70352d329a`), the switch read (`SyncFlags.loggedUnknownMarkerEnabled`, global `HiveService.configBox`, never initialised in the sync harness), the docker image's `auth.uid()` (reads only `request.jwt.claim.sub`).
- **Build-time evidence:** 24 + 7 + 1 tests plus marker ops in the 500-seed convergence test; 26 live mutants all red (the first run of M26 was red only through the upgrade test, not through the shuffled test written for it: both entries now carry a marker); the convergence test's own ops mutated (M6, M8, M25 red); a docker mutant (migration 181 copy dropping `u`/`ui`) reddens the rehearsal; whole-project `flutter analyze --no-fatal-infos` with no warning or error; the 35 blast-radius test files (629 tests) and the registry gates green; CI green on the head the B-pass reviewed (`5d5b241f0`, sweeps ran); B-pass `docs/reviews/custom-food-slot-carry-bpass.md` (two seats, no P0 or P1, three P2 and eight P3, all folded or recorded; the folds are in the commit that carries this record).
