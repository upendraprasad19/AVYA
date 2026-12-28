# The old Predictions leave the app (AS6f, the app's half)

Programme: Captain's Log, wave 4, right after the Progress Review is on (`docs/plans/flip-progress-review.md`). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6f; the October design (`2026-10-03-progress-review-design.md`, L4-flip) has the first inventory. OI-210, OI-430. Status: v4 (both reviews answered, sections 8 and 9; carried onto the main of 2026-12-28, section 10). Tier platform (by `docs/architecture/functions-detail.md`; the code is account: coach, onboarding, sign-in data). App only: no migration and nothing under `supabase/`, so the pull request starts no live test. Execution: inline, one worktree.

**In one sentence.** The AI text "Predictions" under Reports goes, with the request that wrote it after the first sign-up, after a goal change and once a month: a goal date is said by the one forecast sentence, a look back by the Progress Review.

**Goes in only after** all of: the Progress Review is on and the founder has seen it and the Captain's Log in the web app (changed on 2026-12-28 at their word: they test in the web app, and the Android build comes after that; the screens and the code are the same); their yes to the page "Captain's Log Switch-On" ("The old Monthly Prediction goes": the row for everyone, the free text after the sign-up and PRO's monthly one), quoted in the record; the record says `review_rounds: 2`, `verdict: converged`, `bpass: accepted`, with GitHub's checks green.

**Why a landing of its own.** The design let it ride with the review's switch-on. The two are apart so that the review can be taken back by one revert while the row it replaces is still there; they go into the same app version. The commit is a `chore(profile)` with `closes-oi: OI-430`, whose entry gets the day of the merge.

## 1. What a user sees
| Where | Before | After |
|---|---|---|
| Profile, Reports | first row "Predictions": an AI text of outcomes at 3, 6 and 12 months; PRO could renew it | no such row; the Progress Review and the Captain's Log stay |
| PRO's list, phase paywall | "Fresh prediction card every month" | "A written Progress Review every month" |
| Sign-up, a goal change, every 30 days (PRO) | an AI request in the background | none |
| A text already written, free and PRO | shown | not shown; it stays on the phone unread and goes at sign-out |

Founder's decisions behind it: 2026-10-03 (the forecast is no feature of its own), 2026-10-06 (the paywall's words; when the server stops), the page of wave 4.

