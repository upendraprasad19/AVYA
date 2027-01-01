# Free AI stops when Phase 1 ends

Founder, 2026-12-30. Tier L (schema, Edge Functions). Execution: inline, one worktree
(`ai-stops-week-four`), units landed in the order below, each its own PR into `main`.
This replaces OQ-1 ("free 7 coach messages a day forever").

## Agreed

- A free user has today's AI limits until Phase 1 ends, then no AI. The date is fixed: it does not
  wait for a person who was away.
- Free forever: hold weeks (no limit, one tap), workout logging, food search and manual logging,
  water, weight, history.
- Free = 7 templates saved at a time. PRO = no limit.
- Rating request after the 3rd finished workout, and once more in week 4.

## Status after review round 2

Both rounds found new material problems in C and D, none open in A. So this plan is split
(CLAUDE.md 4.12.1): **unit A is converged and ships first**. B, C1, C2 and D each get their own plan
file and their own two rounds before code; the sections below are their input, together with:

- The date must reach the app: `refreshFromSupabase` never calls `verify-subscription` for a free
  user. Read the owner's `free_ai_windows` row at start, after restore and on resume.
- The media door answers refusals with help text (`withHelp`), status 200: `ended` must do the same.
- `phase_started_at` is sent as a naive local string: 18:30 to 24:00 IST lands on the next day.
- The trigger must never fail a progress sync: SECURITY DEFINER, pinned search_path, own exception
  block, `UPDATE OF phase_started_at`, a lock timeout against `delete-account`.
- What `unknown` means is decided per door: media keeps refusing, the weekly report keeps failing
  closed.
- Lines already in the coach's unsent queue when the AI ends; every link to the coach from Home.
- `gateAndVerify` knows PRO or free only: the count is decided in `onFree`. The third way to create a
  template is `TemplatesNotifier.saveTemplate`.

## Unit A: rating request (client only)

- New dependency `in_app_review` 2.0.12, pinned. Never on the web.
- Pure rule `ratingAskDue`: FIRST from the third finished workout day on, once. SECOND once, on the
  Monday or Tuesday of phase 1's fourth week (`getPlanStartDate()` + 21 or + 22), on a later day than
  the first. The "AI stops" card starts on Wednesday, so the two never share a day. Somebody who
  trains on neither day is not asked a second time: accepted.
- `ActiveWorkoutNotifier` marks a finished, saved workout. `RatingAskGate` on Home, inside
  `PendingPromotionGate`, asks two seconds after Home is in front. Home, not the finish screen: the
  promotion opens from Home, and the system back button skips the finish screen's buttons.
- A promotion that is due takes the moment and this workout asks for nothing. A PRO sheet opened that
  day stops the request for the day. Mark and PRO sheet are kept in memory only: after an app restart
  there is no request until the next finished workout.
- The two stamps are user-scoped Hive keys. They mean "asked", never "rated", and are written only
  when the device has the store's box.
