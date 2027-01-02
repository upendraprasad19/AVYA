---
reviewed_at: 2026-12-29T16:05:00+05:30
staged_against: 8bc8f46ed22c60ab00059f1a9b5627680901f008
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
---

# Code review: first month 7, four small fixes

Two context-blind Sonnet reviewers: one over 2e1f01af0, one over 8bc8f46ed (its findings folded). No P0, P1 or P2.

## Finding 1 — P3 — the emoji test saw only the escaped form
- **status:** fixed (it looks for the raw character too)

## Finding 2 — P3 — two line numbers in prose pointed elsewhere
- **file:line:** docs/sot_registry.yaml (DayDetailSheet), docs/architecture/train-detail.md:79
- **status:** fixed (the numbers are gone, the names stay)

## Finding 3 — P3 — the contrast test left out `input` and `header`
- **status:** fixed (both in the list; measured 5.73 and 6.37)

## Finding 4 — P3 — a disabled button's label is easier to read than before
- **file:line:** lib/features/home/widgets/weight_log_sheet.dart:322, day_detail_sheet.dart:507
- **status:** no_change_needed (the gold fill tells the state)

## Finding 5 — P3 — places that dim with this colour alone dim a little less
- **file:line:** exercise_swap_sheet.dart:524, hold_roadmap_strip.dart:156, pro_pill_button.dart:68
- **status:** no_change_needed (both reviewers found the states still distinct); on the founder's list to look at on a phone

## Tuning entry
- **2026-12-29** - blast-radius account - 5 findings; 0 false_alarm; tuning: none.
