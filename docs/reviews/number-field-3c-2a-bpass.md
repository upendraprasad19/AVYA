---
reviewed_at: 2026-12-15T08:13:40+05:30
staged_against: 4204ba9f7
branch: number-field-3c-2a
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 3
verdict: accepted
verdict_note: 0 P0/P1; two P2 test gaps closed and mutation-proven; the doc nit written into the train CLAUDE.md row
---

# B-pass: the set row on the shared number field (PR 526, number-field 3c-2a)

The reviewer saw no conversation context. It reviewed `git diff origin/main...HEAD` at `4204ba9f7`, with CI green on that head (sweeps ran). It ran 14 mutants in an archive copy and did not touch the worktree:
- 10 turned red;
- M13 (`kmTooFar` drops `.trim()`) is an equivalent mutant, because `double.tryParse` trims;
- M7, M8 and M12 survived (Findings 1 and 2).

Checked and found clean:
- text the app writes into a box stays editable under the new limits, because the formatter raises each limit to the old text's own digit counts;
- `_limits` matches each logging type, and the row re-limits on rebuild;
- focus nodes, their listeners and the dispose order;
- semantics (no new node);
- the flag-OFF validator matches the live one, and both use one reps message.

## Finding 1 (P2, test gap): the KM and MIN boxes' 2-decimal limit was untested
- **file:line:** `lib/features/train/widgets/set_input_row.dart` (`_limits`, distance and decimal duration)
- **fix:** the card test 'the cardio MIN and KM boxes take 2 decimals' types `12.25` (kept) then `12.255` (refused) into each box.
- **mutation:** KM decimals 2 to 1 (M7) and MIN decimals 2 to 1 (M16) each make 1 test red.
- **status:** fixed

## Finding 2 (P2, test gap): the exact bound in the three helpers was untested
- **file:line:** `lib/features/train/services/log_exercise_logic.dart` (`timedSecondsTooLong`, `cardioMinutesTooLong`, `kmTooFar`)
- **fix:** the logic group 'set bounds are inclusive' pins 21600 s / 360 min / 300 km as allowed and 21601 / 360.5 / 300.01 as refused.
- **mutation:** `>` to `>=` in each helper (M8, M12, M15) makes 1 test red each.
- **status:** fixed

## Finding 3 (nit): the typed-box tap change was undocumented
- **claim:** a box the user already typed in now selects all on the focusing tap (before: a caret). This is by design, following the 3a rule, but it was not written down.
- **fix:** the train CLAUDE.md `set_row_number_boxes` row says so.
- **status:** fixed

All mutants were applied with an asserted single match and restored afterwards (`git diff` clean). Each failure was a test failure, not a compile error.

## Founder triage notes
None needed: no P0/P1.

## Tuning entry
- **2026-12-15** - blast-radius account - 3 findings; 0 false_alarm; tuning: none (the bound-inclusivity and per-box-limit gaps are the same shape as 3c-1's Finding 2).
