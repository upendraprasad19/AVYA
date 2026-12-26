---
bug_id: 02f70d
date: 2026-12-06
batch: oi-624-vote-integrity
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  OI-624 (found by the step 4c Hermes security seat, founder decision 2026-12-06: refuse the owner's own vote with a server rule AND make a vote
  immutable after insert; sybil accounts out of scope). `community_reviews` related the voter to nothing: (1) an owner could vote `approve` on their
  OWN custom food or exercise and the vote counted toward the 10th approve that approves it; (2) a reviewer could UPDATE their own vote row (an approve
  flipped to reject, or a reject flipped to approve, which raises the count without firing the AFTER INSERT trigger); (3) the owner tables' insert
  policies check only `user_id`, so a client chose the row id and voted FIRST on a uuid with no row (nothing to compare), then created the item;
  (4) votes outlive their item (no FK), so a deleted-and-recreated item (the app's ids are v5 of user, kind and lower(name)) inherited the old votes;
  (5) found by review round 3, a single-account bypass: the live policy `users_delete_own` plus the platform grant let one account delete its own
  `public.users` row, which set the owner of its items and the reviewer of its votes to NULL through the ON DELETE SET NULL foreign keys, so its own
  votes were accepted and could be repeated (NULLs never collide on the UNIQUE); (6) a read-then-act race under READ COMMITTED: a delete of the item
  still in flight left the old row visible to the vote trigger and to the purge.
concept: >
  Bug class 2.192 (new): an owner-column guard that does not hold for every route that can change the owner. Siblings: 2.38 (a cross-user read needs a
  scoped door), 2.22 (a trigger side effect aborts the triggering write), 2.47 (a fix's write placed before its own precondition), 2.127 (verify one
  layer further).
sot_registry_entry: community_vote_integrity
writers:
  - { file: supabase/migrations/203_community_vote_integrity.sql, method: "refuse_own_community_vote: BEFORE INSERT trigger function on community_reviews; judges only auth.uid() = NEW.reviewer_id (spoof guard first), reads the item FOR KEY SHARE, refuses a missing or ownerless item (23503) and the owner's own vote (42501); applied live 2026-12-06 17:37 IST (version 20261206120736) with the founder's explicit go", line: 56 }
  - { file: supabase/migrations/203_community_vote_integrity.sql, method: "purge_orphan_community_votes: BEFORE INSERT and BEFORE UPDATE OF id triggers on user_custom_foods and user_custom_exercises; deletes the votes of an id no item row holds (FOR KEY SHARE read)", line: 99 }
  - { file: supabase/migrations/203_community_vote_integrity.sql, method: "REVOKE UPDATE ON community_reviews and REVOKE DELETE ON public.users FROM anon, authenticated", line: 153 }
  - { file: lib/shared/repositories/submissions_repository.dart, method: "castCommunityVote: the ONLY client write of a vote, an .insert(", line: 106 }
readers:
  - { file: lib/shared/repositories/community_vote_refusal.dart, method_or_widget: "isCommunityVoteItemRefusal: 23503 with 'the item does not exist' or 42501 with 'their own item'", line: 1 }
  - { file: lib/features/profile/screens/submissions_screen.dart, method_or_widget: "_CommunityReviewBodyState._vote: drops a refused item, logs the LOW event community_vote_item_refused, no put-back", line: 393 }
  - { file: supabase/functions/promote-community-item/index.ts, method_or_widget: "reads community_reviews with the service role (BYPASSRLS, no JWT): not judged by the trigger, unchanged", line: 1 }
hive_key_prefix: not_applicable
hive_key_formula: "none: a vote is a cloud write only; no Hive key is read or written."
sync_methods: []
restore_methods: []
cloud_table: community_reviews
cloud_columns: "none added or changed; privileges only (UPDATE on community_reviews, DELETE on public.users revoked from anon and authenticated), two new SECURITY DEFINER functions and five triggers."
contract_test_path: test/contracts/community_vote_integrity_migration_pin_test.dart
related_bugs: [c7d4f1, a2d7c5, e5c8a2]
recurrence: >
  Recurrence class 2.192 is new, but three earlier instances share its root. 2.38 (c7d4f1): the cross-user review read needed a service-role door because
  RLS is own-only; here the cross-user relation (voter vs owner) is enforced by a SECURITY DEFINER trigger for the same reason (the voter cannot read the
  owner's row). 2.22: the trigger side effect aborts the triggering write, so the trigger judges only the one case it must and returns first on any other
  (a trusted no-JWT path, a spoofed id, a NULL reviewer). 2.47: the vote-first bypass is the same shape as a fix whose write sits before its own
  precondition: acting BEFORE the row exists defeats a guard that compares against the row. Not a recurrence of 2.1 field drift: no key name changed.
ist_handling: not_applicable — no date key is read or written; the triggers and the revokes touch no timestamp column.
cross_account_guard: >
  The guard IS the cross-account rule: it compares auth.uid() with the item's owner on the server. The spoof guard (a BEFORE trigger runs before RLS) returns
  first for any reviewer_id that is not the caller, so an unvetted id gets the insert policy's answer and never an ownership or existence oracle (harness:
  authenticated and anon, a real and a missing item, the same policy message). The client holds no cached verdict.
provider_invalidations: >
  None: the review screen removes the item from its local list before the call and drops it again when the server refuses (no put-back); nothing else reads a vote.
telemetry_op_types: "LOW event community_vote_item_refused (ErrorTelemetry.logEvent) when the review screen drops a refused item; every other vote failure keeps the existing non-fatal reason submissions_community_vote."
forbidden_patterns_checked: >
  No DROP POLICY and no DROP TRIGGER in the migration (supautils takes ACCESS EXCLUSIVE on 23 live tables for either; pinned); no UPDATE-blocking trigger (the
  FK ON DELETE SET NULL of account deletion is an UPDATE run as the owner and would fire it; the REVOKE does not stop it); no client write of community_reviews
  other than .insert( (pinned in lib/); no Supabase call from a widget (the screen goes through SubmissionsRepository); no change to
  auto_approve_community_item (md5 of pg_get_functiondef 82ed512991d08839ff6deaad93c2eddf unchanged live) or its trigger; no Edge Function deployed; no secret.
proposed_fix: >
  Migration 203 (one DO block, SET LOCAL lock_timeout 5s first, no DROP): (1) refuse_own_community_vote and trg_refuse_own_community_vote (BEFORE INSERT);
  (2) purge_orphan_community_votes with trg_purge_orphan_votes_ins and trg_purge_orphan_votes_id on both owner tables; (3) REVOKE UPDATE ON community_reviews
  FROM anon, authenticated (a vote is immutable after insert; the policy left behind is inert while the privilege is revoked, a no-newer-GRANT tripwire pins
  it); (4) REVOKE DELETE ON public.users FROM anon, authenticated (closes the single-account bypass; beyond the founder's decision, stated in the apply request;
  the delete-account Edge Function deletes through the service role). Client: isCommunityVoteItemRefusal and the _vote catch, shipping with the next APK.
regression_test_planned: >
  test/sql/community_vote_integrity_local.sh (118 checks after the Hermes fold, 115 at the apply, in a throwaway public.ecr.aws/supabase/postgres:17.6.1.084 container at the LIVE shape of the policies,
  grants, FKs, the real auth.uid() and the real suppress triggers; the three defects reproduce BEFORE the migration; background-transaction races on foods and
  exercises C1, C2, C1x, C2x; lock footprint; the inline rollback applied as its own transaction), test/contracts/community_vote_integrity_migration_pin_test.dart
  (whole applied text comment- and whitespace-insensitive, the four exact FOR KEY SHARE statements, the privilege statements, no DROP, exactly one of draft and
  migration, the no-newer-GRANT tripwire (17 flagged grant spellings, 11 allowed ones, policy and item_type CHECK scanners, a raw-text pin of the commented rollback block), lib/ writes community_reviews only through .insert(),
  test/contracts/community_vote_item_refusal_test.dart (the classifier on real PostgrestException values, the reviewer-FK 23503 is NOT a refusal, the _vote wiring).
  MUTATION PROOF (SELF-ATTESTED; helper scripts in the session scratchpad): SQL: 50 mutants of the v7 run, each applied once with the application confirmed, each
  reddens at least one rehearsal case: owner comparison dropped; exercise branch dropped; food reading the exercises table; a DROP POLICY added; no REVOKE UPDATE; no
  REVOKE DELETE on public.users (for authenticated only, and REVOKE ALL); the rollback lacking the users GRANT; default search_path; AFTER INSERT; a NULL owner
  accepted; no lock_timeout and lock_timeout 0 and not first; no DO wrapper; ACL left public (both functions); no ERRCODE; NULL reviewer refused; the
  existence refusal removed, limited to foods, or with the wrong code; unknown type refused; the spoof guard removed, written with <>, or moved after the existence
  check; the purge without its no-row-holds-it test, never for exercises, not scoped by item_type, insert triggers removed, id triggers removed, id trigger
  without WHEN, an any-UPDATE trigger, an AFTER INSERT purge, a non-SECURITY DEFINER purge, existence tested against the wrong table; FOR KEY SHARE removed from each
  of the four reads and the same hidden by an inline comment on the two exercise reads; an executable DROP TRIGGER; an extra REVOKE; Destructive yes; a rollback block
  missing a trigger, granting UPDATE to one role, or uncapped. Earlier rounds ran smaller sets of the same mutants (15 in the first, 51 in the v6 run). Survivors found and fixed on the way:
  two wrong-SQLSTATE mutants (the harness asserted the message only: now SQLSTATE), an unknown-item_type mutant (nothing checked WHICH constraint rejects it), and a
  count pin a comment could fool (101 green with the lock commented out: now exact statements). Equivalent mutant removed: M17 (a redundant v_found after the
  NULL-owner refusal). Client: 4 mutants (the 23503 literal, the return removed, an inverted guard, a bare 23503) all red. PIN TEST (applied once each, the migration
  restored from a cp copy and its ledger hash re-checked after every run): FOR KEY SHARE changed to FOR SHARE (2 red), REVOKE DELETE ON public.users deleted (2 red),
  a DROP POLICY appended (2 red), the draft file reappearing (1 red), a newer migration 204 granting UPDATE on community_reviews (1 red), the lib insert changed to
  .update( (2 red).
  REVIEW (fresh Sonnet seats, never Opus, never the same seat twice; briefs in the session scratchpad): round 1 four seats (P1 spoof-guard oracle; P1 lock footprint
  of DROP; P2 votes outliving items; P2 arbiter block 7; P2 process), round 2 four seats on v3 (no P0 or P1; the READ COMMITTED race, the DO-block lock_timeout, 23
  locked tables so DROP POLICY removed, the client classifier swallowing the reviewer FK), round 3 seat E (SQL B-pass) and seat F (security adversary: P1 the
  single-account bypass through users_delete_own, found by attacking the NULL branch the author called accepted as today), round 4 seat G (ownership-change hunter,
  no new bypass; P3 NULL-owner vote now refused). docs/reviews/oi-624-draft-sql-seat.md, docs/plans/community-vote-integrity.md section 5.
  LIVE APPLY (2026-12-06 17:37 IST, the founder's explicit go "I'll bring the request once CI is green: approved"; CI was green on c9b3535f6): list_migrations read first
  (newest 20261206025647, no 203), mint_migration.sh --stub reserved mig/203, the draft copied over the stub (cmp identical, sha256 622bcef667739366), rehearsed again
  on the numbered file (115 PASS), ONE apply_migration (version 20261206120736, name community_vote_integrity, success). Read back live (SELECT only): the approval
  function md5(pg_get_functiondef) 82ed512991d08839ff6deaad93c2eddf unchanged (md5 of prosrc c548dd2b7fda3e324d8faa8bf2e026e1); five new triggers (tgtype 7 and 19, WHEN old.id IS DISTINCT FROM new.id on the two id triggers); both functions
  SECURITY DEFINER, empty search_path, owner postgres, ACL postgres and service_role only; the three community_reviews policies unchanged; has_table_privilege and
  has_column_privilege UPDATE on community_reviews false for authenticated and anon; DELETE on public.users false for both and true for service_role; SELECT, INSERT, UPDATE
  on public.users and INSERT, SELECT on community_reviews still true; no client EXECUTE on the new functions; users_id_fk_auth validated, CASCADE; 7 votes untouched.
  WRITE-FREE LIVE PROOF (one DO block, ROLE authenticated with the caller's claim, aborted on purpose with RAISE EXCEPTION whatever the outcome, so nothing is stored):
  own vote refused by the trigger (42501, message 'their own item'); a vote on a missing item refused by the trigger (23503, 'does not exist or has no owner'); a spoofed
  reviewer_id answered by the row-level-security policy, not the trigger; a client UPDATE of a vote and a client DELETE of public.users both 'permission denied' (42501). The
  success path (an ordinary reviewer's vote accepted) is not exercised live: it would store a row, and the harness covers it.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "isCommunityVoteItemRefusal and the _vote catch; 4 client mutants red; the repository still only inserts (pinned); flutter analyze --no-fatal-infos whole project clean before the apply commit." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "a vote is a cloud write only; no Hive key is read or written by any part of this change." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "live SELECTs 2026-12-06 (information_schema, pg_policies, pg_constraint, pg_trigger joined to pg_proc): community_reviews has UNIQUE (reviewer_id, item_type, item_id), reviewer_id FK to users ON DELETE SET NULL, three policies; user_custom_foods and user_custom_exercises have own-only select, insert, update and delete policies and user_id FK ON DELETE SET NULL; users_id_fk_auth (public.users.id to auth.users, CASCADE, validated). No column added or changed, so backups/live_schema_columns.json is unchanged (checked, not edited)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-06: 7 community_reviews rows before and after the apply (the purge deletes only votes of an id no item row holds at an item insert; none ran); 0 approve votes of an owner; the approval function md5 unchanged." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "migration 203 applied live (MCP apply_migration, version 20261206120736) with the founder's explicit go; list_migrations after the apply shows it as the newest entry; backups/applied_migrations.json carries entry 203 with sha256 622bcef667739366efdbfd209038abbdc728d29664a3bd09f9a60dbeb00c7983 (dart run scripts/migration_ledger_hash.dart 203) in the same commit as the file; Gate 39 PASS." }
  - { tier: 6, name: edge_function_deploy, status: not_applicable, evidence: "no Edge Function changed or deployed; promote-community-item and get-community-review-items read with the service role and are not judged by the trigger." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "the daily promote_community_item_daily cron reads community_reviews as the service role: a trusted no-JWT path (auth.uid() NULL) that the trigger does not judge and a REVOKE from the client roles does not affect; the harness runs service_role keeping UPDATE." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "pg_policies before and after: three community_reviews policies, unchanged (the update policy is now inert behind the revoked privilege: PostgreSQL checks the table privilege before RLS); users_delete_own left in place and inert for the same reason; the tripwire test names the revival forms; the live has_table_privilege readback is the real alarm." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no bucket or object touched; the lock footprint was measured because supautils locks auth, realtime and storage tables for a DROP, none is dropped." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret read or written." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "trace: reviewer taps approve -> SubmissionsRepository.castCommunityVote .insert -> BEFORE INSERT trigger refuse_own_community_vote -> (own vote 42501 / missing item 23503 / ordinary vote accepted) -> AFTER INSERT trg_auto_approve_community counts approve rows as before -> the client classifies the PostgrestException (isCommunityVoteItemRefusal) and drops the item. The classification needs the message because a bare 23503 is also the reviewer FK. Verified live by the write-free proof above and in the harness by real roles." }
impact_analysis: >
  (1) SCOPE EXTENSION, stated in the apply request: one REVOKE beyond the founder's decision (DELETE on public.users from the client roles). Without it a single account
  bypassed the rule by deleting its own users row. The app never deletes that row from the client (delete-account is an Edge Function with the service role). (2) OI-619
  caveat: the migration protects the COUNT of votes only; an owner who can PATCH approved under RLS update_own needs no vote at all, so the rule is nominal until OI-619 is
  fixed (the same PATCH exists on user_custom_exercises); OI-619 now says so. (3) SYBIL OUT OF SCOPE (founder): a second account made AFTER delete-account can still vote on
  the first account's items one at a time; the cost is sequential accounts, not a free repeat. (4) ROLLBACK is inline and capped (one transaction, lock_timeout 5s): it drops the five
  triggers and two functions and grants UPDATE and DELETE back; it cannot restore the votes the purge already deleted. (5) TWO retryable deadlock edges are stated and accepted
  (a vote against a delete in the opposite order; account deletion against re-creation). (6) A trusted path with no JWT (the cron, the Edge Functions, a postgres session) is not
  judged by the trigger by design. (7) OLDER BUILDS in the field only INSERT votes; a refusal on a gone item falls into their generic catch (a put-back that is refused again),
  so the new client is needed to drop it cleanly; the migration alone is safe for every build. (8) OI-621 interaction: delete-and-recreate by name no longer inherits votes; a shared
  food edited and shared again keeps its id and its votes (unchanged, OI-621 text updated). (9) OBSERVED, NOT FILED (no founder decision, no OI minted): the 12 net.http_*
  functions are executable by anon and authenticated but the net schema is not a PostgREST-exposed schema by the repo's configuration, and email_is_registered(text) is a known
  deliberate function (open_issues.md, seen and deliberately excluded). (10) RESIDUAL, accepted and pinned (Hermes L22 seat): the client roles still hold the DELETE privilege on community_reviews, inert because no DELETE policy exists (live pg_policy: insert, select and the old update policy only); a later CREATE POLICY granting DELETE, UPDATE or ALL there would let one account delete its vote and re-insert it, so the tripwire test also flags such a policy in any migration numbered above 203. (11) HERMES PASS (2026-12-06, four fresh Sonnet seats on the staged apply diff, docs/audit/2026-12-06-hermes-oi-624-vote-integrity.md; 0 P0, 0 P1): folded in this commit: (a) the rollback as ONE `DO` block, because a bare `SET LOCAL` through a tool that wraps or splits statements only warns and the five DROP TRIGGERs would then wait for ACCESS EXCLUSIVE uncapped: `test/sql/community_vote_integrity_rollback_do.sql` (rehearsed in the harness inside BEGIN ... ROLLBACK, applies and restores both privileges, removes the 5 triggers and 2 functions) with a lock-free emergency variant in its header; a hand rollback leaves backups/applied_migrations.json saying 203 is applied, so it needs a ledger note or a migration 204 with the same text; (b) the tripwire read a grant only at the START of a statement and missed a block comment, a `DO`/`EXECUTE` body, quoted identifiers, a table list that contained a `user_*` neighbour, and false-red a grant on another schema's ALL TABLES: it now finds the keyword anywhere, strips block comments and double quotes, reads a comma list table by table and scopes `ALL TABLES` to schema public; (c) a later `CREATE POLICY` giving a client UPDATE or DELETE on community_reviews, and any later statement touching the `community_reviews_item_type_check` CHECK (the vote trigger's unknown-type branch returns the row unjudged and is safe only while the CHECK allows nothing but food and exercise), are flagged; (d) the test header and plan claimed the rollback block was inside the normalized hash: it is `--` comments and is not, so it is pinned on the raw text line by line; (e) the registry range of `_CommunityReviewBody._load` (was stale before this change: 340-391 now). OBSERVED, not changed by this migration: the purge trigger deletes the votes of an id no item row holds even when the item INSERT is then skipped by ON CONFLICT DO NOTHING on the name unique index (only orphan votes are deleted, no live item's votes; a re-insert of the owner's own id would purge the same votes). RESIDUAL filed as an OI by the founder's rule that a review's findings go on the board: the platform default ACL gives anon and authenticated TRUNCATE, TRIGGER and REFERENCES on community_reviews, public.users, user_custom_foods and user_custom_exercises; TRUNCATE bypasses every row trigger and privilege check named here, but PostgREST and pg_graphql do not expose it, so it matters only if a database credential or direct SQL access leaks. (12) B-PASS of the staged apply diff (two fresh Sonnet seats, 2026-12-06; docs/reviews/<hash>-review.md named by the staged-diff hash): 0 P0; one P1 and one P2 and six P3, all folded: P1 (seat 2) the registry parity gate FAILED on the recomputed `_load` range because for a dotted method name it takes the FIRST identifier (`_CommunityReviewBody`, outside 340-391): the entry is now `method: _load`; P2 (seat 1) the tripwire skipped a letter-suffixed follow-up of 203 (`203b_`, the natural place for a re-grant) and any 4-digit number: `isNewerThan203`; P3 a later migration that disables, drops or replaces the vote triggers and functions or recreates the two tables (a fresh table gets the default ACL) is now flagged (`offendingProtectionChanges`); the scanner now reads `public . community_reviews`, an `IN SCHEMA a, public` list, and a policy whose quoted name contains `for select` before the real FOR clause; dynamic SQL built at run time (`EXECUTE format(...)`) and a `--` inside a string literal are a stated limit of a text tripwire (the test header says so; the live has_table_privilege readback after any later migration is the real alarm); a harness check ended in `|| true` and could never fail (now `|| bad`); a test name overclaimed (now the draft is deleted AND the numbered file exists); the bug-class and registry counts (115 at the apply, 118 after the Hermes fold; `castCommunityVote` 106-118). STALE COMMENT, accepted: the applied file's header still says 'DRAFT until the founder's go ... committed as supabase/migrations/<N>_...'; an applied migration is immutable (the ledger hash), so the correction lives here, as it did for migration 201. (13) The founder's device check of the client change comes with the next APK.
---

# Community vote integrity (OI-624, migration 203)

## Writer / reader map

See the front matter. Before: a vote was one INSERT with RLS `auth.uid() = reviewer_id` and nothing relating the voter to the item; the vote row could be UPDATEd by its reviewer;
the item's owner column could be set to NULL by the account deleting its own `users` row. After: the INSERT is judged by `refuse_own_community_vote` (BEFORE, so before RLS: only the
caller's own `reviewer_id` is judged), a vote cannot be changed, a client cannot delete its `users` row, and an item id nobody holds starts with no votes.

## Why the guard judges only auth.uid() = reviewer_id

A BEFORE trigger runs before RLS. A guard that answered "does that item exist, is that id its owner" for any reviewer_id would tell an unvetted caller (even `anon`) whether an item
exists and who owns it, through the difference between the trigger's message and the policy's. Returning first for every other reviewer_id (a spoof, a trusted no-JWT path, a NULL
reviewer) leaves those callers with the policy's answer. The harness runs authenticated and anon, a real and a missing item, and demands the same policy message.

## Why a REVOKE and not a trigger or a DROP POLICY

An UPDATE-blocking trigger would also fire on the foreign-key action of account deletion (an UPDATE run as the owner that sets reviewer_id NULL), blocking deletion. `DROP POLICY` takes
ACCESS EXCLUSIVE on 23 live auth, realtime and storage tables through supautils (measured), so the migration has no DROP of any kind. `REVOKE UPDATE` removes the route; the policy
left behind is inert, and a tripwire test fails a later migration that grants the privilege back.

## The test lessons

1. A fix to a race needs a fixture with a window: the first lock test passed with NO lock because nothing in the guarded stretch awaited; the cases now hold a real background
   transaction open on foods AND exercises.
2. A count pin can be fooled by a comment (101 green with the lock commented out): pin the exact statements.
3. A round that finds the owner comparison correct is not a round that checked every route that can change the owner: the adversarial seat that attacked the NULL branch found the bypass
   two plan reviews and a SQL pass missed.
4. A "recommendation to fold" a finding can go stale against a later fold in the same round (the arbiter block 7 sentence): settle a disagreement between seats by running the shape.
