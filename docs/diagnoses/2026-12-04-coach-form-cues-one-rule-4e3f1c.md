---
bug_id: 4e3f1c
date: 2026-12-04
batch: coach-parity-l4e-iii
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative, defects E4 and E8), not reported by a user. (E4) The
  coach tool getFormCues answered form questions by its own rule: after the exact name and an alias it ran a PARTIAL
  `%name%` stage the app never has (so "Lat Stretch" answered with "Kneeling Lat Stretch"), it returned the stored
  `coaching_cues` / `common_mistakes` arrays as they are (no ';' split, no trim, no blank drop: the app's panel shows
  them split and trimmed), and never returned the breathing cue or warm-up the app's FORM & CUES panel shows (its header
  said the columns did not exist; migration 198 added them). Its alias stage failed OPEN into the partial stage, so a
  failed read could answer with a different exercise. (E8) getExerciseHistory was PRO-only; founder decision 1 makes
  exercise history free (the app shows it to every user).
concept: >
  A second derivation of what the app already decides (the initiative's class). getFormCues now finds a row as the
  app's ExerciseRepository.getByExactName does (exact name, else an alias; no partial stage) and parses it through
  `_shared/exercise_cues.ts`, a port of the app's ONE parser exerciseCuesOf, with ONE fixture both languages run. A
  failed or capped alias read throws (execution_failed) instead of answering "no saved cues" for a name a row may carry.
  getExerciseHistory is tier free.
sot_registry_entry: >
  server_form_cues_rule (new); exercise_coaching_content (reader text updated).
writers:
  - { file: scripts/seed_exercise_library.js, method: "the cloud exercise_library seed (coaching_cues, common_mistakes, name_aliases; the rows the app's exerciseBox is seeded with)", line: 1 }
  - { file: supabase/migrations/198_exercise_library_types_cues_backfill.sql, method: "breathing_cue / warmup_protocol text columns and their backfill", line: 24 }
readers:
  - { file: lib/shared/repositories/exercise_repository.dart, method: "getByExactName (the app's lookup, the reference)", line: 62 }
  - { file: lib/shared/widgets/exercise_plate/exercise_cues.dart, method: "exerciseCuesOf (the app's ONE parser, the reference)", line: 46 }
  - { file: supabase/functions/_shared/exercise_cues.ts, method: "exerciseCuesOf / dartTrim (the port)", line: 1 }
  - { file: supabase/functions/_shared/tools/exercise/getFormCues.ts, method: "handler (exact, alias, shape through the port)", line: 77 }
hive_key_prefix: exerciseBox (read by the app reference only; no key or value change).
hive_key_formula: unchanged.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: exercise_library (read only).
cloud_columns: breathing_cue, warmup_protocol (now selected by getFormCues); name, name_aliases, is_active, coaching_cues, common_mistakes as before.
contract_test_path: test/contracts/server_exercise_cues_parity_test.dart
related_bugs: [4e2b7d, 4e1a7c, a2e9b7]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule (c) 2026-11-30),
  not a recurrence of a fixed bug. Known-good fix (4e2b7d server_adherence_rule, 4e1a7c server_pr_value): port the app's
  rule, one fixture both languages run, the description through a parity pair. The partial stage was added by OI-507
  (diagnose 2026-11-23-getformcues-lookup-followups) before ruling (c); its history files are not rewritten.
ist_handling: >
  Not a date rule: no date is read or written.
cross_account_guard: >
  exercise_library is a shared catalogue (no user_id); the reads filter is_active only, as before; no write.
