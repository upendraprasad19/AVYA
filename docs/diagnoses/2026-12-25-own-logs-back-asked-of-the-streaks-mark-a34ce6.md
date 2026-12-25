---
bug_id: a34ce6
date: 2026-12-25
batch: own-logs-back (OI-744; found by the code review of pull request 656, finding 4)
status: fixed
blast_radius: platform
related_bugs: [b4e7a1, d9b3e7, 6d2f9b, e9a6c1]
recurrence: "Yes, the class of b4e7a1 and its followers: a reader acts on data a restore has not brought back. Known-good fix applied: a mark that _settleRestoreMarker alone writes, for the account whose boxes are open. New here: the mark was reused for a question it does not answer. Its list of parts is the streak's, and it speaks of this run only, while the rows stay on the phone. A longer list would have made a lost meal hold the streak back."
symptom: |
  Found by reading, never seen by a user (the pages are new). A new phone brings the plan and the workouts back and loses the food, the water, the weigh-ins, the exercise logs, the sleep or the steps on the way (any one of about two dozen reads can fail; in the error reports of the test accounts 23 of 78 restores of 14 days had lost one of these parts). The restore counts as good, so the Captain's Log (switched off on main) would say "0 of 14 nights" to someone with a year of sleep, a suggestion may count from half a food log, a Progress Review, which is written once and kept, may be written from it, and the coach is told the same. The other way round: a start without a network, or one that lost a part, closes all of them for the run although the whole history has been on this phone for months.
concept: streak_decay_restore_settled_marker
sot_registry_entry: streak_decay_restore_settled_marker
writers:
  - { file: lib/core/services/sync_service.dart, method_or_widget: "_settleRestoreMarker (the one writer of the streak's mark and of the own logs' marks)", line: 2647 }
  - { file: lib/core/services/sync/sync_restore_failure_collector.dart, method_or_widget: "RestoreFailureCollector.note (the failed parts of one restore)", line: 65 }
readers:
  - { file: lib/features/profile/providers/own_logs_back.dart, method_or_widget: "ownLogsAreBack (the suggestions, the review's inputs; the page with its switch-on, pull request 656)", line: 24 }
  - { file: lib/features/profile/providers/captains_log_news_provider.dart, method_or_widget: "Home's news line", line: 57 }
  - { file: lib/features/profile/providers/progress_review_news_provider.dart, method_or_widget: "Home's line for a new review", line: 53 }
  - { file: lib/features/ai_coach/services/coach_log_for_turn.dart, method_or_widget: "coachLogForTurn", line: 51 }
hive_key_prefix: own_logs_back_
hive_key_formula: "own_logs_back_<op type of the part's restore> = IST day (yyyy-MM-dd) on which it last came back, in the box that holds the part"
sync_methods:
  - none changed
restore_methods:
  - restoreFromCloudForUser (what it brings back is unchanged; it now also notes which of the user's own logs failed)
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/sync/restore_honest_result_test.dart
ist_handling:
  - istTodayStr() for the mark, istDateStr(nowWall() - 7 days) for its oldest valid day; compared as strings
provider_invalidations:
  - { provider: "the four readers", invalidated_by: "restoreCompletedTickProvider and authUserIdTokenProvider, as before, and restoreGaveUpTickProvider" }
telemetry_op_types:
  success: []
  failure: [restore_nutrition_logs, restore_nutrition_slots, restore_water_logs, restore_weight_logs, restore_exercise_logs, restore_exercise_log_sets_fetch, restore_sleep_logs, restore_steps_logs, restore_saved_diet_plan]
cross_account_guard: "The marks lie in the account's own boxes, which a sign-out wipes; they are written only while the open boxes are the ones the restore wrote into (account, owner and count of opened sessions), and read while the signed-in account owns the open boxes."
forbidden_patterns_checked:
  - { pattern: "restoreSettledForCurrentUser in a reader of the user's own logs", absent: true, scope: "lib/features/profile/providers/, lib/features/ai_coach/services/coach_log_for_turn.dart" }
proposed_fix: |
  docs/plans/own-logs-back.md. A second set in the collector for the parts the Captain's Log and the suggestions count from; a mark per part, in the box that holds it, for each part that came back; a second getter (this start's restore is over and every part came back within 7 days), and the four readers ask it; a signal for a restore that broke off. The streak's list, the result of a restore, its log line and the banner stay as they are.
regression_test_planned: |
  test/sync/restore_honest_result_test.dart, on the real restore with a fake server: fourteen tables down one at a time on a new phone; two starts that lost different parts; the week after which a part counts as missing; a start without a network; a restore that broke off; the same user out and in again during a restore; an emptied box; one case in the single call; and one case per reader where the restore settled and the own logs are not back.
mutation_proof: |
  27 breaks in a copy, one at a time, against test/sync/restore_honest_result_test.dart, captains_log_provider_behavioral_test.dart, progress_review_news_behavioral_test.dart, captains_log_news_slot_test.dart and restore_completeness_test.dart: each clause of the answer and of the write (the restore is over, the account, the owner, the count of opened sessions, the end reached, the failed part), the 7, the mark from the future, a part taken off the list, a mark in another box, the signal and both of its listeners, the other phone's answers after a partial restore. 26 reddened a test at once. One did not (a restore of the account before that ends late); the case was added and the break reddens it. The second review ran 10 of its own; the three that stayed green are among the 27.
  The first run on GitHub found a defect of the draft: the note "this restore is over" stood before the lines that end a shared restore, so a throw in it (no account to read) left whoever shares it waiting for ever (test/sync/launch_reload_sync_test.dart, "a run whose end throws still ends"). It stands inside their try now.
  After the code review: 18 more in a copy (each side of the switch, the session of a shared restore in all three places, the marks after a partial restore, the other phone's answers, the export's rows and counts), against the same file, launch_reload_test.dart, launch_reload_sync_test.dart and test/profile/user_data_export_test.dart. All 18 reddened a test.
impact_analysis: |
  A new phone that lost a part: no suggestion, no news, no review, no log for the coach, until each part has come once (the page's own waiting line comes with its switch-on, pull request 656). The usual phone: open also without a network, once the restore has given up. Nothing else asks the new question. For everybody at once: the same user who signs out and in again in the middle of a restore gets a restore of the new session (before, the sign-in shared the old one, whose first parts were gone); the streak's mark is not written by the old one. Way back: configBox['disable_own_logs_back_marks'] = true (OI-745 removes it).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "Collector, SyncService and the four readers; the named tests green." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "17 new string keys in userBox, workoutBox, nutritionBox and healthBox, read and written in the tests through the real boxes; whoever walks one of these boxes takes maps only (every such loop read), and the export leaves them out, in its counts too." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "App code only; nothing stored, no request changed." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The same reads as before; the tests run the real restore against a fake server, on both paths." }
---

# "Your logs are back" was asked of a mark that only knows the streak

A restore ends with a mark: this account's data is back. The mark was built for the streak, so it stays shut only when the plan, the workouts or the profile failed. The Captain's Log and its suggestions, the Progress Review and the coach asked the same mark, and got a yes although the food or the sleep had not arrived. And because the mark is made anew at every start, the page stayed closed without a network, although everything was on the phone. They now ask a question of their own: did every part they count from come back to this phone in the last week? The phone remembers the answer for each part. What the streak asks is untouched: a lost meal must not hold a streak back.
