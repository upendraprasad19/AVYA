---
reviewed_at: 2026-12-25T13:56:14+05:30
staged_against: 23faad286c044f2c193b2d2bbe97a6e70e07d370
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [rule-25 parity, writer/reader, test mutation, fake fidelity, docs truth, mirror cases]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); all five points fixed in the commit after this one
---

# B-pass: OI-727 one row rule for the night's hours (server)

Baseline in my tree: Deno 30 passed / 0 failed; `deno check i-see-you-callout/index.ts` clean; Dart `sleep_row_hours_parity_test.dart` + `coach_one_rule_registry_test.dart` green (34 tests).

## Findings (no P0, no P1, no P2)

1. **P3 - supabase/functions/i-see-you-callout/pr_moment_test.ts:101-110 (error branch).** The failed-read test covers only an error WITH a code (PGRST116). The fallback `: "error"` in pr_moment.ts:48 is untested. Checked: break 1 (`${error.code}` in place of the typeof ternary) leaves 30/30 green; a code-less error would log "undefined". Fix: one more case with a table that answers `{data:null, error:{}}` (or a thrown-free error without code) and assert the line ends "error".
   - **status:** fixed: a case with an error without a code; the seat's break 1 reddens 1 test now.
2. **P3 - sleep_row_fixture.json, bounds.** Only 0.1 and 24.01 sit near the edges. Break 2 (`v > 0.05`) and break 3 (`v <= 24.005`) both stay green. A stored 0.04 / 24.004 would differ from the app (`v > 0`, `v <= 24`). Fix: add rows 0.01 (or 5e-324) -> itself and 24.001 -> null to the fixture; both sides read it, so the Dart side gets them too.
   - **status:** fixed: rows 0.01 and 24.001 in the fixture, for both sides; breaks 2 and 3 redden 1 test each.
3. **P3 - pr_moment_test.ts reader tests call the reader only for `u1`.** Break 8 (`.eq("user_id", "u1")` in place of `userId`) is green. Another user's rows exist in the table (u2) but only as a filter target. Fix: also assert `sleepHoursReader(db, "u2")("2026-12-02") === 3`.
   - **status:** fixed: the reader is asked for `u2` as well; break 8 reddens 1 test.
4. **P3 - index_test.ts:31-32 pin is quote-sensitive.** `src.includes('"sleep_logs"')` only sees double quotes. Break 4 (a `supabase.from('sleep_logs')` added to index.ts with single quotes) stays green. Fix: match `/sleep_logs/` on the code-only source (the comment at index.ts holds no such text today; check) or both quote kinds.
   - **status:** fixed: the pin is `/sleep_logs/`, whatever the quotes; break 4 reddens 1 test.
5. **P3 - docs imprecision (naming_conventions.md:935, coach-one-rule.md row 114, plan "The change" 1).** They say the server states "`sleep_hours`, else `duration_hrs`". The only server read selects `duration_hrs` (pr_moment.ts:43; the cloud has no `sleep_hours` column, backups/live_schema_columns.json:403-413), so the first branch of the port is never reached on a real row. The plan says so for the column; the glossary does not. Not false for the function, misleading for the reader. Fix: add "the server's read has the cloud column only" to the glossary row.
   - **status:** fixed: the glossary and the plan say that the table has `duration_hrs` only.

Break 7 (drop `|| Array.isArray(row)`) is an EQUIVALENT mutant (a list has no such key), not a finding.

## Seat notes

