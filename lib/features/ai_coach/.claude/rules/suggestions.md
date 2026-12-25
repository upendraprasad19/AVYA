---
paths:
  - "providers/ai_coach_provider.dart"
  - "providers/coach_shown_suggestion_provider.dart"
  - "screens/ai_coach/chat_area.dart"
  - "services/ai_snapshot_builder.dart"
  - "services/coach_log_for_turn.dart"
  - "widgets/coach_reply_suggestion.dart"
---

# Captain's Log and suggestions in the chat

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `coach_captains_log` (AS6a, plan `docs/plans/athlete-state-as6a-coach-reads-log.md`; dark, `enable_coach_athlete_state`, needs `enable_captains_log`) | `coachLogForTurn(ref)` (`services/coach_log_for_turn.dart`): null unless both flags are on, the token is the Hive owner's and the user's own logs are on this phone (`ownLogsBackForCurrentUser`, OI-744); a throw costs the block, never the message, and is reported once a run. `coachBlockOf` (`features/profile/services/coach_block.dart`) keeps four kinds, known only, title to sentences from `captainsLogTextOf`. `AiSnapshotBuilder.withCaptainsLog` adds it as `captains_log` AFTER every trim, entry by entry, only while `AiService.snapshotFits`: no other key loses anything and `trimKeepKeys` does not change | the chat send and its re-send in `ai_coach_provider.dart` (each reads the block beside its own `buildAiContext`); `ai-proxy`'s `captainsLogAddendumFor` | never in `buildAiContext`, so never in the daily push; not in a photo turn. The weight direction is NOT sent (the coach quotes `weight_trend.change`). Tests `test/contracts/coach_captains_log_behavioral_test.dart`, `_shared/captains_log_prompt_test.ts` |
| `coach_open_suggestion` (AS6b-1, plan `docs/plans/athlete-state-as6b1-open-suggestion.md`; dark, `enable_proposals` with `enable_coach_athlete_state`) | `coachSuggestionForTurn(ref)` (`services/coach_log_for_turn.dart`): the first of `proposalsProvider`, Home's, under the same conditions as the log; `openSuggestionOf` (`coach_block.dart`) gives the card's own lines, null for the way back that speaks of a low weight. `AiSnapshotBuilder.withOpenSuggestion` adds it whole or not at all, BEFORE the log | `_withCoachReads` in `ai_coach_provider.dart` (the send and its re-send); `ai-proxy`'s `openSuggestionAddendumFor` | the coach says "The card is on your Home screen. Your call.", which is true by construction: Home draws the same first suggestion. It applies nothing itself: no tool, no tag. AS6b-1b (plan `docs/plans/athlete-state-as6b1b-card-under-reply.md`): when the reply holds that sentence (`pointsToCard`) and ITS request carried the suggestion, `coachShownSuggestionProvider` remembers the reply's key, and `CoachReplySuggestion` (wraps every bubble in `chat_area.dart`) draws `ProposalCards(only:)` under it, for the newest reply only (`suggestionKeyAt`); any message that is sent clears it, and a Retry sets none. Tests `test/ai_coach/coach_reply_suggestion_test.dart`, `test/contracts/coach_captains_log_behavioral_test.dart`, `test/profile/proposal_cards_test.dart` (each line sent is a line the card draws) |
