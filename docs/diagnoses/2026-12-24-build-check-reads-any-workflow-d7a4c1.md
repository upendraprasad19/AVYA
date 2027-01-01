---
bug_id: d7a4c1
date: 2026-12-24
batch: remote-tests (docs/plans/remote-tests.md)
status: fixed
blast_radius: platform
symptom: |
  `/build-apk --from-green` asks GitHub whether `main` is green and may be told the result of a different workflow. The question named no workflow, so the newest run on the commit answered: a green nightly live test could stand for a red or unfinished suite (the gates are then skipped and an APK is built), and a red one could stop a good build. Found by reading, while adding one more workflow. Measured over the last 473 commits of `main` with runs: on 13 the newest run was another workflow; on all 13 both said success, so no wrong build is known.
concept: build_apk_from_green
sot_registry_entry: |
  Not a Hive or cloud writer and reader pair: a command document asks GitHub Actions. No registry entry applies.
writers:
  - { file: .github/workflows/test.yml, method_or_widget: "the workflow `Test & Analyze`, the one whose result counts", line: 1 }
  - { file: .github/workflows/live-integration.yml, method_or_widget: "`Live Integration`: nightly and on pushes to main, on the same commit", line: 8 }
readers:
  - { file: .claude/commands/build-apk.md, method_or_widget: "--from-green step 2: gh run list, `[0]` of the runs on this commit", line: 499 }
  - { file: .opencode/command/build-apk.md, method_or_widget: "the mirror of the same step", line: 503 }
hive_key_prefix: "N/A"
hive_key_formula: "N/A"
sync_methods:
  - "N/A"
restore_methods:
  - "N/A"
cloud_table: "N/A"
cloud_columns:
  - "N/A"
contract_test_path: test/contracts/build_apk_bump_flow_test.dart
ist_handling:
  - { file: .claude/commands/build-apk.md, line: 499, fn: "none: a commit id is compared, no date" }
provider_invalidations:
  - "N/A"
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "N/A"
forbidden_patterns_checked:
  - { pattern: "gh run list without --workflow", absent: true, scope: ".claude/commands/build-apk.md and its .opencode mirror" }
proposed_fix: |
  Both copies pass `--workflow "Test & Analyze"`, as Gate 3.5 of the same document already did.
regression_test_planned: |
  test/contracts/build_apk_bump_flow_test.dart "every question about CI on main names the workflow (d7a4c1)": every `gh run list` in the command, and that the name exists in test.yml. The existing MIRROR test holds the second copy equal.
mutation_proof: |
  The option removed from the --from-green step in both copies: 1 test red. The option removed from the mirror alone: 1 test red (MIRROR). `Test & Analyze` renamed in test.yml: 1 test of this file red.
impact_analysis: |
  The founder's APK builds with --from-green only. Nothing in the app.
related_bugs: []
recurrence: "Not a recurrence: grep of docs/diagnoses for `gh run list` and `--from-green` finds no earlier wrong answer. Gate 3.5 of the same file had the option from the start; the fast path was written without it (f4c24d026)."
touched_layers_checked:
  - { tier: 1, status: not_applicable, evidence: "no app code" }
  - { tier: 11, status: verified, evidence: "gh api actions/runs?branch=main, 5 pages, 2026-12-24: 473 commits, 13 with another workflow newest, 0 with a different conclusion" }
  - { tier: 12, status: fixed_in_this_batch, evidence: "both command copies ask for the named workflow; pinned by the test above" }
---

# The build check read the newest run of any workflow

`gh run list --branch main` returns runs of all workflows, newest first, and the step took the first one on the commit.
`Live Integration` runs on the same commits, at night and after some pushes. The workflow name in the question closes it.
