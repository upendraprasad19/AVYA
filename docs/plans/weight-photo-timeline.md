# Weight photo timeline: programme task board

Founder-approved 2026-12-06 (brainstorm in session, list and slicing confirmed: "the list is fine").
This board IS the plan of record. A landing boundary is not a stopping point: after one slice
lands, start the next open slice in the same turn. Stop only at the ask-points listed below.

- Visual copy of this board (kept in step with this file at every status change): see the
  agent memory `project_weight_photo_timeline_2026_12_06.md` for the artifact link.
- Worktree / branch for slice 1: `weight-photo-timeline`.

## How to resume (read this first in a new session)

1. Read this file top to bottom. The first row whose status is not `done` is the next work.
2. Each slice runs the full pipeline in its own plan file `docs/plans/weight-photo-<slice>.md`:
   plan, review 1, review 2 (on the post-review-1 plan), build, gate loop + CI, B-pass at
   `account` or above, merge, device check, worktree retirement.
3. Update the status column here AND republish the artifact whenever a row changes.

## Decisions (founder, 2026-12-06)

| # | Decision |
|---|---|
| D1 | Photos stay in the cloud for everyone (existing `progress-photos` bucket and `progress_photos` table). No phone-only storage. |
| D2 | Limits unchanged: free 1 photo per IST week, PRO unlimited, server-enforced (migration 193). Viewing free. |
| D3 | A device cache of thumbnails makes the graph and viewer fast and usable offline. Cleared on sign-out, refills on sign-in. |
| D4 | Weekly photo check-in lives on the weight sheet. Open from Monday; once used it reads "check-in done" for the rest of the IST week. PRO also gets "Add another photo". Free gets no add option and no paywall push on this sheet. |
| D5 | Any pose. No forced "front". |
| D6 | A photo added from Profile > Photos counts as the same weekly check-in. Deleting this week's photo reopens the slot (existing rule). |
| D7 | Home weight graph density: short ranges show every weigh-in, up to 6 months weekly AVERAGE points, around 1 year monthly AVERAGE points. |
| D8 | Points with a photo get a gold marker. Tap on the Home graph opens the viewer on that point. No finger-slide on the Home graph. |
| D9 | Viewer: photo on top with its own date and the weight logged that day; below it the stats ("3.2 of 8 kg done") and the TREND-based prediction (the Journey card / Weekly Report rule, reused, never a second copy); at the bottom the weight graph. Tap a point or slide a finger along the graph: stats update at every point, the photo changes when the finger crosses a photo point. |
| D10 | A weekly or monthly point with several photos opens the latest of that period, shows "1 of N", and steps through the rest week by week. Next / back / close. |
| D11 | Users with no loss or gain goal see the change since their start instead of "X of Y kg done". |
| D12 | A photo on a day with no weigh-in sits on the line at that date, using the weight saved with the photo. |
| D13 | Then vs now: drag slider between two photos with the weight difference. Starts with first and latest; the user can pick any two. |
| D14 | Goal milestone: ONE celebration card (first + latest photo) when the user reaches the target weight. No per-kg milestones. |
| D15 | Monday reminder: one push every Monday morning for weigh-in plus photo, off switch in settings. Folded into any other morning push that day. |
| D16 | Reports: photo markers wherever a report shows the weight graph. Photos OFF by default in exported or shared files. |
| D17 | Not wanted: ghost overlay in the camera, per-kg milestone cards. |
| D18 | Later, not in this programme: timelapse (in-app playback + shareable image card + manual face crop; no AI cost, runs on the phone). |

**Changed 2026-12-07 (founder, web observations, `docs/plans/web-observations-2026-12-07.md`
decisions W1 to W3):** D7 is REVERSED: every range draws every real weigh-in, no weekly or
monthly average. D8 and D16 change: a weigh-in with a photo is a GREEN dot (`AppColors.ok`), a
plain weigh-in a gold dot, no ring; the Home tap on a green dot still opens the viewer. Home and
the photo viewer draw one shared graph since OI-645 PR A1; Reports since PR A2 (slice 3c's rings
and caption on the Reports chart are replaced by the same green dots, which open the photo there
too).

## Slices

