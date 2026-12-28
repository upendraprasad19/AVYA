---
reviewed_at: 2026-12-28T05:11:08+05:30
staged_against: 1e5e85fdd04ed38253586b6ea7566524754d77ca
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, guard_without_its_mirror, test_green_for_wrong_reason, moved_prose_inserted_lines]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding is terminal
---

# Code Review — badge-count-and-freeze-back (efba8e7d5..1e5e85fdd)

No P0 or P1. The code is right on every path I traced; what is open is three missing pins and some stale words.

## Finding 1 — P2 — test_green_for_wrong_reason
- **file:line:** lib/core/copy/streak_freeze_copy.dart:52-56 (test gap)
- **claim:** "A spent notice comes first" (doc, plan §2.3) has no test. Break B7 (check the back count first, return its text) leaves all 4 test files green (143 pass). That break shows "Your Streak Freeze is back." where a spent freeze is waiting, drops the "N left" text and clears the used flag unseen.
- **verification:** B7 run, `+143: All tests passed`. No test sets `streak_freeze_just_used: true` together with `streak_freeze_just_back_count > 0`; C-B2 sets both but `adoptServerRow` clears the used flag first.
- **suggested-fix:** a copy test with both set: expect the used text, and after `takeFreezeNotice` both are cleared.
- **status:** fixed: the copy test pins the order

## Finding 2 — P2 — test_green_for_wrong_reason
- **file:line:** lib/features/auth/screens/restoring_screen.dart:519-521 (test gap)
- **claim:** The cold-start clear of the back count is pinned by nothing. Break B10 (clause removed, only the used flag tested) is green. Then a back notice that Home never took (app killed, other tab) comes up again at the next start, hours later: harm (b).
- **verification:** B10 run, all green. `streak_freeze_notice_copy_test.dart:435` only checks `clearStreakFreezeNotice()` is present as text.
- **suggested-fix:** a source pin that the condition names `streak_freeze_just_back_count`, or pull the condition into a pure function and test `{back: 2}`, `{back: 'x'}`, `{back: 0}`.
- **status:** fixed another way: the cold start no longer touches the count, so a freeze that came back while the app was closed or starting is told at the next Home; it is shown once because taking it clears it

## Finding 3 — P3 — function_exception_swallow
- **file:line:** lib/core/copy/streak_freeze_copy.dart:53 (and test gap)
- **claim:** A non-finite stored back count is read through `_wholeNumber` (safe), but nothing pins that. Break B14 (`(x as num?)?.toInt()`) is green; `Infinity.toInt()` would throw inside Home's tick listener on every tick, and the notice would never clear. Reachability is low: `adoptServerRow` guards the write and no cloud column carries the field.
- **verification:** B14 green. C-B2 sets infinity, but `adoptServerRow` overwrites it with a finite 2 before any copy read.
- **suggested-fix:** one copy test with `double.infinity`, `double.nan`, `'2'`, `-1`: null, no throw.
- **status:** fixed: null, zero, a negative, text, NaN and infinity in the copy test

## Finding 4 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/badge_service.dart:170-172
- **claim:** `total is num ? total.toInt() : 0` throws on NaN or infinity (the mirror in `adoptServerRow` and `rank_service.totalWorkoutsDone` guard it; the rank one by try/catch). `checkAll` catches it, but then NO badge of any kind is checked or unlocked until the value is fixed (one telemetry row). The old `as int?` threw on any double, so this is not worse than before; reachability is low.
- **verification:** read; B3 shows the 50.0 test pins the double. No test for NaN.
- **suggested-fix:** `total is num && total.isFinite ? total.toInt() : 0`, and one test row with `double.nan`.
- **status:** fixed: `isFinite`, with NaN, text and null in the badge test

## Finding 5 — P3 — writer_reader_drift
- **file:line:** lib/core/services/streak_progress_service.dart:673-677, lib/core/services/streak_settle.dart:553-575
- **claim:** (c) The sentence is lost when the settle answer is lost: the server applied the refund (marker written), the call timed out, the next answer has empty `refunded_now`. Spends have the `unanswered`/`lostSpends` repair, refunds have none. And (d) the words "a refund of a spend the user was already told of" (code doc, naming row, OI text) are not exact: `left < 0` also fires with no used flag when the spend was made on ANOTHER device, so this phone says "back" for a loss it never showed. The sentence is still true; the plan says so in prose (§2 "Any refund is told") but the code doc and the naming row say "told of". Also a spend and a refund of different days in one answer net to zero and say nothing.
- **verification:** read `_adopt`, `lostSpends`, the 209 body (`v_refunded`, :261). Not run.
- **suggested-fix:** name the lost-answer gap and the other-device case in the plan's "What can go wrong"; fix the wording in the code doc and naming row.
- **status:** the words are corrected in the code, the plan, the naming row, the register and OI-681; the lost answer is named in the plan as a limit (the number on Home is right)

