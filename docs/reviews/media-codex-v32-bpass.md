---
reviewed_at: 2026-12-05T13:30:00+05:30
staged_against: 61820614e (branch media-codex-v32, diff a9d72d8d2...HEAD)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, self_inclusion, blast_radius_mismatch, secrets_in_tree, missing_input]
findings_count: 2
verdict: accepted
verdict_note: no P0 / P1 / P2; F1 folded as exact wording (diagnose a9dcc7 impact, seed_service.dart comment, three fixture notes); F2 kept as the record's order (upload verified before the merge)
---

# Code Review (B-pass) - library v32 (media-codex-v32)

One fresh context-blind Sonnet seat, after review round 3 (which had already verified the 12-row library diff, `beforeV32`, the SoT
cites and the doc figures; the seat was told not to redo those).

## Finding 1 - P3 - writer_reader_drift
- **file:line:** docs/diagnoses/2026-12-05-media-codex-v32-a9dcc7.md (impact_analysis); lib/core/services/seed_service.dart:206-208
- **claim:** "E282 and E283 leave every automatic pick" is wider than the code. The core-list pool and the family fill
  (`core_list_selector.dart:244,287-296`) never reach the retired shape, but the thin-day top-up's second pass
  (`exercise_selector.dart:917-918`, `ladder(coreOnly: false)`) has no core_levels / family filter; it is held at 0 retired picks
  by the core-list gate's R9 ratchet (`core_list_pool_gate_test.dart:77`, `_r9TopUpRetired` empty) over the gate's personas. The
  coach's injury swap (`injury_swap_planner.dart:258-305`) reads neither key but is a user-confirmed preview.
- **verification:** read of `exercise_selector.dart` ladder; `grep -n _r9TopUpRetired test/plan_generator/core_list_pool_gate_test.dart`
- **resolution:** the same treatment as every retired row in the library (not new in v32); the claim is reworded to what the code
  does (diagnose impact, seed comment, three switch-off fixture notes).
- **status:** fixed

## Finding 2 - P3 - missing_input / process
- **file:line:** docs/audit/media-codex-v32.closure.yaml (L1-UPLOAD)
- **claim:** the 9 media keys name storage objects not yet uploaded; only the record's order (upload verified, then merge) holds it.
  A merge first shows the monogram (`exercise_animation_view.dart` errorBuilder), not a crash.
- **status:** no change; order kept (upload, `--verify --only`, then the merge, each on the founder's go)

## Mutations run by the seat (each restored, `git diff --stat` empty)
1. `_exerciseLibraryVersion` = 31: red "a v31 box ends at the current version (v32) ..." (v32 upgrade test) and "a v30 box ends at
   the current version (v32) ..." (v31 upgrade test); both MIRROR tests green.
2. E283 given `variant_family: biceps_curl` back: red in the v32 contract test (retired shape), the v32 bundle digest test, and the
   v32 injury-coverage pin (one more red was the seat's own JSON reformat, ruled out: the file is 35/35 green on the clean tree).
3. `LATE_FAMILY_ROWS = []`: red "v32: the frozen families ..." and the behavioural from-scratch build test.

## Ruled out
Stills (all 9 present, tracked, sizes and hashes match the table, `pubspec.yaml` lists the directory); no history or planned-row copy
of the changed keys; nothing under `supabase/functions` reads `variant_family` / `core_levels`; the seed upgrade replaces whole rows
(`putAll`), so the removed keys leave old installs; blast radius account matches the record; no secrets in the added lines.

## Founder triage notes
Founder accepted the one cost the reviews raised (closure D1, chat 2026-12-05).

## Tuning entry
- **2026-12-05** - blast-radius account - 2 findings; 0 false_alarm; tuning: red flag for guard_without_its_mirror - a LIBRARY DATA change can remove the only real input that triggers an engine guard (here E282's timed hold was Ruling 5c's sole trigger: the guard removed changed 0 of 1,152 plans), and re-pinning the guard's exact-value test to the new output leaves it green with the guard deleted. When a data batch moves a guard's pinned value, run the guard-removed mutant before re-pinning; if it stays green, pin the guard on the world that triggers it, with a precondition that the trigger is present (plan K13, `oi489_timed_hold_real_engine_test.dart`).
