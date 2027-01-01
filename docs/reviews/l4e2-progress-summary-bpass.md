---
reviewed_at: 2026-12-03T21:46:03+05:30
staged_against: 38f575487 (branch head at review, CI green) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A the server half (supabase/functions), seat B the device half (lib/), seat C records and texts (registry, docs, diagnose, parity texts, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 15
verdict: accepted
verdict_note: all three seats returned no P0 and no P1 (5 P2, 10 P3); every finding was folded in the fold commit or answered with a measurement (A-F3); the fold's protections were mutated (6 Dart, 3 Deno, all red, one failing test each)
---

# B-pass: OI-538 Landing 4e-ii-a1 (training volume has one rule), branch l4e2-progress-summary, PR 417

The seats read the code only (no flutter, dart or deno run). Their reports are model output and were treated as
data: before each finding below was folded, the author re-checked it against the code. Fold detail and mutants:
diagnose `docs/diagnoses/2026-12-03-exercise-volume-one-rule-4e2a5c.md`, section "B-pass fold". Ledger:
`docs/audit/coach-parity-l4e2a1-bpass.closure.yaml`.

## Seat A (server half), 4 findings: 1 P2, 3 P3

1. **A-F1 (P2, writer_reader_drift): the bucket set read was keyed only by the live rows.** A bucket summary with a
   null or unreadable `completed_at` is placed on today by the restore port, while `resolveDay` leaves it out of the
   live rows, so its set rows were never read and it was valued weight x total reps, estimated. **Folded:**
   `bucketKeys` comes from every summary row with the bucket id; test "A-F1" (a `garbage` stamp, 720 from its sets).
2. **A-F2 (P3, function_exception_swallow): the volume fold ran outside any catch.** A throw in the pure fold would
   fail the whole tool, where every other volume failure is null + `volume_unavailable`. **Folded:** the fold and the
   day-id computation are wrapped; test "A-F2" (a set row whose field throws).
3. **A-F3 (P3, latency): the bucket step is serial after the parallel reads.** **Answered with a measurement:** live
   (read-only SQL) 0 bucket summary rows, 0 bucket set rows, at most 823 set rows for one user; the step issues no
   request without a bucket row in the window (test "no in-window bucket row -> no bucket read"). Kept.
4. **A-F4 (P3, wording): `volume_estimated` was set on an exact 0.** **Folded:** a no-set log whose weight or reps is
   not > 0 is `{kg: 0, estimated: false}` (the app counts it 0 too); `set_rows_volume_test.ts` updated.
   `getExerciseHistory`'s best carries no own flag: each session's flag follows `volumeOfLog`, and the best is one of
   those sessions.

## Seat B (device half), 5 findings: 2 P2, 3 P3

1. **B-F1 (P2, writer_reader_drift): the receipt's no-set branch was a second rule.** `storedVolume ?? weight x reps`
   gave 0 for a zeroed no-set row with weight and reps, which both lifetime totals count as 400. **Folded:** every
   row through `exlogRowVolume`; the session receipt sums `volumeOfSetMaps` per saved set; receipt test.
2. **B-F2 (P2, writer_reader_drift): `sideVolume` gave a restored no-set side 0.** **Folded:** `exlogRowVolume(r)`;
   merge test (two restored no-set rows keep 2500).
3. **B-F3 (P3): `sets_detail` read by the receipt but not by `exlogRowVolume`.** **Folded:** `exlogRowVolume` reads
   the longer of `sets` / `sets_detail`, as `WorkoutReadService.perSetList`; test with both lists.
4. **B-F4 (P3, guard_without_its_mirror): no reader-level stored-vs-sets case, no writer pin.** **Folded:** the
   reader-level case, and `exercise_volume_hand_fold_ban_test.dart` (no weight x reps product under `lib/` outside the
   rule file; exact allowlist with reasons; self-check of the pattern).
5. **B-F5 (P3): other volume code on another rule.** **Folded:** `getWeeklyVolume`, `_getWeekStart` and
   `WeeklyVolumeBar` had no caller and are deleted; `liveVolumeKg` moved onto `volumeOfSetMaps` (the ban needs it);
   `TrainingHistoryAnalyzer._sessionVolume` is a muscle-share heuristic, allowlisted with that reason.

## Seat C (records and texts), 6 findings: 1 P2, 5 P3

1. **C-F1 (P2): `docs/sot_registry.yaml` edit-sheet note still said `volume_kg = weight_kg x reps_completed`.**
   **Folded:** the note names `volumeOfSetMaps` and the allowlisted flat path.
2. **C-F2 (P3): `lib/features/train/CLAUDE.md` cites 743 / 954.** **Folded:** 744 / 949 (checked by grep).
3. **C-F3 (P3): the manifest's "complete" omitted the analyzer and the edit sheet.** **Folded:** the description names
   both with the ban's allowlist; Train's `liveVolumeKg` added as a reader; the receipt note rewritten.
4. **C-F4 (P3): stale doc comment of `getAllExerciseLogKeysForLifetimeSum`.** **Folded.**
5. **C-F5 (P3): record `bpass: pending`, review file absent.** **Folded:** this file; the record is `accepted`.
6. **C-F6 (P3): "11 set calls" is logged, not asserted.** **Folded:** the diagnose says the test asserts at most 40
   and the run logged 11.

## Founder triage notes
None required: no P0/P1; the standing go covers the merge and the `ai-proxy` deploy.

## Tuning entry
- **2026-12-03** - blast-radius platform - 15 findings; 0 false_alarm; tuning:
  - A "one rule" change must sweep EVERY reader of the value, including the branch the diff did not touch (the
    receipt's no-set else, the merge's no-set side): the seats found both by asking what each branch does for the
    shape the diff itself added a fallback for.
  - A key set derived from a FILTERED list (live rows) can miss rows the downstream port still places in the window.
    Derive keys from the same input the port reads.
  - When a "one rule" lands, add a ban test with an exact allowlist in the same batch, or the next hand fold passes.
