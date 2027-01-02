---
reviewed_at: 2026-12-06T08:00:06+05:30
staged_against: ml-food-share-part2, the migration draft test/sql/food_database_weight_unit_draft.sql and its rehearsal test/sql/food_database_weight_unit_local.sh (before the founder's go to apply)
blast_radius: platform
reviewer: four fresh-context Sonnet seats over two rounds of the plan review (A and D: SQL and live truth, SELECT-only against dedsavbjuwgarrhphgnl; B and C: consumers, process and the gates), none ran the harness or any write
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, test_passes_for_wrong_reason]
findings_count: 11
verdict: accepted
verdict_note: no P0, no P1; eleven distinct findings (several reported by two or three seats), nine folded before the go, two accepted with reasons; no false alarm; the applied file is immutable, so everything that could change the file was settled before the go
---

# Code Review (B-pass) - the food_database.weight_unit migration draft (programme step 6e part 2a, OI-590)

Scope: ONE nullable column `food_database.weight_unit text` with `CHECK (weight_unit IS NULL OR weight_unit IN ('g','ml'))`, no default, a column comment, and one `UPDATE` marking the 145 library drinks of the app asset as `ml` behind a guard that aborts the whole transaction unless exactly 145 rows change; applied as one transaction by MCP `apply_migration` after the founder's go. The review runs on the draft because an applied file is immutable (`supabase/migrations/CLAUDE.md`). Every seat's claim was checked by the author against the file, the asset or a live SELECT before anything changed.

## Finding 1 - P2 - writer_reader_drift (seat A, seat B)
- **file:line:** `test/sql/food_database_weight_unit_local.sh:18`
- **claim:** the default `F` named a numbered file that is not the draft (and would rehearse another migration once a different 201 existed).
- **status:** fixed (the default is the draft; the plan says the post-mint run names the numbered file and the apply commit repoints it).

## Finding 2 - P2 - guard_without_its_mirror (seat A, seat D)
- **file:line:** the draft's `DO` block (`GET DIAGNOSTICS n = ROW_COUNT; IF n <> 145`)
- **claim:** the guard proves how many rows changed, not which: one correct id swapped for another live non-ml id still gives 145.
- **verification:** true by construction. The file is applied verbatim (`cmp`), so the ids cannot differ at apply time; the set is proven by the harness (ids derived independently by python uuid v5, set equality both ways) and by four seats that each derived the 145 ids from the asset and compared both ways, and read the names live (md5 of the sorted `id|name` pairs equal on both sides).
- **status:** accepted. An identity digest inside the file would also abort the apply after any live rename of one of the 145 rows and any later re-run; the guard's job is a live table that differs from the one read here, which the count catches.

## Finding 3 - P2 - doc drift in a header tag (seat A, seat B)
- **file:line:** the draft's `Linked diagnose-doc: n/a`
- **claim:** `n/a` is valid only for infra hygiene (`supabase/migrations/CLAUDE.md`), and the siblings 200 and 201 link a diagnose doc.
- **status:** fixed (`e6b1f4`, the part 1 doc of the same OI; its own validator failed on HEAD because it cited a draft file PR 440 deleted: repointed to the migration, it validates).

## Finding 4 - P3 - rollback header (seat A)
- **claim:** "no database object depends on the column" is true only until part 2b ships (promote-community-item and suggestMeal will name it).
- **status:** fixed (the header says to roll 2b back before the DROP).

## Finding 5 - P3 - plan facts (seat A)
- **claim:** the md5 of the plan did not reproduce with the seat's recipe; the case count was wrong.
- **verification:** both digests recomputed (newline-joined: `66f6bef0bf67d182feee63009305ef2c`; comma-joined in C order: `69c0ed07dd25aff71c5c7ddfefed156d`), the count read from the harness.
- **status:** fixed (both recipes stated; the case count follows the harness).

## Finding 6 - P2 - test_passes_for_wrong_reason (seat A, seat D)
- **file:line:** the harness fixture and its "no other column changed" md5
- **claim:** the fixture modelled 8 of the table's 20 columns, so a mutant such as `SET weight_unit = 'ml', is_veg = false` passed every case; the live indexes, the two FK referrers (`nutrition_log_items`, `food_corrections`) and the `source` default were absent; the comment text was not asserted.
- **verification:** the fixture now has the live 20 columns, both indexes, both referrers and the default, and compares `md5` of `to_jsonb(row) - 'weight_unit'`; mutants `M9` (`is_veg`) and `M10` (comment text) were added and both go red.
- **status:** fixed

