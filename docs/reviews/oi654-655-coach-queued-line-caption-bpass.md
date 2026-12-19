---
reviewed_at: 2026-12-07T20:40:00+05:30
staged_against: oi654-655-coach-queued-line-caption (commit 916638f19) vs main
blast_radius: account
reviewer: fresh-context-blind-sonnet-agent (adversarial B-pass)
lens_set: [writer_reader_drift, render_time_state_derivation, contract_test_soundness, registry_doc_drift]
findings_count: 6
verdict: accepted
---

# Code Review (B-pass) - OI-654 stale "Queued. Tap APPLY" line, OI-655 clipped unknown-values caption

A fresh, context-blind Sonnet agent reviewed the committed change set read-only. No P0 or P1. Two P2 and four P3 findings, every one verified against the code and fixed in this batch (second commit).

## Findings and disposition

### P2-1 - an executed action that changed nothing read "Applied." - **FIXED**
The card says "No changes were made" for the dispatcher's `nothing_changed` result, but the settled chat line said "Applied.". A `noChange` fact now exists (`ToolIntent.nothingChanged`, set in the same write as `executed`), worded "No changes were made."; a mix with applied reads "Applied in part.". Tests: `queued_line_settlement_rules_test.dart`.

### P2-2 - the partial outcome flipped to "Applied." after the 5-minute prune - **FIXED**
`outcomeNote` lives in provider state only, so once the intent was pruned the marker alone said "applied". The settle now reads `CoachActionLog.storedResultOf` (the last three list-applying actions of the last 24 hours) when the marker is set and the intent is no longer executed in provider state. Residue stated in the diagnose doc: past that window there is no record. Test: `coach_queued_line_log_fallback_test.dart` (real Hive, the real log writer).

### P3-3 - a turn that failed after the cards were registered left orphan cards - **FIXED**
The three reply sites now track the ids they registered, and `PendingToolIntentsNotifier.retractPending` takes back the ones still pending in the catch. Tests: provider test and a source pin in `coach_queued_reply_order_test.dart`.

### P3-4 - whitespace collapse across a stripped character - **FIXED**
`Tap ** APPLY` collapses to one space as on the server (`lastWasSpace`). Test in the rules test.

### P3-5 - pre-filter and comment - **FIXED**
A cheap "apply" pre-filter runs before the scan; the kill switch is read only after a match.

### P3-6 - neighbouring registry ranges were stale - **FIXED where touched**
The concept's entries use the whole-file range; the gate checks bounds only.

## Checked and clean
The link is written in the same put as the reply (no window); the registration precedes the bubble at all three sites; no stored text is rewritten; the sign-out residue is stated and filed (OI-663).

**Verdict: accepted.**

## Tuning entry
- **2026-12-07** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (a state shown from a provider that is pruned needs a stated source for what remains after the prune; a function that registers things before a try needs the matching undo in the catch).
