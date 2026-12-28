# The badge's count, and the freeze that came back (OI-696, OI-681)

Branch `badge-count-and-freeze-back` · tier L (platform files) · execution mode: inline · diagnose `docs/diagnoses/2026-12-28-badge-count-and-freeze-back-9e41b6.md`

## 1. What a user sees today

- The morning push says "You've completed 50 workouts", Profile says 50, and the 50-workouts badge is locked. It counts only the days this phone holds: after a deleted workout, or on a phone whose restore brought fewer days, that is less.
- A missed workout is moved to today. The freeze that was spent on the missed day comes back, the number on Home goes up, and nothing says so. Until OI-674 the sheet said "Your Streak Freeze is back."; since then the server decides, and its answer comes after the sheet has closed.

## 2. The change

1. `BadgeService._checkAll`: the count is the larger of `total_workouts_done` and the completed days on this phone. The total is what the rank rule, Profile and the push read; it never falls. The days still count when they are more: the next completion lifts the total to them anyway. A badge that somebody holds is never taken away (unchanged). The total is never lowered either: a workout that is deleted and done again on the same day counts twice in it, so a badge can come that much earlier, together with Profile and the push.
2. `StreakProgressService.adoptServerRow`: a refund first takes back a "used" notice that nobody has seen (unchanged). What is left over is counted in a new local field, `streak_freeze_just_back_count`.
3. `streakFreezeNoticeFromProgress`: with no "used" notice waiting, that count gives "Your Streak Freeze is back." or "2 Streak Freezes are back.". A "used" notice comes first and says how many are left now, the returned one included; the waiting count then goes with it, because the two sentences together would contradict each other. With no freeze left (a long break sets the stock to 0) nothing is said, and the count is dropped.
4. Home already takes the notice at every answer of the server (`freezeCacheTick`), at its first build and after a restore, and clears it as it shows it. The one clearer clears the new field too. The cold start's clean-up looks only at the "used" flag, as before: a freeze that came back while the app was closed or starting is told at the next Home.

The sheet's own sentence stays for the way back (the device switch), with the same words from one constant.

**A refund that raises the stock is told**, not only for a moved workout: the server also gives a freeze back when another device turns out to have done that day's workout, or had moved it away in time. That is the same good news, and it was silent too. A refund that only takes back a "used" notice nobody saw, or that is spent again in the same answer, changes nothing for the user and stays silent.

**What a user sees:** nothing new until the first missed day that a freeze covered (day 1: none; week 1 at the earliest). From then on the sentence, once, when that workout is caught up. Free and PRO alike. The badge: whoever holds all their days on one phone sees no difference.

**Not changed:** when the server refunds, how many, the cap, the badge numbers (1, 10, 50).

**What can go wrong.** The sentence comes some seconds after the swap (the plan has to reach the cloud first), or at the next opening of the app when it was closed meanwhile: then the answer itself comes at that opening. An answer that never arrives (no network at that moment) takes the sentence with it: the server names a refund once, and the number on Home is right all the same. The markers in the ledger could be compared as `lostSpends` does for a spent one; for a sentence about good news that is not done. And when a "used" notice of a past session waits beside it, the cold start clears both.

No switch: nothing is written to the cloud, and both are texts over numbers that exist.

## 3. Proof

`badge_every_tile_can_be_earned_behavioral_test.dart`: 10 in all with 3 on the phone, 50, and 10 days with a total of 9. `streak_settle_behavioral_test.dart` C-B and C-B2: through the real settle with the server's answer, shown once by a listener as Home has it, added up, only what no waiting notice took up, and not when it is gone again (C-B3). `streak_freeze_notice_copy_test.dart`: the order of the two texts and every bad stored count. 18 breaks in a copy of the tree (the old rule, only the total, the smaller number, whole numbers only; never raised, all of them, not added up, a bad stored value, not cleared, no text, always text, one for many, told without a freeze, kept when it is gone, the wrong one first, a raw read of either number, an unknown stock taken for one): each turned a test red.

Closes: OI-696, OI-681 (the phone check stands on the founder's page).
