---
branch: l4e3-form-cues
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e3-form-cues-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-iii, the coach gives the app's form cues; exercise history free (OI-538)

- **Scope of this merge:** `_shared/exercise_cues.ts` (the port of the app's ONE cue parser `exerciseCuesOf`, with
  Dart's trim and toString); `getFormCues` finds a row as the app's `getByExactName` does (exact name, else an alias;
  the partial stage removed), returns the four coaching fields through the port (breathing cue and warm-up added), and
  throws on a failed or capped alias read; two parity pairs (the description, the `exercise_name` text), the ON golden,
  the word list; `getExerciseHistory` tier free (founder decision 1) with the tile test, the history metadata test and
  the OFF golden's free `offered` lists; one fixture both languages run; the Dart seeded-library pin at exactly 2 reads;
  registry `server_form_cues_rule`, naming, CLAUDE.md rows, ai.md, ai-coach-detail.md, diagnose `4e3f1c`; the 4e2b7d
  Live section. Live: ai-proxy, ai-media-proxy and weekly-report redeployed after the merge.
- **Plan:** `docs/plans/2026-12-01-coach-parity-l4.md`, "4e-iii normative spec, v1" with its v1.1 fold.

## Rounds (context-blind Sonnet seats, two per round; every claim checked against the code before folding)
- **Round 1 (seats A, B) on v1:** both not converged. A-F1 / B-F2 P0 (the Dart seeded-library pin counts 3 reads),
  B-F1 P0 (the history metadata test pins `pro`), A-F2 / A-F3 / B-F3 P1 (the test-rewrite list: the first T3, T5, T10's
  partial leg, T11 and the try/catch), A-F5 P1 (Dart trim strips U+0085, Dart toString of a List / Map), B-F4 P1 (the
  word list is mandatory), B-F5 P1 (the count sites), A-F8 / B-F7 / B-F8 P2 (the description pair spans the whole
  text; the `exercise_name` text needs its own pair; a sentence the model can act on), A-F10 P3 (a row with nothing to
  show). Folded as v1.1; built on v1.1 (25 distinct mutants in 28 runs, all red).
- **Round 2 (seats A, B) on v1.1 + the build `ae89e136e`:** both converged, no P0/P1. R2A-F1 (P3, a real parity gap:
  the query and aliases trimmed with JS `trim`, now `dartTrim`, T18, two mutants red), R2A-F2..F4 (stated divergences,
  two fixture cases), R2B-F1 / F2 (P2 records: the registry.ts tier comment; `exercise_coaching_content` names the
  server port), R2B-F3..F7 (P3: mutant count, a plan line, this record, a recomputed cite). Folded as v1.2.
