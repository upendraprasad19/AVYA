---
hermes_pass_id: 2026-12-19-hermes-oi606-drop-plateau-risk-score
ran_at: 2026-12-19T14:27:31+05:30
batch_scope: c01a5fb83 (PR #574) plus the draft migration test/sql/drop_plateau_risk_score_draft.sql
lens_set: [L1, L14, L21, L22, L23, L35]
agents_dispatched: 3
findings_total: 9
findings_by_severity: { P0: 0, P1: 0, P2: 0, P3: 9 }
verdict: accepted
---

# Hermes Pass: OI-606, remove coach_memory.plateau_risk_score

Three context-blind seats, two lenses each, **Sonnet** (the founder's standing Sonnet-only rule; a recorded deviation
from this skill's Opus default, as on 2026-09-28). Each seat read the whole shipped files, not only the diff, and
re-read the live database (project dedsavbjuwgarrhphgnl, SELECT only; one rolled-back lock probe).

## Summary
- 0 P0, 0 P1, 0 P2; 9 P3 records (5 distinct), 4 of them false alarms the seats cleared themselves.
- Ship-blockers: none. The one real exposure every seat named is procedural and already gated by the plan: the
  CURRENTLY deployed compute-coach-signals bundle (live v24) sends plateau_risk_score: null in its upsert and would
  fail every user once the column is gone, so the apply waits for the new bundle (version read with get_edge_function).

## Live facts the seats agreed on
- compute_coach_signals_for_user: md5(prosrc) 5a4599c625fbd8d7d7be6354d38404af (= migration 197's body = the draft's
  guard), ACL {postgres=X/postgres,service_role=X/postgres}, SECURITY DEFINER, search_path=public, no other
  overload, no caller but the Edge Function (the cron job only POSTs to the function).
- coach_memory.plateau_risk_score: 0 of 60 rows hold a value; the only dependant is its CHECK; no view, trigger,
  index, policy or other function body names it.
- pg_default_acl (postgres and supabase_admin, schema public, functions) grants EXECUTE to anon, authenticated,
  service_role: the draft's explicit REVOKE is required (rehearsal mutant M1 proves it).
- A multi-statement single string with SET LOCAL + LOCK + SELECT runs over MCP as one transaction.

## Findings by lens
### L1 writer/reader drift (seat A)
- P3 REAL: `compute-coach-signals/index.ts` comment "computes the three signals". Fixed (two).
- No drift: no non-test code names the key; every coach_memory writer sends named keys; readers parse via
  CoachMemory.fromJson or select named columns.
### L35 migration forward-compat / reversibility (seat A)
- P3 PARTIAL: "never apply while an older compute-coach-signals bundle is live" is process-enforced. Kept as the
  plan's version gate plus the immediate one-off invoke reading failed = 0 after the apply.
- Rollback block verified (197 lines 29-157 restore the md5; the column re-adds with the named CHECK).
### L14 data integrity / L22 schema (seat B)
- P3 PARTIAL: backups/live_schema_columns.json:114 still lists the column: regenerated in the apply commit (plan step 4).
- P3 PARTIAL: the draft pin test must be re-pointed in the apply commit: now written into the draft's own DRAFT line too.
- P3 FALSE_ALARM x3: PostgREST after the drop (select * returns fewer keys; named projections exclude it), the
  upsert arbiter (pkey untouched), CI tests against live (none touches coach_memory).
### L21 Edge Function correctness / L23 service-role reach (seat C)
- P3 PARTIAL: the same deploy-before-apply ordering (as L35).
- P3 FALSE_ALARM: DROP+CREATE resets the ACL to the defaults; the same-transaction REVOKE and the exact-ACL
  self-check close it (no window).
- Other importers of _shared/coach_memory.ts keep their live bundles: their old strip sets a key that is never
  present; none writes it. Safe until their next deploy picks up the new file.

## Action items (all terminal)
- [x] comment fixed (L1) - coordinator
- [x] version gate + one-off invoke after the apply (L35, L21): plan steps 2-3 - coordinator
- [x] schema snapshot and pin re-point in the apply commit (L22): plan step 4 and the draft's DRAFT line - coordinator
- [x] verified_clean: the four false alarms above, each cleared by the seat with live evidence

## Self-evolution
- 2026-12-19 / OI-606 / L1 L14 L21 L22 L23 L35 / 9 records, 0 above P3 / 3 Sonnet seats, about 2 minutes each.
  Signal: every seat independently found the deploy-order exposure, and every seat found it already gated. Lesson:
  for a column drop, the old LIVE bundle of the one writer is the exposure, not the tree; a seat that reads
  backups/edge_function_payloads/ sees what the live bundle sends.
