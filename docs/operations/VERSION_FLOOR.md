# The oldest Android version we still support

`public.app_version_policy`, row `android`. A build below `min_supported_build` shows the screen "Time for an update" over the whole app and can only open Play. 0 = nobody. Plan: `docs/plans/android-update-prompt.md`. Every change of the live row needs the founder's go.

## Before raising it

1. The app is in the store. Until then the row stays 0: testers have APKs that Play may not be able to update, and removing one deletes logs that were not sent.
2. A server change really breaks the older builds. A new feature is no reason.
3. The build you are about to require is at 100% on Play, for a day at least.
4. Nobody is left on an APK that did not come from Play.
5. That build still reads what an older one left unsent on the phone ("Your logs are safe").

## Raising it

```sql
UPDATE public.app_version_policy SET latest_published_build = 60 WHERE platform = 'android'; -- what is at 100% on Play
UPDATE public.app_version_policy SET min_supported_build    = 58 WHERE platform = 'android'; -- the oldest that still works
```

The database refuses a floor above `latest_published_build`. The numbers are the part after `+` in the version. Phones see it at the next start or return to the app (they ask at most every ten minutes), or within the hour while it is open. A running workout is not cut off: a phone on which one was started and never finished sees the screen only after the app was closed. A phone without a network is never locked.

## Taking it back

```sql
UPDATE public.app_version_policy SET min_supported_build = 0 WHERE platform = 'android';
```

## Trying it on a phone

Build as usual with `--dart-define=VERSION_FLOOR_ROW=android_test`, install it, raise the row `android_test` in the same two steps, and set it back to 0 afterwards. No user reads that row. Never publish that build: it would not follow the row of the users (it stays open, it cannot lock anybody).

`client_errors` has `version_floor_shown` once per start for each phone that saw the screen.
