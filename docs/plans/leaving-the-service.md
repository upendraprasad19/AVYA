# Leaving the service: the Danger Zone and the delete account page

Founder, 2026-12-31: pictures approved ("Ok"), artifact NDCzapdaiEExNyFXVp9FnM (local copy `docs/mockups/2026-12-31-coach-and-leaving-v3.html`, gitignored). This is part 1; the Coach is `docs/plans/coach-calm-chat.md`.
Execution mode: inline, one worktree (`coach-calm-chat`). Tier: M for the app (feature by path), L for one sentence of the coach's prompt (`_shared/**`, platform). No migration. The ai-proxy deploy waits for the founder's yes.

## Today (writer -> reader)

| What | Where |
|---|---|
| "DANGER ZONE" (collapsed `ExpansionTile`), "Delete Account" inside, a 12 px text without a 48 px target | `screens/profile/danger_zone.dart` |
| Sign Out, `WardButtonVariant.danger` (red) | `screens/profile/profile_content.dart` |
| Step 1 of deletion: general bullets, KEEP MY ACCOUNT, CONTINUE | `screens/delete_account_screen.dart` `_buildStep1` |
| Rank: `RankService.instance.getCurrentRank().entry.displayName`; workouts: `RankService.totalWorkoutsDone()`; weeks of service: `rankServiceDaysOf(profile['onboarding_completed_at'], createdAt, now) ~/ 7` (`rank_rules.dart`, pure, the rank rule's own weeks) | `lib/core/services/rank_service.dart` |
| PRO end: `subscriptionInfoProvider` (`isPro`, `displayExpiresAt ?? expiresAt`, `isPlayStore`, `autoRenews`) | `providers/profile_provider.dart` |
| The date in the round stamp (`dd/MM/yy`) meets the inner ring | `subscription_section.dart`, `estSealDate` |
| The coach sends people to "(Profile, Danger Zone)" | `supabase/functions/_shared/forget_rule.ts`, pinned by `forget_rule_test.ts` and `test/contracts/coach_forget_rule_labels_test.dart` |

## Design

1. **Section** (`danger_zone.dart` keeps its name: a rules file names it). Heading "Leaving the service?" with "Delete account" under it, visible while closed. Open: a card with the farewell, "Too many alerts?" and "Delete account" (`/profile/delete-account`). Rows at least 48 high, `Semantics` button. "Too many alerts?" calls the Notifications row's own push, taken out into one method that STAYS in `profile_content.dart` (`notification_settings_route_test.dart` reads the path there).
2. **Facts, one provider** `leavingFactsProvider` (autoDispose, `lib/features/profile/providers/leaving_facts_provider.dart`): `{rankName?, workouts?, weeks?}`. All three are null while `ownLogsAreBack(ref)` is false (restore not finished, another owner, no session) and each is null when its own value is absent, unreadable or its read throws. So it reads the stored values themselves, never the getters that turn an error into a default:
   - rank: `profile['current_rank_code']` looked up in `kRankLadder` (`getCurrentRank()` answers SD2 for a missing code);
   - workouts: `UserRepository.instance.getProgress()?['total_workouts_done']`, a number or null (`totalWorkoutsDone()` answers 0 for an error);
   - weeks: `rankServiceDaysOf(stamp, null, now) ~/ 7`, null without a stamp.
   The delete page draws with no Hive open: all null.
   **Body talk, its own small provider** `reviewFlagsProvider` (autoDispose): `reviewFlags(profile, ins, days, todayKey)` from `userProfileProvider`, `weightHistoryProvider`, `nutritionHistoryProvider`, null while `ownLogsAreBack` is false or on a throw. It and `progressReviewInputsProvider` call one function (`_flagsOf`), so the rule stays one and a throw is still `failed` there (round 3). Body talk only when the list is known and empty. Watched only while the section is open.
3. **Farewell, a pure function** `leavingWords` (`lib/features/profile/services/leaving_words.dart`), copy in `WardroomCopy`; the unused `profileDangerZone` goes. Without a rank the sentence starts without one ("Leaving the service?"):
   - workouts > 0 and body talk: "<Rank>, happy with the physique you built?" / "Then you leave with honour."
   - workouts > 0 or null: "<Rank>, leaving the service?" / "You leave with honour."
   - workouts == 0, really stored: "<Rank>, leaving already?" / "No hard feelings."
   - always after it: "If you only need a break, sign out instead. Your record comes back when you sign in again." (the sign-out dialog's own promise; `confirmUnsentBeforeSignOut` still stops a sign-out that would lose something)
   The physique question is the founder's line (2026-12-31) and stays, behind the safety rule; review 2 suggested to drop it.
4. **Sign Out** becomes `WardButtonVariant.ghost`. Its dialog keeps its red button.
5. **Delete page, step 1.** "This is permanent." "You will erase": workouts and weeks, each line only when known and above 0; then "Your profile, meals, workouts, weight history, photos and <Rank> rank." (without a known rank: "and your rank") and "You are signed out on every device." The PRO box, a pure function `proLossWords(SubscriptionInfoData, PurchaseMode)`; it never says "paid", because a granted plan is not:
   | State | Words |
   |---|---|
   | PRO in a plan that is sold (`kBoughtPlans`), not Play | "Your PRO ends today" / "It would run until <date>. We cancel it when we delete your account, without a refund. To ask for one, write to support first." |
   | Play row, `showsPlayBilling` | "Your PRO ends today" / "It would run until <date>. Google Play decides about refunds." The cancel-first card stays above it |
   | Play row, another purchase mode | "Your PRO ends today" / "It would run until <date>." (no store named) |
   | PRO under any other name (given) | "Your PRO ends today" / "It would run until <date>." |
   | referral days (with a payment not confirmed: its sentence too) | "Your free PRO days end today" / "They would run until <date>." |
   | not PRO, `isVerifying` (a PRO row wins while a renewal is confirmed) | "Your new PRO ends too" / "Your payment is still being confirmed. Write to support before you delete." |
   | free, lapsed | no box |
   No date: the sentence with the date is left out. The date is `displayExpiresAt ?? expiresAt` as the IST day, one helper with the subscription card. The words live in `PurchaseCopy`.
   "What stays": the three facts of today, unchanged in meaning (receipts by purchase mode, shared items without a name, backups purged within 30 days). "This cannot be undone." stays. CONTINUE -> CONTINUE TO DELETE, red outline, in a `ConstrainedBox(minHeight: 48)`. KEEP MY ACCOUNT, step 2 and the deletion course: not touched.
6. **Stamp:** "SEP 26" (`MMM yy`, upper case) from `estSealDate`; its local-day rule stays.
7. **Coach's sentence:** "(Profile, Danger Zone)" -> "(at the bottom of Profile: Delete account)". True for the old app and the new one, so the SERVER GOES FIRST, or the same day; until then the coach names a zone whose row "Delete account" still stands at the bottom of Profile. The existing switch `DISABLE_COACH_FORGET_RULE` covers §4.6. The app does not wait for the deploy.

## Tests

- `leaving_words_test.dart`: the farewell cases on every rung of `kRankLadder`; `proLossWords`: every row of the table, an unknown plan name too, each PRO row with and without a date; no text says "paid", no referral text says "refund", none names Google Play outside `showsPlayBilling`.
- `leaving_facts_provider_test.dart`: an officer's code in Hive with the restore not finished -> all null; absent `progress`, absent key, a throwing read -> workouts null, a stored 0 -> 0; no code or an unknown one -> no rank. `reviewFlagsProvider`: a flagged user, a very low eater, not back, a throw -> no body talk. The existing tests of `progressReviewInputsProvider` stay green unchanged.
- Widget: "Delete account" visible while closed; both rows go where they say; 320 px with text 2.0, no overflow, section and delete page.
- Repointed, none loosened: `delete_account_screen_test.dart` (every DPDP fact keeps a pin: data, plan cancelled, every device, receipts, shared items, 30 days, cannot be undone); `est_seal_date_test.dart`; `fixed_height_button_guard_test.dart` (its CONTINUE entry goes); `purchase_literal_inventory_test.dart` counts; `coach_forget_rule_labels_test.dart` (place and the closing set); `coach_exit_questions.dart` (two good answers); `forget_rule_test.ts`; `profile_flow_test.dart` T14.
- Unchanged and green: `play_billing_surfaces_behavioral_test.dart` (no Hive), `notification_settings_route_test.dart`.
- Docs: `coach-one-rule.md` row `fn:ai-proxy`, `profile/.claude/rules/referral.md` (stamp), `account-submissions.md`, `docs/architecture/payment.md` (what step 1 says about the subscription).
- Breaks to run: `bodyTalk` ignored; restore guard removed; rank read without the guard; an absent count read as 0; referral treated as a bought plan; the box shown to a free user; the subtitle moved inside the fold.
- Look at it once in the local browser rig before the code review.

## Not in this part
The typed confirmation, the server deletion, `settings_screen.dart` (no route opens it; its "Delete account" row has no tap).

## Review 1 (2026-12-31, Sonnet): 3 P1, 5 P2, 2 P3, all taken in
Referral days called paid; the weeks read that needs Hive; the fixed-height guard; the Notifications path pin; the list of pins; deploy order; "stays saved"; zero workouts during a restore; `very_low_intake`; the tier.

## Review 2 (2026-12-31, Sonnet): 2 P1, 4 P2, 3 P3
Taken in: the rank without a guard; a failed count read as zero; the heavy provider; the PRO words for granted plans, for a Play row in another build and for a payment not confirmed; "we cancel it"; payment.md. Not taken: dropping the physique question (the founder's line).

## Review 3 (2026-12-31): converged
Two mechanical notes, worked in above.
