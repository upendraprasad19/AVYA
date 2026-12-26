---
bug_id: e5e737
date: 2026-12-01
batch: oi553-cart-reply-shape
status: fixed
blast_radius: platform
symptom: >
  Found by audit (the OI-538 Landing 3d-iii forcing test's word check), not
  reported by a user: the PRO Cart Auditor's result showed item names only,
  every one with the amber warning icon, no health score ring and no swap
  suggestions. The ai-proxy cart prompt asked the model for a reply shape the
  screen never reads (per-item is_healthy and macros, a nested summary with
  health_score and a free-text top_suggestion), and the reply was returned
  unchanged.
concept: >
  cart_auditor_reply_shape: the Cart Auditor reply ai-proxy returns has the
  shape the app's result view reads: items[].name and items[].verdict
  ("good" / "swap"), a top-level health_score (0-100 or absent) and
  swap_suggestions[] of {from, to, reason}.
sot_registry_entry: >
  cart_auditor_reply_shape (new in this commit: writer normalizeCartReply in
  _shared/cart_reply.ts via the ai-proxy cart branch; readers
  CartAuditorNotifier.analyseCart and CartAuditorSection._buildResult).
writers:
  - { file: supabase/functions/ai-proxy/index.ts, method: "the cart_auditor branch: cartPromptFor(cartShapeOn) as the prompt, cartBodyFor(cartShapeOn, parsed) as the body", line: 766 }
  - { file: supabase/functions/_shared/cart_reply.ts, method: "CART_PROMPT_NEW (asks for the screen's shape) and normalizeCartReply (maps any reply into it, never throws)", line: 87 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_provider.dart, method: "CartAuditorNotifier.analyseCart: stores response.data as result (a Map cast)", line: 1516 }
  - { file: lib/features/nutrition/widgets/cart_auditor_section.dart, method: "_buildResult: items[].name / verdict, health_score (num?), swap_suggestions[].from / to / reason", line: 208 }
hive_key_prefix: "none: the result lives in provider state only"
hive_key_formula: "none"
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: test/widgets/cart_auditor_reply_shape_test.dart
related_bugs: [e2b7d4, 5b8e3d, c7d4e2, m5q8t1]
recurrence: >
  Writer/reader drift, the recurring class (root CLAUDE.md 4.1): a writer
  (here a model prompt) and a reader (the result view) that name a field two
  ways, with no test reading both. Since the first commit of the Cart Auditor
  (ef878afb); no earlier diagnose of this shape (grep `cart` over
  docs/diagnoses: only m5q8t1, the counter window, unrelated). Found by the
  3d-iii forcing test (e2b7d4), which lists every snake_case word a server text
  names and asks for its reader: 11 keys of this prompt had none. The fix pins
  writer and reader against ONE fixture file, the known-good shape for this
  class.
ist_handling: >
  Not applicable: no dates.
cross_account_guard: >
  Not applicable: the reply is per request, never stored on the device.
provider_invalidations: >
  None.
telemetry_op_types: >
  ai-proxy logs one line per successful cart request:
  `[ai-proxy] cart_auditor cart_reply_shape=<bool> items=<n>` (no item names).
forbidden_patterns_checked: >
  Kill switch DISABLE_CART_REPLY_SHAPE_RULE (exactly "true"): the old prompt
  (bytes moved unchanged into _shared/cart_reply_legacy.ts, golden
  _shared/testdata/cart_prompt_pre_oi553.json captured at 704c3cfe) and the
  reply returned as given (JSON.stringify(parsed)), byte-identical to before.
  The reservation, placeholder, refund, telemetry and status codes are
  unchanged and in the same order; the body is built BEFORE the success stamp
  so nothing after it can throw into the failed_parse catch.
proposed_fix: >
  Server side (reaches every installed app without a new build): a new prompt
  asking for exactly the screen's shape and a pure normaliser that maps any
  reply into it (an old-shape reply too: is_healthy to verdict,
  summary.health_score to the top level), with the switch above. The client
  does not change.
regression_test_planned: >
  supabase/functions/_shared/cart_reply_test.ts (14 at build, 15 after the
  B-pass folds: OFF golden, ON prompt
  keys, the shared fixture, old-shape mapping, verdict, names, items cap,
  score parsing and clamp, swaps, non-object reply, an output-invariant table,
  the switch, the legacy importer, the ai-proxy wiring);
  test/widgets/cart_auditor_reply_shape_test.dart (the result view over
  _shared/testdata/cart_reply_fixture.json, both shapes, plus the raw old
  reply showing the bug); test/contracts/server_text_snapshot_paths_test.dart
  (the new prompt scanned, the old reply keys out of the word list).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "the reader is unchanged; the widget test pumps the real CartAuditorSection with the normaliser's output" }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "the result is provider state only, never written to Hive" }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "The placeholder row's write is unchanged." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy deployed after the merge (version recorded in the B-pass section)" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "The image is sent inline, as before." }
  - { tier: 10, name: secrets, status: verified, evidence: "New optional secret DISABLE_CART_REPLY_SHAPE_RULE; unset = ON; nothing to set." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "Gemini receives a different prompt only; same model, tokens and timeout." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "writer and reader pinned against _shared/testdata/cart_reply_fixture.json (Deno and Dart read the same file)" }
impact_analysis: >
  Platform tier (an Edge Function prompt and response for every PRO Cart
  Auditor user; free users reach the cart only through the shared vision cap).
  What a user meets: a score ring, a green check or amber warning per item and
  up to five swap lines, where they saw names only. A reply the model still
  sends in the old shape is mapped, so it shows the score and the green rows
  too (no swap lines: the old free-text suggestion has no from / to, decision
  D-1). Pre-launch: every account is a testing account.
---

