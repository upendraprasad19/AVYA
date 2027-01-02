# AS6e-1b, -1c, -1d: asking for a Progress Review, and its screen

Date: 2026-12-24 (v3, after reviews A and B). OI-300. Comes after AS6e-1a (`docs/plans/athlete-state-as6e1a-review-findings.md`: `reviewMaterial`, `reviewReady`, `reviewFlags`, `reviewRequest`), on AS6c (server, live, switched off) and AS6d-1 (the server's own safety check). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` sections 4, 5; `docs/superpowers/specs/2026-10-03-progress-review-design.md`, founder decision 8 (free: one for life, PRO: one per IST month). Tier **L** for 1b (an Edge Function) and 1c (one line of `supabase_service.dart`), M for 1d. Execution: inline. 1b and 1c share the worktree `as6e1-review-app`, one pull request and one code review with AS6e-1a (none of the three has a value of its own); 1d has its own (`as6e1d-review-screen`). Records `docs/plan-reviews/<branch>.md`. No migration. No deploy of its own: `progress-review` goes out once, after AS6d-2, with the founder's go. Dark behind `PROGRESS_REVIEW_BUILT = false` on the server and `enable_progress_review` in the app.

**One sentence.** The server says where a user stands and never spends the free review without the user's yes; the app keeps nothing of it and one pure function decides what is shown.

## 0. The landings
| Landing | What | Size |
|---|---|---|
| **1b** | Server: the question `status`, the yes to the free review, the user the request is meant for; two keys more in the app's `reviewRequest` | `contract.ts`, `index.ts`, their tests, the fixture of the requests and a new one of the answers |
| **1c** | App: the facts, the call, what is shown, the notifier. No screen | six new files, one guard moved into its own file, one line of `supabase_service.dart` |
| **1d** | The screen, its texts, the row on Profile, the route, the switch in the dev panel | |

## 1. Who sees what, and when
| | Free | PRO |
|---|---|---|
| Day 1 | The row `Progress Review` on Profile. Behind it the five parts a review looks at, each "ready" or what is missing for it, in the words of the Captain's Log | the same |
| Week 1 | protein can be ready after three full days of food; no button yet | the same |
| Week 2 to 3 | the food log is ready after two weeks; who logs everything has three parts: the button | the same |
| Week 3 to 8 | who only logs food (day 15) or only trains (week 6 to 8, when a lift has moved): the button too. Who only weighs in has one part and no button: a review of one line would be the one for life | the same |
| The tap | a sheet first: this is the one free review, N of 5 parts are ready | no sheet |
| After it | the review stays readable | the review of this month, a new one from the 1st |

## 2. AS6e-1b: the server
The request gets two keys (exact keys, as today; the function was never switched on, so the contract stays at version 1; a body of the old shape is 400 `bad_request`):
- **`for_user`**: the id the phone built the request for. Not the token's user: 409 `other_user`, nothing read, nothing written. `callFunction` takes the token when it sends, and an account switch in that moment would write B's one review from A's logs. It is checked after the shape of the body (400 comes first) and not at all while the function is off.
- **`ask`**:

| `ask` | Findings | Answer |
|---|---|---|
| `status` | must be empty | `{status: "state", reduced: true}` and no other key when this user gets no goal, weight and food talk (the check of AS6d-1, or a flag the phone sends); else `{status: "state", reduced: false, period, done, review}`: `period` = `free_lifetime` or `pro_YYYY-MM`, `done` = the review of that period is stored, `review` = that one, else the newest stored one, else null |
| `review` | 1 or more | as today. **New:** when a review would be stored now in the period `free_lifetime`: `{status: "confirm_free"}`, nothing written. Not for a request that has nothing to say or lost a finding: those spend nothing, so they ask nothing |
| `free_review` | 1 or more | as today: the user has said yes to spending it |

The order stays: safety, tier (unknown = 503), period, stored. A stored review never goes to a flagged user, now also when it is only read. Every answer is logged by its code as today, with `ask` and, for `status`, `done`; new codes `state`, `confirm_free`, `other_user`. One `status` costs one look at the token and four or five reads of one row (up to 28 for the weigh-ins); there is no limit per user, as for `review`. The policy that lets an owner read their own `progress_reviews` stays; the app does not use it.
`reviewRequest` (1a) and `progress_review_requests.json` get the two keys; both languages read them. **`progress_review_answers.json`** is new: 21 answers as the real `handle` gives them (`index_test.ts` compares), read by the app's test (1c).
Tests: each `ask` with and without a stored review, for free, PRO, a PRO that ended, and one that ended and came back in the same month; `free_review` from somebody who is PRO by now writes the month's; findings with `status` and none with `review` are 400; `for_user` of another; a flagged user gets no review by any `ask`; two at once.

## 3. AS6e-1c: the app without a screen
| File | What it does |
|---|---|
| `lib/features/profile/services/progress_review_flag.dart` | `enable_progress_review` **and** `CaptainsLogFlag.enabled`, as `proposals_flag.dart` |
| `lib/features/profile/providers/own_logs_back.dart` | `ownLogsAreBack(ref)`: the private `_ownLogsAreBack` of `proposals_provider.dart:97`, moved, one text for both callers. The guard of `captains_log_news_provider.dart:52` stays its own: it compares with the owner its notifier began with, outside a build |
| `lib/features/profile/providers/progress_review_inputs_provider.dart` | the facts of one build: waiting (the logs are not back), failed (one could not be read), or `material`, `flags`, `profileGap`, `partFailed`. `autoDispose`, watched by the screen only (1d); reads `captainsLogProvider`, `goalForecastProvider`, `nutritionHistoryProvider`, `weightHistoryProvider`, `userProfileProvider`, and calls `reviewMaterial` and `reviewFlags` |
| `lib/features/profile/services/progress_review_answer.dart` | pure: the review as a typed value, and every answer or error of the function as a `ReviewAnswer` |
| `lib/features/profile/repositories/progress_review_repository.dart` | the one call |
| `lib/features/profile/services/progress_review_view.dart` | pure: `reviewViewOf(inputs, state)`, the table of section 4 |
| `lib/features/profile/providers/progress_review_provider.dart` | the notifier: `open(inputs)`, `ask(inputs, {yes})` |

**Nothing is kept on the phone (an exception to rule 1, said here on purpose).** The review is the server's text, and whether this user may see it is the server's decision each time: v1 kept a copy, and review A found four ways in which it showed what the server no longer would. Nothing waits for the server that the phone knows: the parts of a flagged user and what is missing come from the phone at once. The price is that a review cannot be read without a network. It stands in `lib/features/profile/CLAUDE.md` and in the ship-dark entry, and on the founder's list before the flip.

**The call:** `SupabaseService.callFunction('progress-review', ..., timeout: 20 s)`. A `status` that meets a gateway 502/503/504 is sent again at most twice, soon (`functionRetryKind`: `gentle`): the function is called rarely, so it often starts cold. A 503 the function wrote itself (`try_later`) is not: the database is slow then, and the retries of all phones would meet the same spell (AS6d's second point; `maxColdStartRetries`). A `review` or `free_review` is sent once (`spendsQuotaPerCall`): it can have been written although the answer was lost.

| The function | `ReviewAnswer` |
|---|---|
| 200 `state`, `ready`, `confirm_free`, `disabled` | as they are |
| 200 `insufficient_data` | nothing to say: shown as refused, and reported when it is not a reduced one (the phone asks only with a part) |
| 400 `unsupported_version`; a review with a later `contract_version` | update the app |
| any other 4xx but 401, 408, 425 and 429 | refused: reported once with the function's closed code (it stands in `FunctionException.details`) |
| 401; or no session on this phone after the call failed (`currentSession == null`, never by a message's text: `callFunction` throws the same text for a lost network) | sign in |
| everything else: 503, 500, 408, 425, 429, a gateway, a timeout, no network, a body that is none of these (the report says only that it could not be read, nothing of it) | unreachable |

**The notifier.** Riverpod 3 keeps the object when `build` runs again, and `ref.mounted` stays true: so everything lives in `state`, `build` watches the token and starts from an empty state with a new `run`, and each continuation asks whether the state still has the `run` it began with (an owner alone cannot tell A from A again after B) and whether the open boxes are that owner's (a changed token has already given the state a new `run`). Not `autoDispose`: closing the screen while a request runs and opening it again must not send a second one; both calls do nothing while one runs.
`ask` builds the request (facts, flags, owner) and sends it with nothing awaited in between. It returns at once unless `reviewViewOf` shows the button. The facts carry the account they were worked out for (`ReviewInputsRead.owner`), and facts of another one are no facts: a screen can hold the last frame's for a moment after a change of account. With a flag of the phone: `ask: "review"` with the findings a reduced review can use (lifts, training days, sleep, steps) and no others. With `reduced` from the server alone: `ask: "review"` with all of them; it reduces the review itself, and a flag that is gone by then must not leave a PRO user with half a review for the month. Else `review`; or `free_review`, when the view says that it would be the free one **and** the caller hands over the yes of the sheet: the owner and the number of parts it named, both equal to those of this moment.
On `confirm_free` (a PRO that ended since the screen was opened) the state says free, and the button leads to the sheet. When the user stood as reduced until then, the state says nothing: where they stand is asked again before any sheet, so the one for life is never written from the two parts of a reduced review.
**After "unreachable"** the button is `TRY AGAIN` = `open()`: a review that was written although its answer was lost is there, and the ask is offered only if it is not.
Telemetry: `progress_review_asked` for `ask` only, with one word of a closed list: `ready`, `confirm_free`, `unreachable`, `signIn`, `update`, `refused`, `paused`. A reduced review is `ready`, and no number goes with it: one finding would tell. That an account is flagged is written nowhere (AS6c, AS6d).

## 4. What is shown: `reviewViewOf`
The first row that fits. A running request changes no row: it disables the button and shows that something runs. "Reduced" = a flag of the phone, or the server said so.

| # | When | What | Button |
|---|---|---|---|
| 1 | the facts are waiting | "not finished loading"; nothing of a review | |
| 2 | the facts failed | "could not be read" | try again = `retryCaptainsLog` |
| 3 | reduced, and the last answer was a problem | the problem's line, then the reduced lines | try again for unreachable |
| 4 | reduced | the reduced review of this run if there is one, else the parts `lifts` and `trainingDays`; the reduced lines | write, if one of the two is ready |
| 5 | the last answer was a problem: unreachable, sign in, update, refused, paused | its line | try again for unreachable |
| 6 | the server has not said where the user stands, or is asked again | a skeleton, no part named: the server may not want goal and food talk | none; the screen calls `open()` |
| 7 | an answer that was not stored (a finding was left out) | that review, "not saved" | write |
| 8 | `done` | the review, and when the next one comes | none |
| 9 | not `done`, an older review | that review, then the parts | write, if ready |
| 10 | not `done`, no review | the five parts | write, if ready |

"Ready" = `reviewReady(material, reduced: ...)` (1a: three parts, or two with a strong reading; for a reduced review one of `lifts` and `trainingDays`) and no part failed: a review with a hole would be the one for life. With a failed part rows 4, 7, 9 and 10 have the line of row 2 and its button instead of "write"; row 8 stays as it is.
A flag comes before everything the server sent, so one that appears while the screen is open, while a request runs or while the sheet is open takes the other texts away on the next frame, and an answer that comes later is not shown. A review that is not reduced is never shown to a reduced user, nor a reduced one to somebody who no longer is.

## 5. AS6e-1d: the screen (`/profile/progress-review`)
Row `Progress Review` under REPORTS above Captain's Log, only behind the switch; subtitle for everybody *"What your last weeks add up to"*. Its switch needs the log's, so the Photos row's border rule stays. Route as `captains-log`. The screen calls `open()` after its first frame, when the user comes back from their profile, and whenever row 6 shows and nothing runs (the logs came back, another account, a flag that went). Wardroom widgets.

**The review:** *"Written on 24 Dec 2026, from your logs."* (the IST day of `created_at` by `istDateStr`, tested with an instant whose IST day is another one than its UTC day; today for one that is not stored); WHAT WENT WELL; WHAT TO WATCH; ALSO NOTED; NEXT FOUR WEEKS; the standing line. The server's headline is the first win or watch-out again: drawn large in its section, not twice. The texts are the server's; `progress_review_text.dart` (pure) fills the `{{names}}` with what the log uses: `CaptainsLogCopy.liftSet`, `trainingDays`, the time and the grouped number behind `sleepUsual` and `stepsUsual` (made public without their "About"), a date as `24 Dec 2026`. The weight's rate stands in kg with two decimals in the review; it is turned into the user's unit and shown with one. A sentence with a name nobody can fill is left out and reported.

**The parts:** a name and "ready", or the line the Captain's Log has for that entry while it needs more (`captainsLogTextOf`: *"3 of 6 training days, covering 8 of 21 days."*), so the way there is said once in the app; `OPEN CAPTAIN'S LOG`.

| Row | Text |
|---|---|
| 1 | *"Your logs have not finished loading on this phone. The review opens when they have."* |
| 2, or a part failed | *"Part of your log could not be read."* `TRY AGAIN` |
| 9, 10, not ready | *"A review opens when three of these are ready, or two when one of them is a strong reading in your Captain's Log."* and the parts |
| ready | *"N of 5 parts are ready. What is not ready is left out."*, the parts, `WRITE MY REVIEW` |
| the sheet (free) | *"This is your one free review. N of 5 parts are ready today; what is not ready is left out."* `WRITE IT` / `NOT YET`. N follows the log while it is open, and the yes is to those parts. It closes when the question is none any more: another account, a flag, PRO, too little left; that sends nothing |
| 4, before asking | *"A review can say how your training is going."*, the two parts |
| 3 and 4, always | *"This review does not cover goal, weight or food. It reads only what you log: on a day you log food, log every meal. For questions about your weight or your eating, ask a doctor."* The same words for every reason, so no reason is named; the middle sentence is the way out for somebody who logs two of their meals |
| 3 and 4, and the date of birth, the height or the weight is missing in the stored profile (asked of the profile, not of the flags) | also *"Your date of birth, height or weight is missing in your profile. Add it and ask again."* `EDIT PROFILE` |
| unreachable | *"The review could not be reached just now."* `TRY AGAIN` |
| refused, nothing to say | *"This review cannot be written right now."* |
| update / sign in / paused | *"Update the app to get your review."* / *"Sign in again to get your review."* / *"Reviews are paused for now."* |
| 7 | *"Part of this review was left out, so it was not saved."* `WRITE MY REVIEW` |
| 8 free | *"This was your one free review. It stays here."* No word about PRO: that is AS6e-3's, with its own look at what an app may sell |
| 8 PRO | *"With PRO, the next one can be written from 1 Jan."* (the month after `period`) |

There is no line for a user whom only the server flags: every text that explains it names what to change (AS6d's review 2 took the same one out).
The standing line, always: *"This is no medical advice. If you are pregnant, have a condition or take medicine, ask your doctor before you change how you eat or train."*

**Psychology pass.** One button; the parts filling up (goal gradient); the limit said once, before it is spent, with a way out that blames nobody. The section names are plain on purpose, as the log's are: a health text must read the same to everybody. No exclamation mark, no blame. Dark patterns: none.
**For everybody:** headings as headers, the change to the review announced, no meaning by colour alone, 48 px targets, text at twice the size, a lift's name of 60 characters.

## 6. Switches, registries, limits
1b: `coach-one-rule.md` (the row's text), SoT `server_progress_reviews`, `supabase/functions/CLAUDE.md`, the plan of AS6c (section 3), OI-300. 1c: the flag in `docs/ship_dark_pending_review.yaml`, the event in `telemetry_event_kinds.dart` (`lib/core/services/telemetry/`), `coach-one-rule.md` `fn:progress-review` to `pinned` (the inputs provider calls both), `athlete-state.md` readers, `naming_conventions.md`, `docs/blast_radius.yaml`, `lib/features/profile/CLAUDE.md`, `docs/architecture/ai.md` ("server part only"), the kinds in `request_gate_wiring_test.dart`. 1d: the dev panel row, `functionality-flow.md`, the directory list.
Order of the flip: `enable_captains_log`, `enable_goal_change_stamp`, `enable_proposals` (AS6e-3's free unlock needs it, as the design says), the deploy of `progress-review` with its switch, AS6e-2 and -3, then this one.
**Rules 5 and 19:** the month of a PRO user is no gate of the app: it decides nothing, the server reads the tier from the database at each request (`readProState`) and answers with the period. So there is no `allProFeatures` key and no `gate()`.
**Limits:** no network, no review, also not one that was written before. An account flagged only by what the phone knows of its food (`very_low_intake`) and that logs two of its meals has no review of food until its log changes. A reduced review can say how much somebody usually walks and sleeps (AS6d's decision; on the founder's list with the safety numbers).

**Tests that move, known now:** `streak_decay_restore_settled_marker_writer_to_reader_test.dart` (the moved guard), `signed_out_provider_rebuild_behavioral_test.dart` (`_kTokenWatchSites`), `user_scoped_provider_rebuilds_on_auth_change_test.dart`, `auth_invalidation_contract_test.dart`, `athlete_state_registry_test.dart`, `telemetry_event_kinds_test.dart`, 1c; `captains_log_profile_row_test.dart`, the router's list, 1d. All tests that scan `lib/` run before the push.

## 7. Tests of 1c and 1d (each mutated once)
**1c**
- `progress_review_app_behavioral_test.dart`: from stored rows (four weeks of meals and weigh-ins, eight of training) to the request a loopback server gets through the real `callFunction`; nothing before the restore has settled or with either switch off (no provider built, no request); a gap in the profile; each entry of the log that fails; facts that cannot be read.
- The same file, the notifier: two taps, also of a PRO, one send; the screen closed and opened, one send; the yes of another account or to other parts; `confirm_free` for a PRO that ended and for one the server flagged until then; a flag that appears before the tap (the request says so) and during a request (its answer is not shown); an account switch by a real token change (the provider is not disposed) during `open` and during `ask`: nothing of A is in B's state and B's button works; a lost answer, then `TRY AGAIN` finds the review; one send of a review on 500, 502, 503, 504, two of a question; no server; no session; the words of the telemetry for a flagged and another user are equal.
- `progress_review_answer_test.dart`: the 21 real answers of the fixture, and what is none.
- `progress_review_view_test.dart`: every state the server can have led to (six standings, no problem or one of five, no passing review or one of two, running or not = 216) against waiting, failed, flagged by the phone, flagged by the server and neither; the button and the sheet.
**1d**
- Each row as a widget test, both units, twice the text size, the texts as a golden list; every placeholder of `progress_review_contract.json` filled; the row and the route with both switches in all four positions; one place in `lib/` builds a `FreeReviewYes`, the sheet's button; the frame in which a flag appears; back from the profile; another account under the open sheet; no word about PRO in what a free user reads.

## 8. For the review
Can the one free review be spent or lost without the user knowing? Can goal, weight or food talk reach a flagged user by any path? Is a state missing in section 4? Does the server's new part open anything that was closed?

## Review log
**Round 1** (one seat, v1): `needs-changes`, 0 P0, 4 P1, 7 P2, 7 P3. Taken: all four P1 (a flag before a running request; no button before the server has answered; the request built after the last wait; everything in `state` and the owner compared) and the P2 and P3 on the texts, the timeouts, the sign-in text, the builds that sell nothing, the date of the review. Answered by the new server question instead of on the phone: the kept review of a user only the server flags, the PRO that ended, the ask after a lost answer, the box.
**Round 2** (another seat, v2; it ran its own copy of the server part): `needs-changes`, 0 P0, 2 P1, 10 P2, 9 P3. Both P1 taken: a problem is shown inside the reduced rows, and an empty reduced answer is one (F1); a user the server flagged until now is asked anew before any sheet (F3). P2: the free review is not asked for when nothing would be stored (F2; the plan's words, the code did it already); the exception to rule 1 is said and goes to the founder (F4); the line that told what moves the server's flag is gone (F5); `period`, and the review of that period (F6); a closed list of words without a number (F7); a question is sent again after a gateway error (F8); the order of the checks and the new codes (F9); the reduced lines blame nobody and hold a way out (F10); a skeleton until the server has answered (F11, F12); the real answers as a fixture (F13). P3: the failed part has its rows (F14); when the screen asks, and what the yes is bound to (F15); a new `run` for each sign-in (F7b); the log's own line for each part (F16); costs (F17); the lists (F18); rules 5 and 19, and no word about PRO (F19); week 1, "with PRO", the IST day (F20). Not taken: one guard for the news provider too (F18: it compares something else).
**The code review** (commit b6450401b, two seats, `docs/reviews/b6450401b-review.md`), P2: the facts of the account that was just signed out could be sent with the token of the next one, in the moment before the screen is drawn again; they carry their owner now. The other changes of it are in sections 3 and 4.
