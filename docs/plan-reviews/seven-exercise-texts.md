---
branch: seven-exercise-texts
date: 2026-12-26
plan: docs/plans/seven-exercise-texts.md
blast_radius: account
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: seven exercises say their amount in what they are counted in

**Ground truth.** Read at 29b71a895: every reader of `default_reps`, the seconds rule, the importer, the cloud seed generator and its last migration (191); a check of text against type over all 872 rows.

**Round 1** (context-blind, at 41c00064e; 0 P0, 0 P1, 0 P2, 5 P3; converged). The importer's output, the generated seed (seven tuples differ from 191) and the claim that picks do not depend on the text were each checked by the reviewer.
- P3-1, a hold taken from the picker of a running workout prints "30-60 secs": true, and older than this change. Fixed here: it comes in seconds as a planned one; a screen test, red with the old line.
- P3-2, "the library's other short stretches" say something else: true, the sentence is corrected; the text stays.
- P3-3, guards no test reaches: tests for a doubled id, a row without `before` and the Intent line. The `removed_in v33` check reads a file no test changes, as those of the earlier versions do.
- P3-4, OI-766's entry and the scope of the commit: both said now.
- P3-5, a saved template keeps its old text: true, said in the plan. No repair: it is the user's own list, and nobody's log is wrong.
