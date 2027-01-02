---
reviewed_at: 2026-12-27T09:43:00+05:30
staged_against: 7b6bcaafc2f9016ff839dba952e2cb95380b0307
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [L1, L21, L22, L23, L29, L34]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; four findings answered in code and text, one left as it is with its reason
---

# B-pass of OI-775 (coach-own-old-answers), BASE c87c2d3 .. HEAD 7b6bcaa

Verdict: no P0, no P1, no P2. 5 findings (4 P3, 1 P4). The core change does what the plan says; the weak points are the tests, the non-conversation rows and a few figures.

## Finding 1 — P3 — L21 tests
- **file:line:** supabase/functions/_shared/memory_retrieval.test.ts:231-239 (against memory_retrieval.ts:87-102, 193)
- **claim:** three breaks that change the function's real behaviour leave all 15 tests green.
- **verification:** run on my own tree (restored after each, `diff` clean): (a) `seen.set(key, out.length)` -> `seen.set(key, 0)`: 15 passed. The test of two equal turns always has the first equal turn at index 0 of `out`, so a wrong index is invisible; a day's summary or other turn before it would show it. (b) `label < 0 ? undefined : label` -> `label`: 15 passed; a kept turn with no label loses its last character (`slice(0,-1)`). No test has a conversation row without the label. (c) `userWordsOnly(near.slice(0, matchCount * 2), query)` before the cut: 15 passed; the test rows are 11, so the number fifteen is only checked as the argument, not as use.
- **suggested-fix:** a fixture with a non-conversation row first and the two equal turns behind it (asserts the right row got the newer day); a label-less conversation row; a fixture with the pregnancy at rank 14 of 15.
- **status:** fixed: three tests more, one for each break; each break is red now.

