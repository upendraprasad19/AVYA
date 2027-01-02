---
bug_id: d4b7e2
date: 2027-01-02
batch: delete-cancels-subscription
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  An account is deleted and the user is told so, while its Google Play subscription can go on billing: one failed cancel was only alerted, and a purchase our table did not know yet was neither cancelled nor alerted.
concept: account_delete_billing
sot_registry_entry: account_delete_billing
writers:
  - { file: supabase/functions/_shared/revenuecat_mirror.ts, method: "upsertPlayRow: the only writer of a Play row; it follows a webhook, so it can be later than the deletion", line: 318 }
readers:
  - { file: supabase/functions/delete-account/index.ts, method_or_widget: "section 4b read our table for what to cancel; now section 4 asks RevenueCat", line: 235 }
hive_key_prefix: not_applicable (no box is read or written)
hive_key_formula: "not_applicable"
sync_methods: []
restore_methods: []
cloud_table: billing_stop_jobs
cloud_columns: [user_id, razorpay_subscription_ids, play, play_txn, reason, attempts, created_at, last_tried_at]
contract_test_path: supabase/functions/delete-account/index_test.ts
related_bugs: [a2c8e6, c753b1, c752d4, b4e2a9]
recurrence: >
  The class "a reader of our copy acts for the store". a2c8e6 made the cancel non-fatal for a reason that stays: no outage may block an erasure. The fix keeps that by asking the user instead of deciding for them.
ist_handling: "payment_records_kept.keep_until is a day in India (the trigger of the migration)."
cross_account_guard: "the id comes from the caller's checked token; on_behalf_of is read only with the service key, compared in constant time."
provider_invalidations: none.
telemetry_op_types: [delete_account_failed]
forbidden_patterns_checked: >
  No body, key or user id in a log of stop_billing.ts; the alert names the user only in context_json, which is not sent on.
existing_code_checked: >
  docs/plans/delete-cancels-subscription.md section 4: fetchRevenueCatCustomer, isEnvExactlyTrue, timingSafeEqual, isUuid, showWardDialog, playManageOpenerProvider, token_path.js and the hourly revenuecat-reconcile are reused; revenuecat_leg.ts is replaced.
proposed_fix: >
  Stop every renewal before anything is erased, asking RevenueCat what runs, with retries and a second look. Not stopped: keep the account and let the user choose; after "delete anyway" an hourly job goes on. Keep the payment record by a trigger.
regression_test_planned: >
  delete-account/index_test.ts (the whole function against made-up services), _shared/stop_billing_test.ts, revenuecat-reconcile/billing_stop_jobs_test.ts, test/sql/account_delete_billing_local.sh, account_deletion_test.dart, billing_choice_test.dart.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "delete_account_screen.dart, account_deletion.dart, billing_choice.dart, leaving_words.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "nothing on the device is touched when the account is kept (account_deletion_test.dart)." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "two tables, one trigger; rehearsed in a local container with seven breaks, all noticed." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2027-01-02: 15 rows, none with razorpay_subscription_id; one Play row, SANDBOX, expired." }
  - { tier: 5, name: migrations_applied, status: deferred, evidence: "a draft until the founder's go for the live apply." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "live delete-account v25 holds the steps of main; the new one waits for its own go." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "revenuecat_reconcile_hourly is active, 254 good runs; no new job." }
  - { tier: 8, name: rls_policies, status: fixed_in_this_batch, evidence: "both tables: row security on, no policy, no grant to anon or authenticated (rehearsed)." }
  - { tier: 9, name: storage, status: verified, evidence: "the purge stays after billing; index_test.ts pins the order." }
  - { tier: 10, name: secrets, status: verified, evidence: "REVENUECAT_SECRET_KEY, RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET are set live (names read, no value)." }
  - { tier: 11, name: external_services, status: deferred, evidence: "the cancel itself is proven with a license tester after the deploy (plan section 5, step 5)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "409 billing_not_stopped_<play|web>; an older app reads it as its general case and keeps everything." }
impact_analysis: >
  No real user yet: the store launch is ahead, and every account is a test account.
---

# A deleted account could go on paying

See the front matter and `docs/plans/delete-cancels-subscription.md`.

**Breaks:** 78 of the server code, each applied alone in a copy (what bills, the tries, the second look, the time, the gate and its two ways round it, the job, the alert, the operator's key, the hourly run): all caught, seven of them only after a test was added. Seven of the migration in a local container, all noticed.
