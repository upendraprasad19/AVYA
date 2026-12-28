# First month, piece 1a: share card fixes

Tier M. Execution mode: inline, one worktree, branch `fm-finish-screen`, PR into `develop`.
Founder agreed these three fixes on 2026-12-28. Later slices of piece 1 (finish screen
headline and numbers, next-workout card, week 4, promotion) are separate plans.

## 1. A first-ever lift is not a record on the share card

Today: `WorkoutReceiptData.fromExerciseLogs` (`lib/features/train/widgets/workout_receipt_card.dart`,
the `ruleFlag.isPr` line in the row loop) lists every `isPr` row, and a first-ever log is `isPr`.
The finish banner (`finishPrLines`) and the badge count use `PrFlag.beaten`
(`lib/features/train/services/exercise_pr_flags.dart`).

Change: that one condition becomes `ruleFlag.beaten`. This also changes Home's View Card and the
calendar day sheet, which build the same card: intended, it is one card. The in-memory fallback
`fromActiveWorkout` already uses `detectedPRs` (beaten rule), no change.

Not changed, on purpose: Train rows, the preview sheet, the PR list, coach `total_prs`, server
`pr_count` still mean `isPr`. So the card lists records raised, while counts include first-ever
logs. Update the two places that say "receipt means isPr": the `exercise_personal_records` and
`device_pr_rule_readers` rows in `lib/features/train/.claude/rules/prs-and-suggestions.md`, and
the matching text in `docs/sot_registry.yaml` (`exercise_personal_records`, `device_pr_rule_readers` and its
receipt reader note, `exlog_rows_read_path`). The `PrFlag.beaten` doc comment in `exercise_pr_flags.dart`
names "the badge count and the FINISH banner": add the receipt.

## 2. No "0 kg" for bodyweight work

Today: `_buildSummaryRow` always prints `'{totalVolumeKg} kg' / VOLUME`; `WardSetChips._perSetLabel`
prints `0 kg × 10 reps` (weight_reps) and `+0 kg × 10 reps` (weighted_bodyweight) for a set with no
weight; `WorkoutReceiptCard.exerciseDetail` prints `+0kg` for weighted_bodyweight with no weight.

Change:
- A pure function on `WorkoutReceiptData` picks the first summary box: volume > 0 -> `N kg` VOLUME;
  else total reps > 0 -> `N` REPS (rows of logging type cardio or distance are not counted: a carry can
  hold reps); else total duration > 0 -> formatted duration TIME; else no first
  box (the WORKOUT box stays). Totals are sums over `exercises`.
- `WardSetChips`: weight_reps and weighted_bodyweight with null or zero weight print `× 10 reps`,
  the same text as bodyweight_reps. Keep a `countLabel` call in each case (a pin counts them). The widget
  is also used by the exercise preview sheet (`exercise_preview_sheet.dart`) and the LOGGED IN CHAT card
  (`active_workout/exercise_card.dart`), which get the same text. The Train expanded view does not use it
  (`exercise_log_detail.dart` already hides zero weight). Fix the widget's doc comment, which says it does.
- `exerciseDetail`: drop the `+0kg` part.
- Home's done card (`today_workout_card.dart`, `bestLiftLine`) prints `0 kg vol` for the same session:
  print the line only when volume > 0.

## 3. The share button stays in view

Today: `WorkoutReceiptSheet` is one `SingleChildScrollView` holding the card and the buttons, so a
long workout pushes DISPATCH off screen.

Change: `Column(mainAxisSize: min)` of `Flexible(SingleChildScrollView(card))` followed by the three
buttons, outside the scroll. `showModalBottomSheet(useSafeArea: true)`. The card's
`RepaintBoundary` is inside the scroll view as it is today, so the captured image stays the whole
card.

## Tests

`test/contracts/first_month_share_card_behavioral_test.dart`:
- first-ever lift: no PR line, and the flag for its row exists with `isPr == true`; a raised record: one
  line. Real Hive rows through `WorkoutWriteService.logExercise` and the real `devicePrFlagsProvider`,
  with a short delay before the first provider read (a row written in the build millisecond is undecided).
- a dated row that only ties an undated best (the undated row put by hand): `isPr && !beaten`, no line.
- summary box: weighted -> VOLUME; bodyweight only -> REPS; timed only -> TIME; timed + cardio -> TIME
  (sum); distance row holding reps, with duration -> TIME; distance only, no duration -> no first box.
- widget: a zero-weight weight_reps chip, a zero-weight weighted_bodyweight chip and `exerciseDetail`
  carry no zero kilos; a bodyweight card shows REPS and no "0 kg"; Home's done card at volume 0 has no
  "kg vol" line.
- widget: sheet with 12 exercises on a 360x640 surface: DISPATCH is hit-testable without scrolling.
Mutations, one at a time: `beaten` -> `isPr`; summary picker always volume; cardio/distance reps counted;
each of the four zero-kilo edits (two chips, `exerciseDetail`, Home); buttons back inside the scroll view.
Existing receipt PR tests seed first-ever rows only. Give each an earlier, lower record in the same unit,
both those that expect a line and those that expect none. Seed inside the receipt group only:
`_seedContradiction` is shared with a provider test that pins the exact key set. Files:
`device_pr_rule_readers_behavioral_test.dart`, `device_pr_rule_widget_readers_behavioral_test.dart`
(about lines 362-377; its absent-string `'Beta — 50kg'` can never match, write it as the receipt prints it).
After the edit, run the SoT line-range gates (the registry cites ranges in the two widget files).

## Records

Slim diagnose doc for items 2 and 3 (bugs). Item 1 is a founder rule change.
