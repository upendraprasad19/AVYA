---
reviewed_at: 2026-12-02T06:16:04+05:30
staged_against: HEAD 3404a973 + index (hash 9daad0caab71 after the triage fixes; the seat read the index at hash 01bdcb03d118, before them)
blast_radius: catastrophic
reviewer: context-blind Sonnet subagent
lens_set: [writer_reader_drift, guard_without_its_mirror, test_passes_for_wrong_reason, fail_direction, record_accuracy, migration_immutability, secrets_in_tree, missing_input]
findings_count: 4
verdict: accepted
verdict_note: 0 P0, 0 P1, 0 P2, 4 P3 (record wording), all accepted and fixed in this commit; triaged by the coordinating session under the founder's standing authorisation of 2026-12-01 for this initiative.
---

# Code Review — OI-538 Landing 4a hermes folds and the migration 196 apply record

Scope: the staged commit on PR #386. It contains the hermes folds (`_shared/schedule_vetoes.ts`, `_shared/cron_run_body.ts`,
the retry, call cap and concurrency in `_shared/schedule_rows.ts`, the `failed` cron rows in both handlers), and
`supabase/migrations/196_schedule_day_rows_v2.sql`. Migration 196 was applied live on 2026-12-02 and is byte-identical
to the reviewed draft, which this commit deletes. The commit also carries the 196 ledger entry and the records (the
diagnose, the plan-review record, the hermes report and the closure ledger).

The seat found no defect in the SQL, the vetoes, the strict body parse or the handlers. What it checked:
- The 196 file's sha256 equals the ledger hash, and the 194 file equals its own ledger hash. The 194 file is a 100%
  rename of its draft.
- The closure ledger counts are correct: 50 entries, all terminal.
- Every `docs/sot_registry.yaml` line range resolves.
- No committed file uses the deleted draft as a live input.
- Tests: 158 Deno and 8 Dart, all passing.
- No user id, email or token appears in an added line.

It could not verify the live results.

## Finding 1 — P3 — record_accuracy
`docs/diagnoses/2026-12-01-server-pushes-follow-the-week-strip-85e99f.md`, the SQL rehearsal section, said "V1-V6"
and "two removed as equivalent (W7, W15)". The cases file has V7, and the script records three equivalents (W7,
W15, W28).
**Fixed:** the section now says "V1-V7", "25 mutants KILLED (W1-W6, W8-W14, W16-W27)" and "three removed as
equivalent", and it names W28.

## Finding 2 — P3 — record_accuracy
The diagnose's tier 7 row said the live cron bodies "are read before the deploy", which reads as not done.
**Fixed:** the read was done on 2026-12-01, read-only, and the diagnose's live-reads note already recorded it. Jobs 13
and 15 send `'{}'::jsonb` and job 20 sends `jsonb_build_object()`; the H-4 strict parse accepts both. The tier row now
cites that read. Only the first ticks after the deploy are still to come.

## Finding 3 — P3 — record_accuracy
The header of `test/sql/schedule_day_rows_v2_local.sh` still described the draft and said "default: the draft".
**Fixed:** the header now says "default: migration 196".

## Finding 4 — P3 — record_accuracy
`docs/reviews/l4a-push-day-rules-bpass.md` cited uncommitted scratch paths as evidence.
**Fixed:** those citations now say "session scratchpad, not committed". The same class turned up in
`docs/audit/2026-12-01-hermes-l4a-push-day-rules.md`, the diagnose's delta-pass heading and the plan's "Hermes folds"
section, and all of those are fixed too. `git grep` over `docs` for `l4a/hermes/` or `l4a/bpass/` now returns 0 hits.
The plan-review record's mention of the 194 draft is history (the file was renamed from it), so it stays.

## Tuning entry
- **2026-12-02** - blast-radius catastrophic - 4 findings (all P3); 0 false_alarm; tuning: none. On an apply-record diff, re-count every case and mutant name against the script itself. Treat a scratch path cited as evidence in a committed record as a record defect, and sweep the whole `docs/` tree for that class.