Status values: `open`, `planning`, `in review`, `building`, `in CI`, `merged`, `done` (merged and
device-checked), `blocked on founder`.

### Slice 1: weekly photo check-in on the weight sheet

| # | Item | Status |
|---|---|---|
| 1.1 | Plan file (`docs/plans/weight-photo-checkin.md`) + reviews | done (3 rounds: not converged, not converged + split, converged; record `docs/plan-reviews/weight-photo-timeline.md`) |
| 1.2 | Weight sheet: check-in row (open / done states), any pose | done (merged in PR 446) |
| 1.3 | Free path uses the existing weekly slot check; PRO gets "Add another photo"; no paywall or PRO wording on the sheet | done (merged in PR 446) |
| 1.4 | Local index of the user's photo rows; Profile > Photos and the sheet share one check-in state (D6) | done (merged in PR 446) |
| 1.5 | Tests, registry docs, CI green, B-pass, merge | done: PR 446 merged 2026-12-06 (`3f3cace6f`); B-pass `docs/reviews/d10e36af7-review.md` accepted |
| 1.6 | Device check (founder) | open |

### Slice 1b: device photo store (D3), planned with slice 2

Split out of slice 1 on 2026-12-06 (root CLAUDE.md 4.12.1: two review rounds in a row found new
material defects in the cache design). Inputs from those rounds, to be answered in its plan:
`flutter_cache_manager`'s `emptyCache()` leaves the files on disk (delete the directory, or own
the file store); the Photos gallery cannot open offline today (row read + signed URLs first), so
the offline read path is designed with the slice 2 viewer; thumbnails or full-size; clearing on
every release path (`releaseDeviceSessionIdentity`), never serving another account; the default
image cache (avatars, coach images) is not cleared at sign-out today.

| # | Item | Status |
|---|---|---|
| 1b.1 | Plan + review 1 + review 2 | the full plan (`docs/plans/weight-photo-device-store.md`) failed two rounds and was SPLIT: **PR 1, the wipe** (`docs/plans/weight-photo-device-wipe.md`, both rounds converged) and **PR 2, the cache** (`docs/plans/weight-photo-device-cache.md`: round 1 not converged with 3 P1, round 2 converged) |
| 1b.2 | On-device photo store: fast, usable offline in the viewer, files really removed on sign-out and account delete | PR 1 done (PR 453, merge `035bc75d2`): files are removed for everyone but the user whose auth session is live. PR 2 done (PR 454, merge `cf69430f8`): a photo opened in the viewer is cached on the phone and opens again with no network; a deleted photo's copy is removed |
| 1b.3 | Tests, CI green, merge | done: PR 453 (B-pass accepted, 3 P3 closed) and PR 454 (B-pass accepted, 5 P3: 3 fixed, 2 accepted; review `docs/reviews/f9a9881c0-review.md`) |
| 1b.4 | Device check (founder) | open |

### Slice 2a: weekly and monthly average points on the Home graph (D7)

Split out of slice 2 on 2026-12-06: it needs neither photos nor the on-device store, so it ships
alone. Plan `docs/plans/weight-graph-density.md`.

| # | Item | Status |
|---|---|---|
| 2a.1 | Plan + review 1 + review 2 | done (both rounds converged, no P0 / P1; `docs/plans/weight-graph-density.md`) |
| 2a.2 | Pure bucket rule + the chart draws it (caption, tooltip, sparse fallback) | done (35 tests, 18 mutations each caught) |
| 2a.3 | Tests, CI green, merge | done (PR 447, merge `c19e82537`) |
| 2a.4 | Device check (founder) | open |

### Slice 2b: photo markers and the photo viewer (with slice 1b)

