---
bug_id: 86fca1
date: 2026-12-24
batch: flip-progress-review-server (plan review 1, finding P2-6; plan review 2, finding P2-1)
status: fixed
tier: l_fix
blast_radius: platform
related_bugs: []
recurrence: "Not a recurrence. The search for readProState, console.error and user id in docs/diagnoses finds no earlier document about it; the OI-321 documents are about how many rows it reads."
symptom: |
  Found in the review of the Progress Review's server half (2026-12-24), never seen in a real log. When the read of `subscriptions` breaks on the way (the request never arrives), the text of the error holds the address of the request, and with it `user_id=eq.<the user's id>`. `readProState` printed that text in two places: in its catch (the whole error), and where the client hands the same failure over as an error object with an empty code (its message), which is the usual way. The plan of `progress-review` promises that its log holds no user id.
concept: server_progress_reviews
sot_registry_entry: server_progress_reviews
writers:
  - { file: supabase/functions/_shared/subscription.ts, method_or_widget: "readProState, the error branch: console.error(..., code, message)", line: 402 }
  - { file: supabase/functions/_shared/subscription.ts, method_or_widget: "readProState, the catch: console.error(..., err)", line: 414 }
readers:
  - { file: supabase/functions/progress-review/index.ts, method_or_widget: "handle: the function's log, read by the owners of the project", line: 145 }
hive_key_prefix: not_applicable
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: subscriptions
cloud_columns: [user_id, status, end_date]
contract_test_path: supabase/functions/_shared/subscription_test.ts
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not involved: the read is keyed by the user of the token, and nothing is stored."
forbidden_patterns_checked:
  - { pattern: "readProState threw:\", err)", absent: true, scope: "supabase/functions/_shared/subscription.ts" }
  - { pattern: "e.message : \"no_message\"", absent: true, scope: "supabase/functions/_shared/subscription.ts" }
proposed_fix: |
  The catch prints the error's name and nothing of its text. The error branch prints the code; without one, the kind of error before the first colon of the message (`TypeError`), else `no_code`; never the message. The answer stays `unknown`, so every caller does what it did. No other line of a log is changed here.
regression_test_planned: |
  supabase/functions/_shared/subscription_test.ts, "a thrown rejection is unknown, and its message, which holds the user id, is not printed" (an error and a bare text, each with the user id in it) and "a populated error is unknown, with or without a message, and logs a code (no user id)" (among them the error the client makes of a request that never arrived): each asks for the exact log line.
mutation_proof: |
  Each alone: the whole error printed again in the catch, a bare text printed there, the message printed again in the error branch: 1 of the file's tests red each time (breaks 12 to 14 of docs/plans/flip-progress-review-server.md, section 8).
impact_analysis: |
  A shared helper with two callers: `progress-review`, and `clean-orphan-media`, which takes the change with its own next deploy. Nothing but the text of two log lines changes. The nightly clean-up loses the words of a failed read from its log and keeps the code or the kind.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: not_applicable, evidence: "No app file." }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "Nothing stored." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: fixed_in_this_batch, evidence: "Deno tests of subscription_test.ts and progress-review green; live with the deploy of progress-review (the founder's go)." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The answer of progress-review is the same 503 try_later (index_test.ts, tier_unknown)." }
---

# A subscription read that breaks on the way printed the user's id into the function's log

`readProState` printed the text of an error in two places; the text of a network error holds the address of the request. It prints the code, the kind or the name now.
