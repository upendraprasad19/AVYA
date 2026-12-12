---
reviewed_at: 2026-12-06T16:40:00+05:30
staged_against: oi-624-vote-integrity (the DRAFT test/sql/community_vote_integrity_draft.sql, v5 to v6, before it became migration 203)
blast_radius: catastrophic
reviewer: three fresh-context Sonnet seats in rounds 3 and 4 (E SQL B-pass, F security adversary, G ownership-change hunter), read-only, SELECTs on dedsavbjuwgarrhphgnl and copies of the local harness; rounds 1 and 2 (eight seats) are in docs/plans/community-vote-integrity.md section 5
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, test_passes_for_wrong_reason]
findings_count: 9
verdict: accepted
verdict_note: one P1 (single-account bypass) found by seat F and folded before any apply; no P0; this file reviews the DRAFT before the founder's go and is not the review of the apply commit (that one is the hash-named file in docs/reviews/ cited by the plan-review record)
---

# Code Review (B-pass, SQL seats) - the vote-integrity draft (OI-624, migration 203)

The seats wrote nothing and ran SELECT statements and the local harness only. Their reports were treated as data and every finding was re-run by the author before it was folded.

## Finding 1 - P1 - guard_without_its_mirror (seat F)
- **file:line:** test/sql/community_vote_integrity_draft.sql (v5), the owner comparison of `refuse_own_community_vote`
- **claim:** the live policy `users_delete_own` and the platform grant let one account delete its own `public.users` row; every foreign key to it is ON DELETE SET NULL, so its items' `user_id` and its votes' `reviewer_id` become NULL, a NULL owner never equals the voter, and NULL reviewers never collide on the UNIQUE: ten approve votes from one account.
- **verification:** reproduced by the seat in a harness copy and read live by the author (`pg_policies`, `has_table_privilege`).
- **status:** fixed. `REVOKE DELETE ON public.users FROM anon, authenticated` in the same migration; harness cases (refused for both roles, item keeps its owner, own vote still refused, service_role keeps DELETE); `users_id_fk_auth` checked and added to the readback; the vote trigger also refuses a NULL-owner item.

## Finding 2 - P2 - test_passes_for_wrong_reason (seat E)
- **claim:** the exercise-side `FOR KEY SHARE` reads were protected only by a literal count a comment could fool (101 green with the lock commented out).
- **status:** fixed. The four reads are pinned as exact statements and the exercise twins of both races are harness cases (C1x, C2x).

## Finding 3 - P2 - test_passes_for_wrong_reason (seat E)
- **claim:** the plan said every UPDATE form is refused; nothing pinned it.
- **status:** fixed. `UPDATE`, `UPDATE ... FROM`, `MERGE`, `ON CONFLICT DO UPDATE` and `SELECT ... FOR UPDATE` are harness cases.

## Finding 4 - P2 - blast_radius_mismatch (seat F)
- **claim:** the revival tripwire for the revoked UPDATE missed four of five forms (column-level GRANT, ON ALL TABLES, ALTER DEFAULT PRIVILEGES, PUBLIC).
- **status:** fixed. The tripwire scans every spelling and the live has_table_privilege readback is named the real alarm; ten flagged and seven allowed spellings are test cases.

## Finding 5 - P3 - docs drift (seat F)
- **claim:** the plan contradicted itself on guessable ids (2.1a against 2.1b).
- **status:** fixed (reworded).

## Finding 6 - P3 - blast_radius_mismatch (seat E)
- **claim:** two new deadlock edges (a vote against a delete in the opposite order; account deletion against re-creation) and the rollback's inability to restore purged votes were unstated.
- **status:** fixed (stated in the plan, the diagnose-doc and the apply request); accepted as retryable.

## Finding 7 - P3 - guard_without_its_mirror (seat G)
- **claim:** a vote on an item whose owner is NULL was accepted "as today"; the stated reason (stalling approval of deleted users' items) is false for the app, because the review list `.neq("user_id", callerId)` never offers a NULL-owner item.
- **status:** fixed. The trigger refuses a NULL-owner item (23503); harness case and a mutant (the redundant `v_found` mutant became equivalent and was removed).

## Finding 8 - P3 - docs drift (seat G)
- **claim:** `users_id_fk_auth` (public.users.id to auth.users, CASCADE) is what stops a stale JWT re-creating a deleted users row; it was not cited.
- **status:** fixed (cited in the plan section 2.2a and added to the readback).

## Finding 9 - P3 - blast_radius_mismatch (seat G)
- **claim:** the cost of the sybil decision (a second account made after delete-account) was unstated.
- **status:** fixed (plan 2.8(2), the diagnose-doc impact analysis). Seat G otherwise enumerated every client route to change the owner or identity of a row in `community_reviews`, `user_custom_foods`, `user_custom_exercises`, `public.users` and `auth.users` and found no further bypass; outside this unit it noted `email_is_registered(text)` (a known deliberate function) and the `net.http_*` functions executable by the client roles (the `net` schema is not PostgREST-exposed by the repo's configuration): no OI minted without a decision.

## Founder triage notes
None. The founder's decision of 2026-12-06 set the scope; Finding 1's `REVOKE DELETE ON public.users` goes beyond it and was named in the apply request.

## Tuning entry
- **2026-12-06** - blast-radius catastrophic - 9 findings; 0 false_alarm; tuning: none. Lesson recorded in bug class 2.192: a seat that attacks the branch the author called "accepted as today" (the NULL owner) found what two plan reviews and a SQL pass missed.
