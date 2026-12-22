# AS3a: the proposal engine and the card

Design `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §4 and §5 (AS3a): "the pure engine, the catalogue type, the card widget in its three places, timers; one no-op fixture proposal; the provider the Home card reads". Founder decisions 12 (one tap to accept), 17 (declines return after 4 or 2 weeks; one-tap reason: not now / too much / don't suggest this), 20 (never a steeper cut), 25 (one function per rule). Status: v2.2, converged: rounds 1 and 2 and the confirming pass folded in (round 1: two seats; round 2: a fresh seat; all `needs-changes`, no P0; answers at the end). Base: `main` at `0245588b7`. Dark: everything behind a new flag `enable_proposals`, default OFF, which also needs `enable_captains_log`. No migration, no deploy, no server change, nothing synced, nothing stored on disk: the decision log, its outbox, table and the PRO key are AS3b, and the flag must not flip before AS3b has merged (written into its ship-dark entry). Tier: platform by the documents it edits (`docs/blast_radius.yaml`); its code is account and feature. Plan-review record `docs/plan-reviews/as3a-proposals.md`, B-pass before the merge.

Execution mode (§4.12.7): inline, one worktree (`as3a-proposals`).

## D1. What AS3a delivers, and what it does not

Delivers: the catalogue (codes and return days only); the pure engine with its timer rule; one card widget and its words; its mounts on Home and on the Captain's Log screen; a decisions notifier held in memory; the derived provider both mounts read; the flag; one fixture proposal for debug builds.

Not here: storing or syncing a decision, the event id, value, before-state and server order (AS3b items 1 to 5), the "turn it back on" list for a stopped code (AS3b; the design's AS3b scope gains that line in this landing), the outcome event, the PRO key and the locked card (AS3b); any real proposal and its key rule (each with its landing: N1, N2, N5, N6 in AS4a, N3, N4 in AS4b, T1 to T4 in AS5, R1 in AS7); the coach's mount of the card (AS6b). AS3a builds the card for three places and mounts it in two. On a phone nothing of AS3a can be seen with the flag off, and with it on the 14 and 28-day returns cannot be seen either: decisions last until the app is closed. That is why the flag waits for AS3b.

## D2. The catalogue

New pure file `lib/features/profile/services/proposal_catalogue.dart`, no imports beyond Dart:

- `enum ProposalCode { n1, n2, n5, n6, n3, n4, t1, t2, t3, t4, r1, fixture }`, in the design's §4 order, plus `fixture`.
- `int returnDaysOf(ProposalCode c)`: 28 for n1, n2, n5, t3; 14 for the rest and the fixture (design §4). One switch, no table type. Nothing else is held per code in AS3a: the lock column and the free-review column have no reader before AS3b and AS6e, the catalogue version none before AS3b; each lands with its reader.
- `Proposal` (in the same file): `code`; `key` (a string the proposing rule builds; the engine carries it into the decision and does not compare it in AS3a: AS3b's applied-marker rule reads it); `reason` (one line); `fullChange` and `gentleChange` (one sentence each: what Full and Gentle change, from the proposing landing; `gentleChange` null for an ask: n6, r1, the fixture). They are lines of the card, not button text. The values the accept writes belong to the proposing landing and AS3b; the card states them only through the change sentences (decision 12: one tap, never an unstated change).
- `fixture` is never stored or sent: AS3b's writer refuses it, and a test in AS3b pins that (named in AS3b's ship-dark note now).

## D3. The engine

New pure file `lib/features/profile/services/proposal_engine.dart`, imports only `proposal_catalogue.dart` and `lib/core/utils/day_key.dart`:

`List<Proposal> openProposals({required List<Proposal> candidates, required List<ProposalDecision> decisions, required String todayKey})`

- `ProposalDecision` (this file): `code`, `key`, `kind` (`accepted`, `notNow`, `tooMuch`, `stop`, `resume`), `variant` (`ProposalVariant { full, gentle }`, defined in this file, for `accepted`, else null; the engine ignores it, AS3b and AS4a need it, so the card's callback carries it from the start), `day` (IST key), `seq` (int). The engine reads `code`, `kind`, `day`, `seq`. AS3b adds what it stores (id, value, before-state, catalogue version, outcome) without changing these; its server order (item 3) replaces `seq`.
- Order: by `seq` alone (the order the user tapped); `day` is read only by the timers, so a clock set back can neither reorder decisions nor end a `stop`. For each code the LAST decision decides; a `resume` as the last decision means the code has no decision (the user asked to see it again: an earlier `notNow` or `accepted` is cleared with the `stop`). `resume` has no producer before AS3b's list; the engine knows it now so its shape does not change.
- The last decision of a candidate's code:
  - `stop`: the candidate is dropped (until a `resume`);
  - `notNow` or `tooMuch` on day D: dropped while `days(D, today) < returnDaysOf(code)`; on day D + returnDays it is shown again if the rule still raises it (decision 17);
  - `accepted`: dropped while `days(D, today) < returnDaysOf(code)`, whatever the key. AS3b item 6 replaces this with the applied-marker rule; until then an accepted card does not come back the next day under a new key.
- Days: `parseDayKey` (`day_key.dart:11`) on both keys, `difference(...).inDays`. For `notNow`, `tooMuch` and `accepted`, a day that cannot be read or lies after today (a clock set back) does not hold the card back: it can come back early, never stay hidden for good, as `measurement_prompt_rules.dart` treats a future day. `stop` has no timer and no day rule.
- Candidates: deduplicated by code first (the first wins), then ordered by catalogue order, then cut to 3. Home shows the first, the Captain's Log all.
- Facts below their bar: each rule takes the facts it needs and returns no candidate below `usable` (§2.4); N6 and N1, raised because data is thin, state their own rule in AS4a. The engine does not judge confidence.

## D4. The card

New widget `lib/features/profile/widgets/proposal_card.dart` in a `WardCard` (`ward_card.dart:15`; `WardCardVariant.hero` on Home, `standard` on the Captain's Log, where three hero cards would outweigh the entries): the reason line; the two change sentences as text ("Full: ...", "Gentle: ..."); then the buttons in a Column, each full width with short fixed words (**FULL**, **GENTLE**, **NOT NOW**; `WardButton` holds about 13 characters at 320 dp and text scale 2.0, `ward_button.dart:98-112`, so no sentence goes in a button and the shared button is not changed), each in a `ConstrainedBox(minHeight: 48)` as the Captain's Log retry button does (`captains_log_screen.dart:95`). Full and Gentle are both outline, equal weight; none is the solid primary (decision 20: the app never leans the user to the larger step). **Not now** is a ghost button and opens a bottom sheet (the `streak_explainer_sheet.dart` idiom) with three one-tap rows: not now / too much / don't suggest this; a tap records it and closes the sheet; closing the sheet without a tap records nothing and the card stays. Rows are plain tappable rows, not `WardRadioRow` (that needs a second tap); the sheet scrolls (`SingleChildScrollView`) so it fits at 320 dp and text scale 2.0. The card takes `onDecide(ProposalCode, String key, ProposalDecisionKind, {ProposalVariant? variant})` and builds no decision itself; the sheet's answer reaches it only while the card is still mounted.

Words in `lib/core/copy/proposal_copy.dart` (plain values in, text out, no feature imports): the button and sheet words are the founder's decision 17 words; the card's own lines go through the psychology pass and the Wardroom voice, and all go on the list the founder confirms before the flip. "Not now" on the button and as the first row is decision 17's wording; it stays.

## D5. Providers and mounts

- `proposalDecisionsProvider` (`lib/features/profile/providers/proposal_decisions_provider.dart`): a `Notifier<List<ProposalDecision>>` that watches only `authUserIdTokenProvider`, so a sign-out or account switch empties it and no other rebuild touches it. `decide(code, key, kind, {variant})` appends with `istTodayStr()` (`ist_date.dart:82`, the test clock's seam) and the next `seq`, but only while the token is not `'<anon>'`, the owner (`HiveUserSession.currentOwnerFullId`) is not null and unchanged since build, and the flag is on (the news provider's `_mayTouch`, `captains_log_news_provider.dart:38-52`). AS3b makes it durable.
- `proposalsProvider` (`lib/features/profile/providers/proposals_provider.dart`): watches the token, the decisions, and `calendarWeekProvider` for the IST day (the rollover invalidates that one at midnight; `captainsLogProvider` follows it the same way, `captains_log_provider.dart:53`, rollover Test K); builds the candidates (in AS3a the fixture's rule alone: it reads no fact and so does NOT watch `captainsLogProvider`, which would recompute the whole log on every write) and returns `openProposals(...)`. Each later rule watches only what it needs.
- One shared widget `ProposalCards({required int limit})` (`lib/features/profile/widgets/proposal_cards.dart`) watches the provider and the notifier and draws up to `limit` cards; both mounts use it, so the wiring exists once.
- Home: `if (ProposalsFlag.enabled) const ProposalCards(limit: 1)` after `_buildQuickActions(context)` and before `ProfileNudgeCard` (`home_screen.dart` ~577-579), the other nudge: the week calendar, TODAY and the quick actions keep their place above it; with the 10 dp gap of its neighbours; the card (354 dp on a 360 px phone in the test font, whose square letters wrap sooner than DM Sans; the card test holds a ceiling of 380) moves only what was below. A new source pin names that place.
- Captain's Log screen: `if (ProposalsFlag.enabled) const ProposalCards(limit: 3)` between the intro and the entries.

## D6. The flag and the fixture

- `lib/features/profile/services/proposals_flag.dart`, the shape of `captains_log_flag.dart`: `kProposalsFlag = 'enable_proposals'`, `ProposalsFlag.enabled` = stored `true` AND `CaptainsLogFlag.enabled`. Dev panel: a status row and a button beside `_toggleCaptainsLog` (`dev_panel_screen.dart:312`), the only writer.
- The fixture: its rule takes `debug` as a parameter, and the provider passes `kDebugMode` (a source pin). It raises one fixture proposal whose labels say it changes nothing. No second switch.

## D7. Flag OFF

With `enable_proposals` OFF: no proposals or decisions provider is created (a `ProviderContainer` observer over the pumped Captain's Log screen, and over `ProposalCards` alone, since no test pumps `HomeScreen`); the two mount lines are the only references to `ProposalCards` in `home_screen.dart` and `captains_log_screen.dart`, each behind `ProposalsFlag.enabled` (source pins); the rest of both screens is unchanged code.

## Tests (each red before the code)

- `test/profile/proposal_catalogue_test.dart`: `returnDaysOf` for every code against the design table.
- `test/profile/proposal_engine_test.dart`: each kind on both sides of its edge (days 13/14 and 27/28), accepted with another key, stop then resume, resume after a notNow, a stop with a future day and a resume with an earlier day (order by `seq`), the last decision wins, dedup then order then cap, an unreadable and a future day for each timed kind.
- `test/contracts/proposal_decisions_behavioral_test.dart`: the notifier refuses on `'<anon>'`, a null owner, an owner changed with the token unchanged, the flag off; sign-out and another user empty it; a rebuild of the proposals provider (a log or calendar change) keeps the decisions; `seq` grows; the day is the test clock's IST day.
- `test/profile/proposal_card_test.dart`: the change sentences, Gentle absent for an ask, both outline, FULL and GENTLE carry their variant, the sheet's three rows each one `onDecide`, a closed sheet none, an answer after the card is gone none; card and sheet at 320 dp and text scale 2.0 with no overflow, 48 dp targets, one semantics node per button (precedents `captains_log_screen_test.dart:252`, `captains_log_news_slot_test.dart:99,162`).
- `test/profile/proposal_cards_test.dart` and the Captain's Log screen test: ON shows the fixture in a debug build, a decision hides it, a rebuild of the log or calendar keeps it hidden, sign-out and another user empty it.
- `test/contracts/proposals_flag_off_identity_test.dart`: key named by one lib file, default OFF, every non-true value OFF, needs the Captain's Log flag, the D7 observer and pins.
- Repointed or extended: `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` `_kTokenWatchSites` (`:139`, the two new provider files); `user_scoped_provider_rebuilds_on_auth_change_test.dart` (a case for the decisions notifier); a Home source pin for the new line between `_buildQuickActions(context)` and `ProfileNudgeCard` (the news-slot and measurement pins do not cover that place and stay as they are); `athlete_state_registry_test.dart` gains a block for the two pure files on the pattern of its pure-file pins (`:1672`, `:1684`: imports only the listed files, no clock, no local date) and their names in its homes; a midnight case in `day_rollover_provider_invalidation_behavioral_test.dart` beside Test K.
- Mutants: every clause of D3, the notifier's three guards, the flag's two conditions, the fixture's `kDebugMode`.

## Docs

`docs/architecture/athlete-state.md` (engine, catalogue, timer rule), `docs/naming_conventions.md` (proposal, decision, catalogue; NOT the coach's tool proposals or `pending_tool_intents`), `docs/ship_dark_pending_review.yaml` (order: after AS3b; deletion list), `docs/blast_radius.yaml` (flag, both providers: account), profile and home `CLAUDE.md`, functionality-flow, the design's AS3b scope line. No sot concept: nothing is stored (as `enable_captains_log` has none).

## Review log

Round 1 (v1, seats A and B, both `needs-changes`, no P0; A: 8 P1, 10 P2, 5 P3; B: 2 P1, 14 P2, 6 P3). Folded in v2:
| Finding | Where |
|---|---|
| Decisions lost on every rebuild of a derived provider; a sink with one throwaway implementation | D5: a token-only Notifier |
| Home would hold the whole log live for a fixture | D5: no `captainsLogProvider` watch |
| The card cannot say what Full / Gentle change | D2 labels, D4 |
| Full as the solid primary leans to the larger step | D4: both outline |
| Key undefined per code; accepted re-raised next day | D2 (rule builds the key), D3 (accepted by code for its return days) |
| No order for same-day, stop / resume; "never changes shape" false | D3 order, the five read fields |
| Future day hides a decline for good; wrong cite of the day count | D3: ignored, `parseDayKey` |
| Fields with no reader (version, lock, free review, hasGentle) | D2: cut |
| `fromFact` incoherent | D3: rules judge their facts |
| Midnight, owner and restore guards | D5 |
| Wrong tests named; token-site map; Home adjacency pin; D7 not buildable | Tests, D7 |
| Tier, record, B-pass; ship-dark order | header, Docs |
| 320 dp, a Row of three buttons cannot fit | D4 Column, tests |
| Second debug key not needed | D6 |
| A swiped-away sheet | D4: records nothing |
| Card pushes the calendar down | D5 (v2.1: after the quick actions, before `ProfileNudgeCard`) |
Round 2 (v2, fresh seat, `needs-changes`: 1 P1, 8 P2, 8 P3, no redesign). Folded in v2.1:
| Finding | Where |
|---|---|
| P1 a change sentence cannot fit a `WardButton` at 320 dp | D2 `fullChange` / `gentleChange` as card lines; D4 short button words |
| Order by (day, seq) lets a clock set back reorder; a future `stop` expired | D3: order by `seq`; `stop` has no day rule |
| `resume` contradicted itself | D3: last decision decides; `resume` clears |
| Card still above the calendar | D5: after the quick actions, before `ProfileNudgeCard`; height stated |
| Sheet at 320 dp | D4 scrolls; card test |
| Home observer not buildable; wiring twice | D7; one `ProposalCards(limit:)` |
| No test for the notifier | Tests: `proposal_decisions_behavioral_test.dart` |
| No variant on accept | D3 `variant`, D4 callback |
| D2 said the engine compares `key` | D2 |
| Wrong pins named for the Home place | Tests |
| dedup before order; the day source; non-null owner; mounted; 48 dp; hero vs standard; registry hook | D3, D5, D4, Tests |
Confirming pass (round 2 seat, on v2.1): converged; every fold holds; six P3 notes, folded in v2.2 (a stale sentence and log row, the card's gap and height, where `ProposalVariant` lives, the owner-change case). For AS3b: a `stop` then `resume` also clears an earlier `accepted` timer, so its applied-marker rule (item 6) must not rely on that timer.
Not folded: seat B's "a swiped sheet records notNow" (decision 17 asks for a reason; closing without one is no decision). Seat A's restore-settled gate: nothing is read from disk in AS3a, so there is nothing to wait for; AS3b adds it with the log.
