---
branch: coach-injury-tags
date: 2026-12-26
plan: docs/plans/coach-injury-tags.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: in_review
---

# Plan-review record: the coach's injury swap reads the library's injury tags

**Ground truth.** Read at 29b71a895: the planner, its two callers (`InjuryModifyDiff`, the dispatcher), the two copies of the tag rule in the plan engine, the tags of all 872 rows, the parts' tokens.

**Round 1** (context-blind, at d6cf830ca; 0 P0, 1 P1, 3 P2, 3 P3; needs changes). The reviewer ran the old and the new planner over 24 plans and 13 parts: unsafe substitutes 194 to 0, marked exercises left in silence 487 to 0; and the two folded copies against the new function over 20,000 random cases: no difference.
- P1-1, an untagged community copy can win over a checked row of the library: true. A substitute comes from the app's own library only.
- P2-2, 28 of 100 substitutes are rows the plan would never pick (27 before): true, and poor coaching. The candidates are ranked by rules the app has: core list for the level, same movement, `InjurySubstitutes`; skills, olympic lifts and jumps are out.
- P2-3, chest and upper back strip more of a day than the other parts: true, said in the plan (section 3); the plans made afterwards do the same.
- P2-4, the tool's sentence: corrected in this change, with its old words behind the parity switch; the `test:` row names the new test.
- P3-5, a planned row whose id left the library: judged by the library row of its name, with a test.
- P3-6, loose sentences and stale cites: corrected.
- P3-7, breaks that stay green: the rule's letters have a test now; the selector's and the query's copies are held by `injury_safety_tags_v13_behavioral_test` and `injury_recheck_v14_contract_test`.
