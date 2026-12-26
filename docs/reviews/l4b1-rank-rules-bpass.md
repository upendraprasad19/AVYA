---
reviewed_at: 2026-12-02T15:27:00+05:30
staged_against: c288aa84 (three-dot diff origin/main...c288aa84, PR #392 CI green on that head, sweeps ran)
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only, mutations restored)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 10
verdict: accepted
verdict_note: no P0 or P1; every finding fixed in the fix commit with a test and a red mutant where the finding is behaviour; the founder was not asked to triage (standing authorisation for this programme)
---

# Code Review (B-pass) - OI-538 Landing 4b-i, PR #392

**Seat A** reviewed the server half: `evaluate-rank-promotions`, `_shared/rank_engine.ts`, the completion and streak ports, `future-prediction`'s adherence, the ceremony text and the fixtures.

**Seat B** reviewed the app half: `rank_rules.dart`, `rank_service.dart`, the display readers, the sim, the cross-side contracts and the registry.

Both seats ran read-only, with one mutation at a time and each file restored. Seat A ran 83 Deno tests and 6 mutations (2 survived). Seat B ran 45 Dart tests and 3 mutations (1 survived).

Neither seat found a path where the cron promotes someone the app would not, other than the stated `created_at` case and the padded stamp (A2).

## Seat A (server)

### A1 - P2 - writer_reader_drift (inserted lines)
- **file:line:** docs/sot_registry.yaml, three `evaluate-rank-promotions/index.ts` cites (333-346, 383-404, 253-253) and `rank_engine.ts` `isFloorRank` 112-119
- **claim:** These cites were not moved through the diff, which inserted about 160 lines above them.
- **status:** fixed. Every structured cite of every diffed file was mapped through `git diff -U0` hunks by script: 22 stale, all re-cited and checked against their method anchors. One of them, the streak gate input, already pointed at `_humanGateText` on `main`; it now points at `rankEvaluationInputs`. After the fix round's own edits, the same map moved 21 more.

### A2 - P3 - guard_without_its_mirror
- **file:line:** supabase/functions/_shared/rank_engine.ts `parseStampMs`
- **claim:** `.trim()` lets a padded stamp count weeks on the server. Dart `tryParse` reads it as null, so the app treats it as absent and writes nothing (the server is the louder side).
- **status:** fixed. The trim is removed, and the weeks fixture has a padded case that both suites run. Mutant: trim restored, red.

### A3 - P2 - guard_without_its_mirror (survivor)
- **file:line:** evaluate-rank-promotions/index.ts `freshStreaks`, `p.last >= floorKey`
- **claim:** Deleting the clamp filter kept all 24 tests green. A user past 56 days could widen the read for the whole chunk.
- **status:** fixed. New test: a user at TODAY-57 and another at TODAY-1. Every request reads from `2031-06-14`, and the old user is never asked. Mutant: the filter deleted, red.

### A4 - P3 - fallback-masks-the-mutant (survivor)
- **file:line:** `freshStreaks`, `if (vetoes.failedUsers.has(...)) continue;`
- **claim:** Removing the line changes no test.
- **status:** fixed by removal. It is an equivalent mutant: a failed read leaves no status, so `completedInCloud` is false, and `streakIsCurrent` refuses a stale last row. A comment records why. The failure still counts in `vetoFailed` and the run status.

### A5 - P3 - dry-run wording
- **file:line:** the handler's dry-run counters
- **claim:** A new user whose only insert is the SD2 floor row was counted as a would-be promotion.
- **status:** fixed. Only announced rows count now. There is a new test, and the existing dry-run test expects `{ SD1: 3 }`. Mutant: the filter removed, red (2 tests).

## Seat B (app)

### B1 - P2 - missing_input (liveness)
- **file:line:** lib/features/auth/screens/splash_screen.dart:271 with rank_service.dart `evaluateAndPromote`
- **claim:** The splash's catch-up evaluation runs before the restore. On a fresh device it is always skipped (`restore_unsettled_no_last_workout`), and nothing re-runs it until the next workout completion. A brand-new account's SD2 floor write is delayed the same way. It is safe (never a wrong promotion), but nothing stated it.
- **status:** fixed. `DayRolloverObserver` fires `evaluateAndPromote` unawaited after the post-restore heal's tick, which covers the background and CONTINUE paths. It also fires after each rollover, and the foreground restore runs a rollover after it settles. Behavioral test for the heal site, and a pin for the rollover site. Mutants: either call removed, red.

### B2 - P2 - writer_reader_drift (inserted lines)
- **file:line:** docs/sot_registry.yaml, `user_repository.dart` and `rank_service.dart` cites
- **claim:** Eight `user_repository.dart` ranges and five `rank_service.dart` ranges were not shifted.
- **status:** fixed, in the same sweep as A1.

### B3 - P2 - guard_without_its_mirror (survivor)
- **file:line:** rank_service.dart `evaluateAndPromote`, the `restoreSettled:` argument
- **claim:** `restoreSettledForCurrentUser || true` stayed green, because the pin was a `contains`.
- **status:** fixed. `rankEvaluationInputs` reads the marker itself when no argument is given, and `evaluateAndPromote` passes none. A behavioral test covers the default read (marker unset, no last day, so the write is skipped). The whole statement is pinned whitespace-insensitive, with exactly one builder call in the method. Mutants: `?? true` in the default, red; `restoreSettled: true` at the call site, red.

### B4 - P3 - wording
- `rank_engine.ts` named `rank_service.dart` as the Dart twin. It is `rank_rules.dart`.
- `rank_ladder_data.dart` (two comments) still said weeks come from `phase_started_at`.
- **status:** fixed.

### B5 - P3 - parity edge
- **claim:** The fixture had no date-only or zoneless stamp. Dart reads both, the server reads neither, so the server is quieter.
- **status:** fixed. Two fixture cases were added and both suites run them.

## Checked clean (summary of both seats)
- **`deno check`:** the six touched or importing functions pass. The removed exports have no importers. `getPromotionStatus` and `proactive-coach-promotion` are unchanged and compile.
- **Fail closed:** completion -1, schedule failure, a prefetch or roster 500, a truncated log read, and NaN weeks reaching only the unannounced floor.
- **Dry run:** writes nothing. Mutant M4 (`if (dryRun)` → `if (false)`) went red. The run status is right for nobody asked, a partial failure and an all-failed read.
- **`parseStampMs` vs Dart:** both accept the same forms except the padded stamp (A2). Every other difference makes the server stricter.
- **Gap rule:** strict date key, `> 14` blocks, null passes. `last_workout_date` is a Postgres `date`.
- **App readers of the old inputs:** none remain. Display and promotion share `rankServiceDaysOf`.
- **Promotions still happen:** the guard does not stop them for a device with local progress or for a workout completion.
- **`dart analyze`:** clean on the six lib files.
- **Secrets:** none.

## Founder triage notes
Not asked. Standing authorisation for the OI-536/538 programme: pushes, merges and deploys are approved.

## Tuning entry
- **2026-12-02** - blast-radius platform - 10 findings; 0 false_alarm; tuning: none to the skill text. Both seats separately found unshifted registry cites (A1, B2), and the author's own sweep had moved only the cites it knew about. The scripted hunk map (every `line_range` of every diffed file, run again after the fix commit's edits) found 22, then 21. The method the skill already states worked once it was actually run as a script. Three survivors (A3, A4, B3) came from running mutants, not from reading the code.
