---
reviewed_at: 2026-12-07T17:00:00+05:30
staged_against: 1f1b44b82
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, missing_input, asserted_fixture_value, blast_radius_mismatch]
findings_count: 3
verdict: accepted
---

# Code Review: web-obs-reports-graph (OI-645 part A2) at 1f1b44b82

One fresh context-blind seat (read-only command list), on the committed three-dot diff `origin/main...HEAD` of the head that CI passed
(`land_pr --ci-only`: `result: ci-green`, `sweeps: ran`). No P0, P1 or P2. The registry sub-check was asked for first and was done: the four
shifted `line_range` values of `nutrition_repository.dart` cover the same methods as before, no range after the deleted block was left
unshifted, and the two new reader rows are true of the code. (The seat counted one shifted range as a line short; the session read both
ends: `381-402` and `360-381` are both 22 lines and end on the same closing brace.)

The seat also confirmed by reading: `weightTrendWindow` returns the same list as before for every input (empty, one point, unparseable
dates, no window, ties on the cutoff day); `WeightProjectionLine` reads only `date` and `weight_kg`, oldest first, and draws nothing under
two entries; `istDateStr` on a UTC midnight names that same day on every device; Home passes no footer and keeps its "reached" row; the
old Reports chart had no PRO gate and the new card has none; no caller of a deleted symbol is left outside plans and review records; no
protection of a deleted test was lost. Not run by the seat (commands were read-only): the 18 mutants, which the session ran.

## Finding 1 - P3 - documentation
- **file:line:** docs/audit/closed_issues.md (OI-645, the "What" line)
- **claim:** the entry's original text says the Reports dots are display-only, while its Outcome and the code say a tap opens the photo.
- **verification:** read the entry; decision W7 superseded the original text.
- **status:** fixed in the commit that carries this review (a note on the "What" line).

## Finding 2 - P3 - maintenance
- **file:line:** lib/features/profile/screens/reports_screen.dart (`_buildNutritionCompliance`)
- **claim:** the method's two-line doc comment was deleted together with the weight chart helpers above it.
- **verification:** `git diff origin/main...HEAD` shows the two removed lines.
- **status:** fixed in the commit that carries this review (the comment is back).

## Finding 3 - P3 - behaviour at the edge
- **file:line:** lib/shared/widgets/weight_trend_chart.dart (the footer branch of `build`)
- **claim:** with a footer, the built-in "reached your goal weight" row is not drawn, so a Reports user at goal with one weigh-in day in a
  short range sees no sentence at all.
- **status:** no change. The old Reports screen had no such row either, and plan section 8 point 3 states the consequence under W9 (fewer
  than two weigh-in days in the range: no sentence). The distance line returns with the next day's weigh-in or a wider chip.

## Tuning entry
- **2026-12-07** - blast-radius account - 3 findings; 0 false_alarm; tuning: none. Asking for the registry spot-check first got it done this time. The seat's one arithmetic slip (a 22-line range read as 21) was caught by reading both ends: a reviewer's count is checked like any other claim.
