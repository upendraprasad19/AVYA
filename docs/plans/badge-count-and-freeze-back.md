# The badge's count, and the freeze that came back (OI-696, OI-681)

Branch `badge-count-and-freeze-back` · tier L (platform files) · execution mode: inline · diagnose `docs/diagnoses/2026-12-28-badge-count-and-freeze-back-9e41b6.md`

## 1. What a user sees today

- The morning push says "You've completed 50 workouts", Profile says 50, and the 50-workouts badge is locked. It counts only the days this phone holds: after a deleted workout, or on a phone whose restore brought fewer days, that is less.
- A missed workout is moved to today. The freeze that was spent on the missed day comes back, the number on Home goes up, and nothing says so. Until OI-674 the sheet said "Your Streak Freeze is back."; since then the server decides, and its answer comes after the sheet has closed.

## 2. The change

1. `BadgeService._checkAll`: the count is the larger of `total_workouts_done` and the completed days on this phone. The total is what the rank rule, Profile and the push read; it never falls. The days still count when they are more: the next completion lifts the total to them anyway. A badge that somebody holds is never taken away (unchanged).
2. `StreakProgressService.adoptServerRow`: a refund first takes back a "used" notice that nobody has seen (unchanged). What is left over is a freeze whose loss the user was told of; it is counted in a new local field, `streak_freeze_just_back_count`.
3. `streakFreezeNoticeFromProgress`: with no "used" notice waiting, that count gives "Your Streak Freeze is back." or "2 Streak Freezes are back.". A "used" notice comes first and says how many are left now, the returned one included; the waiting count then goes with it, because the two sentences together would contradict each other.
4. Home already takes the notice at every answer of the server (`freezeCacheTick`), at its first build and after a restore, and clears it as it shows it. The one clearer clears the new field too; so does the cold start, for a notice a past session never showed.

The sheet's own sentence stays for the way back (the device switch), with the same words from one constant.

**Any refund is told**, not only a moved workout: the server also gives a freeze back when another device turns out to have done that day's workout. That is the same good news, and it was silent too.

**What a user sees:** day 1 and week 1: nothing new, there is no freeze spent yet. From the first missed day on: the sentence, once, when the workout is caught up. Free and PRO alike.

**Not changed:** when the server refunds, how many, the cap, the badge numbers (1, 10, 50).

**What can go wrong.** The sentence comes some seconds after the swap (the plan has to reach the cloud first), or at the next opening of the app when it was closed meanwhile: then the answer itself comes at that opening. If the app dies between the answer and Home, the notice is dropped at the next start, as for a spent one.

No switch: nothing is written to the cloud, and both are texts over numbers that exist.

## 3. Proof

`badge_every_tile_can_be_earned_behavioral_test.dart`: 10 in all with 3 on the phone, 50, and 10 days with a total of 9. `streak_settle_behavioral_test.dart` C-B and C-B2: through the real settle with the server's answer, shown once by a listener as Home has it, added up, and only what was told before. 12 breaks in a copy of the tree (the old rule, only the total, whole numbers only, never raised, all of them, not added up, a bad stored value, not cleared, no text, always text, one for many, the smaller number): each turned a test red.

Closes: OI-696, OI-681 (the phone check stands on the founder's page).
