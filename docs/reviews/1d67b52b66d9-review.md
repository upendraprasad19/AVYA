---
reviewed_at: 2026-12-02T13:14:46+05:30
staged_against: HEAD bb29c7d7 + index (hash 1d67b52b66d9 after the triage fix; the seat read the index at hash f6e9edd2b887, before it)
blast_radius: catastrophic
reviewer: context-blind Sonnet subagent
lens_set: [record_accuracy, migration_immutability, writer_reader_drift, secrets_in_tree, guard_without_its_mirror, blast_radius_mismatch, missing_input, test_passes_for_wrong_reason]
findings_count: 2
verdict: accepted
verdict_note: 0 P0, 0 P1, 1 P2 (the plan-review record the closure ledger and the B-pass file cite is not in the tree; by design it lands as its own later commit, code-review SKILL.md section 3 step 3, and the merge gate requires it), 1 P3 (the diagnose's writer row said the draft was deleted "at apply"; reworded in this commit); triaged by the coordinating session under the founder's standing authorisation of 2026-12-01 for this initiative.
---

# Code Review — OI-538 Landing 4d-i: the migration 197 apply record and the review records

Scope: the staged commit on PR #390. `supabase/migrations/197_coach_signals_no_plateau.sql` is the reviewed draft
`test/sql/coach_signals_no_plateau_draft.sql` byte for byte (git shows a rename), applied live 2026-12-02 13:10:24 IST
(cloud version 20261202074024). The commit carries the 197 ledger entry, the rehearsal script's default pointed at the
migration file, the diagnose's apply record, and the records: the closure ledger (27 findings), the B-pass review and
the hermes report. The code (the SQL body, plateau-alert, the renderer, the snapshot helper) was reviewed by the B-pass
and the hermes rounds in the earlier commits of this branch.

## Finding 1 — P2 — record_accuracy
- `docs/audit/l4d1-coach-signals.closure.yaml:7`, `docs/reviews/l4d1-coach-signals-bpass.md` (the record path).
- `docs/plan-reviews/l4d1-coach-signals.md` does not exist yet.
- verification: `ls docs/plan-reviews/l4d1-coach-signals.md`
- status: accepted, by design. The record cites this review file by name, and `docs/plan-reviews/` is not
  hash-excluded, so it lands as its own commit right after this one (code-review SKILL.md section 3 step 3);
  `check_plan_review_record_exists.dart` requires it at the merge commit.

## Finding 2 — P3 — record_accuracy
- `docs/diagnoses/2026-12-02-coach-signals-no-plateau-65d0a1.md:23` said the draft was "deleted at apply"; it is
  deleted in this commit.
- verification: `grep -n "deleted at apply" docs/diagnoses/2026-12-02-coach-signals-no-plateau-65d0a1.md`
- status: accepted, fixed in this commit ("deleted in the commit that adds this file").

## Checked clean (from the seat's report)
- The ledger hash equals `sha256sum` of the migration; `cmp` against the draft at HEAD is identical; the JSON parses
  and the 197 entry has the same keys as 196.
- The ledger's 27 entries map one to one to the B-pass (10) and hermes (18) tables less the HA F6 / A F7 duplicate;
  the cited commits exist and contain the changes claimed.
- No credential-shaped literal and no UUID other than the all-zero one in the staged diff.
- The contract test reads the migration when the draft is absent and strips comments before pinning; the rehearsal
  script defaults to an existing file; the rollback fixture exists; no column change, so `live_schema_columns.json` is
  unchanged.

## Tuning entry
- **2026-12-02** - blast-radius catastrophic - 2 findings; 0 false_alarm; tuning: a records-only commit's most likely
  defect is a cross-reference to a file that lands later by design (the plan-review record); say in the brief which
  files are written in a later commit and why, so the seat checks the order instead of the absence.
