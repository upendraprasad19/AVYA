---
reviewed_at: 2026-12-15
staged_against: oi184-oi78-revoke-grants
blast_radius: catastrophic
lens_set: [L1, L14, L22, L35]
seats: "L1 and L22 Sonnet (live read-only SELECTs allowed); L14 and L35 Haiku (repo only, no database); consolidation by the session's author, who also set no verdict"
findings_count: 1
verdict: accepted
verdict_note: accepted by the founder 2026-12-15 ("accepted"). Lower assurance than the skill's Opus default: two Haiku seats on the mechanical lenses (founder chose the mixed setup, 2026-12-15). The catastrophic rating comes from the words SECURITY DEFINER in a header comment of migration 211 (content rule), not from the file's statements.
---

# Hermes cross-lens review — OI-184 + OI-78 grant revoke (migration 211)

Migration 211 is applied to prod (version 20261215065050; live verify 102 violations -> 0). Four fresh, context-blind seats reviewed `git diff origin/main...HEAD` (head `9f3593682`). L22 and L35 are written for column and payload changes; this migration changes no column, so their charters were applied to PRIVILEGES (every callsite's role versus the privilege it needs; older app builds and the rollback). Every finding below was re-read by the consolidator against the file named before it was written down.

## Finding 1 — REAL (found independently by L1 and L22) — a live test the migration breaks
- **file:line:** `test/edge_functions/pgvector_test.dart:125, 193, 233` (T20, T22, T23).
- **quote:** `final results = await client.rpc('match_memories', params: {` ... `catch (e) { if (e.toString().contains('function') || e.toString().contains('does not exist')) { markTestSkipped('match_memories RPC not deployed'); }`.
- **claim:** `client` is signed in with `signInWithPassword`, so the role is `authenticated`, which lost EXECUTE on `match_memories`. The refusal message `permission denied for function match_memories` contains the word "function", so all three tests would take the skip branch and assert nothing. CI's `supabase-tests` job runs `test/edge_functions/` live against prod, so this would have read green. Production paths are not affected (the only production caller of the function is `ai-proxy` on a service-role client).
- **why four reviews and the apply seat missed it:** every earlier pass searched `lib/` and `supabase/functions/` for callers; this caller is a test that runs as a user.
- **precedent:** diagnose `3b7e1c` (these are live integration tests); `feedback_test_passes_for_wrong_reason_check_observability.md`; `usage_counters_rls_denies_client_test.dart` already asserts the explicit-denial shape.
- **status:** fixed in this batch. T20 now asserts SQLSTATE 42501 with the message `permission denied for function`, with no swallowing catch. The retrieval semantics (identical vector matches, orthogonal vector does not, an empty user is empty, each user sees only their own rows) moved to `test/sql/match_memories_semantics_local.sh`, which runs the real function body from migration 20260331000001 and the `match_memories` statements parsed out of migration 211 (8 cases, ALL PASSED; 3 mutants red on behavioural assertions: authenticated left out of the revoke, PUBLIC-only revoke, GRANT to the wrong role). `revoke_client_grants_oi184_oi78_pin_test.dart` pins the repair (restoring the swallowing catch reddens 2 tests). The live test was not run (no test credentials in this session); `dart analyze` is clean apart from a pre-existing `anonKey` deprecation info on a line this batch did not touch.

## Seat conclusions with no finding
- **L1 (Sonnet), writer/reader drift:** every `lib/` reference to the six tables is `.from('subscriptions').select()` as authenticated (kept). The three SECURITY INVOKER cap triggers read `subscriptions` as the caller (kept) and already could not call `consume_quota` (migration 130). No view references the tables; none is in a realtime publication; all five cron jobs touching the objects run as `postgres`; the only Edge Function using the anon key (`promote-community-item`) uses it for `auth.getUser` only.
- **L22 (Sonnet), privilege-vs-callsite parity:** `cron_call_log` / `admin_metrics_daily` inserts come from service-role Edge Functions and from cron as `postgres`; service_role keeps `rwU` on both sequences. All upserts and `ON CONFLICT` writes run as service_role or SECURITY DEFINER. Live ACLs match the stated post-state.
- **L14 (Haiku), ON CONFLICT arbiter:** about 90 product-code upsert sites enumerated; none runs as anon or authenticated against the six tables. One PARTIAL, the `consume_quota` trigger chain (`128:97`), is closed by migration 130 and unchanged by 211 (client writers use channels the triggers return early on).
- **L35 (Haiku), reversibility / forward-compat:** no past `lib/` commit called these tables or functions as a client, and none wrote to `subscriptions` or `promo_code_uses`, so no older app build is broken. Rollback signatures match the CREATE sites. No migration numbered above 211 re-grants or recreates the four functions.

## Notes the consolidator carries (not defects of 211)
- **Rollback asymmetry (L35, PARTIAL):** the commented rollback re-grants tables and sequences to `anon, authenticated` but not PUBLIC, while Parts 1-2 revoke `FROM PUBLIC`. Live ACLs showed no PUBLIC entry on any of those tables or sequences before the apply, so the rollback restores the measured pre-state. The applied file is immutable.
- **`supabase/migrations/all_migrations_combined.sql` (L35, PARTIAL):** a stale concatenation that names these objects; replaying it would rerun `046:50-51` and re-open `authenticated` EXECUTE on `morning_alert_pick_quarter`. It is not applied by any path the seats found. The class "future objects are open by default" is OI-690.
- **Header caller list:** the immutable header of 211 lists production callers only. This report and the diagnose doc `c4d9e1` carry the correction (the live test caller).

## Triage notes
Founder: accepted 2026-12-15. Finding 1 (pgvector_test caller) was fixed in this batch before triage; the two PARTIAL notes (rollback omits PUBLIC; stale all_migrations_combined.sql) are documentation notes, no action in this unit (OI-690 covers the default-privilege class).

## Tuning entry
- **2026-12-15** - blast-radius catastrophic - 1 finding (found twice); 0 false_alarm; tuning: callers of a revoked object must be searched in `test/` and `integration_test/` as well as `lib/` and `supabase/functions/`, and each test hit must be asked what ROLE it signs in as; and a `catch` that matches the word "function" turns a permission refusal into a skip.