- **C1** Same: table `sleep_logs`, `.select("duration_hrs")`, `.eq("user_id")`, `.eq("date")`, `.maybeSingle()`, same warn text (code if string else "error"). No row -> data null -> null (old: `row?.duration_hrs` undefined -> null). Error -> data null -> null + log (same). Error without code -> "error" (same, but untested: finding 1). Two rows -> PGRST116, null, logged (same). Thrown fetch/client: the old async callback and the new one both reject and neither catches; the rejection reaches prAfterBadSleep's caller exactly as before (the callback is awaited at pr_moment.ts:95 in both). Changes of answer: a stored 0 (was 0 -> "0.0h" message, now null), a negative or >24 (was a number, now null), a numeric text (was a number, now null: numeric column arrives as JSON number, so none real). Old `sleepHoursOf("abc")` etc. null, same.
- **C2** Port vs app (health_read_service.dart:69-76): same order, same `> 0 && <= 24`; Dart `row is! Map` vs TS object/non-null/non-array; Dart bool/String/null not `num`, TS typeof number; NaN/Infinity null in both (comparisons false/ >24). My values beyond the fixture: 0.04 -> 0.04 both; -0 -> null both (`-0 > 0` false); 1e-9 -> itself both; 24.0000001 -> null both; 5e-324 -> itself both; {sleep_hours: NaN, duration_hrs: 7} -> 7 both; {sleep_hours: 25, duration_hrs: 0} -> null; row with extra keys -> same. Parity test green. Difference only at JSON-impossible inputs (Dart `Map` with non-string keys; irrelevant).
- **C3** 8 breaks of my own, each applied (grep: occurrence count 1, replaced text present) and restored (file equals the original): 1 error-without-code text: GREEN (finding 1); 2 `v > 0.05`: GREEN (2); 3 `v <= 24.005`: GREEN (2); 4 single-quoted extra `from('sleep_logs')` in index.ts: GREEN (4); 5 `hours >= BAD_SLEEP_HOURS` -> `>` : 1 red (exactly-6h case is covered); 6 drop `row === null` guard: 3 red; 7 drop Array.isArray: green, equivalent; 8 hardcode user "u1": GREEN (3).
- **C4** The fake: serves only asked columns, rejects an unknown column with 42703 (real PostgREST does, 42703 undefined_column), filters by every eq, >1 hit -> PGRST116 data null (matches supabase-js maybeSingle on 2 rows), 0 hits -> data null no error (matches). Deviations: `select("*")` is refused (the real server accepts it), so a legitimate switch to "*" would go red; no `select` -> `{}` (the real server sends all columns), so dropping select reddens, harmlessly; eq uses `===` on the date string (same as a text date). Where the tests rely on it (own row, other user's row, no row, error code, columns asked) it behaves as the real client. Cannot fake a thrown client; none is tested.
- **C5** Plan, record, diagnose (writer/reader lines 80, 137, 318, 228 checked: right; "30 tests" right; 15 + 4 breaks = 19 listed matches the plan), coach-one-rule row 114 (registry test green, `pinned` with port and fixture), naming_conventions rows 193 and 935 (Hive fields `sleep_hours`/`duration_hrs`, cloud `duration_hrs`: right), sot_registry (sleep_row.ts 6-13 holds the function at 7-13; pr_moment.ts 1-9999 as the other entries; the two health_read_service ranges 39-48/53-64 untouched file, still right; the `server_pr_value` entry updated), open_issues OI-727 (branch/diagnose names right; Status stays OPEN), supabase/functions/CLAUDE.md (the one changed sentence is true). No false statement found; only finding 5. I could not check live claims (0 rows, v25, archive): no network.
- **C6** For a real row the new code is not worse: the app writers refuse <=0 and >24 (health_write_service.dart:86, 142; ai_coach_provider.dart:2047), so no real row differs. Other server readers of a night's hours: none state it (grep supabase/functions: pr_moment.ts reads; restore-user-snapshot copies rows; write_claim_prompt.ts only names the field in a prompt example; compute_coach_signals averages in SQL, an own row). pr_moment.ts:97 keeps a now redundant `!Number.isFinite`.

Not done: no live check (row counts, v25 payload, `verify_jwt`), no deploy of the payload diff, no whole Dart suite, no Hive/e2e run of the app; the breaks of the plan's 19 not repeated; docs outside the listed files not read for stale `sleepHoursOf` beyond a grep (only frozen reviews/closure ledgers mention it).

## Tuning entry

- **2026-12-25** - blast-radius platform - 5 findings; 0 false_alarm; tuning: tests that pin a rule at its boundary need a row just inside and just outside (not only 0.1 / 24.01); a reader test should call the reader for a second user, and a "no read here" pin should match every quote style.
