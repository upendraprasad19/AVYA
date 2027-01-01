---
reviewed_at: 2026-12-05T21:28:43+05:30
staged_against: custom-food-approve-guard (branch off main 0608d4f62), the staged apply commit of migration 201 (staged-diff hash 946d4a95cbae)
blast_radius: catastrophic
reviewer: two fresh-context Sonnet seats (A: live truth and the ledger, SELECT-only against dedsavbjuwgarrhphgnl; B: repo coherence and mirror cases), then a four-seat Hermes pass (docs/audit/2026-12-05-hermes-custom-food-approve-guard.md)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, test_passes_for_wrong_reason]
findings_count: 8
verdict: accepted
verdict_note: no P0, no P1; eight distinct findings (two reported by both seats), seven folded and one accepted as is (the stale pre-apply header comment inside the hash-pinned applied file); no false alarm
---

# Code Review (B-pass) - the apply commit of migration 201, the community-approval guard (programme step 4c, OI-588)

The migration was applied live on 2026-12-05 at 21:17 IST with the founder's explicit go (version 20261205154707); this commit puts the file, its ledger entry and the record updates in the repo and deletes the draft. Two seats reviewed the staged diff; both were read-only, issued SELECT statements only and did not run the rehearsal. Each report was treated as data: every claim that changed the work was checked first.

## Finding 1 - P2 - writer_reader_drift (both seats)
- **file:line:** supabase/functions/promote-community-item/index.ts:138-141
- **claim:** the comment on `isPromotableFood` says the live trigger approves "with no such check (step 4c, OI-588, a migration that needs the founder's go)"; after the apply that is false.
- **verification:** read the file; `grep` of `test/` for the wording: no test pins it.
- **status:** fixed (comment only, rewritten to name migration 201). `deno check --node-modules-dir=none` is clean. The deployed v24 differs from the repo by this comment only.

## Finding 2 - P2 - tense of a claim (seat A)
- **file:line:** docs/audit/open_issues.md, OI-588 PROGRESS
- **claim:** the sentence said the commit "went through" a B-pass and Hermes record that were still running.
- **status:** fixed (present-future tense; the records are written before the merge).

## Finding 3 - P3 - formatting (both seats)
- **file:line:** backups/applied_migrations.json, the new entry
- **claim:** keys at 6 spaces where every earlier entry uses 4.
- **verification:** read the tail with `cat -A`; my own insertion script used `indent=4` under a 2-space prefix.
- **status:** fixed (regenerated with the neighbours' layout; JSON re-parsed equal).

## Finding 4 - P3 - doc drift in an applied file (both seats)
- **file:line:** supabase/migrations/201_...sql:6-9 ("DRAFT until the founder's go ... then committed as ...")
- **claim:** the header still describes the pre-apply state.
- **status:** accepted as is. The file is byte-identical to what ran live and is hash-pinned in the ledger; an applied migration is immutable (supabase/migrations/CLAUDE.md). The correction lives in the diagnose doc.

## Finding 5 - P2 - doc drift (seat B)
- **file:line:** docs/diagnoses/2026-12-05-custom-food-lock-a2d7c5.md (impact lines still saying the migration is a draft; the writers entry cited `line: 28`, a blank line)
- **verification:** read the doc and the migration (`UPDATE` at line 36).
- **status:** fixed (wording and `line: 36`); the doc re-validates.

## Finding 6 - P2 - missing record (seat B)
- **claim:** no `docs/plan-reviews/custom-food-approve-guard.md` in the staged set; the merge gate needs it (catastrophic: `bpass: accepted`, `hermes: accepted`).
- **status:** by design: the record cannot be in the hash of the review it cites, so it is the second commit of this branch (it cites this file and the Hermes report).

## Finding 7 - P3 - test_passes_for_wrong_reason (seat B)
- **file:line:** test/contracts/custom_food_approve_guard_migration_pin_test.dart (header; the "no OTHER migration" check)
- **claim:** the header still says the SQL lives as a draft; the check only matched `create or replace function`, so a later `DROP FUNCTION` plus a bare `CREATE FUNCTION` (the bug-class 2.36 shape) passed it.
- **verification:** read the condition (`t.contains('create or replace function')`); mutated once: a fake `202_zz_mutant_drop_create.sql` containing a DROP and a bare CREATE, applied (file present), the new test went red naming the file, the file was removed.
- **status:** fixed. Any statement naming the function in a migration outside the five known files now fails.

## Finding 8 - P3 (seat B)
- **file:line:** test/sql/custom_food_approve_guard_local.sh (messages and comments that still said "draft")
- **status:** fixed (wording only; no logic changed; the harness still passes all 42 cases against the default file).

## Checked and clean
- Live function text equals the migration body (md5 compared by seat A; `pg_get_functiondef` read again by the Hermes seats); owner `postgres`, SECURITY DEFINER, `search_path=public`, ACL `{postgres=X/postgres,service_role=X/postgres}` and the trigger binding (AFTER INSERT, enabled) as before; the migration row `20261205154707` is the newest.
- Ledger: valid JSON, same keys and order as entry 200, the hash equals `sha256sum` of the file (and `migration_ledger_hash.dart`), `applied_at` (IST) matches the version (UTC).
- Number 201 is free (`refs/heads/mig/201` is this branch's own reservation, made 48 seconds before the apply); no later migration re-creates the function.
- The exercise branch is unchanged; no other function writes `approved`; mirror cases for the new terms (withdrawn, blank, re-share, restore of an approved row, NULL `approved`) are not worse than before.

## Founder triage notes
The live apply was the founder's explicit go of 2026-12-05. Open founder decisions stay on the board: the delete lock (kept as merged, recommendation recorded on OI-588), OI-620, OI-621, OI-624.

## Tuning entry
- **2026-12-05** - blast-radius catastrophic - 8 findings; 0 false_alarm; tuning: none for the skill. Lesson recorded in the diagnose doc: a "no other migration re-creates X" pin must match every statement that names X, not only the spelling its author expected (DROP plus a bare CREATE passed the first version).
