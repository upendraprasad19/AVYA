# A second phone clears itself after the account was deleted (OI-763, part 2)

Execution mode: inline. Tier L (auth). Blast radius: account. App code only: no Edge Function, no migration. Diagnose `c4a96e`.

## 1. What is wrong, for a person

Somebody deletes their account on their phone. Their tablet, still signed in, goes on showing their workouts, meals, weights and photos; at some later tap it falls back to the sign-in screen without a word, and the files stay on it. The same on the phone itself, when the app is closed while the server is still deleting.

## 2. Facts (read and tried 2026-12-26, `main` at 29b71a895)

| # | Fact | Where |
|---|---|---|
| F1 | A renewal the service refuses for good drops the session and says `signedOut` with the reason `sessionExpired`; no network does not | gotrue 2.27.1, `_doRefresh` |
| F2 | The refusal is the same for a deleted account and for a session ended elsewhere: 400 `refresh_token_not_found` | tried on GoTrue v2.195.0 |
| F3 | Asked with the last access token, the service tells them apart: 403 `user_not_found` against 403 `session_not_found`. With a token that has run out: 403 `bad_jwt` | same |
| F4 | A running app renews about 30 seconds before the token runs out, so it still holds a good one when it is refused | gotrue, `constants.dart` (3 ticks of 10 s) |
| F5 | On the native app nobody reacts to `signedOut`: the router asks only when somebody navigates. On the web the page reloads itself | `app_router.dart`, `cross_tab_sign_out.dart` |
| F6 | The app's sign-out clears the boxes, deletes the user's files, ends the session and lets the push identity go, and steps back when somebody signed in meanwhile | `AuthNotifier.signOut`, `TeardownGate` |

## 3. What changes

1. `DeletedAccountWatch` listens to the sign-in library. After a refused renewal it asks the service whose the last token is. Only `user_not_found` clears the phone. Every other answer, and none, changes nothing: what is on the phone and not sent yet stays. (The files of progress photos go at every end of a session, as before; they are copies of what the cloud holds.)
2. Clearing is the app's own sign-out (`leaveDeletedAccount`). The sign-in screen comes first, then the data goes, and when it is gone a line says "This account was deleted. Its data has been cleared from this device." When the sign-out did not finish, or a box could not be wiped, it says that some data may still be on the device and how to remove it. Somebody who signed in meanwhile is left alone.
3. The delete screen notes who asked for the deletion (`account_deletion_asked_by`), after the session was found good and before the request. The service is asked all the same. While the note stands, the answer that the token has run out (`bad_jwt`: nobody can look) is enough; a busy service, too many questions or a page that is not the service is not. An answer that the account is there, from the server or from the sign-in service, or a renewed session, takes the note away. A 401 of the server is no such answer: a second try after a deletion that worked, and whose answer was lost, is told the same. While the delete screen waits for its answer the watch stands back: that course asks and clears by itself, with the last token when the session was dropped meanwhile. When it ends without knowing, the watch looks at a session that was refused meanwhile.
4. On the web the page reloads only when this is done and the line could be read (four seconds), or after 40 seconds.
5. Off switch: `migrationBox['disable_deleted_account_watch']` (a sign-out empties `configBox`), read again before the clearing.

## 4. What stays

- A phone whose deletion got no answer at all (no network, and the sign-in service silent too), that is then closed for more than an hour and whose session was ended elsewhere meanwhile, is cleared although the account may live: its owner had asked for that, and nobody can be asked any more.
- The same when the server answered 401 and the sign-in service nothing at that moment: the note stands, and a last token that has run out by then is enough.
- What could not be emptied in the two shared boxes (`configBox`, `syncBox`) is reported and not told: they hold settings, not the user's records.
- A second phone that was closed the whole time and is opened after its token ran out (an hour) cannot know why it was refused. It shows the sign-in screen as today; its files stay until the app is removed. Nobody can sign in to them any more.
- Until its token runs out (at most an hour) a second phone in use looks as before.
- A session that merely ended: as today.
- Part 1 of OI-763 (the id in two server tables) stays open.

## 5. Tests

`test/contracts/deleted_account_clears_the_other_phone_behavioral_test.dart`: the real sign-in library over a stub server that gives the answers of F2 and F3; the real sign-out over real boxes, with the files looked at on the disk. `account_deletion_test.dart`: when the note is taken away. `delete_account_screen_test.dart`: the order in the screen (source).

Breaks to run: clear on every refusal; ask with no token; the own sign-out not looked at; the switch not read; the note not compared with the user; the note kept after a renewal; somebody signed in not looked at; another open user not looked at; the closed user not opened at a start; the sign-in screen after the clearing; the page reload that does not wait; the note forgotten with `generic`.
