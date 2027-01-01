---
branch: oi701-vegan-tags
date: 2026-12-18
plan: docs/plans/coach-one-rule-batch5.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/023bfc87b-review.md
---

# Plan-review record: eight doubtful vegan tags (OI-701)

Plan: `docs/plans/coach-one-rule-batch5.md` (section OI-701, plan v3). Execution mode: inline, one worktree, PR #571; the cloud apply follows in its own PR. Platform tier (the coach's fixture under `supabase/functions/_shared/`).

## Founder direction (chat)

- 2026-12-18: "all 6" to the question of which of six doubtful vegan tags to remove (asked one question at a time, each food's usual animal product named). The Thai curries item is three rows, so eight rows.
- 2026-12-18: reviewed and rehearsed fixes of library data need no separate go; this change was asked and decided anyway.

## Plan review rounds (context-blind seats)

- **Round 1 (v1, with the draft diff): CONVERGED** with three P3 wording notes (a migration number not yet on main, a row count derived nowhere, a stale test count), folded into v2. The seat ran the nutrition folder and the changed contracts (478 + 118), the Deno tools (562), four mutants of its own on the draft, and the rehearsal (10 of 10).
- **Round 2 (v2): NOT-CONVERGED** on one P2 (the release order stated backwards: the cloud moves first, the Android app at the next APK) and three P3 (the nutrition CLAUDE.md seed version, a stored diet plan keeps a food until regenerated, a test count). Folded into v3; the same seat re-read v3 and answered CONVERGED.

## Ground truth

Read-only live read 2026-12-18: the eight rows present by name and cloud id, `is_veg` true, `is_vegan` true.

## Build and proof

Seed version left at 12 (11 tests red); four draft mutants (pin test red each); the guard dropped (rehearsal: 3 FAIL lines). CI green on `023bfc87b` with the plan-generator sweeps run.

## B-pass

`docs/reviews/023bfc87b-review.md`, an independent seat after green CI, with its own mutants (a ninth row flipped: 2 tests red; the fixture row of F1222 back to vegan: the Deno test red; a re-record leaves the fixture byte-identical): three P3, two fixed, one stated. Accepted by the coordinator under the 2026-12-16 direction.

## Next

Apply the draft (mint the number, cp, cmp, rehearse that file, apply, ledger, delete the draft, re-point the pin and rehearsal, close OI-701), after PR 570 (migration 213) is on main.
