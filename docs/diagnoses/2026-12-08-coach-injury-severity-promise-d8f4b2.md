---
bug_id: d8f4b2
date: 2026-12-08
batch: oi600-severity-text
status: fixed
blast_radius: platform
symptom: >-
  The coach is told that mild, moderate and severe injuries are handled differently (avoid heavy loading / swap most exercises / drop loading and rest), but the app's
  swap planner gives one swap list whatever the severity, so the coach can promise a change that does not happen (OI-600).
concept: injury_vocabulary_contract
sot_registry_entry: injury_vocabulary_contract
writers:
  - { file: supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts, method: "schema.severity description (the promise)", line: 23 }
readers:
  - { file: lib/features/ai_coach/services/injury_swap_planner.dart, method_or_widget: "InjurySwapPlanner.plan (takes severity, never reads it)", line: 68 }
hive_key_prefix: schedule_
hive_key_formula: "workoutBox['schedule_<IST date>'] (read by the planner; this fix writes no Hive key)"
sync_methods: [none]
restore_methods: [none]
cloud_table: none
cloud_columns: [none]
contract_test_path: test/contracts/coach_injury_severity_one_rule_test.dart
ist_handling:
  - { file: lib/features/ai_coach/services/injury_swap_planner.dart, line: 82, fn: "istDateStr per planned day; unchanged by this fix" }
provider_invalidations: "None: no write."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a: a server prompt string; no per-user read or write changes."
forbidden_patterns_checked:
  - { pattern: "severity ==", absent: true, scope: "lib/features/ai_coach/services/injury_swap_planner.dart" }
proposed_fix: >-
  Founder decision 2026-12-08: fix the wording, not the planner. The severity description now says the swaps are the same for all three and asks for rest and a doctor when
  severe. Parity pair modifyWorkoutForInjury.severity, so DISABLE_COACH_PARITY_TEXT_RULES restores the old text. The severe advice is best effort (a parameter description
  does not override the chat suffix's one-line report; the old text had the same limit).
regression_test_planned:
  - test/contracts/coach_injury_severity_one_rule_test.dart (the real planner over Hive gives one swap and unplaced list for the three severities; the tool file holds the new text exactly)
  - supabase/functions/_shared/parity_text_rules_test.ts (25 tool-text pairs; OFF byte-identical to the pre-3d-iii golden; ON equals the re-captured golden)
  - >-
    MUTATION PROOF (self-attested, applied count checked, files restored): a planner that skips secondary-muscle rows when mild reddens the planner case (1 of 2); a
    planner that returns nothing for a severe knee reddens it too (1 of 2); the old text restored reddens the text case (1 of 2). Before the fix the text case was red and the
    planner case green.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no app code changed; the planner was read and run by the new test." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "one tool string and its parity pair; deno check ai-proxy clean; functions suite 2900 passed, 5 Windows path failures in untouched files (OI-666). NOT deployed yet: the deploy needs the founder's go." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the intent payload still carries severity; the schema is unchanged." }
impact_analysis: >-
  Only the text the model reads for one parameter of one PRO tool changes. No app build, no data, no schema, no payload change. Live after an ai-proxy deploy; until then the
  old promise stays live. OFF switch restores the old text together with every other parity text.
related_bugs:
  - e2b7d4  # OI-538 3d-iii: server texts must say what the app does; the parity-pair mechanism used here
recurrence: >-
  Not a recurrence of a diagnosed severity bug. Same class as e2b7d4 (a server text describing behaviour the app does not have); OI-600 came from the one-rule inventory.
---

# Coach severity levels the app does not have

Plan: `docs/plans/oi600-severity-text.md`. Found on the way and filed, not fixed here: OI-667 (the local injury note is overwritten by the snapshot mirror).

## Live steps

- PR 486 merged 2026-12-09 12:44 UTC by the founder, merge commit `1a727703f`. Since v138 (`49e8d10d7`) the only `supabase/functions` changes were this fix and `consume-day-swap` (a different function), so the deploy changed nothing else.
- `ai-proxy` v138 to v139 on 2026-12-09 on the founder's go ("ship"), from a clean clone of `main` at `1a727703f`, `verify_jwt=false` as before (read live first: v138, false). Dry run first (94 files). `deno check` clean. Smoke: the module's own 401, so it booted.
- Read back through MCP `get_edge_function`: version 139, the new text present twice, the old text once (the switch-off copy in `parity_text_legacy.ts`). The OFF path is `DISABLE_COACH_PARITY_TEXT_RULES=true`; a targeted rollback is the forward deploy of the payload rebuilt from `49e8d10d7` with `verify_jwt=false`.
