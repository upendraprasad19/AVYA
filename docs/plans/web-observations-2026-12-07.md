# Web observations of 2026-12-07: task board

The founder tested the web app (app.icanbefitter.com) on 2026-12-07 and reported ten
observations. All were gathered first, then investigated (code read by two context-blind
readers), then proposed; the founder approved four units in chat the same day. This board is
the plan of record. A landing boundary is not a stopping point: after one unit lands, the next
open unit starts in the same turn. Stop only at the ask-points at the bottom.

Execution mode (root CLAUDE.md 4.12.7), decided at the start: **inline**, one worktree and one
pull request per unit, reviewers as context-blind subagents.

## Observations

| # | What the founder saw | Cause (code read) | Unit |
|---|---|---|---|
| 1 | Right after web login Home showed REST DAY / "WK 1 PHASE 5"; the Workout tab showed "generating"; then Home corrected itself | The next phase is already built at login (`ensureProPhaseAfterRestore`, `lib/shared/services/pro_phase_advance.dart`, called from `day_rollover_service.dart`). Home's `_buildTodayRow` (`lib/features/home/screens/home_screen.dart`) shows a card only when `schedule == null && isPhaseExpired()`; while the build is running and the new plan window is written before the day rows, a null today falls through to REST. Home never reads the in-flight signal. The live path was NOT confirmed from telemetry (no `pro_phase_ensure` rows found for that morning): unit D's plan must trace the write order first | D |
| 2 | No AVYA icon in the browser tab | `web/favicon.png` and `web/icons/*` are the Flutter scaffold defaults | C |
| 3 | Home weight chart: left labels overlap (81 / 80, 70 / 68) | The chart library prints a label at the axis minimum and maximum on top of the step labels; Reports filters them, Home and the photo viewer never did | A |
| 4 | Reports "Workout Frequency: This Week 1" on a Monday morning | `getWeeklyWorkoutCounts` (`lib/features/train/repositories/workout_repository.dart`) buckets by rolling 7-day windows and counts rows; the rest of the app uses IST Monday to Sunday weeks | B |
| 5 | The Home and the Reports weight graphs look different | Two separate charts: Home is date-proportional with averaged points, Reports draws every stored row at equal spacing with "3/5" date labels | A |
| 6 | Home tooltip read "avg 78.0 kg Aug 2026" | Decision D7 of the weight photo timeline (weekly and monthly AVERAGE points on longer ranges) | A |
| 7 | Reports: a big circle under the finger; rings not tappable | The library's default touched-point indicator; rings on Reports were display-only by design | A |
| 8 | Both axes should be clearer | Small 8 px date labels, no axis lines, library-chosen weight steps | A |
| 9 | Home, Reports and the photo viewer graph should look and behave the same | Three chart builds (`weight_trend_chart.dart`, `reports_screen.dart` `_buildLineChart`, `photo_timeline_graph_view.dart`) | A |
| 10 | No rings | Founder: a GREEN dot for a weigh-in with a photo, a GOLD dot for a normal one | A |
| 11 | (Seen after units A1 and A2.) The green photo dot does not look like something to tap, and between dense weigh-ins it is overshadowed by the gold dots next to it | The photo day is a dot of the same size as a weigh-in dot, in green (decisions W1, W3); nothing marks it as a button | the photo lane (OI-648, closed): the founder chose a row of camera chips above the plot from four mock-ups; plan `docs/plans/weight-photo-lane.md`, landing 1 |

The founder also checked the "target reached" rule (OI-638) on the web: fine.

## Decisions (founder, 2026-12-07, in chat)

