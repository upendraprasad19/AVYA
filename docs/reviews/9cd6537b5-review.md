---
reviewed_at: 2026-12-23T15:49:02+05:30
staged_against: 9cd6537b5939c7ed949304ace8cfa5c25d1039b8
blast_radius: feature
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 6
verdict: accepted
---

# Code Review — 9cd6537b5 (AS4b-1 landing 1, c8e4f1; base f3ed583d1)

No P0, P1 or P2. Six P3. Every item C1 to C7 of the brief is answered under "Seat notes".

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** lib/features/nutrition/providers/nutrition_provider.dart:476-482 (and 492-506)
- **claim:** The comment, the diagnose doc ("Only the day is watched") and plan D0.3 say a rebuild between a tap and its queued write would drop the tap, so only the day is watched. The same build also watches `restoreCompletedTickProvider` (line 481). A restore finishing between `select()` setting state (line 493) and `logUrine`'s put (it awaits a lock) rebuilds from Hive, reads the old row and shows no colour; the put then lands unseen on screen. The window is milliseconds, so it is a wording and a latent-gap point, not a live bug.
- **verification:** read lines 476-506; `logUrine` is unawaited.
- **suggested-fix:** say in the comment and docs that the tick is also watched and why that window is accepted, or hold the tap in a field until the put resolves.
- **status:** fixed: the comment, the diagnose doc and plan D0.3 name the restore tick (once a start) and that its window is accepted.

## Finding 2 — P3 — function_exception_swallow
- **file:line:** lib/features/home/providers/home_provider.dart:947-950
- **claim:** The new `ref.invalidate(userProfileProvider)` is bare. Its siblings in the recompute branch go through `invalidateProfileDerivedSurfaces`, which guards each entry (profile_surface_invalidation.dart:39-52). `ConversationalLogHandler._logWeight` awaits `logWeight` outside its try (conversational_log_handler.dart:131), so a throw here after the put would be reported as a failed save and invite a re-save. A Notifier's own ref outlives the sheet and the handler, so it can only throw on container disposal.
- **verification:** compare the two branches; read the handler.
- **suggested-fix:** wrap in try / catch like the recompute branch, or note why not.
- **status:** no change: `weightLogNotifierProvider` is not autoDispose, so its ref lives as long as the root container, which the app never disposes; the rest of `logWeight` uses the same ref unguarded.

## Finding 3 — P3 — blast_radius_mismatch (coupling)
- **file:line:** lib/features/nutrition/providers/nutrition_provider.dart:479-480
- **claim:** `urineColorProvider` now depends on `calendarWeekProvider` building. If the week build throws, the colour provider throws, and `HydrationSaveNotifier.save` (`ref.read(urineColorProvider)`, line 513) throws with it. Before, the colour was independent of the schedule. The week build only throws on the same unreachable conditions as the rest (the '<anon>' case returns early before both reads), so this is a coupling note, not a defect.
- **verification:** read CalendarWeekNotifier.build (home_provider.dart:66-95) and save().
- **suggested-fix:** none needed; optional `try` around the select read.
- **status:** no change, as suggested: the week cannot throw where the colour does not return first.

## Finding 4 — P3 — docs (false statement)
- **file:line:** docs/diagnoses/2026-12-23-water-target-and-colour-kept-stale-c8e4f1.md symptom (2) and table row "weigh-in, told to the coach"; docs/plans/athlete-state-as4b1-daily-water.md D0.2
- **claim:** "A weight told to the coach never refreshed the profile" / "never refreshed `userProfileProvider`". Before this diff `logWeight` already called `invalidateProfileDerivedSurfaces` (which holds `userProfileProvider`) whenever the weigh-in recomputed the diet targets (home_provider.dart:945-947, unchanged context). The chat path missed the refresh only when no recompute ran. The code change is right; the sentence overstates.
- **verification:** `git show f3ed583d1:lib/features/home/providers/home_provider.dart | sed -n 940,950p`; profile_surface_invalidation.dart:19-27.
- **suggested-fix:** "did not refresh it unless the weigh-in also recomputed the targets".
- **status:** fixed in the diagnose doc (symptom 2 and the table) and plan D0.2.

## Finding 5 — P3 — tests
- **file:line:** test/contracts/water_target_refresh_behavioral_test.dart:118 and 211-223; test/contracts/water_target_typing_test.dart:130-144
- **claim:** (a) `expect(c.read(userProfileProvider)['current_weight_kg'], 90.0)` is vacuous: that provider was never listened to, so `read` builds it fresh from Hive. It pins nothing about the invalidate that moved from the sheet into `logWeight`; only the water number does, through the select. (A mutant that dropped the profile refresh but invalidated the water provider instead would still need the select to fail; mutant 5 below shows the water assertions do catch it, so the loss is small.) (b) "a new day starts without one" deletes the real-day key before the week moves, so it proves the rebuild happens, not that the new IST day's key is read (the clock stays fixed). (c) the unchanged-SAVE test waits 10 x 25 ms for a write that would be real disk I/O; a slower write would pass the absence checks. The coordinator's mutant 9/10 shows it does go red without the fix on this machine.
- **verification:** read the tests; ran mutants below.
- **suggested-fix:** listen to `userProfileProvider` before the weigh-in; wait on a condition for (c).
- **status:** (a) fixed: the test listens to the profile provider before the weigh-in. (b) no change: the key uses the real clock, which has no test seam here; the test states what it simulates. (c) no change: an absence can only be waited for, and the mutants that write do turn it red.

