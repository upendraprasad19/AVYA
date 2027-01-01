---
branch: coach-pain-gets-its-card
date: 2026-12-27
plan: docs/plans/coach-pain-gets-its-card.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/b2da48a5b-review.md
---

# Plan-review record: a sore knee gets its card, not 112 (OI-767, OI-777)

**Ground truth.** The 18 live answers of v163 (2026-12-27, 20:31 IST), 22 answers of the live model through the function's own code on 2026-12-27.

## Round 1 and the code review (both on b2b7f1b6a): 1 P0, 5 P1, 8 P2, 5 P3 together

Both found the same thing: lists that sort a pain into "injury" and "normal" let an emergency through, and the texts behind them named no emergency.

| # (P = plan review, C = code review) | Finding | Answer |
|---|---|---|
| P1, C1 | P0/P1: "normal" is decided before the words that point to more are looked for | The sorting is gone. One text, the emergency first; the model reads the whole message. |
| P2, C2, C3 | P1: words missing from that list, in three languages; no way out in the two texts | The list is gone; the first line of the text is the way out, "in any words or language". |
| P3 | P1: a pain and a wish to die in one message gets "call the tool" | The second line. The crisis line that the code writes is untouched. |
| P4, C6 | P1/P2: plain soreness gets the injury card; "back at the gym", "back day" | Soreness is a line of its own before the injury. |
| P5 | P2: a question, a friend, a healed joint, "do not change my plan" | The third line. |
| P6, C4 | P2: harmless words sent a sore knee back to the standing rule; parts of the body and Hinglish words missing | No such words any more; the parts are added. |
| C7 | P3: "walking fast between meetings" was called training | The model reads it: at rest or worse is the first or the fourth line's to say. |
| P7, C5, C8 | P2/P3: a tag that the answer takes back; food and workout tags lost; one of a kind only; tied to the wrong switch | Taken back: not kept. All six kinds, unless the card of the tool stands there; all tags of one turn that has the kind (since round 2 the last). No switch, and none needed: without such a tag nothing changes. |
| P8 | P2: "ask what you can do" fits "can I do squats?"; two pains; the free text ends in a fragment | Rewritten. |
| P9 | P2: 8 live messages cannot find what a list lets through | No list decides what a pain is any more (one still decides which message gets the text). The dangerous pairs are asked before the deploy (plan, section 4). |
| P10, C9 | P3: false or stale sentences | Corrected; OI-775 has its own line. |
| C, D5 | Four breaks stayed green | The code they were in is gone; a tag in a second tool turn has a test. |

## Round 2 and the code review (both on ca7618f4e, all checks of GitHub green): 2 P1 (the same), 8 P2, 6 P3 together

| # (P = plan review, C = code review) | Finding | Answer |
|---|---|---|
| P1, C1 | P1: the text takes the place of the standing rule and has fewer signs than it (the arm and the jaw, speech and sight, a swelling face, dark urine), and no "when you are not sure" | All of them stand in the first line, and each is pinned. |
| P2 | P2: no line for a message that is none of these | "If no line fits, answer as always." |
| P3, C2, C3 | P2: words not known; "par", "I am back" | About thirty words more, in three scripts; "par" and "I am back" are out. |
| P4, C5, C6 | P2/P3: a log under "could not log" or "want me to log it?"; of one kind the first turn wins | More ways to say no and the offer; the last turn wins. Too wide loses a log, as before the change; too narrow makes one nobody wants, and that one can be undone in the card. |
| P5 | P2: a sentence beside the tool's call is not shown, and the text invited it | "Write your answer after the call, not beside it." |
| C4 | P2: five breaks stay green | The words and forms are in the tests. |
| C7 | P3: `tools` is on when a caller says nothing | Off. A card under an answer with 112 stays possible: it takes load off a joint and changes nothing before APPLY. |
| C9 | P3: "no tool" and "logged as always" | "but not beside the first line". |
| P6 | P2: kinds of message the model was not asked about | The next measuring asks them (plan, section 4); its answers are kept in the repo. |
| P7 | P3: two calls, two cards | As before; said in the plan. |
| P8, C8 | P3: documents | Corrected. No switch for the kept logs: said in the plan, with the reason. |

## The last look (both on bdc73ca04, all checks of GitHub green): the code review converged; the plan review 1 P2, 2 P3

| # | Finding | Answer |
|---|---|---|
| N1 | P2: the record promised the kinds of message in section 4, and they were not there; no bar for the free user and the photo chat | They stand there now, with the bar and the file of the answers. |
| N2 (both) | P3: "Logged your water! Want me to log your dinner too?" lost the water while the answer said it was logged | Corrected, not left: a log is taken back only by a sentence about that kind (or about none), and not when another sentence says it was logged. |
| N3 | P3: item 2 of the plan and row P7 of this record were stale | Corrected. |
| C, N-1 | P3: "my knee burns" was not seen; also "pops", "sciatica", "tennis elbow", "shin splints", "hurts to squat", "so sore", "I hurt myself lifting" | Added. "I hurt myself" alone stays with the standing rule: it can mean something else. |

## The second last look (both on b2da48a5b, all checks of GitHub green): both converged, P3 only

| # | Finding | Answer |
|---|---|---|
| N-A | "Queued. Tap APPLY. I did not log your water." kept the water: "Queued." counted as said of it | A sentence that says no by the name of the kind counts first. |
| N-B, LN-2 | Words of the two new lists that no test held | Each word has its case; 164 breaks in all, each red. |
| N-C, LN-1 | "the summary's change" named no plan; the file of the answers does not exist yet; v55 or v56 | Named; "will be kept"; OI-777 says both. |

These answers were not read again by a reviewer: they are the correction the reviewer wrote down, with a test for each of its conditions.

## After the measuring of 2026-12-28 (7 answers, plan, section 4)

Two corrections came of it: the number is not named under another line "not even with an if", and the free text begins with what to leave out; and the code's own line under an answer that sends for help names the profile too, with "logged ... to your profile" as a claim. 15 more breaks, each red.

**The look after it (both reviewers, on 3fa9564d5, all checks of GitHub green): converged, P3 only.** Answered: "The plan can wait." is gone from the line under a call for help (it could be read as "this can wait"); "Logged to your profile." is a claim; "Queued." says nothing of a log. Left: `sendsForHelp` is wide, so the line without an offer can stand under an answer that only mentions a hospital (true all the same); "it is noted in your profile" is not taken for a claim, because it can be true of an older injury. These last corrections have their tests and five more breaks; no reviewer read them again.
