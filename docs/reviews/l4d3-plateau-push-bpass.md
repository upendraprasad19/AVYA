---
reviewed_at: 2026-12-02T20:16:00+05:30
staged_against: the uncommitted working tree on origin/main 70d9f4c7 (seats A and B, before the migration's live apply); 759c4d6f (fix-round seat C, PR #398)
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats; context-blind; mutations restored byte for byte)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input]
findings_count: 13
verdict: accepted
verdict_note: no P0 or P1 in any seat; every behaviour finding fixed with a test and a red mutant, the rest stated in the diagnose; seats A and B ran before migration 199 was applied, as supabase/migrations/CLAUDE.md asks; the founder was not asked to triage (standing authorisation for this programme)
---

# Code Review (B-pass) - OI-538 Landing 4d-iii, PR #398

**Seat A** reviewed the handler, its tests and fake, and the PRO split (it could mutate `plateau-alert/index.ts` and
`_shared/subscription.ts`). **Seat B** reviewed the migration draft and its docker rehearsal (mutated copies only), the
docs and the registry. **Seat C** (fix round, on `759c4d6f`) reviewed only what the A/B fixes changed.

No seat found a push the app would not make, a second push for one plateau or in one day, a write in a dry run, or a
client role able to read or write `plateau_notices`.

## Seat A (handler, tests, fake, PRO split)

### A1 - P2 - guard_without_its_mirror
- **file:line:** `supabase/functions/plateau-alert/index.ts` run status, `(c.pro_users > 0 && c.reached === 0)`
- **claim:** no test reached the zero-reached term; its removal stayed green (a budget spent before any user ends
  `success`).
- **status:** fixed - "the budget spent before any user" test; mutant red.

### A2 - P2 - guard_without_its_mirror
- **file:line:** `index.ts` chunk-level budget break (`users_not_reached += users.length - i`)
- **claim:** no test cut between chunks (one chunk of 3 users); `+= 0` stayed green.
- **status:** fixed - `chunkSize` seam; "a budget cut between chunks" test; mutant red.

### A3 - P2 - writer_reader_drift
- **file:line:** `docs/sot_registry.yaml` cites into `_shared/subscription.ts` (`readProState`, `fetchLatestActiveEndByUser`)
  and `plateau-alert/index.ts` (`notification_prefs` import, the readers range)
- **claim:** two of five subscription cites were not shifted by the +11 hunk; the import line was `:44`, the range end stale.
- **status:** fixed - every cite remapped through the hunks (seat C re-verified).

### A4 - P2 - vacuous test
- **file:line:** `index_test.ts` "a free user is never scanned or pushed"
- **claim:** it seeded no free user.
- **status:** fixed - an expired row and an active row with a past end date; mutants dropping either PRO filter are red.

### A5 - P3 - dead code
- **file:line:** `index.ts` `held.delete` after a cleanup
- **claim:** a cleared lift is never in `flat`; the delete cannot change the pick.
- **status:** fixed - removed (seat C proved the claim from `plateauScanOf`).

### A6 - P3 - missing_input
- **file:line:** `index.ts` `wouldFail`
- **claim:** every turn throwing ends `success`.
- **status:** fixed - term added, then merged by C1.

## Seat B (migration, rehearsal, docs, registry)

### B1 - P2 - writer_reader_drift
- **claim:** the same two subscription cites as A3.
- **status:** fixed (A3).

### B2 - P2 - guard_without_its_mirror
- **file:line:** the draft's `GRANT SELECT, INSERT, DELETE ... TO service_role`
- **claim:** Supabase's default privileges already give service_role ALL; the GRANT narrowed nothing and its check could
  never fire (a "SELECT only" mutant survived).
- **status:** fixed before the apply - `REVOKE ALL ... FROM service_role` first; the self-check forbids UPDATE /
  TRUNCATE / REFERENCES / TRIGGER for service_role; mutants red.

### B3 - P2 - guard_without_its_mirror
- **claim:** the self-check and the script tested only SELECT / INSERT (/ DELETE) for anon and authenticated; an UPDATE +
  TRUNCATE grant to anon and a partial REVOKE survived.
- **status:** fixed before the apply - the self-check loops over every table privilege; script mutants red.

### B4 - P3 - missing_input
- **claim:** `CREATE TABLE IF NOT EXISTS` with a different existing shape passes silently.
- **status:** fixed before the apply - the self-check asserts the PK `(user_id, lift_key)` and `pushed_at timestamptz NOT
  NULL`; mutants red.

### B5 - P3 - wording
- **file:line:** `docs/architecture/ai.md`
- **claim:** "never shows plateau_alert" is true only for new sends.
- **status:** fixed - reworded.

## Seat C (fix round, 759c4d6f)

### C1 - P2 - function_exception_swallow / missing_input
- **file:line:** `index.ts` run status
- **claim:** one user unavailable and one throwing satisfied neither "every reached user" term; the run ended `success`.
- **status:** fixed - one sum `scan_unavailable + user_failed === reached`; mixed test; three mutants red.

### C2 - P3 - guard_without_its_mirror
- **file:line:** `supabase/migrations/199_plateau_notices.sql` self-check
- **claim:** `has_table_privilege` misses a column-level grant and the PG17 `MAINTAIN` privilege.
- **status:** stated - the file is applied and immutable; live read after the apply: no column privilege and no MAINTAIN
  for anon or authenticated (diagnose "Stated").

## Founder triage notes
Not asked (standing authorisation for this programme, 2026-12-02); every finding is fixed or stated as above.

## Tuning entry
- **2026-12-02** - blast-radius platform - 13 findings; 0 false_alarm; tuning: running the B-pass on a working tree BEFORE a migration's live apply caught two grant holes the docker rehearsal could not see (Supabase default privileges make an additive GRANT a no-op); a later seat on the fix round found a mixed-state gap between two "every user" status terms written separately.
