# OI-606: remove `coach_memory.plateau_risk_score`

Founder go: chat 2026-12-19 ("Yeah, let's do it"), after being told the old park reason ("store builds parse the field") does not hold pre-launch. The go covers the schema change and its live apply once reviewed and rehearsed. Execution mode: **inline** (one session, one worktree per PR).

## Why

`plateau_risk_score` was flat body weight plus calories over target, not the app's lift plateau. Since OI-538 Landing 4d-i (migration 197, diagnose 65d0a1) the server writes NULL and both readers strip it. It is a dead column with three pieces of code that exist only to keep it out of the coach's prompt. OI-606's Done-when: remove the column, the field and the strip together.

## Inventory (read 2026-12-19, live and tree)

Live (`dedsavbjuwgarrhphgnl`, read-only SELECTs):
- `public.coach_memory.plateau_risk_score real NULL`, CHECK `coach_memory_plateau_risk_score_check` (0..1); **0 rows hold a value**; no index, view, trigger or policy names it; no function BODY names it.
- `public.compute_coach_signals_for_user(p_user_id uuid)` RETURNS TABLE(`dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real`), `SECURITY DEFINER`, `search_path=public`, ACL `{postgres=X/postgres, service_role=X/postgres}`; both `return query` lines return `null::real` as the second column.

Writers:
- `supabase/functions/compute-coach-signals/index.ts:78` (`upsertCoachMemory` with `plateau_risk_score: r.plateau_risk_score`, always NULL), its RPC read `:121-150`.
- No app writer: `lib/core/services/sync/sync_coach.dart:333` upserts named keys only (`putIfPresent` list, `coach_notes`), never this one.

Readers:
- `supabase/functions/_shared/coach_memory.ts`: the `CoachMemory` type (`:28`) and `renderCoachMemoryBlock`'s strip (`:107`, `{ ...stored, plateau_risk_score: null }`); `fetchCoachMemory` is `select("*")`.
- `daily-snapshot` returns the `select *` row as `coach_memory`; the app mirrors it into Hive (`sync_service.dart:1538-1559`) and parses it in `lib/features/ai_coach/models/coach_memory.dart:27,60,93,131,177`.
- `lib/features/ai_coach/services/ai_snapshot_builder.dart:1100-1110` `coachMemoryForContext` removes the key before the coach sees it.
- `restore-user-snapshot/restore_reads.ts:114` and `sync_coach.dart:931` read a fixed 10-column list without it.
- `plateau-alert/index.ts:5` (comment) and `plateau-alert/index_test.ts:567` (a ban: the file must not name it; stays valid).

## Change

### PR 1: code (branch `oi606-drop-plateau-score`)

