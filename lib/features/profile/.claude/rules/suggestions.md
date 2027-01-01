---
paths:
  - "providers/card_rights_provider.dart"
  - "providers/own_logs_back.dart"
  - "providers/proposal_decisions_provider.dart"
  - "providers/proposals_provider.dart"
  - "screens/captains_log_screen.dart"
  - "services/burn_correction_accepts.dart"
  - "services/burn_proposal.dart"
  - "services/pace_proposal.dart"
  - "services/proposal_catalogue.dart"
  - "services/proposal_decision_store.dart"
  - "services/proposal_engine.dart"
  - "services/proposal_name.dart"
  - "services/reminder_time_flag.dart"
  - "widgets/burn_correction_line.dart"
  - "widgets/progress_review/review_cards.dart"
  - "widgets/proposal_card.dart"
  - "widgets/proposal_cards.dart"
  - "widgets/stopped_proposals.dart"
---

# The suggestion cards and the log of decisions

## What lives here

- `services/proposal_catalogue.dart` + `services/proposal_engine.dart` + `providers/proposal_decisions_provider.dart` + `providers/proposals_provider.dart` + `widgets/proposal_card.dart` / `proposal_cards.dart` (AS3a, plan `docs/plans/athlete-state-as3a-proposals.md`): the suggestion card. The engine file is pure and the ONE place that judges decisions (`openProposals`, `stoppedProposals`; last decision per code by `seq`; return days 28 / 14; `stop` until `resume`); the decisions notifier watches ONLY the auth token and the log's own box key and refuses on `'<anon>'` or a changed owner; the proposals provider follows `calendarWeekProvider` for the day and does NOT watch the Captain's Log. One `ProposalCards(limit:)` serves Home (1), the log (3) and, with `only:`, the coach reply that pointed to the first one (AS6b-1b). Full and Gentle are both outline (decision 20). On for everyone since `docs/plans/flip-suggestions.md` (N2, N5, N6 since `docs/plans/flip-calorie-cards.md`; R1 behind `enable_reminder_time`). AS3b-2 (plan `docs/plans/athlete-state-as3b2-pro-key.md`): a new rule raises its card in `proposalCandidatesProvider` (T1, AS5b-2, T2, AS5b-3, T3, AS5c-2, T4, AS5c-1, N4, AS4b-2, N3, AS4b-3, N2 with N5, AS4a-4, N6, AS4a-5 (`burnCandidateProvider` reads no log for somebody who can get none of the three: free change used, no correction stored), N7, AS8b (`paceCandidateProvider`; `fallenLiftsProvider` holds back a calorie card that lowers the target, also when it could not read), and R1 so far; an accept that changes something first returns a Future to the card, `_moveDays`, `_setCalories` and `_changeProfile` (T2, R1, N7) in `proposal_cards.dart`, and records after it through `_recordAfter`; a card without a Gentle sets `askLabel`; a rule that counts the user's logs asks `_mayAsk` before it reads them (PRO for that code, then `ownLogsAreBack`)); `needsWeeklyCheck` says which codes are PRO (all but n5, n7 and r1; `availableTo(code, rights)` adds a free user's first n1 or n2, once, AS4a-4, and until then n6, and n3 and n4 for 14 days after their free Progress Review, AS6e-3a; `rights` is `cardRightsProvider`, never put together anywhere else but at the tap, where the first correction is read again), `raisable` drops them for a free user, the accept in `proposal_cards.dart` asks `gateAndVerify(featureWeeklyCheck)` (that key must stay out of `_highValueFeatures`: the card needs the answer at once), a no is never gated; `widgets/stopped_proposals.dart` lists what the user stopped, with the way back (`resume`).
- `services/proposal_decision_store.dart` (AS3b-1, plan `docs/plans/athlete-state-as3b1-decision-log.md`): the decision log, the ONE reader and writer of `userBox['proposal_decisions']`. Every write is one read-change-put with no await before the put, the owner checked in it; `add` counts a tap at once (`_pending`), `append` stores it; `server_at` absent = still owed to the cloud; order = `compareProposalEvents`; the fifth refusal by the server drops an event. `proposalEventRefusal` mirrors the checks of migration 218: change both or neither. Sync: `sync/sync_proposals.dart`.
- `providers/own_logs_back.dart` — `ownLogsAreBack(ref)`: the user's own history is on this phone (`SyncService.ownLogsBackForCurrentUser`: this start's restore is over and every part of it came back within 7 days, in this run or an earlier one, OI-744), token and open boxes of one user. Everything that judges the user's own logs asks it first (the suggestion cards, the Progress Review). `ownSessionsAreBack(ref)`: the same, and the stored sessions (`session_changes_*`), which come back by a read of their own, are here too; a rule that counts from them alone goes into `_fromSessions` (`proposals_provider.dart`).
