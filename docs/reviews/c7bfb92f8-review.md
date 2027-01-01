---
reviewed_at: 2027-01-02T03:21:07+05:30
staged_against: c7bfb92f8e370a2e62352f2d057a47d5c8523a9f
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [own_reachability_scan, lost_behaviour_per_widget, repointed_tests, registry_rows, current_guidance_naming_a_gone_file, symbols_only_the_deleted_files_used, other_open_branches]
findings_count: 3
verdict: accepted
---

# Code review: 23 files the app cannot reach, PR 779

Verdict of the seat: converges; no P0, P1 or P2. Its own scan from the three entry points found 28 unreachable files on `main` and 5 here, exactly the ones the plan keeps.

1. **P3, docs.** `docs/naming_conventions.md` told `pr_series` apart from a widget that is gone. **Fixed:** the clause is out.
2. **P3, tests.** F26 now reads the Home card, which never had either string. **Fixed:** the test says so. Broken twice ("~340 kcal" and "PUSH DAY" as code in the Home card): one test red each time. The same text in a comment reddens nothing, because the test strips comments.
3. **P3, dead code from before this PR.** The rest timer's provider and its one `ref.watch`: nothing starts it. Goes in PR 3 (`ui-reuse-dates`), which already moves the lines and registry ranges of that file.

The seat did not trace every widget to what replaced it. Done afterwards with `git log -G "<Class>("`: no call was ever found for `MacroBar`, `WaterTracker`, `StatCard`, `DayCard`, `ExerciseSparkline`, `AnimatedCounter` and the menu item; the others lost their last caller between March and May 2026 in a redesign, and `FoodItemTile` in `0ed6722a6`, which deleted its only parent `MealSection` on purpose.

## Tuning entry

- **2027-01-02** - blast-radius account - 3 findings; 0 false_alarm; tuning: a deletion review makes its own reachability scan and names, per file, the commit that took the last caller away; a break written as a comment proves nothing against a test that strips comments.
