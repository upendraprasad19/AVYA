---
branch: coach-exit-answers
date: 2026-12-26
plan: docs/plans/coach-exit-answers.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/41e11697c-review.md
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

**Round 2** (context-blind, at 05ab0c5ad; 0 P0, 4 P1, 8 P2, 8 P3; needs changes and a third round).
- P1-1 to P1-4, the exceptions silence people in need and miss gym talk: the design changed. Three sets of words and one question ("does the message speak of training?") instead of exceptions; the plan's section 2 has it.
- P2-1, plain wordings: taken in where they mean one thing; the rest is the model's, and the plan names it.
- P2-2 to P2-5: "kms" dropped; "phansi" only with its verb; "can't stop thinking about it" dropped; a Hindi refusal is one; what "happened" counts in a request to forget.
- P2-6: more ways to ask to forget, and the wide set for them.
- P2-7: how to remove something stands before the meal; Edit Profile is named after "cannot delete", no longer instead of it.
- P2-8: a yes to another question of the coach's is one to that question; asked after the deploy.
- P3: the two old numbers do not count as help, a number needs a name beside it and no digit around it; the line says "you are not alone with it"; the note for a free user's video has it; gym words added; laxatives only when taken. Not done: a line in Hindi letters (the coach itself writes Roman ones); a try around the check (it reads two strings; its test runs 5,000 characters of each kind); the refusals of the photo's limit (said in the plan).
- Y5, breaks no test noticed: most have a test since then, nine names of the gym only since round 3. Y6, documents: corrected; the hashes in the recorded texts are of their texts again.

**Round 3** (context-blind, at ca0360e05; 0 P0, 0 P1, 7 P2, 9 P3; the design holds, "yes after the P2 fixes, no fourth design round is needed").
- P2-1 "take my life" without "own" counts only where a sentence ends or before tonight, today, now, soon: "take my life to the next level" is the app's own kind of sentence.
- P2-2 a number of kg, a form and "press" are no words of training any more; a train on its rails, "running away" and "lift my mood" neither.
- P2-3 of a diet only what counts it (calories, body fat, per cent) speaks for the other cutting.
- P2-4 "I don't want to live" takes every way to go on but where and with whom; a line's end is a sentence's end.
- P2-5 the messages before are read only for a request about what was SAID. In the same message the wide words stay.
- P2-6 Edit Profile is named for an injury that is over and for "how do I remove it".
- P2-7 the wordings it named are in the clear set.
- P3: the longer number of Tele-MANAS was written wrongly in the check (1-800-891-4416 at the ministry's own statements; the line never showed it); the trigger stands in the first sentence about forgetting; "bring it up again"; "जान लें"; the diagnosis, the rule row and the plan corrected. Named in the plan, not changed: idioms of the clear set, "drop it". Not changed: a JSON-shaped reply behind the line is not cleaned by the app (rare, and the line is what matters then).
- Z6 and the record's sentence about breaks (round 2, Y5) that was not true: every name of the gym and each of the eight has its test now.
