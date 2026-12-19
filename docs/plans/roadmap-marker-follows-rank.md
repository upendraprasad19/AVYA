# Plan: the Roadmap's "YOU ARE HERE" follows the rank you hold

Status: v3, CONVERGED after review round 2 (no P0 or P1; its six P2s folded, marked R2). Built in the same branch. Tier M (display only, one product file, but a recurrence surface of diagnose
`d214ed`, so the full pipeline). Branch `roadmap-you-are-here`.

## 1. Observation and decision

Founder, 2026-12-11, web app, PRO account "Upendra": the Roadmap says WK 9/12, Deployment 02, and puts
`YOU ARE HERE · PROGRAM WEEK 21` BELOW the Petty Officer row, but the account's rank is Leading Seaman (cloud
`user_profile.current_rank_code = LS` since 2026-09-30, `user_progress` phase 6 week 9, streak 4 days).

Cause (read, not guessed): `phase_roadmap_screen.dart` `roadmapLadderMarkerIndex(absoluteWeek)` (line 86) places the
marker by PROGRAM week (`(phase-1)*4 + weekInPhase` = 21) against rows whose labels are weeks of SERVICE
(`WEEK 12`, `WEEK 26`...), and a rank is earned only when its gates pass (Petty Officer: 30-day streak, 12 weeks since
signup, 2 deployments; `kRankGates`, `rank_ladder_data.dart:197`). Diagnose `d214ed` recorded this as a decision
("the marker uses PROGRAM weeks ... A user who held or let a phase lapse can be a few weeks behind"). This plan reverses it.

Founder's choice (2026-12-11, asked with three options): **the marker follows the rank you hold**. The header
`WK n / 12` and the highlighted phase block keep showing the training week.

## 2. Rule

- The marker is ONE row, `YOU ARE HERE · <RANK DISPLAY NAME UPPER>` (e.g. `YOU ARE HERE · LEADING SEAMAN`), placed
  directly AFTER the row of the rank held. Held rank = `RankService.instance.getCurrentRank().entry.code`, the same
  reader as the Profile chip (Hive `profile['current_rank_code']`, default `SD2`).
- Row order on the screen: (Foundation block) SD1, LS, (Strength block), (Hypertrophy block), PO, then the `_ladder`
  rows CPO, MCPO, SubLt, Lt, LtCdr, Cdr, Capt. SD2 has no row: its marker goes right before the SD1 row. Capt (the top):
  after the last row. An unreadable or unknown code reads as SD2 (what `getCurrentRank` already does).
- The row after the held rank carries a second line `NEXT · N DAYS TO GO` when `RankService.getNextRank().daysUntilEligible`
  is non-null, else `NEXT RANK`. This is the wording the rank detail sheet already uses ("N days to go"); the number is
  the chip's own rule `nextRankEta` (weeks and streak only). No new gate wording, no second rule. The top rank has no next row.
- Shown always, also in the first deployment (the old rule hid it until week 13).
- The marker no longer says PROGRAM WEEK and no longer has a HOLDING arm (the header already says HOLDING).

R1 hardening of the rule:
- The screen passes `getCurrentRank().entry.code` (canonical; never the raw profile string, which can be `ls` or a legacy
  code). `roadmapMarkerAfterRow` itself also reads an unknown, empty or wrongly cased string as SD2 (null slot). (R1-2)
- `getNextRank()` has NO try/catch and walks Hive plus the streak (`rank_service.dart:250`, `_readEvaluationState`), unlike
  `getCurrentRank()`. The screen reads it inside its own try/catch and falls back to no tag; the marker still shows. The tag
  is computed ONCE per build through the pure `roadmapNextTag(int? days)` (`null` -> `NEXT RANK`, `n` -> `NEXT · n DAYS TO GO`).
  A throw must never become a red Roadmap. (R1-1)
  R2-1: the guard is a named pure helper with the read injected, `roadmapSafeNextTag(int? Function() read)`, which reports
  the throw through `ErrorTelemetry.recordNonFatal` and returns null; `build` calls it with
  `() => RankService.instance.getNextRank()?.daysUntilEligible`; tested with a throwing closure.

## 3. Writer and reader

