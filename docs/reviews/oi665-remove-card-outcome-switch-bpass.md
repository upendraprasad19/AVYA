---
reviewed_at: 2026-12-09T08:20:00+00:00
staged_against: c53c91e2e
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, secrets_in_tree]
findings_count: 1
verdict: accepted
---

# Code Review (B-pass) - oi665-remove-card-outcome-switch

One fresh, context-blind Sonnet reviewer on `origin/main...c53c91e2e`; read-only.

## Finding 1 - P3 - writer_reader_drift (stale comment)
- **file:line:** `lib/core/services/coach_card_outcome_outbox.dart:87` and `:217`
- **claim:** two doc comments still said "the kill switch is set" after the switch was removed.
- **verification:** confirmed with `sed -n` and grep.
- **status:** accepted; the two clauses are dropped (comment only, no registry range affected: the file is cited 1-9999).

Everything else verified clean by the reviewer: every `sot_registry.yaml` cite of `sync_coach.dart` after the deleted line is shifted by one and lands on its anchor; no test reads the removed lines as source; the removed guards guarded nothing else (the owner, UUID and outcome guards stay; the old getter returned ON on a closed or throwing box, so removal is behaviour-identical).

## Founder triage notes
Not applicable (agent-run review, all findings folded).

## Tuning entry
- **2026-12-09** - blast-radius platform - 1 findings; 0 false_alarm; tuning: none (a removal of a switch should also drop every comment that names it: grep the words "kill switch" in the touched file, not only the key).
