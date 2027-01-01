---
reviewed_at: 2026-12-25T21:32:08+05:30
staged_against: fabcd3300629681a93be3337c7f3a0e1ad1b3269
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, moved_prose, inserted_lines_registry_ranges]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); all six points are answered, five breaks of the new conditions were caught.
---

# Code Review — AS6e-2a, base 4cf3ec42c..fabcd3300

No P0, no P1, no P2. Six small findings (P3). Server tests: 80 passed on the clean tree. App tests (answer, view, text, screen): 65 passed. `dart analyze` of lib/features/profile, lib/core/router, lib/core/copy: infos only (one `use_key_in_widget_constructors` at review_doc_view.dart:129, on the moved helper).

## Finding 1 — P3 — writer_reader_drift (`several` is true for a user with one row, in a race)
- **file:line:** supabase/functions/progress-review/index.ts:196-201
- **claim:** `several = earlier.length > 0` counts every row read before the write, the row of THIS period too. Two phones at once: A's insert lands after B's `readStored(period)` (null) and before B's `readNewest`; B's `earlier` then holds A's row, B's upsert does nothing (`ignoreDuplicates`), `saved` is A's row, and B answers `stored: true, several: true`. If that was the user's first review the table holds one row, so the app shows ALL REVIEWS for a page with one row (C7: `several` must be true exactly when there is more than one). The same row also decides the wording of the review that is never stored.
- **verification:** read index.ts:185-212 (order: readStored, readNewest, upsert, readStored). No test puts the winner's row into `earlier`.
- **suggested-fix:** `several = earlier.some((r) => r.period_key !== periodKey)`, and take the wording from the newest row of another period. One test with the double that adds the row between the two reads.
- **status:** fixed: rows of this period are left out of the earlier ones; test "another phone was quicker with this month's review"

## Finding 2 — P3 — function_exception_swallow (a failed read of the earlier ones takes the whole write down)
- **file:line:** supabase/functions/progress-review/index.ts:196, 144-150
- **claim:** `readNewest` / `hasSeveral` throw `StoreError` on any read error, so the comparison, which is an extra, can turn the review of this month (or the `status` Home asks at each start) into a 500. Nothing is spent (no write happened), so it is harm (e) only, and the table is the same one `readStored` reads a line earlier; the correlation of the failures is high. A comparison that cannot be made would be better left out than fatal.
- **verification:** index.ts:196 has no catch; `hasSeveral` sits in `Promise.all` with `readStored` for the `status`.
- **suggested-fix:** catch around the comparison block only (`earlier = []`, `several` unknown = leave out, log `facts.compare = "failed"`), keep the 500 for the real reads.
- **status:** fixed for the button (`hasSeveral` answers false and the log says so; tests with an error and with a throw); kept for the read before a write, with the reason in the code: nothing is spent, and what is stored without its comparison stays so for good

## Finding 3 — P3 — documents (a false title in the closure list)
- **file:line:** docs/audit/as6e2a-review-comparison.closure.yaml:26
- **claim:** `title: "OI-300: a 503 the function wrote is sent again"`. The plan (F8), docs/audit/open_issues.md (OI-300 "Blocked on") and `SupabaseService.isHandlerAnswered` (lib/core/services/supabase_service.dart:844) all say it is NOT sent again. The `evidence:` line is right, the title says the opposite.
- **verification:** `grep -n isHandlerAnswered lib/core/services/supabase_service.dart`: returns true for an answer of the function itself, and line 766 then rethrows.
- **suggested-fix:** "a 503 the function wrote is not sent again".
- **status:** fixed

## Finding 4 — P3 — documents (what the switch takes out, and "out of 28")
- **file:line:** supabase/functions/CLAUDE.md (row `server_progress_reviews`), docs/plans/athlete-state-as6e2a-review-comparison.md S5, docs/architecture/athlete-state.md (the changed row)
- **claim:** (a) The switch is said to turn off "the other words" and every other answer to be "as today's". `asSent` (index.ts:177-183) strips `since` only; `wording: "other"` of a review stored while the switch was on is still sent, so the answer is not byte-equal to today's (the text is in the other words and cannot be taken back, but the field is there). (b) athlete-state.md says "fewer than four days of food logged out of 28 is not one": the code (since.ts) asks for the SAME `window_days` in both and a difference of four or more; the window is 28 only for a user with a full history (`loggingConsistency` gives a shorter window to a newer user), so "out of 28" is not what is tested. (c) PROF-28 says the card holds "only what the review does not say already"; that is the rule of the lift lines alone.
- **verification:** index.ts:177-183; since.ts `linesOf`; nutrition_history.dart:329-357.
- **suggested-fix:** one clause each; or strip `wording` in `asSent` with the switch off (then the first sentence of S5 is true).
- **status:** fixed: three sentences reworded; the words of a stored review stay, and S5 says so

