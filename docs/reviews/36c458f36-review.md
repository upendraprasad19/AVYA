---
reviewed_at: 2027-01-02T09:14:01+05:30
staged_against: 36c458f369d0a6aeeaea395ddfbda2bd1ed49249
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [every_call_old_against_new_by_script, sheets_that_paint_themselves, handle_spacing, lost_comments, registry_rows, repointed_tests, merge_with_the_open_branches]
findings_count: 5
verdict: accepted
---

# Code review: one way to open a sheet, PR 784

Verdict of the seat: no P0, no P1. All 76 calls keep their height, drag, colour, type and answer, except the approved corners and the workout time list's colour.

1. **P2, the forgot-password sheet kept corners of 20.** It paints itself. **Fixed**, and `test/contracts/sheet_corners_test.dart` now finds any sheet with its own corner size.
2. **P3, a reason was lost** (why the measurements sheet is tall). **Fixed.**
3. **P3, the swap sheet's handle is 1 px higher.** The standard handle, as approved. Kept.
4. **P3, a comment named the old function.** **Fixed.**
5. **P3, the catalogue did not name the handle's `top`.** **Fixed.**

At the merge: PR 780 and 783 touch the same files and registry rows; the rows are mapped again and compared by text.

## Breaks

Three, one test red each: a fixed space above the handle, a wider handle, a sheet with corners of 20.

## Tuning entry

- **2027-01-02** - blast-radius account - 5 findings; 0 false_alarm; tuning: when a shared opener sets the shape, look separately at the sheets that paint themselves: the opener cannot reach them.
