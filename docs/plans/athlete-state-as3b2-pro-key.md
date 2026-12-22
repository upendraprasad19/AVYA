# AS3b-2: the PRO key of the weekly check, and the list of stopped suggestions (dark)

Date: 2026-12-22 (v2, after the plan review). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` ("Tiers" in section 4; AS3b). Follows AS3b-1 (`docs/plans/athlete-state-as3b1-decision-log.md`). No sync file, no migration, no Edge Function.
Execution mode: inline, one worktree. Tier: platform by path (`app_constants.dart`), `tier: ship_dark_build` (section 4.12.4): everything a user can see sits behind `enable_proposals` (default OFF), and a behavioural test proves OFF unchanged. One plan review, then the B-pass. The flip carries the full x2.

## Problem
Founder decision 14: the weekly check is PRO; N5 and R1 are open to everyone. Today every candidate is raised for every user. And "Don't suggest this" is for good: the engine reads a `resume`, but nothing on screen writes one.

## D1 Who sees which card
1. `AppConstants.featureWeeklyCheck = 'weekly_check'`, listed in `SubscriptionService.allProFeatures`; NOT in `_highValueFeatures` (AS3b-1 D1.8: a device card costs the server nothing). `allProFeatures` has no reader in `lib/`, so listing it changes nothing.
2. The catalogue (pure) owns the rule: `needsWeeklyCheck(ProposalCode)`, an exhaustive switch: false for `n5`, `r1` and `fixture`; true for the other nine.
3. `raisable(candidates, pulled:, pro:)` drops a code that needs the weekly check when `pro` is false. It runs BEFORE `openProposals`, so a card a free user cannot get never takes one of the three places.
4. What the rules raise is `proposalCandidatesProvider` (today the debug fixture; each landing adds its rule there), so the split and its order are testable before a rule exists. `proposalsProvider` watches it and `subscriptionInfoProvider.select((s) => s.isPro)` (the pattern of `diet_supplements_active_provider.dart`), so a purchase or a lapse shows or hides the cards at once. It is watched after the signed-out return.
5. A free user sees no locked card yet. The one free review that unlocks cards, and the locked card after it, are AS6e (design, "Tiers").

## D2 The tap
Accepting (Full, Gentle) a card that needs the weekly check goes through `gateAndVerify(featureWeeklyCheck)` (rule 5). `onPro` records the accept; `onFree` opens the PaywallSheet with the label `Advice From Your Log` (its own subtitle case; no word promises a weekly clock, and it cannot be mistaken for the Weekly AI Report) and records nothing, so the card can be tapped again. For a key outside `_highValueFeatures` the callback runs before `gateAndVerify` first suspends, so `onDecide` still returns its bool synchronously; a test holds that. It matters when PRO lapsed after the card was drawn: the provider reads the pure snapshot, `isPro()` enforces the expiry.
Declining is never gated: not now, too much, stop. After a recorded stop one line says where the way back is (`Turned off. You can turn it on again in the Captain's Log.`), because Home does not show the list (code review). An open code (`n5`, `r1`, `fixture`) never asks the gate.

## D3 The list of stopped suggestions
1. Engine (pure): `stoppedProposals(decisions)` returns the last decision of each code whose last decision is `stop`, in catalogue order. It shares the "last decision per code" step with `openProposals`, one function (by `seq`; on a tie the later in the list).
2. `stoppedProposalsProvider` (autoDispose; watches the decision log, which empties itself when signed out, and PRO): the stopped decisions whose code this user can get (`needsWeeklyCheck` against PRO), because "turn back on" would promise a free user a card that cannot come. They return with PRO.
3. Widget `StoppedProposals`, last on the Captain's Log screen, drawn only behind `ProposalsFlag.enabled` and only when the list is not empty: a title, one line, and per code its name and a button `TURN ON` (short, so it fits a narrow phone at the largest text) (48 high, a button to a screen reader, named with the suggestion).
4. The tap records `resume` with the stop's code and key through `ProposalDecisionsNotifier.decide`. It re-reads the list first and does nothing when the code is not stopped any more, so a double tap is one event. A line then says `Back on. It comes up again when your log gives a reason.`: nothing is held back any more, but the card needs its evidence, a free place and the first read of the cloud.
5. Names: `ProposalCopy.nameOf(code)`, plain words, one per code; `ProposalCopy` may not import `lib/features`, so the exhaustive switch lives beside the widget (`proposalNameOf`) and the strings in the copy file. The words join the list the founder confirms before the flip.
   Title `TURNED OFF`; line `You asked not to be shown these again.`; paywall subtitle `Suggestions from your own log, with a change to accept only when it is worth making.`
   Names: n1 `Calories, from your weight`; n2 `Calories, from your food log`; n5 `Calories, back toward the formula`; n6 `Logging more days`; n3 `Protein at your short meal`; n4 `A diet plan from your own foods`; t1 `Training days`; t2 `Session length`; t3 `Sets for a muscle`; t4 `Exercises you keep swapping`; r1 `Workout reminder time`; fixture `Test suggestion`.

## Files
`app_constants.dart`, `subscription_service.dart` (one line each), `paywall_sheet.dart` (one case), `proposal_catalogue.dart`, `proposal_engine.dart`, `proposals_provider.dart`, `proposal_cards.dart`, new `widgets/stopped_proposals.dart`, `captains_log_screen.dart` (one line), `proposal_copy.dart`; docs (athlete-state, subscription, business-rules, naming, functionality flow, sot registry, profile CLAUDE.md, ship-dark entry: AS3b-2 merged, the flip's order condition met).

## Tests (each mutated once and seen red)
- Catalogue: every code's `needsWeeklyCheck`; `raisable` over pro x pulled x code; three free-blocked candidates ahead of `r1` leave `r1` open.
- Engine: `stoppedProposals` (stop; stop then resume; stop, resume, stop; stop then an older-seq accept; order).
- Provider: PRO flips both ways rebuild; signed out empty; account switch.
- Widget: accept with PRO records one accept and opens no sheet; accept when PRO has lapsed opens the paywall, records nothing and can be tapped again; declining as a free user records; an open code never calls the gate; the list draws, resumes, double tap is one event, hidden for a free user's gated code, large text and 48 high.
- `proposals_flag_off_identity_test.dart`: OFF creates none of the providers, the new one included, and draws no list; the source pin covers the new mount line.
- `paywall_feature_label_test.dart`: the case and the label.
- `proposal_cards_test.dart` taps FULL and GENTLE on gated cards: its user becomes PRO.
- The key is in `allProFeatures` and not in `_highValueFeatures` (the synchronous answer rests on it).

## Acceptance
With the flag OFF nothing changes. With it ON: a free user sees only open codes; a PRO user sees all; a stopped suggestion can be turned back on and that takes AS3b-1's path, unchanged: stored and sent like every other answer, with its limits (an event the box or the table refuses counts for the session only; of two devices, the answer that reaches the server last decides).

## Plan review (one seat, 2026-12-22): needs-changes, 0 P0, 1 P1, 3 P2, 4 P3; all folded
P1: two existing tests tap a gated card with no PRO state (named under Tests). P2: "weekly" promised a clock nothing runs (words changed); two planned tests could not fail without a candidate seam (D1.4); a resumed row vanished without a word (D3.4). P3: the tie order; the wider run set and the key pin; the limits of a resume (Acceptance).
