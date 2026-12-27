---
reviewed_at: 2026-12-27T20:00:00+05:30
staged_against: e590a7fea
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
---

# Code Review — onboarding-plan-push (PR #705)

Fresh reviewer on `origin/main...f154e97d`, then again on the fix delta `f154e97d..e590a7fea` (accepted, no finding).
No P0, P1 or P2.

## Finding 1 — P3 — writer_reader_drift
- **file:line:** docs/sot_registry.yaml, concept workout_plan_row
- **claim:** the new reader entry took `scheduleWeeksBundle`'s `semantic` / `fields_read` lines.
- **status:** accepted, fixed

## Finding 2 — P3 — writer_reader_drift
- **file:line:** docs/sot_registry.yaml
- **claim:** line ranges after the inserted lines were stale (the gate flags only some).
- **status:** accepted, fixed (24 cites mapped through the diff hunks)

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/features/onboarding/providers/onboarding_provider.dart, `_sendPlanThenReload`
- **claim:** a re-onboarding whose overwrite guard failed open would push this phone's weeks over the cloud's at once.
- **status:** accepted, fixed (onboarding reads first too)

## Finding 4 — P3 — asserted_fixture_value
- **file:line:** lib/core/services/sync/sync_workout.dart, `sendPlanIfCloudHasNone`
- **claim:** the owner re-check, simulation guard, dead-token gate and telemetry had no test that could fail.
- **status:** accepted, fixed (tests added, each break run)

## Finding 5 — outside the diff — guard_without_its_mirror
- **file:line:** lib/features/onboarding/providers/onboarding_provider.dart, the flag delete after the upsert
- **claim:** an account change during the upsert cleared the owed-upsert flag of the account signed in since.
- **status:** accepted, fixed (`_clearPendingSync`)

## Tuning entry
- **2026-12-27** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none.
