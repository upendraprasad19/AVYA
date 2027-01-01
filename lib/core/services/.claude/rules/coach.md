---
paths:
  - "coach_card_outcome_outbox.dart"
  - "coach_call_budget.dart"
  - "coach_chat_clear.dart"
  - "completion_prompt_store.dart"
  - "ai_service.dart"
  - "sync/sync_coach.dart"
  - "sync_domains/coach_sync_domain.dart"
  - "sync_service.dart"
  - "supabase_service.dart"
  - "function_call_timeout.dart"
  - "gateway_retry_plan.dart"
---

# Coach cards and coach calls

## Single-source-of-truth contracts

| Concept | Writer (this dir) | Reader entry point |
|---|---|---|
| `coach_card_outcome` (OI-663, `6c3d9e`) | `coach_card_outcome_outbox.dart` `CoachCardOutcomeOutbox.record` (the ONE writer of `coachBox['card_outcome_outbox']`, a JSON String; refuses a non-UUID id, an outcome outside `CoachCardOutcome.recorded`, another owner; every mutation, the push's removals included, is one step of ONE queue that re-reads the box inside the step) -> `sync/sync_coach.dart` `pushCoachCardOutcomes` (one pass at a time through `singleFlight`; rpc `set_coach_card_outcome`; an answer removes the entry, a REFUSAL by the server (`isCardOutcomeRefusal`; never an outage-shaped answer such as a 503) counts a try and drops at 5, anything else keeps it; never `_reportSyncFailure`; `fromSignOut` only READS the box, because a timed-out sign-out push keeps running after the wipe and the next sign-in). A NEW caller that ends a card records through `record`, never a direct rpc. No switch since OI-665 (it was `disable_card_outcome_sync`). | `coachRestoredCardLink` (same file), spread by `coachRowFromCloud`: the restored row's `tool_intents` with each card's recorded outcome or `unrecorded`. The literal `tool_intents` stays out of `sync_coach.dart` (the push never names it, pinned). Tests `test/sync/coach_card_outcome_push_test.dart`, `test/contracts/coach_card_outcome_writer_to_reader_test.dart` |
| `coach_answer_helpful` (`docs/plans/coach-helpful.md`) | `markHelpful` leaves `helpful_owed` in the chat row -> `sync/sync_coach.dart` `pushCoachHelpful` (from the tap, the end of the coach sync, the sign-out: there it only READS the box; passes run one after the other; an empty answer keeps the mark waiting, 7 days at most; never `_reportSyncFailure`) | `coachRowFromCloud` and the keyed restore give the cloud's `was_helpful` only to a row without the key `helpful` (`coachOwnMark` keeps the phone's in the unkeyed path). Test `test/sync/coach_helpful_test.dart` |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A text lookup anchored to `now` links an OLD row to a NEW one (OI-505, `b7e1f3`) | The coach push's lookup of a row with no cloud id is anchored to the instant its KEY encodes (`coachTurnInstantFromKey`, `kCoachTurnWindowBefore/After`), rows with no `client_key` only, nearest wins; a `now - 5 min` window finds nothing for a turn linked hours later and uploads a second keyed row. The old query stays as step 2. A text goes into the address of a request, so of one over 500 characters only the beginning is asked for (`coachLikePrefix`) and the phone keeps the row that holds the whole, or exactly that beginning: a food entry's text is stored cut at 500 (`_coachRowsByText`, OI-755, `8d40ea`): never a cut text with `eq`. A retry loop under a caller's `Future.timeout` keeps sending after the caller gave up: it checks `CoachCallBudget.expired` before every send (`callFunction`, `retryColdStart`, `retryHttpColdStart`, the direct-HTTP fallbacks). | `test/sync/coach_late_link_test.dart`, `test/core/coach_call_budget_test.dart` |
