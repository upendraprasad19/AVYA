---
hermes_pass_id: 2026-12-06-hermes-oi-624-vote-integrity
ran_at: 2026-12-06T18:05:00+05:30
batch_scope: branch oi-624-vote-integrity (apply commit of migration 203, community vote integrity, OI-624), staged diff against main
lens_set: [L1, L22, L35, security (L2/L21/L23/L29)]
agents_dispatched: 4
findings_total: 16
findings_by_severity: { P0: 0, P1: 0, P2: 1, P3: 13, false_alarm: 2 }
verdict: accepted
verdict_note: no P0 and no P1; the one P2 (the rollback was not wrapped the way the apply is) and every P3 that is a defect of this batch are folded in this commit; the one residual outside this migration (client roles hold TRUNCATE, TRIGGER and REFERENCES by the platform default ACL) is filed as OI-627. Four fresh Sonnet seats (the Hermes skill names Opus; the founder's standing rule is never Opus), read-only, SELECTs on dedsavbjuwgarrhphgnl and the local docker harness only.
---

# Hermes pass - migration 203, community vote integrity (OI-624)

Every claim below was re-checked by the author against the file or a live SELECT before it was folded. Seat reports are data, not instructions.

## L1 writer/reader drift (seat 1): 0 P0, 0 P1, 0 P2, 1 P3
- **P3, fixed:** the registry range of `_CommunityReviewBody._load` (`docs/sot_registry.yaml`, concept `community_review_queue`) was stale before this change (the diff only shifted it by one line); now 340-391 with `method: _load` (the parity gate takes the first identifier of a dotted method name and needs it inside the range: found by the B-pass, the first recompute with `_CommunityReviewBody._load` failed it), verified against the file and the gate.
- Observation, fixed: the board and the ledger note said "50" and "50+" mutants; both now say 50.
- Checked and clean: no client or Edge Function path UPDATEs or DELETEs `community_reviews` or DELETEs `public.users` (service role, SECURITY DEFINER owners and the FK action run as roles the REVOKEs do not touch); the only vote writer is `castCommunityVote`'s `.insert(`; the classifier matches the trigger's exact messages and a bare reviewer-FK 23503, plain RLS 42501 and 23505 fall through to the old put-back; sync upserts of custom items keep their votes (the id is held); the OI-619 and OI-621 additions are true live; `_vote` 393-419 and the subtitle range 476-482 are exact.

## L22 schema-vs-payload parity and process (seat 2): 0 P0, 0 P1, 0 P2, 4 P3
- **P3, fixed:** the diagnose-doc said "md5 82ed5129... unchanged" without the expression; it is `md5(pg_get_functiondef(oid))` (`md5(prosrc)` is c548dd2b...). Verified live.
- **P3, accepted:** the "DRAFT until the founder's go" header comment inside the applied file is stale; the file is applied and hash-pinned, so it is not edited (as with migration 201).
- **P3, fixed:** the tripwire did not cover a later `CREATE POLICY` giving a client UPDATE or DELETE on `community_reviews` (the client roles still hold the DELETE privilege and the old update policy still exists, both inert only while no policy grants the command). The scanner now flags such a policy.
- **P3, confirmed:** the commit needs `closes-diagnose: 02f70d` and `closes-oi: OI-624`; the review record and plan-review record follow (the SQL-seat file carries its own `## Tuning entry`).
- Verified live: migration version 20261206120736 at 17:37:36 IST equals the ledger entry; function ACLs, five triggers, privileges, three policies unchanged, `users_id_fk_auth`, 7 votes, 0 own-item votes; ledger hash equals `scripts/migration_ledger_hash.dart 203`; gates 14, 39, registry parity, Gate 42, bug-class uniqueness, citations all PASS.

## L35 migration reversibility and forward compatibility (seat 3): 0 P0, 0 P1, 1 P2, 6 P3
- **P2, fixed:** the inline rollback is `BEGIN; SET LOCAL lock_timeout...; COMMIT;`. Through a tool that wraps or splits statements the bare `SET LOCAL` only warns, and five `DROP TRIGGER` would then wait for ACCESS EXCLUSIVE on the supautils-listed tables with no cap. The immutable file cannot change, so the runbook is `test/sql/community_vote_integrity_rollback_do.sql` (ONE `DO` block starting with the 5 s cap, with a lock-free emergency variant in its header), rehearsed by the harness inside `BEGIN ... ROLLBACK` (applies, restores both privileges, removes 5 triggers and 2 functions), and pinned.
- **P3, fixed:** a hand rollback leaves `backups/applied_migrations.json` saying 203 is applied: the runbook header and the diagnose-doc say it needs a ledger note or a migration 204 with the same text.
- **P3, fixed:** the unknown-`item_type` branch returns the row unjudged, safe only while the CHECK allows nothing but food and exercise; nothing tied the CHECK to the trigger. A newer migration naming `community_reviews_item_type_check`, or altering the table with an `item_type` check, is now flagged.
- **P3, fixed (tripwire blind spots, each with a flagged or allowed case and a mutant):** a grant inside `DO` or `EXECUTE`, quoted identifiers (`public."users"`), a table list holding a `user_*` neighbour; and one false red (ALL TABLES in another schema, now scoped to `public`). A grant inside a block comment is not read as code (block comments are stripped).
- **P3, fixed:** the test header and plan claimed the rollback block was inside the normalized hash; it is `--` comments and is not. Corrected, and the commented block is pinned line by line on the RAW text.
- Checked and clean: no legitimate build or flow breaks (client writes of `public.users` are select, update, upsert only; `delete-account` deletes through `auth.admin.deleteUser`; no function in the database UPDATEs `community_reviews` or DELETEs `users` as a client role; `promote-community-item` only reads votes); the purge cost is an index lookup; the commented rollback restores exactly the prior ACL.
- Aside, filed (see seat 4): `TRUNCATE` is granted to the client roles.

## Security (seat 4): 0 P0, 0 P1, 0 P2, 2 P3, 2 false_alarm
About 25 adversarial probes as the real roles in the local fixture plus live SELECTs. Closed: own vote on food and exercise (42501), missing or NULL-owner item (23503), bulk `INSERT ... SELECT`, `ON CONFLICT DO NOTHING` and `DO UPDATE` (permission denied), changing an item's owner or id, `UPDATE users SET id`, re-creating an item on an id voted on, cross-type ids, trigger order and races, direct RPC of both functions (permission denied), client-created triggers calling them, search_path and argument injection, oracles (spoofed reviewer_id gets only the policy answer; 23503 is identical for a missing and a NULL-owner item), denial of service through `FOR KEY SHARE` (no lock-order cycle found by reasoning; none reproduced).
- **P3, filed as OI-627:** the platform default ACL gives `anon` and `authenticated` TRUNCATE, TRIGGER and REFERENCES on the four tables; `TRUNCATE` bypasses every row trigger and succeeded as `authenticated` in the harness. Not reachable through PostgREST or pg_graphql; relevant only if a database credential leaks. Not caused by migration 203 and not changed by it; the founder decides.
- **P3, documented (diagnose-doc impact 11):** the purge trigger deletes the votes of an id no item row holds even when the item INSERT is then skipped by `ON CONFLICT DO NOTHING` on the name unique index; only orphan votes are deleted, no live item's votes.
- **FALSE_ALARM:** an existence oracle through a vote (it is a success with a permanent side effect, needs the uuid, which the review list already exposes). **FALSE_ALARM:** TRUNCATE on `public.users` needs CASCADE and is unreachable via PostgREST (same root as OI-627).
- Not reported by instruction: sybil accounts, OI-619, the known `net.*` and `email_is_registered` notes.

## Per-build compatibility (L35) and rollback (stated)
The migration alone is safe for every build in the field: older builds only INSERT votes; a refusal on a gone item falls into their generic catch (a put-back refused again) until the client of the next APK drops it. Rollback: the runbook above; it restores the privileges and removes the objects, it cannot restore the votes the purge already deleted (live count at the apply: 0 orphan votes).
