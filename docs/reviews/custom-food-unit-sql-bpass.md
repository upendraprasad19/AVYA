---
reviewed_at: 2026-12-04T05:18:13+05:30
staged_against: custom-food-unit, the migration draft test/sql/custom_food_weight_unit_draft.sql and its rehearsal test/sql/custom_food_weight_unit_local.sh (before the founder's go to apply)
blast_radius: platform
reviewer: one fresh-context Sonnet seat, SQL only (read-only; it ran the local docker rehearsal and 20 mutants, used no Supabase tool)
lens_set: [guard_without_its_mirror, blast_radius_mismatch]
findings_count: 4
verdict: accepted
verdict_note: no P0, no P1; the three draft/rehearsal findings were folded BEFORE the go (the applied file is immutable); the fourth is a live-check list run around the apply
---

# Code Review (B-pass) - the weight_unit migration draft (programme step 6b, OI-558 item 3)

Scope: ONE nullable column `user_custom_foods.weight_unit text` with `CHECK (weight_unit IS NULL OR weight_unit IN ('g','ml'))`, no default, applied as one transaction by MCP `apply_migration` after the founder's go. The review runs on the draft because an applied file is immutable (its ledger hash).

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** `test/sql/custom_food_weight_unit_local.sh:73` (before the fold)
- **claim:** the "lock timeout in effect" check only grepped for the line, so a draft with the `SET LOCAL lock_timeout` moved AFTER the ALTERs passed all 20 checks while the ACCESS EXCLUSIVE statements ran with no timeout.
- **verification:** the seat's mutant (line moved to the end) printed `ALL PASSED`; the other lock mutants (line deleted, `SET` without `LOCAL`, value `'0'`) were red.
- **fix:** the rehearsal now requires that the FIRST non-comment, non-blank line of the draft is the `SET LOCAL lock_timeout = '5s';` line. Re-mutated by the author: the line moved to the end is red (`FAIL the first statement is not the lock_timeout line`).
- **status:** fixed before the go

## Finding 2 - P3 - guard_without_its_mirror
- **file:line:** `test/sql/custom_food_weight_unit_local.sh:51-57` (before the fold)
- **claim:** "applies cleanly to a table with existing rows" never checked that the CHECK is VALIDATED; a `NOT VALID` constraint passed all checks (new writes are still checked). The mutant dropping the NULL arm is EQUIVALENT (SQL lets NULL through a CHECK), as the plan states.
- **fix:** a new check requires `pg_constraint.convalidated` for `user_custom_foods_weight_unit_check`. Re-mutated by the author: `NOT VALID` is red (`FAIL the CHECK is not validated (0)`). The rehearsal now has 21 checks.
- **status:** fixed before the go

## Finding 3 - P3 - blast_radius_mismatch
- **file:line:** `test/sql/custom_food_weight_unit_draft.sql:1`
- **claim:** the Intent line said every create and edit by the app states 'g' or 'ml'; the app's debug-only kill switch `disable_custom_food_unit` makes the writer write no key (the Rollback line names the switch, so the file contradicted itself). No SQL effect, but the file is immutable once applied.
- **fix:** the Intent line now reads "... states 'g' or 'ml' except under its debug-only kill switch ...".
- **status:** fixed before the go

## Finding 4 - P3 - blast_radius_mismatch (live apply, not a defect of the draft)
- **claim:** the rehearsal fixture has no `user_id`, RLS, policies or column privileges, so it cannot show that the `authenticated` role can read and write the new column through PostgREST. Static evidence: the only column-level GRANT in the migrations is on `referral_redemptions` (migration 160); the policies on `user_custom_foods` are row-level own-user with no column restriction; a new column inherits table-level grants.
- **live checks to run (read-only, around the apply):** before: `select attname, attacl from pg_attribute where attrelid='public.user_custom_foods'::regclass and attacl is not null` (expect 0 rows) and the table's `relacl`; `select tgname from pg_trigger where tgrelid='public.user_custom_foods'::regclass and not tgisinternal` (expect only `trg_suppress_redundant_updates`). After: `has_column_privilege('authenticated','public.user_custom_foods','weight_unit','SELECT'|'INSERT'|'UPDATE')`, and one real PostgREST write of `weight_unit` for a QA user so a stale schema cache (PGRST204) shows before the client ships.
- **status:** run as part of the apply (see the diagnose doc tier 3 once applied)

## Checked, clean (evidence from the seat)
- Header: four tags on lines 1-4 in order, the diagnose path exists, the inline rollback is a commented `DROP COLUMN weight_unit;`, file is ASCII, no CR, ends with a newline, Destructive "no" is true.
- Locking: inside `begin; ...; commit;` on PG 17.6 `pg_locks` showed AccessExclusiveLock + ShareUpdateExclusiveLock, the relation's filenode was unchanged (no table rewrite for a nullable column with no default), `convalidated = t`, `lock_timeout` was `5s` inside and `0` after (SET LOCAL scoped). A second application is a no-op (mutants without `IF NOT EXISTS` and without `DROP CONSTRAINT IF EXISTS` were red).
- Interactions: the only trigger on the table is `trg_suppress_redundant_updates` (migration 149:184), the built-in whole-row comparison (rehearsed with it present); no view, function or index references the column; no FK, so no lock on `users`; `check_schema_column_refs.dart` clean.
- Rehearsal: 20 mutants run by the seat; the vacuous ones were findings 1 and 2.

## Founder triage notes
Folded before the go; nothing outstanding for the SQL.

## Tuning entry

- **2026-12-04** - blast-radius platform - 4 findings (3 folded before the go, 1 live-check list), 0 false_alarm; tuning: a rehearsal check that only greps the draft's TEXT proves the line exists, not that it is in effect or in order: mutate the draft by MOVING a guard line, not only by deleting it (the lock timeout moved after the ALTERs passed all 20 checks), and assert `convalidated` for a constraint that must check existing rows.
