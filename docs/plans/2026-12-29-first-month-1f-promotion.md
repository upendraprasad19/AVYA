# First month, piece 1f: a promotion opens after the finish screen

Inline, one worktree, branch `fm-promotion`, PR into `develop`. Agreed by the founder 2026-12-28:
an earned promotion opens right after `I'll be there` or `Back to Home`.

## Today

`RankService.evaluateAndPromote` (unawaited, after a completion) stamps
`pending_promotion_rank_code`. Only `HomeScreen._maybeShowPendingPromotion` reads it: on Home's first
mount and on app resume. Home stays mounted behind other tabs, so after a workout the celebration
waits for a resume; and a resume on another tab clears the stamp and pushes it onto Home's hidden
navigator.

## Change

`PendingPromotionGate` (`home/widgets/pending_promotion_gate.dart`) wraps Home and replaces that
method. It checks only while Home is in front with nothing over it (`routeOnTop`, the walk the
health-reconnect slot already uses, now shared): when its dependencies change (first mount, return to
the tab, a sheet of its own navigator closing) and on app resume. Same order as before: read,
`pendingPromotionAction`, clear the slot, log, push after the frame, on the ROOT navigator, with its
own `ScaffoldMessenger` so app snack bars are not drawn on it. Home does not take the one-time
streak-freeze notice while a celebration is due, and says it when the celebration is gone. The finish
screen is not changed. The rank check needs the network, so the stamp may land after Home is already
in front: each stamp bumps `UserRepository.pendingPromotionTick`, which the gate hears. Whether a
celebration is up is counted by the celebration itself, so a route taken away without being closed
holds nothing back. Limit: a window of the app's navigator that closes over Home is not noticed; the
stamp then waits for the next return to Home or resume.

## Tests

`test/contracts/first_month_promotion_gate_behavioral_test.dart`: a two-tab `StatefulShellRoute`
with the gate on the Home tab: behind the other tab a resume keeps the stamp; going Home opens it
over the tab bar; it does not reopen; a snack bar is neither drawn on it nor dropped; under a sheet
or a dialog the stamp stays; the floor rank is cleared. Source pins move to the gate. Mutations: the
on-top check; the route walk; the slot not cleared; the root navigator; the floor rank; the own
messenger; the check on becoming visible; the freeze-notice hold.
Added after review 3: a stamp landing while Home is in front; the freeze notice on first mount, with
Home's own order of calls and the real stored notice; a celebration removed with its navigator; and
the real finish screen's `BACK TO HOME` over a Home already built.

## Code review, folded

- The slot is cleared in the frame that opens the celebration, after a second on-top check, not at the
  first check: Home gone or covered in between keeps the stamp.
- `RankService.evaluateAndPromote` writes nothing local once the open boxes are another account's.
- Reported, not real: a rank stamped while a celebration is open already opens after it (tested).
