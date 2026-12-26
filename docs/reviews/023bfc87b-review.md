---
reviewed_at: 2026-12-18T17:42:58+05:30
staged_against: 023bfc87bf3f43f3168d51df0137116f2a29fde3
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, mutation_proof, moved_prose_inserted_lines]
findings_count: 3
verdict: accepted
verdict_note: accepted by the author seat 2026-12-18 after the three P3 findings were made terminal (two fixed on the fix commit, one stated with its check); no P0, P1 or P2; CI green required before the merge
---

# Code Review - 023bfc87b

## Finding 1 - P3 - writer_reader_drift
- **file:line:** docs/diagnoses/2026-12-18-doubtful-vegan-tags-d7a701.md (writers, first entry, `line: 15297`)
- **claim:** the writer cite names the asset line of the F0591 `"id"`, not a flipped `is_vegan` line (the first flip is line 15313; the other seven are elsewhere). The entry says "eight rows is_vegan false" with one line cite, so a reader landing on 15297 does not see a writer.
- **verification:** `grep -n '"id": "F0591"' assets/data/food_database.json` gives 15297; `sed -n 15313p` is `"is_vegan": false,`.
- **suggested-fix:** cite 15313 (or list the eight lines).
- **status:** fixed (the writer cite is line 15313, F0591's is_vegan flip, and says so)

## Finding 2 - P3 - blast_radius_mismatch
- **file:line:** test/sql/doubtful_vegan_tags_draft.sql:8-9; docs/diagnoses/2026-12-18-doubtful-vegan-tags-d7a701.md (touched_layers tier 4)
- **claim:** the draft's comment says the uuid derivation was used by migrations "202, 210 and 212 (and 213, OI-700)". No migration 213 exists on origin/main (`ls supabase/migrations | grep ^21` ends at 212). The pinned skeleton ignores comments, so nothing catches the cite, and when this lands the number-minting order may make "213" wrong or already taken.
- **verification:** `git ls-tree origin/main supabase/migrations/ | grep -E '/213'` returns no 213_ file.
- **suggested-fix:** drop the "(and 213, OI-700)" clause, or word it "an unmerged OI-700 branch".
- **status:** stated (the comment is part of a draft that is copied byte for byte at the apply; the apply runs only after PR 570, which adds 213 to main, is merged, so the cited number exists on main when the file becomes a migration; the apply step checks `git ls-tree origin/main supabase/migrations/` for 213 first)

## Finding 3 - P3 - blast_radius_mismatch
- **file:line:** docs/diagnoses/2026-12-18-doubtful-vegan-tags-d7a701.md (impact_analysis)
- **claim:** it states "the cloud change lands first", but the cloud change is a draft applied AFTER this PR merges, and the web app deploys from main. If the web deploy follows the merge, the app can carry v13 before the cloud has the change (app stricter than the coach for a while). Harmless to users (the safe direction), but the stated release order is not what the process produces for web, only for the APK.
- **verification:** compare the diagnose impact text with the task's "applied after merge" and the draft's DRAFT line.
- **suggested-fix:** word it "cloud first for the APK; the web app may briefly lead".
- **status:** fixed (the diagnose impact and the plan's Stated now give both orders: the coach before the Android app, and the web app possibly before the coach for minutes to hours)

## Checked clean
- Asset diff: parsed base vs head with Python, exactly eight rows differ (F0591, F0779, F0780, F0781, F1063, F1189, F1222, F1364), each only `is_vegan` true to false, 16 changed diff lines, no reformat; vegan count 630.
- Mutant: a ninth unrelated row (F1061) flipped in the asset reddens 2 tests (parity count 630 and the fixture-equals-app-code test); the v13 upgrade cases are green only because they build from the asset.
- Fixture: `RECORD_DIET_FILTER_FIXTURE=1` re-record leaves `git status` clean (byte-identical). Mutant: F1222 set back to vegan in the fixture reddens Deno `each library row of the fixture is the bundled asset's row` (diet_filter_test.ts:107), 1 failed / 7 passed.
- Seed: `_seedFoods` is one `putAll` keyed by id; the v12 to v13 case runs the real `seedIfNeeded` on a box with the eight tagged vegan; version-constant and "v13 box not re-seeded" tests pass. No pull of cloud `food_database` into the box exists in lib/ (no overwrite of the re-seed); `_removeOwnFoodCopies` deletes account-owned rows independently of the version, and putAll only touches the 1444 asset ids. None of the eight is in the curated diet catalog (grep 0).
- Draft vs migration 212: diff is ids, comments, exception prefix and the rollback id list only. All eight uuids recomputed (uuid5 of `food_database|<id>`, namespace 5a1f0b0c-...): match. Rehearsal counts (8 expected rows, 7 after a missing/false row, VEGAN-8 = 630 from 638) are consistent with the asset; not re-run in docker (author's run accepted, static read only).
- Pin test (3 files, 112 tests incl. upgrade/parity/pin) all pass at head.
- Registry: three `seed_service.dart` ranges moved by +9 (hunk is +10/-1 at line 276), each start equals the base text at the base start (418, 457, 366); no other seed_service cite lies after line 276. Method prose edits (13) and lib/features/nutrition/CLAUDE.md:74 consistent with the code.

## Founder triage notes

## Tuning entry
- **2026-12-18** - blast-radius platform - 3 findings; 0 false_alarm; tuning: none.
