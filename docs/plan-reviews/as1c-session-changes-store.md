---
branch: as1c-session-changes-store
date: 2026-12-21
plan: docs/plans/athlete-state-as1c-session-changes.md
blast_radius: account
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/8f6b652bf-review.md
---

# Plan-review record: AS1c session changes, the store on the device (OI-717)

Keystone record for the section 4.12 merge gate (`check_plan_review_record_exists.dart`). Written from the plan's own Review log and the four review reports kept in the session scratchpad (`as1cs/review_r1_A.md`, `review_r1_B.md`, `review_r2.md`, `review_r3.md`, `review_r4.md`); it states only what they say. The plan is `docs/plans/athlete-state-as1c-session-changes.md` (v3.2, tier L, blast radius `account`). The code review (B-pass) of the built change is `docs/reviews/8f6b652bf-review.md`; its seven findings are triaged and terminal (statuses by the author), so `bpass` is `accepted`.

Reports: five seat reports in four review events (round 1 had two seats). Every seat read the plan against the code and cited file and line (for example the cited `train_provider.dart` lines for `startWorkout`, `_completing`, `swapExercise`, `_persistCompletionWrites`, and the F1 to F10 facts checked as true or corrected), which is the basis for `ground_truth_verified: true`. The last seat, round 4, lists what it did not do: no tests run, no mutants run, no live check of the OI-310 board text, and it did not read every test that seeds `ActiveWorkoutData`.

**Round 1 (two context-blind seats on v1: A, client side; B, cloud side).** Both returned `needs-changes`, no P0. Seat A (12 findings) found among others that the cut-set rule counted chat-logged and re-opened exercises as cut (R1A-1), that "planned" had no holder in state and must be captured in `startWorkout` and threaded through `copyWith` with a timer test (R1A-2), and that F6 (who walks `workoutBox`) was false as written so T4 would have tested the wrong readers (R1A-3). Seat B (14 findings) found that the restore was not wired on the single-call path (R1B-1), that a restore merge could lose a session recorded during it unless it ran under the same date lock (R1B-2), and the OI-310 gate, migration conventions and the sync fan-out lists (R1B-3, R1B-5, R1B-7). The plan answered with v2: the `chat` field, the session fields in `ActiveWorkoutData`, F6 rewritten from the code, the slot as an `ExerciseData` field, the clock and stamp form, the failure ordering and a Carried list of cloud items.

**Round 2 (one fresh seat on v2).** `needs-changes`, no P0, 2 P1 and 6 P2. It confirmed F1 to F10 against the code. Its P1 findings: the five proposed `_completing` guards would break review mode, because `_completing` stays true after a successful save (R2-1); and the push would not be swept unless added to `weeklyFullSync`, with pinned fan-out tests that move (R2-2). The remaining findings were about the derived change rule (re-opened chat entries, a failed write read as a skip, a swapped slot against another exercise's count, the 40-entry cut) and the restore trusting the payload. The plan answered with v3: the guards removed, the derived rule cut from this plan (the facts that settle each case are stored instead), and, by section 4.12.1 because two rounds kept finding material issues across both halves, the cloud copy split out to OI-718 with every cloud finding kept in the section "Carried to the OI-718 plan".

**Confirming pass on v3 (one fresh seat).** `needs-changes`, no P0, 3 P1, 5 P2, 6 P3. F1 to F10 true. The P1 findings: the snapshot of v3 removed the implicit stop of the live read, so an account switch during the save could write the first account's exercise rows into the next account's box (R3-1); "rows left unlogged" was not computable, which added `checked` and `warmups` (R3-2); and there was no seam inside the loop to test it (R3-3). The plan answered with v3.1: the snapshot removed, the record collected inside the unchanged loop, `debugBetweenExerciseSavesGate`, a state with no `sessionId` writes no record, the writer's rule for `v` above 1 and for unreadable entries, `chat_planned`, ordering by parsed instant, and the daily-completion rule extracted unchanged for T4.

**Second confirming pass on v3.1 (one fresh seat).** Verdict `converged`, no P0 or P1, 4 P2 and 4 P3. It confirmed F1 to F10, every R3 finding closed, the save loop unchanged with the account-switch stop kept, and every cloud finding present in the carried section. Its P2 findings were folded into v3.2: `warmup_rows` (R4-1), the record's call site in its own `try` so a throw cannot skip `afterCompletion` (R4-2), T5's constructor list read from the code with a word boundary (R4-3) and the written mutant list (R4-4). Its P3 notes (the four `workout_repository.dart` walks filter `type == 'workout_log'`; the token-change reset and the upsert form carried; a retry's `sent`; T4's mutant on the builder) were folded as well.

The plan's status line records v3.2 as converged and built on 2026-12-21. The built change has its own code review, `docs/reviews/8f6b652bf-review.md`.
