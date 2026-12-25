# AS6e-2a: the second Progress Review (what changed since an earlier one, other words, all reviews in one place)

Programme: Captain's Log, step 6e (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6e; OI-300). After `flip-progress-review.md`. Status: v4, 2026-12-25 (both reviews and the code review answered, sections 8 to 10). Tier platform (`supabase/functions/progress-review`), no migration, one deploy of `progress-review` with its own go. Execution: inline, one worktree, one pull request.

**In one sentence.** A PRO user's later reviews say how far they have come since an earlier one, do not read like the one before, and all of them can be opened again.

**Why now.** The first review of this app was written in December 2026; from 1 January 2027 a PRO user can write a second one. Without this it is the same form with other numbers, and a PRO user pays every month.

## 1. What a user sees
| Who | When | What |
|---|---|---|
| Free, day 1 to their one review | always | as today |
| Free, after it | always | as today: one review, so no comparison and no list |
| PRO, first review | first month | as today; with a free review before it, it counts as a second one |
| PRO, second review | second calendar month | every sentence in other words; the button ALL REVIEWS under it. No card SINCE YOUR REVIEW OF {DAY} yet: it needs one that is 56 days old |
| PRO, third review and later | from the third month | the card with up to five lines: each lift that both reviews name, protein, the food log |
| PRO ended, with stored reviews | always | they can still be opened: what was paid for stays |
| Under 18, underweight, losing too fast, very little food, or something missing in the profile | always | none of it: no comparison in a reduced review, no button, and the page says "Your stored reviews are not shown right now." |
| Without a connection | always | the page says that the reviews could not be reached, and TRY AGAIN. Nothing of a review is kept on the phone, as before |

**Which earlier review.** A lift's own line in a review compares the last four weeks with the four before them. A review that is less than 56 days old would have counted some of the same days: the card would say the same again, or the same with a slightly other "before". So the card looks further back: the oldest review of the last 370 days that is at least 56 days old and says something else than today's. In the third month that is the first review, and it stays that one: "80 kg at that review, 100 kg now".

**The lines.** They judge nothing and leave nothing out that got worse. The title names the day; the numbers are those of the four weeks up to it, as that review said them.
| Code | Comes when | Sentence |
|---|---|---|
| `since_lift` (at most three: a review holds three lifts) | the same lift, by its name, stands in both, both sets have repetitions, and the earlier set is neither today's nor the one today's own line starts from | "{{lift}}: {{before}} at that review, {{now}} now." |
| `since_protein_enough`, `since_protein_short` | the two reviews say different things about protein | "On average, your days of food were short of protein at that review. Now they bring enough." / "On average, your days of food brought enough protein at that review. Now they are short of it." |
| `since_logging` | the same number of days was read, and four days more or fewer hold more than a single meal (one a week) | "You logged more than a single meal on {{before_days}} of {{window_days}} days at that review, and on {{good_days}} now." |

Sets stay in kilograms, as everywhere in a review.

## 2. Facts (read at 4cf3ec42c)
- F1 `composeReview` is pure and knows no earlier review. A stored review holds the findings it shows (at most three wins, three watch-outs, four notes; three lifts), each with its values: that is what can be compared.
- F2 `CATALOGUE` is also the list of codes the app may send (`parseRequest`), so the new lines may not stand in it.
- F3 Every fact of a review reads the last 28 days (food, weight), a lift 2 × 28 (`kLiftHalfDays`). Assisted lifts never get into a review (`lift_progress_reader.dart`).
- F4 `ReviewDoc.of` reads named fields; one it does not know changes nothing. The contract stays version 1, and an app of today shows a new review without the card.
- F5 Reduced reviews, and those with a finding left out, are not stored; they are composed before anything stored is read.
- F6 `very_low_intake` is known to the phone alone. So the phone has to have looked for flags before it asks for a stored review.
- F7 Every ask but `status` was treated by the app as one that spends the quota (sent once, a lost network reported).
- F8 A 503 the function wrote is not sent again (`isHandlerAnswered`, `supabase_service.dart`; the test "sent again, but not when the function itself said later"). That part of OI-300 is done.

