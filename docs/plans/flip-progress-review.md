# Switch on: the Progress Review (flip of `enable_progress_review`)

Programme: Captain's Log, wave 4 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6e). Built dark by `athlete-state-as6e1a-review-findings.md` (what a review is written from), `-as6e1b-review-app.md` (asking, the screen), `-as6e3-review-opens.md` (what the free review opens, section 5 of it: PRO's lines) and `-as6e3b-review-news.md` (Home's line). The ledger's note (`docs/ship_dark_pending_review.yaml`) held the deletion list. Status: v4 (both reviews and the code review answered, sections 8 to 10). Tier account. App only: no migration and nothing under `supabase/`, so the pull request starts no live test. Execution: inline, one worktree. The old Predictions go in the next landing, not in this one.

**In one sentence.** Under Profile, Reports there is a written review of the user's last four weeks, made of our own sentences and their numbers: one for a free user, one a month for PRO.

**Goes in only after** all of:
1. waves 1 and 2 are on (`docs/plans/flip-suggestions.md`, `docs/plans/flip-calorie-cards.md`): the free review opens two of their cards, and its lines in the paywall name them. The page's order, that a wave starts after the one before was seen on a phone, does not hold for the web app any more (the founder, 2026-12-25, 15:56 IST; the record has the words). Wave 3, the coach that reads the log, does not have to stand before this: neither uses the other, and that one waits for four server deploys of its own;
2. the column `user_profile.goal_changed_at` is live (pull request 643), and the server's half (`docs/plans/flip-progress-review-server.md`) is merged and `progress-review` is deployed from that `main` (founder's own go; done on 2026-12-25). Without either the screen says to everybody that the review could not be reached, or that reviews are paused;
3. that deploy's check with three accounts made for it (F free, P with PRO, N without a profile) is done and in its record, each text read by a person (done on 2026-12-25, all eight steps right, and cleaned up). Its step 7 is this landing's: the web build of this branch, on our own machine and not published, signed in as F, shows F's stored review. The function knows the app's requests from one shared file; the step shows that they arrive and that the app reads what comes back. It needs a computer, not the founder. No fourth account is made: a new one has no logs, so the button would not come, and the only way to fill one is the debug simulation, which would write a whole journey into the live tables;
4. the founder's yes to the page "Captain's Log Switch-On", quoted in the record (given): decisions 6, 7, 8 and 9 (when a weight change is too fast; our own sentences; the one free review, what it opens and what a way back takes; no reading without internet, and where a review is kept). The page also shows what else this landing puts in front of users: the row on Profile from day 1, the paywall's two lines, the lines without a connection and while reviews are paused, the new sentence under Privacy & Permissions, and that the listen with TalkBack comes with the next app version;
5. the record says `review_rounds: 2`, `verdict: converged`, `bpass: accepted`, with GitHub's checks green.
A merge to `main` puts it live in the web app within minutes, the row and the paywall's lines whatever the server says. Nothing but these conditions stops an early merge.

## 1. What a user sees
| When | Free | PRO |
|---|---|---|
| Day 1 | the row "Progress Review", "What your last weeks add up to", above the Captain's Log; the screen says which parts a review has and what each still needs | the same |
| From week 2 or 3 for somebody who logs everything, later for others | when three parts are ready, or two with one strong reading: a line on Home for three days, once, and the button to write the one free review | the same, for this month's |
| After it | the review stays; the two diet plan suggestions are open for 14 days, the day itself being the first; each comes only when the food log supports it | a new one each calendar month (IST) |
| Under 18, underweight, losing too fast, very little food in the log, or no date of birth, height or weight in the profile | a review without goal, weight and food, which says so, and to ask a doctor about eating; it is not kept and spends nothing. Where the profile lacks something, a line says it and EDIT PROFILE stands under it. Home says nothing | the same |
| Without internet when the app starts | one line, "Your logs have not finished loading on this phone. The review opens when they have."; no button | the same |
| The connection is lost later | at most 20 seconds of waiting (up to about a minute when a gateway in between says it is busy: the question is then sent up to two times more), then one line, "The review could not be reached just now.", and TRY AGAIN; no parts and no review, also not one that was written before | the same |
| While the server's switch is off | one line, "Reviews are paused for now."; no parts, no button. Somebody the phone itself flags reads it only after WRITE MY REVIEW, above the text of a review without weight and food | the same |

The paywall's list of what PRO holds gains two lines: "A written Progress Review every month" and "Suggestions from your own logs for food, calories and training".

