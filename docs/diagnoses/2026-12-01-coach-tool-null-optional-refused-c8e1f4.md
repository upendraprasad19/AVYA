---
bug_id: c8e1f4
date: 2026-12-01
batch: coach-parity-l3d-iv
status: fixed
blast_radius: platform
symptom: >
  Found by plan review (OI-538, Landing 3d plan round 4, measured in round
  5), not reported by a user. The Gemini declaration of every coach tool
  marks each optional field nullable, so the model may send null for a field
  it means to leave out; the tool loop validated the model's args as sent,
  and zod's .optional() refuses null. Any null on an optional field of any
  tool came back invalid_args ("Expected string, received null"), costing a
  tool round and often the action: a template with restSeconds: null, a meal
  with mealType: null, a history read with aggregation: null were all
  refused. One field was fixed by hand before (logMealByText.date made
  .nullish() in d5de6421, ec6f6c), after the model was seen sending null.
concept: >
  The declaration the model reads and the validator that checks its answer
  must agree on one rule for an omitted field. zodToGemini says "nullable";
  the validator said "absent only". The fix makes the validator read a null
  on an optional (or defaulted) non-nullable field as absent, once, for every
  tool, instead of field-by-field .nullish() edits.
sot_registry_entry: >
  None: server-internal (the declaration and the validator are both in the
  tool loop's bundle); no Hive or cloud writer/reader pair. Documented in
  supabase/functions/CLAUDE.md (the `_shared/tools/` paragraph), updated in
  this commit.
writers:
  - { file: supabase/functions/_shared/tools/zodToGemini.ts, method: "zodToGeminiSchema: ZodOptional / ZodNullable -> nullable: true (the model is told it may send null)", line: 31 }
  - { file: supabase/functions/_shared/tools/zodToGemini.ts, method: "zodToGeminiSchema: ZodDefault unwrapped (not required)", line: 38 }
readers:
  - { file: supabase/functions/_shared/tool-loop.ts, method: "runToolLoop: tool.schema.safeParse(nullAsAbsent(tool.schema, call.args)) (was safeParse(call.args))", line: 540 }
  - { file: supabase/functions/_shared/tools/null_as_absent.ts, method: "nullAsAbsent (new): drops a null on an optional/defaulted, non-nullable field; recurses objects, arrays and the Optional/Nullable/Default/Effects wrappers; own shape keys only; new object; falls back to the args on a throw", line: 79 }
hive_key_prefix: none changed
hive_key_formula: none changed
sync_methods: none changed
restore_methods: none changed
cloud_table: none written
cloud_columns: none changed
contract_test_path: supabase/functions/_shared/tools/__tests__/null_as_absent_test.ts
related_bugs: [ec6f6c, b4d2e6]
recurrence: >
  Recurrence of ec6f6c (OI-493 Landing A B-pass): the same declaration-vs-
  validator gap on one field, fixed there with .nullish() on
  logMealByText.date. The known-good fix is generalised: one pre-parse for
  every field of every tool, so a new optional field cannot reopen it. The
  .nullish() field keeps its null (pinned). Found while planning b4d2e6
  (Landing 3d-i), which recorded it for a later piece.
ist_handling: >
  Not applicable: no date arithmetic.
cross_account_guard: >
  Not applicable: argument validation before any read or write.
provider_invalidations: >
  None.
telemetry_op_types: >
  None new. One console.warn line "[null_as_absent] walk failed (<error
  name>)" if a schema throws during the walk; the args are then validated as
  sent (today's behaviour).
forbidden_patterns_checked: >
  No kill switch: the change only turns a refusal into the omitted case
  each tool already handles (handlers treat absent and `?? null` alike,
  measured over every tool schema in plan round 5: the only .default is
  getNutritionHistory.aggregation, the only .nullish is logMealByText.date;
  no preprocess, transform, union or coerce). call.args is never mutated: it
  is what the invalid_args log records and what sits in the model turn. A
  removed key is omitted, never set to undefined (zod keeps an
  undefined-valued key present). The declarations are unchanged (zodToGemini
  not edited).
proposed_fix: >
  New `_shared/tools/null_as_absent.ts` `nullAsAbsent(schema, args)`; the
  tool loop validates `nullAsAbsent(tool.schema, call.args)` instead of
  `call.args`.
regression_test_planned: >
  supabase/functions/_shared/tools/__tests__/null_as_absent_test.ts (new, 9
  tests; 15 after the B-pass folds below): a null optional field omitted (logMealByText.mealType), a null
  .nullish() field kept as null (logMealByText.date), a null defaulted field
  gives the default (getNutritionHistory.aggregation -> per_day), a null
  required field still refused with the same invalid_args details, a null
  inside an array of objects omitted (createCustomTemplate
  days[0].exercises[0].restSeconds), the input unchanged, non-object args
  returned as given, a throwing refinement falls back to the args with one
  log line, and runToolLoop end to end: createCustomTemplate with
  restSeconds null is queued with the key absent.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "Read only: the client reads the intent payloads, whose keys are unchanged; a key the model sent as null now arrives absent, which the client already handles as the model omitting it. No client change." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No Hive change." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No write changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "tool-loop.ts is bundled by ai-proxy only (runToolLoop); deployed right after the merge, the version recorded in the plan-review record. deno check ai-proxy/index.ts: clean." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini function declarations unchanged (zodToGemini.ts not edited; the 3d-i declarations golden still passes)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The model's null for an optional field is now accepted as omitted, which is what the declaration told the model; intent payload shapes are unchanged." }
