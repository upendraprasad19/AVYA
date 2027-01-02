---
reviewed_at: 2026-12-24T11:45:00+05:30
staged_against: 4067ed195 (parent 4067ed195^; PR 632, head a66e27d2d)
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, unawaited_no_error_sink, secrets_in_tree, function_exception_swallow]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), every finding terminal
---

# Code Review: AS6a, the coach reads the Captain's Log (dark), commit 4067ed195

Counts: P0 0, P1 0, P2 1, P3 6. Tests I ran in my own copy (the commit extracted with `git archive` into `scratchpad/as6a/seat_cr`): `coach_captains_log_behavioral_test.dart` 12 green (31 s with compile), `captains_log_prompt_test.ts` 5 green, `coach_one_rule_registry_test.dart` 32 green, `server_text_snapshot_paths_test.dart` 20 green, `athlete_state_registry_test.dart` 42 green, `snapshot_contract_consolidated_test.dart` 16 green. No finding in the code paths of C1, C3, C4, C6; one test gap in C2/C7; the rest is text.

## Finding 1 — P2 — guard_without_its_mirror (the re-send's re-read is not pinned)
- **file:line:** test/contracts/coach_captains_log_behavioral_test.dart:424-431 (against lib/features/ai_coach/providers/ai_coach_provider.dart:1323-1325)
- **claim:** The plan, the record ("While building") and the registry's class_constraint 3 say the re-send reads the block again because another account can settle while the session is refreshed, but the only re-send test makes both calls carry the same fixture block, so a re-send that reuses the first send's block passes it. Mutant 1 (below) did exactly that and all 12 tests stayed green; no test changes the log, the token or the restore marker between the two sends.
- **verification:** in a copy, replace the retry's `coachLogForTurn(ref)` with a value kept from the first send (`_cachedBlockM1 = coachLogForTurn(ref)` at :1213, `_cachedBlockM1` at :1325); run the test file: `+12: All tests passed!`. The test needs `log`/token/marker to change inside `refreshSessionOverride` and the second call to be bare (or the other user's).
- **suggested-fix:** in the re-send test set `refreshSessionOverride = () async { debugSetRestoreSettledUserIdForTest(null); }` (or switch `log`) and expect the second call to equal its `bare`.
- **status:** fixed. New test "the re-send reads again: what may no longer be told is not sent": the restore marker goes while the session is refreshed, and the second request is bare. The seat's mutant (the first block used again) is red.

## Finding 2 — P3 — writer_reader_drift (what "the restore has settled" covers)
- **file:line:** lib/features/ai_coach/services/coach_log_for_turn.dart:22-25 and :31; plan D2; lib/features/ai_coach/CLAUDE.md row `coach_captains_log`
- **claim:** The comment and the plan say the check keeps "half a history" out ("the user's own logs are not back yet"). `restoreSettledForCurrentUser` (sync_service.dart:2503-2507) is true when the restore ended with no failure among `kStreakCriticalRestoreOpTypes` (sync_restore_failure_collector.dart:32-44): plan, workout logs, schedule, progress, profile, freezes. Nutrition (`restore_nutrition_logs`, nutrition_slot_section.dart:393) and weights are not in that set, so a failed food restore leaves the marker set and the burn and usual-foods entries are built from the food that arrived. The screen has no such gate either, so coach and screen still agree; it is the stated reason that is too strong.
- **verification:** `grep -n "restore_" lib/core/services/sync/sync_restore_failure_collector.dart` (8 op types, none nutrition or health); `grep -n "restore_nutrition_logs" lib/core/services/sync/nutrition_slot_section.dart`.
- **suggested-fix:** say "the workout and profile restore settled" in the comment, plan and CLAUDE.md row, or leave it and drop "half a history says nothing".
- **status:** fixed. The comment and the plan now say what has settled (plan, workouts, profile) and that food and weight may still be coming, as on the log's own screen.

