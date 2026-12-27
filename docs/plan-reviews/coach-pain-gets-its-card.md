---
branch: coach-pain-gets-its-card
date: 2026-12-27
plan: docs/plans/coach-pain-gets-its-card.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: false
verdict: pending
bpass: pending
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
| P7, C5, C8 | P2/P3: a tag that the answer takes back; food and workout tags lost; one of a kind only; tied to the wrong switch | Taken back: not kept. All six kinds, unless the card of the tool stands there; all tags of the first turn that has the kind. No switch, and none needed: without such a tag nothing changes. |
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