impact_analysis: >
  Platform tier. What a user can meet: a coach action the model sent with a
  null optional field now reaches its card instead of a refusal round (and,
  often, a reply that the action failed). Nothing changes for args without
  null; a required field sent as null is still refused with the same text.
  Server only; rollback is the previous ai-proxy payload.
---

# A coach tool `null` on an optional field was refused

Plan: `docs/plans/2026-12-01-coach-parity-l3d.md` (section 3d-iv); record `docs/plan-reviews/coach-parity-l3d-iv.md`.

## What was measured

- `zodToGemini.ts:31-35` declares `ZodOptional` (and `ZodNullable`) fields `nullable: true`; `:38-41` unwraps
  `ZodDefault` (not required, not nullable).
- `tool-loop.ts` validated `call.args` as sent; `z.string().optional().safeParse(null)` fails. Before this commit
  the test's own args `{description, mealType: null}` and the `restSeconds: null` template are refused (asserted in
  the tests as the "before" state).
- Over every tool schema (plan round 5): one `.default` (`getNutritionHistory.aggregation`), one `.nullish`
  (`logMealByText.date`), no `preprocess` / `transform` / `union` / `coerce`.
- Zod 3.25.76: `isOptional()` / `isNullable()` are `safeParse(undefined|null).success`, so they run refinements;
  a refinement that throws propagates out of `safeParse` (the throwing-schema test shows it).
- Not measured: how often the live model sends `null` (no log query was made); the refusal shape is certain from
  the code, the frequency is not.

## Fix

`nullAsAbsent` walks the args against the schema and returns a new object without the null keys the declaration
allowed. The loop logs `call.args` as sent on `invalid_args`, unchanged.

## Mutations (rule 21)

Each mutant was applied as one exact-substring replacement (anchor count 1 checked), the new test file run, the source
restored (`git status` and `git diff --stat` after: only the intended change).

| # | Mutant | Tests red |
|---|---|---|
| M1 | the nullable guard dropped | 1 (the `.nullish()` case) |
| M2 | recursion into arrays dropped | 2 (nested, loop level) |
| M3 | the loop validates `call.args` (the pre-parse not called before `safeParse`) | 1 (loop level) |
| M4 | the input object mutated in place | 4 (incl. "the input object is never changed") |
| M5 | the try/catch rethrows (removed) | 1 (throwing schema) |
| M6 | defaulted fields not treated as optional (`typeName === "ZodOptional"`) | 2 (default case; the throwing-schema case too, because the mutant never calls `isOptional()`) |
| M7 | `undefined` set instead of the key omitted | 4 |

Final run: all seven red, the clean file 9/9 (at `ba97558e`).

## B-pass folds (three context-blind seats on `ba97558e`)

Review `docs/reviews/coach-parity-l3d-iv-bpass.md`, closure `docs/audit/coach-parity-l3d-iv-bpass.closure.yaml`.
No P0/P1. Folded:
- The `invalid_args` log of the args AS SENT was unpinned (seats A, B): a loop test now sends an invalid call that also
  carries an optional null and asserts the logged args.
- The unwrap depth, `ZodDefault` in the unwrap set and recursion into a nested object were claimed but pinned only through
  the one shape today's tools use (seats A, B, C): three ad-hoc schema tests.
- A null on a key not in the shape must be kept (seat A): a test.
- `shape[k]` read inherited names (seats A, B, C; seat B measured it): a model key `constructor` with null made
  `field.isOptional` undefined, the walk threw, and the call's real optional nulls were refused again. Now
  `Object.hasOwn(shape, k)`; a test with `constructor`, `toString` and `__proto__` keys.

| Mutant | Tests red |
|---|---|
| D1 `ZodDefault` removed from the unwrap set | 1 |
| D2 unwrap loop bound 32 -> 1 | 1 |
| D3 no recursion into a directly nested object | 2 |
| D4 a null on an unknown key dropped | 2 |
| D5 the `invalid_args` log records the walked args (`tool-loop.ts`) | 1 |
| D6 the shape lookup without `Object.hasOwn` | 1 |
| D7 `Object.defineProperty` vs `out[k] =` | 0: EQUIVALENT on Deno CLI (the delta seat measured that `Object.prototype` DOES have a `__proto__` accessor with a setter, yet a plain assignment on Deno CLI still made an own key; my first reason, "no setter", was wrong). The edge runtime was not measured, so the write is now `Object.defineProperty` (an own data key on any runtime); the inherited-key test pins the result |

Equivalent, recorded: the array check in `isPlainObject` (the prototype check rejects arrays), `v == null` (JSON has no
`undefined`), iterating the shape (zod strips unknown keys; now pinned by the unknown-key test anyway). Final run: the
clean file 15/15; M1-M7 still red. Whole `supabase/functions/` tree: 2016 passed, 2 failed, both the
known `AddrInUse` on port 8000 of this VPS (`future-prediction`, `re-engagement`; module-scope `serve()`, not in
this diff).
