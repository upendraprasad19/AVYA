---
bug_id: a4d71c
date: 2026-12-18
batch: usage-counter-daily-reset (founder report, tester phone: Log Food AI tab "10/10 USED / 0 LOGS LEFT TODAY" with no AI log made that day)
status: fixed
tier: m_fix
blast_radius: account
related_bugs: [c9e3b1, 26b360]
recurrence: "Not a recurrence. Grepped docs/diagnoses for last_daily_reset / checkAndResetCounters: c9e3b1 (increment and reset races) and 26b360 (UTC vs IST date) are different classes. This one is the reset stamp being read from the wrong box."
symptom: |
  A free tester saw the Log Food AI tab chip "10/10 USED" and "0 LOGS LEFT TODAY" with zero AI food logs today (server count for today: 0, no food_text row). It survived a force-close. Signing out and back in showed 0/10.
concept: usage_counter_daily_reset
sot_registry_entry: not_applicable
writers:
  - { file: lib/core/services/usage_counter_service.dart, method_or_widget: "checkAndResetCounters: stamps last_daily_reset via MigratedKey.write and reads it via MigratedKey.read (userBox first, configBox fallback)", line: 240 }
  - { file: lib/features/auth/screens/restoring/heal_after_restore.dart, method_or_widget: "healAfterRestoreWhenSucceeded, attached only by the CONTINUE escape (restoring_screen.dart:673), which opens the session and goes home WITHOUT the cold-start rollover (B-pass F1): now runs DayRolloverObserver.resetUsageCountersInSession first", line: 125 }
  - { file: lib/main.dart, method_or_widget: "boot step 2 calls checkAndResetCounters BEFORE any session is open (also main_dev.dart:27, main_prod.dart:24), so MigratedKey writes the stamp into the shared configBox", line: 87 }
readers:
  - { file: lib/core/services/usage_counter_service.dart, method_or_widget: "checkAndResetCounters line 247: reads the stamp, sees today (from configBox) and returns before resetting the user's counters", line: 247 }
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method_or_widget: aiTextLogRemainingProvider -> UsageCounterService.remaining, line: 1701 }
  - { file: lib/features/nutrition/widgets/food_logger_section.dart, method_or_widget: "the 'N/10 USED' chip and the 'logs left today' line", line: 411 }
hive_key_prefix: not_applicable
hive_key_formula: "userBox ai_text_log_count_today / scan_meal_count_today / cart_auditor_count_today / last_daily_reset (user-scoped by UserConfigMigrator.userScopedKeys)"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/usage_counter_daily_reset_behavioral_test.dart
ist_handling:
  - { file: lib/core/services/usage_counter_service.dart, method_or_widget: "checkAndResetCounters keeps istDateStr(DateTime.now())", line: 256 }
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Strengthened: the stamp is read only from the signed-in user's own box, so a configBox stamp (which belongs to no user) can no longer decide another account's reset."
forbidden_patterns_checked:
  - { pattern: "checkAndResetCounters reading the stamp through MigratedKey.read", absent: true, scope: "lib/core/services/usage_counter_service.dart" }
proposed_fix: |
  In UsageCounterService.checkAndResetCounters: return when no session is open (the boot call becomes a no-op, the same rule OI-540 gave the day rollover) and read last_daily_reset from the user's own box only (_readOwnStamp), no configBox fallback. A missing stamp resets the counters once. The in-session call from the restore / resume rollover does the daily reset. The three boot callers are left in place: they are now no-ops.
