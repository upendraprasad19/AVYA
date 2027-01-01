---
reviewed_at: 2026-12-28T09:14:11+05:30
staged_against: 62f00f4bcd37899affbcf2641e4a53d9f2f1c8dc
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, blast_radius_mismatch, test_passes_for_wrong_reason, stale_docs]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal
---

# Code Review — 62f00f4bc (coach-own-weight, OI-781)

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** supabase/functions/_shared/tools/workout/logSet.ts:52-53, 14-15
- **claim:** The note fires on every refused single set with a weight and no reps, whatever the exercise. A real lift told without repetitions ("I did bench at 60 kg", "deadlifted 100 kg") reaches the same refusal, and the note now says "a weight alone is no set ... do not ask for sets or reps, log it with the log_weight tag". The conditional "if the user told you what they weigh themselves" is the only guard. If the model drops it, a lift is logged as body weight (harm a): the weight tag is a card that saves after a 5 s countdown unless SKIP (write_claim_prompt.ts WRITE_CLAIM_RULE), and the app takes 20..300 kg (ai_coach_provider.dart:2012-2014), so 60 or 100 kg passes. Harm (b) too: the lift is not asked for its reps. The note has no sentence for the opposite reading (a named lift: ask for its reps, no weight tag). The plan accepts the bench case ("Accepted") but only rests on the model reading the "if".
- **verification:** probe over weight x reps x duration x distance x sets (own test, removed): every call with weight > 0, sets 1, reps absent / 0 / null gets the note whatever exerciseId. Nothing reads exerciseId. Not testable without the model; the plan's live check is the only cover.
- **suggested-fix:** add one sentence to the note, e.g. "If they named a lift, it is a lift: ask for its repetitions and log no weight tag." and pin it in logSet_test.ts. Optionally also a line in logSet's description (no body weight through this tool) so the call does not happen.
- **status:** fixed: another design, the user's own words and their number decide; the set tool is as it was

