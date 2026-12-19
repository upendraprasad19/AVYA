---
branch: l4f2-constants
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 9
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4f2-constants-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4f-ii, the constants table (OI-538, OI-609)

- **Scope of this merge:** `test/contracts/server_constants_parity_test.dart` (every number a server function, a migration and the app both state, pinned to the app's own constant or function: shape pins, per-file scan pins, whole-line pins `kUseLines`, SQL body fingerprints, in-file mutants); `test/helpers/ts_string_lexer.dart` (one additive function, `tsCommentsBlanked`); `docs/architecture/coach-one-rule.md` (the six OI-609 rows become `test:` rows, a new `fn:ai-proxy` row); OI-609 archived; ledgers `coach-parity-l4f2.closure.yaml` and `coach-parity-l4f2-bpass.closure.yaml`; naming, process-invariants-detail and plan prose; the code-review skill's new "value pinned, use not pinned" sub-check. No `lib/` and no `supabase/` change; no deploy.
- **Plan:** `docs/plans/2026-12-01-coach-parity-l4.md`, "4f-ii normative spec, v1.2" and the paragraphs "build measurements" and "round 3 folds" to "round 9".

## Rounds (context-blind Sonnet seats; every claim checked against the code before folding)
- **Rounds 1-2:** v1.1 then v1.2 (scans with pinned counts in place of scattered literal pins).
- **Round 3 (seats E, F):** F converged; E found 4 P1 (SQL read in one spelling, the referral scan's allowed set and totals, constants pinned but not their uses, the plan-day pair read from the nearest literal), all verified and folded.
- **Rounds 4-9 (seats G to L, one seat each) and the founder-relayed outside read:** each found P1s of ONE class (a hand-written use pin open on one side); each fold opened the next hole. Round 7 (9 P1) changed the mechanism per the rule to remove the mechanism when rounds chase its symptoms: whole-line pins (`kUseLines`, now 218 lines in 12 sources and 6 SQL functions) plus SQL body fingerprints (6), the shape pins kept for their messages. Round 8 widened the name sets and ordered the comparison; round 9 (stopping rule stated in the brief) made two readers strict and pinned the plan line.
- **Convergence, stated plainly:** no plan seat was run after the round-9 fold. The converging read is the B-pass below (three fresh seats on the final code), which found no P0/P1. The residual limit (a new line naming none of the names, an alias) is stated in the test header.
- **Build:** every round's findings were read on the code first (one outside claim, a wrong yearly checkout price, was proved with a mutant on the unfixed code before the fix). Measured (rule 21): in-file mutants per group; Dart mutants on the real files, restored (yearly 366, `8 -`, `clamp(0, 8)`, `clamp(-1, 7)`, `proLimit = 4` -> 4 / 3 tests red; `codeApplied` +8 -> 3); with each mechanism neutered the first mutant of its tests reports an empty problem list.
- **B-pass (seats A, B, C on 2afc10fd3):** no P0/P1; 19 findings folded or verified clean (`docs/reviews/l4f2-constants-bpass.md`); the fold added a named missing-file refusal, a pin hint on every failure, `recruit` dropped from the referral keywords, the legacy-file removal note on OI-552 and the corrected migration number.
