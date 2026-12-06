---
branch: weight-photo-device-wipe
scope: weight photo timeline, slice 1b PR 1 (the wipe of on-device progress-photo files by the auth session)
date: 2026-12-06
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/d2dc3eebb-review.md
---

# Plan-review record: weight photo timeline, slice 1b PR 1 (account)

Plan `docs/plans/weight-photo-device-wipe.md` (sections 8 and 9 binding, build record in
section 10); programme board `docs/plans/weight-photo-timeline.md` (founder decision D3). Tier
L by path (`lib/core/services/supabase_service.dart`), execution inline. Not a bug fix (no
diagnose doc). No migration, no Edge Function, no server change.

## Scope

`lib/core/services/progress_photo_files/progress_photo_file_sweep.dart` (the rule, the sweep,
one serial queue, the binder) and its attach in `SupabaseService._doInitialize`. Nothing writes
photo files yet: the cache is the next PR, with its own plan and two rounds.

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- The whole-slice plan (`docs/plans/weight-photo-device-store.md`) failed two rounds (3 P1: a
  token-based trigger emptied a signed-in user's files at a cold start, missed an anonymous to
  anonymous sign-out, and could poison the auth provider; then 1 P1: no readiness signal, and
  starting Supabase from `app.dart` breaks the cold-load route). Split per root CLAUDE.md
  4.12.1: this PR is the wipe alone.
- **Round 1 of this plan: converged** (5 P2): the placement of the attach, not the `ready`
  input, protects a cold start; no raw error reported; link and root hardening; lower-case
  owner; evaluations coalesce.
- **Round 2 (on the post-round-1 plan): converged** (6 P2): the exact shape of `evaluate()`;
  every event test awaits the queue after attach; only a real directory named the user is
  kept; sanitized telemetry; a real-client test of an expired session restored offline.

## Ground truth

Both rounds read gotrue 2.27.1 and supabase_flutter 2.17.1 for the session facts; the B-pass
read them again. 45 new tests; 39 mutations by the author (38 red, 1 backed by the queue's own
catch), 2 more for the B-pass fixes (both red).

## B-pass

`docs/reviews/d2dc3eebb-review.md`: head `d2dc3eebb`, CI green. 3 findings, all P3: a linked
root had no test (fixed, mutated, red); the queue had no bound on one task (fixed: 2 minutes,
mutated, red); an undecodable stored session empties the cache (accepted: cache loss only).
