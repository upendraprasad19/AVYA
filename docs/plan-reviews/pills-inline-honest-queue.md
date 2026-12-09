---
branch: pills-inline-honest-queue
plan: docs/plan-reviews/pills-inline-honest-queue.md
blast_radius: account
review_rounds: 0
ground_truth_verified: false
verdict: pending
---

# Plan v1: card pills under their own reply, and an honest line for a "Queued" reply that made no card (diagnose a4d6f1)

- **Execution mode (§4.12.7):** INLINE in this worktree; reviews and the B-pass are context-blind subagents.
- **Tier:** M (`lib/features/ai_coach` is not an S path; `docs/blast_radius.yaml` grades it `account`). Plan review x2, B-pass, record.
- **Founder go:** 2026-12-09 ("ok" to: pills inline + honest message as one app change; the server retry is held until the failure is seen again).
- **Lessons applied from diagnose 9d2c7f (six review rounds on a text matcher):** keep every rule the simplest one; a pure function with a fuzz-free but exhaustive-order test; mutate before dispatching.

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

- An unbacked reply older than an hour reads "That card is no longer open." (a stale row), not the honest line.
- A restored (signed-out) reply made within the last hour with a card whose `tool_calls` lack an `intent_id` (a row from before ai-proxy v138, 2026-12-08 12:33 IST) would read the honest line wrongly; no such row can be under an hour old by the time this ships.
- The server still lets the model say "Queued" without a card; the retry is owed (a separate, deploy-gated unit) if it recurs.
- The pill of a settled card is still visible for its existing window; only its place changes.

## 4. Tests

- `test/contracts/chat_row_layout_test.dart`: the founder's order, a live card under its reply, two cards, the tail order (legacy, draft, orphan), an id linked twice, a link to an invisible intent, empty; source pins that `chat_area.dart` builds from `layoutChatRows` and passes `repliedAt`.
- `test/ai_coach/queued_line_text_test.dart` (group "a Queued reply that made no card"): fresh, 59 minutes, exactly an hour, five hours, future, no stamp, a linked reply, a self-worded sentence, no queued sentence, the literal copy, the kill switch.
- Mutation proof: 12 mutants, each red (listed in the diagnose doc).

## 5. Files

`lib/features/ai_coach/services/chat_row_layout.dart` (new), `.../queued_line_settlement.dart`, `.../screens/ai_coach/chat_area.dart`, `.../screen.dart` (import), the two test files, the diagnose doc, `lib/features/ai_coach/CLAUDE.md`, `docs/sot_registry.yaml`, `docs/naming_conventions.md`, bug class 2.202.
