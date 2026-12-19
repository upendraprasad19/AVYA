---
reviewed_at: 2026-12-14T21:59:08+05:30
staged_against: b6a571cdd
branch: number-field-1
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink]
findings_count: 8
verdict: accepted
verdict_note: 0 P0/P1; four P2 test gaps pinned and mutation-proven; one nit (a half-typed weight showed a suggestion) and one pre-existing bug (a typed target silently clamped, diagnose 3e7b1d) fixed; one design nit accepted; one stale registry method name fixed
---

# B-pass: the weight sheet save range and empty onboarding stats (PR 520, plan 3a-1)

This is a context-blind review of `git diff origin/main...HEAD` at
`b6a571cdd`, with CI green on that head. The reviewer ran 19 mutants in
`git archive` copies and never touched the worktree. Every weight-sheet mutant
reddened; on the Stats screen 7 mutants survived (Findings 1-5).

## Finding 1 (P2, guard_without_its_mirror): the Stats range edges were unpinned
- **file:line:** `lib/features/onboarding/screens/stats_screen.dart` (`_onCalibrate`)
- **claim:** weight 29 / 301 and height 99 / 251 mutants all survived; tests used only the inclusive edges and far-away values.
- **fix:** "just outside the edges" test (29.9, 300.5, 99, 251). Each of the four mutants turns 1 test red.
- **status:** fixed

## Finding 2 (P2): the suggestion withheld at the clamp edge was pinned for Cut only
- **fix:** "build_muscle at 250 kg: no suggestion, nothing committed". The Cut-only mutant turns 1 test red.
- **status:** fixed

## Finding 3 (P2): the legacy keep rule (`seededFor == null`) was unpinned
- **fix:** "a legacy target with no seeded_for_goal shows as typed text". Dropping the clause turns 1 test red.
- **status:** fixed

## Finding 4 (P2): BACK's typed height was not asserted
- **fix:** the BACK test asserts `height_cm` 178.0. A constant 175.0 turns 1 test red.
- **status:** fixed

## Finding 5 (nit): `weight <= 0` in `_suggestion()` was redundant
## Finding 6 (nit): a half-typed "7" showed `TARGET · SUGGESTED 40.0`
- **fix (both):** the suggestion is withheld unless the typed weight is one CONTINUE accepts (30..300). Test "a half-typed weight \"7\" shows no suggestion"; the old `weight <= 0` line turns it red.
- **status:** fixed

## Finding 7 (nit, design): Details then BACK turns a committed suggestion into typed text
- **triage:** accepted; intended and pinned ("Details -> BACK: the committed suggestion is the user's target now"): once CONTINUE committed it, it is the user's target.
- **status:** accepted

## Finding 8 (pre-existing): a typed target outside 40..250 was silently clamped
- **claim:** recomp/strength saved a typed 0 as 40; on every goal a typed value outside 40..250 was moved into the range with no message.
- **fix:** refused with "Enter a target between 40 and 250 kg" (diagnose `3e7b1d`, `fix(onboarding)` commit). Removing the check, a floor of 39 and a ceiling of 251 each turn 1 test red. The 40..250 vs Edit Profile's 30..300 range question is OI-688 (founder).
- **status:** fixed

## Also fixed
- The registry named `_onContinue` for the Stats writer of `body_fat_pct`; the method is `_onCalibrate` (`docs/sot_registry.yaml`).

## Tuning entry
- **2026-12-14** - blast-radius account - 8 findings; 0 false_alarm; tuning: for every range check, run the just-outside-edge mutants (29/301), not only the inclusive edges; a test at the edge and one far outside leave the boundary unpinned.
