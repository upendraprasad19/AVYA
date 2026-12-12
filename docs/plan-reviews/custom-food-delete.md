---
branch: custom-food-delete
plan: docs/plans/custom-food-delete.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-delete-bpass.md
---

# Plan Review - programme step 4b: delete a custom food, and the delete reaches the cloud (OI-577)

- **Scope of this merge:** `NutritionWriteService.deleteCustomFood` and `settleQueuedCustomFoodDelete` (under the one custom-food lock), a durable cloud-delete queue `PendingCustomFoodDeletes` (userBox, remove by (id, deleted_at_ms), an in-memory drained-id set), a drain `_drainPendingCustomFoodDeletes` inside `_syncCustomItems` behind a per-user `SerialSlot`, bounded requests (20 s), restore skips of queued and drained ids, create/edit cancelling a queued delete, the delete action and confirm in the edit sheet, the opt-out switch `disable_custom_food_delete` (debug builds only; removal OI-583), the G1 allowlist entry, blast-radius rules.
- **Not in this merge:** delete across devices (OI-580, founder's call with OI-579), votes surviving a delete (OI-581), retry on reconnect and late-landing requests (OI-582), the sign-out loss of an undrained delete (OI-253).
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations": merge each step once the required checks and reviews pass, short report after; live DB changes and function deploys need their own approval: none here); 2026-12-03: steps 3 to 6 do not wait for the coach board.
- **Blast radius:** platform (`sync/**`, `sync_service.dart`, `sync_flags.dart`, a new platform queue file; `docs/blast_radius.yaml`). Not ship-dark (default ON), so the full x2 review applied. Round 1 read the derived data-deleting scan: it covers `supabase/functions` only, so a Dart `.delete()` does not make the commit catastrophic.
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-delete`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1): 1 P1 (the drain judged a half-done delete without the writer's lock: a delete silently lost), 7 P2, 10 P3, all folded in v2. Round 2 (v2, told to assume round 1 missed things): 0 P0/P1, 8 P2, 3 P3, folded in v3. Round 3 (v3, a short re-read of the amended text): converged, 0 P0/P1, 5 P2, 12 P3, folded in v4. Findings by round are in section 6 of the plan; every fold was verified against code by me.
- **Ground truth:** live `pg_policies` (own-only delete policy), the DELETE grant to `authenticated`, no foreign key referencing `user_custom_foods`, 2 rows (read 2026-12-03); the sibling drains and queues read in full; `SerialSlot`, `SyncSkipIndex.commit`, G1 and its allowlist, `kNotSweptOpTypes` and its forcing test, the blast-radius engine and data-deleting tests, the postgrest builder (`PostgrestBuilder implements Future`) all read by reviewers.
- **Build-time evidence:** 76 mutants, 76 red (66 first, 10 after the B-pass; two survivors were test gaps, fixed); B-pass `docs/reviews/custom-food-delete-bpass.md` (two seats, no P0/P1, all findings folded in `40275c85a`); whole-project analyze 0 warnings; CI on the PR head recorded by `land_pr.sh` at the merge.
