---
reviewed_at: 2026-12-07T00:41:05+05:30
staged_against: 16bfcb12735e9675bd4c9cf68ad5be0a1ba19b7d
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, account_isolation, guard_without_its_mirror, unawaited_no_error_sink, ui_state_hazards]
findings_count: 4
verdict: accepted
verdict_note: no P0 / P1; two P3 fixed in the follow-up commit on the same branch (eleven registry line cites recomputed from the diff hunks, one new test for the reviewer's surviving mutation, mutated once, red), one P3 is the stated design, one P3 the reviewer could not verify was checked by the author and is clean. The reviewer ran the seven named test files first (312 green) and four mutations of its own (two red, one survivor that became finding 2, one near-equivalent)
---

# Code Review — 16bfcb127 (weight photo timeline, slice 3b, the target-reached card; PR 459)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green. A fresh Sonnet
reviewer with no context of the build, five lenses.

## Finding 1 — P3 — writer_reader_drift
- **file:line:** docs/sot_registry.yaml (cites of `lib/features/home/screens/home_screen.dart`
  and `lib/core/services/day_rollover_service.dart`)
- **claim:** the diff added 3 lines to `home_screen.dart` and 4 to `day_rollover_service.dart`;
  the registry's line cites of both files were not moved (`_buildTodayRow` 806-954 was 3 lines
  early, `_doRolloverWithRef` 253-448 clipped its end). The parity gate checks bounds only.
- **status:** fixed. Every structured cite of every file in the diff was mapped through the
  `git diff -U0` hunks (eleven cites moved: five of the rollover service, six of the Home
  screen; whole-file `1-9999` cites skipped), and each moved cite's first and last line was
  compared with the text at the base's cited line: equal in all cases.

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/providers/goal_reached_provider.dart (`build`, the
  `_dismissed` check)
- **claim:** the in-session mask is keyed on `(token, marker)`, but no test separated that
  from a token-only mask: the reviewer's mutation (token only) left all 20 cases green. A
  regression would hide the card of a second target reached in the same session.
- **status:** fixed (test only; the code was right). New case "same token, another target
  reached: its own card shows" in `test/contracts/goal_reached_provider_behavioral_test.dart`;
  the reviewer's mutation re-applied: 1 red of 21.

## Finding 3 — P3 — unawaited_no_error_sink
- **file:line:** lib/features/profile/providers/goal_reached_provider.dart (`dismiss`),
  lib/features/profile/services/goal_reached_seen.dart (`write`)
- **claim:** a failed write of the seen mark is silent; the card then returns after a restart
  while the reached day is still inside the six-day window.
- **status:** no change, the stated design (plan sections 9 and 11): the card closes for the
  session, a lost mark costs one more showing of a celebration inside a six-day window, and
  the write never throws into the tap. Pinned by "a failed write still closes the card for
  this session".

## Finding 4 — P3 — writer_reader_drift (reported UNVERIFIED by the reviewer)
- **file:line:** lib/features/profile/services/goal_reached.dart (day keys)
- **claim:** the rule compares the IST today key with weigh-in day keys; the reviewer did not
  trace whether the weigh-in writer keys by the IST day.
- **status:** verified clean. `HealthWriteService.logWeight` keys every weigh-in by
  `istDateStr(date)` (lib/core/services/health_write_service.dart), the same helper the
  provider's `todayKey` comes from.

## Lenses with nothing to report
Account isolation (the anonymous token and a missing Hive owner return before the mark is
read; `_dismissed` is cleared on a token change; `dismiss` re-checks token and owner; the mark
is one user-box key, not synced, not restored); both goal directions, a weight exactly at the
target, a null / zero / negative target, fewer than two weigh-ins, a future-dated run, day 6
against day 7, an unreadable mark; a double tap; the navigator captured before `dismiss`.

## Reviewer mutations
1. The goal dropped from the marker: 8 red of 56.
2. A token-only in-session mask: 0 red of 20 (finding 2; 1 red of 21 after the fix).
3. `target <= 0` to `target < 0`: 0 red, near-equivalent (a zero target cannot be reached by
   positive weights after a not-past approach).
4. The future-day guard dropped: 1 red of 22.

No device run.

## Founder triage notes
None needed: no P0 / P1.

## Tuning entry
- **2026-12-07** - blast-radius account - 4 findings; 0 false_alarm; tuning: none to the lenses. The author's cite sweep covered the files the plan named and missed two files the diff also shifted by a few lines: run the hunk mapping over every file of `git diff --name-only`, not over the plan's list.
