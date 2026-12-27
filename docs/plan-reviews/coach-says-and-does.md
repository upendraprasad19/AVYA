---
branch: coach-says-and-does
date: 2026-12-27
plan: docs/plans/coach-says-and-does.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: the coach does what it says, and puts health first (OI-767, OI-775, OI-777)

**Ground truth.** Read at 6d917f1fd: how `ai-proxy` puts the prompt together and what it does to a reply, the tool loop with its rounds, failures and refunds, the helpline and forgetting rules, the claim detector (it only counts), the injury tool, the manual's lines on doctors. Live: 33 answers of `ai-proxy` v160, every one read. Outside: the Ministry of Home Affairs on 112, the American Heart Association on the signs.

## Round 1 (on cc6ce45c7): 3 P1, 5 P2, 3 P3, all answered in the code

| # | Finding | Answer |
|---|---|---|
| 1 | P1: one word of soreness anywhere cancels a pain in the chest | The soreness must be the chest's own, and even then sweat, a jaw, the breath count. A sore throat, sore legs, chest day and chest press beside it change nothing. |
| 2 | P1: common wordings missed ("chest mein dard", short of breath, could not breathe, feel faint) | Added as sets, with cases on both sides. Out of breath from a run stays out, at rest it counts. "No chest pain" and the nose are taken out first. |
| 3 | P1: past the day's cap the message gets a refusal and no number | `ai-proxy` answers with the line, without a model call and without counting it; so with the helpline. The refusals of the photo chat carry both too. The app closes its input at the cap: plan, section 6. |
| 4 | P2: PCOS, asthma, "BP hai", medicines missed; kidney beans caught; nothing older than the chat is read | Two lists, lasting and passing; the user's own older sentences that the search brings back are read too. What that cannot reach is in the plan, section 1. |
| 5 | P2: without a card there is no paragraph, and the card's sentence can still be written | The paragraph stands whenever a condition was told; the sentence that draws the card is cut from the reply. |
| 6 | P2: "I'm taking your sleep into account" is a claim, "I adjusted your plan" is not | Read by sentence, strong and weak verbs apart, the simple past added; every sentence of the finding is a case. |
| 7 | P2: a free user has no tool and is told to ask for one | A line of their own. The second try stays for them: it is what gets them an answer without the claim. |
| 8 | P2: an emergency leaves the tools open, the photo chat has no paragraph, the next message has nothing | No tools for such a message; the paragraph in both chats; a paragraph for the message after it. |
| 9 | P3: "call it off, 112 bpm", English only, lying down when short of breath | All three changed. 108 is not named: one number, and 112 reaches the ambulance too. |
| 10 | P3: seven breaks that no test finds | Each has a test, but for the tool sentence: such a message has no tool any more. |
| 11 | P3: documents | Rewritten; the live bars count what the model does and not what the code adds. |
