# Referral invite link: one universal URL for web, Android and iOS (OI-682)

Status: PARKED 2026-12-13 (founder): built after the iOS launch (OI-682). OI-686 ships the
bold code and the paste of the whole message first. Review 1 ran on this draft; before this
plan is built it must absorb its findings: (1) `clearAllData` DOES clear `configBox`
(`user_repository.dart:1302`), so the stash and the referrer-done flag need `migrationBox` or a
stated lifetime, and the TTL must use Play's install timestamps; (2) an auth-exempt `/i/:code`
route skips the splash, so Supabase is not started and a signed-in user reads as signed out:
stash first, then `ensureSupabaseReady`; signed-out users go to `/sign-in`, not `/onboarding`;
(3) ADR-0022: a store build shows no website link (`PurchaseMode.showsWebLinks`), founder call;
(4) `confirm_web_redirect_test.dart` uses `rewrites.single`; Vercel headers match the request
path; CSP needs `font-src`; (5) the Flutter service worker may cache `invite.js`; (6) web
needs a `*_web.dart` / stub pair for `replaceState` and a consumer for a signed-in user;
(7) unawaited Hive writes need an error sink, an SoT registry entry is owed; (8) the 7-day
TTL is a staleness guard, not the server's window (that runs from signup); (9) the invite
sheet has its own apply path; (10) one `autoVerify` filter per path is fine; (11) the JS test
needs a CI runner, copy goes to `referral_copy.dart`; (12) decide the plugin and the App
Store pasteboard wording in the plan. Original header: Execution mode (§4.12.7): **inline**, one worktree
(`referral-universal-link`), one PR. Founder decisions 2026-12-13: domain
`app.icanbefitter.com/i/<CODE>`; iOS = own landing page + one-tap Paste (no vendor);
signed-in tap = prefilled apply sheet, one APPLY tap.

## 1. Goal and non-goals

A friend invited with a code gets it applied without copying or typing, on web, Android and
iOS. One permanent design. Non-goals: reward amounts, the `redeem-referral` rules (a defect
found there is filed as its own OI). The server stays the ONLY judge; nothing here applies a
code on the client.

## 2. Facts verified against the code (2026-12-13)

| Fact | Where |
|---|---|
| The stash is memory only (`Notifier<String>`, `build() => ''`), AUTH_INVALIDATION_EXEMPT | `lib/features/auth/providers/referral_code_stash_provider.dart:17-25` |
| Stash writer: Welcome field `onChanged` only | `lib/features/onboarding/screens/welcome_screen.dart:300-303` |
| Stash reader + clear: `completeOnboarding`, `resolveReferralCode(stash, userMetadata)`, stash wins | `lib/features/onboarding/providers/onboarding_provider.dart:193-201, 701-714` |
| Sign-up form passes its own field to auth metadata `referral_code`; sign-in does NOT redeem (c7b4d2) | `auth_provider.dart:436-454`, `sign_in_screen.dart:220, 1109` |
| Manual path: `ApplyReferralSheet` (`_format` = `^AVYA-[A-Z0-9]{8}$`) -> `ReferralRepository.redeem` -> `redeem-referral` | `apply_referral_sheet.dart:34`, `invite_friends_sheet.dart:122-146` |
| Share text writer | `invite_friends_sheet.dart:165-172` |
| Play URL constants: `AppConstants.playListingUrl`; a second literal in Rate App | `app_constants.dart:194`, `profile_content.dart:591` |
| Android: an `autoVerify` App Link filter exists for `app.icanbefitter.com` path `/confirm` only | `AndroidManifest.xml:76-84` |
| `web/.well-known/assetlinks.json` live, 5 fingerprints; `vercel.json` rewrite excludes `.well-known/` | `web/.well-known/assetlinks.json`, `vercel.json` |
| Web captures `Uri.base` BEFORE GoRouter for recovery and confirm links | `lib/main.dart:105-135` |
| Router exempts `/confirm` and `/reset` from the auth redirect by name | `app_router.dart:748-770` |
| There is NO `ios/` directory | repo root |
| Server code: `AVYA-` + 8 of `[A-Z0-9]` (random), format check is step 1, auth required | `redeem-referral/index.ts:46`, migration 186 |

## 3. Design