1. `compute-coach-signals/index.ts`: `computeSignalsForUser` returns `{ dropout_risk_score, pro_upgrade_probability }`; the upsert no longer names the field; header comment updated. It reads two named fields from the RPC row, so it works with the old three-column function and the new two-column one (order-safe).
2. `_shared/coach_memory.ts`: remove the field from `CoachMemory`; `renderCoachMemoryBlock` uses `stored` directly (the render names fields one by one: `preferred_name`, `communication_style`, `depth_preference`, `motivation_style`, `dropout_risk_score`, `injuries`, `last_proactive_type`, ...; a stray key on the object is never printed).
3. `_shared/coach_memory_render_test.ts` (every site: `:28` the fixture key, `:43`, `:86`, `:95`, `:102`, `:107`, and the source pin `:122` of the exact strip line, which is removed and replaced by nothing that names the string): the plateau cases become one case: a stored row object that still carries `plateau_risk_score` (cast, as an old row or an old bundle would) renders no `plateau` text and the same block as without the key, for the scores 0, 0.5, 0.9, 1 (the object is built as `{ ...row, plateau_risk_score: x } as unknown as CoachMemory`). Whole-tree `deno check --node-modules-dir=none` including tests.
4. App `coach_memory.dart`: remove `plateauRiskScore` (constructor, field, `toJson`, `fromJson`, the merge). `fromJson` of a map that still holds the key ignores it (a device's Hive copy, or a `daily-snapshot` answer during the deploy window).
5. App `ai_snapshot_builder.dart` `coachMemoryForContext`: `return mem.toJson();` (the remove is now a no-op: `toJson` cannot emit the key); comment rewritten.
6. Tests: `test/ai_coach/coach_memory_context_no_plateau_test.dart` (`:15` constructor argument, `:22`, `:29` the `toJson()['plateau_risk_score'] == 0.8` assertion: all rewritten) asserts `CoachMemory.fromJson({..., 'plateau_risk_score': 0.8}).toJson()` lacks the key and `coachMemoryForContext` lacks it; `coach_extraction_locked_fields_writer_to_reader_test.dart:248-262` replaces the old literal pin (`:256`) with the literal `return mem.toJson();` and a count of `.remove(` equal to 0 (still "no hand-picked field list"); `snapshot_compaction_test.dart:66` fixture key removed (it is an inert map key in a size fixture; checked that no assertion reads it).
7. The migration as a DRAFT `test/sql/drop_plateau_risk_score_draft.sql` (never under `supabase/migrations/` until applied), rehearsal `test/sql/drop_plateau_risk_score_local.sh`, pin `test/contracts/drop_plateau_risk_score_draft_pin_test.dart`.
Mutation proof (rule 21): re-add the key to `toJson` (the context test and the locked-fields pin must redden); put the stray key back into the render output (the render test must redden).
8. Registry/docs: `docs/architecture/coach-one-rule.md` row `fn:compute-coach-signals | plateau_risk_score ... | OI-606` removed (the function's other row stays `own:`); `docs/sot_registry.yaml` cites (lines ~20555, ~20651, ~21206) reworded; `lib/features/ai_coach/CLAUDE.md:39`, `docs/architecture/ai.md:84`, `docs/operations/CRON_REGISTRY.md:27` (then run `scripts/check_cron_registry.dart`), the `ai_snapshot_builder.dart:1102` comment. Frozen history is not edited: migrations 028 and 197, old diagnose docs, `backups/edge_function_payloads/*`, `coach_signals_no_plateau_migration_test.dart` and `test/sql/coach_signals_no_plateau_local*` (they read 197's own file and stay valid). PR 1 carries NO `closes-oi:` trailer (the OI closes in the records PR).

### The migration (draft until reviewed)

```
-- header: Intent / Destructive?: yes (drops a column that holds no value; guarded) / Rollback strategy: inline / Linked diagnose-doc: n/a (OI-606)
SET LOCAL lock_timeout = '5s';
LOCK TABLE public.coach_memory IN ACCESS EXCLUSIVE MODE;   -- DROP COLUMN needs it anyway; taking it first avoids a lock upgrade (r2 F1); a lock_timeout is a clean rollback, retry later
DO: RAISE unless md5(prosrc) of the live function = '5a4599c625fbd8d7d7be6354d38404af' (inside the transaction, migrations CLAUDE.md SECURITY DEFINER rule; r2 F2)
DO: RAISE if any coach_memory.plateau_risk_score IS NOT NULL (no value may be lost).
DROP FUNCTION public.compute_coach_signals_for_user(uuid);
CREATE FUNCTION public.compute_coach_signals_for_user(p_user_id uuid)
  RETURNS TABLE(dropout_risk_score real, pro_upgrade_probability real)
  LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
  AS <the live body byte for byte, except the two `return query` lines lose `null::real,`>;
REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM PUBLIC, anon, authenticated;   -- REQUIRED: pg_default_acl for postgres (and supabase_admin) in public grants EXECUTE to anon, authenticated, service_role on every new function (read live 2026-12-19)
GRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO service_role;
ALTER TABLE public.coach_memory DROP COLUMN plateau_risk_score;   -- drops the CHECK with it
DO: assert the column is gone, the CHECK `coach_memory_plateau_risk_score_check` is gone, `pg_get_function_result` is exactly `TABLE(dropout_risk_score real, pro_upgrade_probability real)`, `proargnames[2:3]` are the two names, `prosecdef` true, `proconfig` `{search_path=public}`, the result type is the two columns, the ACL is exactly postgres + service_role EXECUTE, and has_function_privilege('anon' | 'authenticated', ..., 'EXECUTE') is false (as 197 does).
NOTIFY pgrst, 'reload schema';   -- harmless; Supabase's DDL trigger also reloads (r2 F3)
-- The file is sent by MCP apply_migration as ONE statement string (implicit transaction), as 197 was; the rehearsal runs it the same way (psql -c "$(cat file)").
-- Rollback (inline): ADD COLUMN plateau_risk_score real CHECK (0..1); DROP FUNCTION; CREATE the three-column function (197's body) with the same REVOKE/GRANT.
```

The draft records the live `prosrc` md5 `5a4599c625fbd8d7d7be6354d38404af` (length 3653, read 2026-12-19) and the apply step re-reads it live first (a different md5 stops the apply). The body is taken from the LIVE `pg_get_functiondef` (the last `CREATE OR REPLACE` wins; migration 197 is its source), and the pin test compares the draft's body with 197's body, the two `return query` lines aside.

Rehearsal (`test/sql/drop_plateau_risk_score_local.sh`, the docker pattern of `test/sql/coach_signals_no_plateau_local.sh`, which replicates Supabase's `ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ... ON FUNCTIONS TO anon, authenticated, service_role`; a case proves a function created there DOES get anon EXECUTE, and the REVOKE-deleted mutant must redden the ACL case): apply 197's state, then the draft; cases: the column and its CHECK are gone; the function returns two columns with the same values as the old function for the same fixture users (dropout and upgrade unchanged); ACL exact (anon/authenticated cannot execute); a row holding a value aborts the whole migration and changes nothing; the inline rollback restores the column, the CHECK and the three-column function; the old EF read shape (`data[0].dropout_risk_score`, `.pro_upgrade_probability`) works against both. Fixture and method (r2 F4): reuse `test/sql/coach_signals_no_plateau_local_cases.sql` / `_clock_cases.sql` users (missing user: `0,null,0` becomes `0,0`; nonzero dropout; each upgrade gate branch; a paid subscription; a future-dated weigh-in; no activity); capture the OLD function's output for every fixture user into a temp table, run the file, compare per user and column with `IS NOT DISTINCT FROM`, all in ONE session so the IST day cannot roll. Mutants that must redden: the REVOKE deleted (ACL case), the two columns swapped in a `return query`, the value guard deleted (value-holding case), the md5 guard given a wrong md5 (must abort), the DROP COLUMN deleted (column-gone case). The rollback round-trip also asserts the restored function's `proacl`, `prosecdef`, `proconfig` equal the start and its `md5(prosrc)` equals the recorded md5.

### Live order (founder go given; §4.3 per-action go covered by the 12-19 message)

1. Merge PR 1 (CI green, B-pass accepted, hermes accepted, this record).
2. Deploy `compute-coach-signals` from main. Gate for step 3: the live version (`get_edge_function`) is the one this deploy returned; never apply while an older bundle (which sends the key and would fail every user's upsert after the drop) is live.
   Deploy (the only function whose behaviour changes: it stops sending the key). Other importers of `_shared/coach_memory.ts` (ai-proxy, daily-snapshot, morning-alert, re-engagement, protein-gap-alert, pr-detection, workout-window-closing and the `proactive_dedup` users) are NOT redeployed: their live bundle keeps the old strip, which sets a key that is never present and changes no output; each picks up the new file at its next deploy. Evidence that no other function writes the key (round 1, every `upsertCoachMemory` caller): `daily-snapshot/index.ts:396` (`last_extraction_at`), `:567`, `:623` (`mergeCoachMemoryFields`, named keys), `_shared/proactive_dedup.ts:93` (`last_proactive_type`); the app `sync_coach.dart:333` named keys; no caller spreads a fetched row back. Verified after step 3 by the nightly run (02:30 IST): `cron_call_log` success, and the function's own `processed` / `failed` counts (`failed` = 0).
3. Apply the migration (mint the number, copy the draft byte for byte, rehearse on the copied file, apply outside 02:25 to 03:00 IST, the nightly job's window). Right after: live read of `information_schema.columns`, `pg_get_function_result`, `proacl`; `select * from compute_coach_signals_for_user(<a test account>)` as service_role returns two columns; invoke `compute-coach-signals` once (cron secret) and read `failed = 0` in its response (r2 F3). The records PR waits for this check, not for the nightly run.
4. Records PR, ONE commit: the migration file, its `backups/applied_migrations.json` entry (Gate 39 hash), `backups/live_schema_columns.json` regenerated (same commit as the column-changing migration, §7), pin test and rehearsal re-pointed, OI-606 moved to `closed_issues.md` (`closes-oi: OI-606`), and the two stale closure entries flipped to `closed_in_commit` with verification: `docs/audit/coach-parity-close.closure.yaml` G-OI-606 and `docs/audit/coach-parity-l4f.closure.yaml` OI-606 (both say `upstream_blocked: store builds parse the field`).

Why this order: a deployed function that still sends `plateau_risk_score` would fail its upsert (PostgREST rejects an unknown column) once the column is gone; deploying first makes the drop safe. The app needs no order: it never sends the key and ignores it when it arrives.

Between steps 2 and 3, the old function still returns three columns; the new EF reads two of them by name. After step 3 the old EF bundle is gone. An old APK on a test phone parses a missing key as null (no crash).

## Tier and reviews

Catastrophic by content (`SECURITY DEFINER` in the migration). The apply commit (records PR) needs its OWN staged review (migrations CLAUDE.md: a draft reviewed under `test/sql/` still needs one at its apply commit). Record `docs/plan-reviews/oi606-drop-plateau-score.md`: `blast_radius: catastrophic`, `review_rounds: 2`, `ground_truth_verified: true`, `verdict: converged`, `bpass: accepted` + `bpass_review:`, `hermes: accepted` + `hermes_report:`; it records the deployed `compute-coach-signals` version and that the founder's 2026-12-19 go covers the live apply. Diagnose-free (no bug), but the mutation list of rule 21 goes into the record. Plan reviewed twice (context-blind, live-verified), B-pass, hermes pass (lenses L1, L14, L21, L22, L23, L35), full local suite before the catastrophic commit per §4.12.8, plan-review record with `hermes: accepted`.

## Rollback

Code: revert PR 1 and redeploy `compute-coach-signals` from the previous main (payload archived by the deploy). Schema: the inline rollback (no data to restore: every value was NULL).

## Review log

- Round 1 (2026-12-19, context-blind, live-verified): 3 P1 (default ACL must be rehearsed and its REVOKE mutant-proven; the render-test and Dart-test site lists were incomplete), 4 P2 (stale closure ledgers; ledger + schema snapshot in the same commit; lock before the guard; caller evidence and the version gate for the deploy order), 2 P3 (doc list, live md5). All folded above. `pg_default_acl` re-read by me: postgres and supabase_admin both grant EXECUTE on new public functions to anon and authenticated.
- Round 2 (2026-12-19, context-blind, live-verified): VERDICT converged, no P0/P1. Folded: ACCESS EXCLUSIVE lock from the start; md5 guard inside the transaction; immediate post-apply checks and a one-off invoke; a defined rehearsal fixture, one-session capture/compare and five mutants; record fields and the apply-commit review; `docs/architecture/ai.md:84` also says the render nulls the field (reworded too); `docs/audit/l4d1-coach-signals.closure.yaml` HB-F3 is history and stays (it cites the test file by name, which keeps its name); a type-level note: after the type loses the field only a cast can read it, accepted (the key never exists after the drop).
