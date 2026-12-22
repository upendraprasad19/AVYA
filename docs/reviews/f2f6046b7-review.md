---
reviewed_at: 2026-12-22T21:40:00+05:30
staged_against: f2f6046b7 (base 986721c9d, PR 601)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 15
verdict: accepted
---

# Code Review: f2f6046b7 (integration tests on a throwaway Supabase, OI-632, PR 601)

No P0 or P1. Four P2 to fix, one P2 suspected, ten P3. Seat verdict: accept after fixes. 14 mutations; 7 survived.
Confirm round on the fixes (9c0e69220, same seat): accept, no new P0, P1 or P2; three P3, taken below.

- **F1 P2 - some newer migrations were skipped or misordered** (`local_supabase.sh` `migrate`). Fixed: `scripts/ci/pick_migrations.py`, one order by
  number and letter; a name it cannot place, or a number used twice, stops the job. Six tests.
- **F2 P2 - a migration that touches `cron` would always fail.** Fixed: `supabase/local/cron_stand_in.sql` records jobs and never runs them. Migration 217
  applies on it (PGlite).
- **F3 P2 - the two scripts had no test.** Fixed: the choice of migrations is tested by running it; the job now proves that a call out of the database
  fails; the stop conditions are pinned as text, because they need a real database, which the job is.
- **F4 P2 - OI-632 was closed with a promise it does not keep.** Fixed: the entry says what was and was not delivered.
- **F5 P2 suspected - what only the night sees.** Accepted and written into `docs/architecture/hooks.md`: merged but never applied, merged but not
  deployed, changed by hand on live. Pull requests that change the backend contract still run on live.
- **F6 P3 - objects the dump does not write.** Fixed: table options, inheritance, statistics, rules, collations and sequence options now stop the dump; live has
  none. Comments and grants to other roles stay out, and the script says so.
- **F7 P3 - the mark.** Checked on live: names from 213 on carry their number, and the highest is 218. 218's table is in the file.
- **F8, F9 P3 - gaps in the workflow test.** Fixed: whole lines are pinned, and the fork rule.
- **F10 P3 - the issue was found by its title.** Fixed: by its own label; a cancelled night reports nothing. The owner is a person, so assigning works.
- **F11 P3 - the merge rules.** No change. A contract pull request whose live run never starts could merge; the merge itself then starts one on `main`.
- **F12 P3 - sign-in rules of three functions only.** Fixed: every function in the deploy test's map. Five newer functions are in neither (the
  config file says what to do before testing one).
- **F13 P3 - an ambiguous sentence.** Fixed. **F14 P3 - a registry outage blocks merges.** Written down.
- **F15 P3 - a public repository.** No secret and no personal data in the files. The founder was told what the structure file shows.

- **Confirm round, P3** - the stand-in for `cron` accepts an unknown job, where live refuses it (written into the file; the live job sees it); the proof that
  calls out are blocked was pinned by half its text (now whole).

## Author's mutations of the fixes
Nine breaks (a pipe behind `compare`, the test user's output lost, the fork rule, no newer migration, an unknown name, the order, load errors, the way out,
one sign-in rule). Each reddened a test.

## Tuning entry
- **2026-12-22** - blast-radius platform - 15 findings; 0 false_alarm; tuning: none. The useful brief line was "read the script as bash does, and stub what it calls".
