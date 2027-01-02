---
reviewed_at: 2026-12-31T20:40:00+05:30
staged_against: 5f8c588f2940c1ae7ded259cfd42762754124d7f
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
---

# Code Review: 5f8c588f2 (sheet-close-2)

Method: `git diff -w origin/main...HEAD -- lib` read in full, tests read, probes and mutants run on a copy in the session scratchpad (the worktree was not edited).

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/train/widgets/workout_receipt_sheet.dart (the outer `Container(margin: EdgeInsets.all(16))` and the action panel below it)
- **claim:** Removing DISMISS moved AMEND LOG into the bottom system-bar area. The sheet has no bottom SafeArea, and `useSafeArea: true` is `bottom: false`. With DISMISS (48 px) below it, AMEND LOG cleared a 48 px bar; now it is the lowest control. Measured at 360x800 with bottom padding 48: AMEND LOG is y=732..780, the bar starts at y=752, so 28 of its 48 px are under it. `targetSdk` is `flutter.targetSdkVersion` (Flutter 3.41.4), so Android 15+ draws edge to edge; a three-button-nav phone should show this (not checked on a device).
- **verification:** widget test: set `tester.view.padding` and `viewPadding` to `bottom: 48`, call `WorkoutReceiptSheet.show`, compare the AMEND LOG rect bottom with `height - 48`.
- **suggested-fix:** wrap the sheet's content in `SafeArea(top: false)` (or add `MediaQuery.paddingOf(context).bottom` to the margin), with that probe as the test.
- **status:** fixed

## Finding 2 — P2 — asserted_fixture_value
- **file:line:** test/contracts/sheet_close_part2_test.dart, "the compass tools keep the close button while the list scrolls"
- **claim:** The test cannot fail for the thing it names. With `pinned: true` changed to `pinned: false` in compass_tools_sheet.dart it still passes (mutant applied and run). The rank service record, the other pinned-header sheet, has no rendering test in this file; the ratchet only greps for `SheetBarHeader(`. So nothing guards that the bar stays put on either draggable list.
- **verification:** set `pinned: false`, run the file: all green.
- **suggested-fix:** drag until the sheet is at its max extent and the list has scrolled well past 44 px, then assert the Close rect equals its position after expansion and is hit-testable; do the same for the rank sheet. Confirm it reddens on the mutant.
- **status:** fixed

## Finding 3 — P2 — guard_without_its_mirror
- **file:line:** test/contracts/sheet_close_ratchet_test.dart (`row == 'own' || row == 'menu'` rows are skipped); lib/features/profile/screens/invite_friends_sheet.dart (loading branch `SheetTopBar()`); lib/features/profile/widgets/profile_identity.dart (photo viewer close button)
- **claim:** Plan items 11 and 12 have no test. Deleting the loading-state bar from invite friends AND the whole close button from the photo viewer leaves the ratchet, sheet_close_part2_test and the InviteFriends / ProfileIdentity test files green (mutants applied and run). The viewer is a pushed route, so the ratchet cannot see it at all. The plan also lists small-phone tests for PR trend with data, the seven-day hold and six swap targets; the new test file has none of them.
- **verification:** delete the two widgets; run `flutter test test/contracts/sheet_close_ratchet_test.dart test/contracts/sheet_close_part2_test.dart` and the invite/profile files.
- **suggested-fix:** one test each (held referral load shows Close; open the avatar viewer, tap Close, route gone); add the missing large-text cases or correct the plan.
- **status:** fixed

## Finding 4 — P3 — guard_without_its_mirror
- **file:line:** test/contracts/sheet_close_ratchet_test.dart, "a sheet that can fill the screen starts below the status bar"
- **claim:** The plan says rows that must be scroll-controlled say so. No row does. Dropping `isScrollControlled: true` from manage subscription (profile/screen.dart) or any other opener passes every ratchet check, and the sheet silently returns to the 9/16 cap. By reading the test; not run.
- **verification:** remove the argument and run the ratchet.
- **suggested-fix:** mark those rows and assert the argument is present.
- **status:** fixed

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** lib/features/train/screens/train/exercise_preview_sheet.dart and lib/features/home/widgets/pr_snapshot.dart (`ScrollWhenShort` around the whole draggable body)
- **claim:** When `260 * text scale` exceeds the sheet height (text 2.0 = 520 px; a 568 px phone at the preview's 0.55 is about 300 px), the bar sits inside the outer scroll view and can scroll away, against SheetFrame's "bar stays put" rule, and there are two nested vertical scrolls: the list takes the drags, so the clipped bottom of the body is reached only by dragging the header. No test renders either sheet. Reasoned from the code; not run.
- **verification:** open each at 360x568, text 2.0; drag the list to its end and check the last row is on screen.
- **suggested-fix:** keep `SheetTopBar` outside `ScrollWhenShort` in a Column (bar, then Expanded).
- **status:** fixed

## Minor, not counted
Several bodies kept their old top padding under the new 44 px bar (streak explainer 14, PR trend 12, meal day picker 18, phase paywall 20), so their headers sit lower than on the other sheets.

## Checked and clean
Script re-nesting (whitespace-blind diff): no lost child or button other than DISMISS (intended). No shrink-wrapped ListView/GridView without `NeverScrollableScrollPhysics` inside a `scrolls: true` frame among the diffed bodies. No framed widget found embedded outside a modal (`DaySwapSpentSheet` is shown inside the swap sheets only; BadgesGrid and the subscription section are framed at the opener). Share captures: the workout bar is outside its RepaintBoundary, the badge boundary still wraps the card only. ViewOnlyRoute wrappers unchanged. Lenses 2, 5: no `functions.invoke` or new `unawaited` in the diff. Lens 4: no credential-shaped literal seen. Lens 1, 7: no data writer, reader or new input path. Lens 3: layout only, matches `account`.

## Founder triage notes

Accepted by the author under the founder's delegation (2026-12-16).

1. Fixed: the receipt sheet's content sits in `SafeArea(top: false)`; a test sets a 48 px bottom bar and requires AMEND LOG above it (red without `bottom`).
2. Fixed: the pinned-bar test now grows the sheet first, then scrolls, and covers compass tools and rank service record; each is red with `pinned: false`.
3. Fixed: presence pins for the invite loading bar and the photo viewer's close button; a trend-sheet small-phone test was added (it found the legend overflowing, now wrapping). The seven-day hold and six-swap-target cases were not written and the plan says so.
4. Fixed: the ratchet lists the sheets allowed to stay under the 9/16 cap; any other opener losing `isScrollControlled` reddens it.
5. Fixed: all-PRs and the workout day preview are one `CustomScrollView` with a pinned bar; the PR list test is red with `pinned: false`.
Minor: the old top paddings under the bar are removed.

## Tuning entry
- **2026-12-31** - blast-radius account - 5 findings; 0 false_alarm known before triage; tuning: none.
