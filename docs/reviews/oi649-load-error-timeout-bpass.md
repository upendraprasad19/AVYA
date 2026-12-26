---
reviewed_at: 2026-12-07T19:20:00+05:30
staged_against: oi649-load-error-timeout (commit 2b8d0068e) vs main
blast_radius: account
reviewer: fresh-context-blind-sonnet-agent (adversarial B-pass)
lens_set: [writer_reader_drift, retry_and_timeout_semantics, error_classification_by_type, kill_switch_reachability, contract_test_soundness, registry_range_drift]
findings_count: 4
verdict: accepted
---

# Code Review (B-pass) - OI-649 failed load shows its error at once; cloud calls get a time limit

A fresh, context-blind Sonnet agent reviewed the committed change set (the provider retry rule,
the per-attempt `callFunction` limit, the admin and long-call callers, the two switches, tests,
registry and docs). No P0, no P1. Four P2 findings; every one was verified against the code and
fixed in this batch (CLAUDE.md 4.2: no deferrals).

## Findings and disposition

### P2-1 - registry line ranges stale after the edit - **FIXED**
`retryColdStart` 646-763 (now 645-770), `lib/main.dart` capture block 121-134 (now 122-135),
`delete_account_screen.dart` `razorpay_cancel_failed` 169 (now 171), `admin_dashboard_repository.dart`
1-38 (now 1-49), and 17 ranges into `nutrition_provider.dart` that move by 2 lines with the fix of
P2-4. All recomputed from anchors; `check_sot_registry_parity.dart` passes.

### P2-2 - the two switches were never read from a real configBox - **FIXED**
A mutant `!= true` -> `== true` stayed green because the pure tests passed the flag in. New
`test/contracts/oi649_switches_real_config_box_test.dart` (temp-dir Hive): absent / true / false for
both switches, delegation to the library's `defaultRetry` when engaged, a closed box reads as rule ON.
Four mutants (both getters flipped, the delegation removed, the unreadable-box fallback flipped) turn
it red.

### P2-3 - per-attempt limit and budget-not-clipped were asserted only indirectly - **FIXED**
`call_function_timeout_behavioral_test.dart` gains (a) a 502 answered after 300 ms then a hanging
re-send: 2 requests and at least 650 ms, which a limit around the whole loop (500 ms) cannot satisfy;
(b) a test seam `debugDefaultFunctionTimeoutForTest` showing the DEFAULT clips a plain call and never a
coach-budget call. The vacuous `isNot(contains('guard'))` and the flaky `lessThan(1000)` were removed
(the end-to-end test keeps `hits == 1` after 2 s, which a retrying rule fails). Mutants: a budget call
given the default (red), the limit moved around the whole retry loop (red).

### P2-4 - a timed-out AI food call showed "Please try a clearer description." - **FIXED**
`AiBreakdownNotifier.analyse` classifies by message text, so a `TimeoutException` fell through to the
description copy. It now answers `kFoodAiTimeoutCopy` ("The AI took too long. Please try again.") by
TYPE. Scan and cart auditor already say "Check your connection and try again", which is true for a
timeout, so they are unchanged. Test: `gateway_retry_cap_loopback_test.dart` (a slow server, the default
limit shortened by the seam: that copy, one send); the mutant removing the branch turns it red.

Informational (P3, no change): a `FormatException` is retried twice; PGRST301 is final; `fake_async`
lint info has precedent in the tree.

## Post-fix verification
- `flutter analyze` of the touched files: no issues; targeted tests green.
- Registry parity gate passes.

**Verdict: accepted.**

## Tuning entry
- **2026-12-07** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (a pure-function test of a flag proves nothing about the box it reads: ask for a real-box test for every kill switch; a limit test needs a case that distinguishes per-attempt from whole-loop).
