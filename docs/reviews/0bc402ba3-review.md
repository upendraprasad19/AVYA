---
reviewed_at: 2026-12-24T11:45:20+05:30
staged_against: a66e27d2d (commits 8ad940fe6 and 0bc402ba3, PR 632)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), every finding terminal
---

# Code Review — AS6b-1 and AS6b-1b (a66e27d2d)

Counts: P0 0, P1 0, P2 1, P3 6. Every new test file ran 5 times green; 8 mutants of my own, 7 red, 1 survived (finding 2).

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** supabase/functions/_shared/captains_log_prompt.ts:87 (the bullet) and :90-96 (`openSuggestionAddendumFor`)
- **claim:** The last bullet ("Without snapshot.open_suggestion you do not know whether there is one: never say that the app has no suggestion. An earlier message may name one that is gone.") is part of OPEN_SUGGESTION_ADDENDUM, and `openSuggestionAddendumFor` returns "" when the key is absent. So the model reads the bullet only in the case where the key is present, and never in the case it speaks of. With no key (the suggestion was answered, did not fit, or is the one that is not told) the coach gets no rule about it, and CAPTAINS_LOG_ADDENDUM says nothing about suggestions either. Plan AS6b-1 D1 ("the text says that this is not 'there is none'") and the design row repeat the claim; it is false as built. The model may then tell a user whose history holds "The card is on your Home screen. Your call." that the app has no suggestion, while Home still shows one (the n5/low-weight card is never told).
- **verification:** `grep -rn -i "open_suggestion" supabase/functions --include=*.ts -l | grep -v test` lists only captains_log_prompt.ts; `captain_manual.ts` has no "suggestion". The Deno test "no suggestion, or a broken one: no text" (captains_log_prompt_test.ts:92) pins "" for every key-less snapshot, so the bullet cannot reach those turns.
- **suggested-fix:** either give a small separate sentence when `captains_log` is present and `open_suggestion` is not (keeps key-less prompts byte-identical only for turns without both keys), or take the bullet out and correct the plan and design text to say that the coach is not told about the absent case.
- **status:** fixed. The sentence left the text that is read only with a suggestion; a turn with the log and no suggestion gets a short text of its own (`NO_OPEN_SUGGESTION_ADDENDUM`). With neither key every prompt is today's. Six mutants, all red.

## Finding 2 — P3 — test green for the wrong reason
- **file:line:** test/contracts/coach_captains_log_behavioral_test.dart:662-667
- **claim:** In "nothing without the sentence, without a suggestion, or when it did not go with the request" the second turn runs in a NEW container (`await turn(container(), reply: pointing)`, `container()` builds a fresh ProviderContainer each call, line ~407) but the next line reads the OLD `c`: `expect(c.read(coachShownSuggestionProvider), isNull)`. The assertion can never see that turn. Mutant M1 (below) shows it: with `told` replaced by a stand-in proposal when no suggestion is open, all 27 tests stayed green. The third case (a suggestion too long) reads its own container `d` and is sound.
- **verification:** M1, `ai_coach_provider.dart:625`: `told: ... ? first : (first == null ? const Proposal(code: ProposalCode.n1, key: 'x', reason: 'r', fullChange: 'f') : null)` (plus `show Proposal, ProposalCode` on the import): `coach_captains_log_behavioral_test.dart` 27 passed. `grep -c` of the mutant text in the copy was 1.
- **suggested-fix:** `final e = container(); await turn(e, reply: pointing); expect(e.read(...), isNull);`
- **status:** fixed. The assertion reads the container of that turn; the seat's mutant M1 is red.

## Finding 3 — P3 — switches off: something new is computed and created
- **file:line:** lib/features/ai_coach/providers/ai_coach_provider.dart:635-637, :852, :1189; lib/features/ai_coach/widgets/coach_reply_suggestion.dart:29-33
- **claim:** With `enable_proposals` or `enable_coach_athlete_state` off, `told` is null, yet `_showSuggestionCard` first runs `detectAndStripJsonShapedReply(reply)` on every reply (the same call that builds the bubble a few lines later) before it tests `told == null`. Every send also reads `coachShownSuggestionProvider.notifier` (creates the provider, which watches the token) and the chat wraps every bubble in `CoachReplySuggestion`, which `ref.watch`es it before it tests the flag, and `suggestionKeyAt` does an O(n) `lastIndexWhere` per row. None of it changes what the user sees, and `proposalsProvider` is not created (tested), but the plan says nothing new happens with the switches off.
- **verification:** read `_showSuggestionCard`; the flag test `proposals_flag_off_identity_test.dart` pins only that `ProposalCards(` is behind the flag.
- **suggested-fix:** `if (told == null) return;` first; in the widget test `ProposalsFlag.enabled` before the `ref.watch`, or say in the plan that one small provider is created.
- **status:** fixed. Without a suggestion nothing of the reply is read, and with `enable_proposals` off the widget creates no provider (tested, mutated, red).

