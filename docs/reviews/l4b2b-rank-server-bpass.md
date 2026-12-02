---
reviewed_at: 2026-12-02T23:20:00+05:30
staged_against: 94da1126 (seats A and B, PR #400, CI green); 23dd1eac (fix-round seat C); seat C folds in 87170ed9
blast_radius: platform
reviewer: claude-sonnet-via-skill (three fresh seats; context-blind; mutations restored byte for byte)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input]
findings_count: 10
verdict: accepted
verdict_note: no P0 or P1 in any seat; every behaviour finding is fixed with a test and a red mutant except A2, an equivalent mutant stated in the diagnose; the rest are stated in the diagnose; the founder was not asked to triage (standing authorisation for this programme)
---

# Code Review (B-pass) - OI-538 Landing 4b-ii-b, PR #400

Three fresh seats reviewed this landing:
- **Seat A** reviewed the tool (`getPromotionStatus`), `rank_gates.ts`, `streak_fresh_read.ts`, the cron wrapper and the tests and fakes.
- **Seat B** reviewed the manual's generated rank text, the parity pairs and goldens, the congrats copy, the docs and the registry.
- **Seat C** (fix round, on `23dd1eac`) reviewed only what the A/B fixes changed.

No seat found:
- a rank number or time the coach is told that the app would not give;
- a change to any cron promotion decision;
- a served manual that throws at import;
- an OFF variant that is not byte-identical.

## Seat A (tool, modules, cron wrapper)

### A1 - P2 - guard_without_its_mirror
- **file:line:** `supabase/functions/_shared/tools/progress/getPromotionStatus.ts`, the all-time `workout_logs` read.
- **claim:** the soft log read had no deadline, so a hung read held the tool past its 4,000 ms budget.
- **status:** fixed in `23dd1eac`. `LOGS_DEADLINE_MS` 3000 through `withDeadline`; the "a log read that never resolves" test covers it. Its mutant is red, and red by assertion since seat C F2.

### A2 - P2 - guard_without_its_mirror
- **file:line:** same file, `completionS.status === "fulfilled" ? ... : null`.
- **claim:** a rejected completion branch read as `null`, and `null` judges the completion gate open.
- **status:** fixed in `23dd1eac`: a rejection now maps to `"unavailable"`. The mutant that maps it back to `null` SURVIVES as an equivalent. `loadCompletionInputs`, `loadBounds` and `loadScheduleRequests` catch every throw, so the branch cannot reject today. Seat C looked for any input or fake that makes it reject and found none. The mapping is defensive, and the test pins the observable outcome (a throwing bounds rpc reads unavailable).

### A3 - P3 - guard_without_its_mirror
- **file:line:** `supabase/functions/evaluate-rank-promotions/index.ts` `freshStreaks` filter.
- **claim:** `streak < 7` let a NaN or undefined streak through to the freshness read.
- **status:** fixed in `23dd1eac` with `!(streak >= MIN_STREAK_GATE)` and a NaN / undefined test; the mutant is red. No decision changes: such a streak fails every streak gate either way, and the caller coerces non-numbers to 0 (seat C Q3).

### A4 - P3 - writer_reader_drift
- **file:line:** `supabase/functions/_shared/rank_gates.ts`, `!= null` on gate fields.
- **claim:** an `undefined` gate field counts as unset.
- **status:** stated in the diagnose. This equals Dart's null, and GATES holds no undefined.

## Seat B (manual text, parity, copy, docs)

### B1 - P2 - writer_reader_drift
- **file:line:** `supabase/functions/_shared/captain_manual.ts` `rankLadderManual` (the gap sentence) and `rankQuestionsManual` step (4).
- **claim:** the gap sentence said the gap "blocks MCPO while it lasts". The app's walk stops at the first rung that fails (`RankService._qualifiedRankCode`, `rank_engine.ts highestQualified`), so the gap blocks MCPO and every rung above it. Step (4) promised a promotion at the next check whenever `other_gates_open` is empty.
- **status:** fixed in `23dd1eac` and widened by seat C F1 in `87170ed9`. Literal pins and the ON golden are re-captured. The mutants are red. The app-side `other_gates_open` behaviour is stated in the diagnose.

### B2 - P3 - missing_input
- **file:line:** `rankQuestionsManual` step (1).
- **claim:** the step did not say what both keys being null with a non-Capt code means.
- **status:** fixed. It now reads as (0), unknown. There is a literal pin and its mutant is red.

### B3 - P3 - blast_radius_mismatch
- **file:line:** `captain_manual.ts` `rankGateWords`.
- **claim:** it throws on an unknown gate key at import.
- **status:** stated in the diagnose. The throw is deliberate (a new gate needs words before the manual builds). `captain_manual_rank_test.ts` and the real-GATES tests run on CI before any deploy.

**Process note:** seat B ran a read-only `deno run` dump script that was outside its allowed command list. The script wrote nothing; it is recorded here, and seat C's brief forbids it.

## Seat C (fix round 23dd1eac)

### C1 - P2 - writer_reader_drift
- **file:line:** `captain_manual.ts` step (4).
- **claim:** the fixed step named the gap as the only held-rung check. The walk re-checks every held rung's gates on today's values, so an SD1 streak under 7 for a user at SubLt, PO/CPO deployments or MCPO completion also block, and `other_gates_open` shows none of them.
- **status:** fixed. Step (4) now says the check re-runs every held rung (streak, deployments, completion, gap), that `other_gates_open` does not show those, and to name the lapsed one. The author verified this against `rank_engine.ts:43-55` and `rank_service.dart:590-602`. There is a pin (and a negative pin on the old promise), and the mutant c1 is red.

### C2 - P2 - guard_without_its_mirror
- **file:line:** `getPromotionStatus_test.ts`, the log-deadline test.
- **claim:** with the deadline removed, the test hung instead of failing an assertion.
- **status:** fixed. The test now races the call against a 2,000 ms guard, and mutant c2 is red by assertion.

### C3 - P3 - wording
- **file:line:** `evaluate-rank-promotions/index.ts` filter comment.
- **claim:** the comment said "as before", but the old filter asked NaN and undefined.
- **status:** the comment is corrected.

The fold of seat C's findings is wording plus one test. The author checked each claim against the code and the mutants. No fourth seat was dispatched.

## Founder triage notes
Not asked (standing authorisation for the coach parity programme).

## Tuning entry
- **2026-12-02** - blast-radius platform - 10 findings; 0 false_alarm; tuning: when a fix narrows a promise in a manual ("blocked unless X"), list EVERY input of the rule the promise depends on, not the one the finding named: seat B named the gap, the fix said gap-only, and seat C found the same false promise for streak, deployments and completion on held rungs. A deadline test must race the call, or its mutant shows as a hang instead of red.
