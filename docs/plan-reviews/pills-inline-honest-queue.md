---
branch: pills-inline-honest-queue
plan: docs/plan-reviews/pills-inline-honest-queue.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/pills-inline-honest-queue-bpass.md
---

# Plan v3: card pills under their own reply, and an honest line for a "Queued" reply that made no card (diagnose a4d6f1)

- **Execution mode (§4.12.7):** INLINE in this worktree; reviews and the B-pass are context-blind subagents.
- **Tier:** M (`lib/features/ai_coach` is not an S path; `docs/blast_radius.yaml` grades it `account`). Plan review x2, B-pass, record.
- **Founder go:** 2026-12-09 ("ok" to: pills inline + honest message as one app change; the server retry is held until the failure is seen again).
- **Lessons applied from diagnose 9d2c7f (six review rounds on a text matcher):** keep every rule the simplest one; a pure function with a fuzz-free but exhaustive-order test; mutate before dispatching.
- **Round 1 (one reviewer, on v1 at `731ac0203`, CI green) said NOT CONVERGED: one MATERIAL, four MINOR. The B-pass (a second reviewer, same head) found 6, no P0/P1, "accept the layout change".** Folded in v2:
  1. (MATERIAL) a card is now mid-list, so `ref.listen(pendingToolIntentsProvider, ... _scrollToBottom())` would scroll to the bottom when the user taps APPLY or Skip on an older card, taking the user's own result pill off the screen. Now only a NEW card scrolls: `toolIntentChangeScrolls(prev, next)` (pure, in `chat_row_layout.dart`); a new reply's card arrives with its chat message, which scrolls anyway. Tests: new card, a status change, a removal, no change; a source pin that the screen uses it.
  2. (B-pass P2, claimed) "a restored reply loses its link, so it would read the honest line": checked and FALSE for the current code: `coachRowFromCloud` spreads `coachRestoredCardLink` (OI-663), so a restored reply with a card gets its link (outcome `unrecorded` when none is recorded) and keeps the card words; a test pins it. The nested `CLAUDE.md` sentence "Never pushed, never restored" that misled the reviewer was stale (it predates OI-663) and is corrected. Two real residues, added to the stated limits: the kill switch `disable_card_outcome_sync` on returns no link on restore; a row from before ai-proxy v138 has no `intent_id`.
  3. (MINOR) all six prescribed sentences take the honest line when a fresh reply links no card (including "Tap APPLY below to swap them." when the swap tool built no card): stated.
  4. (MINOR) the draw code in `chat_area.dart` is not rendered by a test: the wiring pins now also fix `messages[row.index]`, `pendingActions[row.index]`, no offset, and the destructive branch; the real render is the founder's web check. A pure test of duplicate ids and of a legacy card beside a linked one was added.
  5. (MINOR/P3) one clock read in `settledReplyText`; `layoutChatRows` is O(messages + intents) (one pass, grouped by owner); a UTC `Z` stamp against a local clock is pinned.
  Mutants: 10 more, all red except one EQUIVALENT (an empty intent id).

- **Round 2 (one reviewer, on v2 at `59a45006e`, the round-1 fold) said CONVERGED: no BLOCKER, MATERIAL, P1 or P2.** Round 1's scroll finding verified fixed (a new reply's card and chat message arrive in one synchronous run, one post-frame scroll; a copyWith with the same ids, a reorder, a prune, `retractPending` do not scroll; 200,000 fuzz cases: the one-pass `layoutChatRows` equals the two-loop version on every input with unique ids). Folded: the scroll wiring pin now matches the whole statement (a negated condition or an empty body is red). Stated, not fixed: a local row left `pending` (app closed mid-turn) is completed from the cloud by `sync_coach.dart` copying only `ai_response` and the model fields, without `coachRestoredCardLink`, so a reply under an hour old reads "I couldn't queue that" although the server made a card; the card is not in provider state after a restart and cannot be applied, so the line is harmless, and the fix is in the sync engine (a platform-tier file, its own gates and registry ranges) for a case that gives the user nothing to act on. The plan's "identical to the two-loop version" holds for unique visible ids (the app dedups by id in `addIntents`).


## 1. Ground truth