## Finding 4 — P3 — a replay can put the card of another suggestion under a reply
- **file:line:** lib/features/ai_coach/providers/ai_coach_provider.dart:1273 and :1383 (guard `existingCoachKey == null`)
- **claim:** Only a Retry is excluded, for the reason that the server may hand out the finished answer of the first request. The 30-second replay of the same words (named in plan 1b) and the client's 60-second same-text row reuse are not excluded: if the first answer spoke of suggestion A and the user then answered A on Home within that time, the same words replay A's text (it holds the sentence) while `told` is the new first suggestion B, and B's card stands under an answer about A. A wrong hit, as the plan names it, and rare.
- **verification:** `told` comes from `_withCoachReads` of THIS request; the server replay does not look at the snapshot.
- **suggested-fix:** none needed if accepted; say so in plan 1b "What a wrong hit costs".
- **status:** accepted, written down in AS6b-1b, "What a wrong hit costs".

## Finding 5 — P3 — doc: "the card disappears when a switch goes off"
- **file:line:** docs/plans/athlete-state-as6b1b-card-under-reply.md:25 (and COACH-25 in functionality-flow.md)
- **claim:** `CoachReplySuggestion` tests only `ProposalsFlag.enabled` (coach_reply_suggestion.dart:32), and reads it once per build without watching it. `enable_coach_athlete_state` going off leaves a shown card where it stands until the next send; a flip of either switch does not rebuild the bubble. COACH-25 also leaves out that the card needs the request to have carried the suggestion and is gone after a restart.
- **verification:** `grep -n "ProposalsFlag.enabled" lib/features/ai_coach/widgets/coach_reply_suggestion.dart` gives line 32 only.
- **suggested-fix:** word it "when `enable_proposals` is off at the next draw".
- **status:** fixed. The plan says when each switch acts; COACH-25 says that the request must have carried the suggestion and that a restart ends it.

## Finding 6 — P3 — doc: the plan-review record ends in the middle of a sentence; the catalogue comment is false in debug
- **file:line:** docs/plan-reviews/as6b1-open-suggestion.md:16; lib/features/profile/services/proposal_catalogue.dart:6
- **claim:** The "Mutants" paragraph stops at "which went out" (no end, no period); the AS6b-1b paragraph below it has no mutant count of its own. The enum comment says `fixture` "is never stored or sent": in a debug build with no real suggestion open the fixture is the first open proposal (the candidates list appends it last, proposals_provider.dart:~82) and `openSuggestionOf` sends it as `open_suggestion`. Release builds never raise it.
- **verification:** `proposalCandidatesProvider` list; `openSuggestionOf` has no `fixture` case.
- **status:** fixed. The sentence has its end; the comment says that `fixture` exists in debug builds only.

## Finding 7 — P3 — test: "every code with real copy" is synthetic copy
- **file:line:** test/profile/proposal_cards_test.dart:60-93 (plan AS6b-1 "Tests", first bullet)
- **claim:** The plan says each field is a line the real card draws "for a proposal of every code with real copy". The test builds `Proposal`s with strings like 'reason n1' for every code and 8 field combinations, so it proves the field mapping and the "Full:" / "Gentle:" / ask-label rules, not the real texts (`ProposalCopy.calorieReason` etc.). The card draws them verbatim, so the risk is low; the plan sentence overstates it.
- **verification:** read the test body.
- **status:** fixed. The plan says that the words are stand-ins.

## Items with no finding
C5 stopped_proposals.dart and proposal_name.dart: `git show 8ad940fe6^:lib/features/profile/widgets/stopped_proposals.dart` against `lib/features/profile/services/proposal_name.dart`: the 12-case switch is the same text; the only users (stopped_proposals.dart:70,75, coach_block.dart:46, proposal_pro_gate_test.dart:416-419, proposal_cards_test.dart:80) import the new file. Registry bare cites: ai_coach_provider.dart cites 342/374/875/1226/1333 were already off their lines on the base (detectAndStrip... at 877/1238/1347 on base) and were only shifted; not introduced here.

## Founder triage notes
Triage by the author under the founder's delegation: 6 fixed (1, 2, 3, 5, 6, 7), 1 accepted (4).