### 3.1 The link and the landing page
`https://app.icanbefitter.com/i/<CODE>` (CODE uppercase, `^AVYA-[A-Z0-9]{8}$`).
Static files in `web/` (copied into `build/web` by `flutter build web`): `invite.html`,
`invite.js`, `invite.css`; `vercel.json` gets a rewrite `/i/:code` -> `/invite.html` placed
BEFORE the catch-all, plus a `headers` entry for `/invite.html`: strict CSP
(`default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'`),
`Referrer-Policy: no-referrer`, `X-Content-Type-Options: nosniff`. The page runs on the web
app's origin (founder choice), so it renders the code with `textContent` only, builds every
URL from the REGEX-VALIDATED code, and loads no third-party script.
Behaviour, by one pure function `routeFor(userAgent, code)` in `invite.js`:
- invalid code -> a plain "this link is not valid" page, no redirect;
- Android -> `AppConstants.playListingUrl` + `&referrer=` + `encodeURIComponent('avya_ref=' + code)`
  (Play steering, ADR-0022: Android never goes to the web app);
- iOS -> on the button tap: `navigator.clipboard.writeText(code)` (user gesture, no prompt),
  then the App Store URL (constant, empty until a listing exists: the page then says
  "iOS app coming soon", keeps the code visible with a copy button);
- everything else (desktop) -> `/?ref=<CODE>` (the web app; see 3.4).
Every branch shows the code and a COPY button, so the manual path always works.

