---
bug_id: c4d9e1
date: 2026-12-15
batch: oi184-oi78-revoke-grants (founder 2026-12-15, "OI-184 and OI-78 as one security unit", then "proceed")
status: fixed
tier: full
blast_radius: platform
related_bugs: [f2c8d5, a9d3f1]
recurrence: "Recurrence of the function-EXECUTE / table-privilege default-ACL class: a9d3f1 (2026-07-13, three founder_metrics functions, migrations 090/091/103), e4a1b7 (migration 123), f2c8d5 (migration 130, consume_quota). The same trap each time: the grant lives in no migration (Supabase's platform default ACLs give anon and authenticated direct grants), so REVOKE FROM PUBLIC alone is a no-op and only a live check sees it. This batch measures it on tables, sequences and four more functions, and proves the PUBLIC-only form fails (mutant m1)."
symptom: |
  Live read-only measurement on dedsavbjuwgarrhphgnl, 2026-12-15, differs from both OIs. (1) Six tables, not four, give anon AND authenticated all seven privileges (SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER): the four RLS-on zero-policy tables of OI-184 (usage_counters, account_deletion_log, admin_metrics_daily, cron_call_log) plus subscriptions and promo_code_uses. RLS is the only thing stopping row access, and TRUNCATE ignores RLS. (2) Four plain-SQL functions are EXECUTE-able by anon and authenticated: the three of OI-78 (get_users_with_message_count, match_memories, morning_alert_pick_quarter) plus cleanup_usage_counters(), which OI-78 does not list and which deletes repo-wide. (3) Found by plan review round 1: the two serial sequences behind the tables (cron_call_log_id_seq, admin_metrics_daily_id_seq) give anon and authenticated rwU, so nextval/setval is open and RLS does not apply. Nothing is exploitable through the app's own clients today; this is excess privilege that one future policy would turn into a hole.
concept: client_role_grants_on_server_only_objects
sot_registry_entry: not_applicable
writers:
  - { file: supabase/migrations/211_revoke_client_grants_oi184_oi78.sql, method_or_widget: "REVOKE ALL ... FROM PUBLIC, anon, authenticated on 6 tables and 2 sequences; GRANT SELECT back to authenticated on subscriptions and promo_code_uses; REVOKE EXECUTE ... FROM PUBLIC, anon, authenticated + GRANT TO service_role on 4 functions", line: 1 }
readers:
  - { file: lib/core/services/razorpay_service.dart, method_or_widget: "subscription poll: .from('subscriptions').select() as authenticated (keeps SELECT, scoped by policy subscriptions_select_own)", line: 820 }
  - { file: lib/core/services/subscription_service.dart, method_or_widget: "refreshFromSupabase: .from('subscriptions').select() as authenticated", line: 941 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "match_memories via _shared/memory_retrieval.ts on a createClient(SUPABASE_URL, SERVICE_ROLE) client", line: 349 }
  - { file: test/edge_functions/pgvector_test.dart, method_or_widget: "T20 (was T20/T22/T23): a live-project integration test that signed in as a test user and called match_memories as authenticated; found by Hermes seats L1 and L22 AFTER the apply. Repaired in this batch: T20 now asserts the 42501 refusal, T22/T23 semantics moved to test/sql/match_memories_semantics_local.sh", line: 121 }
hive_key_prefix: not_applicable
hive_key_formula: "not_applicable"
sync_methods: []
restore_methods: []
cloud_table: usage_counters, account_deletion_log, admin_metrics_daily, cron_call_log, subscriptions, promo_code_uses
cloud_columns: []
contract_test_path: test/contracts/revoke_client_grants_oi184_oi78_pin_test.dart, test/sql/match_memories_semantics_local.sh
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: subscriptions_select_own and the promo_code_uses own-row policy still scope authenticated reads."
forbidden_patterns_checked:
  - { pattern: "REVOKE ... FROM PUBLIC alone on an object whose anon/authenticated grants are direct", absent: true, scope: "supabase/migrations/211_revoke_client_grants_oi184_oi78.sql" }
  - { pattern: "a bare `vector` type in a function signature (it lives in schema extensions)", absent: true, scope: "supabase/migrations/211_revoke_client_grants_oi184_oi78.sql" }
proposed_fix: |
  One migration, one transaction (BEGIN; SET LOCAL lock_timeout = '5s'; ... COMMIT;, precedent 090 and 209): REVOKE ALL on the 6 tables and the 2 sequences from PUBLIC, anon, authenticated naming the roles; GRANT SELECT back to authenticated on subscriptions and promo_code_uses (the app reads its own subscriptions rows, and the live policy on promo_code_uses is SELECT-own); REVOKE EXECUTE on the 4 functions from PUBLIC, anon, authenticated and GRANT to service_role. match_memories is written with extensions.vector (found by review round 1). It was reviewed as a DRAFT under test/sql/ (Gate 14 and the ledger pairing forbid a file under supabase/migrations/ before its apply), applied with the founder's go, then committed as migration 211 byte for byte: md5 of the file equals md5 of the single statement stored in supabase_migrations.schema_migrations version 20261215065050 (1e45d346f1a10f16248d60ee0a722198).