## 3. The change
**Server**
- S1 `since.ts` (new, pure): the table `SINCE`, `sinceOf(findings, earlier, today)`. What a stored review holds is read with care: another shape gives no line and no error.
- S2 `contract.ts`: every code gets `other`, the same in other words, with the same places. The ask `list`; `onlyLooks(ask)` says which asks carry no finding.
- S3 `compose.ts`: `wording: "other"` takes those words and stands in the review; a review without the field is in the first ones, so the first review of everybody is byte for byte what it is today.
- S4 `index.ts`: before a review is written, one read of the user's stored ones (newest first, 24 at most). The new one takes the other words than the newest, and gets `since` when there is one. A review that is not stored has neither. `several: true` stands beside where the user stands (one read of two ids) and beside every stored review it answers with, when there are more. `list` is answered after the safety check, like `status`: the stored reviews, newest first, or `{status: "state", reduced: true}`.
- S5 The switch `DISABLE_REVIEW_COMPARISON=true` turns off this alone: every other answer is then as today's, a comparison that is stored already is not sent, and `list` says `disabled`; a stored review keeps the words it was written in. A review written meanwhile is in the first words, so two in a row can be.

**App**
- A1 `ReviewDoc.since` (`day`, `lines`), `ReviewStanding.several`, `ReviewWritten.several`, `ReviewList`. A comparison that cannot be read takes away its card alone; a stored review that cannot be read keeps its row, with the day and the word that the app has to be updated.
- A2 `ReviewAsk.list`, `ReviewAsk.writes`: only an ask that writes is sent once and reported without a network.
- A3 `reviewViewOf` says whether the button is there (`several`: under a review that stays or an older one). `reviewListViewOf` says what the page shows; a flag, and logs that are not there, come before every answer.
- A4 `progressReviewListProvider` asks each time the page opens, again for another account and after a flag that went, and never with a flag. It keeps nothing. Whose facts they are needs no second look: `ownLogsAreBack` gives them only when the open boxes are of whoever is signed in.
- A5 The page `/profile/progress-review/all` (`progress_review_list_screen.dart`): one row a review with its day, the newest 24 (two years), one open at a time, drawn by `ReviewDocView`, which was taken out of the review's own screen unchanged. It shows all stored ones, the newest too: nobody has to work out on two sides which one is left out.

**Also in this pull request, one sentence for the coach** (`_shared/captains_log_prompt.ts`): the app sends four entries of the Captain's Log, the text explained three. USUAL FOODS is a habit, not today's meals. Found by the code review of `flip-coach-reads-log`, whose own half is the app's; this one goes live with the deploy of `ai-proxy` that stands before it.

**Not changed:** when a review can be written, what it reads, the free one, the safety rule, the paywall, the first review.

## 4. What is left of OI-300 after this
- **AS6e-2b, a setting that turns goal, weight and food talk off:** it needs a column of the profile and a place in the settings. `blocked_on_user`: the founder decides whether it comes and where.
- **AS6e-2c, a button from the review to the coach:** `upstream_blocked` by `flip-coach-reads-log.md` (the coach has to know the review); reopen when that is live.
- Two wordings are what a monthly reader needs not to read the same sentence twice in a row; a third is not planned.

## 5. Tests
Deno: `since_test.ts` (each line comes and does not come; worse is said like better; 55, 56, 370 and 371 days and midnight in India; which of several; the number of days against the app's own, over the shared file; stored reviews of other shapes), `contract_test.ts` (the rules of our sentences over both wordings and the new lines; none of the new codes may be sent; the shared file), `index_test.ts` (four months in a row, with what is stored; only this user's; nothing beside a review that is not kept; the list's order, limit and columns; `several`; the switch off = today's answers). The test's own database double now honours the limit, the columns and every filter: before, a read without any of them passed.
Dart: every sentence in both wordings and both units; `since` in every broken form; the page over the real notifier (from the button and back; a flag that comes and goes; another account; opened by its address; each way they do not come; twice the text size at 320 dp and the screen reader); over real HTTP: what is sent, that it is sent again after a gateway error, that a phone without a network is no error, another account while it runs.
Mutants of every condition: in a copy of my own (Deno has no runner on GitHub), counted in the record.

## 6. Order and the live steps
1. The founder reads the new sentences on a page (they are ours, and stored for good).
2. The merge. The web app has the page and the card within minutes; nobody sees either, because the server says neither `several` nor `since` yet.
3. The deploy of `progress-review` from the merged `main` (`verify_jwt` true, `deno check` before it), with the founder's own go; the version before it is saved.
4. A check with a throwaway PRO account whose first review is moved back 100 days in the table: the second one has the card and the other words; the list has two rows. Then the account deletes itself.

