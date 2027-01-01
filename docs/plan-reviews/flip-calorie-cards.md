---
branch: flip-calorie-cards
date: 2026-12-25
plan: docs/plans/flip-calorie-cards.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/7e3ca236e-review.md
---

# Plan-review record: the switch-on of the calorie cards (`enable_burn_correction`)

**Round 1** (v1 and its draft, one seat without context): `needs-changes`, 0 P0, 0 P1, 5 P2, 7 P3: work on the phone for a card that cannot come, what the coach calls the burn, what a revert does not reach, the check of OI-281 in one direction only. **Round 2** (v2 and its draft, another seat): `needs-changes`, 0 P0, 0 P1, 4 P2, 8 P3: a repair that would not have repaired, a promise that nothing bound, what the founder's page did not carry yet, and a mean that hid whom the card cuts for nothing. Every point and its answer is in the plan's sections 8 and 9.
**Ground truth.** Both places that read the switch and every test that names it were read in the tree with the switch-ons before this one; the simulation was run again with 60 people a row and with both limits; the work on the phone was measured with 90 days, one year and two years of logs.
**Convergence.** Both seats found the code sound. Round 2's points are answered in the text, by one small reader, two tests and a condition in the ledger (eighteen breaks, eighteen red); none needs a new design. None is open; the check of OI-281 is made, below.
**The founder's word** on the page "Captain's Log Switch-On" (part 3, the words of every card and of the dialog; decisions 3, 4 and 5), in chat on 2026-12-25, about 01:20 IST: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page." And that it goes into the web app without the look on the phone: asked "May I switch on the suggestion cards, and then the calorie cards, the coach reading the log and the Progress Review one after the other, in the web app without waiting for your look on the phone?", 15:56 IST: "Ok". The limit of 10 % in all stays until they have seen the card on a phone.

**OI-281, two devices: right, 2026-12-25, 18:26 IST.** The app's own code twice, signed in to one account of a throwaway copy of the project on our own machine: as a phone (its storage stays between five starts) and in Chrome as the web app; at the end a third device, signed in fresh. Meals of two foods, one of them with a Hindi name, with whole and broken calories, and once a week twice the same meal in one place. Compared is what the card reads: food days and kcal of each of the last 8 weeks, this week first.

| Moment | Phone and web, both |
|---|---|
| a fresh sign-in on the web | 6 / 8,970; 6 / 9,087; 7 / 10,846; 6 / 8,573; 6 / 9,852; 6 / 8,642; 7 / 11,031; 6 / 8,600 (132 meals) |
| the web logged one meal and deleted one | this week 6 / 9,121, the fourth 6 / 8,178, the rest the same |
| the phone logged one and deleted two | this week 6 / 9,360, the rest as the web shows it |
| the web deleted two more | this week 6 / 8,599, the fifth 6 / 9,448, the rest the same |
| the phone deleted one without a network, then had one again; also the third device | 6 / 8,599; 6 / 9,087; 7 / 10,846; 6 / 8,178; 6 / 9,448; 6 / 8,061; 7 / 11,031; 6 / 8,600 (128 meals) |

Every deleted meal stayed deleted, also after a full restore; every new one stood on the other device exactly once. With the old way of syncing meals (`disable_nutrition_slot_sync`) the same steps fail at the first comparison: a meal logged twice in one place stands there once. By hand on the real phone it comes with the next app version; OI-281 stays open until then.

**The code review** (one seat without context, `docs/reviews/7e3ca236e-review.md`): 0 P0, 0 P1, 1 P2, 8 P3, 14 breaks of its own, three not caught. The P2 was this record: the check above and the review itself were still missing. Every point and its answer is in the plan's section 10.

**Live:** nothing on the server. The app's part is live in the web app with the merge.
