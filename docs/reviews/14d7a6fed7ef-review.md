---
reviewed_at: 2026-11-29T12:20:00+05:30
staged_against: HEAD 2a0c9c71 + index (hash 14d7a6fed7ef after the triage fixes; the seat read the index before them)
blast_radius: catastrophic
reviewer: context-blind Sonnet subagent
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 6
verdict: accepted
verdict_note: 0 P0, 0 P1, 6 P2, all accepted and fixed in this commit; triaged by the coordinating session under the founder's 2026-11-29 "Apply, then merge".
---

# Code Review — migration 193 apply record (OI-348 Landing 3c)

Scope: the staged follow-up that records the live apply of `supabase/migrations/193_progress_photos_free_weekly_cap.sql`
(byte-identical to the draft reviewed with the earlier commits of this branch), the ledger entry, the repoints, and the
hash-bound "successor" exemption in the "no second door" test rule. The seat found no defect in the SQL and no way for
the exemption to admit a second upload door. It ran the two rule-test files (235 passed) and `dart analyze` on the three
staged Dart files (clean). It could not verify the live results, the ledger hash or the live policy set.

## Finding 1 — P2 — writer_reader_drift
- **file:line:** docs/diagnoses/2026-11-26-progress-photos-free-weekly-cap-f3c9a1.md (PROVEN / NOT YET PROVEN)
- **claim:** the sections still listed the rehearsals, apply and live verify as not proven.
- **status:** accepted — split into PROVEN LIVE and NOT YET PROVEN (only Storage's error mapping, a real web upload and two-tab concurrency remain).

## Finding 2 — P2 — writer_reader_drift
- **file:line:** test/sql/progress_photos_free_weekly_cap_rollback_verify.sql header
- **claim:** said a plain run before the apply reads all `ok` as "154's state today".
- **status:** accepted — reworded (comment only).

## Finding 3 — P2 — writer_reader_drift
- **file:line:** lib/features/profile/CLAUDE.md:85
- **claim:** "names the free-cap migration once it exists".
- **status:** accepted — now names migration 193.

## Finding 4 — P2 — asserted_fixture_value
- **file:line:** diagnose doc, lib/features/profile/CLAUDE.md, docs/architecture/functionality-flow.md
- **claim:** "15 mutants / 19 tests"; the rule test has 18 mutants.
- **verification:** counted the `_mutants` entries (18); the file's run reports 22 tests, all passing.
- **status:** accepted — corrected to 18 and 22.

## Finding 5 — P2 — guard_without_its_mirror
- **file:line:** test/contracts/progress_photos_pro_insert_rule_test.dart, the migration 193 `TripwireAllow` reason
- **claim:** the reason's "policies keep their names, commands and roles" had no supporting record in the repo.
- **verification:** re-read `pg_policies` and `pg_trigger` on project dedsavbjuwgarrhphgnl on 2026-11-29: 3 storage policies naming progress-photos, 4 on public.progress_photos, 1 on public.subscriptions, none reading subscriptions; the trigger timings as stated.
- **status:** accepted — the read and its result are now recorded in the diagnose doc. The seat's related open point (could a storage UPDATE policy admit a move into the bucket) was read the same day: the six storage.objects UPDATE/ALL policies are UPDATE-only and limited to avatars or banners.

## Finding 6 — P2 — writer_reader_drift
- **file:line:** diagnose doc frontmatter `writers:` / `readers:`
- **claim:** stale line cites (SQL 171/97/166, Dart 279/381).
- **verification:** grep of the migration and the repository file.
- **status:** accepted — 177 / 100 / 169 / 328 / 462 (301 named for `ensureFreeSlotOpen`).

## Triage notes
All six are text in docs, a test-SQL header comment, or counts. No SQL statement, product code or test assertion changed
after the seat's read, and the applied migration is untouched, so no second seat was dispatched for the fixes. After
them: diagnose validator OK, the two rule-test files 235 passed.

**Full suite before this review** (`sh scripts/run_full_suite.sh`, Windows, on the pre-fix index tree a52c1868, unchanged
during the run): 17442 passed, 241 failed, exit 1 after 10177 s. Compared by per-file counts, not error by error, with
the recorded Windows baseline of clean `main`. Two items were outside it: `past_week_scale_guard_test.dart` (a time
budget; passed alone) and `land_pr_e2e_test.dart`, which had 90 failures against 81 recorded. A control run of that file
on a clean detached checkout of origin/main (1cafb25f) failed 90 tests with the same names, none unique to either run.
Every other file's count equals the recorded one; the per-file counts sum to 241.

## Tuning entry
- **2026-11-29** - blast-radius catastrophic - 6 findings (all P2); 0 false_alarm; tuning: none. For an apply-record diff, re-count every stated mutant/test number and re-open every line cite carried over from the draft.
