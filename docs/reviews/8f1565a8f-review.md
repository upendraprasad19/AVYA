---
reviewed_at: 2026-12-27T23:11:00+05:30
staged_against: cef369b503fc80b80dbc5c2fb3d12e7a6926f0d8
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror, missing_input]
findings_count: 9
reviewed_commit: 8f1565a8fe3017b7754b0bd27f1f6e180d92f4e1
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal; four more looks, the last at the reviewed commit
---

# Code Review — summary-health-list (efba8e7d5..cef369b50)

Method: code read in the review tree; 22 deno runs (breaks and probes in my own tree, every break put back, `probe_test.ts` left in the tree as an untracked file, not part of the diff); 1 flutter contract run (`rolling_context_excludes_app_event_test.dart`, green). Probe outputs quoted below are from `probe_test.ts` (copy of `archive_user_test.ts` + 4 tests).

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** supabase/functions/rolling-context/index.ts:451-458 (and 441-443 `healthBlocked`)
- **claim:** When every model refuses request A (`blocked`) the night goes on: request B is asked, and when it answers, the turns are stored-over and DELETED although what they said of health was never read (harm a/b). The old path, for the same content (`blocked`), kept a batch that was not full (`answer_blocked`) and deleted only a full one. The new code is worse than what it replaced for the mirror case "A blocked, B not blocked, batch not full". Probe: 60 turns of "I tore my ACL", `health: "blocked"`, B answers: `archived`, 10 turns left, list unchanged `[knee pain]`. The plan table accepts it ("the list stays, B is asked"), but the plan's own text says the loss "is the worst fault"; the only trace is `health_blocked N` in `cron_call_log.errorSummary`.
- **verification:** `probe_test.ts` "PROBE: blocked health, ok prose: turns go" prints `PROBE blocked archived 10 [{"what":"knee pain, left side",...}]`; test `archive_user_test.ts:881` pins exactly this behaviour as wanted.
- **suggested-fix:** On `healthBlocked`, treat the night as the old `answer_blocked`: keep a batch that is not full (the rows then grow into a full batch, as before), delete only a full batch, and count it. Or: a blocked A with B ok on a non-full batch stores nothing and deletes nothing.
- **status:** fixed: such turns stay, B is not asked; a full batch goes on, because the same turns would be refused every night (counted as `health_blocked`)

## Finding 2 — P2 — writer_reader_drift
- **file:line:** supabase/functions/rolling-context/health_facts.ts:99-105 (`listIn`, `factsAfter`)
- **claim:** An answer that is valid JSON but carries none of the three keys (`{}`, `{"facts":[...]}`, `{"new_facts":[...]}`, `{"result":{...}}`) is read as "nothing is different". The turns are then folded and deleted and the facts the model did say are lost (harm a). Only a wrong TYPE of a key counts as unreadable. `health_facts_test.ts:15` pins `{}` as "changes nothing", so the pin hides this. Probe: answer `{"facts":[{"what":"wrist pain",...}]}` gives `archived`, 10 turns left, list `[knee]` only.
- **verification:** `probe_test.ts` "PROBE: schema-wrong answer deletes turns without facts" prints `PROBE wrongkeys archived 10 [{"what":"knee pain, left side",...}]`.
- **suggested-fix:** In `factsAfter` return null unless `said` has at least one of `new`, `changed`, `ended` as an array (the instruction already says each is `[]` when there is nothing), keep `{"new":null}` only if wanted; change the test at :15 accordingly.
- **status:** fixed: one of the three keys, no list under another name, words for each new fact; else asked once more, then nothing is stored or deleted