## Seat notes
Result lines:
- C1 one result: for every ProposalCode the told lines are lines the card draws, except `about` (the log's name, said so in the test); the card's title, FULL/GENTLE labels are not told (the text says "tap the card"). Whose: `_forTurn` asks owner = token, restore settled, same stretch as `buildAiContext`; the not-told way back is `reason == calorieNotForThem` (a string compare; stable, covered). Size: `withOpenSuggestion` asks `AiService.snapshotFits` (9,500, same measure `_compactContext` uses), so nothing is trimmed and the log gets the rest; a mutant without the check went red (M7). Re-send reads again (`told` of the re-send is used); photo turn (line 881) and the push never carry it. No P0/P1 here; finding 4 is the one gap.
- C2 one result: finding 1 (P2). Against anti-fabrication, write-claim and tag protocol the text is consistent ("no tag, no Queued line, no tool", `swapWorkoutDays` is covered by "or any other"; the three named tools exist). A hostile snapshot: `hasOpenSuggestion` is false for arrays, strings, blanks, numbers (test), the text sits outside the nonce fence and the data inside it; a hostile key can only switch the instruction text on, which a client can do anyway. Prompts without the key are unchanged (function returns ""; placement test). Kill switch exactly "true" (tested).
- C3 one result: no finding beyond 4 and 5. Walked: new send (clear at both entry points, lines 852/1189), error (error bubble has no replyKey), Retry (clears, never sets), refresh from the store (replyKey = coach key in live and restored bubble, card survives), completion tile (no replyKey), account switch (notifier watches the token; a reply that lands after a switch could set a key that matches no bubble), photo turn (clears, never sets), `ChatBubble` is stateless so the Column swap loses nothing. Two mounts: Home sits in the indexed stack, so two `ProposalCards` exist at once, but only one is visible; accepts take the container before any await, and a list item disposed mid-accept is handled by the existing `context.mounted` checks. Answering/paywall use ProposalCards' own code.
- C4 one result: finding 3. The three switches (`enable_proposals`, `enable_coach_athlete_state`, `enable_captains_log`; the last is inside both flags): proposalsProvider is not created with any off (test + code), the request is unchanged, the card is not drawn.
- C5 one result: same code (above).
- C6 one result: each new test file 5 runs, all green: coach_reply_suggestion_test 7 passed x5; coach_captains_log_behavioral_test 27 x5; proposal_cards_test 4 x5; captains_log_prompt_test.ts 9 x5; chat_suffix_test.ts 24 passed once. One vacuous assertion (finding 2). No clock/zone dependence found (test clock pinned, IST via the capped script's TZ).
  Mutants (copy only; each edit confirmed applied by occurrences=1):
  1. M1 ai_coach_provider.dart `told:` stand-in when `first == null` -> behavioral test 27 passed, SURVIVED.
  2. M2 coach_reply_suggestion.dart `lastIndexWhere` -> `indexWhere` -> behavioral 1 red.
  3. M3 ai_coach_provider.dart re-send site: drop `if (existingCoachKey == null)` -> behavioral 1 red.
  4. M4 proposal_cards.dart `only == (p.code, p.key)` -> `only!.$1 == p.code` -> coach_reply_suggestion_test 1 red.
  5. M5 coach_shown_suggestion_provider.dart delete the `ref.watch(authUserIdTokenProvider)` line -> coach_reply_suggestion_test 1 red.
  6. M6 coach_reply_suggestion.dart drop `|| !ProposalsFlag.enabled` -> coach_reply_suggestion_test 1 red.
  7. M7 ai_snapshot_builder.dart `withOpenSuggestion` returns `next` without `snapshotFits` -> behavioral 2 red.
  8. M8 captains_log_prompt.ts `.every(` -> `.some(` in `hasOpenSuggestion` -> Deno 1 red.
- C7 one result: findings 1, 5, 6, 7; the rest of the plans, the records, the registry rows, the coach-one-rule row, snapshot_contract and SECRET_INVENTORY text agree with the code (kill switch name, "app still sends the key", no daily push, no photo turn, `kSuggestionPointer` word for word in the prompt).

Not done:
- Nothing was run on a device or on the web: the scroll position when the card is taller than the space left under a new reply (list auto-scroll to the bottom runs on message count, not on the card's height) is not checked.
- The full CI suites, `flutter analyze`, `deno check`, and the plan-generator sweeps were not run (read-only brief; CI on a66e27d2d is green per the brief).
- The measured size claim "230 to 650 characters by code" and "2 to 7 ms" were not re-measured.
- A model's obedience to the new text (the exit test after the deploy) cannot be checked here.
- `docs/sot_registry.yaml` line ranges: only the bare cites of ai_coach_provider.dart were checked by hand, not all 85 changed lines.

## Tuning entry
- **2026-12-24** - blast-radius platform - 7 findings; 0 false_alarm; tuning: none. (A test that runs a turn in a fresh container and then asserts on the old one is a recurring "green for the wrong reason" shape: check which container an assertion reads when a helper builds a new one per call.)