## Finding 6 — P3 — moved_prose_inserted_lines
- **file:line:** lib/core/services/streak_progress_service.dart:254-259; docs/sot_registry.yaml:23134; docs/naming_conventions.md (clearStreakFreezeNotice row); test/contracts/streak_freeze_notice_copy_test.dart (message at "NO file under lib/…" says "three notice keys"); lib/core/services/measurement_flags.dart:13
- **claim:** (d) stale words after the change: `takeFreezeNotice` doc says "text for a freeze that was just spent"; the SoT note says "The three notice keys are local-only" and then names a fourth; the naming row for `clearStreakFreezeNotice` lists "flag, count, snapshot" (now four keys); `measurement_flags.dart:13` cites `user_repository.dart:1235` for the configBox clear, which is at 1237 (it was already 1236 at BASE, so one line off before, two now).
- **verification:** `grep -n "three notice\|flag, count, snapshot"`; `grep -n "configBox.clear" lib/shared/repositories/user_repository.dart` → 1237. The SoT line cites of this diff are right: badge 134-206 / 171-172 / 176-179 / 189-194 / 104-117, user_repository shifts +1 after 1064, clearer 1064-1081, copy 1-82 (file has 82 lines).
- **suggested-fix:** one-line edits in each place.
- **status:** fixed: every place named

## Seat notes
- D1: `_checkAll` reads the lifetime total first, then `completedWorkoutDayCount()`; `math.max` of two ints. A stored int, a double (50.0) and a missing value all read right; NaN/infinity throw into `checkAll`'s catch (F4); a negative total loses to the days. Callers: bookkeeping step 6, Home, Nutrition, the Profile cards (their build), coach meal log, imported weigh-in. One now unlocks at another moment only for a user whose total is above the days on the phone: the 10/50 badges come at the next call, not at a workout; the return value of the card calls is dropped, so no toast there. Nothing false found.
- D2: table (fields written; `L = carried + spent - refunded`, `carried` = stored count when the used flag is set, else 0): no spend/refund: no notice write, only the cache keys. spent>0, L>0: used=true, count=L, snapshot=live. spent>0, L=0: used=false, count=0 (spend and refund cancel; nothing said, F5). unshown, spent=0, 0<L: lowered count. unshown, L=0: flag cleared, nothing said. L<0 (with or without the flag): used=false, count=0, back = old finite positive back + (-L). refund with no flag: L=-refunded, back set. Non-finite stored back reads as 0. Return true iff any field changed; the tick goes up once, after the put, so Home's listener sees the write. All branches right.
- D3: bad stored value: `_wholeNumber` makes it unknown (null notice, nothing cleared until a used notice or a cold start; the cold-start test `!= 0` also clears a string, a NaN and a negative); half map (no `just_used` key): reads as not used, back text works; no progress map: null. Repeat: take clears all four keys in one delta before the next read, so no repeat; a failed clear would repeat (as for the used flag, unchanged). F2 and F3 are the gaps.
- D4: no payload builder names the key (`sync_profile.dart:425-448`, `sync_service.dart:2070`); coach snapshot picks named keys; no test lists the notice keys except the ones read; `swap_confirm_sheet.dart:192` and `swap_picker_sheet.dart:250` use the same constant, and in server mode `freezeRefunded` is false, so sheet and Home never both say it; `swap_picker_rescue_test.dart` green (not run separately: inside the allowed set but not needed after 17 runs of the four contract files; the 4 files were run). Not run: test/services/day_swap/ and test/widgets/swap_picker_rescue_test.dart.
- D5: 16 breaks, 17 runs of the 4 files (badge_every_tile, streak_settle, notice_behavioral, notice_copy). RED: B1 days only, B2 total only, B3 int only, B4 not added up, B5 always 1, B6 carried ignores flag (5 reds), B8 plural at 1, B9 clearer forgets back, B11 text without period, B12 `back >= 0` (6 reds), B13 no isFinite, B15 back skipped when flag set, B16 min for max. GREEN: B7 (order, F1), B10 (cold start, F2), B14 (raw num read, F3). The tree is restored (`git status` empty).
- D6: all SoT cites of this diff are right; diagnose writers/readers lines (641, 147, 260, 50, 271) right; the plan's "12 breaks" is not checked; the plan-review record is `review_rounds: 0`, `ground_truth_verified: false`, `verdict: pending`, which the merge gate refuses until filled, as the record says itself. F6 lists the false words.

## Not done
- Did not run `test/services/day_swap/` or `test/widgets/swap_picker_rescue_test.dart` (they use only the constant, same words).
- Did not run the plan's own 12 breaks; the 16 here are mine.
- Did not check the Home widget path by a widget test (no `home_screen` test is in the allowed set); the listener path is read, not run.
- No device check; the plan leaves it to the founder.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-28** - blast-radius platform - 6 findings; 0 false_alarm; tuning: none (three test-gap findings found by mutation, not by reading: keep the 12-break step).