## Finding 3 — P2 — guard_without_its_mirror
- **file:line:** supabase/functions/rolling-context/summary_carry.ts:42-55 with index.ts:515-521 (`store(before?.text ?? "")`)
- **claim:** A row whose `fitness_summary` is the empty string is invisible to `readSummarySoFar` (`.neq(... , "")`), but that is the row that carries the newest `health_facts`. It is written when a full batch's prose is refused, `before` is null (first night, or the last row had prose "") and the list becomes empty (the user ended the last fact): `withHealthLine([], "")` is `""`. The next night reads the OLDER row's list and the ended fact comes back (harm a: an injury invented; also f). Probe: night 1 (full batch, refused prose) stores `- Wrist pain (Dec 2026)` with prose ""; night 2 ends it ("over", refused prose) and stores `fitness_summary:""`, `health_facts:[]`; night 3 asks A with `1. wrist pain (Dec 2026)`.
- **verification:** `probe_test.ts` "PROBE: an ended fact on a night whose prose is empty comes back": night 3 prints `1. wrist pain (Dec 2026)`.
- **suggested-fix:** Read the list with a query of its own (newest row with `snapshot_json->health_facts` not null, no condition on the text) and the prose from the text query; that also removes Findings 3/5 and the "different nights" mix. Smaller: never store an empty `fitness_summary` with a list (store a one-word marker or skip `neq ''` for the list).
- **status:** fixed: the day has a text ("Nothing noted yet."), so its empty list counts

## Finding 4 — P2 — function_exception_swallow
- **file:line:** supabase/functions/rolling-context/index.ts:451-458
- **claim:** An answer of A that cannot be read (`health_unread`) deletes nothing, also on a full batch. A full batch is the same oldest turns every night, so a user whose A answer is unreadable for those turns (a text that makes the model answer in prose, a cut at `maxTokens: 1500`, a list that grows) is stuck for ever: A is asked again nightly, the chat grows past the batch, nothing is stored (harm b). The old path took the opposite decision for exactly this "same one every night" case (index.ts:511-513 comment) and deleted a full batch after a refusal. The log has only a count (`health_unread N`), no user and no number of nights, so a user who is stuck for ever looks like a new one each night.
- **verification:** `archive_user_test.ts:871` pins "a full batch too" as wanted; no test asks what a third night does.
- **suggested-fix:** A bounded way out: keep a counter of unreadable nights in the day's row (or the newest row) and, after N, treat A as `healthBlocked` for a full batch (turns go, count in the log), or shrink the batch for the next night. Add a log count of nights per user without an id (the count of users with `health_unread` two nights in a row).
- **status:** accepted: asked twice a night with more room for the answer; a night in which it happens to everybody is failed. Losing the facts is worse than a chat that grows

