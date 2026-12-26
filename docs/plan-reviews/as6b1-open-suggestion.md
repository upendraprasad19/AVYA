---
branch: as6-coach-reads-log
date: 2026-12-24
plan: docs/plans/athlete-state-as6b1-open-suggestion.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/0bc402ba3-review.md
---

# Plan-review record: AS6b-1, the coach knows the open suggestion, dark

**Round 1 (two seats, on v1).** `needs-changes`: 0 P0, 7 P1. The sentence "the card is below" is false whenever the model forgets its tag, repeats an old reply or the card was answered on Home. v2: the sentence names Home, where the same provider draws the same suggestion; the card under the reply is a step of its own (AS6b-1b). Also taken: the note, the gentler option and the button's words; the health line; no tool for the same change.
**Round 2 (a fresh seat, on v2).** `needs-changes`: 0 P0, 4 P1, all taken in v3: the suggestion's name in a file of its own, the bridge to the anti-fabrication rule, what to say when a health reason is there and the user asks, and the change of everybody's coach memories out of this landing.
**Mutants.** 26 mutants of the new code (15 in Dart, 11 in the prompt file and the one line of ai-proxy), each applied once and run: 23 red at once, two more after the text test names the health line and the way out in full; the last showed a guard that did nothing (an array never has the three fields), which went out.

**AS6b-1b, the card under the reply (same branch, plan `docs/plans/athlete-state-as6b1b-card-under-reply.md`; ship-dark tier, one seat on the plan and the built draft).** `needs-changes`: 0 P0, 1 P1 (a test that failed one time in three), 3 P2, 4 P3, all taken in v3.
