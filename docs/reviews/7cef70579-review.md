---
reviewed_at: 2026-12-18T20:14:19+05:30
staged_against: 7cef70579
blast_radius: feature
reviewer: claude-sonnet-via-skill
lens_set: [writer-reader drift, test-green-for-wrong-reason, doc accuracy]
findings_count: 1
verdict: accepted
verdict_note: accepted by the coordinator 2026-12-18; F1 fixed in the follow-on commit, CI on the PR is the full-suite gate.
---

## Findings

### F1 (P3) test/contracts/food_database_asset_cloud_parity_test.dart:~88 (_migrationNumber / newer-migration test)
- claim: the "newer migration" test parses the leading digits as an integer. Three existing files are date-named (20260328000001_video_renders.sql, 20260330_create_promo_codes.sql, 20260331000001_add_pgvector_memory.sql) and parse to numbers far above 214. None names food_database today, so nothing fails now. A future date-named migration that names food_database would fail the test permanently, because no after_migration value could exceed it. A suffixed name like 130a_x.sql parses to 130 and is fine. all_migrations_combined.sql and the README parse to 0 and are skipped (the README is not .sql).
- verification: ran the grep over supabase/migrations: files naming food_database are 142, 202, 205, 210, 212, 213, 214 and all_migrations_combined. Test passes (8/8) with TZ=Asia/Kolkata.
- suggested-fix: optional. Ignore numbers above 100000 or document that migrations use the NNN scheme (mint_migration.sh).
- status: fixed (the test now compares the list of migration FILES naming food_database, recorded in the fingerprint as `migrations_naming_food_database`; a date-named mutant `20261219_zz_mutant.sql` turns it red)

## Verified clean
1. Fingerprint is live. Ran the file's own query read-only against dedsavbjuwgarrhphgnl: n 1444, vegan 630, veg 1248, ids_sha256 7c6bc88d..., tags_sha256 15bbf46c... all equal to the recorded values. Extra check: 0 rows with a null is_veg or is_vegan, 0 uppercase ids.
2. Byte-equivalence. The live hashes equal the test's asset-derived hashes (test is green), so sort order, the '|' separator, 'true'/'false' text and the absence of a trailing newline all match on the real data. The DB sorts the uuid text the same way as Dart's sort here. Uuid text has a fixed lowercase-hex-and-dash layout, so a hyphen-ignoring collation gives the same order as Dart's sort.
3. Drift cases. The asset has 1444 rows, 1444 unique ids, and every row has a bool is_veg and is_vegan (no null or missing). The count and the id hash would catch a duplicate id. A cloud null would drop out of the string_agg and change the hash, which is red, not a miss. The names and macros blind spot is stated in the docs.
4. Docs. The OI-700 Outcome and the doc paragraph match the files (counts, paths, after_migration 214, the stated limits). The 4-mutant claim was not re-run.

## Tuning entry

- **2026-12-18** - blast-radius feature - 1 findings; 0 false_alarm; tuning: when a test parses migration numbers from file names, check the repo's date-named files first; and compare the recorded live fingerprint by re-running its own query, not by recomputing it from the asset.
