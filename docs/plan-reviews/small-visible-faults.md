---
branch: small-visible-faults
date: 2026-12-26
plan: docs/plans/small-visible-faults.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/3001e4d84-review.md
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

## Round 2 (2026-12-26, a second context-blind seat on 4a36fd5b3): needs-changes, 4 P2, 5 P3

| Finding | Answer |
|---|---|
| P2: Coach's Pet for the rows a restore brings back of a food scan or an app event | Right. The badge leaves out the channels the chat screen leaves out (`nonChatAnalysisChannels`); tested with all five. |
| P2: the server writes "1 sets", "1 reps", "1 days", "1 weeks", "1 exercises" on the coach's cards | Right, in five tools, `switchGoal` with them. One `countLabel` in `_shared`; the other two texts use it too. Live with the same deploy of `ai-proxy`. |
| P2: a name of one letter with thousands of signs | Right. At most 120 code points, signs included. |
| P2: the confirmation of a deletion compares the raw signs | Right. `deleteConfirmationMatches` makes both sides plain. The screen's test had a copy of the rule; it reads the rule now. |
| P3: six breaks that stay green | Tests for five: the Lt promotion, the weeks of the three tiles, a food week long ago, the minimum in code points, all direction marks. The sixth (the days are read only while the badge is open) is a cost and shows in no answer. The sign-up screen has a test of its own. |
| P3: names still refused | The four signs are taken. |
| P3: the repair of the cloud's name asks for a Latin letter | A letter of any script (`auth_session_bootstrapper.dart`). |
| P3: the coach's name cleaner drops the two joiners | Kept: it strips every unseen character on purpose, the text is for the model, and the app greets by its own copy. |
| P3: counts and cites | Corrected; the badge is a reader of `meals_by_day` in the registry. The test of the Google launch reads the source, as the diagnosis says. |
| P3: a failed badge check names no step | Kept: the report carries the stack, which names the line. |

## Code review (2026-12-26, a third context-blind seat on 3001e4d84): no P0, no P1, 1 P2, 5 P3

Answered in `docs/reviews/3001e4d84-review.md`: a fixture both sides read for the counted words, one first name for the hint and the confirmation, three more signs in names, one report per run for a failed badge check, and an assertion for each of the six breaks that had stayed green.
