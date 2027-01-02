---
reviewed_at: 2026-12-06T19:14:57+05:30
staged_against: 804ea9cbb5a850426d7fda9c2def391303892659
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, rule_correctness, test_adequacy]
findings_count: 1
verdict: accepted
verdict_note: no P0 / P1 / P2; the one P3 fixed in the follow-up commit on the same branch (mutated once, red). The reviewer read the code and tests but did not run the two test files or finish the arithmetic hand-check; CI on this head ran them green and the author's 21 mutations (plan section 13) cover the rules
---

# Code Review — 804ea9cbb (weight photo timeline, slice 2b-ii PR C; PR 452)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green (the plan-generator
sweeps were out of scope for this diff). A fresh, context-blind reviewer, read-only.

## Finding 1 — P3 — writer_reader_drift
- **file:line:** lib/features/profile/screens/photo_timeline_viewer.dart (the `primary_goal` / `target_weight_kg` reads in `build`)
- **claim:** `profile['target_weight_kg'] as num?` throws when a non-number is stored, and the cast runs in the build of a full-screen route. No writer stores a String today (onboarding, the Stats screen and Edit Profile write numbers; the sync push guards with a number check); the Profile screen has the same cast.
- **verification:** `git grep -n "as num?" lib/features/profile/screens/photo_timeline_viewer.dart`
- **suggested-fix:** type-check instead of casting.
- **status:** accepted, fixed. The viewer reads both keys with `is String` / `is num` and falls back to `'Not set'` / 0. Test: a profile holding `primary_goal: 7` and `target_weight_kg: '74'` draws the change line and throws nothing. Mutated once (the cast restored): 1 test red.

## Checked and clean
- The stats rule hand-run against `weightChangeOver`: the first weigh-in's day, an earlier day, exactly two weigh-ins, a day between weigh-ins; `weighIns` normalises every key to ten characters, so the key compare and the substring are safe; the cap runs on rounded values.
- The day key: a UTC-midnight instant through `istDateStr` is the same calendar day, across a year boundary; no device zone is read.
- Journey card vs viewer: both read `primary_goal` and `target_weight_kg` from `userProfileProvider` with the same defaults and both call `journeyEndsOf(weightHistoryProvider)`; neither heals the goal at read time. Same prediction for the same user.
- Viewer state: the two `day` values compared are both UTC calendar days; the weigh-in cache follows the provider's list identity; the profile is `{}` on the anonymous token.
- Rule 25: no coach tool or server function states a done-of-total; the change line is `weightChangeOver`, which `getProgressSummary` uses.
- Copy: U+2212 from `weightChangeText`, one decimal, nothing names the paid tier.
- secrets_in_tree, function_exception_swallow, unawaited_no_error_sink: not applicable to this diff.

## Not done by the reviewer (and what stands in for it)
- The two test files were not run: CI ran the full suite green on this head.
- The arithmetic of five expectations was not completed by hand: the author's mutation run (21 mutants, 20 red, 1 equivalent; plan section 13) exercises each rule.
- Layout at the 520 px threshold was estimated, not rendered: the viewer tests run at 360 x 800 and 700 x 400 with `takeException` checks; a device check is owed to the founder as for every slice.

## Founder triage notes
None needed.

## Tuning entry
- **2026-12-06** - blast-radius account - 1 findings; 0 false_alarm; tuning: none to the lenses. Dispatch note for the author: a nine-lens brief was answered in about a minute with the test runs and the hand arithmetic skipped; a brief should name at most five lenses and state "run the named tests first" as step 1.
