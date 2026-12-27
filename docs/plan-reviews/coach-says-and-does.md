---
branch: coach-says-and-does
date: 2026-12-27
plan: docs/plans/coach-says-and-does.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/a587b33df-review.md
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

## Round 2 and the code review (both on a587b33df): 4 P1, 13 P2, 9 P3

Both found the same: a list of words for an emergency leaks at every wording nobody wrote down. So the list is no longer alone. A standing rule in every prompt covers what it does not hold; the list decides only what the code does by itself. The code review is `docs/reviews/a587b33df-review.md`; what the plan review found beside it:

| # | Finding | Answer |
|---|---|---|
| 1, 2 | P1/P2: common wordings missed; upper and lower chest read as training | The standing rule, and every wording named, as a case. The place words are out of the soreness list. |
| 3 | P2: the app's numbers stay in the snapshot, held by a sentence only | Not shown any more where it is serious; elsewhere they may be told as the app's. |
| 4 | P2: told on another day it is not seen | `healthSaidBefore`, 270 days, the user's own words. |
| 5 | P2: health words missed, sugar in food caught, the doctor for a dinner idea | The words, cases on both sides, "how much" or "may I" asked for; the sentence no longer says "you told me". |
| 6 | P2: "do not call 112" counts as naming it | Taken out before it is looked for. |
| 7 | P2: alarms on training talk, and then no workout whatever they ask | Bench, flies, hiit and a blocked nose are left out, bound to the thing; pain under effort stays an alarm. The next message ends it with "only sore muscles" or "a doctor cleared me". |
| 8, 9 | P2: an honest word about Monday's change is a claim; siblings of the live fault are none | Both, with cases; the second try is told that an earlier change stays true. |
| 10 | P3: the claim check and the log tag in an emergency | Both off there. |
| 11 | P3: the cap's helpline has no switch of this change; the live check proves the code | Written down; the live table has the next day and a wording off the list, and a log line counts what the code added. |
| 12 | P3: five breaks that no test finds | Each has a test. |
| 13 | P3: double blanks, the Devanagari 112, the alert of a failed second try | The first two changed. The alert stays: the model did fail. |

## Round 3 (on 22ee433a0, the redesign): no P1, 4 P2, 5 P3, all answered

The two layers, the exits and the switches held. What was found is at the edges of the lists, and each is a case now.

| # | Finding | Answer |
|---|---|---|
| 1 | P2: "I have a son", a promotion, kidney beans and creatine count as a condition | A birth counts for months; expecting needs its own sentence; supplements are no medicine. |
| 2 | P2: three exclusions still take a plain wording away | "At rest", "an hour ago" and "but it" keep the alarm; being winded is judged sentence by sentence; a left arm counts beside a sore chest. |
| 3 | P2: the read of earlier days can miss the sentence among 60 loose hits | The stems are narrow, 200 rows, the missing words are in, and it is not waited for longer than two seconds. |
| 4 | P2: five breaks that no test finds | Each has a test. |
| 5 | P3: the forced meal card asks for a budget the model no longer sees | Not forced where it is serious, and the paragraph says to answer in words. |
| 6 | P3: false alarms of the list ("can't breathe after that HIIT", a burning chest after spicy food, a chest that hurts when they cough) | Kept: each is how a heart is told of too, and the line says "if". |
| 7, 8 | P3: the doctor under facts and meal ideas; "your plan is updated every Sunday" is a claim | Both left out. |
| 9 | P3: documents, the photo chat's log tag, the second try beside a chest | Corrected; the tag is dropped there too; the second try's text leaves out the chest, the breath and a faint. |
