---
branch: coach-injury-tags
date: 2026-12-26
plan: docs/plans/coach-injury-tags.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/0d75e2cf5-review.md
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

**Round 2** (context-blind, at f6cba7b20; 0 P0, 0 P1, 3 P2, 3 P3; needs changes). The answers of round 1 are true in the code; substitutes tagged for the part 419 to 0, skills, olympic lifts and jumps 70 to 0.
- P2-1, the level was read from `experience_level`, a key the profile does not hold, so everybody was ranked as a beginner: true, and the test had seeded the reader's own key. It reads `fitness_experience` now; the test uses that key, tries an advanced user, and checks that the app writes it.
- P2-2, Mountain Climber for a knee, Spot Jogging for a hip: true. Conditioning drills and jogging on the spot are never offered.
- P2-3, the ranking let strength become prehab or yoga: true. The same kind comes before the same movement, the same unit breaks the last tie; the numbers are in the plan, section 3.
- P3-4, breaks that stay green: tests for the level, `high_impact`, the category, the community copy in the look-up by name.
- P3-5, P3-6: the coach's sentence has its own row with the Deno test; the registry row and the two comments are corrected; the deleted own exercise is said in the plan.
