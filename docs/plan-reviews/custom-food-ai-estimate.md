---
branch: custom-food-ai-estimate
plan: docs/plans/custom-food-ai-estimate.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-ai-estimate-bpass.md
---

# Plan Review - programme step 6c: "Estimate with AI" in the custom food sheet (OI-558 item 4)

- **Scope of this merge:** a client-only feature. One shared usage gate (`passesFoodTextUsageGate`) for the Log Food AI tab, its mic and the new button; the pure estimate rules (`custom_food_estimate.dart`) inside the Save validator's own limits (now shared constants in `custom_food_rules.dart`); `CustomFoodEstimator` (the same `ai-proxy` `food_text_analysis` body as the AI tab, one AI text log); the sheet button with the in-flight flag set before the awaited gate, fill-only-blanks as CLEAN fields, discard on a changed food, the counter tick for every succeeded call even when the sheet closed; diagnose `8c4f2e`.
- **Not in this merge:** a sharing gate for an AI-filled food (dropped: a fill is cosmetic; the founder may veto and ask for a persisted provenance flag plus a share block); the lock of an approved food (4c, OI-588); a logged entry remembering unknown values and the unit (6d, OI-587); sharing an ml food (6e, OI-590); the AI food log and coach reading saved values (step 7, which must keep this call out of any saved-name lookup); the OI-428 decision on `spendsQuotaPerCall`; the device check.
- **Founder decisions:** the programme of 2026-12-01 (merge each step once the required checks and reviews pass; a live DB change and a function deploy each need their own go; neither is part of this step: no migration, no deploy).
- **Blast radius:** platform, by the classifier run on the real file list (a `supabase/functions/CLAUDE.md` doc row and the registry are in the diff). Not ship-dark: there is no kill switch, so the full x2 review applied.
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-ai-estimate`), fresh Sonnet reviewers.
- **Plan rounds:** two rounds, each on the post-previous-round plan; v1 to v3. Round 1 found that extracting the classifier would redden `food_ai_telemetry_retry_test`, that `_passesUsageGate(` is pinned by name, the OI-428 stance, setState after await, the bounds vs the validator and a cosmetic share gate. Round 2 found text and sequence defects only.
- **Ground truth:** the live trigger `trg_food_text_rate_limit` and the 429 body (the token `food_text_daily_limit_reached` never reaches the client), `ai-proxy` has no reply normaliser, the Save validator's limits, the sheet's clean/dirty seed-text rule of 6a, `UsageCounterService.canUse` / `increment`, the pins on `_passesUsageGate`.
- **Build-time evidence:** four new Dart test files (three contract files and the sheet test); sheet mutants (name guard, in-flight flag, typed-field guards as a pair, stored per-100 value, tick behind a mounted check, invalidate removed, the two amount swaps) all red with the single-guard pair documented; whole-project `flutter analyze --no-fatal-infos` with no warning or error; B-pass `docs/reviews/custom-food-ai-estimate-bpass.md` (two seats, no P0 or P1, six P2 and eight P3, folded in the same batch).