## Finding 5 — P3 — tests (the coach sentence's truth is not tested)
- **file:line:** supabase/functions/_shared/captains_log_prompt_test.ts:60-62
- **claim:** the new test compares the TITLES the text explains with the fixture's keys (`- USUAL FOODS is ...`). It does not compare "what they often eat at each meal, over the days it names" with the entry, so the words can go wrong while it stays green. I read the entry (`CaptainsLogCopy.foodsTells`, `foodsDetail`: "Each logged on three or more of the N days before today", one line a meal) and the sentence is true today; nothing keeps it so. No contradiction found in captain_manual.ts or ai_proxy_prompt_parts.ts (no other word on usual or favourite foods; `meals_today` exists in the snapshot).
- **suggested-fix:** pin the three words that matter (`each meal`, `days it names`, `meals_today`) against the fixture's lines, or say in the plan that titles are what is pinned.
- **status:** fixed: the sentence names snapshot.meals_today, which server_text_snapshot_paths_test.dart checks against what the app sends

## Finding 6 — P3 — unawaited_no_error_sink / list reader (a row the app cannot date is dropped without a trace)
- **file:line:** lib/features/profile/services/progress_review_answer.dart (`case 'list'`)
- **claim:** `if (r case {'created_at': final String at}) if (DateTime.tryParse(at) ...)` leaves out a row without a readable `created_at`; with all rows left out the page says "No review of yours is stored yet." The server always sends it, so only a newer or broken server does this; the app says "none" where it should say "cannot be read". Not reported either.
- **suggested-fix:** keep the row with the day unknown, or answer `_unreachable` when `list.length` differs from what was read.
- **status:** fixed: a list of which no row can be read is "unreachable"; a case in progress_review_answer_test.dart

## Seat notes

