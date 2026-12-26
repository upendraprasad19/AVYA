---
bug_id: b29c39
date: 2026-12-24
batch: launch-restore-tick (OI-728, filed by AS5a-0 as a named limit)
status: fixed
blast_radius: platform
related_bugs: [9c4e7a, 9e27c4, b3c9d4, b4e7a1, c2f7d1, 6f1d28]
recurrence: "Yes, the class of b3c9d4, c2f7d1 and 9e27c4: a restore writes the boxes and tells the screens only through its tick. There a reader did not listen; here one restore never spoke. Known-good fix applied: the one tick every reader already follows. The same bump was refused on 2026-10-04 (plan round 1 of swap-title-and-launch-refresh) because the tick then opened the streak debit; since b4e7a1 a per-account marker does, and the tick only under disable_streak_reckon_user_gate, where this fix stays silent."
symptom: |
  Found by reading (the code review of PR 597), never reported from a phone. On a phone without workout history whose start check runs its own restore (the full reload of /restoring did not come, was cancelled as for a new user, or ran over five minutes), a lift whose LAST was read before that restore ended shows no LAST until the next finished workout, another bump of the tick or a restart. The light restore (a phone with history) is silent too: profile, plan rows, templates and own items of another phone stay away from screens already built. Both are red tests on the old code.
concept: cold_start_restore_refresh
sot_registry_entry: cold_start_restore_refresh
writers:
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_restoreIfNeeded: runs restoreFromCloud or restoreLightweightAlways when the full reload does not cover the start, and bumped nothing", line: 2204 }
readers:
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "restoreCompletedTickProvider (22 watches, 2 listens)", line: 232 }
  - { file: lib/shared/mixins/hive_tab_scaffold.dart, method_or_widget: "_onRestoreCompleted (every mounted tab)", line: 207 }
  - { file: lib/features/ai_coach/screens/ai_coach/screen.dart, method_or_widget: "_onRestoreCompleted (the chat)", line: 205 }
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "lastPerformanceProvider (LAST, TRY and the arrow follow; the prefill is read once, when the card is built)", line: 238 }
hive_key_prefix: "exlog_"
hive_key_formula: "unchanged; the restore writes the rows as before"
sync_methods: [checkAndSync]
restore_methods: [restoreFromCloud, restoreLightweightAlways]
cloud_table: workout_log_exercises
cloud_columns: []
contract_test_path: test/contracts/launch_restore_tells_screens_behavioral_test.dart
ist_handling: []
provider_invalidations:
  - { provider: restoreCompletedTickProvider, invalidated_by: "SyncService.bumpRestoreCompleted at the end of _restoreIfNeeded" }
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "No bump when ownerChangedSince(userId) or when the open boxes are not this account's (HiveUserSession.currentOwnerFullId): tests 6, 7 and 8."
forbidden_patterns_checked:
  - { pattern: "a bump of the tick by the light restore while disable_streak_reckon_user_gate is set (there the tick opens the streak debit)", absent: true, scope: "lib/core/services/sync_service.dart" }
proposed_fix: |
  One bump in _restoreIfNeeded after the restore and the goal heal (_tellScreensOfLaunchRestore), when the full reload does not cover this start, the per-account streak gate is on (the normal state), the boxes are this account's and it is still signed in. Kill switch disable_launch_restore_tells_screens. A comment in restoreFromCloud that said no refresh was needed is corrected.
regression_test_planned: |
  test/contracts/launch_restore_tells_screens_behavioral_test.dart (the real SyncService over the stub server, real Hive): (1) LAST read empty, the restore brings a bench press, LAST shows 60 kg after one bump; (2) with history one bump; (3) a new user whose full reload is cancelled: one bump; (4) covered by the full reload: none; (5) with disable_streak_reckon_user_gate: none; (6) another account by the end: none; (7) the boxes closed meanwhile: none; (8) another account's boxes open: none; (9) with the kill switch: none, the rows restored as before; (10) at the bump an old goal of the cloud is healed already; (11) started in the background line of requests, the bump puts what the screens ask for into the front one. test/contracts/legacy_goal_heal_behavioral_test.dart pins the order by text.
mutation_proof: |
  Rule 21, fourteen breaks in a copy, each applied by an exact-match replace that hit once, all fourteen red (the first thirteen on the ten tests before the code review): the bump removed (4 tests red); without "!covered", the kill switch, the streak gate or the owner check, any open boxes accepted, a cancelled reload counted as covering, only without history, before the heal (1 test red each); without the open-boxes check (2 red); only with history (3 red); before the restore (5 red); the heal not awaited (1 red, the text pin of legacy_goal_heal_behavioral_test.dart); the tick counted up without bumpRestoreCompleted (1 red). The file is green in twelve orders of its tests.
impact_analysis: |
  One more round of reads per start, and only in the starts the full reload does not cover (two when that reload comes late after all). Every reader of the tick was looked up; none writes to the server, one asks it (the referral credit check). During a workout LAST, TRY and the arrow move only if a row changed; what is typed or prefilled stays. Not covered, on purpose: a restore that hangs, and a full reload that ended as failed (OI-294; the banner on Home with its Retry owns the second), and the weights of the last day that the start check writes after the bump.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "sync_service.dart, one statement behind four conditions (five checks); 11 new tests green, fourteen breaks red." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The test restores a real exlog row from the stub server into a real box and reads it back through lastPerformanceProvider; no row shape changes." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The requests of both restores are unchanged; only what happens after they ended is new." }
---

# The launch restore never told the screens

A start reads the account's data once, behind `/restoring`, and that reload tells the screens when it is over. When it does not come, the start check reads the data itself, and nobody was told: what a screen had read before stayed there.

The start check now says it too, once, after its restore. It stays silent when the full reload did the work, when another account is signed in by then or the boxes are closed, and under the emergency switch that makes the same signal open the streak debit.
