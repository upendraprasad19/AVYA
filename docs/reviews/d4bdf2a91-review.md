---
reviewed_at: 2026-12-17T16:57:02+05:30
staged_against: d4bdf2a91
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
verdict_note: accepted by the coordinator 2026-12-17 (founder standing rule 2026-12-16): no P0/P1; findings 1, 2, 4, 5 fixed and mutation-proven in the fold commit, finding 3 closed as stated behaviour; CI green on the fold commit before the merge.
---

# Code Review - d4bdf2a91 (PR 550, commit 139bd515d, OI-664)

No P0 or P1 found. The two questions that mattered most (a: a sentence wrongly closed while its card is open; b: a key stuck in the expected set) came back clean after reading every send path. The findings are test gaps found by mutation (two mutants survived, one guard is source-pin only) and two small mirror cases.

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** lib/features/ai_coach/services/queued_line_settlement.dart:668-672 (`for (final day in [istDateStr(replyAt), istDateStr(replyAt.add(const Duration(days: 1)))])`)
- **claim:** The next-day candidate row (a reply at 23:59 IST whose tile is written after midnight, dated the next IST day) has no test that reads it through `settledReplyText` and real Hive. The pure `tileLiveOf` test passes rows in directly, so it never exercises the day-key list. Without the next-day lookup the reply's tile sentence is worded "That tile is no longer open." from midnight on while the tile is open (the old code would have kept it): a wrongly-closed sentence, the worse direction for this lens. The code is right today; the guard is unprotected.
- **verification:** In a clone at d4bdf2a91, mutant `istDateStr(replyAt.add(const Duration(days: 1))),` -> `istDateStr(replyAt),` (grep confirmed 1 match). Ran `coach_tag_tile_lines_behavioral_test.dart`, `queued_line_families_rules_test.dart`, `queued_line_sentences_parity_test.dart`, `queued_line_settlement_rules_test.dart` (112 tests): `All tests passed`, ZERO reddened.
- **suggested-fix:** Add a behavioral case in the real-Hive tile group: a reply stamped 23:59 IST, a `completion_prompt_<next day>` row stamped 00:00:30 IST, clock at 00:01 IST next day; assert the sentence is kept. Re-run the mutant, expect red.
- **status:** fixed in the fold commit: test 'a reply just before IST midnight finds its tile on the NEXT day's row' (coach_tag_tile_lines_behavioral_test.dart); the mutant that removes the next-day candidate now reddens 1 test.

## Finding 2 - P3 - guard_without_its_mirror
- **file:line:** lib/features/ai_coach/providers/ai_coach_provider.dart:2459-2467 (`_applyHeldOrClear`: `_parseDraft(held, replyKey: heldKey)`)
- **claim:** When a held coach card is promoted to the current draft (the first card resolved), its `replyKey` comes from `heldKey`. Nothing pins it: dropping the key leaves the promoted card live and its reply's CONFIRM sentence reading "That card is no longer open." (a wrongly closed sentence). The diagnose doc lists "the held key not emitted" as a mutant but not this one.
- **verification:** Mutant `replyKey: heldKey);` -> `replyKey: null);` in `_applyHeldOrClear` (1 match). Same four files: 112 passed, 0 reddened.
- **suggested-fix:** In the draft tests, after the first card is saved and `_applyHeldOrClear` promotes the held one, assert `state.replyKey == heldReply` and `coachTagLiveFor(replyKey: heldReply, ...)` is true.
- **status:** fixed in the fold commit: test 'a held card PROMOTED after a discard keeps its own reply key'; the mutant (held key null) now reddens 1 test.

