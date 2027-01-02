# What a new user meets on the way through every screen (OI-772)

Execution mode: inline. Blast radius: account (the sign-in screen and onboarding's provider). App code only: no migration, no server function, nothing in the plan engine.

On 2026-12-26 a new account went through every screen of the web app at 400 by 860. The founder: before the next app build only what a user notices.

## Three that were broken

1. **A sign-up that waits for the link in the mail.** A bar of four seconds was the only word of it, over a form that still said CREATE ACCOUNT. Now the sign-in step takes its place, with a line that stays: "We sent a confirmation link to …. Open it (look in spam too), then come back and sign in here", and the link to send it again. Only an `info` answer on the sign-up step does this; an error keeps the form, and "change email" starts clean.
2. **"Export My Data" in a browser** did nothing and said nothing: it wrote a temporary file, and a browser has no folder for one. The file comes from memory there (`XFile.fromData`), as the diet plan's PDF does. A failure is said and reported, on the phone too. What is exported does not change.
3. **"Your logs have not finished loading"** on the Progress Review, for the whole first run of the app. `restoring_screen.dart` stops the reload of a new account on the way to onboarding, so no reload ever ended, and all that waits for `ownLogsBackForCurrentUser` waited until the next start. Once the account's rows are in the cloud, one reload runs (`RestoreHealth.firstReload`): the one behind Home's Retry, with all its guards. It asks the server with one request first, does not start beside another reload or while a workout is open, and one that could not run is tried when the app comes back. Before it reads, the reload sends what this phone still owes, for at most eight seconds; a new account has nothing in the cloud that could come back over the plan. (An account that is onboarded a second time and still has an old plan there gets the two merged, as at every start before; only a test reset makes such an account.) The second attempt after ten seconds ends in it too. When both fail, the next start does it, as before. Off: the two switches of the retry, `disable_restore_auto_retry` and `disable_restore_honest_result`.

## Looks

| Where | What | Now |
|---|---|---|
| Fifteen fields in a box of their own (coach, search, weight, stats …) | a second frame and a second fill inside the box: `border: InputBorder.none` does not take away the theme's enabled and focused borders | `.bare`, one extension; a test keeps the old way out |
| A snackbar without colours of its own | Material's cream bar | the app's card, in the theme |
| A hint without a colour | as bright as text | dim, in the theme |
| Log food, log hydration | the drag bar stood at the left, in the title's row | `SheetHandle`, a line of its own in the middle; the title stands in the middle too |
| Health Sync | a sheet as tall as the page with one line in it | as tall as its card |
| Mission brief | grey letters on the gold button; a stray arrow in "The one who can → is you" | dark letters; no arrow |
| Profile | the section labels and the weekly report started left of every other card; two white lines around an open Danger Zone; "Coach's P…" | one edge; no lines; two lines for a badge's name |
| Train's top card | the week's word cut to "Ba…" beside a longer name | two lines when needed |
| Template builder in a desktop browser | Flutter's own handle over the red ✕ | the long press moves a card on every platform |
| The stats step of the sign-up | BACK and CONTINUE stood in the middle of the page | at the bottom, as on the other steps |
| Home, Nutrition, the referral line of the sign-up | a card wider than its neighbours; NON-VEG glued on PROTEIN; one line at the left among centred ones | in line; a gap; centred |
| Coach | "0/7" twice | the field speaks up for the last three messages only; the header counts all |

## Words

"Install AVYA"; the stats step says on the page that body fat is optional and can be added in Edit Profile (a snackbar said it on the way out, stood over the next step's CONTINUE, and promised a scan that does not exist); "An invite code works in your first 7 days."; Profile's invite row says what the sheet says (the friend gets 7 days); a new code says 7 days, not 6; the privacy page names weight beside steps and sleep; "17 Jan 1995"; "1164 KG VOLUME".

The coach card's **protein cheat sheet** names only foods the user eats, by the profile's food type, with the numbers of the app's own food list (it said 3 eggs = 18g and a scoop = 25g; logging them gives 19.5g and 24g). A test holds each number to the list.

A start with nobody signed in threw inside `MessageLimitNotifier.pruneOld`: no box, nothing to tidy.

## Not here

A change of the profile in the very seconds of this reload can be put back by the cloud's older row, as at every start: the profile has no mark for what is not sent yet. That is an edit in Edit Profile, and of a weigh-in the profile's weight and the targets that follow it (the weigh-in itself stays, and the next one sets the profile right). Meals and workouts have a mark.

The fonts from Google (OI-773). A template's rest times (OI-771, its own branch). The version line on Profile stays until the store launch.

## Tests

`sign_up_confirmation_notice_test`, `restore_health_test` ("a first reload"), `reload_after_onboarding_test`, `share_user_data_export_test`, `protein_cheat_sheet_test`, `new_user_walk_details_test`, one case in `message_limit_cache_test`. On 2026-12-27 a second new account went from the sign-up to the Progress Review in a web build of this branch: the lasting line, the export as a file, one reload right after I COMMIT, and the review asked the server in the first run. (That build started the reload without the retry's guards; they came with the first plan review.)
