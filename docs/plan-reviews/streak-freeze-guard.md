---
branch: streak-freeze-guard
plan: docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/streak-freeze-guard-208-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md
---

# Plan review - the streak-freeze direct-write guard (migration 208, OI-674)

- **What:** one trigger on `public.user_progress` that keeps the stored freeze columns, ownership flag, gap date and version against a
  direct client write and refuses a direct delete of a server-owned row. It closes findings H-01, H-02, H-03, H-23 and H-25 of the deep
  review of PR 501. The design and its reasons are in that report (section "Server: direct writes") and in the migration's header.
- **Founder go (2026-12-12):** "go granted for guard trigger and minting OIs". Applied live at 18:44 IST.

## Rounds

1. **Delta seat G (2026-12-11)**, context-blind, on the draft, with its own container: found the delete-then-insert bypass (H-23), the
   version lowering (H-25) and a misleading case label (H-24). All three were fixed in the draft; 21 mutants, all red.
2. **Seat H (2026-12-12)**, context-blind, on the applied file: byte compare with the reviewed draft (header only), the parts added after
   round 1 (the delete refusal, the version kept on UPDATE, the INSERT-only clamp), every deleter and direct writer of the table, an FK
   cascade experiment (a cascade is not blocked), PL/pgSQL return paths. No defect in the migration. One note that is the open OI-627
   (TRUNCATE), three harness gaps closed (G8b, G13 with the code, G13e).

## Ground truth

Read from the live project (read-only) before the draft was written: the column types, the CHECK on the count, the four own-row policies,
the table grants, no other trigger on the table. Read after the apply: the trigger definition with its role condition, `prosecdef`, the
empty search path, no EXECUTE for `anon` or `authenticated`. Rehearsed on the exact file by `test/sql/streak_settle_local.sh` (138 checks).