## Finding 2 — P3 — L21 function correctness / L22
- **file:line:** supabase/functions/_shared/memory_retrieval.ts:79-102, 126-132, 195; ai-proxy/index.ts:1287
- **claim:** "Never throws" (the function's own comment, ai.md "Never throws") is no longer enforced. Before the change nothing in this function looked at a row; now `m.content.lastIndexOf` (:93) runs on every conversation row and `m.content.startsWith` in `userOnly` (:121, run for every row by `memoryLineCap` even with the switch on) throws on a non-string content. The RPC declares `content text NOT NULL`, so it needs a bad row, which the schema forbids today; but then the whole chat turn fails with the outer catch (a 500) instead of going on without the block, and with the switch ON `memoryLineCap` throws where `sanitizeBlock(null)` used to give "".
- **verification:** read the migration (20260331000001:20), `sanitizeBlock` (null -> ""), the call at ai-proxy:1287 (no try around it; the only try is the handler's outer one). Not run live.
- **suggested-fix:** one try/catch in `retrieveRelevantMemories` around the filter (fall back to `near.slice(0, matchCount)`, warn without content), and `typeof m.content === "string"` in `userOnly`.
- **status:** fixed: the filter stands in a try, and a row it cannot read gives the nearest five whole, as before the change; `userOnly` looks at the type first. A test with such a row.

## Finding 3 — P3 — L21 / L23 (C2)
- **file:line:** supabase/functions/_shared/memory_retrieval.ts:87-90, 195; daily-snapshot/index.ts:466-475
- **claim:** rows of other kinds are not deduplicated and now fill the block where they did not before. `daily-snapshot` inserts one `daily_summary` row per extraction, each a cumulative copy of the notes (`merged`), unconditionally, so a user has many near-identical rows (110 live, per the diagnosis). With 15 asked and the conversation rows (the coach's answers) removed, the first five survivors can all be copies of the notes; a user's own turn (the pregnancy) at a lower rank is not shown. Before, the nearest five were shared with turns. The ranking is the same, so the user's turns are not pushed out more than by the same rows before, but the block is no longer a mix.
- **verification:** read daily-snapshot:425-475 and `userWordsOnly` (non-conversation rows go to `out` without a key). Not measured on live data.
- **suggested-fix:** give non-conversation rows the same key (their text) so equal copies stand once, and/or cap the other kinds at two lines.
- **status:** no change: a row of another kind is shown where it was shown before, and never in place of a user's turn that is nearer; near copies of the notes are not equal texts, so the rule for equal turns would not find them.

## Finding 4 — P3 — L22 documents (C7)
- **file:line:** docs/audit/open_issues.md (OI-775, "Left to do"); docs/plans/coach-own-old-answers.md section 6
- **claim:** OI-775 says "39 messages"; the plan's table sums to 33 (10+10+5+5+3) and the text says "33 messages". Also ai.md "5 lines, about 2.2 KB at most": the line is at most 29 (`- [date, conversation] `) + 415 + 15 (`\n[...truncated]`) = 459, five lines plus the 62-character head about 2.36 KB. And ai-proxy/index.ts:1334 still says `retrievalBlock ≤ ~1.2 KB (5 × 200 chars + header)`.
- **verification:** counted from the plan table and from `sanitizeBlock` (maxLen counts the prefix; the marker is added after). ai.md's "the coach's notes (`coach_memory`) are part of every turn, with or without it" is also false: `renderCoachMemoryBlock` is "" in private mode or without a row (ai-proxy:1244-1247).
- **suggested-fix:** 33; "about 2.4 KB"; fix the comment at :1334; "part of every turn unless private mode".
- **status:** fixed: 33 messages; 2.4 KB in ai.md and in the comment of ai-proxy; the notes are not there in private mode or before there are any.

## Finding 5 — P4 — L34 data as text
- **file:line:** supabase/functions/_shared/memory_retrieval.ts:121-125; ai-proxy/index.ts:326-331
- **claim:** `sanitizeBlock` keeps newlines (up to two in a row), so a user's turn can contain a line that looks like a memory line or one beginning `Coach: ...` (the pasted-chat test keeps exactly that). The sentence before the fence says the coach's answer "is not in the block", which is then not true of that text. All of it stays inside the nonce fence, as before the change, so no new reach; the sentence is a little stronger than what holds.
- **verification:** read `sanitizeBlock` (:195-221), the test "a chat with a trainer", `formatRetrievalBlock`.
- **suggested-fix:** none needed for safety; optionally soften to "the coach's answer of that turn is not added".
- **status:** fixed: the sentence says now that the coach's answer to it was left out, not that it is nowhere in the block.

## Seat notes

- C1: Result: 0 defects, 2 findings (F1, F2). `userWordsOnly` read line by line. Label: last `\nCoach: `, no label gives the whole content (right), a label at index 0 gives "" and the row goes. `replace(/^User: /,"")` only once, then trim. The Map index is `out.length` before the push; `out` only grows, so the index stays right with rows of other kinds between (but see F1: no test shows it). A missing `created_at` compares false, no throw; a null or non-string content throws (F2, unreachable by schema). Dedup keeps the nearer content and takes the newer day; the string compare holds for one format from one RPC.
- C2: Result: 1 finding (F3). The cut is after the filter and the order is the nearness; conversation rows never push anything out. Rows of other kinds are not deduplicated and can fill all five lines.
- C3: Result: clean. The preface is built from `USER_SAID` alone. With the switch ON (or no such row) it is "" and the string is `...within it. ` + "" + `It is enclosed in...`, byte for byte the code before (read both texts of the hunk, git show BASE). With lines present the added text is `A line that begins with "The user said:" holds the user's own words of an earlier turn; the coach's answer of that turn is not in the block. ` and nothing else. In the switch-on path a stored row cannot start with `The user said: ` (every writer starts it with `User: `: ai-proxy:1677, rolling-context:92).
- C4: Result: 1 finding (F5, P4). Cap 415 = prefix + 400, applied in `sanitizeBlock` with the prefix inside; the marker is added after, so a line is 459 at most with its date head; block about 2.36 KB (F4 for the stale figures). Line breaks stay. A user text with the literal `[...truncated]` is defanged by `sanitizeBlock`.
- C5: Result: 1 finding (F2). RPC null: `?? []`, source empty. Error: `rpc_error` as before. Unknown kind: kept whole, `sanitizeIdentifier` handles the name. An exception in `userWordsOnly` is not caught anywhere but the handler's outer catch, so the turn fails.
- C6: Result: 1 finding (F1). The tests are green (15, and the two other deno files 2 and 23, and `rule_topic_files_test` 32) and I re-ran five breaks of the diagnosis table (first label 2 red, older day 1, case 3, numbers 1, cap 400 for all 1): all match its counts. Six breaks of my own: stale index 0 green, label-less row green, early cut green, `includes(asked)` red 1 (by accident, the query "q"), `length < 2` red 2, other kinds put first red 2. Tree restored (`diff` clean, `git status` clean).
- C7: Result: 1 finding (F4). Checked and true: line numbers in the diagnosis (1677, 91, 78, 315), registry shifts +2 for the three ai-proxy ranges (none after 1422 is registered), 2.214 once in each file, naming and SECRET_INVENTORY rows (a kill switch, no secret value), the plan's "eight exchanges" (16 entries), "251/110" figures as far as the code allows, "seven older ones taken away". OI-767 entry consistent with OI-775. The plan-review record has no `bpass:` field (needed at platform for the merge; this review is that seat).
- C8: Result: clean. Six payloads, each a list of {name, content}; for each file the content equals `git show 45b7691:<path>` byte for byte (0 differ, 0 missing); no `userWordsOnly` in the ai-proxy payload (so v159 is the way back, as the plan says); no JWT, `sk_`, `rzp_`, `AIza`, `sbp_`, PEM or Bearer string. Deleted: 7 (ai-media-proxy v49, ai-proxy v156, evaluate-rank-promotions v4, i-see-you-callout v4 and v24, pr-detection v4, weekly-report v66); each function keeps at least two older payloads as a way back (ai-proxy v157,158; ai-media-proxy v52,53; evaluate v35,36; i-see-you v25,28; pr-detection v4,29; weekly-report v67,68).

Not done: no run of the live function or model (nothing may reach it), so the plan's section 6 figures are unchecked; the "251 of 251" and "110 daily_summary" counts come from the diagnosis and are not re-measured; F3 not measured on real rows; `test/supabase`, `test/edge_functions`, the full suite and `flutter analyze` not run (out of the brief); no byte print of the whole prompt by running ai-proxy (compared by reading the source and the hunk); the number of tests per break of the diagnosis table checked for five of its 30 rows.

## Triage

Five findings, none of them a P0, P1 or P2. After this review only its answers changed: the guard and its fallback, one sentence, four tests, figures in documents. 19 tests pass, and the six breaks that belong to them are red.

## Tuning entry

- **2026-12-27** - blast-radius platform - 5 findings; 0 false_alarm; tuning: for a filter added in front of a reader, look for what the old reader's never-throws promise rested on, for the kinds of rows the filter leaves alone, and mutate the index and the empty case, not only the visible rule.
