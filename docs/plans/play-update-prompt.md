# Android: Google's own update pop-up, once a day (OI-668, the prompt)

Not reviewed yet as a plan of its own; starts when the floor (`android-update-prompt.md`) has landed. Scope approved by the founder 2026-12-09 and 2027-01-01.

Known from review 1 of the joint plan and from the source of `in_app_update` 4.2.5 (5.0.0 needs Flutter 3.44):
- `checkForUpdate` adds its listeners again on every call; without an activity it answers and throws. `completeFlexibleUpdate` never answers, and needs a `checkForUpdate` in the same process first. After a turned phone the answer of `startFlexibleUpdate` can be lost: every wait needs a limit.
- After a killed process the state is `developerTriggeredUpdateInProgress` with `pending`, `downloading`, `downloaded` or `failed`: only `downloaded` shows the restart line, the first two offer nothing.
- The pop-up: once per IST day and version, only on an idle tab, not on top of the notification, promotion or readiness questions, not on the day of sign-up (source to be named).
- The restart line shares the web bar (`WebUpdateBar`), whose question stays: typed text is lost by a restart as by a reload.
- One quiet counter for a check that fails, so a broken integration is seen.
- A release build proves R8 and `compileSdk` 36.
