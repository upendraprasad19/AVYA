---
branch: as6e2a-review-comparison
date: 2026-12-25
plan: docs/plans/athlete-state-as6e2a-review-comparison.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/fabcd3300-review.md
---

# Plan-review record: AS6e-2a, the second Progress Review

**Round 1** (v1, a plan without code; one seat without context): `needs-changes`, 0 P0, 3 P1, 9 P2, 5 P3. The three: 14 days between two reviews are too few, because every fact reads 28 days; the list of earlier reviews could leave out another one than the review the phone shows; and the page could show food talk to somebody only the phone knows is flagged. Every point and its answer is in the plan's section 8.
**Found while folding it:** a lift's own line in a review compares the last four weeks with the four before, so a comparison with last month's review would repeat it. The base is now the oldest useful review of the past year.
**Ground truth.** The function, its contract and tests, the app's reader, provider, view and screen, `lift_progress.dart` and OI-300 were read at 4cf3ec42c.
**The founder's word.** Not asked yet: the new sentences go to them on a page before the deploy; the deploy of `progress-review` needs its own go.

**Round 2** (v2 with the draft at ff2357747; another seat without context, GitHub's checks green): `needs-changes`, 0 P0, 0 P1, 2 P2, 11 P3; its five breaks of the draft were all caught. The two: a review 28 to 55 days old still shares days with what a lift's own line compares, and a comparison that is stored could not be taken back. Now the base is the oldest review of 56 to 370 days that differs, and the switch takes a stored comparison out of every answer. Every point and its answer is in the plan's section 9; one is kept as it was, with the reason (a set with more weight and fewer repetitions). Nothing new to decide came with it, so the verdict is `converged`.
**Breaks (the author's, on copies).** Server: 64 on the final code, 62 caught; the two that stayed green change nothing (`next` stands in both wordings or in none, which `contract_test.ts` checks; a field that is not there is not sent either way, and that condition is gone from the code). App: 44 in the first round; four stayed green, three of them were missing tests, which are there now, and one a guard nothing could reach, which is gone. Three more on what review 2 changed (the row's words for a screen reader, the 56 days in the shared file, the app's own number of days): all caught.

**Code review** (a third seat, at fabcd3300, all checks green): 0 P0, 0 P1, 0 P2, 6 P3, all answered (plan, section 10); 19 breaks of its own, 18 caught, one changes nothing. Five breaks of the author's on the conditions that came with the answers, all caught. **One sentence for the coach** went in with it (`_shared/captains_log_prompt.ts`, USUAL FOODS), found by the code review of `flip-coach-reads-log`.
