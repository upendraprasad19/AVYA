---
reviewed_at: 2026-12-15T13:10:00+05:30
staged_against: 42ced82268b0
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill (independent fresh seat; the author wrote only the statuses below)
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 3
verdict: accepted
verdict_note: accepted by the founder 2026-12-15. The gate rated this catastrophic only because the migration's header comment (line 7) contains the words SECURITY DEFINER; the file has no CREATE or ALTER statement of any kind. Substantive B-pass of the draft: docs/reviews/04471d3cd903-review.md (founder-accepted 2026-12-15).
---

# Code Review — 42ced82268b0 (apply commit, migration 211)

Independent seat, read-only plus the local docker harness. Hash note: the first seat ran on staged hash bfe6ea4c0320; the three fixes below changed the staged diff, so this file carries the final hash.

## Finding 1 — P2 — asserted_fixture_value
- **file:** docs/diagnoses/2026-12-15-revoke-client-grants-oi184-oi78-c4d9e1.md (mutation_proof), backups/applied_migrations.json entry 211
- **claim:** both said the harness has 33 cases; `bash test/sql/revoke_client_grants_oi184_oi78_local.sh | grep -c '^ok'` returns 31.
- **verification:** the command above, re-run by the author after the fix: 31, ALL PASSED.
- **status:** fixed — both now say 31. The diagnose doc also explains 106 (fixture) vs 102 (prod): the fixture strips service_role's default EXECUTE, adding 4 MISSING rows.

## Finding 2 — P2 — writer_reader_drift (stale references)
- **file:** test/contracts/revoke_client_grants_oi184_oi78_pin_test.dart:1,9; test/sql/revoke_client_grants_oi184_oi78_local.sh:10; the diagnose doc scope fields and its "until the apply go" note
- **claim:** they still named the deleted `test/sql/..._draft.sql`; the pin test and harness worked only through their fallback.
- **status:** fixed — fallbacks removed (the harness and pin test now read the migration path only), doc scopes repointed, the stale note replaced by the md5 statement below.

## Finding 3 — P2 — missing_input (draft identity)
- **claim:** the reviewed draft's blob could not be found (`git fsck --lost-found`: 452 dangling blobs, none matching), so draft == committed migration was not proven by this seat.
- **status:** resolved by a stronger proof than the draft comparison: the committed file IS the applied SQL. `md5sum supabase/migrations/211_*.sql` = `1e45d346f1a10f16248d60ee0a722198`, and `select md5(array_to_string(statements, E'\n')) from supabase_migrations.schema_migrations where name='revoke_client_grants_oi184_oi78'` (version 20261215065050, one statement) returns the same value (read-only query by the author after the apply). Draft == file at copy time rests on `cmp` printed in the author's session and is not independently reproducible; the harness and pin test pass on the committed file.

## Checks run by the seat (all passed)
Content: no non-comment create/alter/drop/security definer/policy/trigger/role; every REVOKE names anon and authenticated; GRANTs are exactly SELECT to authenticated on subscriptions and promo_code_uses and EXECUTE to service_role on 4 functions; each function has exactly one CREATE (010:76, 20260331000001:70, 046:16, 128:133; no overload); tables and both sequences exist (cron_call_log BIGSERIAL 068:22, admin_metrics_daily identity 102:23). Ledger: file and staged blob sha256 equal the entry's hash `cbc8fa57…`; ledger diff is 9 added lines, 0 removed, valid JSON. Board: closed_issues.md +131/-0; open_issues.md removes only OI-78 and OI-184 and adds OI-690. Harness ALL PASSED; pin test 7 of 7. Seat mutation (match_memories revoke omits authenticated) went red on 2 assertions.
Not verified by the seat (database access banned): schema_migrations version, covered by the author's query above.

## Founder triage notes
Founder: accepted 2026-12-15; merge approved.

## Tuning entry
- **2026-12-15** - blast-radius catastrophic - 3 findings; 0 false_alarm; tuning: none (a catastrophic rating came from the words SECURITY DEFINER inside a comment: the content rule keys on text, not on a CREATE FUNCTION; noted for the gate, no lens change).
