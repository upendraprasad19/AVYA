---
reviewed_at: 2026-12-01T17:45:34+05:30
branch: oi553-cart-reply-shape
review_type: b-pass
staged_against: 387447ff
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on 704c3cfe..387447ff, the CI-green head of PR #383; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, writer_reader_drift, guard_without_its_mirror, record]
findings_count: 13
verdict: accepted
verdict_note: two seats, no P0/P1; four surviving P2 mutants and four P3s, folded in 2e31d7a7; the delta seat found no P0/P1, two P2 test gaps (a substring-only branch pin, an untested finite guard) and three P3s, folded and mutated red
---

# B-pass review - OI-553: the Cart Auditor reply has the shape the screen reads

Scope: PR #383 at `387447ff` (CI green). Plan `docs/plans/oi553-cart-reply-shape.md`; record
`docs/plan-reviews/oi553-cart-reply-shape.md`; closure `docs/audit/oi553-cart-reply-shape-bpass.closure.yaml`;
diagnose `e5e737`.

Seats (fresh, context-blind Sonnet, each in its own detached worktree at `387447ff`; each brief carried the discipline
preamble, the author's 16 mutants and an exhaustive command list). Reports saved to the scratchpad as they arrived
(`oi553/bpass/report_{a,b}.md`).
- **Seat A (the server half: the normaliser against the reader's casts, the ai-proxy branch, the golden):** 7 mutants,
  3 survived.
- **Seat B (the reader test, the shared fixture, the word list, the records):** 9 mutants, 2 survived (one a P2 test
  gap, B1; the other a category label the forcing test does not check by design, B3).

Both seats read the reader's exact casts (`cart_auditor_section.dart` `_buildResult`, `nutrition_provider.dart`
`analyseCart`) and found no normaliser output that can make the screen throw; seat A confirmed the OFF body is
`JSON.stringify(parsed)` as before, every refund / failure path unchanged and in order, and the golden equal to the
base bytes; seat B re-derived two fixture entries by hand and confirmed every record count.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P2 | only `?.` in `parsed?.items` kept a `null` reply (`JSON.parse("null")`) from throwing in the log line into the failed_parse catch (502 in both switch states); the mutant `parsed.items` survived | FIXED: pure `cartItemCount(parsed)` in `cart_reply.ts`, tested with null, numbers, strings, arrays and non-array `items`; the branch pin asserts the call and no `parsed.items` / `parsed?.items`; mutant red |
| A2 | A | P2 | `score === null` -> `!score` survived: a real `health_score: 0` would be deleted (ring hidden) | FIXED: 0, "0" and `summary.health_score` 0 each give 0; mutant red |
| A3 | A | P2 | slice-then-filter survived (the cap test used only valid objects) | FIXED: five junk entries then 100 objects give exactly 60, the first and last named; mutant red |
| A4 | A | P3 | a bare string item was dropped (empty list), "65%" / "65/100" hid the ring | FIXED: a non-blank string is an item's name (verdict swap); a score may end in `%` or `/100` (other text is still no score, tested: "65/10", "65 points", "%", "/100", "6 5", "65%%"); items under another key stay unread (only the prompt's top-level key, tested); mutants red |
| B1 | B | P2 | the score fallback `??` -> `||` survived: a top-level 0 would fall through to the summary | FIXED: `{health_score: 0, summary: {health_score: 90}}` gives 0; mutant red |
| B2 | B | P3 | the widget test injects the fixture into `CartAuditorState(result:)`, not through `analyseCart`'s own cast | VERIFIED: the shape is the one `jsonDecode` / `response.data` gives (int, `List<dynamic>`, `Map<String, dynamic>`), read at `nutrition_provider.dart` 1534-1536; the reader is unchanged by this fix (D-4), and the fixture is the normaliser's own output; stated in the diagnose |
| B3 | B | P3 | the category of an "other" word in `server_text_words.json` is not checked (`old_reply_key` is a label) | VERIFIED: the forcing test's existing rule (categories other than `tool_field` / `db` / `value` need a reason, not a mechanical check), unchanged by this piece; the entry's reason names its reader (`itemVerdict`) |
| B4 | B | P3 | the ten removed words now occur only in the unscanned `cart_reply_legacy.ts` | VERIFIED: by design (the OFF strings are outside the forcing test's input, as `parity_text_legacy.ts`); `is_healthy` stays declared because the scanned normaliser reads it |

## Delta seat (fresh Sonnet, detached worktree at `2e31d7a7`)

8 mutants: 5 killed, 2 survived, 1 compile error (not counted). Report saved on arrival (`oi553/bpass/report_d.md`). It
checked the new score pattern against every input the old one accepted (same numbers), "1e2", "+65" and unicode digits
rejected, the cap applied after strings and objects are merged, and confirmed the author's equivalent mutant (no JSON
value other than a plain object has an `items` array).

| # | Sev | Finding | Outcome |
|---|---|---|---|
| D1 | P2 | the branch pin was substring-only: `parsed["items"]` after the count survived | FIXED: between the parse and the success stamp `parsed` is named exactly three times (its declaration, `cartBodyFor(cartShapeOn, parsed)`, `cartItemCount(parsed)`); mutants `parsed["items"]` and `parsed?.["items"]` red |
| D2 | P2 | the finite guard on a text score was untested ("9" x 400 is Infinity, clamped to 100) | FIXED: that text and a `%` variant give no score; mutant red |
| D3 | P3 | seat B was summarised "2 survived" beside "four surviving mutants" | FIXED: seat B's second survivor is named (B3, by design) |
| D4 | P3 | the closure's commit fields were prose and the verdict pending | FIXED: the fold entries cite `2e31d7a7`; the delta entries are in the ledger; verdict accepted |
| D5 | P3 | a bare string item is always amber; names are not length-capped | VERIFIED: D-2 (no usable verdict is "swap"); object names are not capped either; "65 %", "-5%" and a string item beside objects added to the tests |

## Mutants after the folds

See the diagnose `e5e737`, section "B-pass folds" (fold: 9 of 10 red, the tenth equivalent; delta fold: 4 of 4 red).

## Tuning entry
- **2026-12-01** - blast-radius platform - 8 findings; 0 false_alarm; tuning: the author's 16 mutants all hit the
  normaliser's documented rules, none its boundaries: the falsy-but-valid value (a score of 0 under `!x` or `||`), the
  ORDER of two chained steps (filter then cap) and an optional chain that is the only guard against a `null` JSON
  reply. For a pure normaliser, list three boundary mutants beside the rule mutants before calling the set done: a 0 /
  empty-string value through every null check, every pair of chained array steps swapped, and every `?.` turned into
  `.` with a `null` input.
- **2026-12-01 (delta)** - a pin written as "the bad form is absent" (`!includes("parsed.items")`) only bans the
  spelling the author thought of; pin the allowed form instead (count every mention of the name in the window and
  list the sanctioned ones).
