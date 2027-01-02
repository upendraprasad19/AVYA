---
bug_id: c8d15e
date: 2027-01-02
batch: payment-record-period
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  The payment record of a deleted account is thrown away too early: eight years after the FIRST purchase of a Google Play plan that renewed, and up to a year before a company may drop it.
concept: account_delete_billing
sot_registry_entry: account_delete_billing
writers:
  - { file: supabase/migrations/242_account_delete_billing.sql, method: "private.keep_payment_record: keep_until from GREATEST(start_date, created_at)", line: 65 }
readers:
  - { file: supabase/migrations/242_account_delete_billing.sql, method_or_widget: "the clean-up of the same function deletes what is past keep_until", line: 68 }
hive_key_prefix: not_applicable (no box is read or written)
hive_key_formula: "not_applicable"
sync_methods: []
restore_methods: []
cloud_table: payment_records_kept
cloud_columns: [keep_until]
contract_test_path: scripts/ci/delete_account_check.py
related_bugs: [9be2d6]
recurrence: >
  Brought in by 9be2d6 the same day. The class "a field read for what its name says": start_date of a Play row is the chain's first purchase on purpose (the referral job keys on it).
ist_handling: "the financial year and the day are India's."
cross_account_guard: "the trigger sees only the deleted row."
provider_invalidations: none.
telemetry_op_types: []
forbidden_patterns_checked: >
  No user id, name or email enters the kept record.
existing_code_checked: >
  The trigger, table, clean-up and rehearsal script of 9be2d6 are reused; no financial-year helper exists in supabase/.
proposed_fix: >
  Count from the last payment (Play: end of the paid period less one period) to the end of its financial year, plus eight years. The app says up to 9 years.
regression_test_planned: >
  scripts/ci/delete_account_check.py (on GitHub, a real database): a web payment and a Play plan that renewed. test/sql/account_delete_billing_local.sh (by hand): ten dates, an absurd end, the columns, the search path.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "PurchaseCopy.deletePaymentRecordKept." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "one function body; rehearsed in a local container with 22 breaks, all noticed." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2027-01-02: payment_records_kept holds 0 rows; 15 subscriptions, one Play row, SANDBOX." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "243 applied live 2027-01-02 18:23 IST; the body read back is that of the file." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "unchanged, and checked by the rehearsal." }
impact_analysis: >
  Nobody: no record is stored yet and the store launch is ahead.
---

# The payment record was kept too short

See the front matter and `docs/plans/payment-record-period.md`.

**Breaks:** 22 of the SQL, each applied alone in a local container: all noticed. With the function of 242 the check on GitHub's database reads 2032-04-01 and 2031-05-01 and is red. Five of the draft check in `restore_bundle_one_statement_test.dart`, all noticed.