| # | Item | Status |
|---|---|---|
| 2b.1 | Plan + reviews | SPLIT after two rounds not converged (4 P1, then 2 P1) on `docs/plans/weight-photo-viewer.md`. **2b-i** = rings on Home + a viewer with photo, date, weight, counter, next / back / close (`docs/plans/weight-photo-markers.md`, both rounds converged; PR a rings in build, PR b viewer next). **2b-ii** = the viewer's graph with tap and slide, stats line, prediction (planned after 2b-i lands) |
| 2b.2 | Gold photo markers; tap opens the viewer (D8, D12) | done: rings PR 448 (`04d94340b`), tap + viewer PR 449 (`588579ac6`, B-pass accepted) |
| 2b.3 | Viewer: photo, date, weight, stats line, trend prediction reused (D9, D11) | photo, date, weight, counter, next / back / close done (PR 449); stats line, cursor read-out and prediction built (2b-ii PR C, in CI and code review); the prediction rule is one shared function (PR 451 merged) |
| 2b.4 | Viewer bottom graph: tap and finger-slide, "1 of N", next / back / close (D9, D10) | "1 of N", next / back / close done (PR 449); the graph with tap and slide done (2b-ii PR A, PR 450 merged) |
| 2b.5 | Tests, CI green, merge | done: PRs 448, 449 (2b-i), 450, 451, 452 (2b-ii, merge `2bba0ee89`, B-pass accepted) |
| 2b.6 | Device check (founder) | open |

### Slice 3: then vs now, goal milestone, reports

| # | Item | Status |
|---|---|---|
| 3.1 | Plan file + review 1 + review 2 | slice 3 is cut into three PRs: **3a then vs now** (`docs/plans/weight-photo-then-vs-now.md`: round 1 not converged with 2 P1, round 2 converged; both rounds' changes are binding sections 8 and 9), **3b the goal-reached card**, **3c report rings and the export rule** (3b and 3c: own plans, two rounds each) |
| 3.2 | Then vs now slider, pick any two photos (D13) | built (3a): a THEN VS NOW button in the photo viewer opens two photos in one frame with a gold divider the finger moves, each photo's date and weight, the difference line; either label lists the photos to pick another. done: PR 456 merged (`0ee7ef5d2`). Readings for the founder: the button lives in the photo viewer; the pick list shows dates and weights, not thumbnails; no pinch-zoom on this screen; with exactly two photos there is nothing to pick; a photo chosen for THEN that is newer than NOW swaps the sides (always older on the left). B-pass accepted (`docs/reviews/b5ada1564-review.md`: 1 P2 + 2 P3 fixed) |
| 3.3 | Goal-reached celebration card (D14) | built (3b, plan `docs/plans/weight-photo-goal-reached.md`, four review rounds, the last converged): a Home card `Target reached` / `86.4 kg → 78.0 kg` / the change since the start, with the first and the latest photo when there are two or more (a tap opens then vs now), dismissed with an X. In CI, then B-pass (account tier). Readings for the founder: "reached" = the app's one rule since OI-638 (founder 2026-12-07, `targetReached`: within 0.5 kg short of the target or anywhere past it in the goal's direction; the chart, the Weekly Report callout and the date gate ask the same rule; Maintain has no card); the card can appear for 7 days from the day the target was first reached, once for the last dismissed goal and target on the signed-in phone (signing in again inside those days can show it again); it is a Home card, not a full-screen celebration; one wrong scale reading past the target shows it, and a weigh-in back over the target hides it; since OI-638 unit 1 (2026-12-07) the app's other "reached" lines ask the same rule |
| 3.4 | Photo markers in reports; photos off by default in exports (D16) | built (3c, plan `docs/plans/weight-photo-report-rings.md`, four review rounds, the last converged): the Reports weight chart draws the Home graph's gold ring on every weigh-in whose day has a photo, in every range, with a caption. No file the app exports or shares contains a photo or a weight graph; a test now pins that (`progress_photos_not_exported_test.dart`). Done: PR 458 merged (`282a11fba`, feature tier). Readings for the founder: a photo on a day with no weigh-in has no point on this chart (Home shows it); the rings are not tappable in Reports; "off by default" becomes a switch when a shareable card or report file exists (D18); the Profile tab's 7-point sparkline gets no rings; this chart can show two points for one day where Home shows one (as before) |
| 3.5 | Tests, CI green, merge | done: 3a PR 456 (`0ee7ef5d2`), 3c PR 458 (`282a11fba`), 3b PR 459 (`d2f7690ea`, B-pass accepted: no P0 / P1, two P3 fixed). Slice 3 complete. |
| 3.6 | Device check (founder) | open |

### Slice 4: Monday reminder