C1 four mixes: old app + new server: ignores `since`, `wording`, `several` (ReviewDoc.of reads named fields, contract stays 1); words are text with the same places. New app + old server: the old `parseRequest` finds no `list` in ASKS and answers 400 `bad_request` (read at base: contract.ts ASKS, index.ts:119); the app turns it into `ReviewNone(refused, code: bad_request)`, the page says "Your reviews cannot be shown right now.", and one non-fatal report with the code only; the page cannot be reached from the button, because the old server never says `several`. New app + switch off: no `several`, no `since`, `list` = `disabled` = "Reviews are paused for now."; checked in index.ts:158-162 and by breaks 3, 4, 18. Clean, finding 4a only.
C2 safety: server: flags of the phone or `serverSafety` come before `list`, `status` and the stored review (index.ts:124-146); `list` and `status` answer `state, reduced` (break 5 red); a review just written carries no `since` when reduced (`unstored`). App: `reviewViewOf` and `reviewListViewOf` put waiting, failed and a flag before any answer; `progressReviewListProvider` is not asked with a flag and is asked anew when the flag goes; a flag that arrives with the request on its way hides the answer at the next frame (view reads the latest inputs). Clean.
C3 accounts: server 409 on `for_user`; list asked with the owner of the open boxes; a changed owner rebuilds the provider and `isLoading` hides the old answer; a typed address goes through `_authRedirect`; tests for each exist. Clean.
C4 `sinceOf`: days 55/56/370/371 and the IST midnight (breaks 1, 16, 19 all red); `addDaysToKey` is UTC date arithmetic, so 29 February is right (no test names it; no defect). Oldest that differs (break 9). Broken stored shapes give no line (test list, `CATALOGUE["constructor"]` too). Same lift twice and other case: `nameOf` lower-cases; the contract allows one a name. Set without repetitions: no line. Food log: same `window_days`, difference of four or more (breaks 10). Hand case: earlier review Bench to {70 kg x5}; now from {72.5 x5} to {80 x5}: before ≠ to, before ≠ from, so one line "Bench: 70 kg for 5 at that review, 80 kg for 5 now"; `lift_progress.dart:61-75` makes `to` the best set of days 0-27, so the two windows share no day when the reviews are 56 days apart. True.
C5 other words: compared every code in contract.ts, text, `text_without` and `next`, both wordings: the same facts, the same places, `next` and `text_without` in both or neither (contract_test asserts it). Differences of weight only: `weight_down` "You are losing about X a week" is the same fact as "going down by"; `goal_not_moving` moves from "has not moved yet" to "is not moving so far" (present for perfect, same claim); `goal_reached` next "Give your body time at this weight" says a little more than "Hold here for a while" (no medical claim). No sentence has a number word or, outside goal and weight, a sensitive word (contract_test regexes pass). Units: `liftSet` ignores the unit flag as before. No defect.
C6 write: order readStored, readNewest, upsert, readStored: four reads now (one more than before); status three plus the profile reads. Two phones: finding 1. Lost answer: the retry finds the row (`already_stored`). Failed earlier-read: finding 2.
C7: `several` true when the table has two rows: status via `hasSeveral` (limit 2, break 8 for `already_stored`, break 7 for stored), list up to 24; exceptions: finding 1. With the switch off nothing of `since`, `several`, `list` (finding 4a for `wording`). A review written while off is in the first words, so the next is in the other ones: right.
C8 page: loading (skeleton), waiting, failed, reduced, problem with TRY AGAIN only for `unreachable`, empty, one row, 24 rows (not lazy, fine), unreadable row says update; back is `go('/profile/progress-review')` as the review screen's own back does; the fonts and colours are `AppTypography` and `AppColors`, no raw GoogleFonts; the row is a `Row(Expanded(Text), Icon)`, allowed by the two-ends rule; row label "Review of 5 Jan 2027", `expanded` set; large text and 320 dp tested. Finding 6 only.
C9 privacy: server log holds counts (`reviews`, `since`), ask and outcome; the app reports `no words for <code>` and the refused code only; nothing new on the phone; the list is in memory of an autoDispose provider; the table cascades with `users` (migration 221:21) so deletion covers it. The data export (`user_data_export.dart`) walks Hive boxes and holds no server review: unchanged by this batch and not new (said so, not a finding of this diff).
C9b: the sentence is true (`kCoachLogKinds` has `favouriteFoods`, title `USUAL FOODS`, lines one a meal, detail "N days before today"); no contradiction found; the test pins titles only: finding 5.
C10 tests: 19 breaks of mine, NOT the 14 allowed (I miscounted while going; I stopped there and ran no break on the app side, which is why the app side has none): all applied (grep counted one occurrence before each edit), each put back from a copy, `git status` of the tree clean after. Result: 18 red, 1 green and it is equivalent (break 11). Numbers: 1 `SINCE_MIN_DAYS` 56 to 55: 3 red. 2 drop `|| same(before, setOf(from))`: 1 red. 3 `status` without the switch around `hasSeveral`: 1 red. 4 `asSent` always sends `since`: 1 red. 5 `list` flagged branch treated as a review: 2 red. 6 wording always `other`: 1 red. 7 `several = true`: 4 red. 8 `already_stored` without `several`: 1 red. 9 sort descending: 2 red. 10 logging `>=` to `>`: 1 red. 11 filter of `next` on the first words: 0 red (equivalent: `next` stands in both wordings or in none, which contract_test proves). 12 `next` text from the first words: 3 red. 13 `text_without` from the first words: 1 red. 14 `created_at` out of `asSent`: 2 red. 15 list order ascending: many red. 16 IST day replaced by UTC day: 1 red. 17 list limit 24 to 23: 1 red. 18 `list` answers without the switch check: 1 red. 19 upper bound of the age removed: 2 red. The server tests are strong. Untested by me: the Dart side by breaks; by reading, its screen tests name every state of C2 and C3.
C11 documents: registry ranges: `_authRedirect` 764-882, `postSessionRedirect` 916-927, `/confirm` 144-164 are the base ranges moved by the one import line and the nine-line route block (checked at HEAD, the signature line and closing brace match); no other registry entry cites the touched Dart or TS files by line. New registry reader row names `readNewest` and `hasSeveral` with all four fields; `hasSeveral` reads `id` only (its text says "ids alone"). False statements found: findings 3 and 4. Plan, record, closure ledger: `commit: ccc29ae41` exists (`git cat-file`), though later commits changed the switch (the ledger says so); `closed_count: 8` equals the entries. Record says "64 breaks, 62 caught" and "44 in the first round": not checkable by me.

## Not done
- No break on the Dart side (the cap went on the server side; see C10), so the claim that each screen assertion would go red is read, not proven.
- No run of the whole plan-generator sweeps, no `flutter analyze` of the whole project, no device or real HTTP check, no deploy check (not allowed).
- The record's own counts of breaks and the "two plan reviews" were not re-run.
- The text of the new sentences was read for sense, not for tone; the founder reads them before the deploy (closure FOUNDER-READS-THE-SENTENCES).

## Triage notes
All six are fixed, one of them in part with the reason beside the code. No P0, P1 or P2.

## Tuning entry
- **2026-12-25** - blast-radius platform - 6 findings; 0 false_alarm; tuning: none; one note for the skill: count breaks as you go, a cap of 14 is easy to pass when the first set is quick.
