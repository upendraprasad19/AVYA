# AS6e-3b: Home says once that a Progress Review can be written

Programme: Captain's Log (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, §5 AS6e). Follows AS6e-3a (`docs/plans/athlete-state-as6e3-review-opens.md`, section 4, whose two reviews read a first version of this part). OI-300. Status: v2, after its review (section 6). Tier account. Dark behind `enable_progress_review`, one review at build time (CLAUDE.md §4.12.4); the flip takes the full two. App only: no server change, no migration, no push. Execution: inline, the worktree of the screen, the same pull request.

**One sentence.** When the user's logs are enough for a review and the server says that one can be written, Home says so once, for up to three days.

## 1. Why
Without it a user finds the review only by opening Profile and scrolling to REPORTS. A free user has one for life; for somebody who logs everything it is ready in week 3, which is when they decide whether the app is worth paying for. What each user sees:

| User | Home |
|---|---|
| new, free, logs everything | in week 3, once: a review can be written. Day 1 to 14: nothing (the log's own card introduces the log on day 1) |
| free, only trains | about week 6, once |
| free, the review is written | never again, also not on a new phone: the server is asked first |
| PRO | once in each month in which one can be written |
| flagged for safety, by the phone or the server | nothing. The row under Profile stays; a review without goal, weight and food is there for whoever looks, and nobody whose weight worries us is called to it |

## 2. Facts (branch as6e1-review-app; the copy of 3a)
- F1 `reviewViewOf` says when the button is there: no part of the log failed, and `reviewReady(material, reduced:)`.
- F2 `ProgressReviewRepository.send(reviewRequest(ReviewAsk.status, owner, const [], const []))` never throws, spends nothing, and answers `ReviewStanding(period, done, review)` or `reduced`, or why not.
- F3 `CaptainsLogNewsNotifier` and `CaptainsLogNewsSlot` (AS2c) are the pattern: Home is always alive, so a look reads its facts once and watches nothing; the triggers are Home's first frame, a resume and the restore tick; one guard for the account.
- F4 `progressReviewInputsProvider` is `autoDispose` and answers `ReviewInputsWaiting` until the user's own logs are back.
- F5 Only `userBox` read directly has no fallback to the box all accounts share (`captains_log_announced.dart`).

## 3. What is built
**D1. The record** `userBox['progress_review_news']`, one map `{for, on}`: `for` = the period as the server named it (`free_lifetime`, `pro_YYYY-MM`), `on` = the IST day it was told, or `read`. Local, never pushed, gone with the box. A shape nobody can read: no notice, and nothing is written. `services/review_news.dart`, pure but for its one reader and one writer.
**D2. When a look is needed:** `reviewNewsCovers(record, pro, today)`: a record for the free period covers a user the phone holds for free, one for `pro_YYYY-MM` a PRO user in that month. Covered: no look. The phone's tier can be behind the server's for a moment after the start; then a look is made too many, and D3 keeps the old record because the server names the same period.
**D3. A look** (`ProgressReviewNewsNotifier.check`), at most one per run of the app and IST day:
1. The guard of F3 (token, owner, restore settled), the switch, not looked today, a record that can be read. Covered by a record that is over or `read`: nothing to look at.
2. The facts, read once. Still waiting for the user's logs: no look was made, the next trigger tries again. From here on it counts as today's look, whatever comes, also when the facts could not be read (they are reported where they are read, once and not at every trigger); the mark is set before anything is awaited, so ten resumes are one request.
3. A flag of the phone, facts of another account, or no review could be asked for (`reviewCanBeAsked`, D5): no notice, also when one stands since yesterday. The record stays: when the reason goes, so does the silence.
4. Covered by a record: the notice stands, nobody is asked. Else nothing stands until the server has answered (also not a record of another period), and it is asked (F2), by the repository and not by the screen's notifier, so nothing of a look is left on the screen.
5. After the answer the guard again, and that it is still the same account. Only a `ReviewStanding` that is not reduced writes: `done` as `read`, and `read` too when the user opened the review or put a notice away while the server was asked; else today (the day of the answer); when the stored record already names this period, that record says whether the notice stands. Its review goes to `freeReviewOnProvider.learn` (3a), so a new phone knows the 14 days from here too.
Anything else (no network, paused, refused, reduced): no record; tomorrow, or in the next run, again. Whatever breaks is reported as `progress_review_news` and Home goes on.
**D4. The notice** `ProgressReviewNewsSlot` on Home, mounted only with the switch on, between the goal's card and the log's: title `PROGRESS REVIEW`, line *"Your logs are enough for a review. Open it to see what is ready."*, the same for free and PRO. It stands while `on` is today or one of the two days before (`reviewNewsShows`); a day after today is over. A tap opens `/profile/progress-review`, the X puts it away; both mark it `read`, and so does opening that screen in any other way (`markRead()`, behind the same guard). It says nothing about what is in the review, no number, no word about a tier.
**D5. One rule for the button:** `reviewCanBeAsked(ReviewInputsRead read, {required bool reduced})` in `progress_review_view.dart`, used by `reviewViewOf` and by the look.
**D6. One box for both notices:** `HomeNoticeCard({keyPrefix, title, line, onOpen, onDismiss})` out of `captains_log_news_slot.dart`; the log's keys stay what they are.
Both notices can stand at once: they say different things and each ends by itself.

## 4. Limits, said and kept
A user who opened the review's screen before it was ready is told when it is. Somebody who saw the button and left without a review can be told once. After a sign-out the record is gone, so a notice can come once more. Two phones each tell once. A wrong clock set forward holds the notice back until the clock is right again. A user only the server flags, or one without a network, costs one request per start of the app and day. On the second and third day the phone judges again, the server does not: a review written on another phone, or a flag only the server sees, leaves the notice standing, and a tap shows the review or what is left of it. PRO bought, ended and bought again within a month is told twice. A Home that stays in front over midnight without a trigger shows the notice until the next one, as the log's card does.

## 5. Tests and documents
New: `test/profile/review_news_test.dart` (D1, D2, the three days, every odd shape); `test/contracts/progress_review_news_behavioral_test.dart` on real Hive with a given server: told once; three days; put away; opened; done on another phone; opened while the server is asked; a flag or thin logs on the second day; PRO in the next month, PRO bought, PRO ended, the phone's tier behind the server's; not ready, a part that failed, the logs not back, a flag of the phone: nothing asked; reduced, paused, unreachable: asked once a day and nothing written; ten resumes are one request; another account, a sign-out and the same user again while the answer is on its way; the switch off: nothing read, nothing sent; the first free review's day is learned; the card, its two taps, and its place on Home.
Changed: `captains_log_news_slot_test.dart` (the same card, unchanged keys; the order of Home's notices), `progress_review_view_test.dart`, `progress_review_screen_test.dart` (the screen marks it read), `signed_out_provider_rebuild_behavioral_test.dart`.
Documents: `functionality-flow.md` (PROF-28, HOME), `lib/features/home/CLAUDE.md`, `lib/features/profile/CLAUDE.md`, `naming_conventions.md`, the SoT concept `progress_review_news`, `docs/blast_radius.yaml`, `ship_dark_pending_review.yaml`.

## 6. Review log
**Round 1 (v1 and the draft, one seat): needs-changes, 0 P0, 0 P1, 4 P2, 6 P3.** Taken: the review opened while the server is asked (P2: D3.5); the second and third day judged again (P2: D3.3, D3.4); the pinned list of token readers (P2); facts that cannot be read count as the day's look, or each trigger would report them again (P2: D3.2); one catch with one report; the two triggers, the same user again and `reviewCanBeAsked` each with a test; one dismiss label; "a request a day" said right. The second read of the record after the answer is gone instead of tested: nothing but this notifier writes it. **Not taken:** a record for each tier, so that PRO bought twice in a month is told once (two periods kept for a case that costs one notice: section 4); a scan that only Home mounts the slot (a second mount would show the same notice twice at most); one guard shared with the log's notifier (each asks its own switch and its own fields).