| # | Item | Status |
|---|---|---|
| 4.1 | Plan file + review 1 + review 2 (server push: L tier) | done: `docs/plans/weight-photo-monday-reminder.md`; round 1 not converged (2 P1), round 2 converged (sections 8 and 9 binding). Record `docs/plan-reviews/weight-photo-monday-reminder.md`. |
| 4.2 | Monday morning push, folded into the existing morning push (D15) | built: on an IST Monday `morning-alert` adds `New week: log your weight and add this week's photo.` to the morning push, or sends that sentence alone to a user whose morning check-in is off; never two pushes. No Telegram code (founder 2026-12-06: there is no Telegram). Server kill switch `DISABLE_WEEKLY_CHECKIN_REMINDER`. NOT live until 4.5. |
| 4.3 | Off switch in settings | built: Settings > Notifications > `Monday Weigh-in & Photo`, directly under Morning Check-in, free and PRO, on until turned off. Reaches users with the next APK build. |
| 4.4 | Tests, CI green, merge | done: PR 460 merged (`0cfbe6ef9`), `main` CI green; B-pass accepted (no P0 / P1; one P2 test gap and one P3 fixed, both mutated red), 25 mutations in all. Merged, NOT live (row 4.5). |
| 4.5 | Edge Function deploy / cron change (founder go) | done: the founder gave the go on 2026-12-07 ("go for the morning alert is approved") and `morning-alert` v49 was deployed from `main` (`94957f206`) at 06:38 IST that day, a Monday, before the APK that carries the switch (the founder's call; every account is a testing account). Proof: the 21 live files equal `main` file for file; the unauthenticated smoke answered the function's own 401; one `{"mode": "deliver", "dry_run": true}` answered 200 with `would_send` 0, `would_send_folded` 0, `would_send_reminder_only` 0 (no user in that quarter) and sent nothing. No cron change. Rollback: the secret `DISABLE_WEEKLY_CHECKIN_REMINDER=true`, or a redeploy of the previous live build (v48 equals `d2f7690ea` in all 20 files; its payload is rebuilt with `--rollback morning-alert d2f7690ea --dry-run` and deployed with `verify_jwt` false). Owed: a read of the first real Monday sends. |
| 4.6 | Device check (founder) | open. Readings for the founder (none blocking): the sentence goes to every user the morning job reaches (active in the last 7 days), at their wake-up quarter, also when they already weighed in that morning; a user with the morning check-in off gets it alone on Mondays unless the new switch is off; a build without the switch cannot turn it off, and the server is live before that build (row 4.5), so until the next APK the kill switch is the only off; a re-run of the same quarter after a preference flip could send a second push (the morning push has the same exposure today). |

### Later (not scheduled)

| # | Item | Status |
|---|---|---|
| L1 | Timelapse: in-app playback, shareable image card, manual face crop (D18) | not scheduled |

## Ask-points (the only places to stop for the founder)

- Any live prod apply: a migration or an Edge Function deploy (each needs its own go).
- An APK build (the founder starts it).
- Device checks.
- A new product decision that no row in "Decisions" settles (ask once, keep working on the rest).

## Log

- 2026-12-06 12:11 IST: board created, worktree `weight-photo-timeline` made. Slice 1 planning starts.
- 2026-12-06: plan review rounds 1 and 2 not converged. Device cache split into slice 1b (planned with slice 2). Slice 1 is the check-in alone; round 3 dispatched.
- 2026-12-06: round 3 converged. Slice 1 built inline; first commit on the branch, PR opened for CI.
- 2026-12-06: slice 1 merged (PR 446, B-pass accepted, 5 review fixes). Slice 2 split into 2a (graph density, planned now) and 2b (markers + viewer, planned with 1b). New worktree `weight-photo-viewer`.
- 2026-12-06: `main` CI green on the slice 1 merge; worktree `weight-photo-timeline` retired. Slice 2a built: averaged modes need at least 4 points (else every weigh-in), mean over days, caption line reserved.
- 2026-12-06: slice 2a merged (PR 447). One plan for 2b + 1b written, built as two PRs: markers + viewer first (photos from the network, held in memory), then the on-device store behind the same seam. Worktree `weight-photo-markers`.
- 2026-12-06: the 2b + 1b plan failed two review rounds; split into 2b-i (rings + simple viewer), 2b-ii (viewer graph, stats, prediction) and 1b (device store). 2b-i plan sent to review.
- 2026-12-06: 2b-i plan round 1 converged. Built as two PRs in one APK cycle: rings first, then the viewer. Readings to confirm with the founder (not blocking): D12 ring AT the saved weight (can sit slightly off an averaged line); D10 next / back walk all photos, the counter shows inside the tapped ring's photos only; a photo older than the first drawn point has no ring.
- 2026-12-06: 2b-i plan round 2 converged. Building PR a (rings).
- 2026-12-06: 2b-i PR a (rings) merged as PR 448. PR b (viewer + photo bytes source + the Home tap) built: 31 mutations caught. Next after it lands: plan 2b-ii (viewer graph, stats, prediction), then 1b.
- 2026-12-06: 2b-i complete: viewer PR 449 merged after a B-pass (1 P2 + 3 P3 fixed). Slice 2b-ii plan written (`docs/plans/weight-photo-viewer-graph.md`: PR 1 the Journey rule as one function, PR 2 the viewer graph, stats and prediction), round 1 dispatched. Reading to confirm with the founder (not blocking): "X of Y kg done" counts from the first GRAPH point.
- 2026-12-06: `main` CI green for `588579ac6` (one APK build job re-run after a Maven 429); worktree `weight-photo-viewer-b` retired. 2b-ii round 1: not converged (2 P1: stats from averaged points, a stored cursor index). Plan v2: three PRs (A graph + cursor, B Journey function at account tier, C stats + read-out + prediction); stats from real weigh-ins through `weightChangeOver`, counted from the FIRST REAL weigh-in; round 2 dispatched.
- 2026-12-06: 2b-ii round 2 converged (7 P2 folded as binding amendments, plan section 10). PR A built (graph + cursor in the viewer): 23 new tests, 25 mutations (23 red, 2 backed by a third guard). Readings to confirm with the founder (not blocking): the photo changes when the finger RESTS on (120 ms) or lifts from a photo point, not on every point crossed; a lose / gain user with zero or wrong-way progress sees the change line; "X of Y" counts from the first real weigh-in.
- 2026-12-06: 2b-ii PR A merged (PR 450, `111907519`), PR B merged (PR 451, `801ee2cb9`, B-pass accepted: 2 P3). PR C built: stats line from real weigh-ins through `weightChangeOver`, cursor read-out, the Journey prediction line; 20 new tests, 21 mutations (20 red, 1 equivalent). Known and accepted (for the founder, not blocking): a photo on a day with no weigh-in shows the weight saved with it in the header while its stats use the last weigh-in on or before that day.
- 2026-12-06: 2b-ii PR C merged (PR 452, `2bba0ee89`, `main` CI green, worktree `weight-photo-viewer-stats` retired): slice 2b-ii complete. Slice 1b: the full device-store plan failed two rounds and was split; PR 1 (the wipe) converged in its own two rounds and is built in worktree `weight-photo-device-wipe`. For the founder (not blocking): D3 is read as full photos, cached as they are opened (no refill on sign-in), in the cache directory (the OS may clear it; never in a backup).
- 2026-12-06: 1b PR 1 (the wipe) merged as PR 453 (`035bc75d2`, `main` CI green, worktree retired). 1b PR 2 (the cache) planned in two rounds (not converged, then converged) and built in worktree `weight-photo-device-cache`. No kill switch: a compile-time constant is the one-line revert (accepted because the app is in no store).
- 2026-12-06: 1b PR 2 (the cache) merged as PR 454 (`cf69430f8`) after its B-pass: slice 1b complete, `main` CI green, worktree `weight-photo-device-cache` retired. Slice 3 cut into 3a / 3b / 3c. 3a (then vs now) planned in two rounds and built in worktree `weight-photo-then-vs-now`: pure rules `photo_then_vs_now.dart`, screen `photo_then_vs_now_screen.dart`, the viewer's door, the viewer test's helpers moved to `test/helpers/photo_timeline_harness.dart`.
- 2026-12-06: 3a merged (PR 456, `0ee7ef5d2`, B-pass accepted: 1 P2 + 2 P3 fixed). 3b (goal-reached card) planned in four rounds (3 P1, 2 P1, 1 P1, converged): the anchor is derived from the weigh-ins, the 7-day window is on the crossing day, the seen mark lives only in the user box. 3c (Reports rings + the export rule) planned in four rounds (1 P1, 2 P1, 1 P1, converged) and built in worktree `weight-photo-report-rings`.
- 2026-12-06: `main` CI green for PR 456, worktree `weight-photo-then-vs-now` retired. 3c pushed as PR 458 (feature tier). 3b built in worktree `weight-photo-goal-reached`: 56 new tests, 28 mutations (27 red, 1 explained); OI-638 filed for the app's four differing "target reached" windows.
- 2026-12-07: 3b merged (PR 459, `d2f7690ea`) after its B-pass (no P0 / P1; eleven registry line cites recomputed, one test added for the reviewer's surviving mutation). The first landing run waited an hour with no CI: PR 457 had merged to `main` meanwhile and the PR was conflicted (open-issues board); synced and landed. Slice 3 complete. Slice 4 (Monday reminder): plan round 1 not converged (2 P1), round 2 converged; founder: no Telegram, so the planned Telegram copy was withdrawn and the dormant block only fenced off. Built in worktree `weight-photo-monday-reminder` (PR 460): the pure rule `morningPushFor`, the settings switch, 23 mutations all red; CI green with the sweeps; B-pass accepted (one P2 test gap, one P3, both fixed and mutated red). The `morning-alert` deploy is an ask-point (row 4.5).
- 2026-12-07: slice 4 merged (PR 460, `0cfbe6ef9`), `main` CI green for it and for PR 459 (`d2f7690ea`); worktrees `weight-photo-goal-reached` and `weight-photo-monday-reminder` retired. Every planned slice is merged. Open: the `morning-alert` deploy (founder's go, after the APK that carries the switch, row 4.5), the device checks of every slice, OI-638, and the timelapse (D18, not scheduled).
- 2026-12-07: founder's go for the deploy; `morning-alert` v49 live at 06:38 IST from `94957f206`, files equal `main`, one dry run sent nothing (row 4.5). The Monday reminder is live. Open: the APK build with the switch and the device checks (founder), the first read of real Monday sends, OI-638, the timelapse (D18, not scheduled).
- 2026-12-07: founder decision on OI-638 ("one rule: within 0.5 kg"). Unit 1 (app): `targetReached` is the one rule for the Home chart, the Weekly Report callout, the Home card and the date lines (PR 464, plan `docs/plans/oi638-target-reached-one-rule.md`, three plan rounds, B-pass accepted). Unit 2 (the two server push lines, two deploys on the founder's go) follows.
- 2026-12-07: OI-638 unit 1 merged (PR 464, `4c1e87b92`). Unit 2 built (plan `docs/plans/oi638-server-lines.md`, diagnose `a91d4f`): a server port of the rule, pinned to the app by one shared fixture, stops the morning alert and the streak reminder from sending "within 2kg of your goal weight" to a user who has reached the target. OI-638 closed. ASK-POINT: the `morning-alert` and `streak-guardian` deploys, each on the founder's go.
- 2026-12-07: OI-638 unit 2 merged (PR 466, `1f1392649`; B-pass accepted) and, on the founder's go ("deploy morning alert and streak guardian"), both functions deployed from `main` at 11:22 IST: `morning-alert` v50 and `streak-guardian` v41, `verify_jwt` false, live files equal `main` file for file (22 and 20). Proof: `morning-alert` `{"mode":"generate","dry_run":true}` answered 200, 4 users, 4 texts built, 0 errors, nothing written; `streak-guardian` `{"dry_run":true}` answered 200 with no eligible user that minute (boot proven, the message path not exercised live). Rollback sources: v49 equals `94957f206`, v40 equals `7e83db39f`. First reading of the Monday reminder (row 4.5): 19 real deliver runs since the 06:38 deploy, all `success`; 2 users were sent the morning push at 07:00 IST (type `morning_brief`, the form that carries the Monday sentence). Open: the APK build with the switch and the device checks (founder); the timelapse (D18, not scheduled).