## Finding 2 — P2 — test_passes_for_wrong_reason
- **file:line:** supabase/functions/_shared/tools/__tests__/logSet_test.ts:125-135
- **claim:** Eight breaks of `onlyAWeight` (plus two outside it), run on a copy against logSet_test.ts, plan_change_claim_test.ts, log_set_bounds_test.ts: B1 `v.sets === 1` to `v.sets <= 2` stays GREEN (only sets 1 and 3 are tested, never 2). B2 `given(v.weightKg)` to `v.weightKg >= 30` stays GREEN (only 75 and 0 tested; a 20 to 29 kg or 0.5 kg weight is not tested). B3 removing `!given(v.reps) &&` stays GREEN (only reps 0.5, a float, can reach the rule's floor with reps > 0; no test). B4 `message === REPS_TOO_LOW_MESSAGE` to `message.startsWith("Reps")` stays GREEN (equivalent while reps 61+ is "given"). B5 adding `!given(durationSeconds) && !given(distanceKm)` stays GREEN (only reps -1 with a duration differs). Red: B6 (`!== REPS_TOO_HIGH_MESSAGE`, 1 red), B7 (hint before message), B8 (wording changed, 2 red), B9 (invalidArgsDetails slice 3 to 1, tool-loop tests), B10 (nullAsAbsent removed, 1 red). The plan and diagnosis say "6 breaks, each red": true of those six, but boundary breaks the next edit would make are not among them. Also no test sends `reps: null` through nullAsAbsent into the note (the live path).
- **verification:** `python3 brk.py` applied each replacement once, ran the three files, restored. Greens: B1, B2, B3, B4 (equivalent), B5.
- **suggested-fix:** add: sets 2 with weight 75 (no note), weight 25 and 0.5 (note), `reps: null` via nullAsAbsent (note), reps 0.5 and reps -1 with a duration (decide and pin).
- **status:** fixed: that code is gone; 122 breaks of the new one, each red

## Finding 3 — P3 — writer_reader_drift
- **file:line:** supabase/functions/_shared/tools/workout/logSet.ts:15
- **claim:** The note names "the log_weight tag". The prompt names it `<ICBF_LOG>{"action":"log_weight","data":{"weight_kg":73.5}}</ICBF_LOG>` (write_claim_prompt.ts:144 and :189; present in every prompt that offers logSet: ai-proxy builds it through chatLeadParts, with or without DISABLE_WRITE_CLAIM_RULE and the meal switch; the photo chat ai-media-proxy offers no tools, so no logSet there; a free user has logSet, tier free, and the same prompt). The model has to map "log_weight tag" to that form. `isAppTag` (plan_change_claim.ts:83) accepts only a closed `<ICBF_LOG>` JSON with an action in APP_LOG_TAGS; a `<log_weight>` or `log_weight(75)` is not one. Nothing strips the word `log_weight` from a visible answer (withoutWrittenCalls and withoutDeadTags know only PLAN_TOOLS and ICBF_LOG tags), so such an answer would show code to the user (harm d, by the model's echo, not by the code). Not shown to occur; the live read after deploy is the check.
- **verification:** grep `log_weight` over supabase/functions (non-test): plan_change_claim.ts:77,112, write_claim_detector.ts:108, write_claim_prompt.ts:144,189, logSet.ts:15 only.
- **suggested-fix:** write the note in the prompt's own words: "log it with an <ICBF_LOG> tag, action log_weight, in your answer, as in your instructions".
- **status:** fixed: the note names the ICBF_LOG tag, as the prompt does

## Finding 4 — P3 — blast_radius_mismatch
- **file:line:** supabase/functions/_shared/tools/workout/logSet.ts:52
- **claim:** `onlyAWeight` does not say what the plan says ("not behind another refusal", "without repetitions, duration or distance"): reps -1 with weight 75, sets 1 gets the rule's reps floor AND the note, even with a duration or distance (probe: w=75 r=-1 d=60 k=5 s=1 has the note, 2 issues, the note in the second). The path is far-fetched (model sends negative reps) and harmless. A non-integer reps 0.5 has the floor but no note (dead `!given` branch). Also a re-send with reps 1 for a weight (a body weight as a set of 1 rep) is accepted, as before, and is not covered by the note.
- **verification:** probe matrix, 5 weights x 7 reps x 4 durations x 4 distances x 4 sets.
- **suggested-fix:** state it in the plan or tighten the condition to `v.reps == null || v.reps === 0`.
- **status:** fixed: that code is gone; one repetition of their own weight is covered

## Finding 5 — P3 — stale_docs
- **file:line:** docs/audit/open_issues.md (OI-781 "Blocked on: none", new "In the code since" line); docs/diagnoses/2026-12-28-body-weight-taken-for-a-set-b3c95e.md (status: fixed, sot_registry_entry, regression_test_planned); docs/plans/coach-own-weight.md §2-3
- **claim:** (1) OI-781 says `Blocked on: none` while its own new line says it goes live only with the next deploy and closes when live answers are read (a founder go): CLAUDE.md puts that in "Blocked on". (2) The diagnosis says `status: fixed` while its own text says the effect is not read live; the OI stays OPEN. (3) `sot_registry_entry: coach_write_claim_wording` does not list logSet.ts as a writer or either test as a behavioral test (docs/sot_registry.yaml ~24286-24330). (4) "The user never reads the note" is a hope, not a guard (Finding 3). (5) "Six breaks, each red" does not cover Finding 2's survivors. The line cites are right: logSet.ts:52 is the superRefine hint line, tool-loop.ts:630 is the `safeParse` of the schema. `regression_test_planned` is a string where the preamble shape has a list (validator not run here).
- **verification:** sed -n on each file at the cited lines; `git diff` shows no change to docs/sot_registry.yaml or docs/architecture/coach-one-rule.md.
- **suggested-fix:** "Blocked on: the founder's deploy go, then the live read"; `status: fixed_in_code` or note it; add logSet.ts and the tests to the registry entry; soften (4).
- **status:** fixed: OI-781, the register; a diagnosis says fixed when the code is (the live read closes the entry)

## Founder triage notes
Accepted by the author under the founder's delegation. A second look at 2b9d1dc56 converged (3 P3, answered). A third at 4b4b2de3d found 1 P2 and 4 P3; the P2 is fixed as the reviewer proposed, the P3 are answered in the plan-review record (docs/plan-reviews/coach-own-weight.md).

## Tuning entry
- **2026-12-28** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none (a new-hint review should always run a break on each boundary of the guard that selects the hint, and read what the same hint says to the opposite reading of the input).

## Seat notes
- D1: with weight > 0, sets 1, no duration and no distance above 0 and reps absent / 0 / null (after nullAsAbsent): note. Duration or distance above 0: no refusal at all (reps 0 is not given to the rule), so no note and none needed. Reps -1: note even with a duration (P3, F4). Reps 0.5: no note (floor but not selected). Weight 0 or 501 or -5: no note. Sets 2, 0, 1.5: none. Weight 0.5: note. All as the plan says apart from F4; the real gap is F1 (exercise not read).
- D2: the note rides `functionResponse.response.details[].message` only (tool-loop.ts:638-645). `toolCallsLog` stores name, status "invalid_args" and the model's args, not details; ai_coach_interactions.tool_calls gets that log (ai-proxy index.ts:1669-1687). No log line, no client field. The user sees it only if the model repeats it (F3). The details cap is 3 issues; the note is in the first for the normal case.
- D3: the ICBF block, with the weight line, is in every ai-proxy chat prompt (both headers; meal switch changes only the food line); ai-media-proxy offers no tools. A tag beside a card: hasLogTag/withLogsOf keep it (new test in plan_change_claim_test.ts passes). The word log_weight in prose and `<log_weight>` are not stripped (F3). App takes 20..300 kg.
- D4: log_set_bounds.ts and the Dart sentence unchanged (diff does not touch them); the fixture has no reps 0 / weight > 0 / sets 1 case in toolCases, so log_set_bounds_test.ts neither needs nor sees the note; all 130 tests of the three files pass at HEAD. Dart parity tests read the fixture and the app's sentence, not logSet.ts: not affected. coach-one-rule.md `tool:logSet` row stays "pinned": true.
- D5: ran 10 breaks (B1-B10). Green: B1 sets<=2, B2 weight floor, B3 reps guard removed, B4 startsWith("Reps") (equivalent), B5 duration guard (effect only for negative reps). Red: B6, B7, B8, B9, B10. See F2.
- D6: see F5. Cites in the diagnosis are right. The record `docs/plan-reviews/coach-own-weight.md` is `review_rounds: 0`, `verdict: pending`, as it should be before reviews.
- Verdict: no P0/P1; F1 and F2 are P2 to fold before the merge; F3-F5 are P3.

## Not done
- No live model: whether Flash Lite follows or over-reads the note (F1, F3) is unread.
- `scripts/validate_diagnose_doc.dart`, the Dart parity tests, `deno check` of the whole tree and the sweeps were not run (not on the allowed list).
- Break B6 first run failed type-check and was re-run with another body; Deno runs used: 17 of 20.