## 2. Facts (the tree with the coach on)
- R1 `ProgressReviewFlag.enabled` is read in 6 places: the inputs, the news, the card rights, Home's mount, the row on Profile, the route's redirect. The debug panel is its one writer.
- R2 With the env switch `DISABLE_PROGRESS_REVIEW` (or a server without its half) every signed-in call is answered `disabled`. The screen is then the one line "Reviews are paused for now."; nothing is spent. The row on Profile stays, Home tells nobody anew.
- R3 The free review is spent only by a tap on WRITE IT in the sheet that names it, for the account and the parts of that moment.
- R4 Whether this user may see goal, weight and food is decided on the server at every read, from its own copy; the phone adds one flag only it can see.
- R5 Home asks the server once for each start of the app and day, until it has answered where the user stands for this period, and only when the phone finds enough parts and no flag (`progress_review_news_provider.dart`). A new user sends nothing. Somebody only the server flags is asked for again at each start, and so is everybody with enough parts while the server's switch is off: neither answer is kept.

## 3. What is changed
**P1** `progress_review_flag.dart` goes, with the panel's button and method and the six conditions of R1. The row stands on Profile always, also before there is anything to review, as the Captain's Log's does.
**P2** The two lines of the paywall (above).
**P3** While a review is being written a screen reader says so: the button is a live region for that time (review 1; the code had none there, although the ledger's note said that it was spoken). The line that takes the button's place when a review does not come is spoken too (review 2).
**P4** Profile, Privacy & Permissions says where a review is: "A Progress Review you ask for is kept in your account on our server." The dialog said until now that the server is used only for backups, AI and community features; a review is none of these.
**Not changed:** when a review opens, its words, the safety rule, the one free review, what it opens, the server.
**Not built, on purpose:** a suggestion shown closed to somebody who cannot get it (`athlete-state-as6e3-review-opens.md`, section 5). No locked card is shown anywhere.

## 4. Tests
`captains_log_profile_row_test.dart`: the row stands with an empty `configBox` and computes nothing; the retired switch is nowhere in `lib/`. `progress_review_app_behavioral_test.dart`, `progress_review_news_behavioral_test.dart`, `free_review_opens_cards_behavioral_test.dart`: the lines that switched it on go, and so do the cases of the state without it; what the logs, the account and the server decide is asked as before. `captains_log_news_slot_test.dart`: Home's mount without a condition. `signed_out_provider_rebuild_behavioral_test.dart`: the line that switched it on goes. `paywall_mode_none_behavioral_test.dart`: the two new lines, with and without a purchase; `paywall_play_body_behavioral_test.dart`: both stand in the sheet of the Play build too. `progress_review_screen_test.dart`: the button is a live region while it says WRITING and not before, and each line for a review that does not come is one. `captains_log_profile_row_test.dart` also reads the row's second line.
Mutants on a copy: see section 7.

## 5. Documents
The ledger entry to `resolved:`; `functionality-flow.md` (PROF-28, and PROF-24, which still said that a free user gets two of the suggestions), `business-rules.md` (a line under FREE and one under PRO), `athlete-state.md`, `ai.md`, `coach-one-rule.md`, `sot_registry.yaml` (three concepts), the design's flag line, `docs/operations/GO_LIVE_CHECKLIST.md` (row 3.7: two lines of the published privacy policy, below), `lib/features/{home,profile}/CLAUDE.md`, OI-300 (what is left: AS6e-2). The phone checks for the next app version: the row, the sheet, a listen with TalkBack to WRITING and the review, the paywall and a review at the largest text size, Home's line beside the log's, the two diet plan suggestions after the free review.

**The published policy** (icanbefitter.com/privacy, read 2026-12-24) already names the progress review as a use of the logs. Two lines are not exact any more: it says that Google Gemini powers the review, which has no AI text now, and its list of what our server holds does not name the written review. Neither promises less than what happens; the founder changes them with the microphone line that is waiting anyway.

## 6. Risks and the way back
- **A safety rule that errs.** The rule runs twice (phone and server), over one fixture; a read that fails is "try later", never a full review.
- **Requests.** Home's (R5), and one `status` each time the screen opens or is come back to. No AI call.
- **Work on the phone.** What Home has to know is worked out once for each start and day. Measured 2026-12-24 on the VPS (debug build, median of 15, a year of logs): 48 ms, of which 1 ms is the review's own; the rest is the Captain's Log and the food history, which Home's line about the log works out anyway while it has something to say. For somebody who has read all of it, this line now asks for it instead. It stops once the server's answer for the period is recorded and the three days of Home's line are over, whether or not a review was written. It never stops for somebody the phone or the server flags, for somebody who has too few parts, and while the server's switch is off: nothing is recorded there, so it is worked out at each start. Two years: 86 ms. A phone's release build was not measured.
- **What is kept, and where.** A written review stands on the server alone, never on the phone, and so it is not in "Export data", which writes what the phone holds. It goes with the account (`ON DELETE CASCADE`; shown once with a real account in the server's check). One review cannot be deleted alone. It holds our sentences with the user's numbers: names of lifts and their weights, the rate of the weight, the goal date, sleep and steps.
- **What is sent.** With every request the account's id and the login. For a review the facts as codes and numbers (names of lifts and best sets, training days, goal date or gap, weight per week, logging days, the meal short of protein, sleep, steps), and the names of the phone's safety flags, which the server counts and does not write down. Somebody the phone flags sends neither goal, weight nor food. Somebody only the server flags sends all of it, and the server leaves goal, weight and food out.
- **Under 18.** The app takes people from 13. Their review has no goal, weight or food and is not stored; what is sent for it are names of lifts, training days, sleep and steps. OI-305 decides the ages and the rules for minors before the store launch.
- **A paywall that is longer by two lines.** All three kinds of it scroll; the button stands lower on a small phone at a large text size (a phone check).
- **The way back, two of them:**
  - `DISABLE_PROGRESS_REVIEW` on the server stops every app, at once or after a few minutes. The screen is then one line; a line that already stands on Home stays for the rest of its three days and leads there; the paywall goes on naming the monthly review; a review that was written cannot be read while it stands; the 14 days of the diet plan suggestions go on, because the phone keeps their day.
  - A revert of the one commit takes the row, Home's line and the paywall's two lines away: in the web app within minutes, on a phone with its next version. It also closes the 14 days at once, and somebody's one free review is then spent and cannot be read until the review is back. It is one clean revert only until the next switch-on stands on it (the old Predictions go right after); then the server's switch is the way.
  Reviews already written stay in the table.

## 7. Mutants
16 breaks on a copy, each applied alone, the tests of its place run, the file put back. All 16 are caught.

- **The way in (0 to 3):** the row under another title, the row opening another page, the page sent back to Profile, Home without the line.
- **Whose data (4, 6, 7):** the 14 days of the diet plan suggestions read for another owner, Home speaking before the restore has settled, Home's line kept after a change of account.
- **When there is enough (5):** a review offered while the user's own logs are still coming back.
- **The paywall (8, 9):** each of the two new lines gone.
- **After review 1 (10, 11):** the button no live region while it writes, the two lines missing from the Play build's sheet.
- **After review 2 (12 to 15):** the button a live region always, the line for a review that does not come not spoken, the row without its second line, the second line of the paywall missing from the Play build's sheet.

## 8. Review 1 (one independent seat, 2026-12-24): what was done with each point
No P0, no P1, 4 P2, 7 P3; the code was found sound, eight breaks, all caught. **Taken:** what the screen really shows offline and while the server is switched off (P2-1); the way back in full (P2-2); sleep and steps in a review without weight and food, which the founder is asked on the page (P2-3); the live region for WRITING, and the listen with TalkBack as a check of the next app version instead of a condition (P2-4; the founder accepts it on the page, or somebody listens to a debug build on a phone before the merge); how often Home asks, what it costs, the business rules, the sentences that still spoke of a switch, a call from the app itself, export, deletion and minors, the test of the Play sheet.
**Not taken:** other words after a lost answer (P3-7): TRY AGAIN asks where the user stands and shows the review if it was written.

## 9. Review 2 (another seat, 2026-12-24): what was done with each point
No P0, no P1, 4 P2, 10 P3; the code sound again, five breaks of its own, two of them green. **Taken:** the start without a connection, which has another line and no button (P2-1); when the work on the phone stops and when it never does (P2-2); the app's own call as a step of the server's check with its account F, which is deleted right after, instead of a fourth account that could not have met the condition (P2-3); the founder's page, which left out seven things and showed a free user a line only PRO reads (P2-4); all causes of a review without weight and food; the two tests that stayed green, the spoken line after a failed answer, the second line in the Play build's test; the head of the server's function, changed with the server's half because that landing deploys it (P3-5); what the ways back leave standing; what is sent and kept, and the sentence under Privacy & Permissions (P3-7); the reason about TalkBack (P3-8).
**Not taken:** nothing. The server plan's sentence about today's apps (P3-10) is true on the day of its own deploy and stays.

## 10. The code review (one seat without context, 2026-12-25): 0 P0, 0 P1, 1 P2, 6 P3; 14 breaks of its own, three not caught
The code was found sound. **Taken:**
- **P2, three texts that are true only with the calorie cards** (the paywall's second line, PROF-24, the rule about PRO): the cards are merged before this landing, and the two documents are read again after `main` is merged in. `enable_reminder_time` stays off: no text of this landing promises that card to a user.
- the row about a lost connection in section 1;
- a test for the sentence under Privacy & Permissions, and one each for the two spoken states that had none (the review itself, and "Looking up your review");
- **no error report for a phone without a network.** Home asks the server by itself once for each start and day; for somebody who opens the app offline every day that was one report a day of something that is no error. The question where a user stands is not reported when nobody answered; an error the server gives, an answer that cannot be read, and a review somebody asked for are, as before.
Seven breaks for these, seven red.
**Not taken:** other words for the paywall's first line ("A written Progress Review every month"): the founder approved them on the page, and the screen itself says what a review still needs.