- Founder web check 2026-12-09: "log 1 egg" (10:27, 10:31 IST) answered "Queued. Tap APPLY to log it." with no card; after "Clear conversation" it worked; then "log 1 marigold biscuit" -> "Dismissed." and the egg's green "Logged" pill was drawn below it.
- Live DB (read-only, `dedsavbjuwgarrhphgnl`): the two rows hold `ai_response` "Queued. Tap APPLY to log it." and `tool_calls` NULL; edge logs show one Gemini call each (out=9 tokens) and `[write-claim-detect] queued_lines [apply_log] typed_log 0`. Of 10 rows with a queued sentence, 3 have no tool call (these two and 2026-11-20).
- READER of the order: `lib/features/ai_coach/screens/ai_coach/chat_area.dart` `_buildChatArea`: `totalItems = messages.length + pendingActions.length + draft + visibleIntents.length`; messages first, then `LogConfirmCard`s, the draft slot, then every visible intent as `ToolConfirmCard` / destructive tile. WRITER of the link: the three reply sites in `ai_coach_provider.dart` build `ChatMessage(toolIntents: ToolIntentRef.queuedOf(...))` after `_registerQueuedIntents` (OI-654); `ChatHistoryNotifier.build` carries `tool_intents` from the row; a cloud restore builds it from `tool_calls` (`coachRestoredCardLink`, OI-663).
- READER of the wording: `settledReplyText` (`queued_line_settlement.dart`): `refs.isEmpty` -> `QueuedLineState.unlinked` -> "That card is no longer open." for every reply without a link.
- Bug history: `5e8b3a` (OI-654), `9d2c7f`, `6c3d9e`, `90a784` (the Coach saying queued/logged with nothing behind it; the founder then rejected a server-side rewrite because the server could not know which cards were on screen).

## 2. The fix (client only; nothing stored changes)

1. `lib/features/ai_coach/services/chat_row_layout.dart` (new, pure): `layoutChatRows(messages, visibleIntents, legacyActionCount, hasWorkoutDraft)` returns `ChatRow`s (`ChatMessageRow`, `ChatIntentRow`, `ChatLegacyActionRow`, `ChatWorkoutDraftRow`). Each visible intent is placed directly after the LAST message whose `toolIntents` link its id (an id once); legacy log cards, the draft, then intents no message links follow the messages (the old tail order). `visibleIntents` keeps its order in each group. `filterVisibleIntents` and the pill window are untouched.
2. `chat_area.dart` builds `rows = layoutChatRows(...)` and draws by row kind (the same widgets as before).
3. `queued_line_settlement.dart`: `settledReplyText` takes `repliedAt` (the message timestamp) and an injectable `clock`. A reply that holds a queued sentence, links no card and is younger than `kToolIntentTtl` (1 h; never in the future; no stamp = not fresh) is settled with `QueuedLineState.unbackedFresh` -> "I couldn't queue that. Please say it again." (`kQueuedSettledUnbacked`). Anything else is as before. A linked reply never reads it. The kill switch `disable_queued_line_settle` covers it (the existing early return).
4. Why time and not a stored flag: a flag needs a Hive field written at three reply sites, a `ChatMessage` field and a restore derivation; a card of the reply is linked in the same put and registered before the bubble is built (OI-654), so "fresh and unlinked" is exact for a reply made in the last hour. After an hour it reads the neutral line (stated).

## 3. Stated limits

- An unbacked reply older than an hour reads "That card is no longer open." (a stale row), not the honest line; the verdict flips with the next rebuild after the hour, not at the instant.
- A restored (signed-out) reply made within the last hour whose card has no link reads the honest line wrongly: with the kill switch `disable_card_outcome_sync` ON, or a row from before ai-proxy v138 (2026-12-08 12:33 IST; none can be under an hour old by the time this ships).
- All six prescribed queued sentences take the honest line when a fresh reply links no card.
- The server still lets the model say "Queued" without a card; the retry is owed (a separate, deploy-gated unit) if it recurs.
- The pill of a settled card keeps its existing window; only its place changes (and a status change no longer scrolls).
- A local reply row left `pending` and completed from the cloud has no card link (the sync completion copies the reply text only): under an hour old it reads the honest line although the server made a card that can no longer be applied after the restart. Harmless; the fix is in `sync_coach.dart` (platform tier).
- The draw code is not rendered by a test (the screen extension needs the whole screen); the layout is a pure tested function plus source pins, and the real render is the founder's web check.

## 4. Tests

- `test/contracts/chat_row_layout_test.dart`: the founder's order, a live card under its reply, two cards, the tail order (legacy, draft, orphan), an id linked twice, a link to an invisible intent, empty; source pins that `chat_area.dart` builds from `layoutChatRows` and passes `repliedAt`.
- `test/ai_coach/queued_line_text_test.dart` (group "a Queued reply that made no card"): fresh, 59 minutes, exactly an hour, five hours, future, no stamp, a linked reply, a self-worded sentence, no queued sentence, the literal copy, the kill switch.
- Mutation proof: 22 mutants, each red except one equivalent (listed in the diagnose doc).

## 5. Files

`lib/features/ai_coach/services/chat_row_layout.dart` (new), `.../queued_line_settlement.dart`, `.../screens/ai_coach/chat_area.dart`, `.../screen.dart` (import), the two test files, the diagnose doc, `lib/features/ai_coach/CLAUDE.md`, `docs/sot_registry.yaml`, `docs/naming_conventions.md`, bug class 2.202.
