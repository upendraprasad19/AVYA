---
reviewed_at: 2026-12-01T13:58:24+05:30
branch: coach-parity-l3d-iv
review_type: b-pass
staged_against: ba97558e
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on main...ba97558e, the CI-green head of PR #379; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, guard_without_its_mirror, writer_reader_drift, record]
findings_count: 9
verdict: accepted
verdict_note: no P0/P1 from the three seats or the delta seat; every finding a test gap or a hardening, folded; the delta seat killed all 7 of its mutants and found one P3 (folded)
---

# B-pass review - coach/app one rule, Landing 3d-iv (a null the declaration allows is "not sent")

Scope: PR #379 at `ba97558e` (CI green). Plan `docs/plans/2026-12-01-coach-parity-l3d.md` (3d-iv); record
`docs/plan-reviews/coach-parity-l3d-iv.md`; closure `docs/audit/coach-parity-l3d-iv.closure.yaml`; diagnose `c8e1f4`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `ba97558e`; each brief carried the discipline
preamble, the recorded decisions, the author's seven mutants and an exhaustive command list). Reports saved to the
scratchpad as they arrived (`l3d_iv/bpass_{a,b,c}/`).
- **Seat A (the walk, the wrappers, every tool's fields):** 8 mutants, 4 survived (one equivalent).
- **Seat B (the loop's uses of the args, the tests, the app readers):** 8 mutants, 3 survived (two equivalent).
- **Seat C (records, other parse sites, mutants):** 5 mutants, 3 survived.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| F1 | A, B | P2 | the `invalid_args` log must record `call.args` as sent; logging the walked args survived | FIXED: a `runToolLoop` test sends an invalid call (`name: null`) that also carries `restSeconds: null` and asserts the logged args equal the sent ones; mutant D5 red |
| F2 | A, B, C | P2 | the unwrap depth (bound 32 -> 1), `ZodDefault` in the unwrap set, and recursion into a directly nested object were unpinned (claimed in the docs) | FIXED: three ad-hoc schema tests (Optional over Nullable over Effects over an array; a defaulted object; a nested object); D1, D2, D3 red |
| F3 | A | P2 | a null on a key NOT in the shape must be kept (dropping it survived) | FIXED: test "a key not in the schema is kept as sent"; D4 red |
| F4 | A, B, C | P3 | `shape[k]` read inherited names: a model key `constructor` / `toString` with null made `field.isOptional` undefined, the walk threw and fell back, so the call's real optional nulls were refused again (seat B measured it); `__proto__` could set the copy's prototype | FIXED: `Object.hasOwn(shape, k)`; test with `constructor`, `toString` and `__proto__` keys (no warn line, the real null still left out, prototype unchanged, `__proto__` an own key); D6 red. `out[k] =` vs `defineProperty` measured EQUIVALENT on Deno CLI (D7 green); the reason first written ("no `__proto__` setter") was wrong, see F6 |
| F5 | C | P3 | the diagnose cited a scratchpad script a reader cannot open | FIXED: the mutation table describes each mutant by its change |
| F6 | delta | P3 | the comment "Deno has no `__proto__` setter" is wrong: the accessor exists, Deno CLI still makes an own key on plain assignment, and the Supabase edge runtime was not measured | FIXED: the copy is written with `Object.defineProperty` (an own data key on any runtime), comment corrected; 21/21 on the three loop test files |
| E1 | A | - | `isPlainObject` without the array check | VERIFIED: equivalent (the prototype check rejects arrays) |
| E2 | B | - | `v === null` -> `v == null` | VERIFIED: equivalent for JSON args (no `undefined`) |
| E3 | B | - | iterate the SHAPE instead of the args (drops unknown keys) | VERIFIED: equivalent for today's schemas (zod strips unknown keys; no `.strict()` / `.passthrough()`), and now pinned anyway by F3's test |

Noted by the seats, checked clean: one model-args validation site in `supabase/functions/` (`tool-loop.ts`); wrappers
present in tool schemas are only Effects, Optional, Nullable (`.nullish`), Default and leaf `z.union` enums; every
`isOptional()` / `isNullable()` probe is side-effect free (`.nullish` short-circuits before `logMealByText`'s clock
read); no app reader tells `null` from absent (`as T?`, `?? 60`).

## Mutants after the folds

D1-D6 red; D7 equivalent (above). The author's seven (M1-M7) still red.

## Delta seat (fold `19181f20`, head `f454b478`, CI green)

One fresh context-blind Sonnet seat on `ba97558e..19181f20`, with a probe test for the `__proto__` write. Seven mutants
(unwrap bound 32 -> 1, `Object.hasOwn` -> `in`, `ZodDefault` out of the unwrap set, no recursion, unknown keys dropped,
`isOptional()` -> a `ZodOptional` typeName check, the log using the cleaned args): all KILLED, none a compile error.
Each new test fails only under its own mutant. One P3 (F6), folded. Checked clean: no tool schema uses Branded,
Pipeline, Catch, Lazy or Readonly (`git grep` over `_shared/tools/`, empty), so the unwrap set covers today's tools.

## Tuning entry
- **2026-12-01** - blast-radius platform - 8 findings; 0 false_alarm; tuning: all three seats independently reached the
  same two gaps (the log of the args as sent; recursion claimed in the docs but pinned only through the one shape today's
  tools use), so a brief for a generic walker should ask "for each wrapper and nesting the code handles, which test
  shape reaches it", not only "which tool uses it"; an inherited-name key (`constructor`) turned a hardening into a
  measured degradation, found by the one seat allowed a probe test.