## Finding 7 - P2 - test_passes_for_wrong_reason (seat D)
- **file:line:** the "a missing ml row aborts" case
- **claim:** it printed PASS for ANY failure (a syntax error, a permission error, a lock timeout), not for the guard.
- **status:** fixed (it requires the guard's own message `expected 145 ml rows, updated 144`).

## Finding 8 - P3 - lock-timeout case (seat A, seat C, seat D)
- **claim:** the lock timeout was checked only as text (and as the first statement); the in-effect case that replaced it started its lock holder with a fixed `sleep 2`.
- **status:** fixed (a second session holds ACCESS EXCLUSIVE, the harness polls `pg_locks` until it does, the migration must give up with `lock timeout` within 8 s and leave no column, then succeed once released; mutant `M5` (no lock timeout) now reddens four cases, including the effect).

## Finding 9 - P3 - atomicity path (seat D)
- **claim:** atomicity is proven under `psql -1`, not under the MCP path.
- **verification:** one `execute_sql` request is one transaction (a `set_config(..., true)` held across two statements returned its value), and the draft is re-runnable (`IF NOT EXISTS`, `DROP ... IF EXISTS`, the same 145 rows), so even a non-atomic abort would leave only a harmless column and CHECK. `apply_migration` itself is a write tool and was not run by a reviewer; migration 200 used the same pattern.
- **status:** accepted

## Finding 10 - P3 - header wording (seat C, seat D)
- **claim:** the numbered file would carry "DRAFT until the founder's go" (it is a byte copy); `Destructive?: no` for a 145-row UPDATE needs its reason stated.
- **status:** fixed

## Finding 11 - P2 - a false premise in four documents (seat B, confirmed by seat C)
- **claim:** the plan, OI-590, the part 1 closure ledger and the part 1 diagnose doc said code naming the column keeps `Supabase Integration Tests` red, so none of part 2 could be committed.
- **verification:** `.github/workflows/test.yml:654-744` runs `test/supabase/` and `test/edge_functions/` against the deployed backend; a search of both directories for promote, suggestMeal and food_database finds nothing; `scripts/check_schema_column_refs.dart` skips `select(cols)` with a constant and checks only the first line of an `insert({` map.
- **status:** fixed (the branch is one, migration first and code after; seven copies of the claim corrected, including the CI-order rule in `supabase/migrations/CLAUDE.md` and `docs/architecture/hooks.md` and the merged part 1 record; one comment in `.github/workflows/test.yml` is left alone because the VPS token has no `workflow` scope).

## Checked and clean
- The 145 ids equal the asset's ml ids both ways, are distinct, all exist live with the asset's names, and no live row outside them matches an asset ml row under another id.
- Live: 1431 rows, no `weight_unit` column, one constraint (the pkey), three indexes, RLS on with the one `food_database_public_read` policy, table grants `arwdDxtm` and no column ACLs, no views, functions, publications or cron jobs naming the table, four internal RI triggers from the two FK referrers (a key-unchanged UPDATE queues no RI check), an event trigger reloads the PostgREST schema cache.
- Locking: `ADD COLUMN` nullable without a default is catalog-only, the `CHECK` scan covers 1431 rows, `SET LOCAL lock_timeout` is the first statement.
- Idempotency and the inline rollback (`DROP COLUMN` takes the CHECK with it); the seed script's upsert does not name the column (it neither sets nor clears it).
- The gates a migration commit must satisfy (ledger Gate 39, Gate 14, schema column refs, Gate 42, migration number reservation, plan-review record at platform tier) were read or run read-only by seat C and are named in the plan's section 3.
- Aside, not a finding of this change: anon and authenticated hold table-level `TRUNCATE` on `food_database` (the Supabase platform default: 47 of the 57 public tables carry it; `docs/audit/open_issues.md` already records the raw table grants, lines 2555 and 2613; PostgREST does not expose `TRUNCATE`).

## Founder triage notes
Folded before the go; nothing outstanding for the SQL. The founder's go for the live apply is asked after the CI leg of `land_pr.sh --ci-only` on this branch, with the exact effect and the rollback.

## Tuning entry

- **2026-12-06** - blast-radius platform - 11 findings (9 folded before the go, 2 accepted with reasons), 0 false_alarm; tuning: a rehearsal fixture built from a SUBSET of the live columns cannot see an UPDATE that touches another column (build it from the live column list and compare `to_jsonb(row)` minus the new column; mutate the UPDATE to set a second column), and a case that asserts "it fails" must assert the message of the guard it names, or any other failure passes it.
