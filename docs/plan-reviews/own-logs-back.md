---
branch: own-logs-back
date: 2026-12-25
plan: docs/plans/own-logs-back.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
---

# Plan-review record: "your own logs are back" asks for every part, and remembers it (OI-744)

**Round 1** (v2 and its draft, one seat without context): `needs-changes`, 0 P0, 0 P1, 3 P2, 5 P3: the protein card reads the saved diet plan, which was on no list; one guard had no test that needs it; nothing repaired a lost part inside the run and its cost was not measured. The answer was a new design: each part of the logs keeps its own mark in the box of its rows. **Round 2** (v3 and its draft, another seat, 10 breaks of its own): `needs-changes`, 0 P0, 0 P1, 3 P2, 7 P3: the answer was already yes while this start's restore still ran, the reminder card's preferences were on no list, three guards had no test. Every point and its answer is in the plan.
**Ground truth.** The cost was read from the error reports of the test accounts (14 days to 2026-12-24): 78 restores counted as good, 23 of them had lost at least one part of the own logs, 14 the food. The parts were taken from the reads of each fact and each suggestion.
**Convergence.** Round 2's points are answered in the draft, each with a test; 27 breaks of the final draft in a copy were all caught (one stayed green first and got its case). None is open.

**Live:** nothing on the server, no migration. The four pages that ask the question are switched off on `main`.
