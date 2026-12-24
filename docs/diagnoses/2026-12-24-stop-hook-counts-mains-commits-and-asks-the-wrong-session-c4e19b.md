---
bug_id: c4e19b
date: 2026-12-24
batch: one-review-when-clean (docs/plans/one-review-when-clean.md)
status: fixed
blast_radius: platform
symptom: |
  Two faults of the `Stop` hook, both seen on 2026-12-24. (1) A branch without a commit of its own was told "23 unpushed commit(s)" and got the close-out checklist, with rows answered from other batches' files. (2) A session whose shell stood in another session's worktree got that session's checklist; the once-per-HEAD marker was then written, so the session that owed the answers was never asked.
concept: batch_close_hook
sot_registry_entry: |
  Not a Hive or cloud writer and reader pair: git refs and two gitignored files in a worktree. No registry entry applies.
writers:
  - { file: scripts/safe_commit.sh, method_or_widget: "appends `<sha> <session id>` to .claude/.batch_close_sessions after a landed commit", line: 82 }
  - { file: scripts/batch_close_hook.dart, method_or_widget: "writes .claude/.batch_close_state, the last HEAD it reported on", line: 282 }
readers:
  - { file: scripts/batch_close_lib.dart, method_or_widget: "chooseRange: which commits are this batch", line: 54 }
  - { file: scripts/batch_close_lib.dart, method_or_widget: "ownedByAnotherSession: whose commits they are", line: 76 }
hive_key_prefix: "N/A"
hive_key_formula: "N/A"
sync_methods:
  - "N/A"
restore_methods:
  - "N/A"
cloud_table: "N/A"
cloud_columns:
  - "N/A"
contract_test_path: test/scripts/batch_close_hook_e2e_test.dart
ist_handling:
  - { file: scripts/batch_close_hook.dart, line: 1, fn: "none: commit ids and session ids are compared, no date key" }
provider_invalidations:
  - "N/A"
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "N/A"
forbidden_patterns_checked:
  - { pattern: "main\\.\\.HEAD as the range", absent: true, scope: "scripts/batch_close_hook.dart" }
proposed_fix: |
  The range leaves out both `main` and `origin/main`, whichever is ahead; files and subjects are read per commit without merges, so a sync with main adds nothing. safe_commit.sh records which session made each commit; the hook is silent, and leaves its marker alone, when every recorded commit in the range is another session's. Without a session id, a log or a recorded commit it asks, as before.
regression_test_planned: |
  test/scripts/batch_close_hook_e2e_test.dart, the two tests named c4e19b (real hook, real safe_commit.sh, real repositories), and test/scripts/batch_close_lib_test.dart.
mutation_proof: |
  Seventeen breaks of the hook, its library, safe_commit.sh and the retirement list on GitHub (run 51571611161): 15 caught; the other two led to a repaired test and a deleted line (docs/plans/one-review-when-clean.md section 5).
impact_analysis: |
  Sessions only: false reminders train the reader to skip the checklist, and a consumed marker loses the real one. Nothing in the app.
related_bugs: [b4d7e9, 8f3e35, c8d5b2]
recurrence: "Third fault of range or place in this hook: first origin/main..HEAD (too wide when main is ahead), then main..HEAD (too wide when main is behind). The mirror case was not asked the first time. Excluding both refs has no direction."
touched_layers_checked:
  - { tier: 1, status: not_applicable, evidence: "no app code" }
  - { tier: 11, status: verified, evidence: "the hook payload's session_id and CLAUDE_CODE_SESSION_ID in the shell were captured in one session on 2026-12-24 and are the same id" }
  - { tier: 12, status: fixed_in_this_batch, evidence: "safe_commit.sh to hook, end to end in the test above" }
---

# The Stop hook counted main's commits and asked the wrong session

Pull requests merge on GitHub, so local `main` is behind until somebody fetches. The hook measured `main..HEAD`, and after a sync that
includes everything others merged. The hook also knew only the folder, not whose work lies in it.
