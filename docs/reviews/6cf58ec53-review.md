---
reviewed_at: 2026-12-31T13:34:00+05:30
staged_against: 6cf58ec535a3d41d40ef366808f37f4f05bf71b8
reviewed_commit: 6cf58ec535a3d41d40ef366808f37f4f05bf71b8
blast_radius: account
reviewer: claude-fresh-subagent-b-pass
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
---

# Code Review — 6cf58ec53 (tap-lands)

## Finding 1 — P1 — guard_without_its_mirror
- **file:line:** lib/core/router/landing.dart:61-87; lib/features/profile/screens/edit_profile_screen.dart:2301-2335 (`_save`'s `updates`)
- **claim:** An open form is reused even when nothing was changed in it, and its values are those read when it opened. SAVE then writes them over newer data. Only the name and body fat follow the stored profile, and only weight is left out when untouched. Height, target weight, goal, pace, injuries, equipment, days per week and session length are written from the form's state. Failure: tap a profile nudge on Home (the form is pushed on the Home tab), switch to Profile by the bottom bar, and change something elsewhere (a session-length suggestion, "No gym", the sore-part card, a coach goal switch). Then tap "Edit Profile". Before this change that was `go('/profile/edit')` from `/profile`, a fresh form. Now the old form is shown, with the old value on screen, and SAVE puts it back and recalculates targets from it. A tap on a suggestion's OPEN action has the same result.
- **verification:** `grep -n "openProfileForms" -A28 lib/core/router/landing.dart` (no unsaved check) and `sed -n 2301,2338p lib/features/profile/screens/edit_profile_screen.dart`. The path is read from code; the SAVE overwrite was not run.
- **suggested-fix:** Reuse the form only when it has unsaved changes (register `_hasUnsavedChanges` with the context). An untouched one has nothing to lose: close it and open a fresh one.
- **status:** fixed

## Finding 2 — P2 — guard_without_its_mirror (test gap)
- **file:line:** lib/features/profile/screens/edit_profile_screen.dart:468 and :535; test/contracts/tap_lands_on_spot_test.dart:14-35
- **claim:** No test fails if the real form stops registering itself. The reuse tests drive a fake `_Form` that adds itself to `openProfileForms`. With both real lines deleted, every tap on an open form opens a second form or goes to its path (the data loss the change guards against), and the tests stay green.
- **verification:** Run in a scratch copy, since deleted: both lines removed, then `tap_lands_on_spot_test.dart`, `edit_profile_lands_on_spot_test.dart` and `edit_profile_save_closed_screen_test.dart`: 35 tests, all passed.
- **suggested-fix:** In `edit_profile_lands_on_spot_test.dart`, assert `openProfileForms` holds one entry after the real screen is up and none after it is disposed.
- **status:** fixed

## Finding 3 — P2 — guard_without_its_mirror
- **file:line:** lib/core/router/landing.dart:74-75; lib/features/profile/screens/edit_profile_screen.dart:1935; lib/features/profile/widgets/body_measurements_sheet.dart:37
- **claim:** `popUntil` closes everything above the form in that tab, with no question, including a sheet that holds typed text. "Measure with tape" opens on the tab's navigator, so the bottom bar stays usable. Failure: form pushed on Home, open the tape sheet, type the measurements, tap the Profile tab, tap "Edit Profile" (or a completeness row). The sheet is popped and the typed values are gone. `popUntil` also ignores any `PopScope`.
- **verification:** `sed -n 35,48p lib/features/profile/widgets/body_measurements_sheet.dart` (no `useRootNavigator`). `tap_lands_on_spot_test.dart` "a sheet and a page above the form are closed" shows the pop; this path was not run with the real sheet.
- **suggested-fix:** When a route above the form is not view-only, switch to the form's tab and leave that route open.
- **status:** fixed

## Finding 4 — P3 — guard_without_its_mirror
- **file:line:** lib/core/router/landing.dart:61, :89-93
- **claim:** Two calls before the first form is built make two forms, because `openProfileForms` is still empty for the second. This breaks "one form". It needs two taps inside one frame, so it is unlikely by hand. `push` rows did the same before.
- **verification:** Scratch probe, since deleted: two `openEditProfile` calls in a row built 2 forms, both from `/home` and from `/profile`.
- **suggested-fix:** Ignore a second call while an open is pending.
- **status:** fixed

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** lib/core/router/landing.dart:61-75
- **claim:** A form that is closing (after SAVE or Back) stays in `openProfileForms` until `dispose`, after the exit transition. A tap in that time takes the reuse path: it switches tab, `popUntil` finds no matching route and pops the tab to its first page, and no form opens.
- **verification:** Read from code, not run.
- **suggested-fix:** Skip a form whose `ModalRoute.of(form)?.isActive` is not true.
- **status:** fixed

## Checked, no finding
- Where a form lives: a push from `/home` puts it on the Home navigator (probe); `go` to that tab's path disposes it, a tab-bar switch keeps it.
- Paid AI calls: building every child starts none. The Reports refresh stays in `initState`; the body-fat estimate needs its own tap and confirm. The Progress Review `_open()`, which now runs at once when a form is reused, sends only the status read.
- Completeness keys: the six `_kTier2Fields` keys each have a `Spot` and an anchor. No test ties the two lists.
- Reports empty weight hint: Reports draws `HomeWeightTrendCard`, so it gets `onLogWeight` too.
- Snackbar actions: the router is read before the sheet or card goes; `persist: false` lets them time out.
- `PushTap.typing`: unchanged.
- Pre-existing, not counted: `openReports` uses `go`, which drops a changed form on the Profile tab without asking when tapped from the coach or Home, as `context.go` did before.
- No Hive or cloud field, Edge Function call, `unawaited` in product code or secret added.
- The caller-to-spot test is presence only, and says so.

## Founder triage notes
Author, under the founder's delegation of 2026-12-16. P1: an open form is reused only with unsaved changes or when it is on screen. P2 registration: asserted on the real form. P2 sheet: nothing above a form is closed any more. P3 double tap: one form per frame. P3 closing form: an inactive route is skipped. Three breaks of these fixes, one red test each.


## Tuning entry
- **2026-12-31** - blast-radius account - 5 findings; 0 false_alarm so far (untriaged); tuning: none. For a reused screen, ask what it read at open and writes back at save, and mutate the real registration, not the fake's.

## Delta check

Scope: `git diff 6cf58ec53 eb50b2ce4 -- lib test` only. **Verdict: the delta is sound. No P0 or P1.** Findings 1 to 5 are closed as written. One P2 test gap and one P2 limit remain.

Run in a scratch export of eb50b2ce4 (since deleted), with a fake form:
- Untouched form left on the Profile tab, then a tap from Home or Train: a new form is pushed on the current tab and takes the spot; the old one does not.
- Changed form on Home, tap from Profile: reused, one form, spot reached.
- Tap while a form is closing: a new form opens and takes the spot.
- `LandingRequest.take`: an older form cannot claim a new form's request (`not`); a reused form is targeted (`only`); `openReports` clears both. No path found that takes a request on the wrong form.
- Nothing is popped any more, so sheets and their typed text stay.

### D1 — P2 — test gap
- **file:line:** lib/core/router/landing.dart, `openEditProfile`
- **claim:** Three of the new guards can be removed with the 13 tests of `tap_lands_on_spot_test.dart` and `edit_profile_lands_on_spot_test.dart` still green: `only: context` on the reuse request, `!route.isActive`, and `route.isCurrent` in `onScreen`. (Reducing `onScreen` to `route.isCurrent` alone does turn one red.)
- **suggested-fix:** Cases for: two forms where the reused one is the older; a tap during the exit transition; an untouched form under a sheet on another tab.
- **status:** pending

### D2 — P2 — limit of the reuse rule
- **claim:** A changed form that is brought back still holds the old values of the fields the user did not change, and SAVE writes them over newer ones. Case: type a city in a form on Home, switch tab, change the session length elsewhere, tap "Edit Profile", SAVE. This keeps the draft as intended, but that tap opened a fresh form before this batch. The full cure is for SAVE to write only changed fields. Read from code, not run.
- **status:** pending

Not a regression: an untouched old form stays alive on its own tab, and SAVE there still writes its old values. A second form could be made before this batch too.

**Delta answers (author, under the founder's delegation):** D1: the guards without a test now have cases; `only:`, the inactive route, the covered form and the moved profile each turn one test red. D2: a changed form is brought back only while the stored profile has not moved since it opened; the older behaviour of a form left open is OI-795.
