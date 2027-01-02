---
branch: oi553-cart-reply-shape
plan: docs/plans/oi553-cart-reply-shape.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi553-cart-reply-shape-bpass.md
---

# Plan Review — OI-553: the Cart Auditor reply has the shape the screen reads

- **Scope of this merge:** the ai-proxy `cart_auditor` branch asks the model for exactly the shape
  `cart_auditor_section.dart` reads and normalises every reply into it (`_shared/cart_reply.ts`); switch
  `DISABLE_CART_REPLY_SHAPE_RULE` (exactly `"true"`) restores the old prompt and reply byte for byte
  (`_shared/cart_reply_legacy.ts`, golden captured at `704c3cfe`). Diagnose `e5e737`. The client does not change.
- **Not in this merge:** the vision quota (OI-428), the image size, the model; the screen's copy and layout.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys authorised) and ruling (c), the coach / server and the app follow one rule.
- **Blast radius:** platform (`scripts/blast_radius_from_diff.dart` over the changed paths). Tier L (Edge Function
  prompt and response; CLAUDE.md 4.12.6): full x2, the ship-dark one-round tier does not apply.
- **Execution mode (decided at batch start):** inline, one worktree (`oi553-cart-reply-shape`, branched from `main`
  after Landing 3d-iii merged, because both touch `ai-proxy/index.ts` and `server_text_words.json`).
- **Plan rounds:** 3 context-blind Sonnet rounds, each on the plan after the previous round's folds.
  - R1 (code at `9d75edca`): NOT CONVERGED, 1 P1 (the new prompt and the old one in the forcing test's input set: the
    old one in an unscanned legacy file, the new one scanned), 3 P2 (unspecified inputs and an output invariant as a
    property test; behavioural switch choosers; a cross-language fixture), 2 P3. All folded into v2.
  - R2 (on v2): NOT CONVERGED, 0 P0/P1, 1 P2 (`is_healthy` read as a string literal so its entry stays seen), 3 P3
    (the success-stamp order, numeric-text scores with a sign, the widget test's overrides). Folded into v3.
  - R3 (on v3): CONVERGED, no P0/P1/P2; 3 optional P3 (recorded decisions D-2, D-3; Hive opened before the first
    pump), folded into v4.
- **Ground truth:** every claim re-read on the code before folding; at build time the old prompt literal measured
  free of backticks, `${` and backslashes (so its value is its bytes), and the existing source pins on the branch
  (`gemini_backoff_retry_test.ts`, `prompt_sites_sanitized.test.ts`, `row_model_label_test.ts`,
  `quota_refund_wiring_test.dart`) ran green.
- **Build-time evidence:** `_shared/cart_reply_test.ts` 14 green; the widget test 4 green; the forcing test 20 green;
  the whole Deno tree 2068 green apart from 2 `AddrInUse` (port 8000 held on this VPS, folders not touched); analyze 0
  warnings; 16 mutants, all red (diagnose `e5e737`).
- **B-pass:** accepted. Two seats on the CI-green head `387447ff` (no P0/P1; four P2 surviving mutants, four P3s),
  folded in `2e31d7a7`; a delta seat on the fold (no P0/P1; two P2 test gaps, three P3s), folded and mutated red in the
  delta-fold commit. Review `docs/reviews/oi553-cart-reply-shape-bpass.md`, closure
  `docs/audit/oi553-cart-reply-shape-bpass.closure.yaml`.