## 2. Facts (the tree with the review on)
- G1 The app asks from three places: the end of onboarding, `PredictionService.regeneratePrediction` (the row's button, the 30-day renewal in a provider's `build`) and `refreshAfterProfileChange` (Edit Profile, the coach's goal switch).
- G2 All go to `ai-proxy` with `type: "prediction"`, three a day and user. The function `future-prediction` was never called by the app.
- G3 `detectAndStripJsonShapedReply` is shared with the chat. Its `key: value` rule ran for the prediction alone; every chat caller switched it off.
- G4 Older app versions keep asking until they are updated; there is no forced update.
- G5 `goalChange(...).goalChanged` and `.targetSeeded` stay: tests and the plan of a goal change read them.

## 3. What is changed
**P1** Deleted: `prediction_service.dart`, the card (`ai_coach/widgets/prediction_card.dart`, with its share image), the two parts of the Profile screen, the poll that waited for the first text, `PredictionNotifier` and its provider, `AiService.predict`, the request at the end of onboarding, the two refreshes after a goal change, the two feature keys, their copy, and what nobody else used: the error code of `AiServiceException` with its two helpers, `PurchaseCopy.predictionLocked`, two constants of `WardroomCopy`.
**P2** The shape rule of a reply loses its `key: value` branch and the argument that switched it off. For the chat nothing changes (G3).
**P3** The five stored keys stay in the list that moves old values out of the shared box, so that an old text never stays there.
**Not changed:** the server. `ai-proxy` still answers older versions; taking that away, and deleting `future-prediction`, is OI-210 with its own go (the founder's decision of 2026-10-06: after most phones have the new version).

## 4. Tests
Deleted with their subject: six files (the service, its single instance, the gate of one attempt a day, the outcomes, the text cleaner, the card's copy). What two of them asked of code that stays is asked elsewhere now (review 1): a reply in a code fence or in nested JSON, in the chat's reply tests; a target weight changed and the screen closed at once, in the closed-screen tests. Changed: the chat's reply tests lose the cases of the branch that is gone and keep the case that `protein: 150g` stays as written; the goal tests ask the goal and the stamp of its change instead of "the prediction is stale"; the order of the rows under Reports; the count of AI calls that are sent again (4 to 3).
New: no "Predictions" on Profile; the four rows in order in one card; the phase paywall names the review and no prediction; neither the main paywall nor the phase paywall names a prediction; a bare JSON list is cleaned in the chat; the word `'prediction'` stands in no source of the app but once, as a key a JSON-shaped reply may hold (a search of the sources: presence only).
Mutants on a copy: see section 7.

## 5. Documents
`functionality-flow.md` (HOME-19 retired, PROF-17), `business-rules.md`, `subscription.md`, `ai.md`, `naming_conventions.md`, `athlete-state.md` ("two things outside the one sentence" is one now), `sot_registry.yaml`, `directory-structure.md`, `functions-detail.md`, the design, three `CLAUDE.md` files under `lib/`. `.claude/memory/feature_decisions.md` (what is free and what is PRO), OI-572 (one of its three calls is gone). OI-430 closes; OI-210 keeps the server's half, and four sentences with it: a change under `supabase/functions/`, prose too, starts a live test run, so `supabase/functions/CLAUDE.md` and three comments there wait for it.

## 6. Risks and the way back
- **A PRO user who bought with "a fresh prediction every month" in the list** gets a written review every month instead; that is why this comes after the review and never before it.
- **A new user has no AI text on day 1.** The row was empty for most of them until the request came back; what the app has learned, and when more comes, is on the Captain's Log from day 1.
- **The way back** is a revert of the one commit, as long as the server's half (OI-210) has not landed; after that it is a new change. A later commit on the same lines (`profile_content.dart`, the registry, the closed issues) can make the revert a merge by hand. In the web app within minutes, on a phone with its next version. Somebody who changed their goal in between then sees the text of the old goal without the mark that it is old, until they renew it; somebody who signed up in between has no text and an empty row with its button. Both accepted.

## 7. Mutants
On a copy of the tree, one at a time, each run on its own test file; the unbroken tree is green on the same files. All eleven went red:

| # | Broken | Red |
|---|---|---|
| 0 | the `key: value` rule is put back into the chat's reply | `coach_chat_reply_sanitization_test` |
| 1 | a row of the Reports card is called "Predictions" again | `profile_screen_layout_test` |
| 2 | the coach's goal switch no longer refreshes the screens that read the profile | `goal_target_weight_two_doors_behavioral_test` |
| 3 | the old keys are taken out of the list that moves values out of the shared box | `config_to_user_migration_test` |
| 4 | the phase paywall loses the line of the written review | `paywall_phase_variant_mode_none_test` |
| 5 | a reply in a code fence is no longer unwrapped (review 1) | `coach_chat_reply_sanitization_test` |
| 6 | a request for a prediction is back in `AiService` (review 1) | `request_gate_writer_to_reader_test` |
| 7 | the target weight is left out of what a Save stores (review 1) | `edit_profile_save_closed_screen_test` |
| 8 | the monthly prediction is back in the main paywall's list (review 2) | `paywall_mode_none_behavioral_test`, `paywall_play_body_behavioral_test` |
| 9 | the word is back in `AiService`, held in a constant (review 2) | `request_gate_writer_to_reader_test` |
| 10 | a bare JSON list is no longer cleaned (review 2) | `coach_chat_reply_sanitization_test` |

## 8. Review 1 (one independent seat, 2026-12-24): what was done with each point
No P0, no P1, 3 P2, 8 P3. **Taken:** the code fence lost its only tests (F1); nothing held the promise that no request is sent (F2); rules texts that still named the deleted code (F3), but for the three sentences under `supabase/functions/`; the table of the breaks (F4), the registry (F5), the trailer and the board (F7), the way back (F8), the closed-screen case (F10), why this is a landing of its own (F11). The two lists of `business-rules.md` name the review since the landing before this one (F9). **As before:** the date of the closed entry is the day of the merge, written then (F6).

## 9. Review 2 (another seat, 2026-12-24): what was done with each point
Converged: no P0, no P1, no P2, 9 P3; six breaks of its own, three of them green; twelve replies through the old and the new cleaner, twelve times the same. **Taken:** the search of the sources that a constant could walk round (G1), the main paywall (G2), the list reply that no test held, the rules texts, the board and the glossary that still named the row or its request (G3 to G8), the small deletions and the revert that may need a hand (section 6). **As before:** the date of the closed entry is the day of the merge (G9).

## 10. Carried onto the main of 2026-12-28 (859e20951)
Three-way, file by file, from the reviewed draft of 2026-12-25. By hand: the two rules texts that have moved into `lib/features/profile/.claude/rules/` since, the import beside `open_day_recorder.dart`, two rows of `test/scripts/rule_topic_files_test.dart` that named the deleted files, and the registry's lines. Left as main has them: `flip-coach-reads-log.md` and the coach's exit questions, of which the draft held an older state. The breaks of section 7 were run again on this tree. The code review found three things no test held: the refresh of the screens after a Save whose screen is closed, the keys a JSON reply may use, the fifth old key. Each has a test and its own break now, red.
