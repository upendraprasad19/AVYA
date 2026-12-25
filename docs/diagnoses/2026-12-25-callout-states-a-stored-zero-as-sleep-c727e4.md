---
bug_id: c727e4
date: 2026-12-25
batch: oi727-sleep-row-rule
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  None seen. From the code: a sleep row that states 0 hours would be told as "0.0h of sleep last night and you still hit a PR" by the server's evening message, while the app's screens and coach show no night for the same row.
concept: Rule 25 (coach and app use one rule), OI-727. The hours one night's row states.
sot_registry_entry: sleep_logs
writers:
  - { file: lib/core/services/health_write_service.dart, method: "logSleep: refuses hours outside (0, 24]", line: 80 }
  - { file: lib/core/services/health_write_service.dart, method: "keepFullerSleep: the same bound", line: 137 }
  - { file: lib/core/services/sync/sync_health.dart, method: "_syncSleepLogs: the only writer of the table sleep_logs", line: 318 }
readers:
  - { file: supabase/functions/i-see-you-callout/index.ts, method_or_widget: "checkPRAfterBadSleep: the one server reader that states a night's hours; the read is sleepHoursReader in pr_moment.ts now, it had sleepHoursOf, a rule of its own", line: 228 }
  - { file: lib/core/services/health_read_service.dart, method_or_widget: "sleepHoursOfRow: the app's one row rule (OI-726)", line: 69 }
hive_key_prefix: sleep_log_
hive_key_formula: "sleep_log_<IST date of the morning the night ended> (unchanged)"
sync_methods: [_syncSleepLogs]
restore_methods: [_restoreSleepLogs]
cloud_table: sleep_logs
cloud_columns: [duration_hrs]
contract_test_path: test/contracts/sleep_row_hours_parity_test.dart
related_bugs: [9e47d1, b4e595, 4e1a7c]
recurrence: >
  The class is rule 25: a server reader with its own idea of an app rule. The same message read the wrong night before (b4e595), and its row rule was written before the app had one (4e1a7c; the app's came with 9e47d1). Known-good fix, applied here: the rule stands once on each side and one fixture both sides read holds them together.
ist_handling: not_applicable (the hours of a row; which row is read is unchanged, b4e595).
cross_account_guard: not_applicable (a pure rule; the read stays filtered by the user's id).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No app file changes. The read keeps its table, column, filters and log line; it moved from index.ts to pr_moment.ts, where a test can import it. A text that reads as a number is no longer accepted: the column is numeric and the REST server sends a JSON number, so no real row changes its answer. compute_coach_signals() averages the column into a score nobody is shown (coach-one-rule.md, an own row) and is left as it is.
proposed_fix: >
  A port of the app's rule in _shared/sleep_row.ts (sleep_hours, else duration_hrs, above 0 and at most 24, a number); the callout reads the night with sleepHoursReader (pr_moment.ts), which answers by it; sleepHoursOf goes.
regression_test_planned: >
  supabase/functions/_shared/testdata/sleep_row_fixture.json read by supabase/functions/_shared/sleep_row_test.ts (the port) and test/contracts/sleep_row_hours_parity_test.dart (the app's own function); three behaviour cases in i-see-you-callout/pr_moment_test.ts (the read over a table that sends only the asked columns; a failed read; a stored 0 gives no message, 5 hours give it) and the wiring pin in index_test.ts. Breaks: see below.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "the app's rule is unchanged and now read by a parity test." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "both writers refuse hours outside (0, 24] (health_write_service.dart, read); the restore copies a cloud row as it is, and the app reads it by the rule." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "read live 2026-12-25: duration_hrs is numeric, there is no column sleep_hours and no check on the value." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read live 2026-12-25: sleep_logs holds 0 rows." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "code only; i-see-you-callout v25 stays live until its own deploy, which needs the founder's go (OI-727 stays open until then)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "schedule and handler unchanged." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture holds the app's rule and the server's port equal." }
impact_analysis: >
  Nobody is affected today (no stored night). Once nights are stored, the message can only fall silent for a row the app does not show either.
---

# The evening message read a stored 0 as a night

See the front matter.

**Breaks, each applied alone in a copy, checked to have applied, and put back.** Server, 15, all caught by the 30 tests of the port and the function: 0 allowed (3 red), 24 itself refused (1), no upper bound (3), the two fields the other way round (1), a text accepted (1), 0 in place of no night (4), the smaller of the two fields (1), the reader with a rule of its own (2), another column asked for (3), the read without the user (1) and without the date (1), the log line gone (1), another table (3), `index.ts` with a read of its own (1) and with another user (1).
App, 4, all caught by the parity test: 0 allowed, 24 itself refused, no upper bound, the two fields the other way round.
The code review broke eight more things; four went unnoticed (a failed read without a code, limits a hair beside 0 and 24, a reader that always asks for the same user, a pin that saw double quotes only) and have their case now, each seen to redden one test.
