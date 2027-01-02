---
branch: seven-exercise-texts
date: 2026-12-26
plan: docs/plans/seven-exercise-texts.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/d43718a98-review.md
---

# Plan-review record: seven exercises say their amount in what they are counted in

**Ground truth.** Read at 29b71a895: every reader of `default_reps`, the seconds rule, the importer, the cloud seed generator and its last migration (191); a check of text against type over all 872 rows.

**Round 1** (context-blind, at 41c00064e; 0 P0, 0 P1, 0 P2, 5 P3; converged). The importer's output, the generated seed (seven tuples differ from 191) and the claim that picks do not depend on the text were each checked by the reviewer.
- P3-1, a hold taken from the picker of a running workout prints "30-60 secs": true, and older than this change. Fixed here: it comes in seconds as a planned one; a screen test, red with the old line.
- P3-2, "the library's other short stretches" say something else: true, the sentence is corrected; the text stays.
- P3-3, guards no test reaches: tests for a doubled id, a row without `before` and the Intent line. The `removed_in v33` check reads a file no test changes, as those of the earlier versions do.
- P3-4, OI-766's entry and the scope of the commit: both said now.
- P3-5, a saved template keeps its old text: true, said in the plan. No repair: it is the user's own list, and nobody's log is wrong.

**Round 2** (context-blind, at c08d6f843; 0 P0, 0 P1, 1 P2, 6 P3; needs changes). The generated SQL, its locks and its rollback were read and found right; of its eight breaks seven turned a test red.
- P2-1, the seed writes every column of every row, and nothing checked that the live table still equals 191: true. Checked now, read-only: equal in all 872 rows; the check is part of the live step, before and after, and the file and its rollback were rehearsed on a local table (plan, section 5).
- P3-1, a number in `default_reps` threw in the parser: true, it reads texts only now, as its twin in the plan engine does. P3-2, no test for an own hold's seconds in the picker: added, with "3 min rounds" and a number.
- P3-3, the warm-up's 30 seconds for Ankle Circles are never used: true, the sentence is gone. P3-4, EXERCISE_MEDIA.md said version 32: corrected. P3-5, "measured by the sweeps" without a measure, and no row in the registry: both answered. P3-6, two amounts in one week: said in the plan.

**After round 2.** The full tests on GitHub (fb70c03f7) reddened four recordings of generated plans: two of the 1,010 golden personas with a kill switch set, and some plans of the sweeps, hold one of the seven. That corrects round 2's "none of the seven is in a plan" (true for those personas with the switches as they ship). With the seven old texts put back into the generated plans all of them equal the old recordings (three golden files, the 28 sample keys and the twelve day-floor digests), so nothing but the text changed; the recordings are made again (plan, sections 3 and 6).

**Code review** (at d43718a98: 0 P0 to P2, 3 P3; accepted). The tier is platform, by the seed migration; a sentence about the golden personas is corrected; the test of the importer's record drops each of its three texts.
