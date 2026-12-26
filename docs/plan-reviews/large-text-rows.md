---
branch: large-text-rows
date: 2026-12-25
plan: docs/plans/large-text-rows.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/223f35c77-review.md
---

# Plan-review record: rows that run past the edge with large system text (OI-363, OI-455, OI-687, OI-715, OI-716)

**Round 1** (v2 and its draft, one seat without context, with the app's real fonts): `needs-changes`, 0 P0, 0 P1, 5 P2, 4 P3: the preview of the next DELOAD hold was not covered, `WardChip` shrank two sentences and a name, a macro's label got no width at x2.0, today's IN PROGRESS row became tight too late, two rows of Today's Meals moved at the normal size. **Round 2** (v3 and its draft, another seat, 12 breaks of its own): `needs-changes`, 0 P0, 0 P1, 3 P2, 8 P3: one test stayed green without its fix, a Roman number broke in its circle, and more macro rows take two lines on a 320-wide phone than the plan said. Every point and its answer is in the plan's sections 6 and 7.
**Ground truth.** The rows were found by measuring: the app's own widget tests run with its real font files at forced widths and text sizes, old code against new, and every row of `lib/` that no test draws read one by one.
**Convergence.** Round 2's points are answered in the draft, each with a test or a sentence in the plan; none is open. After it the two tests that draw Profile and Reports whole found five more places of the same kind; they are fixed by the same rules.

**Live:** nothing on the server. A merge puts it live in the web app; at the normal text size it is the same picture but for the six places of the plan's section 5, five of them only on a phone narrower than 360.
**Code review** (`docs/reviews/223f35c77-review.md`, one seat, 14 breaks of its own): 1 P2, 10 P3. Ten are fixed, one is accepted; the plan's section 8 has the answers. The fixes stay inside the rules of section 2 (one new part, `WardTitleWithBadge`, for the title of a tab beside the streak).
