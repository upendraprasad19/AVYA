---
bug_id: e2b7d4
date: 2026-12-01
batch: coach-parity-l3d-iii
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, Landing 3d plan rounds 1-10), not reported by a
  user. The coach's server texts told the model to read snapshot keys the app
  never sends: exercise ids from today_workout.exercises[].id (the app sends
  names; that list is only what is already logged today), "personal_records
  keys" (a list since 3b), today_nutrition.remaining_calories,
  calories_consumed_today / protein_today / carbs_today / fat_today,
  nutrition_trend_7d.protein_avg, snapshot.usage, and "recent_logs" in the
  ai-proxy anti-fabrication rule (never built). The manual named a fixed
  price for every build (a build that sells nothing too) and "Voice notes to
  coach" as a PRO unlock, and said nothing of the 3a/3b keys
  (targets_are_default, the day titles, progress.week_label, the PR list,
  the strip week, the freeze cap, saved templates' day counts).
concept: >
  coach_server_text_snapshot_paths: a server text names only snapshot paths
  and keys the app builds. The edited texts are the source; the switch
  DISABLE_COACH_PARITY_TEXT_RULES maps each back to its pre-3d-iii bytes; a
  forcing test resolves every path and word in the texts against a snapshot
  built through the app's writers.
sot_registry_entry: >
  coach_server_text_snapshot_paths (new in this commit: writer
  AiSnapshotBuilder.buildAiContext / enrichContextForQuery; readers the
  manual, antiFabricationRule and the parity tool texts).
writers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext (the keys the texts may name)", line: 83 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "enrichContextForQuery (query-time keys: exercise_history, nutrition_trend, weight_trend, step_history_7d, sleep_7d, water_7d, workout_adherence, seven_day_nutrition)", line: 434 }
readers:
  - { file: supabase/functions/_shared/captain_manual.ts, method: "PARITY_MANUAL_NEW (price, voice, usage, Make-the-call, cap note, protein, inferFrom, today's nutrition, WHAT THE APP SENDS) interpolated into CAPTAIN_MANUAL; captainManual() maps back under the switch after the three older switches", line: 19 }
  - { file: supabase/functions/_shared/ai_proxy_prompt_parts.ts, method: "antiFabricationRule(parityTextRules): recent_logs -> today_workout / yesterday_workout / this_week_workouts", line: 16 }
  - { file: supabase/functions/_shared/parity_declarations.ts, method: "PARITY_TOOL_TEXTS (13 entries over logSet, swapExercise, createCustomTemplate, createCustomExercise, suggestMeal, getExerciseHistory, getNutritionHistory) / applyParityDeclarations", line: 27 }
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop: applyParityDeclarations(..., opts.parityTextRules !== false) on the declarations", line: 370 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "parityTextOn read once per request, logged parity_text_rules=, passed to antiFabricationRule and runToolLoop", line: 855 }
hive_key_prefix: "none: server texts only"
hive_key_formula: "none"
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: test/contracts/server_text_snapshot_paths_test.dart
related_bugs: [5b8e3d, c7d4e2, a7e3c9, b4d2e6, d7a3e9]
recurrence: >
  Same class as Landing 3a (5b8e3d) and 3b (c7d4e2): the coach and the app
  describing one thing two ways ("one rule, several copies", OI-538 ruling
  (c)). 3a/3b made the snapshot carry what the screens show; this landing
  makes the server's words about the snapshot true, and adds the forcing
  test so a new text cannot name a key the app does not build. The 3d-ii
  lookup (d7a3e9) is what lets the texts tell the model to send names.
ist_handling: >
  Not applicable: texts only (the fixture clock is pinned to a Friday IST).
cross_account_guard: >
  Not applicable: no read or write of user data.
provider_invalidations: >
  None.
telemetry_op_types: >
  ai-proxy's system_prompt_size log line gains parity_text_rules=<bool>.
forbidden_patterns_checked: >
  Kill switch DISABLE_COACH_PARITY_TEXT_RULES (exactly "true"): OFF is
  byte-identical to goldens captured at the base db5ca20c for the manual (8
  combinations of the older switches), the anti-fabrication rule and every
  tool declaration (both write-claim states, meal items both); the OFF
  strings live only in _shared/parity_text_legacy.ts (importers pinned).
  Two handler RESULT notes (getExerciseHistory, getPRTimeline) are edited
  ON-only, as the plan decided (not declaration text). A plain move first
  (commit 1, 82135ab1): the anti-fabrication literal left ai-proxy for
  _shared/ai_proxy_prompt_parts.ts unchanged, proven byte for byte.
proposed_fix: >
  The texts above edited at their source; the switch maps them back; the
  forcing test; docs (supabase/functions/CLAUDE.md row, naming rows, the
  ai_coach CLAUDE.md recent_logs claim and two stale code comments).
regression_test_planned: >
  test/contracts/server_text_snapshot_paths_test.dart (new: the TS lexer's
  unit tests, the fixture, the path check, the word check, the allow-list
  checks); supabase/functions/_shared/parity_text_rules_test.ts (new: 20
  tests, ON/OFF against the goldens, every pair and table entry once, the
  loop-level declarations, the switch, the importers, the ai-proxy wiring);
  _shared/ai_proxy_prompt_parts_test.ts; date_fields_real_day_test.ts
  repointed (OFF equals the 3d-i golden; ON same structure);
  test/contracts/ai_proxy_day_injection_test.dart repointed. B-pass:
  the ON golden (_shared/testdata/parity_texts_on_3d_iii.json), the loop
  hand-off with write-claim OFF / meal items ON / a free user, and the
  forcing test's lexer, declared-key, value/db and scan-set unit tests.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no lib/ behaviour change (one comment in workout_write_service.dart); the forcing test runs the real AiSnapshotBuilder on real Hive" }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No Hive write." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy (manual, anti-fabrication, tool texts, the switch read) and weekly-report (imports captainManual) deployed after the merge; ai-media-proxy: only a comment in write_claim_prompt.ts changed, not redeployed (stated)" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "weekly-report's text follows the manual; no cron schedule change." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: verified, evidence: "New optional secret DISABLE_COACH_PARITY_TEXT_RULES; unset = ON; nothing to set." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "Gemini receives different text only." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "the server's words about the snapshot now match the keys the app sends (the forcing test)" }
impact_analysis: >
  Platform tier (Edge Function prompts for every coach user). What a user can
  meet: the coach stops reading numbers from keys that never arrive (it used
  to see none and guess), names exercises as the app shows them, names no
  price in a build that sells nothing (a Razorpay build quotes the build's
  own list prices; a Play build points to the upgrade screen), says there is
  no target when the user has set none, and stops offering voice notes as a
  PRO unlock. An older app build that does not send purchase_mode gets no
  price (accepted pre-launch, plan "Deploy order").
---

# The coach's server texts named snapshot keys the app does not send

Plan: `docs/plans/2026-12-01-coach-parity-l3d.md` (section 3d-iii, rounds 1-9); record
`docs/plan-reviews/coach-parity-l3d-iii.md`.

## What was measured

- The forcing test's first run (after the text edits) found two fixture gaps, not text defects: yesterday had no
  schedule row (so `yesterday_workout` was null) and no coach action was recorded (`recent_actions` is absent when
  empty); both are now seeded through their writers (`upsertScheduled`, `CoachActionLog.record`).
- The word check found 152 snake_case words that are not snapshot keys. 108 were classified mechanically (`tool_field`
  in that tool's code with strings stripped, `db` in a query argument, `value` as a string literal in a named file);
  the rest each point at a real reader (a tag field the app parses, a result value, a reply key a screen reads) or carry
  a reason. Two had no reader: `ceremony_text` is a file name in prose (category `file_name`); and 11 keys of the Cart
  Auditor reply are asked for by the ai-proxy cart prompt and read by no app code. That second one is a real,
  separate defect (the screen reads `verdict`, top-level `health_score` and `swap_suggestions`, none of which the prompt
  asks for), filed as OI-553 and fixed in its own piece; its words are entries of category `model_output_unread`
  until then.
- The first sync with `main` brought Landing 3d-iv's `_shared/tools/null_as_absent.ts`, and the word check failed on
  its log tag `[null_as_absent]` at once (the test doing its job on code it had not seen); it is entry 153, category
  `log_tag` with a reason.
- The pre-commit gate `check_reader_manifest_complete.dart` failed the manual's new usage line ("... they log\n"): its
  forbidden pattern `log\\['best_single_set_reps'\\]` is read from the YAML without unescaping, so it compiles to
  `log\` plus one character class and matches the source text `log\n`, while it can never match the reader bug it was
  written for. The line now ends "they track"; the gate's own defect is fixed in its own piece (OI board).
- The plan said 15 ai-proxy line ranges in `docs/sot_registry.yaml` would be recomputed after the move: every one of the
  12 ai-proxy entries uses `1-9999` or no range, so none needed it (the "15" was wrong).

## Mutations (rule 21)

Each mutant applied as one exact-substring replacement (anchor count checked), the named tests run, the source
restored (`git status` identical after).

| # | Mutant | Tests red |
|---|---|---|
| C1-1 | the moved literal changed by one character | 1 (`ai_proxy_prompt_parts_test.ts`) |
| C1-2 | the call dropped from the prompt line | 1 Deno + 1 Dart |
| M1 | `withParityManualOff` replaces the first occurrence only | 1 |
| M2 | the manual switch ignored | 2 |
| M3 | `runToolLoop`'s default inverted | 1 |
| M4 | the ON anti-fabrication rule returns the old text | 1 |
| M5 | one OFF tool string off by a character | 2 |
| M6 | the path walk without its array hop | 3 |
| M7 | the switch truthy instead of exactly "true" | 1 |
| M8 | ai-proxy passes `true` to the loop | 1 |
| M9 | `recent_logs` back in the ON rule | 1 |
| M10 | OFF edits the declarations in place | 2 |
| M11 | `NEW[0]` edited, `LEGACY[0]` left old | 2 |
| P1 | an old path back in a tool text | 2 (forcing test) |
| P2 | `calories_consumed_today` back in the manual | 1 |
| P3 | `recent_logs` back in the ON rule | 1 |
| P4 | a conditional flag off (purchase mode none) | 3 |
| P5 | an allow-list entry without a reason | 1 |
| P6 | the `tool_field` check reads strings too | 1 |
| P7 | the lexer does not skip `${...}` | 2 |
| P8 | a wrong nested key on a bare path | 2 |
| P9 | a derived enrich key missing from the hand table | 1 |

A planned-exercise sentence pointing at `today_workout.exercises[]` resolves (the key exists), so the path test cannot
see it; the text test (`parity_text_rules_test.ts`, "ON names the keys the app sends") and the manual's own sentence
("lists only what is already logged today") carry it, stated.

## B-pass folds

Three context-blind seats on `8cba5d44` (review `docs/reviews/coach-parity-l3d-iii-bpass.md`, closure
`docs/audit/coach-parity-l3d-iii-bpass.closure.yaml`): 1 P1, 10 P2, 7 P3, all folded.

- **C1 (P1):** the manual said `today_workout_name` is the day's title (null for a moved or dropped day). The builder
  (`ai_snapshot_builder.dart` `_topLevelTodayWorkoutName`) reads an absent `workout_name` and falls back to the stored
  `type`, so it is "workout" or "rest" and never null for those days. The TEXT now says it is the stored type and to
  name the day from `today_workout.name`; the builder is unchanged on purpose (morning-alert reads the key; pinned
  "unchanged" by `coach_snapshot_schedule_as_shown_behavioral_test.dart`).
- **Texts (C2, C4, C5, C6, A4):** `days_count` is the number of weekdays assigned (1 when none); up to 8 PRs, one per
  exercise; `today_exercises` up to 5 names; a rest day may be type workout with status rest; `today_workout` null =
  nothing scheduled; `createCustomExercise` is for an exercise the app refused or lacks; `suggestMeal` says to stop
  under 50 kcal; the chat suffix asks for names. `getExerciseHistory`'s description is the 13th parity tool text (its
  OFF string in `parity_text_legacy.ts`).
- **The ON side (A1, A2, C7):** `_shared/testdata/parity_texts_on_3d_iii.json` (captured after the edits by
  `capture_on_3d_iii_golden.ts`) pins the whole ON manual, anti-fabrication rule and tool texts; before, the ON side
  was substring-checked, so a semantic edit with valid paths passed. **A3:** the loop hand-off is tested with
  write-claim OFF, meal items ON and a free user.
- **The forcing test's own parser (B1-B6):** the TS lexer skipped no comment inside `${...}`, so weekly-report's
  template comment ("daily-snapshot's") opened a string, hid real literals and made six allow-list entries look used;
  the `tool_field` check passed on words in comments (five entries); the declared `hold` key passed on a `///` comment
  and its nested keys were looked up anywhere in the file. Now: `_skipExpression` skips `//` and `/* */`;
  `tsCodeOnly` drives the `tool_field` check; a declared key must be a key literal in its builder file and nested keys
  key literals inside the builder method's body; `parity_declarations.ts` and `diet_strategies.ts` are scanned; the
  runaway cap is 8000 (the manual exempt) plus a raw-newline-in-quote canary; the word list lost the six stale
  entries, `food_text_analysis` / `swap_workout_days` / `non_veg` / `per_day` became `value` and `log_food`
  `icbf_action`.
- **C3:** verified, not a change: the branch includes 3d-ii's `b9afcdc4` after the sync `434a688f`.

Mutants after the folds (each one exact-substring replacement, anchor count 1, restored by copy, tree clean after):

| # | Mutant | Red |
|---|---|---|
| A1 | play_billing "never name a figure" -> "name a figure" | 1 Deno |
| A1b | "razorpay" price label -> "play_billing" | 1 Deno |
| A2 | `coach_notices` dropped from the ON anti-fabrication rule | 1 Deno |
| A3 | `parityTextRules !== false \|\| !writeClaimRule` | 1 Deno |
| A4 | chat suffix back to "Resolve names to IDs yourself" | 1 Deno |
| C1 | "never the title: name the day from today_workout.name" -> "the title" | 1 Deno |
| C2 | `days_count` described as training days | 1 Deno |
| C4 | `getExerciseHistory` back to "top-5 PRs" | 4 Deno |
| C6 | `suggestMeal`'s under-50 sentence dropped | 4 Deno |
| C7 | "lists only what is already logged today" -> "lists today's whole plan" | 1 Deno |
| B1 | the `/* */` skip removed from `_skipExpression` | 1 Dart |
| B1b | the `//` skip removed from `_skipExpression` | 3 Dart |
| B2 | the `tool_field` check on the raw source | 1 Dart |
| B2b | `tsCodeOnly` keeps comments | 1 Dart |
| B3a | `hold`'s key file back to `workout_schedule_read_service.dart` | 2 Dart |
| B3b | the block span is the whole file | 1 Dart |
| B4 | the value check accepts a substring | 1 Dart |
| B5 / B5b | `parity_declarations.ts` / `diet_strategies.ts` not scanned | 1 Dart each |
| B6b | no regex after `return` in the lexer | 1 Dart |
| B6 | the runaway cap back to 40000 | 0: EQUIVALENT on today's tree (no literal outside the manual between 8000 and 40000); the canary and B1/B1b carry the runaway class |

The first B1 test (a `/* "}" */` comment) did NOT redden under B1: the lexer reads that comment the same way with or
without the skip. The test now uses an apostrophe in each comment kind, which is what broke weekly-report.

## Delta seat (on the fold `befd868f`)

No P0/P1; every new manual sentence checked true against the builder (cited in the review). Folded:
- **D1 (P2):** the "declared key must be a key literal in its builder file" check had no test (`any((l) => true)`
  survived). `_checkDeclared` takes an optional declaration; a unit test on temp files refuses a key named only in a
  comment while other key literals exist. My first fixture had no other literals, so the mutant still passed
  (`any` over an empty list is false); the fixture now holds other keys.
- **D2 (P3):** the canary is a function (`_quoteRunaways`) with a unit test that fires on a lost quote and not on a
  template or a line continuation; the cap exempts only the manual's one template (the one holding THE CAPTAIN),
  not the whole file.
- **D3 (P3):** the block end is the brace that closes the block's own `{`, counted outside literals and comments
  (`tsMatchingBrace` in the lexer, unit-tested), not a fixed-indent search.
- **D4 (P3):** a regex literal holding `//` inside `${...}` would read as a comment. No scanned file has one; the cap and
  the canary catch the runaway it would cause. Verified, no change.

| # | Mutant | Red |
|---|---|---|
| D1 | the key-literal check always true | 1 |
| D2 | the canary needs a blank line | 1 |
| D2b | the cap exempts the whole manual file | 0: EQUIVALENT on today's tree (no other manual literal over 8000) |
| D3 | the brace count ignores literals | 1 |
| D3b | the brace count ignores comments | 1 |

Forcing test: 20 green.
