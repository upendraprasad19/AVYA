---
branch: coach-partial-success
plan: docs/plans/2026-11-30-coach-parity-l1-removals.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l1-bpass.md
---

# Plan Review — Coach/app one rule, Landing 1: remove pause, Travel Mode and copy week (OI-538, ADR-0023)

- **Scope of this merge:** the removals ruled by the founder on 2026-11-30 (OI-538 rulings a, b, d). App: the
  `pause_plan` dispatcher case, `PausePlanPlanner`, the pause diff preview, the `/PAUSE` tools-sheet row,
  `pauseRange` / `PausePlanException`, `copyWeek` (write service, facade, notifier), `activateTravelMode` /
  `isTravelDay`, and every reader arm for the `paused` and `travel` statuses (streak walk, rank rate, `lapseFacts`,
  day swap, Home week strip, snapshot, template scheduling, the two coach sheets). Server: the `pausePlan` tool and
  its registration, the `paused` arm of `rank_engine.ts` and `workout_statuses.ts`, the `workout-window-closing`
  status filter, the coach's instructions for "mark today as rest". Docs: business rules, flow charter (`HOME-04A`,
  `TRAIN-18`), AI docs and counts, SoT registry, ADR-0023.
- **Not in this merge:** landings 2 to 4 of the initiative (schedule changes and honest messages incl. OI-536; the
  coach's instructions, snapshot and read tools; the server jobs). OI-403 is not folded in (founder instruction).
- **Founder decisions (2026-11-30, recorded under OI-538):** remove pause ("we have streaks and streak freezes, and
  that should be fine"); remove Travel Mode with it; delete the unused copy-week code and correct the free feature
  list; proceed autonomously, with pushes, merges and deploys for this work authorised.
- **Blast radius:** `platform` (measured with `scripts/blast_radius_from_diff.dart` over the 82 paths changed at that
  point: product code, tests and docs; this record, the closure ledger and later review files came after it).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** 3 context-blind Sonnet rounds. Round 1 full: NOT converged, 3 P1 (the status-set alias would
  break the Deno parser of the Dart literal; a Dart test pinning `"paused"` in `workout_statuses.ts`; "a leftover
  row is an ordinary day" was false at four readers), 7 P2, 3 P3. Round 2 full on the revised plan: NOT converged
  on three mechanical P1s (two analyzer warnings, one unlisted test pin), 11 P2, 2 P3. Round 3 narrow on the text
  rounds 1 and 2 changed: CONVERGED, 11 P3 notes applied at build time. Dispositions: the plan, section 10.
- **Commit type:** `refactor` (a founder-ruled removal, not a defect fix); the record of why is ADR-0023 and OI-538.

## Ground truth verified (this session, SELECT only, 2026-11-30)

- Project `dedsavbjuwgarrhphgnl`: `scheduled_workouts.status` holds only `completed` (58), `planned` (961) and
  `rest` (531). No `paused`, `travel`, `moved` or `dropped` row for any account; none inside
  `user_schedule_weeks` either. The app is not in a store (every account is a test account).
- At the pre-change head, `activateTravelMode(` and `copyWeek(` appear in `lib/` only as definitions and
  pass-throughs: no screen, provider consumer or coach tool calls either.
- The removed tool allowed 1 to 30 days per call with no limit on repeats (`pausePlan.ts` schema).

## Build-time evidence

- `flutter analyze --no-fatal-infos` (whole project): 0 errors, 0 warnings. `deno check --node-modules-dir=none`
  clean on the six functions that bundle a changed shared file (`ai-proxy`, `weekly-report`,
  `evaluate-rank-promotions`, `future-prediction`, `proactive-coach-promotion`, `workout-window-closing`).
- Source sweeps after the last edit (product files only, 1079 files): no removed symbol anywhere; the quoted status
  words only in the two allowlisted files (a diet-strategy comment, the coach's never-claim word list).
- **Mutations (rule 21), each confirmed applied by a marker count of 1, none a compile error:**
  - m6 a `case 'pause_plan'` arm returning success restored: 3 tests red (the dispatcher refusal, the symbol sweep,
    `derive_only_tool_surface_test.dart`).
  - m7 the default arm returns success: 1 red. m8 the default arm's telemetry call removed: 1 red.
  - m1 `'paused'` back in `invisibleScheduleStatuses`: 4 red (two streak cases, the rank-rate case, the set
    equality).
  - m2 the travel skip restored in the streak walk: 1 red.
  - m3 a `paused` / `travel` arm restored in `DaySwapRules.lockOf`: 1 red.
  - m4 `row.status === 'paused'` back in `rank_engine.ts`: 1 Deno case red.
  - m5 a stub tool named `pausePlan` re-registered: 5 Deno cases red.
- **Residue, stated:** the dispatcher refusal test proves the default arm, not that no other arm could match the
  type; the symbol sweep (presence only) covers that half. The live check that the coach no longer offers pause
  happens after the deploy (one real chat turn on a test account) and is recorded on the board.

## B-pass

ACCEPTED (`docs/reviews/coach-parity-l1-bpass.md`): four fresh context-blind Sonnet seats on the CI-green head
`7a0ad911` (one whole-diff app seat that came back thin and was not relied on, then server + records, streak / rank /
day swap, dispatcher / sheets / snapshot). No P0/P1 and no behaviour change found for any surviving status. Sixteen
findings (6 P2, all test gaps; 10 P3), all terminal in `docs/audit/coach-parity-l1-bpass.closure.yaml`: seven new
tests or test groups, each proven by a mutant of the guard it pins (16 of 16 red), five comments, four record
corrections. The folds change no executing statement, so no delta seat was run; CI on the folded head is the check.
