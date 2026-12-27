---
branch: coach-pain-gets-its-card
date: 2026-12-27
plan: docs/plans/coach-pain-gets-its-card.md
blast_radius: platform
review_rounds: 1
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
| P9 | P2: 8 live messages cannot find what a list lets through | No list decides it any more. The dangerous pairs are asked before the deploy (plan, section 4). |
| P10, C9 | P3: false or stale sentences | Corrected; OI-775 has its own line. |
| C, D5 | Four breaks stayed green | The code they were in is gone; a tag in a second tool turn has a test. |
