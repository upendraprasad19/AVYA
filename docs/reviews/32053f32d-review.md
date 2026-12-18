---
reviewed_at: 2026-12-18T17:25:16+05:30
staged_against: 32053f32d5c5b26bf29d3e57e7203b4250c54351
blast_radius: platform
reviewer: claude-sonnet-via-skill (context-blind B-pass, PR 570)
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, doc_drift]
findings_count: 3
verdict: accepted
verdict_note: accepted by the author seat 2026-12-18 after all three findings (P3) were fixed on the fix commit; no P0, P1 or P2; CI green required before the merge
---

# Code Review — 32053f32d

Scope: git diff origin/main...HEAD of branch oi700-apply (PR 570). No P0, no P1, no P2.

## Finding 1 — P3 — doc_drift
- **file:line:** backups/applied_migrations.json (entry 213, "note"); docs/audit/open_issues.md (OI-700, "Applied 2026-12-18" paragraph)
- **claim:** Both say the rehearsal on the exact file was "12 checks, ALL PASSED". test/sql/food_database_13_missing_foods_local.sh has 11 ok lines (identical to origin/main, where the draft-ready paragraph of the same OI says "11 cases"). One run of the script on this head printed 11 PASS lines then ALL PASSED. The migration was rehearsed and the apply is not in doubt, but the recorded count is wrong, and it contradicts the OI's own "11 cases" two paragraphs above.
- **verification:** `bash test/sql/food_database_13_missing_foods_local.sh | grep -c PASS` gives 11; `grep -c '&& ok \|^ok ' ` on origin/main's script gives 11.
- **suggested-fix:** write "11 checks" in both places (the ledger note is not part of the hash, which covers the file only).
- **status:** fixed (the ledger note and the OI-700 Applied paragraph say 11 checks; the author had counted the ALL PASSED line; the ledger note is outside the hash, Gate 39 still passes)

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** test/contracts/food_database_weight_unit_migration_pin_test.dart:104-115 (test "every ml row of the asset is marked ...") with :62-70
- **claim:** `marked` is built from every uuid in every migration that names both food_database and weight_unit. Adding 213 to that set makes the 13 new ids count as "marked", although 213 writes NULL only. If the asset later turned one of the 13 foods into an ml row, THIS test would pass (id is in 213's text). The new 213 test (intersection with _assetMlCloudIds) does redden in that case, so the hole is covered by the neighbour, but the older test's meaning ("a migration sets ml for it") is now loosened by a migration that never sets ml.
- **verification:** read of :104-115; mutating one 213 row to 'ml' reddens the 213 test and the draft-pin row test, not this one.
- **suggested-fix:** build `marked` only from statements that contain "weight_unit = 'ml'" (or exclude 213), or leave and note the dependence on the 213 test.
- **status:** fixed (the "every ml row is marked" set now leaves out migration 213, so a NULL-only insert can never stand in for an ml marking; the 213 test is unchanged)

## Finding 3 — P3 — doc_drift
- **file:line:** docs/architecture/database.md:38 ("food_database (1,431 rows as of 2026-05-27)"); docs/architecture/sync.md:23 ("1431 foods")
- **claim:** The live table is now 1,444 rows (the PR's own claim). The architecture docs still state 1,431 for the cloud table; database.md's row also lists the table's seed history without 210/212/213. The CLAUDE.md per-batch checklist asks for docs/architecture/<topic>.md when a cross-cutting fact changes.
- **verification:** grep -n "1,431\|1431" docs/architecture/*.md
- **suggested-fix:** update database.md to 1,444 rows as of 2026-12-18 (+ migrations 210, 212, 213 in the seed column); sync.md's line describes the asset (1431 is already stale vs the asset's 1444), refresh it too or mark it historical.
- **status:** fixed (docs/architecture/database.md: 1,444 rows as of 2026-12-18; docs/architecture/sync.md: 1444 foods)

## Checked clean
- Byte equality: sha256 of origin/main's test/sql/food_database_13_missing_foods_draft.sql equals supabase/migrations/213_food_database_13_missing_foods.sql (283b970e...c89720; cmp SAME). `dart run scripts/migration_ledger_hash.dart 213` prints the same hash as the ledger entry.
- Ledger entry 213: same 7 keys as 212. applied_at 16:29:14+05:30 equals schema_migrations version 20261218105914 (10:59:14 UTC). Counts (1431/626 to 1444/638, 12 vegan of 13) are consistent with the OI and the pin test. `"diagnose": "n/a"` is used by 13 other entries; Gate 39 (PASS, 221 records) and Gate 14 (PASS) accept it.
- Gate migration-number-reserved: fails only in my clone (its origin is the local worktree); `git ls-remote origin refs/heads/mig/213` shows the reservation on the real origin.
- Re-pointed pin test: compared with origin/main's version, all column/row/guard/rollback tests are unchanged (only _draft path). The old "no file under supabase/migrations" test became "exactly one holder 213 + draft gone + one ledger entry with the slug"; nothing lost. Mutants in my clone (3 files run: the two pin tests and applied_migrations_parity): ledger entry removed reddens the holder test and applied_migrations_parity; a second migration file naming the slug reddens the holder test and parity; the draft restored reddens the holder test.
- weight_unit pin entry mutants: one row NULL to 'ml' reddens the 213 test and the draft-pin row test; an UPDATE line reddens the 213 test and the draft-pin statements test; a 14th tuple reddens the draft-pin row tests; weight_unit moved in the column list reddens the draft-pin column test and the 213 test; a row with its "-- F14xx" comment removed and set to 'ml' reddens the draft-pin and 213 tests (the tuple regex requires the comment, so a missing comment drops the count below 13 and fails hasLength(13); not too loose). No false failure on the unmutated head: 14 tests pass.
- backups/live_schema_columns.json unchanged and correct: data-only insert, no column change; check_schema_column_refs OK.
- Rehearsal: ran test/sql/food_database_13_missing_foods_local.sh once on this head: 11 PASS, ALL PASSED.
- OI-700 claims against the files: Status OPEN and Blocked on "none" are consistent with Done when (last clause, the asset-gains-a-row check, still owed); Surfaces now name the migration; "draft deleted, pin test and rehearsal script read the migration file" holds (draft file absent, both re-pointed).
- Minor, not a finding: the holder test (holders == ['213_...']) would redden on any future migration that merely mentions the slug; same shape as the 212 test, so consistent.

## Founder triage notes

## Tuning entry
- **2026-12-18** - blast-radius platform - 3 findings; 0 false_alarm; tuning: none.
