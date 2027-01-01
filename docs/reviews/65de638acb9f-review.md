---
reviewed_at: 2026-12-11T22:03:25+05:30
staged_against: 65de638acb9f
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill (one context-blind seat on the staged diff)
lens_set: [writer_reader_drift, blast_radius_mismatch, secrets_in_tree, missing_input, asserted_fixture_value]
findings_count: 3
verdict: accepted
verdict_note: the apply commit of migration 207_streak_settle (OI-674, PR 501). The tier is catastrophic by content (SECURITY DEFINER in a file under supabase/migrations). The SQL itself was reviewed as the draft test/sql/streak_settle_draft.sql in docs/reviews/a56f8ff6b-review.md (five seats, 28 findings); this review is of the staged diff that moves it, records the apply and repoints the documents. Triage by the author; the founder gave the apply and merge go ("Yes, apply and merge", 2026-12-11) and has not read this file.
---

# Code Review - 65de638acb9f (migration 207 applied)

Full suite for this commit: CI was green on the parent 62adf1cd8 (the same Dart code and the same SQL but for one header line); this commit changes no Dart. The contract tests that read the moved file, the ledgers and the column snapshot were run on the staged tree (788 tests green), the local harness passed on the exact migration file before the apply (116 checks), and CI runs again on the PR before the merge.

## Finding 1 - P2 - writer_reader_drift
- **file:line:** docs/sot_registry.yaml (writer entry of supabase/migrations/207_streak_settle.sql)
- **claim:** the entry's method text still said "a draft until the founder's apply go".
- **verification:** git grep --cached -n "a draft until" docs/sot_registry.yaml
- **status:** accepted - fixed

## Finding 2 - P3 - asserted_fixture_value
- **file:line:** supabase/migrations/207_streak_settle.sql:2
- **claim:** the header says three new functions; the file creates four.
- **verification:** git show :supabase/migrations/207_streak_settle.sql | sed -n 2p
- **status:** accepted - not edited (an applied migration is immutable); stated in the diagnose doc; the ledger note says four

## Finding 3 - P3 - records
- **file:line:** docs/audit/2026-12-11_streak_freeze_server_settle.closure.yaml:3
- **claim:** the header comment said 24 findings; there are 28.
- **status:** accepted - fixed

## Checked clean
- Byte identity: the staged migration differs from the reviewed draft at 62adf1cd8 in exactly one line (the Linked diagnose-doc header); 550 lines both.
- The four header tags, Destructive no for every top-level statement, the inline rollback complete and in a correct order with the four-argument signatures.
- backups/applied_migrations.json entry 207: shape of entry 206, hash equal to the sha256 of the staged file, every fact of the note against the file (116 checks, 82 mutants, ACLs, columns, table).
- backups/live_schema_columns.json: user_progress 25 to 27 columns, streak_settle_config added, keys sorted, nothing else.
- No cite points at the removed draft path as if it existed; the three line cites of the migration file match.
- The closure ledger's 34 entries each carry their companion key; no secret-shaped literal; no unrelated file.

## Founder triage notes

## Tuning entry
- **2026-12-11** - blast-radius catastrophic - 3 findings; 0 false_alarm; tuning: none. A migration reviewed as a draft still meets this gate at its apply commit when the file holds SECURITY DEFINER; plan one cheap seat on the move itself (byte identity against the reviewed draft, the ledger note's facts).