**The way back:** the switch (one secret), or the version before. With the switch no comparison is sent any more, the stored ones included; the version before sends a stored one as it stands. Nobody can correct a stored review (the function may only read and add), so the switch comes first.

## 7. Risks
- **The rules of a fact can change between two reviews.** The comparison goes back a year at most; a change of what "enough protein" means would make one line wrong for that long. The batch that changes such a rule has `since.ts` to look at (it greps for the code names, CLAUDE.md §4.1.5).
- **A renamed lift** is another lift and gets no line.
- **A long pause.** Somebody who comes back after months reads that they lift less than before. It is true, neutral, and beside a plan for the next four weeks.
- **More reads:** one small one for each `status`, one of at most 24 rows (about 1.5 KB each) for each review written, at most one a month.

## 8. Review 1 (needs-changes: 0 P0, 3 P1, 9 P2, 5 P3), and what became of it
| Point | Answer |
|---|---|
| P1-1 14 days are too few, the windows share days | 28, one constant, tested at 27 and 28; the title names the day. While folding it a second fault was found: a comparison with last month repeats the lift's own line. So the base is the oldest useful review, not the last one |
| P1-2 `earlier` could leave out another review than the one shown | nothing is left out any more: the page shows all of them |
| P1-3 the page could show food talk to somebody only the phone knows is flagged | A3, A4: nothing is asked or shown before the facts are read and unflagged; tests for each state |
| P2-1 the new codes in the catalogue | a table of its own; a test that none can be sent |
| P2-2 four places treat a new ask as a review | `onlyLooks`, the flagged branch, `writes`; the page's own words for a server that does not know the question |
| P2-3 the goal's day | the line is cut: its date is a forecast, and a changed target weight leaves no mark |
| P2-4 protein only one way | two codes |
| P2-5 lifts under-specified | "then" = the later set of the earlier review; names without upper case; no repetitions, no line; order of the review |
| P2-6 wording | not stored = first words, no comparison; the new lines have one wording: they come with other numbers |
| P2-7 old rules, broken shapes | 370 days; `since` broken = no card |
| P2-8 reads | `status` keeps its reads, one of two ids is added |
| P2-9 what is left of OI-300 | section 4 |
| P3 deploy, switch, mutants, documents, the drawing | sections 3, 5 and 6 |

## 9. Review 2 (another seat, with the draft; needs-changes: 0 P0, 0 P1, 2 P2, 11 P3), and what became of it
| Point | Answer |
|---|---|
| P2-1 a review 28 to 55 days old still shares days with a lift's own line | 56 days, for every line; a test with a best set on the edge |
| P2-2 a stored comparison cannot be taken back | the switch takes it out of every answer; section 6 |
| P3-1, P3-2, P3-3 "then"; other words that say more or are clumsy | "at that review"; eight sentences changed |
| P3-4 the days are pinned to nothing | the shared file holds 56, the app's test compares it with `kLiftHalfDays` and `kLoggingWindowDays` |
| P3-5 a review that is there already answers without `several` | added |
| P3-6 "the most lines" moves the day that is compared with | the oldest that differs; nothing is counted |
| P3-7 a set with more weight and fewer repetitions | kept: both sets stand there, nothing is called better or worse, and "105 kg for three after 100 kg for five" is what progress looks like |
| P3-8 the page | the button is off while a review is written, as every button of that screen (it was); the row says "Review of 5 Jan 2027" to a screen reader; the system's back from a typed address is as on every page of the app |
| P3-9 documents | corrected; the closure list is `docs/audit/as6e2a-review-comparison.closure.yaml` |
| P3-10 a month with the switch on | said in S5, tested |
| P3-11 24 reviews | said in A5 |

## 10. Code review (a third seat, at fabcd3300): 0 P0, 0 P1, 0 P2, 6 P3
| Point | Answer |
|---|---|
| 1 another phone's review of this month counted as an earlier one | rows of this period are left out of "earlier"; a test with a quicker phone |
| 2 a failed read of the earlier reviews is an error | the read of two ids for the button is none any more: without an answer there is no button this time. The read before a review is written stays one: nothing is spent, and what is stored without its comparison stays so for good |
| 3 a title of the closure list said the opposite | corrected |
| 4 three sentences not exact | corrected (S5, `athlete-state.md`, PROF-28) |
| 5 the coach's sentence is tested by its title only | it says `snapshot.meals_today` now, and `server_text_snapshot_paths_test.dart` checks that the app sends that |
| 6 a list of which no row can be read said that none is stored | it says that the reviews could not be reached |