regression_test_planned: |
  test/contracts/usage_counter_daily_reset_behavioral_test.dart R1..R12 (R11 a new account's first log stamps today; R12 a stale count with no stamp is still cleared; R7/R8 owner change while the call holds the lock, through the test seam debugAfterResetLockForTests; R9 behavioral: the CONTINUE heal resets at once with a restore that never settles; R10 a source pin, presence only, that _onContinueAnyway still attaches it): the real cold-start order (boot call with no session, then session open, then the rollover) against real Hive boxes.
mutation_proof: |
  Rule 21, three mutants of lib/core/services/usage_counter_service.dart, each confirmed applied (grep -c), each restored: (1) the whole fix reverted (git show HEAD): 4 of 6 red (the first six tests); (2) only the no-session return removed: 1 red (R2, the boot call writes a stamp to configBox); (3) only the own-box read put back to MigratedKey.read: 1 red (R3, a configBox stamp skips the reset). B-pass round, mutants 4 and 5: the owner re-check inside the lock removed: R7 and R8 red; the reset call removed from the CONTINUE heal: R9 red; the heal attach removed from _onContinueAnyway: R10 red. Fixture check: R1 seeds exactly the field state of a device whose one-shot UserConfigMigrator already ran (count in userBox, no stamp in userBox), not a synthetic one.
b_pass: |
  Review docs/reviews (fresh Sonnet seat, 2026-12-18): no P0 or P1, 4 items, all resolved here. F1 (P2, pre-existing, not a regression): _onContinueAnyway skipped the rollover, so a user who taps CONTINUE kept yesterday's counters: fixed (restoring_screen.dart sits at its 800-line cap, so the reset runs from the existing CONTINUE-only heal in the part file heal_after_restore.dart; R9 behavioral, R10 pin; mutant 5, heal call removed: 1 red, and CONTINUE call site removed: 1 red). F3 (P2): the owner was checked once, before the lock, so a call that outlived a sign-out wrote into configBox or zeroed the next account: fixed (owner captured at entry and re-checked inside the lock; R7 and R8; mutant 4, 2 red). F2 (nit, pre-launch only): UserConfigMigrator.userScopedKeys still copies a configBox last_daily_reset into userBox once per device when userBox lacks it, so a device that had not yet run the migrator and was last stamped today by the old boot call would skip ONE day's reset; testing accounts only, self-heals the next day. verified_clean, no change. F4 (nit): a throwing userBox.put makes MigratedKey fall back to configBox, so the reset would run on each rollover (cold start, dated resume, midnight) and give quota back on the display; not worse than before the fix (the user box is broken for every key then) and the server caps are the authority; not covered by a test, stated here.
plan_review_round_1: |
  Independent context-blind seat (2026-12-18), verdict PASS, no P0 or P1, three P2 and three nits, all resolved in this batch. P2-a (the CONTINUE reset left the three display providers stale, only `_doRolloverWithRef` invalidates them): fixed, `resetUsageCountersInSession` invalidates `aiTextLogRemainingProvider`, `scanMealRemainingProvider` and `cartAuditorRemainingProvider` through the observer's app-root ref; test `test/contracts/usage_counter_continue_reset_refresh_test.dart` (counting provider overrides; mutant, invalidations removed: red). P2-b (a new account has no stamp until its first rollover, so its first dated resume reset and gave back that day's usage; bounded by the server's shared budget): fixed, `increment` stamps today when the counter is 0 and the own stamp is absent, never when a stale count (> 0) sits there; R11 (mutant, stamp removed: red) and R12 (mutant, stamp on a stale count too: red). P2-c (a throwing `userBox.put` makes the reset run on every rollover): accepted, stated in F4 above: that state already breaks every user-box key, the server caps are the authority, and a fault-injected `userBox` cannot be built without a hook that exists nowhere else. Nits: R10's comment-stripping regex was a no-op and its search ran to end of file: fixed (`r'//.*$'`, bounded to the method body). The stale `last_daily_reset` and zeroed counters left in `configBox` on existing devices are never read for the stamp and the counter fallback reads a 0: verified_clean. The profile usage meter reads `usage.used` in `build` and was never reactive: pre-existing, verified_clean.
impact_analysis: |
  Client only. The counters are a display and a client-side pre-check (passesFoodTextUsageGate / canUse); the server's trg_food_text_rate_limit and consume_quota are the real cap and are unchanged. Affected before the fix: every free account's AI text, scan-meal and cart-auditor counters on any device where UserConfigMigrator had already run (a once-per-device flag in migrationBox), which accumulate across days, so a free user saw the paywall once the lifetime total reached the daily cap. Side effects of the fix: on the first rollover after the update, a counter with no stamp resets once (a user who already used some of today's quota sees it back; the server still enforces); a stale last_daily_reset left in configBox is ignored. Not verified here: a real phone (founder device check: log one AI meal, relaunch after midnight IST, expect 0/10 not 1/10). The 10 on the tester's phone is explained by the mechanism and reproduced in test; her earlier-day AI log total was not checked.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "usage_counter_service.dart, day_rollover_service.dart, heal_after_restore.dart; the new test plus the race, mutex, OI-540 rollover and config-migration tests green; flutter analyze clean on the file." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Reproduced with real boxes: count 10 in userBox, no userBox stamp, configBox stamp = today after the boot call, in-session reset skipped (used stayed 10); with a stale stamp in userBox the same run reset to 0." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: verified, evidence: "usage_counters for the tester's user has no food_text row for today's IST window (read-only query by the founder session); server count 0." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "No request changed; the client gate blocked the call before the server was reached, which is why the server shows no row today." }
---

# The daily counter reset never reached a user's own box

The Log Food chip reads a Hive counter, not the server. The daily reset reads a `last_daily_reset` stamp to decide whether it is a new day. At app boot, before any user is signed in, the reset runs and stamps today into the shared `configBox`. After sign-in the same reset runs again, reads the stamp through `MigratedKey` (own box first, then `configBox`), finds today's date in `configBox`, and skips. The user's own box never gets a stamp, because `UserConfigMigrator` copies config keys into it only once per device. So the counters were never reset for that user and added up across days.

Fix: reset only with a session open, and read the stamp from the user's own box only. See the front matter for the proof, the mutants and what was not checked.
