---
branch: flip-suggestions
date: 2026-12-25
plan: docs/plans/flip-suggestions.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/48230be83-review.md
---

# Plan-review record: the switch-on of the suggestion cards (`enable_proposals`, `enable_learned_diet_plan`, `enable_learned_volume_step`)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 1 P1, 5 P2, 8 P3: the way back was described wrongly and three accepts cannot be undone; a phase built right after a restore could miss what was accepted on the old phone; nothing paced the cards; the bar of the protein card was described wrongly; the lines on the Diet Plan had no case with the old generator; what an accept does after PRO ends. **Round 2** (v2, another seat): `needs-changes`, 0 P0, 0 P1, 3 P2, 10 P3: the wait for the first read protects one build of seven, a rule file said that it stands inside the lock, and the restore's own read on its way was not tested. Every point and its answer is in the plan's sections 8 and 9.
**Ground truth.** Every place that reads one of the three switches and every test that names one was read on `main` at 6bddf9dd7 with the three switch-ons before this one; the live table of the answers held no row (read on 2026-12-24, 19:50 IST).
**Convergence.** Round 2's points are answered in the draft, each with a test or a corrected sentence; the breaks of the drafts are in the plan's section 7, all caught in the end. None is open. After the two rounds the change was carried onto main with pull requests 642 to 660; what came with it is one thing: the cases about the answers of another phone (660) no longer turn the switches on.
**The founder's word** on the page "Captain's Log Switch-On" (part 3, every sentence, wait and bar of the cards; decision 1, the words; decision 5, who gets what; one card a day on Home), in chat on 2026-12-25, about 01:20 IST: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page."
**No wait for the phone.** The page said that a wave starts after the one before was seen on a phone. The founder builds the Android version once, at the end, and was asked in chat on 2026-12-25: "May I switch on the suggestion cards, and then the calorie cards, the coach reading the log and the Progress Review one after the other, in the web app without waiting for your look on the phone?" The answer, 15:56 IST: "Ok".

**Live:** nothing on the server. One sentence of the coach's instructions changes in a shared file; the live function has it only with its next deploy, which needs its own go, and does not read it while the coach's own switch is off. A merge puts the cards live in the web app.
**The code review** (one seat without context, `docs/reviews/48230be83-review.md`): 0 P0, 0 P1, 1 P2, 7 P3, 14 breaks of its own, one not caught. The P2: on a new phone three cards could count from a part of the stored sessions; they wait for that read now. All eight points are answered (plan, section 10).