- No question before the box and no button that calls it (Google's in-app review guide). The "Rate
  App" row in Profile already opens the store listing.

## Unit B: 7 templates, and wrong texts (client only)

- `AppConstants.freeTemplateLimit = 7`. Counted: templates that are not deleted, whoever made them.
- Enforced at the only two creators (all go through `WorkoutWriteService.upsertTemplate`; its other
  callers update, restore or migrate): `template_builder_screen.dart` `_saveTemplate` (new templates
  only; an edit always saves; `_isSaving` already stops the double tap) and
  `WorkoutRepository.createTemplate` (coach; a split that does not fit is refused whole).
  A template deleted on the phone and not yet on the server is already gone from the count. Through `gateAndVerify` with a new feature key and `showPaywallSheet`. A lapsed PRO
  keeps every template and can edit them.
- Client-side only, stated openly: a server trigger would refuse the sync of a lapsed PRO's rows.
- Rule 25: the coach states the same limit; row in `docs/architecture/coach-one-rule.md`.
- Texts: `settings_screen.dart:329` "30-DAY COACH TRIAL"; the PRO lists in `paywall_sheet.dart` and
  `paywall_sheet_phase_variant.dart` name things that are free (diet plan PDF, portions, exercise
  tips, voice) or gone (Reasoning tab, "Gemini Pro reasoning").

## Unit C1: the date (table, trigger, reader; no door uses it)

**The date.** New table `free_ai_windows(user_id PK -> users ON DELETE CASCADE, ends_at timestamptz,
created_at)`. RLS: the owner may SELECT; nobody but the server writes. An AFTER INSERT OR UPDATE
trigger on `user_progress` acts ONLY when `NEW.phase_started_at IS NOT NULL`: bare rows (push id at
sign-in, freeze flag, streak settle) exist before any plan and must not start the window. It inserts
once, `ON CONFLICT DO NOTHING`:
`start` = the IST date of `phase_started_at`, but never later than next Monday by the server's clock;
`ends_at` = Monday 00:00 IST of `start`'s week + 28 days.
That is the instant after the FIRST plan's `plan_end` (`monday + 27`) for "start today", "this
Monday" and "next Monday". Hold weeks, a rebuild, an advance or a deleted progress row do not move it,
by decision A. A forged date gains at most the week "next Monday" gives anyway.

**Writer drift to fix first (found in review round 1, own diagnose-doc).** Onboarding stores the
chosen start in Hive (`onboarding_provider.dart:666`) but sends `DateTime.now()` to the server
(`:979`), so "next Monday" would lose a week. Send the same start date; one test reads both.

No row (no plan yet, or a very old account): `users.created_at` by the same formula. Somebody who
signs up and plans later than that gets the real row with the first plan, so the full 4 weeks.
Backfill: accounts whose progress has a plan get the `created_at` formula (all are test accounts).

**One reader.** `_shared/ai_access.ts`: `aiAccessFor(client, userId, now)` -> `pro | open | ended |
unknown`, on `readProState` (pro / free / unknown). NOT ai-proxy's `checkPro`, which answers "free" on
a failed read and would lock out a paying user. `unknown` is treated as `open`: today's caps still
bound the cost.

## Unit C2: the doors (built dark)

**Switch.** The database's `free_ai_config.is_on`, default off (2026-12-30-free-ai-end-date.md). Off = the same
answers as before; the date is asked for all the same.

**Doors.** On `ended`: 403 `{ code: "FREE_AI_ENDED" }`, before any reservation, unit or model call:
`ai-proxy` chat, `food_text_analysis`, `scan_meal`, `cart_auditor` and `prediction` (no client sends
it, but it calls the model for any signed-in user); `ai-media-proxy`; `assess-body-composition`;
`weekly-report`. The check comes before each door's own free allowance, so the person gets one
consistent answer, and `weekly-report`'s code stays distinct from its `NOT_PRO`.
A replay of an answer already paid for is still served: in chat the check sits after the dedup
branches and before the reservation insert; in the food and vision branches after the request-id
replay and before the 60 s pending dedup.
**Safety:** a chat message that needs emergency or crisis help still gets the help text, exactly as
one past the daily cap does today (`helpInstead`, status 200, `model_used: "gated"`), with its own
closing line instead of "daily limit". The body also carries `code: "FREE_AI_ENDED"`, so the app shows
the help AND turns to `ended` for the next message.
`daily-snapshot` extraction and `rolling-context` skip `ended` users.
`progress-review` calls no model and is not touched: the one free review stays.

**Telling the app.** `verify-subscription` adds `free_ai_ends_at` when the switch is on.

## Unit D: what the user sees (client, inert until the field arrives)

- One provider `freeAiStateProvider`: `open | endsSoon | ended`, from the cached `free_ai_ends_at`
  (user-scoped Hive box, written with the subscription state; the provider watches
  `authUserIdTokenProvider`) and `nowWall()`. No field = `open`; `is_pro: true` deletes the field.
  PRO = `open`. The code `FREE_AI_ENDED` from any door sets `ended`; it is a refusal, never retried,
  never counted, never queued for a later send.
- Doors that misread a 403 today and get their own case: `custom_food_estimator.dart` (auth error),
  `ai_service.dart` chat and its direct-HTTP fallback, `nutrition_provider.dart` (three calls),
  `reports_screen.dart` (`NOT_PRO` only), the media and body photo calls.
- `ended`: Coach tab keeps old chats readable and shows the PRO offer where the composer was; the
  Nutrition AI, Scan and Cart ways, the estimate button in the custom food sheet, the photo body fat
  estimate and the weekly report open `PaywallSheet`. Food search is the default way to log. The tape
  estimate stays.
- `endsSoon` (Wednesday to Sunday of week 4): one Home card, "AI logged {n} meals for you. It stops on
  Sunday." with real counts; without counts, the plain sentence. One gold card per screen: it yields
  to the week offer card.
- A purchase mode without a purchase UI uses the neutral wording of `PurchaseCopy`.
- Notifications that open the coach open Home for an `ended` user. The Captain manual states the new
  rule; `business-rules.md`, `subscription.md`, `ai.md` and CLAUDE.md section 2 change with it.

## Unit E: switch on

Full second review of C1, C2 and D. Order: migration, functions, client on web and in the store build,
then the switch. The switch goes on only when every build in users' hands that shows the lock can sell
PRO. Each live step has its own go from the founder.

## Tests

Each unit: behavioural tests that fail without the change, one proven break per guard. C1: SQL test of
the trigger (bare row then a plan a week later, next Monday, start today, second plan, far future
date, deleted progress row, Sunday 23:59 and Monday 00:00 IST), and one fixture of start -> end dates
read by the SQL test and a Dart test of the app's `plan_end`. C2: per door ON-ended, ON-open, ON-PRO, ON-unknown, OFF identical; crisis text while ended. D: a
widget test per door, account switch, offline start. B: 7th, 8th, edit at 9, coach split. A: `test/contracts/rating_ask_behavioral_test.dart`.

## Accepted

- Somebody who deletes the account and signs up again gets a new 4 weeks.
- Somebody who joins mid-week has the same short first week in AI as in the plan.
- An old build shows its generic error for the 403; no store build exists yet.
