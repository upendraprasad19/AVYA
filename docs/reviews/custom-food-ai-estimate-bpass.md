---
reviewed_at: 2026-12-04T09:50:04+05:30
staged_against: custom-food-ai-estimate (PR 429, head 6de1ad71) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: the sheet, controls, tick seam and the sheet test; B: the pure rules, the estimator, the shared usage gate, the shared limits, the records and registry cites)
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, refactor_onto_shared_helper, source_grep_test_blindness, blast_radius_mismatch]
findings_count: 14
verdict: accepted
verdict_note: no P0, no P1; six P2 and eight P3; every code or test defect folded in the same batch with its own mutant, the rest are stated limits recorded in the diagnose doc; findings_count is seat A's 7 plus seat B's 7
---

# Code Review (B-pass) - "Estimate with AI" in the custom food sheet (programme step 6c, OI-558 item 4)

One round of two seats on `6de1ad71`. Client only: no migration, no Edge Function change.

## Seat A (sheet)

- **A1 P2 test weakness** (`custom_food_estimate_sheet_test.dart`): the double tap tapped an already-disabled button, so a flag set after the awaited gate stayed green (SingleFlight also held one call). Fix: the test now calls the `onTap` callback twice in one frame and asserts the second call is SILENT (no "Still estimating." notice). Mutant (flag not set before the gate): red. fixed.
- **A2 P2 test gap**: nothing asserted `invalidate(aiTextLogRemainingProvider)`. Fix: the provider is overridden with a build counter; asserted after a success and after a success with the sheet closed. Mutant (invalidate removed): red. fixed.
- **A3 P2 test gap**: the weight changing to ANOTHER valid value mid-call, the "differ a lot" notice and the request carrying the typed calories were untested. Fix: tests added (600 kcal shown, 200 stored; notice and nothing filled; request text contains "about 100 kcal"). Mutants (per-100 with the current amount; serving text with the request amount): red, red. fixed.
- **A4 P3 error sink**: `unawaited(tick(isPro))` had no error sink. Fix: `.catchError` reports through `ErrorTelemetry.recordNonFatal(reason: 'custom_food_estimate_tick')`. fixed.
- **A5 P3**: a weight cleared at the moment the answer lands discards the result (the unit was spent). Stated limit, the notice says tap again. verified_clean.
- **A6 P3**: calories known at the tap and erased during the call stay blank while macros fill; Save then asks for calories. Visible and self-correcting. verified_clean.
- **A7 P3**: typed calories 0 are "known" but send no hint. Save rejects 0. verified_clean.

## Seat B (rules, gate, records)

- **B1 P2 stale cite** (`docs/sot_registry.yaml`, `_confirmAndDelete`): the range was shifted by the first diff only. Fix: recomputed by anchor after the final edits (810-884); parity gate green. fixed.
- **B2 P2 wrong count**: three docs said "three call sites" or "third call site"; there are two client call sites of `food_text_analysis` (the mic feeds `analyse`). Fix: nested CLAUDE.md, OI-428, `supabase/functions/CLAUDE.md` and the diagnose doc now say the second call site. fixed.
- **B3 P2 stated limit**: a 200 with no usable estimate is billed by the server but not ticked (parity with the AI tab, which ticks only on success). Recorded as impact item 6 in the diagnose doc and in the nutrition row. verified_clean (server 429 is the authority; the chip errs high, never low).
- **B4 P3**: the shared gate's `onFree` now returns when the context is gone (it used a defunct context before); the plan's "byte-identical" was too strong. Recorded as impact item 7. verified_clean.
- **B5 P3**: diagnose front matter line cites stale (543 vs 574). Fix: recomputed. fixed.
- **B6 P3** (`custom_food_estimate.dart` `_clean`): a name made only of brackets, quotes or invisible characters sent an empty food name (a billed, invented answer); the 80-character cut could split a surrogate pair; zero-width and bidi characters were kept. Fix: `estimateNameUsable` gates the button, the cut backs off a high surrogate, zero-width and bidi characters are removed; 3 tests; mutants (surrogate guard removed, invisible strip removed): red, red. fixed.
- **B7 P3**: `food_ai_call_succeeded` is logged before the data shape is checked, and a non-throwing non-200 is classed serviceError even for a 429 (`functions.invoke` throws on non-2xx, unreachable). Same shape as the AI tab. verified_clean.

Mutants the seat named as surviving in the pure-rule tests (exact 2000 and 0.1 boundaries, the 105 and 1.4 thresholds, the typed-max line) are boundary pins of the SHARED limits that the Save validator already tests; the new tests here add the request-text cases only. Recorded, not changed.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-04** - blast-radius platform - 14 findings; 0 false_alarm; tuning: a sheet test that taps a button must call the `onTap` callback itself when the second tap is the case under test (a rebuilt-disabled InkWell makes the tap a no-op), and an async guard needs a probe that a second guard (SingleFlight) cannot answer for it.
