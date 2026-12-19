# Phone checks only the founder can run (coach / app one-rule work and the food and sign-out programme)

Written 2026-12-05 at the close of OI-538 (board row c3). Nothing here can be proven by a test or by the server: each
item needs a real phone (or browser) and a signed-in account. Each check names the switch or issue that waits on it, so
a pass lets that item be removed. Sources: the device-check sections of the plans in `docs/plans/`.

All server pieces below are already live. Items marked **APK** need the next Android build from `main`.

## A. Coach and app one rule (OI-538)

### Landing 1 (pause, Travel Mode and copy week removed; live)
1. Ask the coach in one chat turn to pause the plan. It must say it has no such action. (Live check of the removal; the
   server bundle holds no pause tool.)

### Landing 2 (honest results; APK)
2. Ask the coach to reshuffle the week and, before tapping APPLY, complete the workout on one of the target days. After
   APPLY a message names the day left out, and the amber "Applied in part" pill stays in the chat for 30 minutes.
3. Train, SCHEDULE a template on a completed day and a free day together: one line for the skipped day, one for the day
   scheduled.
4. Ask the coach for a hotel workout over a day it had moved earlier: the preview shows that day as a new day, with no
   "replaces".
5. Ask the coach for a 3-day split and apply it, close and reopen the app, then ask it to schedule the split on three
   days next week: a different day on each date, shown in Train.
6. Train, MY TEMPLATES lists the days of a split created after this build together, in the coach's order.
7. Ask the coach to create the same split again: it says the name already exists. Template Builder, save a new template
   under an existing name: it says the name already exists.

### Landing 3c, recent actions (APK; waits OI-551)
8. Schedule a template on a completed day plus a free day, then ask "did that work?": the coach names the day left out
   and why.
9. Dismiss a reschedule card, then ask: the coach says it was not applied.
10. Clear the conversation, then ask: the coach does not mention it.

### Landing 3d, what the coach says and is told (APK; waits OI-552 for 3 to 5 and 7, OI-556 for 6, 8, 9 and 10)
11. A build with no purchase UI: "how much is PRO?" gives no price, no "upgrade" and no "buy".
12. A profile with no targets: "what's my target?" asks to finish the profile and gives no 2400.
13. "Log 3x10 at 60 on [today's first planned exercise]" by name: one card, that exercise.
14. "Make me a push day with bench press and overhead press": the template's exercises show their images and history.
15. "Swap [planned exercise] for dumbbell bench press": swapped, and the card names it.
16. A long question gets a reply of about 100 words or fewer.
17. "Build me a 3-day split": one short question to confirm equipment and days from the profile, then the build.
18. A meal or form photo (PRO): a reply of 60 words or fewer, the main point first, at most one question.
19. A pasted full workout with sets ("bench 3x8 at 60, rows 3x10 at 40"): the log card, not a /LOG redirect.
20. "I finished my workout" with nothing logged: one short question, never a list of exercises, sets and weights.

### Cart Auditor (live; waits OI-555)
21. A PRO account runs the Cart Auditor once: a score ring, green and amber rows and swap lines show.

### Landing 4, server jobs and rules (APK for the app half)
22. A rest day: no 8 pm streak push and no 9 pm push.
23. A 20-rep push-up day after an 18-rep day: the receipt shows PR, and the coach's "my push-up PR" says 20 reps.
24. Profile rank: service days count from onboarding, and the coach's next-rank time equals the rank chip's.
25. Reports: "Nutrition on target" reads N of M complete days; with no target set it reads "Not judged yet".
26. A free account asks the coach for an exercise's history: it answers.

## B. Food logging and sign-out programme (plan `docs/plans/2026-12-01-signout-foodlog-followups.md`)
27. Step 3 (OI-557, OI-212): on a second device, sign in and restore: a custom food made on the first device is found
    by the food search and marked "Yours". On one device with two accounts, account B's search never lists account A's
    custom food.
28. Step 3b (OI-568, OI-570): with one test row approved for the library on account A, after A's launch and sign-out,
    account B's exercise library and swap picker never list it.
29. Step 4a (OI-578): tap a custom food in Your foods: the sheet opens prefilled; change the calories, save, restart the
    app: the Search tab shows the new value. Rename it and create a food with the old name: both exist.
30. Step 4b (OI-583): delete a custom food from its edit sheet, close and reopen the app: it is gone from Your foods and
    from the Search tab; after the next sync the cloud row is gone too.
31. Step 5a (OI-558 item 5): Log Food, SEARCH, All: the LOGGING TO chip shows the slot; change it, log a food, and the
    food lands in the chosen slot.
32. Step 5b (OI-584): log a two-food meal by AI, tap MOVE, move one food: the day total is exactly unchanged, also
    after a relaunch.
33. Step 6a (OI-586): add a custom food with a blank protein: the sheet and the Search row say unknown, and logging it
    names the unknown value; after a restore on a new device it is still unknown.
34. Step 6d-i (OI-617): log an own food with a blank protein, open its entry in Edit Macros: protein is blank with the
    hint and the caption; change only the calories and save (protein is not rewritten); type a protein and save (it
    stops reading unknown); move it and split it; look at the slot chips on a small phone.
35. Steps 9 and 2 (OI-540, OI-561, OI-562, OI-566): iPhone Safari opens
    `app.icanbefitter.com/#/home` with a saved sign-in and reaches Home (not the sign-in screen); repeat after closing
    and reopening Safari several times; the same on Android Chrome and desktop with a refresh on an inner screen and on
    `/#/restoring`; both password-recovery link shapes; a web sign-out with a restore running on two tabs leaves no
    `Box not found` console line and signing in again works at once; after a start slower than 12 s with a saved sign-in
    on an empty store (cleared site data), an address-bar visit to a gated address ends at the restore screen, not
    onboarding (OI-561).
36. OI-564 (OI-576): with sync running, sign out and sign in as a second account: the second account's coach and
    notification settings show none of the first account's data.
