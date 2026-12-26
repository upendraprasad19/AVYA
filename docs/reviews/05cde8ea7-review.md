---
reviewed_at: 2026-12-22T22:33:30+05:30
staged_against: 05cde8ea7abb72ef25e787a2c9da475383e5f9e1
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding terminal; the fix is CI-checked before the merge.
---

# Code Review — AS3b-2 (PRO key of the weekly check, list of stopped suggestions), 05cde8ea7

0 P0, 0 P1, 0 P2, 7 P3. Nothing wrong in the shipped behaviour was found; the P3 items are test gaps, one surviving mutant and a stale doc sentence.

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** test/profile/proposal_pro_gate_test.dart (whole file); plan docs/plans/athlete-state-as3b2-pro-key.md "Tests", Provider line
- **claim:** the plan lists "Provider: PRO flips both ways rebuild; signed out empty; account switch". The file covers the first two (token set to `<anon>`), and has no account A to B case (grep `switch` finds nothing). The code is right by reading: `subscriptionInfoProvider` watches the token (profile_provider.dart:612) and `SubscriptionService._onUserChanged` re-fires `onStateChanged` (subscription_service.dart:99); `proposalDecisionsProvider` returns `[]` while owner != token (proposal_decisions_provider.dart:26), so `stoppedProposalsProvider` is empty in the window. But no test holds it.
- **verification:** `grep -n "switch\|account" test/profile/proposal_pro_gate_test.dart`
- **suggested-fix:** one test: token A to B with the box still A, `open()` and `stopped()` empty; then the box for B opens and PRO differs.
- **status:** fixed: a test switches to another user and back on the real store.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** test/profile/proposal_pro_gate_test.dart ("PRO ran out after the card was drawn")
- **claim:** the lapse is simulated by writing `isPro=false`. The real path (expiry passes, `isPro()` calls `_enforceEntitlementInvariants`, which starts `_downgradeLocally`, an async method whose `onStateChanged` fires after its Hive writes, subscription_service.dart:1242 to 1270) is untested. My probe (seat copy, not committed): PRO with `expiresAt` = now + 1.5 s, card drawn, wait 2 s real time, tap FULL with `onStateChanged` wired to `invalidate(subscriptionInfoProvider)` as in app.dart:47. Result: paywall shown (1), log empty, the card still on screen right after the tap (the hook runs later). So behaviour is as D2 says; the test gap remains.
- **verification:** probe output `PROBE paywall shown: 1`, `PROBE log=0 n1 card still: 1`.
- **suggested-fix:** one widget test with a real expiry, awaited through `runAsync`.
- **status:** fixed: a test lets the end date pass under a drawn card, with the app's hook; the paywall opens, nothing is saved, the card goes.

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/widgets/stopped_proposals.dart:81 (`excludeSemantics: true`)
- **claim:** mutant 10 (delete the line) leaves all 11 tests green. The semantics test asserts the node found by label, not that the row exposes ONE button; `WardButton` is an `InkWell` (ward_button.dart:82), so a second or merged node for "TURN ON" is possible. Not shown to be wrong, not pinned.
- **verification:** mutant table below, M10.
- **suggested-fix:** assert one `isButton` node per row, or settle that the line is equivalent.
- **status:** fixed: the test asks for one button, and dropping excludeSemantics reddens it.

## Finding 4 — P3 — writer_reader_drift (moved-prose)
- **file:line:** lib/features/profile/CLAUDE.md:31; docs/architecture/athlete-state.md:172
- **claim:** both say `openProposals` is "the ONE engine" / "the ONE reader of decisions". `stoppedProposals` (proposal_engine.dart:70) now also reads the decisions, through the shared `_lastPerCode` (a single last-decision step, as the plan says). The sentence is now loose, and the "ONE engine" gate (athlete_state_registry_test.dart:1722) pins only `openProposals(` callers: `stoppedProposals(` has no caller pin (today one caller, proposals_provider.dart:56).
- **verification:** `grep -n "stoppedProposals(" lib`
- **suggested-fix:** say "the one last-decision step (`_lastPerCode`) read by `openProposals` and `stoppedProposals`", and pin the caller.
- **status:** fixed: the sentence, and a caller pin for stoppedProposals.

## Finding 5 — P3 — blast_radius_mismatch (design)
- **file:line:** lib/features/profile/services/proposal_catalogue.dart:49
- **claim:** principle 9 says any proposal that moves a correction back toward 0 is never locked. `needsWeeklyCheck` is per code with no direction. Today only n5 does that. If AS4a lets N2 move a correction toward 0, a free user whose log would produce it gets nothing, so AS4a must raise that move as `n5`. Not a defect in this diff; a constraint for AS4a, worth a line in its plan.
- **verification:** design spec section 4 table (N5 "never locked"), principle 9 (line 96).
- **status:** noted where AS4a will read it, in the comment of needsWeeklyCheck.

