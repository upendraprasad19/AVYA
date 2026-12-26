---
reviewed_at: 2026-12-19T14:25:18+05:30
staged_against: c01a5fb83
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, test_strength, doc_accuracy]
findings_count: 3
verdict: accepted
verdict_note: accepted by the coordinator 2026-12-19: 2 fixed, 1 verified clean; CI on PR 574 is the full-suite gate.
---

# Code Review - c01a5fb83 (OI-606, drop plateau_risk_score)

Deploy-order safety (the focus): verified. After the merge, compute-coach-signals first and the drop second is safe.
- Code that names the key: nothing in lib/ or supabase/functions (non-test); only comments, the retired-field tests, and frozen backups/edge_function_payloads (old bundles of other functions carry only the TYPE field and the local strip `{...stored, plateau_risk_score: null}`; neither reaches the DB).
- Every coach_memory writer sends named keys: _shared/coach_memory.ts upsertCoachMemory (patch built by name at daily-snapshot 396/567/623, proactive_dedup 93, compute-coach-signals 79), sync_coach.dart:333 (putIfPresent list). No spread of a fetched row into an upsert (fetchCoachMemory select * is only read: render, daily-snapshot response, ai-proxy).
- Readers: restore_reads.ts:114 and sync_coach.dart:931 use fixed column lists; re-engagement:143 a fixed list; founder_digest a fixed list; daily-snapshot returns select * (no key after the drop); the app parses it through CoachMemory.fromJson (sync_service.dart:1559), which ignores it.
- Live (SELECT only, project dedsavbjuwgarrhphgnl, 2026-12-19): no function body, view, trigger, policy or index names the column; the only dependency is CHECK coach_memory_plateau_risk_score_check (dropped with the column); 0 of rows hold a value; the live function is the 3-column one with md5 5a4599c625fbd8d7d7be6354d38404af, SECURITY DEFINER, search_path=public, ACL {postgres=X/postgres,service_role=X/postgres}, exactly what the draft's guards assume; no column-level ACL.
- Rehearsal rerun from my scratch clone: main, G1, G2, R1 green, 10 of 10 mutants killed. Draft SQL read in full: body is 197's with two return lines changed (pin test), REVOKE/GRANT correct, self-check correct, rollback line range "197 lines 29-157" is accurate (CREATE at 29, GRANT at 157).
- Old Hive copy / old daily-snapshot answer: fromJson ignores the key, so every reader (readFromBox, mirror, coachMemoryForContext) drops it. Behaviour for the coach prompt is unchanged from before (the key was removed there already).

## Finding 1 - P2 - test_strength
- **file:line:** supabase/functions/compute-coach-signals/index.ts:123-151 (no test file exists in the directory)
- **claim:** The commit's central deploy-order claim, "it reads the two scores by name, so it works with the old three-column function and the new two-column one", has no behavioural test. The only protection is the source-grep test plateau_risk_score_removed_test.dart (a code line may not name the field). A change that makes computeSignalsForUser read the RPC row by position (for example `Object.values(data[0])`, or destructuring an array), or that drops `pro_upgrade_probability`, passes every test. The commit message's "key back in the job's upsert (1 red)" mutation only exercises the grep. The directory has no index_test.ts (index.ts calls Deno.serve at import, so computeSignalsForUser is not exported).
- **verification:** `ls supabase/functions/compute-coach-signals` shows index.ts only; `grep -rln computeSignalsForUser supabase test` hits only the grep test. Mutate `r.pro_upgrade_probability` to `Object.values(r)[1]` in a clone: with the 3-column live function it would send plateau (NULL) into pro_upgrade_probability; nothing reddens.
- **suggested-fix:** export computeSignalsForUser (or move it to a _shared file) and add a Deno test with a fake client that returns the 3-column row and the 2-column row and asserts the same two-key result; or state in the plan that this window is covered only by the live post-deploy check (one cron run, `coach_memory.pro_upgrade_probability` distribution) and record that check.
- **status:** fixed: the per-user read moved to `compute-coach-signals/signals.ts` (exported) with `signals_test.ts` (old three-column row, new two-column row, reordered columns, no row, rpc error); mutants: `return { ...r }` (1 red), a positional read (1 red).

## Finding 2 - P2 - doc_accuracy
- **file:line:** test/sql/drop_plateau_risk_score_draft.sql:7 (the DRAFT note) and test/contracts/drop_plateau_risk_score_draft_pin_test.dart:25-31, :33
- **claim:** The apply instructions say "commit file + ledger + schema snapshot together, deleting this draft". They do not say what happens to the pin test and the rehearsal script, and both break at that step. The pin test reads the draft at the top of main() (`File(_draft).readAsStringSync()`), so once the draft is deleted the whole file throws; its first test also asserts that NO file under supabase/migrations contains the text `drop_plateau_risk_score`, which the numbered migration file (named `<n>_drop_plateau_risk_score.sql`, and whose Intent line and guards carry the text) will violate. drop_plateau_risk_score_local.sh defaults to the draft path (the note names `F=<file>` for the rehearsal, so that part is covered). A CI red or a hand-edit of tests lands on the apply commit, the commit that has the least slack (live apply already done).
- **verification:** read the pin test lines above; `grep -c drop_plateau_risk_score test/sql/drop_plateau_risk_score_draft.sql` > 0 and the migration is a byte-for-byte copy.
- **suggested-fix:** add to the DRAFT note (and the plan) that the apply commit also repoints the pin test at the numbered file (drop the "no migration carries this" test and the `-- DRAFT:` assertion) and the .sh default path, or make the pin test tolerate either location now.
- **status:** fixed: the draft's DRAFT line now says to re-point the pin test (draft path, "ONE applied migration") and the rehearsal's default F= in the apply commit (the plan's step 4 already listed it).

## Finding 3 - P3 - writer_reader_drift
- **file:line:** lib/features/ai_coach/services/tool_dispatcher.dart:1998-2018 (read-modify-write of the raw Hive map)
- **claim:** The test and the doc say an old Hive copy "loses the key in fromJson". That is true only for a path that goes through CoachMemory.fromJson then writeToBox. `_appendInjuryToCoachMemory` reads the raw Map, adds injuries, and writes the raw Map back, so a stale `plateau_risk_score` stays in Hive until the next daily-snapshot mirror. Harmless today: every reader of the box (readFromBox, coachMemoryForContext) parses through fromJson, and I found no raw reader (`grep "get('coach_memory')" lib` shows only this writer and readFromBox). It matters only if a raw reader is ever added.
- **verification:** `grep -rn "get('coach_memory')" lib` as above.
- **suggested-fix:** none needed; optionally word the test comment as "a parsed copy" rather than "the Hive write".
- **status:** verified_clean: every reader of `coachBox['coach_memory']` parses through `CoachMemory.fromJson` (snapshot builder, readFromBox); the injury append keeps unknown keys on purpose (raw map patch), so a stale key can sit in Hive until the next daily-snapshot mirror replaces the map; it never reaches a prompt or the cloud. No change.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-19** - blast-radius platform - 3 findings; 0 false_alarm; tuning: none (the deploy-order trace was clean; the useful probe was grepping every coach_memory writer for spreads of a fetched row and reading the live catalog for dependants).