## Finding 6 — P3 — behaviour (accepted choice, say it)
- **file:line:** lib/features/home/widgets/water_quick_sheet.dart:483-489
- **claim:** SAVE TARGET with the opened number closes the sheet silently (no "Target updated"); a user cannot pin today's worked-out number as their own, and `widget.currentMl` is a snapshot from opening, so after a restore underneath, typing the old number is treated as unchanged. Intended by the diagnose doc; named here so the founder sees it. The rest-day tip rounds with `toStringAsFixed(1)` (3150 ml reads "3.1 L" or "3.2 L" by float), fine for "about".
- **verification:** read the sheet and `_openEditTarget` (null result returns at once).
- **status:** intended (D0.5), and named to the founder on the board. "About" covers the rounding.

## Founder triage notes
Accepted by the author under the founder's delegation (2026-12-16): six P3, three fixed, three answered; GitHub's checks were green on the reviewed commit, and check the fixes again before the merge.

## Tuning entry
- **2026-12-23** - blast-radius feature - 6 findings; 0 false_alarm; tuning: none (all P3; new check: a "vacuous read of a never-listened provider" pattern in a test that asserts a refresh).

## Seat notes
Result lines:
- C1 OK. Writers: weight sheet and coach both go through logWeight (refresh now inside it); Edit Profile, `switchGoal` and the recompute branch invalidate `userProfileProvider` (profile_surface_invalidation.dart:19-27, edit_profile_screen.dart); restore via the tick; the user's own target is read from the box and its sheet already invalidates (water_quick_sheet.dart:66). No cycle: UserProfileNotifier.build watches only the token (profile_provider.dart:98-105); calendarWeekProvider does not watch the water or urine providers. No storm: the select record dedups, 3 fields. Anon: both providers return before the new watches. Sign-in on a device with no workout history does not bump the tick (OI-728), but the token flip rebuilds the profile provider, so this adds no new gap.
- C2 OK, one wording point (F1, F3). IST: `stripWeek` uses `istMidnight(nowWall())` and the key `istDateStr(DateTime.now())`: the same IST day on a phone east of India (the test clock differs only in dev). Midnight: rollover invalidates `calendarWeekProvider` (day_rollover_service.dart:382), the select changes, the colour rebuilds. Empty week: `firstOrNull` null, stable, no throw. A failed `logUrine`: state stays as before (unchanged behaviour). Hydration SAVE reads the live state, as before.
- C3 OK (F2). Wrote false: no refresh, nothing changed. Sheet: its removed invalidate was after `if (!mounted)`; the new one runs earlier, inside `logWeight`, nothing on the sheet's path reads the profile in between. Recompute path unchanged.
- C4 OK (F6). Own target set, unchanged: null, keeps it. Reset: unchanged path. + then - back: equals, null. Not set: null, stays on the formula. Target changed underneath: snapshot, see F6.
- C5 OK. Words "about X.Y L"; one read at opening through `ref.read`; all rest rows share the sheet and the one target; the only other "3L" text in lib/ is gone (grep).
- C6 Tests: not vacuous on the five fixes; F5 for the gaps. Not zone dependent (the dates are literal and local); the key helper reads the real clock twice, a flake only within milliseconds of IST midnight. Mutants of my own, in seat_cr, none of mut0.py's: 
  1. rest tip `toStringAsFixed(1)` to `(0)`: red (train_logged_so_far_behavioral_test, 1 failure).
  2. urine select `isToday` to `!isToday`: red (1 failure).
  3. urine tick watch to `.select((t) => 0)`: red (1 failure).
  4. logWeight else-branch `invalidate(userProfileProvider)` to `invalidate(weightHistoryProvider)`: red (2 failures).
  5. same line to `invalidate(waterTargetProvider)` (import added in the copy): red (1 failure: "a weigh-in moves it at once"), so the profile refresh is pinned, through the water number.
  The first attempt at 4 with `waterTargetProvider` did not compile (not imported in home_provider.dart); I re-ran it with an import. The copy was restored (cmp equal to the worktree).
- C7 Diagnose doc, SoT, flow, CLAUDE.md, plan, record: false statements only F4 (and F1 wording). Checked: writer and reader file:line in the diagnose doc (874, 107, 76, 492, 1863, 470, 6, 481) all hit; every SoT `line_range` of the six touched files maps through the diff hunks to the new value (script, 69 cites; the only two that differ are the deliberate re-cites of waterTargetProvider 1863-1878 and waterGoalMetProvider 1882-1883, both correct); the rest_day_sheet entry 6-60 sits inside the method (ends 93), bounds fine. The registry prose "lines 400 / 412 / 467 / 493" for the health writes was already stale before (422 / 435 / 500 / 526 now), untouched, not this diff's.

Not done: no whole-app run, no device run, no full suite, no Deno, no check of the other 14 tests in the two touched test files beyond the new tests, no read of OI-728's body, no run of the repo's own gates; mutants 1 to 5 each ran only the named test file, not its neighbours.