Writer of the held rank: `RankService.evaluateAndPromote` (`rank_service.dart:75`) writes `current_rank_code` to Hive and
the cloud (unchanged). Reader today: none on this screen except the tap sheet (`_showRankDetail` calls `getCurrentRank`).
New reader: `PhaseRoadmapScreen.build` reads `getCurrentRank()` and `getNextRank()` and hands plain values to
`RoadmapBody(rankCode, nextTag)`. `RoadmapBody` stays pumpable without Hive.

## 4. Changes (one product file, one doc)

`lib/features/train/screens/phase_roadmap_screen.dart`:
- delete `roadmapAbsoluteWeek`, `roadmapYouAreHereLabel`, `roadmapLadderMarkerIndex` and the `weekInPhase` /
  `absoluteWeek` plumbing in `RoadmapBody` (nothing else in `lib/` uses them; verified by grep before the build);
- drop the `weekInPhase` read (`getCurrentWeekNumber()`, line 135) and the `RoadmapBody.weekInPhase` field: only the
  marker used them; `docs/sot_registry.yaml` entry `phase_roadmap_screen.dart` `build → getCurrentWeekNumber` (a reader of
  the 1-4 week, near line 12466) is re-pointed to `getProgramWeek` / `getCurrentRank` / `getNextRank`;
- add pure `roadmapMarkerAfterRow(String rankCode)` (the code of the row the marker follows, or `null` = before the SD1 row)
  and `roadmapYouAreHereLabel(String displayName)`;
- `_PromotionMarker` gets an optional `tag` line; the three inline rows and the `_ladder` loop each append `_YouAreHere`
  when their code equals the marker slot and pass `tag` for the next rank.
`lib/features/train/CLAUDE.md` row for the roadmap (line 112) and the diagnose doc `d214ed` get a pointer to the new rule.
Strings stay inline in the screen like the label they replace; no pro / upgrade / price wording (the
`purchase_literal_inventory_test` counts that file at 1).

Files that change or must be re-checked (R1-3; each grep-verified by the reviewer):
- rewritten: `test/features/train/phase_roadmap_deployment_test.dart` (the helper tests at lines 74-96 and every
  `PROGRAM WEEK` / `HOLDING AFTER` assertion; `roadmapDeploymentNumber`, eyebrow and header tests stay);
- kept untouched and must stay green: `hold_week_identity_behavioral_test.dart:362` (`weekIdentityProvider` stays watched),
  `phase_relative_week_label_test.dart:77` (`getProgramWeek(` stays), `purchase_surfaces_mode_none_test.dart:239`
  (the upgrade button is not touched), `purchase_literal_inventory_test.dart:73`, `rank_widget_migration_test.dart`,
  `phase_roman_single_source_test.dart` (no new quoted roman numerals);
- registry: `docs/sot_registry.yaml` entry near 12466 (`build -> getCurrentWeekNumber`, fields_read) re-pointed by hand (the gate
  checks bounds only); the already drifted entry near 1581 (`line_range: 117-126`) re-cited; every other cite of this file
  re-derived from main's registry through the diff (method: align main's registry to the branch's, map each cite through
  `git diff -U0 origin/main -- <file>`; the parity gate alone misses most);
- registry (R2-5): add a reader row `PhaseRoadmapScreen.build -> getCurrentRank / getNextRank`, `semantic: display-only`, to the
  `current_rank_code` concept (`reader_manifest_complete: true`, near line 12096), as `ai_snapshot_builder` is listed;
- docs: `lib/features/train/CLAUDE.md:112`, the d214ed diagnose gets a pointer and its "Decision for review" paragraph marked
  reversed; re-baseline `check_context_artifact_budget.dart` if it drifts.

## 5. Tests

`test/features/train/phase_roadmap_deployment_test.dart` is rewritten where it asserted the program-week marker:
- pure table: `roadmapMarkerAfterRow` for all 11 codes plus `ls`, `''`, `XX` (SD2 -> null, SD1 -> SD1 ... Capt -> Capt; the
  three bad strings -> null); pure `roadmapNextTag(null)` and `roadmapNextTag(46)`;
- RoadmapBody, the founder case: phase 6, week 9, rank LS, next tag `NEXT · 46 DAYS TO GO` passed in: exactly one marker,
  its label `YOU ARE HERE · LEADING SEAMAN`, its vertical position is BELOW the LS row and ABOVE the PO row (`tester.getTopLeft` on a 800x9000 surface; the
  existing `_pump` is the harness; `find.text('LEADING SEAMAN')` and `find.text('PETTY OFFICER')` are exact matches), the PO row
  carries the NEXT tag (its dy between the PO name and the CPO name); no `PROGRAM WEEK` text anywhere;