provider_invalidations: none (server only).
telemetry_op_types: >
  None new. A failed or capped alias read now throws, which the tool loop logs as status failed and answers
  execution_failed (as the exact stage's error already did); the old `alias read failed` / `alias stage threw` log lines
  are gone with the fail-open path.
forbidden_patterns_checked: >
  A substring (`%name%`) library lookup in getFormCues (the Dart pin counts exactly 2 reads); the stored arrays returned
  without the parser; JS `trim` or `JSON.stringify` where Dart's differ (mutants); a fail-open alias read; a hint that
  claims "no saved cues" after a failed read; a PRO-only statement about exercise history in a server text (seat B
  grep: none); a raw invisible character in a committed file (the fixture is ASCII, invisibles as escapes, CLAUDE.md
  §4.9). No user id or score in the repo (public).
proposed_fix: >
  (A) `_shared/exercise_cues.ts` (pure): exerciseCuesOf, dartTrim, a Dart-shaped toString. (B) getFormCues: selects
  breathing_cue and warmup_protocol; the four fields through the port; the partial stage and MIN_PARTIAL_LENGTH
  removed; the alias try/catch removed, an alias error or the 200-row cap throws; EMPTY_CUES_HINT on a row with nothing
  to show; the header rewritten. (C) two parity pairs, getFormCues.description (the whole description) and
  getFormCues.exercise_name ("Exact or close match" was false without the partial stage); the ON golden re-recorded;
  breathing_cue / warmup_protocol in server_text_words.json. (D) getFormCues_test.ts rewritten case by case (plan
  v1.1). (E) getExerciseHistory tier free; the tile test, the history metadata test and the OFF golden's two free
  `offered` lists. (F) records: registry, train / ai_coach / functions CLAUDE.md, ai.md, ai-coach-detail.md, naming,
  this doc; the Dart seeded-library pin repointed to exactly 2 reads.
regression_test_planned: >
  test/contracts/server_exercise_cues_parity_test.dart (28: the APP's exerciseCuesOf and isEmpty over the 27 fixture cases);
  supabase/functions/_shared/exercise_cues_test.ts (32: the port and isEmptyCues over the same cases, the file = generator, the file
  is ASCII, dartTrim); supabase/functions/_shared/tools/__tests__/getFormCues_test.ts (25: the handler through fake_sb,
  rewritten and new T13-T18); test/contracts/exercise_library_cloud_seeded_test.dart (exactly 2 reads, 2 is_active
  filters); parity_text_rules_test.ts (count 24, the ON golden, the offered lists); registry_completion_tile_test.ts
  and getExerciseHistory_test.ts (the tier); server_text_snapshot_paths_test.dart (the word list).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No lib/ code change (CLAUDE.md text only); the app's exerciseCuesOf is the reference the parity test runs, exercise_cues_behavioral_test.dart green." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No Hive key or value change; the parser reads a map as the exerciseBox holds it." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "exercise_library.breathing_cue / warmup_protocol text (migration 198, backups/live_schema_columns.json); coaching_cues and common_mistakes are arrays on all 936 rows (live read 2026-12-04)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Live read-only 2026-12-04: 936 rows, 872 active, 13 active rows with aliases, every cue item (3067) and mistake item (2159) a string, 0 numeric breathing cues, 0 cue items with ';', 0 names with outer spaces." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "Bundles that change (deno info, seat B's import trace): ai-proxy (behaviour), ai-media-proxy and weekly-report (parity_text_legacy.ts bytes). Redeployed from the merged tree (Live section)." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron bundle imports the changed files." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "Service-role read of a shared catalogue." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the tool output and the two parity texts: the app's cues, breathing and warm-up, null = none saved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "One fixture, the app's own exerciseCuesOf on the Dart side and the port on the Deno side; the lookup mirrors getByExactName (exact, alias, nothing else)." }
impact_analysis: >
  Platform tier (a shared EF helper and two coach tools). The coach gives the cues the app's panel shows, for the row
  the app would show, and free users can ask for exercise history. Rollback: revert the merge and redeploy the previous
  payloads (backups/edge_function_payloads/<fn>/); the parity switch restores the two texts only.
---

# The coach gives the app's form cues (OI-538 Landing 4e-iii)

## What was wrong
See the symptom. In one line: getFormCues found rows the app would not show (a substring match) and returned the
stored cue arrays unparsed and without the breathing cue or warm-up, and exercise history was PRO-only for the coach
while the app shows it to everyone.

## The fix
See proposed_fix. Plan: `docs/plans/2026-12-01-coach-parity-l4.md` "4e-iii normative spec, v1" and its folds (record
`docs/plan-reviews/l4e3-form-cues.md`).

## Stated divergences
- The app's `exerciseBox` also holds approved community rows (`user_custom_exercises`); getFormCues reads the library
  only, so such a name gets the general-cues hint (the app shows the community row's cues if it has any).
- A NON-STRING list item can print differently (none exist live: every item is a string, measured 2026-12-04): a
  whole-number double (`1.0`) prints `1` (JSON.parse cannot tell it from `1`), `-0.0` prints `0`, a large double in
  JS's form, and a Map's integer-like keys in ascending order (Dart keeps insertion order) (round 2 R2A-F2).
- Ties: the app returns the FIRST row in box order on both stages; the server orders by `name, id`. Two active rows
  sharing a name or an alias can differ (none share a name live; 13 aliased rows, every alias unique) (R2A-F3).
- Names are compared ASCII-case-insensitively: the exact stage by `ilike` (the DB's folding), the alias stage by JS
  `toLowerCase`, the app by Dart `toLowerCase`. Equal for ASCII; every live name and alias is ASCII.
- The server strips `*` from the query before the exact stage (PostgREST reads it as `%`); the app does not. No name
  holds a `*`, so both miss.
- The server does not trim a stored name (the app does). 0 such rows live.
- OFF (`DISABLE_COACH_PARITY_TEXT_RULES=true`) restores the two texts only (precedent 4e-i-a: OFF restores text, not
  output shapes). The tier flip, the stage removal, the throwing alias read and the new fields are behind no switch
  (CLAUDE.md §4.6 position: rollback = code revert + redeploy). Under OFF the description names `'partial'`, which can
  no longer occur.
- A failed or capped alias read now fails an exact miss that the old code answered from the partial stage or the
  hint: the model hears execution_failed instead of a guess (seat A F7: the right direction).

## Mutations
27 distinct mutants in 30 runs (three are run against a second test file: the description cut, the tier and the
partial stage; scratchpad runner `l4e3_mut.py`: each an exact single-occurrence replace, the replacement confirmed in the
file, the file restored from a copy and compared byte for byte, `git diff --stat` equal before and after; a load or
compile failure is not counted as red). Every run RED, none a load failure.
Port (`exercise_cues_test.ts`): cues not split (2); mistakes split (1); numeric breathing kept (3); blanks kept (3);
list items with JS `trim` (1); string fields with JS `trim` (1); NEL not whitespace (2); a list item printed by
`JSON.stringify` (2); a map item printed by `JSON.stringify` (1); a null item dropped (1); the warm-up returned raw (3);
the number regex unanchored (2).
Tool (`getFormCues_test.ts` unless named): cues not through the port (3); mistakes not through the port (1); breathing
raw (2); warm-up raw (1); breathing not selected (1); the empty-row hint dropped (1); the partial stage restored (6; and
1 in `exercise_library_cloud_seeded_test.dart`); an alias error swallowed (1); the cap skipped instead of thrown (1);
the try/catch restored (1); the retired filter dropped from the alias read (2); the description's new sentence cut (1;
4 in `parity_text_rules_test.ts`).
Round 2 (R2A-F1, the query and the aliases now trimmed with `dartTrim`, as the app): the query with JS `trim` (1);
the aliases with JS `trim` (1).
Tier: getExerciseHistory back to pro (3 in the tile and history tests; 2 in `parity_text_rules_test.ts`).

## B-pass fold (3 seats; review `docs/reviews/l4e3-form-cues-bpass.md`, ledger `docs/audit/coach-parity-l4e3-bpass.closure.yaml`)
No P0/P1. A-F1 (P2): the "trailing-dot number" case put `1.` in the warm-up, which the number rule never reads; five
breathing cases added (`5.`, `.5`, `1.2.3`, a fullwidth digit, `5\n6`), the warm-up case is now `5` (kept: the rule is
breathing's). A-F2: `isEmptyCues` in the port (the app's `ExerciseCues.isEmpty`), used by the handler, and an `empty`
field on every fixture case checked by both sides. A-F3: a case of empty and nested containers. C-F1: the e2e skill's
tool count. C-F2: the record.
Fold mutants (same runner): the regex allowing a trailing dot (1 red), a leading dot (1), repeated groups (1), the `m`
flag (1), Unicode digits (1); the number rule applied to the warm-up (1); `isEmptyCues` ignoring the warm-up SURVIVED the
first run (no case had a warm-up alone), two cases added (warm-up alone, breathing alone), then red (1).


## Live
- **Merged** PR #426 as `9d2519cb3` (2026-12-04; head `85b8b780`, CI green, the plan-review record gate PASS on the
  merge commit).
- **Deployed** from the merged tree (`git diff --name-only HEAD origin/main -- supabase/functions` empty; `deno check`
  first; `emit_payload.js --auto` + `deploy_via_api.js`, `--yes`), all HTTP 201 with smoke 401: `ai-proxy` v132 (was
  v131), `ai-media-proxy` v45 (was v44), `weekly-report` v55 (was v54).
- **Boot checks:** `ai-media-proxy` and `weekly-report` with an anon-key Bearer: HTTP 401 `{"error":"Invalid or
  expired token"}` (each module's own `getUser` refusal, so the bundles boot; a 503 would mean they do not); `ai-proxy`
  (`verify_jwt=false`) with no auth: the module's own 401 `Missing authorization header`.
- **Rollback:** `node .claude/deploy_via_api.js --rollback <fn> <previous sha>` per function (payloads archived under
  `backups/edge_function_payloads/<fn>/`).
