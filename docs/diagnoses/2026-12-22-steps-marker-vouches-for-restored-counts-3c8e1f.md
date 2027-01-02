---
bug_id: 3c8e1f
date: 2026-12-22
batch: athlete-state AS2d4 (code review of PR 596, finding 1)
status: fixed
blast_radius: account
related_bugs: [5d2a7e]
recurrence: "Not a recurrence of 5d2a7e (a past day kept a partial count); it is a gap in that fix's marker, found before the marker had a reader on a screen. Class: a stored 'checked' marker that counts answers and is read as a proof of values (the review's tuning entry)."
symptom: |
  Found by the code review of PR 596, by reading; never seen on a phone. After a restore onto a new phone, the step rows come from the cloud. The new phone's Health Connect holds no steps for those days, and the plugin answers 0 for a day with no data. StepsReread counted a 0 answer as an answered day, so the pass wrote the marker steps_reread_on over 14 restored rows it never confirmed. The Captain's Log's usual steps (AS2d4) reads the marker as "these days hold their full count" and would show "About N a day" at high confidence from counts that may be partial (a day synced at 10:00 on the old phone, before 5d2a7e).
concept: daily_steps
sot_registry_entry: daily_steps
writers:
  - { file: lib/core/services/steps_reread.dart, method_or_widget: "StepsReread._pass counted raisePastSteps' ok for a 0 answer (nothing written) as an answered day, then wrote the marker", line: 101 }
  - { file: lib/core/services/sync/sync_health.dart, method_or_widget: "_restoreStepsLogs writes the cloud's count and source (usually health_connect) into an absent step_<date>", line: 588 }
readers:
  - { file: lib/core/services/health_read_service.dart, method_or_widget: "stepsByDay / stepsCheckedOn", line: 261 }
  - { file: lib/features/profile/services/health_habits.dart, method_or_widget: "usualSteps counts days only up to the marker", line: 42 }
hive_key_prefix: "step_"
hive_key_formula: "step_ + IST day; marker steps_reread_on"
sync_methods: [_syncStepsLogs]
restore_methods: [_restoreStepsLogs]
cloud_table: daily_steps
cloud_columns: [user_id, date, steps, source, synced_at]
contract_test_path: test/contracts/steps_reread_behavioral_test.dart
ist_handling:
  - { file: lib/core/services/steps_reread.dart, line: 17, fn: istDayInterval }
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [steps_reread, steps_reread_pass]
cross_account_guard: "Unchanged: the stored row is read after the owner check that follows every wait, in the same synchronous stretch."
forbidden_patterns_checked:
  - { pattern: "a 0 answer counted as answered for a day whose row holds steps", absent: true, scope: "lib/core/services/steps_reread.dart" }
proposed_fix: |
  A 0 answer does not answer a day whose stored row holds steps: this phone cannot confirm that count. The day stays unanswered, so the marker is not written and the pass retries after an hour, as any unfinished pass does; usual steps then shows what it still needs and no number. A day with no row (or a stored 0) and a 0 answer is still answered, so a real day without steps does not block the marker. The reviewer's suggested filter on source cloud_restore would not have worked: a restored row carries the cloud's source, usually health_connect.
regression_test_planned: |
  test/contracts/steps_reread_behavioral_test.dart: "a 0 answer backs no stored count": 14 restored rows, every answer 0, no marker, nothing lowered, nothing told; then real answers (one day with no row answering 0) and the marker is written. Two existing tests changed their fixture, not their claim: a day kept at a higher stored count now answers 600 (below the stored 700) instead of 0, and the retry test's second pass answers the 6000 its first pass stored.
mutation_proof: |
  Rule 21: three mutants of the new line, each confirmed applied (grep -c 1): the guard off (`if (false)`): 1 red; the bound raised past every count: 1 red; the zero condition dropped (any stored row skips): 3 red. File restored, diff checked.
impact_analysis: |
  On a phone where every past day is backed, nothing changes. On a new phone after a restore, the re-read retries hourly (14 on-phone reads each, no server call) until the restored days leave the 14-day window or the phone's health store answers for them; until then usual steps shows no number. Limit: a stored count higher than a non-zero answer is still answered (the count is kept, as before); such a row may itself be partial, which this fix does not detect.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "steps_reread.dart; steps_reread_behavioral_test.dart 14 pass." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "steps_reread_on is no longer written over rows this phone cannot confirm; no row shape changes." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: verified, evidence: "Read in the plugin (health 13.3.1, HealthDataReader.kt getAggregatedStepCount): a day with no data answers COUNT_TOTAL ?: 0, an exception null. Not tried on a phone." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "_restoreStepsLogs keeps the cloud's source (map['source'] ?? 'cloud_restore'); no push or restore change." }
---

# The steps marker vouched for counts this phone never read

`steps_reread_on` meant "every day of the window was answered", and a 0 answer counted. On a new phone after a restore every day answers 0, so the marker stood over the restored counts, and usual steps trusts the marker.

Now a 0 answer does not answer a day whose row holds steps. Such a day waits until this phone's health store answers for it or the day leaves the window.
