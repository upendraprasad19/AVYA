---
reviewed_at: 2026-12-14T22:08:39+05:30
staged_against: b7e3fd280
branch: number-field-2
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink]
findings_count: 2
verdict: accepted
verdict_note: 0 P0/P1; one P2 test gap (six untested digit limits) pinned and mutation-proven; one nit accepted
---

# B-pass: Edit Profile and body measurements on the shared number field (PR 522, plan 3a-2)

This is a context-blind review of `git diff origin/main...HEAD` at
`b7e3fd280`, with CI green on that head. The reviewer ran 10 mutants in a
`git archive` copy and never touched the worktree. 4 reddened; 6 survived
(Finding 1).

## Finding 1 (P2, guard_without_its_mirror): Edit Profile's per-field digit limits were unpinned
- **file:line:** `lib/features/profile/screens/edit_profile_screen.dart` (the `_buildNumberField` calls for height, weight and target; the body-fat `WardNumberInput`)
- **claim:** height int 2, weight int 2, target int 2, target decimals 0, body fat int 1 and body fat decimals 0 all survived; body fat had no test, and its old formatter had no cap.
- **fix:** `test/profile/edit_profile_goal_target_test.dart`: "each field takes its longest real value and refuses one digit more" (typed into an empty field: 185 / 100.5 / 100.5 / 18.5 taken; 1850, 185.5, 1000, 100.55, 181, 18.55 refused) and "a stored body fat longer than 2.1 (22.333333) stays editable". Each of the six mutants now turns 1 test red.
- **status:** fixed

## Finding 2 (nit): the measurements sheet does not type a 3-digit inch value
- **triage:** accepted; the sheet's limits are already pinned (M5, M6 red) and no real inch measurement has 3 integer digits.
- **status:** accepted

## Tuning entry
- **2026-12-14** - blast-radius account - 2 findings; 0 false_alarm; tuning: a digit-limit test must type into an EMPTY field; an edit of a prefilled value is judged by the old value's digits and hides the limit.
