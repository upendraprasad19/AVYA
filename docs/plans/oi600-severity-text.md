# OI-600: the coach stops promising severity levels (quick fix)

Founder choice 2026-12-08: the quick fix (reword), not the full fix (planner uses severity).
Blast radius: platform. Execution: inline. Branch `oi600-severity-text`.

## Defect

- Writer of the promise: `supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts:22-24`
  (`severity` field description): mild / moderate / severe each promise a different behaviour.
- Reader that should honour it: `lib/features/ai_coach/services/injury_swap_planner.dart:68` takes
  `severity` and never reads it. The only other consumer is `tool_dispatcher.dart:838-841`
  (`_appendInjuryToCoachMemory`, which stores it in the local `coach_memory.injuries` list).

## Change

1. New `severity` description (ON text, in the tool file):

   > "How bad the user says it is. It does NOT change the swaps: mild, moderate and severe get the
   > same swap list, so never say otherwise. When severe, also tell the user to rest that area and
   > see a doctor before training it."

   No "recorded" claim: severity is written only to the local `coach_memory` map on APPLY
   (`tool_dispatcher.dart:1955-1962`) and the snapshot mirror can overwrite that map
   (`sync_service.dart:1518-1521`). The severe advice is best effort: a parameter description is
   not one of the "blocks" the chat suffix lets override its one-line report
   (`captain_manual.ts:739-740`); the old text had the same weakness.

2. Parity pair `modifyWorkoutForInjury.severity` (path `severity`): ON text in
   `_shared/parity_declarations.ts` `PARITY_TOOL_TEXTS`, the old text byte for byte in
   `_shared/parity_text_legacy.ts` `PARITY_TOOL_OLD`. `DISABLE_COACH_PARITY_TEXT_RULES=true`
   restores the old text; no new switch. Update the count (24 to 25) in
   `parity_text_rules_test.ts` and re-capture `testdata/parity_texts_on_3d_iii.json`.
3. Registry (`docs/architecture/coach-one-rule.md`): while OI-600 is OPEN its `OI-600` row stays
   (test T7 requires it: the title carries "(one rule, OI-538 4f)"). Add a second row beside it with
   App rule `lib/features/ai_coach/services/injury_swap_planner.dart` `InjurySwapPlanner.plan`
   (T4 needs an App or Port symbol) and `test: test/contracts/coach_injury_severity_one_rule_test.dart`.
   The commit that closes OI-600 (after the deploy) removes the `OI-600` row.
4. That test:
   (a) real `InjurySwapPlanner.plan` over Hive with days keyed by `istDateStr(now+i)`: identical
   swaps AND unplaced (compared field by field; `InjurySwap` has no `==`) for mild, moderate and
   severe, both lists non-empty. The fixture holds a primary-muscle hit, a secondary-muscle-only
   hit, two or more substitute candidates and one exercise with none, so a "mild = primary only"
   planner reddens.
   (b) the tool file, comments stripped, holds the new severity literal exactly (not merely the
   absence of the three old phrases).
5. Diagnose doc; OI-600 note.

The second registry row's States is "severity changes no swap (the coach text says so)" (it must differ
from the OI row's). Rule 21 mutations, recorded in the diagnose doc: a "mild = primary only" planner,
and the old text restored.

Not changed: the tool description, the schema (severity stays required), the app, the planner.

## Live step

The text is live only after an `ai-proxy` deploy, which needs the founder's own go. Before it:
`git fetch origin main`, diff `HEAD...origin/main -- supabase/functions`, and compare the live
bundle with the payload. Deploy after the merge, from a clean checkout of `main` (as v138 was), with `verify_jwt=false` (as v138 is).

Rollback: forward-deploy the payload rebuilt from the commit the live version matched, with
`verify_jwt=false` (the way diagnose `6c3d9e` records it). NOT the files in
`backups/edge_function_payloads/ai-proxy/` (v4/v5, long stale) and not `--rollback` alone (it sets
`verify_jwt` true). `DISABLE_COACH_PARITY_TEXT_RULES=true` is not a targeted rollback: it reverts
every parity tool text, the manual pairs and the chat suffix lines.

OI-600 stays open on the board until the deploy is done.