## Finding 3 — P3 — docs (wrong OI number)
- **file:line:** docs/plans/athlete-state-as6a-coach-reads-log.md:3 and :44; test/contracts/coach_captains_log_behavioral_test.dart:1
- **claim:** All three name AS6a as OI-707. OI-707 on the board is "Captain's Log AS5: Train screen adds a flat 2.5 kg..." (open_issues.md `## OI-707`); AS6a's own entry is the `**AS6a**` bullet under OI-299 (open_issues.md, the line this commit adds), and the brief and the design name OI-299.
- **verification:** `git show 4067ed195:docs/audit/open_issues.md | grep -n "^## OI-707\|^## OI-299"`; `grep -n "OI-707" docs/plans/athlete-state-as6a-coach-reads-log.md test/contracts/coach_captains_log_behavioral_test.dart`.
- **suggested-fix:** OI-299 in the three places.
- **status:** fixed. OI-299 in the plan, the test and the plan of AS6b-1.

## Finding 4 — P3 — writer_reader_drift (the chip is not "the words the user reads")
- **file:line:** lib/features/profile/services/coach_block.dart:30 (`_sentencesOf`) against lib/features/profile/widgets/captains_log/captains_log_entry_card.dart:28, 84-93
- **claim:** The card draws title, lines, detail and the chip (`text.chip`: "strong"/"good"/"rough" pattern label from `_chip`, captains_log_text.dart); the block carries lines and detail only. For daily burn the detail already says "rough" (`burnEarly`, `burnWide`), but for training days, lift progress and usual foods the strength label the user sees is lost, so the coach cannot hedge a "good" pattern differently from a "strong" one. The plan's "What exists" lists the chip among the words and its one sentence says "in the very words the user reads there".
- **verification:** `grep -n "chip" lib/features/profile/services/captains_log_text.dart lib/features/profile/services/coach_block.dart`.
- **suggested-fix:** either send the chip as a last sentence, or say in D1 and the naming row that the chip is left out on purpose (it is a confidence label the text of D3 does not use).
- **status:** accepted, written down. The plan's D1 says that the chip is not sent, and why.

## Finding 5 — P3 — blast_radius_mismatch / docs (snapshot_contract writer_line hints all stale)
- **file:line:** docs/snapshot_contract.yaml:68 ff. (56 `writer_line:` values); header :32-38
- **claim:** The header says the values were recomputed on 2026-12-20 and "re-derive, never shift by hand". The commit adds 3 import lines to ai_snapshot_builder.dart and 23 lines of `withCaptainsLog` at :507, so every hint is now off by 3, or by 29 after :507; at the parent commit all 56 sat within 2 lines of their key. The hint is not gated (the file says so), but the statement of when they were recomputed is now false.
- **verification:** for each `writer_line: N` under `key: K`, `sed -n "$((N-2)),$((N+2))p" lib/features/ai_coach/services/ai_snapshot_builder.dart | grep "'K'"`: 0 of 56 hit at 4067ed195, 56 of 56 at the parent (my script, same window ±2).
- **suggested-fix:** re-derive the 56 values, or change the header to a date after this commit.
- **status:** fixed. All 56 hints derived again from the file (4 or 38 lines), the date in the header with them.

