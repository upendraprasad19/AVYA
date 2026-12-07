---
reviewed_at: 2026-12-07T09:47:17+05:30
staged_against: fa430aa4e887b50022a8fdefac906ca4cc6d7ca5
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, coach_app_parity, writer_reader_drift, behaviour_worse_than_replaced, vacuous_test, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow, blast_radius_mismatch]
findings_count: 3
verdict: accepted
verdict_note: no P0 / P1 / P2; three P3, all fixed in the follow-up commit on the same branch (two contract line cites off by one, a handler test that could not tell an absent goal from a defaulted one, a missing separator in two registry rows). The reviewer ran 221 Deno tests and the Dart parity test as a baseline and twenty mutations of its own (three of them on the app's rule against the Dart parity test): eighteen red, one runtime-equivalent, one survivor that became finding 2 and is red after the fix
---

# Code Review — fa430aa4e (OI-638 unit 2, the two near-goal pushes ask the app's rule; PR 466)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green (the plan-generator
sweeps were out of scope for this diff). A fresh Sonnet reviewer with no context of the build.
Nothing is deployed.

## Finding 1 — P3 — writer_reader_drift (inserted lines)
- **file:line:** docs/snapshot_contract.yaml:912, :920
- **claim:** two reader cites of `morning-alert/message.ts` (the reads of `current_weight_kg` and `target_weight_kg`) stayed at 70 and 71; the import added at line 5 moved them to 71 and 72. The gate allows 15 lines of slack, so nothing failed.
- **verification:** `sed -n '71,72p' supabase/functions/morning-alert/message.ts`
- **status:** fixed

## Finding 2 — P3 — vacuous_test (a case that does not discriminate)
- **file:line:** supabase/functions/streak-guardian/index_test.ts (the handler case with no goal)
- **claim:** 77 against 78 with no goal is near under "no goal" and under a defaulted `build_muscle` alike; the mutant `?? "build_muscle"` at `streak-guardian/index.ts:423` left every test green.
- **status:** fixed: handler cases 78.9 and 77.1 against 78 with no goal, and 78.9 with an empty `profile`; the mutant is red (1 of 75)

## Finding 3 — P3 — docs
- **file:line:** docs/operations/CRON_REGISTRY.md rows 015 and 061
- **claim:** the added sentence was glued to the previous one without a full stop.
- **status:** fixed

## Lenses with nothing to report
The `typeof` guard is runtime-equivalent to `Number.isFinite` (verified); the Dart parity test reads the same fixture file and reddens on three mutations of the app's rule; all 64 fixture cases and the gaps recomputed by hand; `snap.profile` as a string, array, number or null does not throw; the OI board diff removes only the OI-638 entry and appends it to the closed archive; no secrets, unawaited calls or swallowed exceptions.

## Reviewer mutations
Twenty. Red: the `Number.isFinite(latest)` guard dropped (1), positive halves rounded down (3), the Build arm off by one (4), `weightGapTenths` arguments swapped inside the port (21), the `target <= 0` guard dropped (4), the gap sign flipped (30), a `?? "lose_fat"` default at the morning alert (4), the goal read from `profile.primaryGoal` (5), `goal` removed from the streak destructure (4), the streak handler reading the goal from the top level (1) or passing `undefined` (1), the check moved to the every-10-day milestone (5), the morning alert's arguments swapped (5), its weight read from another key (6), `&& !targetReached` turned into `|| targetReached` (6); on the app's rule against the Dart parity test: window 0.4 (21), the Cut arm reversed (6), `round` to `truncate` (21). Equivalent: the `typeof` line dropped. Survivor: finding 2.

## Founder triage notes
None needed.

## Tuning entry
- **2026-12-07** - blast-radius platform - 3 findings; 0 false_alarm; tuning: none to the lenses. A handler-level "absent value" case must use an input on which the absent value and each plausible default give DIFFERENT answers; pick it from the rule's arms, not from the unit test's fixture.
