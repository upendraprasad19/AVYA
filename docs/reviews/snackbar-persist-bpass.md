---
reviewed_at: 2026-12-11T20:30:00+05:30
staged_against: 018b7c6f8 (committed three-dot diff origin/main...HEAD, CI green)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 2
verdict: accepted
verdict_note: Finding 1 fixed in this batch (docs/sot_registry.yaml); Finding 2 is a recorded decision (silent refusal), no change.
---

# B-pass review: snackbar-persist-and-slot-delete-sync (OI-676, diagnose 5f1c9e)

## Finding 1 — P2 — writer_reader_drift (inserted-lines sub-check)
- **file:line:** docs/sot_registry.yaml (14 stale `line_range` rows, plus 681-789 at l.3116)
- **claim:** the batch inserts a net +30 lines in `nutrition_write_service.dart` near line 754; only the 3 ranges the parity gate flagged were shifted. Every other range after the insert point kept its old number (parity checks bounds only), and 681-789 ended before the end of the owner-record code.
- **verification:** `git diff -U0 origin/main...HEAD -- lib/core/services/nutrition_write_service.dart | grep '^@@'` (cumulative +30 after line 767) against `grep -n 'file: lib/core/services/nutrition_write_service.dart' docs/sot_registry.yaml`.
- **suggested-fix:** map every cite of the file through the hunks.
- **status:** accepted. Fixed: 17 rows re-cited from the hunks (the 3 already-shifted rows skipped), 681-789 extended to 681-819; `check_sot_registry_parity` PASS; anchors spot-checked (`splitMealRows` 2036, `restoreFoodLog` 1081).

## Finding 2 — P2 — guard_without_its_mirror
- **file:line:** lib/features/nutrition/screens/nutrition_screen.dart:803 and :972
- **claim:** both callers drop the refused restore's `WriteResult`, so a tap after the window fades out silently.
- **status:** false_alarm. This is the recorded decision (a late UNDO restores nothing and says nothing); the reviewer did not reopen it.

## Lens coverage
1. writer_reader_drift: Finding 1; no lib or doc line cites beyond plans and reviews, which are historical.
2. function_exception_swallow: the diff adds no try/catch; the restore catch blocks are unchanged.
3. blast_radius_mismatch: lib/core/services + registry fit `account`.
4. secrets_in_tree: no key, token or URL added.
5. unawaited_no_error_sink: no new `unawaited`.
6. guard_without_its_mirror: undo window (expired, clock stepped back, the 30 s edge, re-delete refreshes the stamp, owner null, both callers) and the gate scan (depth 1, nested persist, `persist: true`, `persistent:`, strings/comments, raw strings, interpolation, `SnackBar.new(`) all handled; all 6 `SnackBarAction(` sites say `persist: false`.
7. missing_input: the gate fails on a missing `lib/` and on zero `SnackBar(`; the e2e test covers it and uses `runSpawn(dartBin(), ...)`.
8. asserted_fixture_value: the lib test asserts more than 100 bars (119 textual hits), 6 action sites in 5 files.

## Founder triage notes
Landing authorised by the founder in chat ("Full landing of snack bar", 2026-12-11).

## Tuning entry
- **2026-12-11** - blast-radius account - 2 findings; 1 false_alarm; tuning: none (the registry-range miss is the already-documented inserted-lines sub-check: the author fixed only the 3 ranges the gate flagged).