## Finding 5 — P3 — function_exception_swallow
- **file:line:** supabase/functions/rolling-context/summary_carry.ts:53
- **claim:** `(data ?? []).map((d) => factsOf(...)).find(...)` runs `factsOf` on all five rows (`.map` is eager), so a stored `health_facts` that is no list in ANY of the five newest rows with a summary, also an old one that the newest list makes irrelevant, throws `earlier_read_failed`, and since no night then writes a row, it stays among the five for ever (harm b). Probe: newest row fine, older row `health_facts:"oops"`: `earlier_read_failed`. Only the user themselves can write it (RLS), as the plan says, so P3.
- **verification:** `probe_test.ts` "PROBE: a corrupt list in an old row..." prints `PROBE old-corrupt state earlier_read_failed`; the test at `archive_user_test.ts:922` only puts the bad value in the newest row.
- **suggested-fix:** Loop with an early return (or Finding 3's own query), so only the list that is used must be a list.
- **status:** fixed: a day whose list is none is passed over

## Finding 6 — P3 — guard_without_its_mirror (tests)
- **file:line:** supabase/functions/rolling-context/health_facts_test.ts, archive_user_test.ts
- **claim:** Breaks a later change would make that stay green (all 5 rolling-context files, 75 passed):
  - B1 `last: ...forMemory[forMemory.length - 1]` -> `forMemory[0]` (month of the newest turn becomes the oldest's);
  - B2 `last:` taken as the UTC date (`toISOString().slice(0,10)`) instead of `istDateStr` (a turn at 20:00 UTC on a month's last day gets the wrong month; the plan says "the month in IST");
  - B3 `year[1] <= today.slice(0,4)` -> `<` (a fact of this very year: "2026" falls back to the newest turn's month);
  - B4 `JSON.stringify(earlier?.facts ?? [])` -> `JSON.stringify(earlier?.facts)` (a first night with a refused full batch and no health then stores an empty row);
  - X1 `sanitizeBlock(numbered(facts), { maxLen: 8000 })` -> `800` (a list longer than the limit is cut inside the prompt, fact numbers beyond it are never seen).
  Red (for contrast, 1 failing test each unless noted): refusal-branch store/delete order swapped, unreadable answer taken as nothing, ENDS list widened to `general`, dedupe of new facts removed, `.limit(5)` -> 2, refused text stored instead of before-prose, `healthBlocked` unset, facts read from the newest row only, `NIGHT_KEYS` without `fitness_prose` / without `health_facts` (snapshot_merge_test, 1 failing), `withHealthLine` without the filter (6 failing), fallback month from `day.today`, `factsOf` without the trim.
- **verification:** `python3 brk.py <name>` runs in the review dir; B1/B2/B3/B4/X1 print `ok | 75 passed | 0 failed`.
- **suggested-fix:** one case with a turn at 20:00 UTC on a month's last day and a fact without a date, two nights with the newest turn not the first, a fact of this year with `"2026"`, a first night with a refused full batch and no health (expects no row), a list of 60 facts in the request.
- **status:** fixed: a test for each of the five; red in the second and third look

## Finding 7 — P3 — blast_radius_mismatch (cost, time)
- **file:line:** supabase/functions/rolling-context/index.ts:182-193, 214-228 (`retries: 1`, `timeoutMs: 15_000` on both requests)
- **claim:** Two requests a user: the worst case per user rises from 4 to 8 Gemini calls and from about 60 s to 120 s (A and B each: 2 models x 2 passes x 15 s, plus backoff), and the input is the whole batch (up to 28k characters) twice. The comment above B's `retries: 1` (Hermes L21 F3, "4 calls/user worst case ... against the SAME shared quota ai-proxy's live user-facing chat depends on") is now wrong by a factor of two and A has no such comment. `archiveAll` has no deadline; a stopped night is safe (store before delete, A idempotent on a re-read), but with the longest chat first the short ones wait longer. Nothing states a count of users the night still finishes.
- **verification:** read of index.ts; `gemini_backoff_retry_test.ts` (not run, out of my list) pins retries 1 for all.
- **suggested-fix:** update the comment with the new worst case; consider `retries: 0` for A (it is asked again the next night), and a time budget in `archiveAll` that stops between users.
- **status:** fixed in the comment and the plan (8 calls, 12 at worst); a night cut off half way has stored before it deleted

## Finding 8 — P3 — writer_reader_drift (prose short of 200)
- **file:line:** supabase/functions/rolling-context/index.ts:507-523 with `MIN_SUMMARY_CHARS`
- **claim:** B is told to write nothing of health, but its output must still be 200 characters or more and not under a third of the earlier prose. A user whose chat is mostly health gets a short prose, `summary_refused` every night; a batch that is not full stores nothing, so the coach does not carry the new fact until the batch is full (days or weeks) though A had it right. The old text had health inside the 200. Not a loss, a delay, so P3.
- **verification:** code path only (`store` runs only after the length check, or on a full batch).
- **suggested-fix:** When A changed the list and B is refused for length alone, store the list with the old prose on a batch that is not full too (the refusal branch already knows how: `store(before?.text ?? "")`).
- **status:** fixed: the facts are stored on such a night, the turns stay

## Finding 9 — P3 — documents
- **file:line:** docs/snapshot_contract.yaml:816-821; docs/sot_registry.yaml (coach_chat_archive class_constraints 2 and 3, ~26112-26121); docs/diagnoses/2026-12-27-summary-writes-facts-anew-7b41d9.md (front matter, symptom, readers)
- **claim:** (1) `snapshot_contract.yaml` still says "none under 200 characters is written"; the refusal branch stores the line alone (`- Wrist pain (Dec 2026)`, tested at archive_user_test.ts:887). (2) `class_constraints` 2 ("no answer ... deletes nothing") and 3 ("Then nothing is deleted, unless more turns wait behind a full batch") were not updated: `health_unread` deletes nothing, `healthBlocked` and a wrongly keyed answer delete, and the refusal branch now stores a list. (3) Diagnose cites `factsAfter` at line 90 (it is 93) and `_syncFitnessSummary` at line 3431 (it is 3443). (4) The diagnose says wordings that stopped the first fault lost a true injury "21 of 22"; the plan's table for the same measure holds 5 of 5 and 4 of 4 (and 0 of 3 twice); no document shows 21 of 22. (5) The plan's design after round 2 (the five reasons, `ENDS` in code, the table of 115 answers) was never read by a plan review; the record says "Round 3 reads that text with the code": this pass is that read, so `review_rounds: 2` does not cover the final text. (6) The unbounded line: `health_facts` has no cap on count, the line is never cut, and the client drops `fitness_summary` as a last resort when the snapshot is over 10 KB (`ai_service.dart:270`); a long list can drop the whole text, health line included.
- **verification:** `grep -n "export function factsAfter" health_facts.ts` = 93; `grep -n "_syncFitnessSummary" sync_service.dart` = 3443; the plan table vs the diagnose symptom.
- **suggested-fix:** correct the four texts; cap the list (count and the line's length) or state the cap that the coach's snapshot gives.
- **status:** fixed: contract, register, diagnosis, plan

## Triage
All nine findings are answered above. **Second look (039c509d4): needs-changes**, 1 P2, 4 P3. The P2 (a fact copied wrong is dropped without a trace) is fixed: the first answer is read strictly and asked for again, the second counts and is counted. **Third look (deeacb621): converged**, nothing of P0 to P2; 13 breaks, each red. Its four P3:
- N2-1 (only "none", "nothing", "n/a" are dropped as a new fact): accepted. In the 114 answers of the model on the health facts it was not noticed; the user can say that it is wrong.
- N2-2 (two changed facts to the same words): accepted, a double that ends together or not is no lost fact.
- N2-3 (first answer guessed, second refused, full batch): accepted, three rare things in one night.
- N2-4 (register sentence): fixed with this file.

**Fourth look (ff702a1be, the code holds an allergy): converged**, 3 P3: the pattern was too wide for "sensitive" and too narrow for Hindi (fixed); a fact that holds an illness and an allergy is held whole (accepted, nothing is lost); no test for a turn whose reply failed (fixed). **Fifth look (8f1565a8f, only the user's own words count): converged**, 4 breaks, each red, 1 P3: "food sensitivities" is not held and "sensitive to cold" counts as an allergy word (accepted: either one hurts only beside a wrong answer of the model, and the facts it writes mostly say "allergy").

## Seat notes

D1 result: orders checked for an empty list, a list, a full batch, a batch that is not full; store always comes before delete (success path index.ts:526-527; refusal branch :515-521, tested); a store that fails deletes nothing. Turns ARE deleted with their health words nowhere in three cases: A blocked (F1), A answered with other keys (F2), and A reading right but the model missing a fact (accepted, a model fault). `health_unread`/`no_answer` delete nothing, also on a full batch, which can stay for ever (F4). A kill between store and delete is safe (A is idempotent on a re-read). A re-read after an end renumbers the list: a model that names the wrong number could end another fact (not reproduced, P3 in thought only).
D2 result: the prose comes from the newest row with a non-empty `fitness_summary`, the list from the newest of the five rows that has a list, so they can be from different nights (off-switch nights, `fitness_summary:""` rows); the prose is accepted only when the text ends with it. Newest row without a list: the older list is used with the whole newer text as prose (documented). A list that is no list: throws, also from an old row (F5). An empty list `[]` in the newest row counts as a list (find on `!== null`). An empty-text row hides its list (F3).
D3 result: `factsAfter` does not mutate its input (new objects, new array); order = old facts in place, new ones appended; empty input and `[]`/`{}` handled (see F2 for `{}`); `placeOf` takes `true`, `[1]`, `"0x1"`, `"1e0"` as 1 (not tested; a model will not write them; P4); a `changed` that equals another fact makes a double (not deduped); `monthOf` is IST only as far as `last` is (F6 B2 stays green); `healthLine`/`numbered`/`withHealthLine` are right for empty lists; `whenOf` handles the year of today and a month after today (B3 stays green).
D4 result: `carryInstruction` is byte-identical to efba8e7d5 and to ea79f4ed9 (`git diff` of `summary_carry.ts` shows only additions and `readSummarySoFar`); the off request is built by the same code with `facts` undefined (no `temperature`, same user prompt); the golden `testdata/summary_request.json` is untouched and compared by `archive_user_test.ts:623`. With the switch off `readSummarySoFar` returns the same text/date and `facts: []`; the store writes the same four keys. A same-day row written earlier with the list on keeps its two list keys (spread of the existing row) next to the off text; the prose guard (`endsWith`) covers the text, the list is then stale for that day.
D5 result: writers of the day's row: rolling-context (store), daily-snapshot (`mergePush` strips both new keys; with `DISABLE_SNAPSHOT_MERGE_SAFE_UPSERT=true` the blind replace still drops them, as for the old four), morning-alert and future-prediction (spread of the existing row keep them). Readers: only `readSummarySoFar`. The phone reads `snapshot_json->>fitness_summary` (sync_service.dart:3450-3460) and so sees the health line, not the two keys; ai-proxy, ai-media-proxy, weekly-report, streak-guardian read `id` or other keys; no export reads the blob. The read-modify-write race of the phone's push against the night's store (OI-233) can still drop the night's list after the turns are deleted: unchanged by this diff.
D6 result: no new log writes words of the user or of the model (`health_facts is no list` has none; `health_unread` has no log line, only a count); `ask` passes `lastError` to `reportGeminiExhaustion` as before. Counted: `no_answer`, `health_unread`, `health_blocked`, `store_failed`, `earlier_read_failed`. Not counted per user: a user stuck for ever (F4, F5) shows the same count each night with no id.
D7 result: 16 breaks run (one deno run each over the five rolling-context test files; B13 over snapshot_merge_test); 5 stay green (B1, B2, B3, B4, X1: F6), the others are red.
D8 result: F7; the limits 15 s, 1 retry, 1,500/1,200 tokens are pinned by the goldens; no deadline in `archiveAll`; a night cut off half way is safe by the order store, delete.
D9 result: F9; `NIGHT_KEYS` now six names and the registry/contract say "six"/list them; the 115 answers add up (74+6+19+16); the 54 breaks and the 14 rows could not be checked.

Not done: `gemini3_callsites_test.ts` and `gemini_backoff_retry_test.ts` (edited in the diff; outside the run list, so not run; read only); `deno check`; `summary_model_test.ts` against the live model (SUMMARY_MODEL_CHECK off); the 54 breaks of the plan and the 42 cases against a model; flutter contract tests other than `rolling_context_excludes_app_event_test.dart`; the live row counts (14 summaries) and any live deploy state; `daily-snapshot`'s own tests.

## Tuning entry
- **2026-12-27** - blast-radius catastrophic - 9 findings; 0 false_alarm; tuning: a seat that probes whole nights with a copy of the test harness finds what the tests pin as wanted; ask for it in the brief; the seat found its three P2 by probing the night with a copy of the harness rather than by reading the tests' own cases.