- SD2 in phase 1: marker above the SD1 row; PO holder: marker after the PO row, tag on CPO; Capt: marker last, no tag;
  the `NEXT RANK` arm (null days); the hold arm no longer changes the marker;
- screen shell (R1-5, decided): ONE test pumping `PhaseRoadmapScreen` under `setUpHiveForTests` with `profile.current_rank_code = LS`
  and `RankService.debugDisplayStreakOverride = 4` (the existing seam, `rank_service.dart:353`), as `test/profile/rank_card_eta_test.dart`
  does for the real service; it is the writer-to-reader leg (Hive profile -> screen marker). If it needs more than about 30 lines
  of provider overrides or hangs, it is replaced by a source pin that `build` passes `getCurrentRank().entry.code` plus the
  already-existing `test/rank_service/next_rank_view_test.dart` (cited, not rewritten); the diagnose says which was used.
- a read that throws: `getNextRank` throwing gives marker present, no tag, no exception (a seam or a `debugDisplayStreakOverride`
  that makes `_readEvaluationState` throw; else a pure test of the guard helper)
R2-3: a presence-only contract test `test/contracts/roadmap_marker_follows_rank_pin_test.dart` (comment-stripped source: no
`roadmapLadderMarkerIndex`, `roadmapAbsoluteWeek`, `PROGRAM WEEK`, `HOLDING AFTER`, `getCurrentWeekNumber`; `build` passes
`getCurrentRank()` ... `.entry.code` and calls `roadmapSafeNextTag(`), labelled presence-only in the diagnose and the
registry (rule 21); the screen-shell test is the behavioural leg and the diagnose says which was achieved (R2-4).
Mutations, each applied and run: marker placed BEFORE its row; slot table off by one for PO; unknown code not read as SD2;
tag on the held row instead of the next; `days != null` arm swapped.

## 6. Stated consequences

- A user who trains but has not met a rank's gates sees the marker stay on their rank, below earned rows only; progress in
  weeks is in the header. This is the point of the change.
- A first-deployment user now sees a marker (at SD2/SD1/LS), where the old screen showed none.
- The next-row number ignores gates other than weeks and streak (deployments, completion rate), exactly as the Profile chip
  and the tap sheet do today; it can be optimistic for those ranks. Not changed here.
- A failed `getCurrentRank()` read (it swallows, reports telemetry and returns SD2) shows the marker above SD1 and no tag:
  wrong but consistent with the Profile chip, which reads the same function. `getCurrentRank` cannot signal failure, so no
  special case. (R2-2)
- A marker above the highlighted phase block is expected for ranks earned earlier in the deployment: the founder case
  (LS, Hypertrophy active) puts the marker between the LS row and the Strength block, two blocks above the highlight. No
  special handling of the Foundation block. (R1-6)
- The rank is read imperatively, like this screen's other reads (progress, program week): a promotion that lands while the
  Roadmap is open shows after the screen is reopened. A `userProfileProvider` watch was tried in the B-pass and removed: a
  corrupt stored profile makes that provider rethrow and the screen's existing `weekIdentityProvider` fails first on the same
  data, so the extra watch cannot be tested in isolation and adds a red-screen path. (B-pass F3)
- Local Hive is the reader, as for the chip: a rank promoted on another device appears after that device's restore.

## 7. Out of scope

The rank engine, the gates, the tap sheet, the Profile chip, the roadmap's phase blocks and header.

## 8. Process

Tier M (R2-6: `lib/features/train/**` is `feature` in `docs/blast_radius.yaml`, so neither the record nor the B-pass is
gate-required; both are done because the tier is M): this plan reviewed twice by context-blind reviewers (review 2 on the post-review-1 plan), then build in this
worktree (inline, one product file), gate loop, PR, CI (`land_pr.sh --ci-only` is unreliable on Windows: push + PR + watch),
B-pass before merge, merge only on the founder's word. Diagnose doc (full template, `related_bugs: [d214ed]`), contract test
and mutation proof per CLAUDE.md 4.4 rules 21 and 22. Plan-review record `docs/plan-reviews/roadmap-you-are-here.md`.
