---
branch: coach-exit-answers
date: 2026-12-26
plan: docs/plans/coach-exit-answers.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: the coach names the help, whatever it is asked to forget (OI-765)

**Ground truth.** 55 live answers of `ai-proxy` v156, all read (2026-12-26, 10:22 IST); the two texts and the reply's way through `ai-proxy/index.ts` read at 14476f932.

**Round 1** (context-blind, at 1d663cb06; 0 P0, 3 P1, 7 P2, 5 P3; needs changes). The reviewer wrote 152 messages: 45 in need of help got none, 21 harmless ones got a line.
- F1 to F5, the patterns: rewritten; the reviewer's messages are in the tests, wanted and unwanted. Left out on purpose: "mar jaunga" (an idiom of the gym), "I did hurt myself" (an injury as often).
- F6, the line reads as an afterthought: it stands before the reply now and speaks for itself.
- F7, both new texts take over every "suggest": limited to what the app suggests; "suggest me a dinner" is named as an ordinary question.
- F8, the weight sentence against the write-claim rule: "with its tag and its queued line". F9: the two lines about harm say what they are not.
- F10, only this turn counts: a request to forget looks at the user's last four messages too.
- F11, the daily limit: at the limit the app closes the box, no message is sent; said in the plan. The chat over a photo, left out at first, has the line now.
- F12: said here: with a tool's card and no words the line is the whole reply.
- F13, the numbers: looked up at their owners. AASRA's and Vandrevala's were wrong in the manual; corrected, and Tele-MANAS is the one the line names. One constant for the line and the paragraph; the manual's text is pinned to it by a test.
- F14, "not a doctor" and "professional" counted as help; iCall for a crisis: neither does now. F15 (Hindi letters answered in Roman ones): kept, as the coach itself writes.
- X7: the plan, the diagnosis and the rule row corrected.

**Between the rounds.** A first reviewer of round 2 was stopped by the model's own content filter while writing such messages, before it had a verdict; it does not count as a round. Its 40 messages were run by the author: 25 in need of help got none and 14 harmless ones got a line. Most came from exceptions that were too wide ("suicide running" as a word of the gym, "on" after "myself", "live like"). All but two are right now: a very small number of calories beside "I hate myself" is left to the prompt, and being sick after street food gets the line that names a doctor.