# The Cart Auditor reply was not the shape the screen reads

Plan: `docs/plans/oi553-cart-reply-shape.md` (v4, three review rounds); record
`docs/plan-reviews/oi553-cart-reply-shape.md`.

## What was measured

- The old prompt literal has no backtick, `${` or backslash, so its value is its source bytes; it was moved into
  `_shared/cart_reply_legacy.ts` and the golden captured from those bytes at `704c3cfe`.
- The forcing test passed on its first run with `cart_reply.ts` scanned: the new prompt's words are all screen keys or
  plain prose; the ten old reply keys left the word list and `is_healthy` became `old_reply_key` (the normaliser reads
  it as a literal).
- The whole Deno tree: 2068 green, 2 red, both `AddrInUse` on port 8000 in `future-prediction` and `re-engagement`
  (modules that serve at import; another process holds the port on this VPS: a known local quirk, folders this diff
  does not touch). CI runs them on a clean runner.

## Recorded decisions

- D-1. An old-shape `summary.top_suggestion` is not turned into a swap line (the screen prints `from -> to (reason)`).
- D-2. An item with neither a usable `verdict` nor a boolean `is_healthy` is `"swap"`, the look every item had before.
- D-3. No fraction rule: a score of 0.8 shows as 1 (the prompt asks for 0-100).
- D-4. The fix is on the server (no new app build); the reader is unchanged.

## Mutations (rule 21)

Each mutant one exact-substring replacement (anchor count 1), the named tests run, the file restored by copy.

| # | Mutant | Red |
|---|---|---|
| 1 | an item with no verdict reads "good" | 3 |
| 2 | `is_healthy` mapping inverted | 3 |
| 3 | the `summary.health_score` fallback dropped | 3 |
| 4 | `summary` read without the plain-object check | 6 |
| 5 | the 0..100 clamp dropped | 1 |
| 6 | the swap filter `\|\|` -> `&&` | 1 |
| 7 | the 5-swap cap dropped | 2 |
| 8 | the 60-item cap dropped | 2 |
| 9 | a numeric-text score not parsed | 3 |
| 10 | a numeric name read as Unknown | 1 |
| 11 | the switch truthy instead of exactly "true" | 1 |
| 12 | ai-proxy passes `true` to the prompt chooser | 1 |
| 13 | the OFF body normalised too | 1 |
| 14 | the item's own verdict ignored | 3 |
| 15 | a non-string swap reason kept as text | 1 |
| 16 | the normaliser writes the score as `score`, fixture regenerated | 2 (Dart widget test) |

Mutants 1-15 ran `_shared/cart_reply_test.ts` (baseline 14 green); 16 ran the widget test (baseline 4 green) and the
restored fixture regenerated byte-identical.

## B-pass folds

Two context-blind Sonnet seats on `387447ff` (review `docs/reviews/oi553-cart-reply-shape-bpass.md`, closure
`docs/audit/oi553-cart-reply-shape-bpass.closure.yaml`): no P0/P1, four surviving mutants (P2) and four P3s.

- A1: the log line's item count is `cartItemCount(parsed)` (pure, never throws for a `null` or primitive JSON reply);
  before, only `parsed?.items` kept `JSON.parse("null")` from throwing into the failed_parse catch.
- A2 / B1: a real score of 0 is kept (0, "0", `summary.health_score` 0), and a top-level 0 wins over the summary.
- A3: junk entries are filtered before the 60-item cap.
- A4: a bare non-blank string item is an item named by it (verdict "swap"); a score may end in `%` or `/100`. D-5: only
  the top-level `items` key is read (the prompt names it), tested.
- B2 (verified): the widget test puts the fixture into `CartAuditorState(result:)` directly; the provider holds
  `response.data` or `jsonDecode(...)` as `Map<String, dynamic>` (`nutrition_provider.dart` 1534-1536), the same int /
  `List<dynamic>` shape the fixture decodes to, and the reader does not change (D-4).
- B3, B4 (verified): the word list's other-category rule and the unscanned legacy file are by design.

Fold mutants (one exact replacement each, `cart_reply_test.ts`, baseline 15 green, restored by copy):

| # | Mutant | Red |
|---|---|---|
| 1 | `score === null` -> `!score` | 1 |
| 2 | the score fallback `??` -> `\|\|` | 1 |
| 3 | the cap before the filter | 1 |
| 4 | bare string items dropped again | 1 |
| 5 | a blank string kept as an item | 1 |
| 6 | the `%` / `/100` suffix not accepted | 1 |
| 7 | any `/N` accepted | 1 |
| 8 | the score regex unanchored at the end | 1 |
| 9 | `cartItemCount` checks `parsed !== null` instead of a plain object | 0, EQUIVALENT: a JSON array, string, number or boolean has no `items` array, so both give 0 |
| 10 | ai-proxy counts `parsed.items` directly | 1 |

The widget test (4) and the forcing test (20) are green after the folds; the fixture re-captured byte-identical.

## Delta seat

A fresh seat on `2e31d7a7`: no P0/P1. Two P2 test gaps, folded: the ai-proxy branch pin now counts every mention of
`parsed` between the parse and the success stamp (exactly its declaration, `cartBodyFor(cartShapeOn, parsed)` and
`cartItemCount(parsed)`; before, only the spellings `parsed.items` / `parsed?.items` were banned), and a text score that
overflows to Infinity ("9" x 400) gives no score. Added cases: "65 %", "-5%", "+65" and "1e2" refused, and a bare
string item beside objects in the invariant table. Delta mutants (`cart_reply_test.ts`, baseline 15 green): `parsed["items"]`
read after the count 1 red; the finite guard dropped 1 red; no space before the suffix 1 red; `parsed?.["items"]` in the
log line 1 red. 4 of 4.

