---
branch: oi665-remove-card-outcome-switch
plan: docs/plan-reviews/oi665-remove-card-outcome-switch.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi665-remove-card-outcome-switch-bpass.md
---

# Plan v1: remove the kill switch `disable_card_outcome_sync` (OI-665)

- **Execution mode (section 4.12.7):** INLINE in this worktree; the reviews and the B-pass are context-blind subagents.
- **Tier:** L by path (`lib/core/services/sync/**` is platform). The diff is a pure removal of a default-ON switch, so the review rounds ask only "does anything still depend on the switch, and is the behaviour with the switch OFF (the only live behaviour) unchanged".
- **Founder go:** 2026-12-09 ("check 1 passed" after the device check: apply and dismiss, sign out, sign in, the bubble reads "Applied." / "Dismissed."). Migration 206 and `ai-proxy` v138 have been live since 2026-12-08.

## Change

- `lib/core/services/coach_card_outcome_outbox.dart`: the constant `kDisableCardOutcomeSyncKey`, the getter `cardOutcomeSyncEnabled`, the header paragraph, and two of its three reads (`coachRestoredCardLink`, `CoachCardOutcomeOutbox.record`).
- `lib/core/services/sync/sync_coach.dart`: the third read, in `_pushCoachCardOutcomesPass`.
- Tests: the switch case of `coach_card_outcome_push_test.dart` (both the push test and the restore-link test), the switch test and the three-reads pin of `coach_card_outcome_writer_to_reader_test.dart`.
- Docs: the two nested CLAUDE.md rows, `docs/sot_registry.yaml` (text, and five `sync_coach.dart` ranges after line 652 moved up by one), `docs/naming_conventions.md`, `docs/architecture/sync.md`; OI-665 moves to `closed_issues.md`.

## Claims to verify

1. No other reader of the key or the getter exists in `lib/`, `test/`, `supabase/`, `scripts/` (grep is empty after the change).
2. With the switch absent the live behaviour is byte-identical to the switch-OFF-of-the-switch behaviour (the only behaviour a user ever had: the key is a debug-set `configBox` value, never set by the app).
3. Registry ranges for `sync_coach.dart` match the base's text shifted by one only after line 652.
4. The remaining tests still pin the writer, the push single-flight, the restore link and the outcome words.

## Review record

- **Round 1** (fresh reviewer, head `c53c91e2e`): CONVERGED, no findings; every claim verified against code (key sweep, lib diff only removed lines, registry cites, tests, board files). The two items it could not verify (the moved registry ranges, the exact OI block removed) were checked by the author against the base file.
- **Round 2** (second fresh reviewer, on the unchanged plan, different angle: behaviour with a closed or throwing config box, other tests that set the key, source-grep windows, Deno side): CONVERGED, no findings.
- **B-pass:** one P3 (two stale comments naming the switch), folded. Verdict accepted, `docs/reviews/oi665-remove-card-outcome-switch-bpass.md`.