## Finding 3 - P3 - writer_reader_drift
- **file:line:** lib/features/ai_coach/services/queued_line_settlement.dart:556-559 (`tileLiveOf`, "own" = any candidate row with `created_at >= replyAt`) with lib/core/services/completion_prompt_store.dart:45-60 (`reshow` restamps `created_at` and clears `resolved_at`)
- **claim:** "The reply's own tile" is any row stamped at or after the reply, so a LATER reply's reshow makes an EARLIER reply's tile sentence live again (or keeps it live) while the tile now sits under the later reply. Sequence: reply 1 at 09:00 asks for the tile, user completes it at 09:30 (reply 1 reads the tile word), reply 2 at 10:00 reshows (row restamped 10:00, unresolved): reply 1 reads "Tap Complete workout on the tile below to finish today." again. Same class as the original bug (a stale prescribed sentence), but not worse than the old code (which never settled). Not in the plan's stated residue (it lists only the older-tile case).
- **verification:** Read `tileLiveOf` and `CompletionPromptStore.write`; by the code, rows `{created_at: 10:00Z, resolved_at: null, date: today}` with `replyAt` 09:00 give `own = true` and the loop returns true. Not run as a test.
- **suggested-fix:** Either state it as residue in the diagnose doc and `lib/features/ai_coach/CLAUDE.md`, or bound "own" above too (a row stamped before the next reply's turn time; the chat already knows the next AI bubble's `turnAt`).
- **status:** no_change_needed, stated behaviour: after a later reply re-shows the tile, an open tile IS below the earlier sentence too, so the sentence it keeps is true; the sentence closes with the tile. No worse than before the change (the reviewer's own reading). Written into the diagnose doc c3e664 and lib/features/ai_coach/CLAUDE.md.

## Finding 4 - P3 - guard_without_its_mirror
- **file:line:** lib/features/ai_coach/screens/ai_coach/chat_area.dart:118 (`turnAt: message.turnAt`)
- **claim:** The wiring of the rebuilt bubble's turn time into `settledReplyText` is protected only by a source-grep pin, which is the test that reddens. The behavioral rebuilt-bubble test calls `settledReplyText(turnAt:)` directly, so a chat area that drops the argument (falls back to `repliedAt`, the +1 s sort time) is not caught by any behavior test; the failure mode is a tile row stamped inside that 1 s margin reading as not-own.
- **verification:** Mutant removing `turnAt: message.turnAt,` (1 match): 1 test reddened, `chat_area.dart passes the tag fact, the turn time and the UNFILTERED cards (source, presence only)`. Presence-only, as its own title says (CLAUDE.md rule 21).
- **suggested-fix:** Add a widget-level test that builds the chat with a rebuilt reply and a tile row inside the 1 s margin and asserts the rendered text, or accept it as presence-only with the registry reason.
- **status:** fixed in the fold commit: the wiring moved into the pure coachBubbleText (services/coach_tag_live.dart), which chat_area.dart calls in one line and the behavioural tests run directly; mutants (turn time dropped: 1 red, tag fact dropped: 6 red, a user message settled: 1 red).

## Finding 5 - P3 - writer_reader_drift
- **file:line:** lib/features/ai_coach/services/queued_line_settlement.dart:~655-690 (`settledReplyText` default `clock ?? DateTime.now`) versus lib/features/ai_coach/screens/ai_coach/chat_area.dart:121-127 (`now: nowWall()`) and lib/core/utils/ist_date.dart:65,82 (`nowWall` / `istTodayStr`)
- **claim:** The tile row's `date` is written with `istTodayStr()` (the `nowWall()` seam), and `coachTagLiveFor` is given `nowWall()`, but `settledReplyText` takes its `now` and `todayIst` from `DateTime.now()` because `chat_area.dart` passes no `clock`. In production the two are equal. Under the seam (a moved test or debug clock) the tile rule compares a `nowWall` row date with a `DateTime.now` day, so the family disagrees with the tag family in the same build call.
- **verification:** `grep -n "clock" lib/features/ai_coach/screens/ai_coach/chat_area.dart` printed no `clock:` argument (only an unrelated line 93 comment); `istTodayStr` is `istDateStr(_wallNow())`.
- **suggested-fix:** Pass `clock: nowWall` from `chat_area.dart`.
- **status:** fixed in the fold commit: coachBubbleText gives both families one clock, the nowWall seam (or its clock argument); test 'one clock for both families'; mutant (clock dropped) 5 red.

## Checked clean
- (a) First-frame flip: `_expectTagCards` (ai_coach_provider.dart:866-880, 1223-1236, 1332-1344) runs after `_registerQueuedIntents` and before `replaceLastMessage` at all three reply sites; the awaits between bubble and `addActions` (`updateInteractionWithResponse`, `extractCoachingNotes`) happen with the key expected; `addActions` and the `finally` removal run in one synchronous stretch (`addIntents` is sync), and the chat reads both providers in one build, so no frame shows the card absent and the key gone. A reply whose `actions` is empty is never expected and reads the neutral word at once, which is correct (no card will exist).
- (b) Stuck key: `_tagCardsSettled` is only in the `finally` of both send methods; `grep -n "ChatMessage(" / "addActions("` shows no other reply or card site. A throw anywhere after the add (incl. `updateInteractionWithResponse`) reaches the `catch` then the `finally`. Every await in those bodies is bounded (`CoachCallBudget`). The disposed-container case is caught by the try in `_tagCardsSettled`.
- (c) Sign-out/account switch: both key sets watch `authUserIdTokenProvider` in `build()` (cleared); `_heldReplyKey` is reset in `WorkoutDraftNotifier.build`; `PendingLogActionsNotifier.build` returns `[]`; the tile row lives in the per-user `coachBox`. A late `_expectTagCards` from a turn of the previous user lands in the new set as an inert unique key.
- (d) Timestamps: `created_at` is written UTC with `Z` and compared by instant with `DateTime.tryParse` against a local `replyAt`, zone-safe; `istDateStr` converts to IST; `>=` at the turn time is the intended rule (test for equality exists and a mutant on it reddened); a live reply's `timestamp` is taken before the dispatcher writes the tile (`addIntents` follows the bubble), so the reshow row is `>=` it; a reply older than today has a row dated not-today or none and falls to the neutral word once the 2 minute grace is past; a future-stamped reply is not live (mutant removing `!age.isNegative` reddened the rules test); no row plus no reply time keeps the neutral word.
- (e) Pre-filter: every listed sentence contains one of `apply`, `confirm`, `skip`, `tile` (checked each of the 6 + 1 + 2 + 2 strings); the `*`, `_` and backtick bypass is kept; mutant removing `tile` from `_prefilterWords` reddened 3 tests.
- Kill switch is read after the spans are found and returns the stored text for every family; the per-family merge only widens within one family.
- `ChatMessage.copyWithMediaState` dropping `replyKey` is an equivalent mutant (survived 112/112): it is only applied to user media bubbles (matched by `coachKey`, which a reply bubble never has), so no behavior depends on it.

## Mutants run (clone, never the worktree; 4 test files, 112 tests, `TZ=Asia/Kolkata`)
| mutant | result |
|---|---|
| tile grace age: drop `!age.isNegative` | red (rules test, 1) |
| `created.isBefore(replyAt)` -> `!created.isAfter(replyAt)` | red (1) |
| `row['date'] == todayIst` -> `true` | red (1) |
| next-day candidate removed | SURVIVED (Finding 1) |
| prefilter without `tile` | red (3) |
| `_applyHeldOrClear` key -> null | SURVIVED (Finding 2) |
| key-set cap removes newest | red (1) |
| `_expectTagCards` drops the empty-actions guard | red (1) |
| grace `<` -> `<=` | red (2) |
| `turnAt:` removed from chat_area | red (1, source pin only; Finding 4) |
| `copyWithMediaState` drops replyKey/turnAt | survived, equivalent (see Checked clean) |

## Founder triage notes

## Tuning entry
- **2026-12-17** - blast-radius account - 5 findings; 0 false_alarm; tuning: none; method note: for a family of per-case settle rules, mutate each lookup list (day keys, held-card promotion) as well as each guard, since two list-shaped inputs had no behavioral test.
