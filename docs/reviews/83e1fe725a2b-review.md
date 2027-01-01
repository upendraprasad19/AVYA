---
reviewed_at: 2026-12-13T12:00:00+05:30
staged_against: 83e1fe725a2b
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
---

# Code Review - remove the Telegram coach channel (OI-683)

No P0 or P1. All findings were fixed after the review; the fixes were checked by the gate loop and the pin test, not by a second reviewer.

## Finding 1 - P2 - docs/OI board states false things
- **file:line:** docs/audit/open_issues.md (the OI-279 item 8, OI-297 residuals)
- **claim:** open entries still called the pull Telegram-labelled and the deleted bot a live writer.
- **status:** accepted, fixed

## Finding 2 - P3 - guard_without_its_mirror
- **file:line:** test/contracts/telegram_surface_removed_test.dart
- **claim:** the per-file allow-list let a coach-table read return inside a founder-operations file.
- **status:** accepted, fixed (lowercase table and column names denied in every non-test function file; mutant in founder-digest reddened 1 test). A new bot directory under another name is still not seen.

## Finding 3 - P3 - missing_input
- **file:line:** test/contracts/telegram_surface_removed_test.dart
- **claim:** a clone that once ran the bot keeps telegram-bot/ (ignored .env), so a directory-absent assert fails there.
- **status:** accepted, fixed (asserts the source files are absent)

## Finding 4 - P3 - process
- **file:line:** docs/plan-reviews/remove-telegram-coach.md
- **claim:** not staged.
- **status:** false_alarm: the record lands in its own later commit by design (code-review skill step 3).

## Finding 5 - P3 - OI closed before deploy
- **file:line:** docs/audit/closed_issues.md (OI-196, OI-476)
- **claim:** OI-683's "Done when" did not name the prod removal of the old sender.
- **status:** accepted, fixed

## Tuning entry
- **2026-12-13** - blast-radius platform - 5 findings; 1 false_alarm; tuning: none.