### 3.2 One persistent stash, one parser
New pure file `lib/features/auth/services/invite_code.dart`: `parseInviteCode(String?)`
(trim, uppercase, `^AVYA-[A-Z0-9]{8}$`, else null) and `InviteCodeSource`
(`link`, `installReferrer`, `iosClipboard`, `typed`). `ReferralCodeStashNotifier` keeps its
`String` state and API (`setCode`, `clear`) and gains a durable copy in the SHARED
`configBox` key `referral_invite_stash` = `{code, captured_at_ms, source}` (device level on
purpose: it is written BEFORE any account exists; never `MigratedKey`, never pushed, wiped
by nothing at sign-out). `build()` reads it back and ignores an entry older than 7 days (the
server's own window) or malformed (never throws). `clear()` removes both. A typed value that
is not (yet) a valid code stays memory-only so a half-typed field is never persisted.
The Welcome field and the sign-up form field are SEEDED from the stash (today nothing reads it).
`resolveReferralCode` and the c7b4d2 order are untouched: redeem still runs only after the
`users` row exists, through `ReferralRepository.redeem`.

### 3.3 Android
- **Installed (App Link):** manifest gets a second `autoVerify` filter, `pathPrefix="/i/"`
  on `app.icanbefitter.com`. New route `/i/:code` exempt from the auth redirect (as
  `/confirm`) -> `InviteLinkScreen`: parse; invalid -> Home/Welcome with a one-line notice;
  signed out -> stash(source `link`) and go to `/onboarding`; signed in and onboarded ->
  go Home then `ApplyReferralSheet.show(context, initialCode:)` (the sheet's field
  prefilled, the user taps APPLY, the server decides and shows its normal reason);
  signed in, not onboarded -> stash and let the redirect continue.
- **Not installed (Play Install Referrer):** `InstallReferrerCapture.run()` called once from
  startup on Android only (never web/iOS): reads the referrer, parses `avya_ref=<CODE>`,
  stashes it (source `installReferrer`) and records `configBox['install_referrer_done_v1']`
  on a definite answer (found OR no referrer); a transient service failure retries at the
  next launch, at most 5 times. Reader: the `play_install_referrer` plugin if it builds on
  our AGP/Flutter (3.41.4) and is maintained (the older `android_play_install_referrer` is
  discontinued), else a ~40-line MethodChannel over Google's `installreferrer:2.2` library.
  Decided in review 1, after reading the package. Limits (stated in the user-facing
  verification record): Play installs only, the value is available 90 days and is read once.

### 3.4 Web
`main.dart` step 7 (same timing rule as steps 5 and 6): `InviteLinkDetector.detect(Uri.base)`
reads `ref` from the document query, validates it, stashes it (source `link`) and removes
`ref` from the address bar (`history.replaceState`) so it is not re-captured or shared.
The stash is in IndexedDB, so it survives the Google OAuth redirect and a reload.
A web signed-in user who opens the link gets the same prefilled apply sheet as 3.3.

### 3.5 iOS (contract now, client half blocked)
There is no `ios/` project, so the iOS client half cannot be built or tested. Delivered now:
the landing page's iOS branch (3.1), the `InviteCodeSource.iosClipboard` value, and the
stash/parse API the iOS half will call. Specified, NOT built, ledgered `upstream_blocked`
(`reopen_when: an ios/ project exists`): `web/.well-known/apple-app-site-association`
(`/i/*`, needs the Apple team id), the Associated Domains entitlement, and a first-launch
"Paste invite code" control built on `UIPasteControl` (no system prompt; a silent
programmatic read raises one on iOS 16+; reading `changeCount` needs no permission).
App Store Review wording on pasteboard use is NOT verified yet: check in review 1.

### 3.6 Share text
`_share` builds `...Use my code $_code within 7 days -> 7 days of PRO, free.\n\n<link>` where
link = `https://app.icanbefitter.com/i/$_code`. The code stays visible. One URL, no platform
branching in the app.

## 4. Security (§4.4 rules 9, 16, 17)
- The code in a URL is a bearer value, already shown in plain text in the share message;
  the unguessable 8-char body and the server checks (format, expiry, self-referral, the
  7-day signup window, one redemption, paid friend refused) are unchanged and remain the
  only gate. Nothing here calls `redeem-referral` except the existing user-tapped paths
  (typed/prefilled APPLY, and `completeOnboarding`).
- No auto-apply on a link (a forwarded link must not spend a user's single redemption).
- A forged `referrer` or `?ref=` only prefills a code; a bad value fails the regex and is dropped.
- Landing page: `textContent` only, validated code only, CSP, no third-party script, no
  analytics, no cookies, no API call. Vercel logs the request path (the code), which is not a secret.
- The code is never logged or sent to telemetry by the new client code (counts and types only).
- No secret enters the client or the page.

## 5. What we can and cannot guarantee
Play Install Referrer: Play installs only; 90 days; one read; a reinstall changes it; a
sideloaded or non-Play install gives nothing. Internal-testing installs may not carry
`referrer`: NOT yet verified, the device check says what it observed. iOS: one tap, never zero
(fingerprint matching is probabilistic and privacy-hostile and is not built). The server's
7-day signup window still applies: a friend who signs up on day 10 is refused, as today.
A stash older than 7 days is ignored.

## 6. Verification
Behavioural tests (each one mutated, §4.4 rule 21, the mutation recorded):
- `test/contracts/referral_invite_stash_behavioral_test.dart`: persist -> new notifier reads
  it back; older than 7 days ignored; malformed ignored; `clear` removes both; typed partial
  not persisted; **stash ordering regression**: with a persisted stash and a fresh container,
  `resolveReferralCode` still picks the stash and `completeOnboarding`'s path clears it only
  after capture (the c7b4d2 order).
- `invite_code_test.dart` (parser table), `install_referrer_parse_test.dart`,
  `invite_link_detector_test.dart` (web query), `invite_link_screen_test.dart` (signed out /
  signed in / not onboarded / invalid), `apply_referral_sheet_prefill_test.dart`.
- Landing page: `test/web/invite_route_test.js`-style Node/Deno test of `routeFor` (Android,
  iOS, desktop, invalid, hostile strings) + a Dart pin that the Play URL in `invite.js`
  equals `AppConstants.playListingUrl`, that `vercel.json` has the rewrite before the
  catch-all and the CSP header, and that `invite.js` never uses `innerHTML`.
- Manifest/assetlinks pin: the `/i/` filter exists with `autoVerify`.
Real-device record (founder): fresh Android install from the link; Android with the app
installed; web (Chrome desktop and Android Chrome, incl. Google sign-in); iOS marked
BLOCKED until a device and an `ios/` project exist, never claimed passed.

## 7. Rollout and switches (§4.6)
New paths sit behind `configBox['disable_referral_invite_link']` (reads: the stash
persistence, the detector, the install-referrer run, the route handler; unreadable = ON),
old behaviour (in-memory stash, plain Play URL in the share text) byte-identical when set.
Merge to `main` auto-deploys the web (Vercel builds `main`), so the landing page goes live
at merge: **needs the founder's explicit go before the merge** (no prod deploy without it).
The Android filter and the referrer read reach users with the next APK (founder builds).
`assetlinks.json` must list the PLAY APP SIGNING certificate: founder confirms in Play
Console (not verifiable from here); an unverified App Link degrades to the landing page.

## 8. Open questions for review 1
1. Plugin vs own channel for the install referrer (read the package, AGP, Flutter 3.41.4).
2. Should the stash be cleared when a signed-in account that already finished onboarding
   reaches Home (a leftover code must not be redeemed by a LATER new account on this device)?
   Lean yes, inside the 7-day TTL.
3. App Store pasteboard wording (3.5).
4. Is one switch enough, or does the landing page need its own off-switch (a `vercel.json` revert)?
