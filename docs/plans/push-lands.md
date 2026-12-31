# A tap on a phone notification lands on the thing (part 2 of tap-lands)

Founder, 2026-12-31: "leave the notifications list out and let's complete the part 2 with discipline". Part 1 is live (PR 763, `docs/plans/tap-lands.md`).
Execution mode: inline, one worktree (`push-lands`). Tier L (Edge Functions, auth-adjacent text). No migration. Each deploy waits for the founder's yes.

## What happens today (writer -> reader)

Writers: every push goes through `supabase/functions/_shared/send_notification.ts` (`payload.data = { screen }`), except `proactive-coach-promotion/index.ts` `sendOneSignalPush`, which posts by itself and sends `data.deep_link`.
Reader: `notification_inbox_service.dart` click listener -> `PushTap.tapped(additionalData['screen'])` -> `PushTapOpener._open`. It reads `screen` only.

| Push | Opens | Wanted |
|---|---|---|
| promotion | nothing (`deep_link` has no reader) | the coach, with the message |
| Monday weigh-in sent alone (`weekly_checkin_reminder`) | Home | the weight sheet |
| Sunday Brief (PRO only) | top of Reports | the weekly report (`Spot.aiReport`) |
| plan expiring | top of Profile | the subscription card (last section of a long page) |
| protein gap, plateau, "Just checking in", workout window closing | the coach, without the message | the coach, with the message |

The three coach texts end in a question or a call ("Want a dinner suggestion?"), and the thread shows nothing of it. The promotion row is written to `ai_coach_interactions`, but the phone reads that table only in a restore.
Unchanged on purpose: a morning message with the Monday sentence folded in (Home shows the day and the Weight button), workout, streak, PR, recap and evening pushes (already exact).

## Design

1. **Server, `send_notification.ts`:** optional `spot?: PushSpot` (`"log_weight" | "ai_report" | "subscription"`) -> `data.spot`. A push whose screen is `/ai_coach` ALWAYS carries `data.chat_for = userId`: the shared sender adds it, so no coach push, today's or a later one, can open an empty thread. `screen` keeps its names, so an app that does not know the new fields does exactly what it does today: server and app can go out in any order.
2. **Senders:** `morning-alert` (`log_weight` only for `weekly_checkin_reminder`), `weekly-recap-ready` (`ai_report`), `expiry-reminder` (`subscription`). `protein-gap-alert`, `plateau-alert`, `re-engagement` and `workout-window-closing` ("Still happening? Even 20 mins counts.", the coach unless the day is partly done) change by the shared file alone. `proactive-coach-promotion` drops its own fetch and uses `sendPushNotificationDetailed` with `screen: "/ai_coach"` and the WHOLE text instead of 80 characters, because the chat shows what the phone received.
3. **App, `PushTap.tapped(data, {text, id})`** takes the whole data map, the message text and the OneSignal notification id, and keeps them in memory for ten minutes as today. `kPushSpots` (spot -> its screen): a spot counts only with its own screen; an unknown one is dropped and the screen still opens.
4. **`PushTapOpener._open`**, in this order: free AI ended -> Home as today, no note; the note; the navigation; the spot, one frame later.
   - note: only for `/ai-coach` with a text, and only when `chat_for` equals `HiveUserSession.currentOwnerFullId`, read in the same synchronous step as the put (no await between; a Hive put is visible at once). The put is not awaited; a failure, thrown or later, is reported and never stops the navigation. Then `refreshFromHive`, never `invalidate`.
   - spot: nothing while a typed form is open (`PushTap.typing > 0`): the tab opens as it was left. `ai_report`, `subscription`: `LandingRequest.ask`. `log_weight`: no request and no listener on Home: the opener itself calls `showWeightLogSheet` with Home's navigator (`appTabNavigatorKeys[0]`), only when the shell is on tab 0, nothing lies over the shell (`ModalRoute.isCurrent`) and that navigator has nothing to pop; a tab not built yet is asked again for a few frames. So it can never open behind another tab or over another sheet, and Home's own sheets wait, as they do for any sheet.
