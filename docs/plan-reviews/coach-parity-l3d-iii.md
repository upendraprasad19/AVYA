---
branch: coach-parity-l3d-iii
plan: docs/plans/2026-12-01-coach-parity-l3d.md
blast_radius: platform
review_rounds: 9
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3d-iii-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3d-iii: the coach's server texts name only what the app sends (OI-538)

- **Scope of this merge:** the server texts that named snapshot keys the app never sends (D1), facts the app does not
  state (D2: a fixed price in every build, "Voice notes to coach" as a PRO unlock) and the 3a/3b keys the texts were
  silent on (D3) are rewritten at their source: the captain manual (`PARITY_MANUAL_NEW`), the ai-proxy
  anti-fabrication rule (first moved unchanged into `_shared/ai_proxy_prompt_parts.ts`, commit 1) and 13 tool texts (12 at build, the
  `getExerciseHistory` description added by the B-pass).
  Switch `DISABLE_COACH_PARITY_TEXT_RULES` (exactly `"true"`) maps each back to its pre-3d-iii bytes (goldens captured
  at the base `db5ca20c`). A forcing test (`test/contracts/server_text_snapshot_paths_test.dart`) resolves every snapshot
  path and snake_case word in the texts against a snapshot built through the app's writers. Diagnose `e2b7d4`.
- **Not in this merge:** the chat suffix (3d-v, its own branch and record), the Cart Auditor reply shape (OI-553, found
  by this landing's forcing test, its own piece), Landing 4.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** platform (`scripts/blast_radius_from_diff.dart` over the changed paths). Tier L (Edge Function
  prompts).
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** 9 context-blind Sonnet rounds on the Landing 3d plan (code read at `97a6fa2a`), each on the plan
  after the previous round's folds. Rounds 1-2 found P0/P1 and split the unit into 3d-i / 3d-ii / 3d-iii (later 3d-iv
  and 3d-v). Rounds 3-7: 3d-iii P2/P3 folds (the planned-vs-logged source, the 8-combination golden, the
  FIRST-match legacy variant, the price per purchase mode, the OFF strings in one module). Round 8 found a NEW P1 in the
  chat-suffix part, so the suffix was SPLIT to 3d-v (CLAUDE.md 4.12.1). Round 9: 3d-iii CONVERGED once its two statement
  P2s were folded (handler result notes are ON-only; the OFF byte-identity claim names the manual, the anti-fabrication
  text and the declarations only). Round 10 (3d-v) confirmed the 3d-iii seams.
- **Ground truth:** every claim was re-read on the code before folding; the build re-measured every anchor at
  `db5ca20c` (the plan's "15 ai-proxy ranges" were measured as 12 entries, all `1-9999`: none to recompute).
- **Build-time evidence:** commit 1 a pure move proven byte for byte; commit 2 OFF equal to every golden (manual x8,
  anti-fabrication, declarations x4, offered lists); the whole `_shared/` Deno tree 1100+ green apart from the planned
  3d-i golden repoint; mutants M1-M11 and P1-P9 all red (diagnose `e2b7d4`).
- **B-pass:** accepted. Three seats on the CI-green head `8cba5d44` (1 P1, 10 P2, 7 P3), all folded in
  `befd868f`; a delta seat on the fold (no P0/P1; 1 P2, 3 P3), folded and mutated red. Review
  `docs/reviews/coach-parity-l3d-iii-bpass.md`, closure `docs/audit/coach-parity-l3d-iii-bpass.closure.yaml`.
