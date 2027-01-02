# First month, piece 1e: after week 4

Tier M. Inline, one worktree, branch `fm-week-four`, PR into `develop`. Agreed by the founder
2026-12-28: no new loop, the existing hold week is offered and written; no reminder is promised until
piece 2's reach rule exists.

## One rule: the four weeks are done and the next one is not booked

`weekOfferProvider` (new, `train/providers/week_offer_provider.dart`, autoDispose) returns the
Monday the extra week would start, or null. Non-null only when all hold:

- a session is signed in, the user is not PRO (`subscriptionInfoProvider`, watched);
- no phase build is running, and `ownLogsAreBack(ref)` (the app's one guard for judging the user's
  own history, which also works on an offline start): a half restored plan has a `plan_end` and no
  rows;
- `completedWorkoutDayCount() > 0`, and `getPlanStartDate()` is set (`holdWeek()` refuses without
  it);
- `getPlanEndDate()` is set and `0 <= plan_end - today <= 6` (the plan's last week, still running);
  once the plan has ended the existing expired card speaks and this returns null;
- no covered hold is dated this Monday or later (`latestCoveredHoldDate()`), the same test
  `holdWeek()` refuses on, so the offer never shows where the write would not happen;
- no day from today to `monday + 6` is planned (`calendarDayStatusOf`), where `monday` is the Monday
  after `plan_end`: today's unfinished workout, a later session, or a template day already placed in
  the target week (which the write would replace) means null.

A non-null offer is therefore always the first extra week (during a hold week the hold-date check
gives null, as `holdWeek()` would refuse), so there is no deload wording and no week number. A second
free week is offered only by the expired card, the Monday after: accepted. It watches `todayWorkoutProvider`; it does
not watch `currentPlanProvider` (building that notifier can generate a plan).

## Finish screen

`WeekOfferCard` replaces the next-workout card when the offer is non-null OR the screen already
booked: `weekBookedProvider` (autoDispose bool, held by the finish screen) keeps that after the
offer turns null. The links layout keys on "a card is shown", not on `next`.

- Offer: `WHAT COMES NEXT` / `One more week, free` / `Your strongest week again at the same weights,
  from Monday {d MMM}.` / gold `KEEP TRAINING`. `SHARE` outline and the two links as with the next
  card.
- Tap: `runFreeTierRepeatWrite` (the existing one write). On `written` or `alreadyHolding`: set
  booked and `invalidateWorkoutSurfaces`, plus `selectedWeekProvider`, both through the container
  captured before the await (the screen may be gone). `written`
  also logs `phase_1_cycle_repeat_started`. `inFlight`: nothing. Else: snack bar `Couldn't schedule
  again. Please try again.` A second tap while writing does nothing.
- Booked: `Your extra week is booked` / `{name}, {weekday}` and focus from `nextCardProvider`
  (omitted if none) / gold `BACK TO HOME`.

## Home

The coach cannot book a week (no tool writes one), so the line must not ask the user to tell it.
Home shows the same `WeekOfferCard` under the coach card whenever the offer is non-null (or booked),
without the `BACK TO HOME` button. `weekBookedProvider` watches the signed-in user, so it resets on
an account change.

## Home coach line (`aiInsightProvider`)

Order: phase build running (as today), then the offer, then completed-today, then unchanged.

- Offer non-null: on Saturday or Sunday `Four weeks done. Rest this weekend. Your free extra week is
  below.`, else `Four weeks done. Your free extra week is below.`
- Today completed and a next session: `{name} is next, {when} at {time}.` with `restDayLine`'s own
  wording of `{when}`; no `at ...` when no time is saved. It also watches `userProfileProvider`, so a
  time picked on the finish screen shows.

## Plan-expired card

While `showsUpgradeAffordance()` is false (PRO cannot be bought) the free week is first and filled,
`Deploy to Phase N →` second and outlined, and the body line reads `Hold the line for one more free
week.` With purchases shown the card is unchanged.

PRO status is the local snapshot, as the expired card already uses it: a reinstalled PRO user can
see the offer until verification. Accepted.

## Resume before Complete

Check what PR 707 keeps when the app closes before Complete and note the result in PROGRESS; no code
unless logged sets are lost.

## Tests

`test/contracts/first_month_week_offer_behavioral_test.dart`, clock pinned, real Hive: offer in the
last week with nothing left, its Monday equal to the first day `holdWeek()` then writes; null with a
later session, with today unfinished, for PRO, with no plan, after the plan ended, inside hold week H1 with
every session done and `plan_end` on its Sunday, with a planned template day in the target week, with `plan_end` 7
days out and nothing planned (6 offers), before the own history is back, then after the restore tick,
never trained. The whole finish screen: offer
instead of the next card and only one gold button; `KEEP TRAINING` writes the week, shows the booked
state with Monday's session after the offer turned null; the week-strip provider, listened before the
tap, sees it. Home: the card there books too; coach lines (weekend, weekday, next with and
without time, time changed). Expired card order with `PurchaseMode` overridden to `none` and left as is. No overflow
360x640 at 2x. Mutations: the PRO gate; the planned-day scan; the 6-day window; the hold-date check;
the restore gate; the booked latch; the one-gold-button key; the purchase-mode order; the time in the
coach line.

## Records

Rule topic for the new files; `docs/sot_registry.yaml` rows and cites; PROGRESS.