## Finding 6 — P3 — docs (plan-review record counts)
- **file:line:** docs/plan-reviews/as6-coach-reads-log.md:5-8, :14-17
- **claim:** The frontmatter says `review_rounds: 3`, `verdict: converged`; the body describes Round 1 (two seats, v1) and Round 2 (one seat, v2): two rounds, three seats. Round 2 ended `needs-changes` (0 P0, 0 P1, 5 P2, 7 P3) and v3, v4 were not reviewed by a seat again ("While building" is the author's). The gate only needs `review_rounds >= 2`, so it passes; the number and "converged" are the author's claim and do not match the text under them.
- **verification:** `sed -n 1,17p docs/plan-reviews/as6-coach-reads-log.md`.
- **suggested-fix:** `review_rounds: 2` (three seats) or add the third round; say in one line that v3 and v4 changed text and pins only.
- **status:** fixed. `review_rounds: 2`, and a sentence on v3 and v4.

## Finding 7 — P3 — contradiction with the anti-fabrication rule (D3 text)
- **file:line:** supabase/functions/_shared/captains_log_prompt.ts:32 against supabase/functions/_shared/ai_proxy_prompt_parts.ts:60-69
- **claim:** The addendum says an entry "is data that supports a claim about their pattern, as the anti-fabrication rule above asks". The rule above names the keys that may support a claim about behaviour as a closed list ("today_workout", "yesterday_workout", "this_week_workouts", "coach_notices", "nutrition_trend_7d", "meals_today"); `captains_log` is not in it. A model that reads the list literally may refuse a pattern claim from `captains_log` (the opposite of the text's purpose); one that does not is told the rule already allows it. No test pins either reading and the order check in `chat_suffix_test.ts` only proves the text stands after the rule.
- **verification:** `sed -n 58,71p supabase/functions/_shared/ai_proxy_prompt_parts.ts`.
- **suggested-fix:** word it "the same as the keys the rule above lists: it counts as data that supports a claim", or add the key to the rule's list behind the same switch (that changes the byte-identical OFF prompt, so prefer the first).
- **status:** fixed. The text now says that an entry counts like the keys the rule above lists; the same in the text of the open suggestion.

## Checked, no finding
- **C1** order and kinds (`coach_block.dart:19-24`) equal D1, the fixture and the screen's order of titles; only `known` (`:31`); detail follows the lines, as `captains_log_entry_card.dart` draws it. Titles are drawn raw on the card (no case change). The weight direction, logging days, protein, sleep and steps are not sent; mutant 8 (usual sleep added) goes red.
- **C2** every condition of D2 is in `_forTurn`-equivalent `coachLogForTurn` (flag, owner non-null, token equals owner, restore marker, `ref.read`, try/catch, one report). In the send the block is read in the argument list after `enrichContextForQuery` (both synchronous; `flushBeforeCoachTurn` is awaited before `buildAiContext`), in the re-send after `refreshSession`, again with no await between `buildAiContext`, enrich and the block. `captainsLogProvider` is `Provider.autoDispose` read with `ref.read` from the notifier: it is built (cold) per message unless a screen watches it; `captainsLogOf` catches per entry, so a provider-level throw is rare and is reported once per run (`_reported` is a bool for the whole run, not per user; fine). A sign-out leaves `authUserIdTokenProvider` `'<anon>'`, so no block. Cost: a synchronous read on the UI isolate every message while both flags are on (plan: 120-220 ms debug); not a defect, but it is on the send path.
- **C3** `snapshotFits` is `_sanitizedLength(json.encode(snapshot)) <= 9500`, the measure `_compactContext` uses (`ai_service.dart:227-229`), and the server's is `sanitizeJsonForPrompt(snapshot_json).length > 10000` (`ai_proxy_input_limits.ts:52`): Dart's `json.encode` and JS `JSON.stringify` escape the same characters except U+2028/2029/0085, which the app adds +5 for; a Dart double like `1.0` is longer than the server's `1`, the safe direction. Each entry is tried against the whole context, so a context already over 9,500 gets none (test `added(9900)`), a later smaller entry can still fit after a skipped one (mutant 5, break instead of continue, red). `_compactContext` trims only above 9,500, and the block is added only while at or under it, so nothing is trimmed on its account; nothing runs between `withCaptainsLog` and `chat()` that adds a key (`_chatBounded`, `chat` at ai_service.dart:389-396).
- **C4** `withCaptainsLog` is called at two sites only (grep), both in the chat send. `buildAiContext` callers: the chat (:1210, :1322), the photo turn (:847, no key, tested), the daily push (sync_service.dart:1674, tested), `getContextualPrompts` (ai_coach_repository.dart:207); none gets the key. `weekly-report` and `ai-media-proxy` do not import the file (Deno test).
- **C5** `captainsLogAddendumFor(snapshot_json)` is called once, after the recent-actions text and after the snapshot and the anti-fabrication rule are in the prompt, before the size log line; the snapshot stays inside `fenceAsData`; a key of a wrong shape yields "" for null, string, array, empty object, non-array values and an empty array, and the static text for an object with any non-empty array value (harmless: the text is static); the switch is exactly "true". Without the key the added string is "", so the prompt is byte for byte the old one. D3 against the manual: the manual's NEVER list ("Ask the user data the app already knows") agrees with "use it before you ask"; the manual names `profile.tdee` nowhere; `server_text_snapshot_paths_test` (20 green) resolves `snapshot.captains_log`, `profile.tdee`, `personal_records`, `exercise_history`, `daily_targets`. The one tension is finding 7.
- **C6** With `enable_coach_athlete_state` OFF, `CoachAthleteStateFlag.enabled` reads `configBox` (and `CaptainsLogFlag.enabled` only if that is ON) and returns null before any provider or SyncService read; `withCaptainsLog(context, null)` returns the same map without an encode (test `same(context)`). With `enable_captains_log` OFF the provider is never created (`built == 0` in the test). Nothing is sent that was not.
- **C7** see the mutants and the seat notes. `captains_log_fixture.dart` takes the real IST day (`todayKey`), so the "from stored logs" test could straddle midnight IST between building the rows and the provider read: a few ms window, not a finding.
- **C8** statements checked and true: functions CLAUDE.md "names three titles"; ai_coach CLAUDE.md row; naming rows (`kCoachLogKinds`, not in `trimKeepKeys`); COACH-23; SECRET_INVENTORY; ship-dark row; coach-one-rule row (registry test green); athlete-state.md "no server code computes any of the three facts"; the registry's `line_range` shifts for `ai_snapshot_builder.dart`, `ai_coach_provider.dart` (`1020-1435` = +2 imports +4 lines) and `ai-proxy/index.ts` (`593-603`). False or off: findings 3, 5, 6 (and the writer-line hints inside finding 5). The `ai_coach_provider.dart` entries `199-365` and `282-297` were not moved, but were 3 lines off at the parent already (class at :202), so not this commit's.

## Mutants (mine, 8, each applied to my copy of the commit and the test file run once; restored after, `cmp` equal)
1. ai_coach_provider.dart re-send uses the block of the first send (`_cachedBlockM1`): **green (12 pass)** — finding 1.
2. coach_log_for_turn.dart: delete the `restoreSettledForCurrentUser` line: red (+11 -1).
3. coach_log_for_turn.dart: `if (owner == null) return null;` (drop the token-equals-owner guard): red (+11 -1).
4. ai_service.dart `snapshotFits`: plain `json.encode(snapshot).length <= 9500` (no separator weight): red (+11 -1).
5. ai_snapshot_builder.dart `withCaptainsLog`: `continue` to `break`: red (+11 -1).
6. ai_service.dart `snapshotFits`: `<=` to `<`: red (+10 -2).
7. coach_block.dart: drop the detail (`[...text.lines]`): red (+7 -5).
8. coach_block.dart: add `usualSleep` to `kCoachLogKinds`: red (+7 -5).

## Seat notes
Result lines:
- C1: no finding in the code; the chip is not sent (finding 4, P3).
- C2: no code finding; the re-send's re-read is unpinned (finding 1, P2); the restore marker covers less than the comment says (finding 2, P3).
- C3: no finding; same measure as `_compactContext` and the server; mutants 4, 5, 6 red.
- C4: no finding; the key reaches only the two chat sends.
- C5: no code finding; one wording tension with the anti-fabrication rule (finding 7, P3).
- C6: no finding.
- C7: 8 mutants, 7 red, 1 green (mutant 1); tests not vacuous otherwise, no clock or order dependence beyond the midnight note; 31 s for the Dart file.
- C8: findings 3, 5, 6.

Not done:
- I did not run `signed_out_provider_rebuild_behavioral_test.dart`, `chat_suffix_test.ts` or `snapshot_contract` gates beyond the consolidated test (one command at a time; I picked the ones that read the new files). I read the diff of the first two instead.
- No Deno mutants (the limit is 8; all 8 went to the Dart path and finding 1). The Deno test's coverage of the switch and the shapes is read, not mutated.
- I did not measure the cold read time of `captainsLogProvider` (the plan's 120-220 ms is taken as stated).
- The plan's "941 characters for a full user" and the "6,800 to 8,200" measurements are not reproduced; the fixture block is 700 characters (two lifts).
- No analyze, no gates (`scripts/check_*.dart`), as the brief allows only the two test commands.

## Founder triage notes
Triage by the author under the founder's delegation: 6 fixed (1, 2, 3, 5, 6, 7), 1 accepted (4).

## Tuning entry
- **2026-12-24** - blast-radius platform - 7 findings (P2 1, P3 6); 0 false_alarm so far; tuning: none. The one P2 came from mutating the re-send path, which the author's 27 mutants did not include; add to guard_without_its_mirror: "a value re-read on a second attempt because the world may change in between needs a test that changes the world between the attempts, or a cache of the first read stays green".
