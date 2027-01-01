# First month, piece 1d second slice: `Move day` on the next-workout card

Tier M. Inline, one worktree, branch `fm-move-day`, PR into `develop`. Agreed by the founder
2026-12-28: the existing swap service and limits; a workout stays inside its own week; no possible
move means no button.

## Card (`next_workout_card.dart`)

A ghost/outline `MOVE DAY` button above the gold `I'LL BE THERE`, only when there is at least one
target day.

## Which days are targets

From the engine, not a second rule: `source` = the card's date; rows from
`daySwapWeekProvider(mondayOf(source))`; a target is a day of that week that is not the source, is a
rest day (`DaySwapRules.isRest(row)`) and for which
`daySwapControllerProvider.preview(source, day, origin)` has no refusal. The preview already covers
past days (a past rest day is refused `past`, with the missed-day rescue on or off), locks, the
weekly limit and the horizon, so there is no date filter of our own. The card watches that provider
and `daySwapAllowanceProvider`, so the button follows a swap made elsewhere. Kill switch: `daySwapTrainUiEnabled()` false hides it.

## Sheet

- Title `Move {workout}`, `Which day suits you?`
- One line: `These are your rest days this week. It uses your 1 free move.` Next week: `These are
  your rest days next week. It uses next week's free move.` The source can be two weeks ahead:
  any later week reads `These are your rest days for {Sep 28 – Oct 4}. It uses that week's free
  move.` (`DaySwapCopy.weekRange`). PRO (or a free limit other than 1): second sentence
  `It uses 1 of your {n} swaps {this week|for Sep 28 – Oct 4}.` (`DaySwapCopy.weekPhrase`).
- One row per target: `Friday 8 Jan`; under it the engine's rest-run warning
  (`DaySwapCopy.restRunWarningLine`) when the preview carries one.
- `Keep {weekday}` closes.

Tapping a day swaps at once (`controller.swap`, origin `finishCard`, a new
`DaySwapOrigin` value used only in telemetry). Success: close, then the shared toast
(`buildDaySwapToast` + `DaySwapCopy.toastTitle/toastBody`); the messenger is captured before the
await. The controller's own refresh rebuilds the card, which then shows whatever is now next: the
moved workout, an earlier session that stood between, or nothing (moved past the 14-day window). The
toast is what confirms the move. Refusal: the sheet stays with
`DaySwapCopy.errorFor(...)`. A second tap while one runs does nothing.

`<anon>`: the card is not built (`nextCardProvider` is null).

## Second review, folded

- The sheet lists targets as they were when it opened (so a refusal stays visible), but the source is
  read live: it must be movable, not a rest day, and today or later, checked in the build and again
  on the tap. Otherwise the sheet shows only `Keep {weekday}`. A past source is never sent, so no
  missed-day rescue can start here.
- Toast week wording uses the current week's Monday, not the source's.
- Signed out: the week provider is empty, so the sheet shows only `Keep`.
- The sheet scrolls. The next-week rest day is not listed by construction (the week states are one
  week), so no test claims it. The busy guard is tested with the write held open; the allowance test
  spends through `recordSwap`. Added tests: source turned rest while open; next-week toast wording;
  overflow with the sheet open.

## Tests

`test/contracts/first_month_move_day_behavioral_test.dart`, clock pinned on a Wednesday, real Hive:
button shown with a later rest day this week; hidden with none, with the free move spent, with the
train-UI kill switch; only same-week rest days that can move are listed (a rest day of next week and
a past rest day are not); tapping a day moves the stored rows, the card shows the new weekday and the
toast; a session between source and target becomes the card's; `Keep {weekday}` changes nothing; the
allowance spent after the card is built removes the button; spent after the sheet opened, the tap
shows the refusal in the sheet; a second tap while one swap runs does nothing; the two-weeks-out
copy; no overflow 360x640 at 2x text.

Mutations: the rest-day filter; the preview filter; the allowance watch; the button shown with no
target; the busy guard; the refusal line.

## Records

Rule topic for any new file; `docs/sot_registry.yaml` reader/writer rows for the day-swap concept and
line cites; `first_month` PROGRESS.