5. **Spots:** `Spot.subscription` = a `LandingAnchor` round the subscription section of Profile.
6. **The note in the chat:** `coachBox['push_note_<notification id>'] = {kind: 'push_note', text, created_at (UTC)}`, written by `CoachInteractionRepository.addPushNote`; an existing key is left alone, so two taps make one bubble. Local only, like `completion_prompt`: every sync loop asks for `coach_*` keys and skips rows with a `kind`. The words are under `text`, not `ai_response`, so no counter, badge, memory or snapshot reader sees it. `ChatHistoryNotifier.build` gets its own branch (as `completion_prompt` has) and draws it as a plain coach bubble at its time; "Clear conversation" hides it; a restored row with the same words and no user text (the promotion) is not drawn beside it. No id or no text: no note. The text is cut at 2,000 characters (`cutText`). (After the code review: only a promotion's note hides a restored row.)
7. **The coach knows what it said:** `recentHistoryExchanges` drops keys without `coach_` and rows with a `kind`, so notes get their own branch. A note is added to the END of the reply before it (all notes of that gap; the newest whole, then older ones, then what fits of the reply, in the server's 2,000 characters per turn). Never a user turn of its own while there is an earlier exchange: the server's emergency and crisis rules read the user's LAST turns, and "(I opened your notification.)" would stand between "chest pain" and "it's still bad". Only with no earlier exchange does it get a user turn (`repairHistoryAlternation` drops a model turn that opens the list). A note older than the kept exchanges is left out.

Sender plumbing: `morning-alert` `sendPushToUser` gets the push type (an evening or missed question is only ever added to a `morning_brief`, so `log_weight` never carries one). Promotion: the dep `sendPush(user_id, rank_code, congrats)` keeps its signature; the body throws on `refused` and on `unknown`, so `proactive_coach_promotion_failed` is logged as today (without OneSignal's answer, which the shared sender writes to the function log). `kind` and `rank_code` in the data go: nothing reads them.

## The promotion (founder, 2026-12-31, after the two reviews: "Celebration first, then the coach with the next goal and that button")

- The push also carries `data.rank`. The tap goes to the coach as designed and opens the Promotion Day screen OVER it, so closing it (or its 30 seconds) shows the coach. With the free AI ended it lies over Home. Only for the owner of the open boxes, never for the first rung or a rank the app does not know.
- One rank is celebrated once: `PendingPromotionGate.celebrate` is the one opener for Home's stamp and the tap; it remembers the highest rank in `userBox['celebrated_rank_code']`. A stamp or a tap of that rank or one below it opens nothing.
- It needs only the rank and the owner, not the note: a push without an id or words is celebrated too. It opens one frame after the navigation, so a page over the tabs that the tap takes away does not take it along.
- The note keeps the `rank`. While it is the last line of the chat, `PromotionNextStep` stands under it: the next rank, `RankStreakRow` (the finish screen's own row and numbers, only when the streak is all that is missing) and one button that asks the coach "What do I need for the next rank?" through the normal send (limits included). Nothing at the top rank, while the numbers are not in, or when the user has risen again.
- A restored promotion row with the same words gives way to the note, not the other way round: the note has the next step. Only a note with a rank hides a row.
- Meant as it is: somebody who closes the celebration on Home and never taps the push sees no next step (the rank ladder has it), and with the free AI ended there is none, because the coach would not answer the button.

## Not in this change

The notifications list (founder: out until after launch). Web has no pushes. `promote-community-item` names no screen: its text is complete and nothing waits for a tap.

## Tests

- App (`test/router/push_tap_opens_screen_test.dart` extended): each spot opens its screen and is asked once; a spot with the wrong screen is dropped; a form open -> nothing asked; free AI ended -> Home, no note; wrong or missing `chat_for` -> no note, the coach still opens.
- Chain (real Hive): tap with a text -> bubble in `chatHistoryProvider`; in `recentHistoryExchanges`; not pushed by the coach sync; not counted by `getTodayUserMessageCount`; hidden after Clear; not doubled beside a restored row; the loading bubble of a message under way survives.
- The weight sheet: opens once on Home; not with a form open, not over another sheet or dialog, not when the tab is another one. Profile scrolls to the subscription card.
- Same notification tapped twice -> one bubble. A note is invisible to the daily count, the badge, the memory extraction, the snapshot and the sync.
- Repointed, not loosened: `proactive_coach_promotion_test.dart` (greps the old fetch and `deep_link`), the listener pin in `push_tap_opens_screen_test.dart`.
- Parity: the `PushSpot` union equals `kPushSpots`.
- Deno: payload with and without the new fields (without: byte-identical to today); each sender's fields; Monday folded vs alone; promotion failure still answers as today.
- Mutations: drop the owner check; drop the note's branch in the history; write a second note for the same id; give the note a user turn after an exchange; drop the spot; note under `ai_response`; `invalidate` for `refreshFromHive`; send `log_weight` on a folded message.

## Order

App merge (web goes live, no visible change there), then after the founder's yes the eight functions. Phone users see it with the next Android build. Rollback: the fields are optional; redeploy the previous version of a function.

## Review 1 (2026-12-31)

No P0, one P1 (the history guards would have dropped the note), five P2. All taken; the Home listener was replaced by the opener itself, which removes the hidden-tab and slow-Home cases.

## Review 2 (2026-12-31)

No P0, one P1 (the workout-window push was missing: `chat_for` moved into the shared sender), four P2: all taken. The user turn of a note would have hidden an emergency from the server's rules; the note now rides on the reply before it, so `ai-proxy` needs no change.
