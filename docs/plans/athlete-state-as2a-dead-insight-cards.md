# AS2a: remove the two dead insight cards (OI-304)

Part of AS2 of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`. Status: v3 (converged in review round 2, its P3 notes folded).

## Goal

Delete `InsightCard` and `DeepAnalysisCard`, which no screen builds, together with the code only they use, and correct every live document that names them. Founder decision 28 (2026-12-19): "Yes, you can delete the two dead insight cards." No screen, text or number changes for the user.

## Why AS2 is cut in three (CLAUDE.md §4.12.1)

AS2 of the design holds a deletion, a screen and a Home card. They share no code, so each is its own landing: **AS2a** this one, which alone meets design criterion 13; **AS2b** the service, the provider, the Captain's Log screen and its Reports row, the flag `enable_captains_log`, and the device half of OI-299; **AS2c** the Home card, behind the same flag. The design's order line keeps AS2 as one step; its §5 AS2 gains one line that names the three landings. Execution: inline, one worktree each.

## Facts (read at `4775b4a5e`)

- F1. `InsightCard(` and `DeepAnalysisCard(` occur in `lib/` and `test/` only as their own constructors (`insight_card.dart:25`, `deep_analysis_card.dart:24`). The live widgets with similar names are `AiInsightCard` (Home) and `CoachDeepAnalysisCard` (coach welcome view); neither is touched.
- F2. `topInsightProvider` (`insight_card.dart:13`) is read only inside `InsightCard`.
- F3. `AiCoachRepository.getTopInsight` (`:202`) is called only by that provider, and `CoachMemoryService.getTopInsight` (`:195`) only by the repository. No test calls either.
- F4. After F3's methods go, `pattern_detector.dart` is an unused import in both files.
- F5. `PatternDetector.analyze()` keeps two callers: `AiSnapshotBuilder._getCoachNotices` (`:1069`, the call at `:1071`, drops `low`) and the developer panel (`dev_panel_screen.dart:196`, a debug print of `coachNotice` after a simulation).
- F5a. `CoachingInsight.userMessage` loses its last reader in `lib/` (`insight_card.dart:84`, `deep_analysis_card.dart:48`). It stays: the parity tests of the server's push words read it (`server_plateau_scan_parity_test.dart`, `streak_risk_parity_test.dart`), and removing the words of 13 detectors is not this deletion.
- F6. Live citations: `purchase_literal_inventory_test.dart:55`; `signed_out_provider_rebuild_behavioral_test.dart:147`; the comment in `auth_invalidation_contract_test.dart:51`; `docs/sot_registry.yaml:10555` (a flag-check reader) and `:13498` (the ONE reader of `bodyweight_trend_nudge`); the comment in `ai_coach_repository.dart:20`; two comments in `pattern_detector.dart` (`:28`, `:36`) that say "shown on the dashboard insight card"; `lib/features/ai_coach/CLAUDE.md:43`; `docs/architecture/ai-coach-detail.md:45`.

## Changes

1. Delete the two widget files.
2. Delete both `getTopInsight` methods and the two imports they leave unused.
3. `docs/sot_registry.yaml`: remove the flag-check reader; the reader of `bodyweight_trend_nudge` becomes `_getCoachNotices` in `ai_snapshot_builder.dart`, with the note that it drops `low`, so the nudge reaches neither the user nor the coach today. The comment on `userMessage` says that no screen shows it and which tests read it.
4. The two test tables lose their row; the comment in the third names no deleted file.
5. The comments and both documents of F6 say what is true after the deletion and name neither a deleted file nor a deleted class or method.
6. Close and archive OI-304; OI-705's "Blocked on" names AS2b and AS2c instead of OI-304. Historical records (`docs/plans`, `docs/plan-reviews`, `docs/diagnoses`, `docs/audit`, `docs/reviews`, `docs/superpowers`) stay as written (design criterion 13).
7. The design's §5 AS2 gains one line that names the landings (five since AS2b's own plan review cut that step).

`PatternDetector` and its nudge stay: the coach reads the detector. Whether the nudge itself should reach the user is not decided here; the Captain's Log screen (AS2b) shows the weight trend from `weightTrend`, not from this nudge.

## Tests

- T1. New `test/contracts/dead_insight_cards_removed_test.dart`: neither file exists; and no text file under `lib/` (its `CLAUDE.md` files included), `test/` (this test excepted), `integration_test/`, `supabase/`, `scripts/`, `docs/architecture/`, nor `docs/sot_registry.yaml`, `docs/naming_conventions.md` or the root `CLAUDE.md` matches
  `(?<![A-Za-z0-9_])(insight_card\.dart|deep_analysis_card\.dart|InsightCard|DeepAnalysisCard|topInsightProvider|getTopInsight)(?![A-Za-z0-9_])`.
  The left boundary is what lets the live `ai_insight_card.dart`, `coach_deep_analysis_card.dart`, `AiInsightCard` and `CoachDeepAnalysisCard` through (a plain substring would match them). The matcher has its own cases: each of the six names planted is seen, each of the four live names is not. A file that is not UTF-8 is skipped; each folder has its own least number of files read, so a wrong path or an empty walk cannot pass. It reads only; no process is started.
- T2. The two inventory tests with their rows removed: each fails if a row stays for a file that is gone.
- T3. `bodyweight_trend_nudge_test.dart` and the coach snapshot tests, unchanged and green.
- Mutants: restore each widget file; put a citation back in the registry; drop the left boundary (the live names then match); drop one name from the pattern; point one folder at an empty one.
- Gates beside the usual loop: `check_context_artifact_budget.dart` and `check_nested_claude_md_content.dart` for the `CLAUDE.md` edit.

## Tier, flag, rollback

Blast radius `account` (the coach repository); two plan-review rounds and a code review. No kill switch: nothing reachable changes. Rollback is a revert.

## Acceptance

Given the landing is merged, when a full-path search for the two file names runs over the places of T1, then it finds nothing; the analyzer reports no unused import; Home and the coach tab build as before (their existing widget tests).

## Review log

**Round 1 (2026-12-21, one context-blind seat, `as2a/review_r1.md`).** `needs-changes`, no P0, no P1; every fact confirmed. P2: the matcher needs an exact boundary rule (T1 now states it). P3: class names in the scan, all of `supabase/`, `docs/plan-reviews` among the historical records, the documents name no deleted thing, owners of the flag and of OI-299, one line number: all folded.

**Round 2 (2026-12-21, one fresh seat on v2, `as2a/review_r2.md`).** `converged`, no P0 to P2: every fact and every round 1 answer confirmed, T1's pattern run over the tree hits exactly the places the plan changes. Three P3 folded into v3 (the design line as change 7, OI-705's wording, a least count per folder); the fourth (comments that describe the cards without naming them) is met by change 5 and read in the code review.

**Code review (2026-12-21, one seat on `da6078a1e`, `docs/reviews/da6078a1e-review.md`).** No P0, no P1. One P2: nine live places still described the streak warning as a "coach card", though only the deleted card ever drew it; they say "coach notice" now (one is a comment in `supabase/functions/_shared/streak_risk.ts`, which makes the branch platform tier). The test reads files that are not clean UTF-8, matches file names, and has floors near the real counts.
