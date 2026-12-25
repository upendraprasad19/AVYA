# "Your own logs are back" asks for every part, and remembers it (OI-744)

Status: v4, 2026-12-25, after both reviews (sections "Review 1" and "Review 2"); the draft is built. Tier L (sync engine). App only: no server file, no migration. It lands before any of the pages that ask the question is switched on (`enable_captains_log`, `enable_proposals`, `enable_progress_review`, `enable_coach_athlete_state` are off on `main`), so today's users see no change but two: the streak's mark is no longer written for a session that was closed and opened again during the restore, and the counts in an export count the exported rows. Execution: inline.

## What is wrong
`restoreSettledForCurrentUser` (`lib/core/services/sync_service.dart`) was made for the streak: the restore of THIS run brought back the plan, the workouts, the completions, the profile, the progress and the freezes. Four readers take it for "this user's logs are on the phone":

| Reader | Shows |
|---|---|
| `lib/features/profile/providers/own_logs_back.dart` | the Captain's Log page, the suggestions, the inputs of the Progress Review |
| `lib/features/profile/providers/captains_log_news_provider.dart` | Home's news line |
| `lib/features/profile/providers/progress_review_news_provider.dart` | Home's line for a new review |
| `lib/features/ai_coach/services/coach_log_for_turn.dart` | what the coach is told |

It answers the wrong question twice:
1. **A yes with a part missing.** A new phone brings the workouts back and loses the food, the water, the weigh-ins, the exercise logs, the sleep, the steps or the saved diet plan on the way. The log then says "0 of 14 nights" to someone with a year of sleep, a suggestion counts from half a food log, and a review, which is written once and kept, is written from it.
2. **A no with everything there.** The mark is of this run. A start without a network, or one whose refresh lost one part, closes the page for a user whose whole history has been on this phone for months.

How often, from the error reports of the test accounts, 14 days to 2026-12-24 (a time in which the database was overloaded): 78 restores, all of them counted as good at the time; 23 lost at least one part of the own logs, 14 of them the food.

## The change
1. **A mark for each part** (new `lib/core/services/sync/own_logs_back_marks.dart`). `kOwnLogsParts` names 17 parts by the op type under which their restore reports a failure, and the box each lives in: profile, progress, preferences, saved diet plan; plan, workouts, completions, scheduled workouts, the filter of deleted templates, exercise logs and their sets; food (both forms of its restore); water, weigh-ins, sleep, steps. `own_logs_back_<op type>` = the IST day on which the part last came back. It lies in the box that holds the part's rows, because a damaged box is deleted and opened anew (`HiveUserSession._openRoot`) and must lose the mark with the rows. The boxes belong to one account and are wiped at the sign-out, and the marks with them. A mark is a plain string: whoever walks a whole box looks for maps. Nothing of it is sent.
2. **Who writes.** `_settleRestoreMarker`, for every part that reported no failure, when the restore reached its end (good or partial, not stopped or broken off) and the open boxes are still the ones it wrote into (`restoreWroteIntoOpenBoxes`: the account, the owner, and the count of opened sessions, which sees a sign-out and a sign-in of the same user in between). The streak's mark had no such count and gets the same condition. The collector (`sync_restore_failure_collector.dart`) notes the parts' failures in a second set of its own; `current` stays the streak's list, so `RestoreResult`, `restore_completed` and the banner do not change. At most one write a day for each part.
3. **Who reads.** `ownLogsBackForCurrentUser` = the signed-in account owns the open boxes; this start's restore is over, however it ended (`_restoreEndedUserId`, in memory); and every part came back within the last 7 days (`kOwnLogsBackMaxAgeDays`; a mark of day D counts to the end of day D+7, one from the future not at all). The four readers ask it. The streak, the rank, the units and the phases keep the old question.
4. **Who tells the readers.** A restore that reached its end is followed by the heals and `restoreCompletedTick`, as before. One that broke off had no signal: `restoreGaveUpTick`, bumped after the answer changed, and watched wherever the first is (`ownLogsAreBack`, the two lines on Home).
5. **The answers given on another phone** to a suggestion are read after every restore that reached its end, no longer only after one without a lost part: a phone that is open with an earlier day's marks must not ask again what was answered elsewhere. They come one request after the restore, as before.

**Why 7 days.** A restore brings back all that this phone lacks (every table from 2020-01-01; the plan by its watermark, with the weeks that are missing), so one good one is enough, and from then on this phone writes its own logs. Only what was logged on ANOTHER phone can be missing. A phone that lay in a drawer for months must not speak of "your last 28 days"; within a week a second phone is at most a week behind.

**Why it waits for this start's restore.** On that second phone the missing days arrive within seconds of the start. A suggestion or a review made in those seconds would count without them.

## Which parts, and why not the others
What the facts of the Captain's Log count from (`docs/architecture/athlete-state.md`, "Learned facts"), what the suggestions read or ask beside them (the saved diet plan, for the protein card; the preferences, because the card about the reminder time must not come to a user who switched reminders off), and what decides which rows count (the plan, the profile, the deleted templates). Not on the list:
- **Freezes**: they matter to the streak alone.
- **Session changes** (`restore_session_changes`): they run outside the restore and stay owed until they came. No reader waits for them: a missing session gives fewer swaps, so a card less, never a wrong one.
- **Decisions on suggestions**: `proposalsProvider` waits for `ProposalDecisionStore.pulled`.
- **Measurements, readiness, saved meals, custom items, the coach's chat**: no learned fact and no suggestion counts from them.