| # | Decision |
|---|---|
| W1 | Green dot = a weigh-in with a photo, gold dot = a normal weigh-in, on ALL three graphs. On Home a tap on a green dot still opens the photo; on Reports the dots are display-only. |
| W2 | Every range shows every real weigh-in. No weekly or monthly averages, on all three graphs. This REVERSES decision D7 of `docs/plans/weight-photo-timeline.md`, and changes D8 (gold ring becomes a green dot) and D16 (rings in Reports become green dots). |
| W3 | The photo dot's green is the app's existing success green (`AppColors.ok`). No new colour. |
| W4 | Workout Frequency = true IST Monday to Sunday weeks, counting DAYS trained, not rows. |
| W5 | Favicon and web app icons from `assets/avya_icon.png`. |
| W6 | Home gets a "preparing your next phase" state. |
| W7 | A photo on a day with no weigh-in shows as a green dot on Reports too, and a tap on a green dot opens the photo there as on Home. This replaces the "display-only" half of W1. (Founder, 2026-12-07, question Q1 of unit A's plan.) |
| W8 | Reports' range chips and its projection sentence count back from the latest weigh-in, like Home, not from today. (Founder, 2026-12-07, question Q2.) |
| W9 | The projection sentence uses only the weigh-ins inside the chosen range, never the older weigh-in the graph joins in; fewer than two weigh-in days in the range: no sentence. (Founder, 2026-12-07.) |
| L1 | Photo days are marked by a PHOTO LANE: camera chips in a row above the plot, each over its day, with a faint line down to the weigh-in; on all three graphs. Green stays photo, gold stays weigh-in. (Founder, 2026-12-07 evening, from the mock-up of four options.) |
| L2 | Chips that would overlap merge into one chip with a count, on the later day; a tap opens the latest photo. |
| L3 | The legend entry reads `PHOTO · TAP TO VIEW`. |
| L4 | Home and Reports graph heights are fine and stay; the lane adds its own 26 px row for a user with a photo. |
| L5 | Photo screen: half and half; the whole photo stays visible (no crop, no blur at its sides); a tap on the photo shows it full screen. (OI-659) |
| L6 | Photo screen graph: the goal with the kg to go, and the start with the progress filled in; no trend line, no per-kilo marks. (OI-659) |

Not decided, with the working answer: Home does NOT start the phase build itself (the build
already starts at login; my recommendation, the founder did not object).

Owed to the founder from the same chat: whether a user can log two workouts on one day. To be
verified in unit B (the `wlog_` key) and written in its diagnose doc.

## Units

Status values: `open`, `planning`, `in review`, `building`, `in CI`, `merged`, `done` (merged and
checked by the founder), `blocked on founder`.

| Unit | What | Open issue | Plan file | Status |
|---|---|---|---|---|
| C | AVYA favicon and web app icons (observation 2) | OI-643 (closed) | none (files only) | merged with this board: the favicon (32 px), the two icons and the two maskable icons (artwork at 80% on `#02070F`) are made from `assets/avya_icon.png`; test `test/contracts/web_icons_are_avya_test.dart`. Reaches users with the next web deploy |
| B | Workout Frequency: IST Monday to Sunday weeks, days trained (observation 4) | OI-644 (closed) | `docs/plans/web-obs-workout-frequency-weeks.md` | in CI: built (`d8b2f57be`, diagnose `8b6b26`); two plan rounds converged; 10 test cases, 6 mutants red. "This Week" is 0 on Monday until the first workout; the bars are calendar weeks; the two oldest read "2w ago" and "3w ago". The founder's question: one workout log per IST day by key, so days and workouts are the same number |
| A | One shared weight graph: green and gold dots, every real weigh-in, clear axes (observations 3, 5 to 10) | OI-645 | `docs/plans/web-obs-shared-weight-graph.md` | PR A1 MERGED 2026-12-07 (PR 472: Home + photo viewer on the shared `WeightTrendGraph`); PR A2 MERGED 2026-12-07 (PR 475, merge `7623c417d`, plan `docs/plans/web-obs-reports-weight-graph.md`, two review rounds, code review accepted): Reports mounts Home's own weight card, the projection sentence is its footer (W7, W8, W9); OI-645 closed; A1 and A2 share one APK cycle |
| D | Home "preparing your next phase" state (observation 1) | OI-646 | `docs/plans/web-obs-home-preparing-phase.md` | DONE 2026-12-07 (PR 473; plan v4, four review rounds, code review accepted); OI-646 closed; what it leaves open is OI-647 |

Build order: C (with this board), B, A, D. Each unit runs the full pipeline for its tier: plan,
review 1, review 2 on the post-review-1 plan, build, gate loop and CI, code review at `account`
or above, merge, worktree retirement.

## Ask-points (the only places to stop for the founder)

- Any live production apply: a migration or an Edge Function deploy (none is planned).
- An APK build (the founder starts it). The web app needs a web deploy to show any of this.
- A new product decision that no row in "Decisions" settles (ask once, keep working on the rest).

## Log

- 2026-12-07 12:21 IST: board created in worktree `web-obs-1207`; four open issues filed (OI-643 to OI-646). Unit C built in the same pull request (the five web icon files, one test, OI-643 closed).
- 2026-12-07: PR 469 merged (the board, OI-643 to OI-646, unit C). Unit B planned in two rounds (both converged) and built in worktree `web-obs-frequency`. Unit A's plan failed its first round (3 P1: the tap rule on dense daily points, the cursor mechanism, an overlap test that cannot run under the test font) and is being split into two pull requests (Home and viewer first, Reports second); two readings go to the founder.
- 2026-12-07 (13:25 IST): unit B merged (PR 471, OI-644 closed, main green, worktree retired). Unit A plan v2 converged in round 2 with binding amendments (plan section 9) and was split: A1 = the shared graph for Home and the photo viewer (built in worktree `web-obs-weight-graph`: every real weigh-in, gold and green dots, axis ends on step multiples, diagnose `12df59` for observation 3), A2 = Reports onto the same card. Unit D plan v2 is in its second review round.
- 2026-12-07 (14:00 IST): unit D. Four plan review rounds (1 to 3 not converged, 4 converged). Cause confirmed by a live read: the build writes the new plan window first and commits the phase number last, so Home showed the new week beside the old phase ("WK 1 PHASE 5") and a rest day. Fix: a per-user phase-build signal; Home's today slot and header say the next phase is being prepared. The unit was SHRUNK in round 4 to Home only (three rounds had chased the Train tab); Train and four other states are filed as OI-647. Diagnose `a7c3d1`.
- 2026-12-07 (17:15 IST): unit D merged (PR 473, main green, worktree retired; one CI job needed two reruns after 520/522 answers and a timeout from the live test backend). Unit A2: the founder answered Q1 and Q2 and one more question from plan review (W7, W8, W9); two plan rounds converged; built in worktree `web-obs-reports-graph` (Reports mounts `ReportWeightTrendCard` -> Home's host; its own chart, chips, rings and weigh-in reader are deleted; 18 mutants red); PR 475 CI green, code review accepted (three P3, two fixed). OI-645 closed. What is left of the batch: the founder's APK build and web deploy, the device checks, and the decisions of OI-647.
- 2026-12-07 (17:40 IST): unit A2 merged (PR 475). All four units are merged. The founder added observation 11 (the green photo dot is not obviously tappable and is overshadowed between dense weigh-ins; idea: a small pin or bubble): filed as OI-648, to be brainstormed with the founder before any build.
- 2026-12-07 (20:40 IST): observation 11 answered. The founder chose the photo lane (L1 to L3) and added the photo screen (L5, L6: filed as OI-659). Plan `docs/plans/weight-photo-lane.md`: two review rounds (round 1 not converged, 2 P1; round 2 converged). Landing 1 (the lane, OI-648 closed) built in worktree `weight-photo-lane`: 14 mutants, all red. Landing 2 (the photo screen, OI-659) follows in the same worktree; the two share one APK cycle.
- 2026-12-07 (21:30 IST): landing 2 built in the same worktree (the photo screen, OI-659 closed): the graph box follows the screen (320 px on an 800 px body, was 120), the goal line, the start line, the filled progress and the kg to go; a tap on the photo shows it alone. 20 mutants, all red. Both landings go up as one pull request and share one APK cycle.
