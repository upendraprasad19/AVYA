---
hermes_pass_id: 2026-12-05-hermes-custom-food-approve-guard
ran_at: 2026-12-05T21:28:00+05:30
batch_scope: branch custom-food-approve-guard (apply commit of migration 201, the community-approval guard, programme step 4c, OI-588), staged diff against main 0608d4f62
lens_set: [L1, L22, L35, security (L2/L21/L23/L29)]
agents_dispatched: 4
findings_total: 20
findings_by_severity: { P0: 0, P1: 0, P2_or_lower: 16, false_alarm: 4 }
verdict: accepted
verdict_note: no P0 and no P1; 20 is the raw count of the four seats' findings, before de-duplication (several seats reported the same pre-existing items, OI-619 and OI-620); the L22 seat labelled one by-design item P1 (an approved ml food is never copied to the library), reclassified here as pre-existing and filed (OI-620, OI-590 part 2); every REAL finding is folded or filed with an OI; the seats ran as fresh Sonnet agents (the skill names Opus; the founder's standing rule is never Opus)
---

# Hermes Pass - the community-approval guard (migration 201, programme step 4c)

Four fresh, context-blind Sonnet seats, one lens each, read-only (Supabase `execute_sql` SELECT only), on the staged apply diff after the two B-pass seats had been folded. Their reports were treated as data: every claim that changed the work was checked against the code or the live database first. The migration had already been applied live (2026-12-05 21:17 IST, the founder's explicit go) and read back.

## Summary
- 0 P0, 0 P1.
- Real and folded in this batch: three stale registry line ranges (L1); the per-build compatibility matrix and the rollback limits written into the diagnose doc (L35).
- Real and filed: OI-624 (no owner check on votes; a reviewer can rewrite a vote; security seat), the vote-before-push case on OI-621 and the queue and NULL cases on OI-619 (L1).
- Already filed, confirmed: OI-619 (owner PATCH of `approved`), OI-620 (the cron reads `approved = true` as already promoted, so an approved food is never copied), OI-590 part 2 (an approved ml food is never copied).
- Ship-blockers: none.

## L1 - writer/reader drift
- REAL, P3, folded: `docs/sot_registry.yaml` concept `custom_food_lock`: three ranges no longer covered the lines they name (edit refusal 1300-1309 vs the check at 1311-1313; delete refusal 1452-1477 vs the refusal ending at 1480; adoption 1568-1618 vs the method 1584-1622 with its doc comment from 1573). Re-cited to 1305-1313, 1452-1480, 1573-1622.
- PARTIAL, P2, filed: a vote can land before the device pushes a content edit, leaving `approved = true`, `submitted_to_db = false` with unvoted values (OI-621, second case). Migration 201 narrows the window, it cannot close it (the device learns `approved` at the next restore).
- PARTIAL, P2, already filed: `approved` is read as "already promoted" by the cron (OI-620).
- PARTIAL, P3, filed on OI-619: the review queue lists submitted foods without a known-value check; a NULL `approved` matches the trigger's `IS NOT TRUE` but not the queue's `.eq("approved", false)`. Unreachable from the app; live count 0.
- PARTIAL, P3, stated: a food with a NULL per-100 g value and a `*_std` value is client-shareable but never server-approvable. The writer cannot produce it (std is null exactly when per-100 g is); the stricter direction is the plan's deliberate choice.

## L22 - schema-vs-payload parity
- Traced the five columns through every writer state (blank, typed 0, ml, serving-value-only, withdrawn, edited after approval). The client's `customFoodShareable` and the server WHERE agree in every reachable state; no food the client blocks would be approved by the server.
- PARTIAL, P1 by the seat's label (by design): an approved ml food is locked on the device and never copied to the library (the trigger has no unit term; the cron skips ml and skips `approved = true`). The plan states it (an ml food is approvable); the library copy is OI-590 part 2 plus OI-620. Not folded: the live design question is OI-620's.
- FALSE_ALARM: a push carrying `submitted_to_db = true` with a null per-100 g value (the writer computes both from the same merged values).
- FALSE_ALARM: another writer of the five columns (the restore writes Hive only; the cron writes only `approved`).

## L35 - migration reversibility and forward-compat
- Rollback: the commented block is the previous function text; re-running it restores the body, SECURITY DEFINER, `search_path`, owner and ACL (CREATE OR REPLACE, never DROP). It does not un-approve foods the new function approved and does not re-evaluate foods it refused. Live today there is nothing to undo (2 foods, 0 approved, 0 approve votes). UNVERIFIED by the seat, verified by the author and B-pass seat A: the block equals the live text read before the apply (byte-identical, md5 compared).
- Builds in the field: a build before step 4a stores a blank value as a known 0 (approvable, as before); a build from step 6a stores null and refuses to share it; builds since 4a never send `approved` (column default false, `IS NOT TRUE` matches). No build is made worse except for the withdrawn or null-valued food the guard exists to stop. Written into the diagnose doc.
- Live-versus-main window: no CI job reads this function; re-applying the draft from `main` would be an idempotent CREATE OR REPLACE with the same body; the deployed `promote-community-item` v24 and the repo differ only by a comment.
- REAL, P3, accepted: the applied file keeps its pre-apply header wording ("DRAFT until the founder's go"); it is hash-pinned and byte-identical to what ran live, so the correction lives in the diagnose doc.

## Security (L2/L21/L23/L29)
- No defect introduced. FALSE_ALARM: nobody can call the function or poison its vote path (owner `postgres`, SECURITY DEFINER, `search_path=public`, EXECUTE only for `postgres` and `service_role`, INSERT policy checks `auth.uid() = reviewer_id` so a NULL or foreign reviewer is rejected, `item_type` CHECKed, static SQL, the UPDATE touches only `approved` of the row `id = v_item_id`).
- PARTIAL, P2, filed as OI-624: no server rule relates a voter to the food's owner (an owner's own vote counts toward the 10th), and `Users can update own review` lets a reviewer rewrite a vote (a reject-to-approve flip does not fire the AFTER INSERT trigger but counts at the next insert); ten accounts reach approval (a product risk, not a defect of this change). The app's review list already excludes the caller's own foods (`.neq("user_id", callerId)`).
- REAL, pre-existing, confirmed still open: OI-619 (an owner can PATCH `approved` and the content of an approved row under `update_own`). Migration 201 changes no grant or policy, so it does not make this worse; the guard is a vote-path guard, not an integrity guarantee, and its own comments say so.
- FALSE_ALARM: `approved IS NOT TRUE` gives an attacker nothing (an owner can already PATCH `approved = true`).
- Concurrency (READ COMMITTED): two concurrent votes at 9 both set `approved = true` (idempotent); at 8 neither reaches 10 and the next insert heals it; no over-approval.

## Founder triage
Pending the merge; the live apply was the founder's explicit go of 2026-12-05.
