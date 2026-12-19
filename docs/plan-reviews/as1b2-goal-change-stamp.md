---
branch: as1b2-goal-change-stamp
date: 2026-12-19
plan: docs/plans/athlete-state-as1b2.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
---

# Plan-review record: AS1b2, the goal-change stamp written in one place, dark (OI-306, device half)

- **Round 1 (two seats, on v1):** seat A converged with four P2; seat B needs-changes with one P1 (the stamp is prompt-visible in the coach snapshot, so the landing must ship behind a flag, and a raw UTC string can be read as the wrong day between 00:00 and 05:30 IST) and six P2. Folded into v2: the device flag `enable_goal_change_stamp` (default off, old path verbatim, test T0), the IST day in the snapshot with the flag on, the junk-goal and legacy-rename rules, the stated edges of the rule, the longer docs list.
- **Round 2 (two seats, on v2):** both converged, no P0 or P1; thirteen P2 and one note. Folded into v2.1 without changing a rule: the stored-profile read placed outside the belt, a debug-only dev-panel toggle for the flag, the full flip deletion list, flag reset in tests, exact-path account rules for the two new files (the branch grades platform), the coach-one-rule row, step 3 of the rule (only a non-empty string survives), the zone-independent zone-less test, the belt seam and test, the added mutants, the naming and ledger rows.
- **Confirmation of v2.1 (round-2 confirmation seat):** every round-2 row and every round-1 row marked fixed was read in the plan body, not the log. Checked in the code: the dev-panel toggle precedent (`dev_panel_screen.dart` `_toggleBodyMeasurements`), `configBox` cleared at sign-out (`user_repository.dart` :1235), the blast-radius rules (`docs/blast_radius.yaml` :421, :447, the measurement flag rule and the generic rules), the age row of `coach-one-rule.md` :139 (it exists for `fn:ai-proxy` only, so one new row is the right count), `profile_write_service.dart` in full (the `_stamped` call fits each of the three methods: placement after the null-patch return, the existing try, the lock), the map literal of the coach tool (`if ... ...{} else if ... ...{}` is valid collection syntax and the OFF branch keeps today's three keys in today's order), `_getGoalChangedAt`, `FitnessGoals.isKnown` / `legacyTargets` / `selectableTokens`, and the tests and gates that name the keys (`closeout_snapshot_keys_test.dart`, `goal_target_weight_two_doors_behavioral_test.dart`, the dev-panel source-grep tests, `debugFailNextPatchWith` users). No P0 or P1 found.
- **P2 left open (one-line edits at build time):** (1) Design 2 says that during a sign-out wipe the guarded box "reads as empty" and the read gives null; the `userBox` getter returns `userBoxGuarded.rawBox`, which THROWS for the empty stub (`guarded_box.dart` :170-176), so the read throws and the method's existing `catch` reports once and rethrows, exactly as the put would today. Change the sentence to say that; no rule changes. (2) The new dev-panel row must not break the function-sliced source tests of `dev_panel_screen.dart` (`measurement_flag_off_identity_test.dart` :425, `log_exercise_screen_flip_test.dart` :97): run both after adding it.
- This record was written by the round-2 confirmation seat, not by the plan's author. No B-pass has happened yet, so there is no `bpass` line.