## Finding 6 — P3 — unawaited_no_error_sink
- **file:line:** lib/features/profile/widgets/proposal_cards.dart:61
- **claim:** `unawaited(gateAndVerify(...))` has no `catchError`. A throw in a callback is caught by `_runCallback` (so `recorded` stays false and the card can be tapped again, which is right). A throw in `isPro()` itself would be an unhandled async error. Rare, same as other gate call sites.
- **verification:** `grep -rn "unawaited(.*gateAndVerify" lib`
- **suggested-fix:** none needed, or `.catchError` with `recordNonFatal`.
- **status:** no change: the gate reports a callback that throws; isPro() reads through guarded reads, and the app's zone reports the rest, as for every caller of the gate.

## Finding 7 — P3 — copy / reach
- **file:line:** lib/core/copy/proposal_copy.dart:24; lib/features/profile/providers/proposals_provider.dart:31
- **claim:** (a) The letterhead reads "Advice From Your Log is a PRO feature" while n5 and r1 are free; true for every card that opens it. (b) Nothing tells a user who chooses "Don't suggest this" on a Home card that the way back is the Captain's Log. (c) PRO cards stay on screen after a lapse until a tap or an invalidation: `subscriptionInfoProvider` is not rebuilt at midnight (only `proposalsProvider` follows `calendarWeekProvider`), D2 accepts this and the tap is enforced by `isPro()`.
- **status:** (a) and (c) no change, stated in the plan. (b) fixed: after a stop one line says it can be turned on again in the Captain's Log; four mutants, all red.

## Seat notes

### Result lines
- C1 clean. Split per code: n5, r1, fixture open; n1 n2 n6 n3 n4 t1 t2 t3 t4 PRO. Matches design section 4 table (N5, R1 "never locked / any tier"), "Tiers" (only N5 and R1 reach a free user until AS6e), decision 14, 21, principle 9 (see F5), decision 20 (no cut rule here). `_lastPerCode` against the old sort-then-overwrite: duplicates, unordered input and tied seq give the same last decision (a later list item wins a tie; the old `List.sort` is stable only up to 32 items, so the new rule is stricter, not different, for the sizes that exist). The store gives unique `seq` (= place) anyway. M4 (`>=` to `>`) reddens the engine test.
- C2 clean. `proposalsProvider` watches token (after return), calendar, decisions, candidates, and `subscriptionInfoProvider.select(isPro)` after the signed-out return, unconditionally. Purchase and lapse: `onStateChanged` invalidates `subscriptionInfoProvider`, `select` stops a no-change rebuild (Home cost: no extra rebuild without an isPro change). Sign-out: `proposalsProvider` returns empty on `<anon>`; `stoppedProposalsProvider` has no token watch but `proposalDecisionsProvider` returns `[]` while owner != token, so empty in every window. Account switch: `_onUserChanged` re-fires the hook (F1 for the missing test). Midnight and first cloud read: decisions state is a new list on each change, both providers rebuild. Nothing is read before the box is open that other watchers do not read. M7 (watch to read) reddens.
- C3 clean with F2, F6, F7c. Local PRO: `onPro` runs synchronously (not a high-value key, pinned by the regex test and mutated), so `recorded` is the real answer; `onFree` opens the sheet synchronously (the downgrade hook is async, so `context` is mounted) and records nothing; a callback that throws is reported and `recorded` stays false; telemetry `subscription_gate_routed feature=weekly_check` on each exit. Home (limit 1) and the log (3) share one closure. PurchaseMode none and play_billing: the sheet is the same `PaywallSheet`, the new subtitle has no upgrade word (purchase_literal_inventory counts unchanged: paywall_sheet.dart 18). Debug null expiry = PRO (kDebugMode), release = free: same rule as every gate. A second tap while the sheet is open: modal, none. M1 and M9 redden.
- C4 clean with F3. Two taps: second re-reads the list and finds nothing (tested). A refused resume (flag off) shows no line and keeps the row (tested); in practice refusal needs signed out or another owner, when the list is empty anyway. The snackbar uses the screen's Scaffold messenger, synchronous after `decide`; `ref` is used only before any await. Stop from another phone: the pull replaces the state, the list appears. Unknown code: dropped in `decisionsOf` (proposal_decision_store.dart:180). Stop of `fixture` is session-only and debug-only.
- C5 clean. OFF: `proposalCandidatesProvider` and `stoppedProposalsProvider` are not created (test asserts `saw` false, mutation of the mount line would redden the source pin); the mount is `if (ProposalsFlag.enabled)`. Outside the flag: `weekly_check` in `allProFeatures` (no reader in lib/ or scripts/, one test), one paywall `case` reachable only with the string `Advice From Your Log`, and the `pro:` argument of `raisable` (only the flagged provider calls it). Nothing else differs from the base.
- C6 clean with F7. Words are true for what exists; "Back on. It comes up again when your log gives a reason." is true (a `resume` clears the hold; the card still needs its evidence); no rule exists yet, so no card is promised before the flip. Letterhead: "Advice From Your Log is a PRO feature" (`paywallLetterheadTitle`); subtitle has no price, no "upgrade". Copy centralisation gate is warn-only and the strings live in `ProposalCopy`.
- C7 see the mutant table. Tests are not clock- or zone-dependent (`setTestClockTo`, IST fixed, the font test first); the stub `proposalCandidatesProvider.overrideWith` is a seam, the rest is the real chain; no stub agrees with the code by construction in the lapse test, except that it writes `isPro=false` (F2).
- C8 clean except F4. sot_registry cites: every cite to subscription_service.dart (insert +1 at 135), app_constants.dart (+3 at 76) and paywall_sheet.dart (+1 at 10, +2 at 201) is shifted correctly (checked each against the hunks); flow-style cite `line: 51` is before the insert. New registry reader entry for `stoppedProposalsProvider` is true. Docs of the diff, line by line: athlete-state.md, business-rules.md, subscription.md, functionality-flow.md (PROF-24), naming_conventions.md, ship_dark_pending_review.yaml (three mount lines: Home, log twice: true), profile CLAUDE.md, plan-review record: no false statement found other than the loose "ONE reader" (F4). `docs/plan-reviews/as3b2-pro-key.md` says `bpass: pending`, `review_rounds: 1` with `tier: ship_dark_build`: accepted by the gate.

