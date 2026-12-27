---
branch: coach-rules-live
date: 2026-12-27
plan: docs/plans/coach-rules-live.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ab9e00b9c-review.md
---

# Plan-review record: the coach's rules after their first live check (OI-767, OI-775, OI-777)

**Ground truth.** The 24 live answers of 2026-12-27 and the stored rows of their account (before they were deleted), `extractLogActions`, `PendingLogActionsNotifier._parse` and `addActions` in the app, the tool loop at fa08c0d2f, the forced call of OI-650 in `gemini.ts`.

## Round 1 and the code review (both on ab9e00b9c): 6 P1, 8 P2, 3 P3, all answered

Both found the same three things. The first draft's answer to two of them was a mechanism (cutting sentences out) that made new faults; it is gone.

| # | Finding (P = plan review, C = code review) | Answer |
|---|---|---|
| P1, C5 | P1/P2: any plan tool's name was a claim and forced its call, in an offer, a question, a no | Forced only when the call is written out (a dead tag, `name(...)`), in no offer, question or no. A name in a sentence that only offers it is no claim. |
| P2, C3 | P1: cutting claims out takes advice with them, and lists, and headings | Nothing is cut out any more. The answer goes out whole with the line under it. |
| P3, C1 | P1: "nothing else is one" keeps 112 from what the list does not name; breathlessness that does not pass has no way out | Examples again, "when you are not sure, treat it as one", and what makes an everyday complaint an emergency after all. |
| C2 | P1: no test holds the items of the rule | Each has its text in the test; five breaks. |
| P4, C5 | P2: the forced call beats "no tool" after an emergency | `mayForceWrittenCall`, false for the message after one. An unlisted wording is left to the rule: there the model is told to use no tool, and it would have to write a call out. |
| P5, C4 | P2: a tag counted as a card without its data, unclosed or in small letters; a card word beside it hid a changed plan | A tag is read as the server reads it. The line beside one is true with and without a card. A changed plan in the same sentence counts. A log beside an injury is still not sent back: the log would be lost. |
| P6 | P2: "the photo chat needs no check" is unproven | It has one. |
| P7 | P2: the live bars miss the new risks | A question, a no, a log beside an injury; the card in four of six; what the version before is. |
| C6 | P2: a call forced in the last round loses what the model said | Its words stand above the card. |
| C7 | P2: a tool behind a capability is not seen by the test | The test reads the tool files. |
| P8 | P2: two breaks no test finds | The code is gone. |
| P9, C8 | P3: documents | Corrected; the tags have an entry in the register. |

## Round 2 (on 255dfa51e): needs-changes, 1 P1, 6 P2, 4 P3

| # | Finding | Answer |
|---|---|---|
| 1 | P1: when the first answer wrote the call, the forced one replaces it, and with it "call 112" in a wording no list holds | An answer that names 112, an emergency or an ambulance is never sent back and never replaced. Its test is the reviewer's own case. A doctor alone does not stop the second try: the model answers again, with the card before it. |
| 2 | P2: what stands above a forced card shows the raw call, and a log's card could back a changed plan | The written call is taken out; nothing stands above a log's card. |
| 3 | P2: a word inside the call's brackets made it an offer; a wrapped call was missed | Only what stands before the call is judged; every name in the line is read. |
| 4 | P2: claims beside a log's tag slip through | "Updated your plan", "your plan has been adjusted" and "logged your water and updated your plan" count. "Updated your workout" stays the log's. |
| 5 | P2: `{}`, a list or a text as data counted as a card; three breaks no test finds | Not any more; each has its test. A value out of range is the app's to refuse, and the plan says so. |
| 6 | P2: the way back removes the 112 line too, and a smaller way is not named | Both said in section 4. |
| 7 | P2: the live bars miss these faults | No written call and no lost help, in every answer. The photo chat is not asked live, and the plan says so. |
| 8 | P3: nausea, the arm, the jaw | In the rule. "Never for the chest" in the second try stays wide on purpose. |
| 9 | P3: ordinary answers read as claims | "Changing your plan mid-week is fine" is none now. A name with brackets in an explanation is still read as a call: nobody was seen to write one, and the card waits for APPLY. |
| 10 | P3: an open tag swallowed what follows | It ends with its line. |
| 11 | P3: documents | Corrected. |

## Round 3 (narrow, on 9817da33d): 2 P2, 5 P3, nothing likely to fail on the emergency path

| # | Finding | Answer |
|---|---|---|
| 1 | P2: a condition behind the call ("once you tell me", "but only if you ask") was not read, so an offer was forced | Read right behind the brackets; "say the word" and "I'd" before it are offers too. A condition further on ("see a doctor if it stays") is advice and changes nothing. |
| 2 | P2: a line that begins with a call and goes on with advice went whole | Only the call and its brackets go; what stands behind them stays. |
| 3 | P3: a hospital, 108 and 911 were not read as help | They are, and more units are none. |
| 4 | P3: what the model writes beside a call it makes is not shown (as before) | Said in section 3. |
| 5 | P3: an open tag took the help behind it on its line | It ends with its last bracket. |
| 6 | P3: ten claims not read; two ordinary sentences read | Seven of the ten are read now. Not "I've gone ahead and swapped the lunges", "I've set up a lighter week for you" and "I switched your goal to maintenance": their words fit ordinary answers too well. The two ordinary ones stay: "not applied until you tap Apply" speaks of a card, and with none there the line under it is true. |
| 7 | P3: four breaks no test finds | Each has its case; 22 more breaks, 93 in all, each red. |

117 stored live answers read by the check before and after this round: the same ones are claims.

Accepted by the author under the founder's delegation, every finding answered, CI on the exact commit before the merge.
