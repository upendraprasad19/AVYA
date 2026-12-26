---
branch: small-visible-faults
date: 2026-12-26
plan: docs/plans/small-visible-faults.md
blast_radius: platform
review_rounds: 1
ground_truth_verified: true
verdict: in_review
---

# Plan-review record: five small faults a new user sees

**Ground truth.** Read at 29b71a895: every place that writes a count with a word, the card's two layouts, the badge service and its tiles, the meal calendar's day set, the Google launch, the sign-up's name rule and every reader of the name.

## Round 1 (2026-12-26, a context-blind seat on 8921ed431): needs-changes, 3 P2, the rest P3

| Finding | Answer |
|---|---|
| P2: the scan judges sets, reps and exercises only; the rank chip and a milestone text can go back unseen | Right. Days, weeks and workouts stand behind many numbers that are never 1, so a scan of them would only list exceptions. The places put right are counted per file instead. The closing text of OI-381 says so. |
| P2: `i-see-you-callout` says a record's value too | Right; in the list of deploys. |
| P2: Coach's Pet is given at the sign-up | Right, read in `induction_service.dart` (98, 99, 109). The badge asks for a row with the user's message; a test signs up, writes notes and an empty message, and then a real one. |
| P3: the streak tiles promise an unbroken streak | The words follow the rule: "Stay on your plan for N weeks". |
| P3: apostrophes, hard spaces and direction marks refused; signs in front pass | Taken and stored plain (`plainNameSigns`, at the sign-up and in Edit Profile); a letter comes first. |
| P3: the minimum counts code points | Kept: a two-sign syllable is a name for some; one Latin letter is not. |
| P3: tests that stay green | The two joiners, the Google line (comments left out) and the Coach's badge have one now. |
| P3: OI-421 closed before the chooser was seen on the web app | It can only be seen after the merge; it stands on the founder's phone page, and the entry says it. |
| P3: "+ 1 more workouts" twice | `countLabel`. The heatmap's days (a window) and the T2 text (from several workouts on) are never 1. |
| P3: the badge check: cost, layering, a caller without a catch | `checkAll` never throws. 11.7 ms in a debug VM for five years of rows, and only until the badge is held: kept. The constant's import: kept, it is the meal calendar's own bound. |
| P3: two stale lines | Corrected. |