### Mutants (each in the seat copy only, restored after; run on test/profile/proposal_pro_gate_test.dart unless noted)
| # | edit | result |
|---|---|---|
| M1 | proposal_cards.dart: the `if (kind != accepted || !needsWeeklyCheck(code)) {` replaced by `if (true) {` (no gate) | red: 1 (the lapse test) |
| M2 | proposal_catalogue.dart `raisable`: drop `availableTo(...) &&` | red: gate 2, proposal_decisions_behavioral 1; proposal_engine_test green (does not call raisable) |
| M3 | `needsWeeklyCheck`: r1 moved to the PRO group | red: gate 3, engine 1 |
| M4 | proposal_engine.dart `_lastPerCode`: `d.seq >= held.seq` to `>` | red: engine 1; gate test green |
| M5 | `stoppedProposals`: drop the catalogue-order sort (the second `..sort`, line 73) | red: engine 1, gate 1 |
| M6 | proposals_provider.dart `stoppedProposalsProvider`: drop `availableTo` filter | red: 1 |
| M7 | `proposalsProvider`: `ref.watch(subscriptionInfoProvider.select(...))` to `ref.read(...).isPro` | red: 1 |
| M8 | stopped_proposals.dart: delete `if (!recorded) return;` | red: 1 (refused-resume test) |
| M9 | proposal_cards.dart: `return recorded;` to `return true;` | red: 1; proposal_cards_test green |
| M10 | stopped_proposals.dart: delete `excludeSemantics: true,` | SURVIVED: 11 of 11 green (F3) |
Each applied (single exact match asserted, new text counted). One extra: mutant 5 first tried with a pattern that matched twice and was refused by my script, then re-run with a unique span.
Also run once, unmutated: proposal_pro_gate_test.dart, 11 of 11 green. A probe test (not committed, removed from the seat copy) gave F2.

### Not done
- No full-suite run, no flutter analyze, no deno, no gate loop (not allowed in this seat; CI is green per the dispatch).
- `scripts/check_context_artifact_budget.dart` not run (no dart); docs grew by about 1.5 KB across five tracked docs, so the budget may need `--record` (CLAUDE.md section 5 row).
- No device or release-build check; PurchaseMode none / play_billing judged by reading and by the unchanged purchase-literal counts, not by pumping the sheet in those modes.
- Account-switch behaviour (F1) judged by reading only.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16). Dispositions are on each finding.

## Tuning entry
- **2026-12-22** - blast-radius platform - 7 findings; 0 false_alarm; tuning: none (all P3; the survivor of the mutation seat is F3).
