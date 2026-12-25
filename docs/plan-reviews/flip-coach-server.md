---
branch: flip-coach-server
date: 2026-12-24
plan: docs/plans/flip-coach-server.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/9cf6b8c861a1-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-25-hermes-coach-server-half.md
---

# Plan-review record: the coach's server half (`CUMULATIVE_SUMMARY_ON`, `WEEK_BEFORE_ON`, the switch of a text takes its key)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 1 P1, 5 P2, 9 P3. The P1: two Dart tests pin lines of `ai-proxy` that the change rewrites; they were moved in the draft before the review came back. **Round 2** (v2, another seat): `needs-changes`, 0 P0, 0 P1, 5 P2, 9 P3. It found the code sound (ten breaks of its own, two green, both have a test now) and the plan around it wrong in five places: no night of the live version had been read yet; the way back for a wrong summary did nothing, because the phone keeps its own copy; the check with the real model could not be run or judged alike; the new words about injuries could drop a real one; the login setting of each deploy was not named. All five are answered in v3 (sections 6 and 10).
**Ground truth.** Read on `main` at 6bddf9dd7 with the switch-ons before this one. The live versions and their login settings were read from the project on 2026-12-24: `weekly-report` v63 (`true`), `rolling-context` v32 (`false`), `ai-proxy` v153 (`false`).
**Convergence.** The second round's points change words of the instruction, add the file of the check and make the request a function of its own; what is kept and deleted is the same. 33 breaks, all caught. The code review and the Hermes pass read the final text. Open are the conditions of section 6.
**The founder's word** on the page "Captain's Log Switch-On" (wave 3: "It keeps long chats in mind, and the weekly report compares with the week before"), in chat on 2026-12-25, about 01:20 IST: "And you were saying still waiting on me. Number 1, OK to the page on captain's log switch. Yeah, OK to the page."
**Moved ahead.** The plan was written on a `main` with the card switch-ons before it. On 2026-12-25 the change was carried onto `main` without them (0fb8002a4); no file of `lib/` is in it, and the only place that needed a hand was one row of `coach-one-rule.md`. The code review and the Hermes pass read the carried text.
**The code was read four times** on 2026-12-25: the code review and two Hermes seats on the tree on which the full local suite had passed (25,244 tests, 0 failed), then one more seat twice on the answers to them (plan, sections 11 and 12). No P0, no P1 in any.