## What a user sees
| When | Before | Now |
|---|---|---|
| New phone, everything came | open after the restore | the same |
| New phone, food or sleep lost | facts and cards from half a history | the page says that the logs are not on the phone yet (an entry that has enough of what did arrive still shows, as before); no card, no news, no review, and the coach gets no log. It opens when each missing part has come once, at the latest at the next good start; what came today need not come again |
| The usual phone, no network or a part lost at this start | the page is closed for the run | open as soon as the restore has given up or ended |
| A second phone, opened after five days | closed until the restore ended well, then right | closed until the restore ended, then right |
| A phone not opened for more than a week, no network | closed | closed, until a restore |
| New user, free or PRO, day 1 and later | nothing to bring back: open after the first restore | the same |

## What it does not see (as the old mark)
A failure nobody reported is no failure to it: the ceiling of 50,000 rows of one table, and single food rows the slot engine leaves out because it cannot read them. Food also counts as lost when its turn did not come within 15 seconds or a meal was logged in the middle of the first restore (`restore_nutrition_slots` without an error); the next start brings it.

A part that fails at every start keeps the page closed. It is not silent: each failed part reports itself in `client_errors` at every start, which is how the numbers above were counted.

## No switch
One condition of pages that are new with this programme; the way back is a revert. After it the marks lie in the boxes and nobody reads them. The switches of the pages themselves stay.

## Tests
- `test/sync/restore_honest_result_test.dart`, on the real `restoreFromCloudForUser` with a fake server and real boxes: each part's table down on a new phone, one at a time (nine that the streak does not need: the restore stays a success and is settled; five that it needs: partial); parts that do not count; the marks by name in the box of their rows, written out; two starts that lost different parts make a whole one; a later failure takes nothing back for 7 days, and on the eighth the part is missing; a mark from the future; the next start, asked every millisecond until its restore is over; a start without a network; a restore that broke off, and its signal; a cold start that opens the boxes itself; the same user out and in again in the middle of a restore; each clause of `restoreWroteIntoOpenBoxes`; an emptied box; nobody signed in and another account; the single call that loses a table.
- `test/contracts/streak_reckon_restore_settled_behavioral_test.dart`: the collector's two sets, `clear` over both, every part is a name a restore step reports.
- One case per reader with the first answer yes and the second no, and one from real marks to the page without a network: `captains_log_provider_behavioral_test.dart`, `captains_log_announced_behavioral_test.dart`, `progress_review_news_behavioral_test.dart`, `calorie_card_behavioral_test.dart`, `coach_captains_log_behavioral_test.dart`.
- The manifest `streak_decay_restore_settled_marker_writer_to_reader_test.dart`: the readers of both questions by name, the one writer of the marks and its place.

## Registry
`docs/sot_registry.yaml`, concept `streak_decay_restore_settled_marker`: the own logs, their writer and the four readers. No new concept: it is the same writer.

## Review 1 (needs-changes: 0 P0, 0 P1, 3 P2, 5 P3)
| Finding | Answer |
|---|---|
| P2-1 the protein card reads the saved diet plan, which was on neither list | on the list now |
| P2-2 the clear of the in-memory mark on an account change had no test that needs it | there is no such mark any more; the marks are in the account's own boxes |
| P2-3 nothing repairs a lost part inside the run, and the cost was not measured | measured (above). Remembering each part is the answer: a phone that has the logs stays open, a new one needs each part once |
| P3-1 food can count as lost without an error | named |
| P3-2 silent partial answers | named |
| P3-3 "session changes have a mark of their own" said too much | corrected |
| P3-4 gaps in the tests | the comparison of two marks is gone; both paths of `clear` stay with the collector's test |
| P3-5 three sentences | corrected |

## Review 2 (needs-changes: 0 P0, 0 P1, 3 P2, 7 P3; 10 breaks of its own)
| Finding | Answer |
|---|---|
| P2-1 open before and during this start's restore: a second phone would speak from old rows | the answer also needs this start's restore to be over, with a signal when it broke off; the other phone's answers are read after a partial restore too |
| P2-2 the reminder card asks the preferences, which were on no list | the 17th part |
| P2-3 three guards without a test: the box of a mark, the account at the write, the 7 | the marks by box written out; the condition is a pure function with a case per clause; the 7 and the eighth day in numbers |
| P3-1 a mark from the future counts as good | it no longer does |
| P3-2 the test seam was public, and no test went from real marks to a reader | the seam is private to `SyncService`; the case is there |
| P3-3 stale sentences in the registry and two comments | corrected |
| P3-4 three sentences of this plan | corrected |
| P3-5 the export's counts of workouts and health rows counted bookkeeping keys, 12 more with the marks | they count the rows exported |
| P3-6 out and in again as the same user during a restore wrote marks for emptied boxes | the count of opened sessions is part of the condition, for the streak's mark too |
| P3-7 a part that never comes keeps the page closed, silently | not silent: see above |
