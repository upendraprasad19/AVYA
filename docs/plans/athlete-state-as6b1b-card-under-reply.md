# AS6b-1b: the suggestion's card under the coach's reply (dark)

Date: 2026-12-24 (v3: built and reviewed by one independent seat, its findings taken; ship-dark tier, CLAUDE.md §4.12.4). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS6b, decision 29 ("a coach that opens a device-computed card"). Built on AS6b-1. App only: no Edge Function, no migration, no new switch (`enable_proposals` with `enable_coach_athlete_state`, both off).

**One sentence.** When the coach has given the app's open suggestion and pointed to its card, the same card also stands under that reply, so that the user can answer it there.

## How the app knows
AS6b-1 has the coach end such an answer with one fixed sentence: "The card is on your Home screen. Your call." The app draws the card under a reply when BOTH hold:
1. the request of that turn carried `open_suggestion` (the app put it there; it knows which suggestion);
2. the reply holds that sentence (letter case and spacing aside).

Not a tag, as v1 of AS6b-1 had it. Both reviews of that found: the standing rules forbid a tag in an answer to a question and allow one a reply; a tag makes a Retry spend another of the day's messages; the 30-second replay of the same words drops it; a reply that is only a tag leaves an empty bubble. The sentence is plain text: a replay has it too, and nothing on the server changes.
**What a miss costs**: nothing. The model words it otherwise, or answers in Hindi: no card under the reply, and the sentence or its likeness still names Home, where the card is. The reader decides about a convenience, never about a change.
**What a wrong hit costs**: the user's own open suggestion stands under a reply. To make it rare the whole sentence is asked for, with "Your call.", which the coach is told NOT to say when a health reason was named. One way to it is known and accepted: the same words sent again within 30 seconds, after the card was answered on Home, bring the first answer back while the next suggestion is already open.

## D1. What is remembered
`coachShownSuggestionProvider`: `({String replyKey, ProposalCode code, String key})?`, in memory only.
- Set right before the reply's bubble is drawn, at the send and at its re-send, from the suggestion THAT request carried, when the bubble's own text holds the sentence (a reply shaped like JSON is cut before it is shown).
- Not on a Retry: the server may hand out the finished answer of the first request, which spoke of the suggestion of that time. Home has the card.
- One at a time, and cleared when any message is sent (a Retry included), so a card never stands under an older reply or under a second attempt that did not point to it.
- Gone with the account (it watches the token) and with a restart. Home and the Captain's Log still have the card.
- A photo turn never sets it: its request carries no suggestion.

## D2. What is drawn
In the bubble's own list item (`chat_area.dart`, the message branch), under the bubble whose `replyKey` it names, and only when that is the newest reply (`suggestionKeyAt`: the same words sent twice within a minute give two bubbles one key): `ProposalCards(limit: 1, only: (code, key))`. `only` is new: the first open suggestion, and nothing unless it is exactly that one. So the card disappears when it is answered here or on Home, when it no longer holds, when a stronger one took its place, and at the next draw once `enable_proposals` is off (`enable_coach_athlete_state` acts at the next message). Accept, not now, the reasons, the paywall and the line afterwards are `ProposalCards`' own: nothing is written a second time. `layoutChatRows` does not change.
The bubble keeps its text: the card is on Home as well.

## Rule 25
No number and no rule: the card is the app's.

## Files
`coach_block.dart` (the sentence, `pointsToCard`), `coach_log_for_turn.dart` (returns the suggestion itself; the caller asks for its words), a new `coach_shown_suggestion_provider.dart`, `ai_coach_provider.dart` (clear, set, twice), `chat_area.dart`, `proposal_cards.dart` (`only`).
Pins: `proposals_flag_off_identity_test.dart` (the places that name `ProposalCards(`), `signed_out_provider_rebuild_behavioral_test.dart` (a provider that watches the token), `coach_queued_reply_order_test.dart` and `coach_meal_items_card_behavioral_test.dart` (the order at the reply sites) stay green as they are.
Docs: the ai_coach and profile `CLAUDE.md`, sot_registry (`coach_open_suggestion` gains the reader), naming, functionality flow, the ship-dark row, the design's AS6b row and decision 13, OI.

## Tests (each mutated once)
- `pointsToCard`: the sentence, in capitals, over a line break, inside a longer reply; not without "Your call.", not the health answer, not blank. The prompt file holds the sentence word for word.
- Through the real send with a fake proxy: remembered with the reply's key and the suggestion of the request; not when the request had none, when it did not fit, when the reply lacks the sentence; cleared by the next send and by a Retry; the re-send after a refreshed session remembers its own; another user: gone.
- The widget with the real `ProposalCards` over the real decisions: the card under that reply and under no other, 8 px below it; FULL records, and the next suggestion does not take its place; another first suggestion, or the same kind with another value: nothing; the switch off: nothing. For a plain chat no provider of the suggestions is created. The chat screen itself cannot be pumped (a timer that never ends): that it wraps every bubble is pinned as written.
- 32 mutants of mine: 31 red, one does not compile (the re-send cannot name the first request's suggestion). The seat ran 13 more: 12 red, and the one that lived (the bubble's width beside the card) has its test now.

## What a user sees
Nothing until the switches and the deploy of AS6b-1's text. Then: the card where they asked.

## Review log
One seat on v2 and the draft (1D): 0 P0, 1 P1, 3 P2, 4 P3, all taken. The P1 was a test of this unit that failed one time in three (its stand-in for the suggestions was not told that they had changed). P2: two cards for the same words sent twice; the width; the reply's raw text read instead of the bubble's.