regression_test_planned: |
  test/sql/revoke_client_grants_oi184_oi78_local.sh (BEHAVIOURAL, throwaway supabase/postgres 17.6.1.084: platform default leaves 106 violations before in the fixture (102 on prod: the fixture also strips service_role's default EXECUTE, which adds 4 MISSING rows), 0 after, apply is idempotent, then as real roles: authenticated reads only its own subscriptions row and the SECURITY INVOKER cap probe still works, INSERT and TRUNCATE on subscriptions are denied, the four zero-policy tables, the sequences and the functions are denied to anon and authenticated, each of the 4 functions runs as service_role and is denied to authenticated; service_role's default EXECUTE is stripped in the fixture so the migration's own GRANT is what restores it; the cron owner still works; live and image are both Postgres 17.6). test/sql/revoke_client_grants_oi184_oi78_live_verify.sql (read-only, run on prod before and after: every row is a violation). test/contracts/revoke_client_grants_oi184_oi78_pin_test.dart (source-grep, PRESENCE only).
mutation_proof: |
  Rule 21, each mutant confirmed applied (diff) and run through the harness (31 cases). m1 REVOKE FROM PUBLIC only on cron_call_log (the classic trap): 3 red, verify 14 violations. m2 the GRANT SELECT on subscriptions removed: 2 red. m3 cleanup_usage_counters revoked from PUBLIC only: red on the verify count. m4 the sequence revoke removed: 3 red (nextval and setval allowed). B-pass additions, each now red on a BEHAVIOURAL assertion as well as the verify count: mb match_memories revoke omits authenticated (2 red, `authenticated: match_memories denied`); mc promo_code_uses SELECT granted to PUBLIC (2 red, `anon: promo_code_uses SELECT denied`); me the GRANT TO service_role removed from get_users_with_message_count (2 red, `service_role: ... runs`; before the B-pass fix this mutant was NOT caught: the fixture left service_role's default EXECUTE in place). Hermes repair (match_memories semantics, test/sql/match_memories_semantics_local.sh, real function body from migration 20260331000001 plus the match_memories statements parsed out of 211; service_role's default EXECUTE stripped so 211's GRANT is what restores it): mutants mm_a (authenticated left out of the revoke) 1 red, mm_b (PUBLIC only) 2 red, mm_c (GRANT to postgres instead of service_role) 6 red, each on a behavioural assertion and none a load error. Pin test: restoring the swallowing catch in pgvector_test.dart reddened 2 of its 9 tests (restored byte for byte, cmp). Pin test: a mutant on a copy reddened 1 of the 4 original tests; the sequence/extensions/transaction tests are covered by harness m4 and the B-pass reading, not mutated separately.
impact_analysis: |
  Production paths: no client path loses a working call (verified by grep of lib/, every Edge Function, live pg_policies, views, publications, cron owners and pg_default_acl; no counter-example in two plan-review rounds, the B-pass, the apply seat and the four Hermes seats). ONE caller was missed by all of them until Hermes: test/edge_functions/pgvector_test.dart T20/T22/T23 called match_memories as the signed-in test user (CI's supabase-tests job runs test/edge_functions/ live against prod). Its catch treated any error containing the word function as 'RPC not deployed', so after the apply those three tests would have gone green-as-skipped asserting nothing (feedback_test_passes_for_wrong_reason_check_observability). The migration header's caller list (production callers only) is immutable and stays incomplete on this point; this doc is where the correction lives. The one behaviour that changes is the error text for a client touching the 4 zero-policy tables: permission denied instead of an empty result. The three SECURITY INVOKER cap triggers keep reading subscriptions as the caller and already could not call consume_quota (migration 130, 153:57-59). CI on PR 532 then caught a SECOND consumer that no review named: test/contracts/progress_photos_pro_insert_rule_test.dart (D3b tripwire) fails any migration newer than the progress-photo PRO rule that issues GRANT/REVOKE on public.subscriptions until it is acknowledged in `_tripwireAllow` with a live re-verification and the file's content hash; migration 211 REVOKEs on subscriptions, so shard 2/4 went red (`211_...sql: [category 4] GRANT/REVOKE on public.subscriptions`). Re-verified live after the apply (policies, trigger trg_progress_photo_pro enabled and SECURITY DEFINER, authenticated SELECT kept, INSERT false) and acknowledged with hash 7cb7a37d93810376; the file passes with 213 tests, and red-to-green on the unchanged migration is the proof the entry is what turns it green. Not covered: a real device run of sign-in, chat, food log and the subscription screen (founder smoke test after the apply).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: verified, evidence: "grep of lib/: only .from('subscriptions').select() (razorpay_service.dart:820,839, subscription_service.dart:941); no reference to the other 5 tables or the 4 functions." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "No Hive key involved." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "Live relacl/attacl of the 6 tables, relacl of 2 sequences, proacl of 4 functions, pg_default_acl, pg_type (vector in schema extensions); all read-only 2026-12-15." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No row is read or changed." }
  - { tier: 5, name: "Migrations applied", status: fixed_in_this_batch, evidence: "Number 211 reserved with mint_migration.sh; apply, ledger entry and hash follow the founder's per-action go." }
  - { tier: 6, name: "Edge Function code vs deploy", status: verified, evidence: "ai-proxy (349), rolling-context (173), morning-alert (548) build service-role clients; no EF forwards a user JWT to these objects (round 2)." }
  - { tier: 7, name: "Cron jobs", status: verified, evidence: "cron.job commands touching these objects run as postgres (owner): db_maintenance_nightly calls cleanup_usage_counters(); unaffected." }
  - { tier: 8, name: "RLS policies", status: verified, evidence: "Zero policies on the 4 tables; subscriptions_select_own; promo_code_uses SELECT-own and no_client_insert; no other table's policy reads these tables." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "Traced the subscription poll and refresh (authenticated SELECT kept) and the ai-proxy memory retrieval (service role)." }
---

# Revoke client-role privileges on server-only tables, sequences and functions (OI-184, OI-78)

Supabase gives `anon` and `authenticated` direct grants on every new `public`
object. RLS blocked row access on six tables, but table, sequence and function
privileges were never narrowed. Migration 211 narrows them, keeping only what
the app uses: `authenticated` SELECT on `subscriptions` and `promo_code_uses`.
Default privileges for FUTURE objects, and three more sequences, are OI-690.
