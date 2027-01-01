---
reviewed_at: 2027-01-02T04:05:06+05:30
staged_against: 9b1e44475704ca55cc7f65ffe4830a6d72b7b7b5
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [every_removed_list_by_script, index_expressions, renames_hitting_other_names, registry_rows_by_text, import_order_and_layers, missed_copies, merge_with_the_open_branches]
findings_count: 4
verdict: accepted
---

# Code review: one list of month names and one of weekday names, PR 780

Verdict of the seat: converges; no P0 or P1. By script: 46 lists removed, all identical to the shared ones; every index unchanged; 70 of 71 registry rows point at the same text, the last is finding 2.

1. **P2, merge.** PR 779 lands first and moves two of the same `TemplatesNotifier` rows in `docs/sot_registry.yaml`. Neither side's numbers are right after the merge. **At the sync with main:** the rows are mapped again from the merged code and compared by text.
2. **P3, registry.** `formatDateKey` went from the body line to the line of its declaration. **Kept:** the row names the function, and the parity gate looks for that line.
3. **P3, tidiness.** The import stood above the header comment in the copy files, and one file had two blank lines. **Fixed.**
4. **P3, counts.** "48 places" in the test and "each formatter compared" in the plan. **Fixed:** 46, and what was really compared.

The seat did not break the new test. Done before the review: two names swapped in each list, two tests red each time.

## Tuning entry

- **2027-01-02** - blast-radius account - 4 findings; 0 false_alarm; tuning: for a mechanical move over many files, compare by script (content, index, registry row by text) and run `git merge-tree` against every open branch that lands first.
