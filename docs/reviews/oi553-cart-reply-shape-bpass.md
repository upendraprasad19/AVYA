---
reviewed_at: 2026-12-01T17:45:34+05:30
branch: oi553-cart-reply-shape
review_type: b-pass
staged_against: 387447ff
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on 704c3cfe..387447ff, the CI-green head of PR #383; one delta seat on the fold commit)
lens_set: [test_passes_for_wrong_reason, writer_reader_drift, guard_without_its_mirror, record]
findings_count: 8
verdict: pending
verdict_note: two seats, no P0/P1; four surviving mutants (P2 test gaps) and four P3s, folded; delta seat pending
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
- **Seat B (the reader test, the shared fixture, the word list, the records):** 9 mutants, 2 survived.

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

## Delta seat

Pending (fresh Sonnet, detached worktree at the fold commit).

## Mutants after the folds

See the diagnose `e5e737`, section "B-pass folds" (9 of 10 red; the tenth is equivalent and recorded).

## Tuning entry
- **2026-12-01** - blast-radius platform - 8 findings; 0 false_alarm; tuning: the author's 16 mutants all hit the
  normaliser's documented rules, none its boundaries: the falsy-but-valid value (a score of 0 under `!x` or `||`), the
  ORDER of two chained steps (filter then cap) and an optional chain that is the only guard against a `null` JSON
  reply. For a pure normaliser, list three boundary mutants beside the rule mutants before calling the set done: a 0 /
  empty-string value through every null check, every pair of chained array steps swapped, and every `?.` turned into
  `.` with a `null` input.
