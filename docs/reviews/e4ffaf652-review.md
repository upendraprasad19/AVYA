---
reviewed_at: 2026-12-26T03:00:56+05:30
staged_against: e4ffaf652180e503a36bdc39677784ec2a106f9a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, missing_input, function_exception_swallow]
findings_count: 3
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; GitHub's checks were green on the reviewed commit.
---

# Code Review — e4ffaf652 (base f2752696c), long-chat-found-again

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/sync/sync_coach.dart:516-541 (`final hits = await _coachRowsByText(...)`, `final existing = hits.firstOrNull;`, the `hitKey` rule)
- **claim:** Step 2 now holds a LIST (up to 10 rows, oldest first, for a long text) but still judges only its first row. (a) If the oldest row carries another turn's `client_key`, the rule "a hit with another turn's key is that turn" abandons the look-up although a later keyless row of this turn is in the list: the turn goes up again as a keyed orphan. (b) Step 2 never consults `stampedIds` (step 1 does, `excludeIds`), so two identical long turns whose rows are keyless: T1 takes row R1 in step 1, T2 (key without an instant, or outside the window) takes the oldest row of step 2 = R1 too: two local turns, one cloud id. For a short text this was already so (limit 1, no order); for a long one it is newly reachable, because such a turn used to go up as its own row.
- **verification:** read 505-541 and 611-636; `grep -n stampedIds lib/core/services/sync/sync_coach.dart` shows no use inside the step 2 block. Reach is small: only keyless rows (the plan's own "who is hit").
- **suggested-fix:** pick the first row of `hits` that is neither another turn's key nor a key of `stampedIds` mapped to another local turn; a test with two long keyless turns and rows R1, R2 in one pass.
- **status:** fixed. Step 2 leaves out rows with another turn's key and takes the first that no other local turn holds; when all are held it takes the first, as before, so nothing goes up that did not go up until now. New test: "step 2 passes over another turn's row and one another local turn holds".

## Finding 2 — P3 — writer_reader_drift (documents)
- **file:line:** docs/architecture/sync.md:587-589 ("the phone compares the whole"); docs/sot_registry.yaml (changed row near 9299-9304: "Both compare the WHOLE text")
- **claim:** False as worded: the phone also keeps a row that holds exactly the first 500 characters (the food entry), `sync_coach.dart:668-671`. The plan and coach.md say it right.
- **verification:** read `_coachRowsByText` (`stored?.trim() == userMsg || stored == beginning`).
- **suggested-fix:** "compares the whole text, or exactly its first 500 characters (a food entry)".
- **status:** fixed. Both sentences name the food entry's 500 characters.

## Finding 3 — P3 — writer_reader_drift (documents)
- **file:line:** docs/diagnoses/2026-12-26-long-chat-message-goes-up-twice-8d40ea.md, `forbidden_patterns_checked` ("No request grows beyond the longest of today by more than about twenty signs")
- **claim:** Not true per request: for a text of 500 `%`, `_` or `\` the address was 1,500 characters (`%25` each) and is now 3,000 (`%5C%25`); `like.` against `eq.` and `,user_message` add more. What holds, and what the plan says, is that the LONGEST address (500 Hindi letters, 4,500) does not grow, because an escaped ASCII sign takes 6 characters and a Hindi letter 9.
- **verification:** arithmetic on percent-encoding; `coachLikePrefix` escapes after the cut.
- **suggested-fix:** reword to the plan's sentence.
- **status:** fixed. The diagnosis says which address grows and by how much.

## Seat notes

K1 Diff of lib/ read line by line: no defect beyond Finding 1. Types hold (`PostgrestFilterBuilder` is a `PostgrestTransformBuilder`, so the `order`/no-order ternary types; `.limit` returns the list). The old `maybeSingle()` of step 2 is now a plain `.limit(1)` list: same query string, a different `Accept` header, harmless. Not run (no Dart allowed).
K2 `_coachRowsByText`: columns, `eq user_id`, `narrow`, order only for long or step 1, limit 10 for long. Short text: the two requests equal the old ones (step 1 order asc limit 10; step 2 no order limit 1). Rows are typed maps; `row['user_message'] as String?` handles null (dropped); a non-String column would throw (not possible for `text`), and a throw in step 2 is caught by the outer catch as before, in step 1 by its own catch.
K3 `coachLikePrefix`: no failing input found among `% _ \ *`, newline, Hindi, emoji at 499/500 (cut backs off, escaped after the cut, row still begins with it). Only a stored row with a BLANK BEFORE the text would not match (the phone's `userMsg` is trimmed, the server stores the message as sent); the input bar, the speech join and the food box all trim, so no writer is known. `*` becomes `%` in PostgREST: more rows, dropped by the comparison.
K4 Step 1 excludes rows stamped onto another local turn; step 2 does not: Finding 1. A long hit with another key: skipped by the same rule as before, but only the first row is judged: Finding 1. The food row (no key) passes step 1's `client_key is null` filter and the `beginning` comparison; a keyless chat row of exactly the first 500 characters of a longer later message would be taken for it (needs a keyless 500-character chat row within 15 minutes; no known writer today).
K5 Per long turn: at most 2 requests, each at most 10 rows with `user_message` (5,000 characters, up to some 15 KB for Hindi): about 300 KB worst case per turn, but only rows that begin with the same 500 characters inside a 15 minute (step 1) or 5 minute (step 2) window come back, so 0 to 2 rows normally. Hundreds of unlinked turns: each is its own pair of requests; the worst case needs ten same-prefix rows in each window. Before: step 1 read two short columns of 0 rows, step 2 one row of 3 columns. Address: not longer than today's longest (see Finding 3 for the wording). Short texts: unchanged.
K6 Tests are strong; I found no break that stays green. One gap: no test of a LONG step-2 hit that carries another turn's key (Finding 1a). The stub's `like` (`%`, `_`, backslash escape, `*` to `%` first, dotAll) does what PostgREST/Postgres do; its select projection works because postgrest-dart strips blanks from the column list (the test asserts `id,created_at,user_message`). Breaks, all in lib/core/services/sync/sync_coach.dart, each exact text unique in the file (checked); expected red in test/sync/coach_late_link_test.dart unless noted:
  1. from `return stored?.trim() == userMsg || stored == beginning;` to `return stored == userMsg || stored == beginning;`
  2. from `.limit(long ? kCoachTurnWindowLimit : limit);` to `.limit(limit);`
  3. from `final long = userMsg.length > kCoachLookupTextMax;` to `final long = userMsg.length >= kCoachLookupTextMax;`
  4. from `final existing = hits.firstOrNull;` to `final existing = hits.lastOrNull;` (also test/contracts/sync_coach_cross_channel_dedup_test.dart pins the old line: red there too)
  5. from `RegExp(r'[\\%_]')` to `RegExp(r'[%_]')`
  6. from `final beginning = cutText(userMsg, kCoachLookupTextMax);` to `final beginning = userMsg.substring(0, kCoachLookupTextMax);`
  7. from `final rows = await (long || oldestFirst` to `final rows = await (oldestFirst`
  8. from `return stored?.trim() == userMsg || stored == beginning;` to `return stored?.trim() == userMsg || (stored != null && stored.startsWith(beginning));`
K7 Documents: false statements are Findings 2 and 3. Checked true against the code: plan sections 2, 3, 5 (two requests unchanged for a short text, limit 10, older row in step 2, nearer in step 1); the diagnosis line numbers (382, 572, 645, ai-proxy 1207); the eleven tests of the group; OI-757 (`ai-proxy/index.ts:1124` `.eq("user_message", message)`, the error not read at 1122, the 5,000 cap at 1043; 17,000/33,000 as in the plan, not re-measured, no network); OI-755 moved to closed_issues, none left open; coach.md row. sot_registry: every changed `line_range` of sync_coach.dart opened at HEAD: 774-973, 382-973, 346-347, 987-1043, 319-364, 382-589 all start at the signature or the cited statement and end at the closing brace; the base/HEAD offsets (+13 before the new reader, +53 after) agree. The record's claim "the phone and the server store a message without blanks before it" holds for the input bar, speech join and food box.

Not done
- No Dart/Flutter command (not allowed): compile, analyze and the test run are unchecked; "541 tests stay green" and "24 + 31 breaks caught" are the author's statements, not re-run.
- The `like` behaviour against a real PostgREST/Postgres was not re-tried (no docker, no network); read from the stub and the author's trial only.
- OI-757's live measurement (17,000 / 33,000) not re-done.
- Other test files that use SyncStubServer (19 files) were not read for readers of an unselected column, which the new projection would now hide.

## Triage notes
Terminal: three of three fixed.

## Tuning entry
- **2026-12-26** - blast-radius platform - 3 findings; 0 false_alarm; tuning: none (guard_without_its_mirror: a guard that judged one row now sits beside a list of ten, ask whether the first is the only one judged).
