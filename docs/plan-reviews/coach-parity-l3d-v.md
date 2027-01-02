---
branch: coach-parity-l3d-v
plan: docs/plans/2026-12-01-coach-parity-l3d.md
blast_radius: platform
review_rounds: 8
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3d-v-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3d-v: the chat reply rules reach the model (OI-538)

- **Scope of this merge:** defect D4 of the Landing 3d plan. `captainPrompt("chat")`'s suffix (founder observation 1,
  2026-09-18) never reached the model: no production code called `captainPrompt`. ai-proxy's first prompt part is now
  `chatPromptHead(chatSuffixOff || !isChatChannel)` (the manual plus the suffix on a chat turn); the suffix is built
  from lines (ON: no photo line, "unless a block below asks for more", one short question with no banned example, the
  /LOG and /SWAP line narrowed to a whole workout or ONE exercise swap whose details are missing, every exact reply line
  of a later block wins); both ICBF blocks ask once or point to /LOG (`workoutAsk`); ai-media-proxy opens with a
  60-word lead (`_shared/media_reply_lead.ts`); `createCustomTemplate` asks one confirming question (a tool-text pair
  under the text switch). Switch `DISABLE_COACH_CHAT_SUFFIX` (exactly `"true"`) restores the bytes before 3d-v (golden
  captured at the base `704c3cfe`); the suffix LINES follow `DISABLE_COACH_PARITY_TEXT_RULES`. Diagnose `c5e3a9`.
- **Not in this merge:** the Cart Auditor reply shape (OI-553, its own branch and record), Gate 50 (its own PR),
  Landing 4.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and deploys
  authorised), ruling (c) (coach and app follow one rule) and observation 1 of 2026-09-18 (short replies, no
  checklists, no tool names), which is the decision this piece wires.
- **Blast radius:** platform (Edge Function prompts). Tier L.
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** the suffix was reviewed in rounds 3-8 as part of 3d-iii; round 8 found a NEW P1 in it, so it was
  SPLIT into this piece (CLAUDE.md 4.12.1). Round 9 on the split piece: two P1s (the widened Compass sentence overrode the
  FREE / OLD_APP day-swap lines; photo replies could never meet the chat suffix) and five P2s, folded. Round 10 (3d-v
  only): CONVERGED, no P0/P1; four P2s and the P3s folded as plan text and pin lists (the `createCustomTemplate` anchor
  covering both sentences, the exact-reply-line clause made general, both ICBF call texts listed as repoints, the
  importer list), no design change.
- **Ground truth:** every anchor was re-read on `704c3cfe` before the build (the `promptParts` line, `isChatChannel`,
  the `let systemPrompt` and `asAuthoredPrompt(` counts, both ICBF sentences, the media persona literal, the
  `createCustomTemplate` description). The plan's "ai-proxy ranges recomputed" step found every ai-proxy entry at
  `1-9999` (none to recompute); two stale `captain_manual.ts` ranges were recomputed from their anchors.
- **Build-time evidence:** the four cells against the golden and an exact ON literal; the assembled chat prompt for a
  FREE, an OLD_APP and a PRO caller with the tile capability; 22 mutants, all red (diagnose `c5e3a9`); the near Deno
  tree and the two Dart contract files green.
- **B-pass:** accepted. Two seats on the CI-green head `31a0f53f` (no P0/P1; seven P2, two P3), folded in `4aa62e38`;
  a delta seat on the fold (no P0/P1; one P2, four P3), folded and mutated red in the delta-fold commit. Review
  `docs/reviews/coach-parity-l3d-v-bpass.md`, closure `docs/audit/coach-parity-l3d-v-bpass.closure.yaml`.
