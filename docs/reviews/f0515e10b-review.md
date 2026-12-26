---
reviewed_at: 2026-12-13T15:06:29+05:30
staged_against: f0515e10b
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, asserted_fixture_value, guard_without_its_mirror, secrets_in_tree, missing_input]
findings_count: 4
verdict: accepted
verdict_note: no P0/P1; the P2 and the registry nit fixed in the next commit, the other two nits accepted by design
---

# Code Review - f0515e10b (OI-685 ghee and cooking oils ml, migration 210)

Reviewer: fresh Sonnet seat, read-only, three-dot diff origin/main...HEAD. It recomputed all 16 uuid v5 ids (match migration 210), diffed the asset row by row against main (exactly 16 rows changed, only weight_unit None -> ml, 1444 rows both sides), and ran the three test files (+26).

## Finding 1 - P2 - asserted_fixture_value
- **file:line:** test/contracts/food_weight_unit_asset_test.dart (new fat-rows test), test/contracts/food_library_v4_upgrade_behavioral_test.dart (v10 case)
- **claim:** only 4 of 16 rows pinned for serving grams and none for calories_std; the behavioural test compares seed output with the same asset, so it cannot fail on an asset edit.
- **verification:** python diff of git show origin/main:assets/data/food_database.json against HEAD: asset is correct today, the guard was thin.
- **status:** accepted - fixed: all 16 rows now pin standard_serving_g, calories_std and fat_std (values read from main); mutant F0718 standard_serving_g 14 -> 15 reddens 1 test, asset restored (git diff clean).

## Finding 2 - nit - guard_without_its_mirror
- **file:line:** supabase/migrations/210_food_database_weight_unit_fats_oils.sql:4 still reads as the draft header; the UPDATE has no weight_unit IS NULL guard.
- **status:** false_alarm as a defect / accepted: the file is applied and immutable (ledger hash sha256:1c7500de... equals the file; an edit breaks Gate 39). The UPDATE is idempotent (rehearsal case 7).

## Finding 3 - nit - writer_reader_drift
- **file:line:** docs/sot_registry.yaml:15623 line_range 345-395 not shifted by the +6 lines.
- **verification:** anchors on main: pruneRetired 372, _seedExercises 378; at HEAD 378 and 384.
- **status:** accepted - fixed: re-cited 351-401 (+6).

## Finding 4 - nit - asserted_fixture_value
- **file:line:** assets/data/food_database.json F1345 desc "14g", F1354 "13.65g" while the unit is ml.
- **status:** false_alarm: consistent with the 145 existing ml rows; Portions view text unchanged by plan decision; no change.

## Checked and clean
uuid v5 ids; asset diff exactly the 16 ids; unit rule on both sides (custom_food_rules.dart:225, serving_unit.ts); seed version 11 and no stale current-version claim; four-tag header, lock_timeout, count guard 16, inline rollback; rehearsal script runs with bash (documented); ledger entry hash equals the file; no credential-shaped literals; every cited path exists.

## Founder triage notes
Triage by the session on the founder's go (2026-12-13): findings 1 and 3 fixed, 2 and 4 accepted.

## Tuning entry
- **2026-12-13** - blast-radius platform - 4 findings; 2 false_alarm; tuning: none (the thin-guard finding was a test-strength P2 the lens set already covers).
